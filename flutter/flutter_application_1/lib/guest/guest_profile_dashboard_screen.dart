import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'guest_create_profile_screen.dart';
import 'guest_database.dart';
import 'guest_models.dart';
import 'guest_repository.dart';
import 'guest_sync_service.dart';
import 'guest_transaction_form_screen.dart';
import 'guest_widgets.dart';

class GuestProfileDashboardScreen extends StatefulWidget {
  const GuestProfileDashboardScreen({
    super.key,
    required this.profileUuid,
    required this.repository,
    this.syncService,
  });

  final String profileUuid;
  final GuestRepository repository;
  final GuestSyncService? syncService;

  @override
  State<GuestProfileDashboardScreen> createState() =>
      _GuestProfileDashboardScreenState();
}

class _GuestProfileDashboardScreenState
    extends State<GuestProfileDashboardScreen> {
  GuestProfileSummary? _summary;
  List<GuestTransaction> _transactions = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.syncService?.syncState.addListener(_onSyncStateChanged);
    _load();
  }

  @override
  void dispose() {
    widget.syncService?.syncState.removeListener(_onSyncStateChanged);
    super.dispose();
  }

  void _onSyncStateChanged() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    try {
      final summary = await widget.repository.getProfileSummary(
        widget.profileUuid,
      );
      if (summary == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final transactions = await widget.repository.getTransactionsForProfile(
        widget.profileUuid,
      );
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _transactions = transactions;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _openTransactionForm(
    String type, {
    GuestTransaction? existing,
  }) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => GuestTransactionFormScreen(
          repository: widget.repository,
          syncService: widget.syncService,
          profileUuid: widget.profileUuid,
          initialType: type,
          existingTransaction: existing,
        ),
      ),
    );
    if (changed == true) {
      await _load();
    }
  }

  Future<void> _deleteTransaction(GuestTransaction tx) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete transaction?'),
        content: Text(
          'Remove ${tx.type == 'in' ? '+' : '-'}${formatMmk(tx.amount)}${tx.note.isNotEmpty ? ' (${tx.note})' : ''} from this profile? The balance will recalculate immediately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: guestExpenseRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.repository.deleteTransaction(tx.uuid);
    final sync = widget.syncService;
    if (sync != null) {
      unawaited(sync.syncIfPending());
    }
    await _load();
  }

  Future<void> _editProfile() async {
    final summary = _summary;
    if (summary == null) return;
    final updated = await Navigator.of(context).push<GuestProfile>(
      MaterialPageRoute(
        builder: (_) => GuestCreateProfileScreen(
          repository: widget.repository,
          syncService: widget.syncService,
          existingProfile: summary.profile,
        ),
      ),
    );
    if (updated != null) {
      await _load();
    }
  }

  Future<void> _triggerSync() async {
    final sync = widget.syncService;
    if (sync == null) return;
    final result = await sync.syncNow();
    await _load();
    if (!mounted) return;
    final message = switch (result.state) {
      GuestSyncState.synced => 'All guest records are synced.',
      GuestSyncState.offline =>
        'Offline. Records remain safely stored on this device.',
      GuestSyncState.syncFailed => result.message ?? 'Sync failed. Will retry.',
      _ => result.state.label,
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  GuestSyncState _currentSyncState(GuestProfileSummary summary) {
    final serviceState = widget.syncService?.syncState.value;
    return summary.effectiveSyncState(
      isSyncing: serviceState == GuestSyncState.syncing,
      isOffline: serviceState == GuestSyncState.offline,
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final groups = groupTransactionsByDate(_transactions);

    return Scaffold(
      appBar: AppBar(
        title: Text(summary?.profile.name ?? 'Profile'),
        actions: [
          if (summary != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GuestSyncBadge(
                state: _currentSyncState(summary),
                compact: true,
                onTap: _triggerSync,
              ),
            ),
          IconButton(
            tooltip: 'Edit profile',
            onPressed: summary == null ? null : _editProfile,
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : summary == null
          ? const SizedBox.shrink()
          : RefreshIndicator(
              onRefresh: () async {
                await _triggerSync();
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  _buildBalanceCard(context, summary),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: guestIncomeGreen,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: () => _openTransactionForm('in'),
                          icon: const Icon(Icons.add_circle_outline),
                          label: const Text('Money In (+)'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: guestExpenseRed,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: () => _openTransactionForm('out'),
                          icon: const Icon(Icons.remove_circle_outline),
                          label: const Text('Money Out (-)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Daily Transaction History',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      Text(
                        '${_transactions.length} entries',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (groups.isEmpty)
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          children: [
                            Icon(
                              Icons.receipt_long_outlined,
                              size: 44,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant
                                  .withValues(alpha: 0.6),
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'No transactions yet',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Tap Money In (+) or Money Out (-) to record your first entry offline.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    for (final group in groups) _buildDayGroup(context, group),
                ],
              ),
            ),
    );
  }

  Widget _buildBalanceCard(BuildContext context, GuestProfileSummary summary) {
    final remaining = summary.remainingBalance;
    final remainingColor = remaining < 0 ? guestExpenseRed : Colors.white;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [guestNavy, guestBlue],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Remaining Balance',
                  style: TextStyle(
                    color: Color(0xFFDCE8FF),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  formatMmk(remaining),
                  style: TextStyle(
                    color: remainingColor == Colors.white
                        ? Colors.white
                        : const Color(0xFFFFD6D6),
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Created ${formatDateDisplay(summary.profile.createdAt.toLocal())}'
                  ' · Updated ${formatDateDisplay(summary.profile.updatedAt.toLocal())}',
                  style: const TextStyle(
                    color: Color(0xFFBFDBFE),
                    fontSize: 11.5,
                  ),
                ),
                if (remaining < 0) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x33EF4444),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Negative balance (expenses exceed opening balance + income)',
                      style: TextStyle(
                        color: Color(0xFFFEE2E2),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: GuestMetricTile(
                    label: 'Opening',
                    value: formatMmk(summary.profile.openingBalance),
                    color: Theme.of(context).colorScheme.primary,
                    icon: Icons.flag_outlined,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GuestMetricTile(
                    label: 'Income',
                    value: formatMmk(summary.totalIncome, showSign: true),
                    color: guestIncomeGreen,
                    icon: Icons.south_west_rounded,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GuestMetricTile(
                    label: 'Expenses',
                    value: formatMmk(-summary.totalExpense),
                    color: guestExpenseRed,
                    icon: Icons.north_east_rounded,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDayGroup(BuildContext context, DailyTransactionGroup group) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.calendar_today_outlined, size: 15),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    formatDateDisplay(group.date),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                Text(
                  'Net ${formatMmk(group.dayNet, showSign: true)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: group.dayNet >= 0
                        ? guestIncomeGreen
                        : guestExpenseRed,
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < group.transactions.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _buildTransactionRow(context, group.transactions[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildTransactionRow(BuildContext context, GuestTransaction tx) {
    final isIncome = tx.type == 'in';
    final color = isIncome ? guestIncomeGreen : guestExpenseRed;
    final syncLabel = switch (tx.syncStatus) {
      'synced' => 'Synced',
      'syncing' => 'Syncing',
      'failed' => 'Sync Failed',
      _ => 'Pending Sync',
    };

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.1),
        foregroundColor: color,
        child: Icon(
          isIncome ? Icons.add_rounded : Icons.remove_rounded,
        ),
      ),
      title: Text(
        tx.note.isNotEmpty
            ? tx.note
            : (isIncome ? 'Money In' : 'Money Out'),
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Row(
        children: [
          Text(
            isIncome ? 'Income' : 'Expense',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 6),
          const Text('·', style: TextStyle(fontSize: 12)),
          const SizedBox(width: 6),
          Text(
            syncLabel,
            style: TextStyle(
              fontSize: 11.5,
              color: tx.syncStatus == 'synced'
                  ? guestIncomeGreen
                  : tx.syncStatus == 'failed'
                  ? guestExpenseRed
                  : const Color(0xFF92400E),
            ),
          ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatMmk(isIncome ? tx.amount : -tx.amount, showSign: true),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: color,
              fontSize: 13.5,
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'edit') {
                _openTransactionForm(tx.type, existing: tx);
              } else if (value == 'delete') {
                _deleteTransaction(tx);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      onTap: () => _openTransactionForm(tx.type, existing: tx),
    );
  }
}
