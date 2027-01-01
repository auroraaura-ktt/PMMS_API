import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'guest_create_profile_screen.dart';
import 'guest_database.dart';
import 'guest_models.dart';
import 'guest_profile_dashboard_screen.dart';
import 'guest_repository.dart';
import 'guest_sync_service.dart';
import 'guest_widgets.dart';

class GuestProfileListScreen extends StatefulWidget {
  const GuestProfileListScreen({
    super.key,
    this.repository,
    this.syncService,
    this.postJson,
    this.onProfilesDeleted,
    this.embedded = false,
  });

  final GuestRepository? repository;
  final GuestSyncService? syncService;
  final Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)?
  postJson;
  final VoidCallback? onProfilesDeleted;
  final bool embedded;

  @override
  State<GuestProfileListScreen> createState() => _GuestProfileListScreenState();
}

class _GuestProfileListScreenState extends State<GuestProfileListScreen>
    with WidgetsBindingObserver {
  late final GuestRepository _repository = widget.repository ?? guestRepository;
  late final GuestSyncService _syncService =
      widget.syncService ?? guestSyncService;

  List<GuestProfileSummary> _summaries = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncService.syncState.addListener(_onSyncStateChanged);
    _syncService.startAutoRetry();
    unawaited(_initialLoadAndSync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncService.syncState.removeListener(_onSyncStateChanged);
    _syncService.stopAutoRetry();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncService.syncIfPending());
    }
  }

  void _onSyncStateChanged() {
    if (mounted) {
      unawaited(_loadProfiles());
    }
  }

  Future<void> _initialLoadAndSync() async {
    await _loadProfiles();
    await _syncService.refreshLocalState();
    unawaited(_syncService.syncIfPending());
  }

  Future<void> _loadProfiles() async {
    try {
      final list = await _repository.getProfileSummaries();
      if (!mounted) return;
      setState(() {
        _summaries = list;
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

  Future<void> _createProfile() async {
    final created = await Navigator.of(context).push<GuestProfile>(
      MaterialPageRoute(
        builder: (_) => GuestCreateProfileScreen(
          repository: _repository,
          syncService: _syncService,
        ),
      ),
    );
    if (created != null && mounted) {
      await _loadProfiles();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => GuestProfileDashboardScreen(
            profileUuid: created.uuid,
            repository: _repository,
            syncService: _syncService,
          ),
        ),
      );
      await _loadProfiles();
    }
  }

  Future<void> _openProfile(GuestProfileSummary summary) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GuestProfileDashboardScreen(
          profileUuid: summary.profile.uuid,
          repository: _repository,
          syncService: _syncService,
        ),
      ),
    );
    await _loadProfiles();
  }

  Future<void> _editProfile(GuestProfile profile) async {
    final updated = await Navigator.of(context).push<GuestProfile>(
      MaterialPageRoute(
        builder: (_) => GuestCreateProfileScreen(
          repository: _repository,
          syncService: _syncService,
          existingProfile: profile,
        ),
      ),
    );
    if (updated != null) {
      await _loadProfiles();
    }
  }

  Future<void> _deleteProfile(GuestProfileSummary summary) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete profile?'),
        content: Text(
          'Delete "${summary.profile.name}" and its ${summary.transactionCount} transaction(s)? This will be removed locally and synced when online.',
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
    if (widget.postJson != null) {
      try {
        await widget.postJson!(
          '/api/v1/guest/profiles/${summary.profile.uuid}/delete/',
          {},
        );
        await _repository.deleteProfile(summary.profile.uuid);
        await _repository.purgeDeletedProfiles([summary.profile.uuid]);
        widget.onProfilesDeleted?.call();
      } catch (_) {
        await _repository.deleteProfile(summary.profile.uuid);
      }
    } else {
      await _repository.deleteProfile(summary.profile.uuid);
    }
    unawaited(_syncService.syncIfPending());
    await _loadProfiles();
  }

  Future<void> _syncNow() async {
    final result = await _syncService.syncNow();
    await _loadProfiles();
    if (!mounted) return;
    final message = switch (result.state) {
      GuestSyncState.synced =>
        result.syncedProfiles == 0 && result.syncedTransactions == 0
            ? 'Everything is already synced.'
            : 'Synced ${result.syncedProfiles} profile(s) and ${result.syncedTransactions} transaction(s).',
      GuestSyncState.offline => 'No internet connection. Your records stay saved locally and will auto-sync later.',
      GuestSyncState.syncFailed =>
        result.message ?? 'Sync failed. Records remain pending for retry.',
      GuestSyncState.syncing => 'Sync is already running…',
      GuestSyncState.pendingSync => 'Pending changes ready to sync.',
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text('Offline Money Tracker'),
              actions: [
                ValueListenableBuilder<GuestSyncState>(
                  valueListenable: _syncService.syncState,
                  builder: (context, state, _) => Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: GuestSyncBadge(
                      state: state,
                      compact: true,
                      onTap: _syncNow,
                    ),
                  ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: guestNavy,
        foregroundColor: Colors.white,
        onPressed: _createProfile,
        icon: const Icon(Icons.add),
        label: const Text('New Profile'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : RefreshIndicator(
              onRefresh: _syncNow,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  const GuestModeBanner(),
                  const SizedBox(height: 16),
                  if (_summaries.isEmpty)
                    _buildEmptyState(context)
                  else
                    for (final summary in _summaries)
                      _buildProfileCard(context, summary),
                ],
              ),
            ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: guestBlue.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.account_balance_wallet_outlined,
                size: 44,
                color: guestNavy,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'No offline profiles yet',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Create a profile to track MMK income and expenses. Records save on this device and sync when online.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _createProfile,
              icon: const Icon(Icons.add_circle_outline),
              label: const Text('Create Your First Profile'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileCard(BuildContext context, GuestProfileSummary summary) {
    final serviceState = _syncService.syncState.value;
    final state = summary.effectiveSyncState(
      isSyncing: serviceState == GuestSyncState.syncing,
      isOffline: serviceState == GuestSyncState.offline,
    );
    final remaining = summary.remainingBalance;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openProfile(summary),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: guestBlue.withValues(alpha: 0.12),
                    foregroundColor: guestNavy,
                    child: const Icon(Icons.folder_outlined),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          summary.profile.name,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${summary.transactionCount} transactions · Created ${formatDateDisplay(summary.profile.createdAt.toLocal())}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'edit') {
                        _editProfile(summary.profile);
                      } else if (value == 'delete') {
                        _deleteProfile(summary);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit Profile')),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete Profile'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Remaining Balance',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formatMmk(remaining),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: remaining < 0
                              ? guestExpenseRed
                              : Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  GuestSyncBadge(state: state, compact: true),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    'Opening: ${formatMmk(summary.profile.openingBalance)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '+${formatMmk(summary.totalIncome)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: guestIncomeGreen,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '-${formatMmk(summary.totalExpense)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: guestExpenseRed,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
