import 'dart:math';

import 'guest_database.dart';

typedef GuestGetJson = Future<Map<String, dynamic>> Function(String path);

Map<String, dynamic>? mainBalanceMonthFor(
  List<Map<String, dynamic>> months, {
  int? balanceId,
  int? selectedMonthId,
  DateTime? now,
}) {
  if (selectedMonthId != null) {
    final selected = months
        .where((month) => month['id'] == selectedMonthId)
        .firstOrNull;
    if (selected != null) {
      final selectedBalanceId = selected['balanceId'];
      final normalizedSelectedBalanceId = selectedBalanceId is int
          ? selectedBalanceId
          : int.tryParse(selectedBalanceId?.toString() ?? '');
      if (balanceId == null || normalizedSelectedBalanceId == balanceId) {
        return selected;
      }
    }
  }

  final candidates = balanceId == null
      ? months
      : months
            .where((month) {
              final value = month['balanceId'];
              final id = value is int
                  ? value
                  : int.tryParse(value?.toString() ?? '');
              return id == balanceId;
            })
            .toList(growable: false);
  if (candidates.isEmpty) return null;

  final today = now ?? DateTime.now();
  return candidates.where((month) {
        return month['year'] == today.year && month['month'] == today.month;
      }).firstOrNull ??
      candidates.first;
}

/// Generates a RFC-4122 version 4 UUID using a cryptographically secure RNG.
String generateUuidV4([Random? random]) {
  final rng = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  String hex(int value) => value.toRadixString(16).padLeft(2, '0');
  final buffer = StringBuffer();
  for (var i = 0; i < 16; i++) {
    buffer.write(hex(bytes[i]));
    if (i == 3 || i == 5 || i == 7 || i == 9) {
      buffer.write('-');
    }
  }
  return buffer.toString();
}

/// Format an integer MMK amount with comma thousands separators.
String formatMmk(int amount, {bool showSign = false}) {
  final isNegative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final posFromRight = digits.length - i;
    buffer.write(digits[i]);
    if (posFromRight > 1 && posFromRight % 3 == 1) {
      buffer.write(',');
    }
  }
  final prefix = isNegative ? '-' : (showSign && amount > 0 ? '+' : '');
  return '$prefix$buffer MMK';
}

String formatDateIso(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

String formatDateDisplay(DateTime date) {
  const months = [
    '',
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day} ${months[date.month]} ${date.year}';
}

DateTime dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

enum GuestSyncState {
  offline,
  pendingSync,
  syncing,
  synced,
  syncFailed;

  String get label {
    switch (this) {
      case GuestSyncState.offline:
        return 'Offline';
      case GuestSyncState.pendingSync:
        return 'Pending Sync';
      case GuestSyncState.syncing:
        return 'Syncing';
      case GuestSyncState.synced:
        return 'Synced';
      case GuestSyncState.syncFailed:
        return 'Sync Failed';
    }
  }
}

class GuestProfileSummary {
  const GuestProfileSummary({
    required this.profile,
    required this.totalIncome,
    required this.totalExpense,
    required this.transactionCount,
    required this.pendingCount,
    required this.failedCount,
  });

  final GuestProfile profile;
  final int totalIncome;
  final int totalExpense;
  final int transactionCount;
  final int pendingCount;
  final int failedCount;

  /// Remaining Balance = Opening Balance + Total Income - Total Expenses.
  /// Allows negative balances and uses integer-only MMK arithmetic.
  int get remainingBalance =>
      profile.openingBalance + totalIncome - totalExpense;

  GuestSyncState effectiveSyncState({
    required bool isSyncing,
    required bool isOffline,
  }) {
    if (isSyncing) return GuestSyncState.syncing;
    if (isOffline &&
        (pendingCount > 0 ||
            failedCount > 0 ||
            profile.syncStatus != 'synced')) {
      return GuestSyncState.offline;
    }
    if (failedCount > 0 || profile.syncStatus == 'failed') {
      return GuestSyncState.syncFailed;
    }
    if (pendingCount > 0 || profile.syncStatus != 'synced') {
      return GuestSyncState.pendingSync;
    }
    return GuestSyncState.synced;
  }
}

class DailyTransactionGroup {
  const DailyTransactionGroup({required this.date, required this.transactions});

  final DateTime date;
  final List<GuestTransaction> transactions;

  int get dayIncome => transactions
      .where((tx) => tx.type == 'in')
      .fold<int>(0, (sum, tx) => sum + tx.amount);

  int get dayExpense => transactions
      .where((tx) => tx.type == 'out')
      .fold<int>(0, (sum, tx) => sum + tx.amount);

  int get dayNet => dayIncome - dayExpense;
}

List<DailyTransactionGroup> groupTransactionsByDate(
  List<GuestTransaction> transactions,
) {
  final map = <String, List<GuestTransaction>>{};
  for (final tx in transactions) {
    final key = formatDateIso(tx.transactionDate);
    map.putIfAbsent(key, () => []).add(tx);
  }
  final keys = map.keys.toList()..sort((a, b) => b.compareTo(a));
  return keys
      .map((key) {
        final items = map[key]!
          ..sort((a, b) {
            final dateCmp = a.transactionDate.compareTo(b.transactionDate);
            if (dateCmp != 0) return dateCmp;
            final createdCmp = a.createdAt.compareTo(b.createdAt);
            if (createdCmp != 0) return createdCmp;
            return a.id.compareTo(b.id);
          });
        final parts = key.split('-');
        return DailyTransactionGroup(
          date: DateTime(
            int.parse(parts[0]),
            int.parse(parts[1]),
            int.parse(parts[2]),
          ),
          transactions: items,
        );
      })
      .toList(growable: false);
}

class GuestImportPreviewItem {
  const GuestImportPreviewItem({
    required this.profileUuid,
    required this.profileName,
    required this.possibleDuplicates,
    required this.alreadyImportedCount,
    this.importedBudgetMonthId,
  });

  final String profileUuid;
  final String profileName;
  final List<Map<String, dynamic>> possibleDuplicates;
  final int alreadyImportedCount;
  final int? importedBudgetMonthId;
}

class GuestImportChoice {
  const GuestImportChoice({
    required this.profileUuid,
    required this.action, // 'create_new' | 'merge' | 'skip'
    this.targetBudgetMonthId,
  });

  final String profileUuid;
  final String action;
  final int? targetBudgetMonthId;
}
