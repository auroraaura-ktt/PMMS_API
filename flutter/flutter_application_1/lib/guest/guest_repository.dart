import 'package:drift/drift.dart';

import 'guest_database.dart';
import 'guest_models.dart';

class GuestRepository {
  GuestRepository({GuestDatabase? database})
    : database = database ?? GuestDatabase();

  static const _installationUuidKey = 'installation_uuid';
  static const _guestTokenKey = 'guest_token';
  static const _lastSyncAtKey = 'last_sync_at';
  static const _lastSyncErrorKey = 'last_sync_error';
  static String _mainBalanceKey(String uuid) => 'quick_tracker_balance_$uuid';
  static String _mainBalanceMonthKey(String uuid) =>
      'quick_tracker_month_$uuid';
  static String _autoFrequencyKey(String uuid) =>
      'quick_tracker_frequency_$uuid';
  static String _autoSyncDateKey(String uuid) =>
      'quick_tracker_sync_date_$uuid';
  static String _autoImportAtKey(String uuid) =>
      'quick_tracker_imported_at_$uuid';

  final GuestDatabase database;

  /// Returns a stable anonymous installation UUID persisted in SQLite.
  Future<String> getOrCreateInstallationUuid() async {
    final existing = await readMetadata(_installationUuidKey);
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }
    final uuid = generateUuidV4();
    await writeMetadata(_installationUuidKey, uuid);
    return uuid;
  }

  Future<String?> getGuestToken() => readMetadata(_guestTokenKey);

  Future<void> saveGuestToken(String token) =>
      writeMetadata(_guestTokenKey, token);

  Future<DateTime?> getLastSyncAt() async {
    final raw = await readMetadata(_lastSyncAtKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> setLastSyncAt(DateTime time) =>
      writeMetadata(_lastSyncAtKey, time.toUtc().toIso8601String());

  Future<String?> getLastSyncError() => readMetadata(_lastSyncErrorKey);

  Future<void> setLastSyncError(String? error) async {
    if (error == null || error.isEmpty) {
      await (database.delete(
        database.guestMetadata,
      )..where((row) => row.key.equals(_lastSyncErrorKey))).go();
    } else {
      await writeMetadata(_lastSyncErrorKey, error);
    }
  }

  Future<String?> readMetadata(String key) async {
    final row = await (database.select(
      database.guestMetadata,
    )..where((item) => item.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> writeMetadata(String key, String value) async {
    await database
        .into(database.guestMetadata)
        .insertOnConflictUpdate(
          GuestMetadataCompanion.insert(key: key, value: value),
        );
  }

  Future<int> getAutoSyncFrequencyDays(String profileUuid) async {
    final value = await readMetadata(_autoFrequencyKey(profileUuid));
    return int.tryParse(value ?? '') ?? 5;
  }

  Future<void> setAutoSyncFrequencyDays(String profileUuid, int days) async {
    if (days < 1 || days > 365) {
      throw ArgumentError(
        'Auto-sync frequency must be between 1 and 365 days.',
      );
    }
    await writeMetadata(_autoFrequencyKey(profileUuid), days.toString());
  }

  Future<int?> getMainBalanceId(String profileUuid) async {
    final value = await readMetadata(_mainBalanceKey(profileUuid));
    return int.tryParse(value ?? '');
  }

  Future<void> setMainBalanceId(String profileUuid, int? balanceId) async {
    final key = _mainBalanceKey(profileUuid);
    if (balanceId == null) {
      await (database.delete(
        database.guestMetadata,
      )..where((row) => row.key.equals(key))).go();
      return;
    }
    if (balanceId <= 0) {
      throw ArgumentError('Main Balance identifier must be positive.');
    }
    await writeMetadata(key, balanceId.toString());
  }

  Future<int?> getMainBalanceMonthId(String profileUuid) async {
    final value = await readMetadata(_mainBalanceMonthKey(profileUuid));
    return int.tryParse(value ?? '');
  }

  Future<void> setMainBalanceMonthId(String profileUuid, int? monthId) async {
    final key = _mainBalanceMonthKey(profileUuid);
    if (monthId == null) {
      await (database.delete(
        database.guestMetadata,
      )..where((row) => row.key.equals(key))).go();
      return;
    }
    if (monthId <= 0) {
      throw ArgumentError('Budget month identifier must be positive.');
    }
    await writeMetadata(key, monthId.toString());
  }

  Future<DateTime?> getAutoSyncDate(String profileUuid) async {
    final value = await readMetadata(_autoSyncDateKey(profileUuid));
    return value == null ? null : DateTime.tryParse(value);
  }

  Future<void> setAutoSyncDate(String profileUuid, DateTime date) =>
      writeMetadata(
        _autoSyncDateKey(profileUuid),
        formatDateIso(dateOnly(date)),
      );

  Future<DateTime?> getLastAutoImportAt(String profileUuid) async {
    final value = await readMetadata(_autoImportAtKey(profileUuid));
    return value == null ? null : DateTime.tryParse(value);
  }

  Future<void> setLastAutoImportAt(String profileUuid, DateTime value) =>
      writeMetadata(
        _autoImportAtKey(profileUuid),
        value.toUtc().toIso8601String(),
      );

  // ---------------------------------------------------------------------------
  // Profile CRUD (100% offline-first, UUID-identified, soft-deleted)
  // ---------------------------------------------------------------------------

  Future<GuestProfile> createProfile({
    required String name,
    int openingBalance = 0,
    String? uuid,
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('Profile name is required.');
    }
    final now = DateTime.now().toUtc();
    final profileUuid = uuid ?? generateUuidV4();
    await database
        .into(database.guestProfiles)
        .insert(
          GuestProfilesCompanion.insert(
            uuid: profileUuid,
            name: name,
            openingBalance: Value(openingBalance),
            createdAt: now,
            updatedAt: now,
            syncStatus: const Value('pending'),
          ),
        );
    return (database.select(
      database.guestProfiles,
    )..where((p) => p.uuid.equals(profileUuid))).getSingle();
  }

  Future<void> updateProfile({
    required String uuid,
    required String name,
    required int openingBalance,
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('Profile name is required.');
    }
    await (database.update(
      database.guestProfiles,
    )..where((p) => p.uuid.equals(uuid))).write(
      GuestProfilesCompanion(
        name: Value(name),
        openingBalance: Value(openingBalance),
        updatedAt: Value(DateTime.now().toUtc()),
        syncStatus: const Value('pending'),
        lastSyncError: const Value(null),
      ),
    );
  }

  /// Soft-deletes a profile and all its transactions so deletions sync safely.
  Future<void> deleteProfile(String uuid) async {
    final now = DateTime.now().toUtc();
    await database.transaction(() async {
      await (database.update(
        database.guestProfiles,
      )..where((p) => p.uuid.equals(uuid))).write(
        GuestProfilesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          syncStatus: const Value('pending'),
          lastSyncError: const Value(null),
        ),
      );
      await (database.update(
            database.guestTransactions,
          )..where((tx) => tx.profileUuid.equals(uuid) & tx.deletedAt.isNull()))
          .write(
            GuestTransactionsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
              syncStatus: const Value('pending'),
              lastSyncError: const Value(null),
            ),
          );
      await (database.delete(database.guestMetadata)..where(
            (row) =>
                row.key.equals(_autoFrequencyKey(uuid)) |
                row.key.equals(_autoSyncDateKey(uuid)) |
                row.key.equals(_autoImportAtKey(uuid)) |
                row.key.equals(_mainBalanceKey(uuid)),
          ))
          .go();
    });
  }

  Future<void> purgeDeletedProfiles(List<String> uuids) async {
    if (uuids.isEmpty) return;
    await database.transaction(() async {
      for (final uuid in uuids) {
        final profile =
            await (database.select(database.guestProfiles)..where(
                  (row) => row.uuid.equals(uuid) & row.deletedAt.isNotNull(),
                ))
                .getSingleOrNull();
        if (profile == null) continue;
        await (database.delete(
          database.guestTransactions,
        )..where((row) => row.profileUuid.equals(uuid))).go();
        await (database.delete(
          database.guestProfiles,
        )..where((row) => row.uuid.equals(uuid))).go();
        await (database.delete(database.guestMetadata)..where(
              (row) =>
                  row.key.equals(_autoFrequencyKey(uuid)) |
                  row.key.equals(_autoSyncDateKey(uuid)) |
                  row.key.equals(_autoImportAtKey(uuid)) |
                  row.key.equals(_mainBalanceKey(uuid)),
            ))
            .go();
      }
    });
  }

  Future<GuestProfile?> getProfileByUuid(String uuid) =>
      (database.select(database.guestProfiles)
            ..where((p) => p.uuid.equals(uuid) & p.deletedAt.isNull()))
          .getSingleOrNull();

  Future<List<GuestProfile>> getActiveProfiles() =>
      (database.select(database.guestProfiles)
            ..where((p) => p.deletedAt.isNull())
            ..orderBy([
              (p) => OrderingTerm(
                expression: p.updatedAt,
                mode: OrderingMode.desc,
              ),
              (p) => OrderingTerm(expression: p.id, mode: OrderingMode.desc),
            ]))
          .get();

  Stream<List<GuestProfile>> watchActiveProfiles() =>
      (database.select(database.guestProfiles)
            ..where((p) => p.deletedAt.isNull())
            ..orderBy([
              (p) => OrderingTerm(
                expression: p.updatedAt,
                mode: OrderingMode.desc,
              ),
              (p) => OrderingTerm(expression: p.id, mode: OrderingMode.desc),
            ]))
          .watch();

  Future<List<GuestProfileSummary>> getProfileSummaries() async {
    final profiles = await getActiveProfiles();
    final allTx = await (database.select(
      database.guestTransactions,
    )..where((tx) => tx.deletedAt.isNull())).get();
    final pendingDeletedTx =
        await (database.select(database.guestTransactions)..where(
              (tx) =>
                  tx.deletedAt.isNotNull() & tx.syncStatus.isNotValue('synced'),
            ))
            .get();

    final txByProfile = <String, List<GuestTransaction>>{};
    for (final tx in allTx) {
      txByProfile.putIfAbsent(tx.profileUuid, () => []).add(tx);
    }
    final pendingDeletedByProfile = <String, List<GuestTransaction>>{};
    for (final tx in pendingDeletedTx) {
      pendingDeletedByProfile.putIfAbsent(tx.profileUuid, () => []).add(tx);
    }

    return profiles
        .map((profile) {
          final items = txByProfile[profile.uuid] ?? const [];
          final deletedItems =
              pendingDeletedByProfile[profile.uuid] ?? const [];
          final income = items
              .where((tx) => tx.type == 'in')
              .fold<int>(0, (sum, tx) => sum + tx.amount);
          final expense = items
              .where((tx) => tx.type == 'out')
              .fold<int>(0, (sum, tx) => sum + tx.amount);
          final allPendingCandidates = [...items, ...deletedItems];
          final pendingCount = allPendingCandidates
              .where(
                (tx) =>
                    tx.syncStatus == 'pending' || tx.syncStatus == 'syncing',
              )
              .length;
          final failedCount = allPendingCandidates
              .where((tx) => tx.syncStatus == 'failed')
              .length;
          return GuestProfileSummary(
            profile: profile,
            totalIncome: income,
            totalExpense: expense,
            transactionCount: items.length,
            pendingCount: pendingCount,
            failedCount: failedCount,
          );
        })
        .toList(growable: false);
  }

  Future<GuestProfileSummary?> getProfileSummary(String profileUuid) async {
    final profile = await getProfileByUuid(profileUuid);
    if (profile == null) return null;
    final items = await getTransactionsForProfile(profileUuid);
    final deletedPending =
        await (database.select(database.guestTransactions)..where(
              (tx) =>
                  tx.profileUuid.equals(profileUuid) &
                  tx.deletedAt.isNotNull() &
                  tx.syncStatus.isNotValue('synced'),
            ))
            .get();
    final income = items
        .where((tx) => tx.type == 'in')
        .fold<int>(0, (sum, tx) => sum + tx.amount);
    final expense = items
        .where((tx) => tx.type == 'out')
        .fold<int>(0, (sum, tx) => sum + tx.amount);
    final allPendingCandidates = [...items, ...deletedPending];
    return GuestProfileSummary(
      profile: profile,
      totalIncome: income,
      totalExpense: expense,
      transactionCount: items.length,
      pendingCount: allPendingCandidates
          .where(
            (tx) => tx.syncStatus == 'pending' || tx.syncStatus == 'syncing',
          )
          .length,
      failedCount: allPendingCandidates
          .where((tx) => tx.syncStatus == 'failed')
          .length,
    );
  }

  // ---------------------------------------------------------------------------
  // Transaction CRUD (integer MMK, allows negative resulting balance)
  // ---------------------------------------------------------------------------

  Future<GuestTransaction> addTransaction({
    required String profileUuid,
    required String type, // 'in' | 'out'
    required int amount,
    String note = '',
    DateTime? transactionDate,
    String? uuid,
  }) async {
    if (type != 'in' && type != 'out') {
      throw ArgumentError('Transaction type must be "in" or "out".');
    }
    if (amount <= 0) {
      throw ArgumentError('Amount must be a positive MMK integer.');
    }
    final now = DateTime.now().toUtc();
    final txUuid = uuid ?? generateUuidV4();
    final date = dateOnly(transactionDate ?? DateTime.now());

    await database.transaction(() async {
      await database
          .into(database.guestTransactions)
          .insert(
            GuestTransactionsCompanion.insert(
              uuid: txUuid,
              profileUuid: profileUuid,
              type: type,
              amount: amount,
              note: Value(note.trim()),
              transactionDate: date,
              createdAt: now,
              updatedAt: now,
              syncStatus: const Value('pending'),
            ),
          );
      await (database.update(
        database.guestProfiles,
      )..where((p) => p.uuid.equals(profileUuid))).write(
        GuestProfilesCompanion(
          updatedAt: Value(now),
          syncStatus: const Value('pending'),
        ),
      );
    });
    return (database.select(
      database.guestTransactions,
    )..where((tx) => tx.uuid.equals(txUuid))).getSingle();
  }

  Future<void> updateTransaction({
    required String uuid,
    required String type,
    required int amount,
    required String note,
    required DateTime transactionDate,
  }) async {
    if (type != 'in' && type != 'out') {
      throw ArgumentError('Transaction type must be "in" or "out".');
    }
    if (amount <= 0) {
      throw ArgumentError('Amount must be a positive MMK integer.');
    }
    final now = DateTime.now().toUtc();
    await database.transaction(() async {
      final existing = await (database.select(
        database.guestTransactions,
      )..where((tx) => tx.uuid.equals(uuid))).getSingleOrNull();
      if (existing == null) return;
      await (database.update(
        database.guestTransactions,
      )..where((tx) => tx.uuid.equals(uuid))).write(
        GuestTransactionsCompanion(
          type: Value(type),
          amount: Value(amount),
          note: Value(note.trim()),
          transactionDate: Value(dateOnly(transactionDate)),
          updatedAt: Value(now),
          syncStatus: const Value('pending'),
          lastSyncError: const Value(null),
        ),
      );
      await (database.update(database.guestProfiles)
            ..where((p) => p.uuid.equals(existing.profileUuid)))
          .write(GuestProfilesCompanion(updatedAt: Value(now)));
    });
  }

  /// Soft-deletes a transaction locally so the deletion propagates during sync.
  Future<void> deleteTransaction(String uuid) async {
    final now = DateTime.now().toUtc();
    await database.transaction(() async {
      final existing = await (database.select(
        database.guestTransactions,
      )..where((tx) => tx.uuid.equals(uuid))).getSingleOrNull();
      if (existing == null) return;
      await (database.update(
        database.guestTransactions,
      )..where((tx) => tx.uuid.equals(uuid))).write(
        GuestTransactionsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          syncStatus: const Value('pending'),
          lastSyncError: const Value(null),
        ),
      );
      await (database.update(database.guestProfiles)
            ..where((p) => p.uuid.equals(existing.profileUuid)))
          .write(GuestProfilesCompanion(updatedAt: Value(now)));
    });
  }

  Future<List<GuestTransaction>> getTransactionsForProfile(
    String profileUuid,
  ) =>
      (database.select(database.guestTransactions)
            ..where(
              (tx) =>
                  tx.profileUuid.equals(profileUuid) & tx.deletedAt.isNull(),
            )
            ..orderBy([
              (tx) => OrderingTerm(
                expression: tx.transactionDate,
                mode: OrderingMode.asc,
              ),
              (tx) => OrderingTerm(
                expression: tx.createdAt,
                mode: OrderingMode.asc,
              ),
              (tx) => OrderingTerm(expression: tx.id, mode: OrderingMode.asc),
            ]))
          .get();

  // ---------------------------------------------------------------------------
  // Sync state helpers
  // ---------------------------------------------------------------------------

  Future<List<GuestProfile>> getUnsyncedProfiles() => (database.select(
    database.guestProfiles,
  )..where((p) => p.syncStatus.isNotValue('synced'))).get();

  Future<List<GuestTransaction>> getUnsyncedTransactions() => (database.select(
    database.guestTransactions,
  )..where((tx) => tx.syncStatus.isNotValue('synced'))).get();

  Future<bool> hasUnsyncedChanges() async {
    final p = await getUnsyncedProfiles();
    if (p.isNotEmpty) return true;
    final t = await getUnsyncedTransactions();
    return t.isNotEmpty;
  }

  Future<void> markProfilesSyncing(List<String> uuids) async {
    if (uuids.isEmpty) return;
    await (database.update(database.guestProfiles)
          ..where((p) => p.uuid.isIn(uuids)))
        .write(const GuestProfilesCompanion(syncStatus: Value('syncing')));
  }

  Future<void> markTransactionsSyncing(List<String> uuids) async {
    if (uuids.isEmpty) return;
    await (database.update(database.guestTransactions)
          ..where((tx) => tx.uuid.isIn(uuids)))
        .write(const GuestTransactionsCompanion(syncStatus: Value('syncing')));
  }

  Future<void> markProfilesSynced(List<String> uuids, DateTime syncedAt) async {
    if (uuids.isEmpty) return;
    await (database.update(
      database.guestProfiles,
    )..where((p) => p.uuid.isIn(uuids))).write(
      GuestProfilesCompanion(
        syncStatus: const Value('synced'),
        syncedAt: Value(syncedAt),
        lastSyncError: const Value(null),
      ),
    );
  }

  Future<void> markTransactionsSynced(
    List<String> uuids,
    DateTime syncedAt,
  ) async {
    if (uuids.isEmpty) return;
    await (database.update(
      database.guestTransactions,
    )..where((tx) => tx.uuid.equals(uuids.first) | tx.uuid.isIn(uuids))).write(
      GuestTransactionsCompanion(
        syncStatus: const Value('synced'),
        syncedAt: Value(syncedAt),
        lastSyncError: const Value(null),
      ),
    );
  }

  Future<void> markProfilesStatus(
    List<String> uuids,
    String status, {
    String? error,
  }) async {
    if (uuids.isEmpty) return;
    await (database.update(
      database.guestProfiles,
    )..where((p) => p.uuid.isIn(uuids))).write(
      GuestProfilesCompanion(
        syncStatus: Value(status),
        lastSyncError: Value(error),
      ),
    );
  }

  Future<void> markTransactionsStatus(
    List<String> uuids,
    String status, {
    String? error,
  }) async {
    if (uuids.isEmpty) return;
    await (database.update(
      database.guestTransactions,
    )..where((tx) => tx.uuid.isIn(uuids))).write(
      GuestTransactionsCompanion(
        syncStatus: Value(status),
        lastSyncError: Value(error),
      ),
    );
  }

  Future<void> markImported({
    required String profileUuid,
    required List<String> transactionUuids,
    required String username,
  }) async {
    final now = DateTime.now().toUtc();
    await database.transaction(() async {
      await (database.update(
        database.guestProfiles,
      )..where((p) => p.uuid.equals(profileUuid))).write(
        GuestProfilesCompanion(
          importedToUser: Value(username),
          importedAt: Value(now),
        ),
      );
      if (transactionUuids.isNotEmpty) {
        await (database.update(
          database.guestTransactions,
        )..where((tx) => tx.uuid.isIn(transactionUuids))).write(
          GuestTransactionsCompanion(
            importedToUser: Value(username),
            importedAt: Value(now),
          ),
        );
      }
    });
  }

  Future<bool> hasLocalGuestData() async {
    final profiles = await getActiveProfiles();
    return profiles.isNotEmpty;
  }

  Future<void> close() => database.close();
}

final guestRepository = GuestRepository();
