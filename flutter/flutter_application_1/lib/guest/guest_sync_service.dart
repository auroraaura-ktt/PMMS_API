import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../services/http_client.dart';
import 'guest_database.dart';
import 'guest_models.dart';
import 'guest_repository.dart';

class GuestSyncResult {
  const GuestSyncResult({
    required this.state,
    this.syncedProfiles = 0,
    this.syncedTransactions = 0,
    this.failedCount = 0,
    this.message,
  });

  final GuestSyncState state;
  final int syncedProfiles;
  final int syncedTransactions;
  final int failedCount;
  final String? message;
}

class GuestSyncService {
  GuestSyncService({
    required this.repository,
    http.Client? client,
    Uri? baseUri,
  }) : _client = client ?? createPmmsHttpClient(),
       _baseUri = baseUri ?? _defaultBaseUri();

  static Uri _defaultBaseUri() {
    const configuredApiBaseUrl = String.fromEnvironment('PMMS_API_BASE_URL');
    if (configuredApiBaseUrl.isNotEmpty) return Uri.parse(configuredApiBaseUrl);
    return kIsWeb ? Uri.base : Uri.parse('https://pmms-api-w6at.vercel.app/');
  }

  final GuestRepository repository;
  final http.Client _client;
  final Uri _baseUri;

  final ValueNotifier<GuestSyncState> syncState = ValueNotifier<GuestSyncState>(
    GuestSyncState.synced,
  );
  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);

  bool _isSyncing = false;
  Timer? _retryTimer;
  int _autoRetrySubscribers = 0;

  bool get isSyncing => _isSyncing;

  void startAutoRetry({Duration interval = const Duration(seconds: 45)}) {
    _autoRetrySubscribers++;
    if (_retryTimer != null) return;
    _retryTimer = Timer.periodic(interval, (_) {
      unawaited(syncIfPending());
    });
  }

  void stopAutoRetry() {
    if (_autoRetrySubscribers > 0) {
      _autoRetrySubscribers--;
    }
    if (_autoRetrySubscribers > 0) return;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  Future<void> refreshLocalState() async {
    if (_isSyncing) {
      syncState.value = GuestSyncState.syncing;
      return;
    }
    final profiles = await repository.getUnsyncedProfiles();
    final txs = await repository.getUnsyncedTransactions();
    final hasFailed =
        profiles.any((p) => p.syncStatus == 'failed') ||
        txs.any((t) => t.syncStatus == 'failed');
    if (hasFailed) {
      syncState.value = GuestSyncState.syncFailed;
    } else if (profiles.isNotEmpty || txs.isNotEmpty) {
      syncState.value = GuestSyncState.pendingSync;
    } else {
      syncState.value = GuestSyncState.synced;
    }
  }

  Future<GuestSyncResult> syncIfPending() async {
    final hasPending = await repository.hasUnsyncedChanges();
    if (!hasPending) {
      if (!_isSyncing) {
        syncState.value = GuestSyncState.synced;
      }
      return const GuestSyncResult(state: GuestSyncState.synced);
    }
    return syncNow();
  }

  Future<GuestSyncResult> syncNow() async {
    if (_isSyncing) {
      return const GuestSyncResult(
        state: GuestSyncState.syncing,
        message: 'Sync already in progress.',
      );
    }

    final unsyncedProfiles = await repository.getUnsyncedProfiles();
    final unsyncedTransactions = await repository.getUnsyncedTransactions();

    if (unsyncedProfiles.isEmpty && unsyncedTransactions.isEmpty) {
      syncState.value = GuestSyncState.synced;
      lastError.value = null;
      return const GuestSyncResult(state: GuestSyncState.synced);
    }

    // Also include parent profiles for any unsynced transactions so the server
    // always has the profile UUID before inserting the transaction.
    final profileMap = <String, GuestProfile>{
      for (final p in unsyncedProfiles) p.uuid: p,
    };
    for (final tx in unsyncedTransactions) {
      if (!profileMap.containsKey(tx.profileUuid)) {
        final parent = await (repository.database.select(
          repository.database.guestProfiles,
        )..where((p) => p.uuid.equals(tx.profileUuid))).getSingleOrNull();
        if (parent != null) {
          profileMap[parent.uuid] = parent;
        }
      }
    }

    final profileUuidsToMark = unsyncedProfiles.map((p) => p.uuid).toList();
    final txUuidsToMark = unsyncedTransactions.map((t) => t.uuid).toList();

    _isSyncing = true;
    syncState.value = GuestSyncState.syncing;

    try {
      await repository.markProfilesSyncing(profileUuidsToMark);
      await repository.markTransactionsSyncing(txUuidsToMark);

      final installationUuid = await repository.getOrCreateInstallationUuid();
      final token = await _ensureGuestToken(installationUuid);
      final profilePayload = <Map<String, dynamic>>[];
      for (final profile in profileMap.values) {
        final syncPeriodDays = await repository.getAutoSyncFrequencyDays(
          profile.uuid,
        );
        profilePayload.add({
          'uuid': profile.uuid,
          'name': profile.name,
          'openingBalance': profile.openingBalance,
          'syncPeriodDays': syncPeriodDays,
          'createdAt': profile.createdAt.toUtc().toIso8601String(),
          'updatedAt': profile.updatedAt.toUtc().toIso8601String(),
          'deletedAt': profile.deletedAt?.toUtc().toIso8601String(),
        });
      }

      final payload = {
        'installationUuid': installationUuid,
        'guestToken': token,
        'profiles': profilePayload,
        'transactions': unsyncedTransactions
            .map(
              (tx) => {
                'uuid': tx.uuid,
                'profileUuid': tx.profileUuid,
                'type': tx.type,
                'amount': tx.amount,
                'note': tx.note,
                'transactionDate': formatDateIso(tx.transactionDate),
                'createdAt': tx.createdAt.toUtc().toIso8601String(),
                'updatedAt': tx.updatedAt.toUtc().toIso8601String(),
                'deletedAt': tx.deletedAt?.toUtc().toIso8601String(),
              },
            )
            .toList(growable: false),
      };

      final response = await _client
          .post(
            _baseUri.resolve('/api/v1/guest/sync/'),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'X-Guest-Installation': installationUuid,
              'X-Guest-Token': token,
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode >= 400) {
        final msg = _extractErrorMessage(response);
        await repository.markProfilesStatus(
          profileUuidsToMark,
          'failed',
          error: msg,
        );
        await repository.markTransactionsStatus(
          txUuidsToMark,
          'failed',
          error: msg,
        );
        await repository.setLastSyncError(msg);
        syncState.value = GuestSyncState.syncFailed;
        lastError.value = msg;
        return GuestSyncResult(
          state: GuestSyncState.syncFailed,
          failedCount: profileUuidsToMark.length + txUuidsToMark.length,
          message: msg,
        );
      }

      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final syncedProfileUuids = (decoded['syncedProfileUuids'] as List? ?? [])
          .map((e) => e.toString())
          .toList(growable: false);
      final syncedTxUuids = (decoded['syncedTransactionUuids'] as List? ?? [])
          .map((e) => e.toString())
          .toList(growable: false);
      final failedProfiles = (decoded['failedProfiles'] as List? ?? []);
      final failedTxs = (decoded['failedTransactions'] as List? ?? []);

      final now = DateTime.now().toUtc();
      await repository.markProfilesSynced(syncedProfileUuids, now);
      await repository.markTransactionsSynced(syncedTxUuids, now);
      await repository.purgeDeletedProfiles(syncedProfileUuids);

      final remainingFailedProfiles = profileUuidsToMark
          .where((id) => !syncedProfileUuids.contains(id))
          .toList();
      final remainingFailedTxs = txUuidsToMark
          .where((id) => !syncedTxUuids.contains(id))
          .toList();

      if (remainingFailedProfiles.isNotEmpty || remainingFailedTxs.isNotEmpty) {
        const msg = 'Some records could not be confirmed by the server.';
        await repository.markProfilesStatus(
          remainingFailedProfiles,
          'failed',
          error: msg,
        );
        await repository.markTransactionsStatus(
          remainingFailedTxs,
          'failed',
          error: msg,
        );
        await repository.setLastSyncError(msg);
        syncState.value = GuestSyncState.syncFailed;
        lastError.value = msg;
        return GuestSyncResult(
          state: GuestSyncState.syncFailed,
          syncedProfiles: syncedProfileUuids.length,
          syncedTransactions: syncedTxUuids.length,
          failedCount: failedProfiles.length + failedTxs.length,
          message: msg,
        );
      }

      await repository.setLastSyncAt(now);
      await repository.setLastSyncError(null);
      syncState.value = GuestSyncState.synced;
      lastError.value = null;
      return GuestSyncResult(
        state: GuestSyncState.synced,
        syncedProfiles: syncedProfileUuids.length,
        syncedTransactions: syncedTxUuids.length,
      );
    } on SocketException {
      return _handleOffline(profileUuidsToMark, txUuidsToMark);
    } on TimeoutException {
      return _handleOffline(profileUuidsToMark, txUuidsToMark);
    } on http.ClientException {
      return _handleOffline(profileUuidsToMark, txUuidsToMark);
    } catch (error) {
      final msg = error.toString();
      await repository.markProfilesStatus(
        profileUuidsToMark,
        'failed',
        error: msg,
      );
      await repository.markTransactionsStatus(
        txUuidsToMark,
        'failed',
        error: msg,
      );
      await repository.setLastSyncError(msg);
      syncState.value = GuestSyncState.syncFailed;
      lastError.value = msg;
      return GuestSyncResult(
        state: GuestSyncState.syncFailed,
        failedCount: profileUuidsToMark.length + txUuidsToMark.length,
        message: msg,
      );
    } finally {
      _isSyncing = false;
    }
  }

  Future<GuestSyncResult> _handleOffline(
    List<String> profileUuids,
    List<String> txUuids,
  ) async {
    // Keep offline/failed records Pending so they automatically retry when online.
    await repository.markProfilesStatus(profileUuids, 'pending');
    await repository.markTransactionsStatus(txUuids, 'pending');
    syncState.value = GuestSyncState.offline;
    lastError.value = 'No internet connection. Saved locally for auto-sync.';
    return GuestSyncResult(
      state: GuestSyncState.offline,
      failedCount: profileUuids.length + txUuids.length,
      message: lastError.value,
    );
  }

  Future<String> _ensureGuestToken(String installationUuid) async {
    final existing = await repository.getGuestToken();
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }
    final response = await _client
        .post(
          _baseUri.resolve('/api/v1/guest/register/'),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'installationUuid': installationUuid}),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw HttpException(_extractErrorMessage(response));
    }
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final token = decoded['guestToken'] as String?;
    if (token == null || token.isEmpty) {
      throw const FormatException('Server did not return a guest token.');
    }
    await repository.saveGuestToken(token);
    return token;
  }

  String _extractErrorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['error'] != null) {
        return decoded['error'].toString();
      }
    } catch (_) {}
    return 'Sync failed (HTTP ${response.statusCode}).';
  }
}

final guestSyncService = GuestSyncService(repository: guestRepository);
