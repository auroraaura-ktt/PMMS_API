import 'package:material_ui/material_ui.dart';

import 'guest_database.dart';
import 'guest_models.dart';
import 'guest_repository.dart';
import 'guest_widgets.dart';

typedef GuestPostJson = Future<Map<String, dynamic>> Function(
  String path,
  Map<String, dynamic> body,
);

/// Dialog shown to a logged-in PMMS user who has offline guest data on device.
///
/// Never auto-merges by name: highlights possible duplicates and requires the
/// user to choose Create New, Merge into existing, or Skip for each profile.
class GuestImportDialog extends StatefulWidget {
  const GuestImportDialog({
    super.key,
    required this.repository,
    required this.postJson,
    required this.username,
  });

  final GuestRepository repository;
  final GuestPostJson postJson;
  final String username;

  static Future<bool> showIfHasData(
    BuildContext context, {
    required GuestRepository repository,
    required GuestPostJson postJson,
    required String username,
  }) async {
    final hasData = await repository.hasLocalGuestData();
    if (!hasData || !context.mounted) return false;
    final imported = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => GuestImportDialog(
        repository: repository,
        postJson: postJson,
        username: username,
      ),
    );
    return imported ?? false;
  }

  @override
  State<GuestImportDialog> createState() => _GuestImportDialogState();
}

class _GuestImportDialogState extends State<GuestImportDialog> {
  bool _loading = true;
  bool _importing = false;
  String? _error;

  List<GuestProfileSummary> _localSummaries = const [];
  Map<String, GuestImportPreviewItem> _previews = const {};
  final Map<String, String> _actions = {}; // uuid -> create_new | merge | skip
  final Map<String, int?> _mergeTargets = {}; // uuid -> existing budgetMonthId
  final Map<String, DateTime> _importDates = {}; // uuid -> expense date
  List<Map<String, dynamic>> _existingMonths = const [];

  DateTime _dateForMonth(Map<String, dynamic>? month) {
    if (month == null) return DateTime.now();
    final year = month['year'] as int;
    final monthNumber = month['month'] as int;
    final lastDay = DateTime(year, monthNumber + 1, 0).day;
    return DateTime(
      year,
      monthNumber,
      DateTime.now().day.clamp(1, lastDay).toInt(),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  Future<void> _loadPreview() async {
    try {
      final summaries = await widget.repository.getProfileSummaries();
      final response = await widget.postJson('/api/v1/guest/import/preview/', {
        'profiles': summaries
            .map(
              (s) => {
                'uuid': s.profile.uuid,
                'name': s.profile.name,
                'openingBalance': s.profile.openingBalance,
                'transactionCount': s.transactionCount,
              },
            )
            .toList(growable: false),
      });

      final previewMap = <String, GuestImportPreviewItem>{};
      _existingMonths = (response['existingMonths'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
      for (final raw in (response['profiles'] as List? ?? [])) {
        if (raw is! Map<String, dynamic>) continue;
        final uuid = raw['uuid']?.toString() ?? '';
        final duplicates = (raw['possibleDuplicates'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList(growable: false);
        previewMap[uuid] = GuestImportPreviewItem(
          profileUuid: uuid,
          profileName: raw['name']?.toString() ?? '',
          possibleDuplicates: duplicates,
          alreadyImportedCount: (raw['alreadyImportedCount'] as int?) ?? 0,
          importedBudgetMonthId: raw['importedBudgetMonthId'] as int?,
        );
      }

      for (final s in summaries) {
        // Safe default: never auto-merge on matching name.
        _actions[s.profile.uuid] = 'create_new';
        final preferredBalanceId = await widget.repository.getMainBalanceId(
          s.profile.uuid,
        );
        final preferredMonthId = await widget.repository.getMainBalanceMonthId(
          s.profile.uuid,
        );
        final selectedMonth = mainBalanceMonthFor(
          _existingMonths,
          balanceId: preferredBalanceId,
          selectedMonthId: preferredMonthId,
        );
        _mergeTargets[s.profile.uuid] = selectedMonth?['id'] as int?;
        _importDates[s.profile.uuid] = _dateForMonth(selectedMonth);
      }

      if (!mounted) return;
      setState(() {
        _localSummaries = summaries;
        _previews = previewMap;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not check account for duplicates: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _confirmImport() async {
    setState(() {
      _importing = true;
      _error = null;
    });

    try {
      final imports = <Map<String, dynamic>>[];
      final txByProfile = <String, List<GuestTransaction>>{};

      for (final s in _localSummaries) {
        final txs = await widget.repository.getTransactionsForProfile(
          s.profile.uuid,
        );
        txByProfile[s.profile.uuid] = txs;
        final action = _actions[s.profile.uuid] ?? 'create_new';
        imports.add({
          'action': action,
          'targetBudgetMonthId': _mergeTargets[s.profile.uuid],
          'importDate': formatDateIso(_importDates[s.profile.uuid]!),
          'profile': {
            'uuid': s.profile.uuid,
            'name': s.profile.name,
            'openingBalance': s.profile.openingBalance,
            'createdAt': s.profile.createdAt.toUtc().toIso8601String(),
          },
          'transactions': txs
              .map(
                (tx) => {
                  'uuid': tx.uuid,
                  'type': tx.type,
                  'amount': tx.amount,
                  'note': tx.note,
                  'transactionDate': formatDateIso(tx.transactionDate),
                },
              )
              .toList(growable: false),
        });
      }

      final response = await widget.postJson('/api/v1/guest/import/', {
        'imports': imports,
      });

      final results = (response['results'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
      var importedTotal = 0;
      for (final res in results) {
        if (res['ok'] == true && res['action'] != 'skip') {
          final profUuid = res['profileUuid']?.toString() ?? '';
          final txUuids = (res['importedTransactionUuids'] as List? ?? [])
              .map((e) => e.toString())
              .toList(growable: false);
          importedTotal += (res['importedCount'] as int?) ?? 0;
          await widget.repository.markImported(
            profileUuid: profUuid,
            transactionUuids: txUuids,
            username: widget.username,
          );
          final selectedMonth = _existingMonths
              .where((month) => month['id'] == _mergeTargets[profUuid])
              .firstOrNull;
          final balanceId = selectedMonth?['balanceId'];
          await widget.repository.setMainBalanceId(
            profUuid,
            balanceId is int ? balanceId : null,
          );
          await widget.repository.setLastAutoImportAt(profUuid, DateTime.now());
        }
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported $importedTotal guest transaction(s) safely into your PMMS account.',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Import failed: $e';
          _importing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.move_to_inbox_outlined, color: guestNavy),
          SizedBox(width: 8),
          Expanded(child: Text('Import Offline Money Tracker')),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Choose a Main Balance and import date for each offline profile. Its current total balance will be added as one daily expense. Tap that expense later to open the profile and see its transactions. Signed in as ${widget.username}.',
                      style: const TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    if (_error != null) ...[
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    for (final summary in _localSummaries)
                      _buildProfileImportCard(context, summary),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _importing ? null : () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed:
              (_loading ||
                  _importing ||
                  _localSummaries.isEmpty ||
                  _existingMonths.isEmpty)
              ? null
              : _confirmImport,
          child: Text(_importing ? 'Importing…' : 'Confirm Import'),
        ),
      ],
    );
  }

  Widget _buildProfileImportCard(
    BuildContext context,
    GuestProfileSummary summary,
  ) {
    final preview = _previews[summary.profile.uuid];
    final duplicates = preview?.possibleDuplicates ?? const [];
    final action = _actions[summary.profile.uuid] ?? 'create_new';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              summary.profile.name,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14.5,
              ),
            ),
            Text(
              'Opening ${formatMmk(summary.profile.openingBalance)} · ${summary.transactionCount} transactions · Total balance ${formatMmk(summary.remainingBalance)}',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (duplicates.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Possible duplicate name found (${duplicates.length}). Confirm before merging.',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF92400E),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            if ((preview?.alreadyImportedCount ?? 0) > 0) ...[
              const SizedBox(height: 4),
              Text(
                'This profile has an existing import. Confirming will update its single total-balance expense.',
                style: const TextStyle(fontSize: 11.5, color: guestIncomeGreen),
              ),
            ],
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: _mergeTargets[summary.profile.uuid],
              decoration: const InputDecoration(
                labelText: 'Add entries to existing Main Balance',
                isDense: true,
              ),
              items: _existingMonths
                  .map(
                    (month) => DropdownMenuItem<int>(
                      value: month['id'] as int,
                      child: Text(
                        '${month['balanceName'] ?? month['name']} (${month['monthLabel']})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(growable: false),
              onChanged: (value) => setState(() {
                _mergeTargets[summary.profile.uuid] = value;
                final selectedMonth = _existingMonths
                    .where((month) => month['id'] == value)
                    .firstOrNull;
                _importDates[summary.profile.uuid] = _dateForMonth(
                  selectedMonth,
                );
              }),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(
                'Import date: ${formatDateDisplay((_importDates[summary.profile.uuid] ?? DateTime.now()).toLocal())}',
              ),
              onPressed: () async {
                final current =
                    _importDates[summary.profile.uuid] ?? DateTime.now();
                final selectedMonth = _existingMonths
                    .where(
                      (month) =>
                          month['id'] == _mergeTargets[summary.profile.uuid],
                    )
                    .firstOrNull;
                final firstDate = selectedMonth == null
                    ? DateTime(2000)
                    : DateTime(
                        selectedMonth['year'] as int,
                        selectedMonth['month'] as int,
                        1,
                      );
                final lastDate = selectedMonth == null
                    ? DateTime(2100)
                    : DateTime(
                        selectedMonth['year'] as int,
                        (selectedMonth['month'] as int) + 1,
                        0,
                      );
                final selected = await showDatePicker(
                  context: context,
                  initialDate: current.isBefore(firstDate)
                      ? firstDate
                      : current.isAfter(lastDate)
                      ? lastDate
                      : current,
                  firstDate: firstDate,
                  lastDate: lastDate,
                );
                if (selected != null && mounted) {
                  setState(() => _importDates[summary.profile.uuid] = selected);
                }
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: action,
              decoration: const InputDecoration(
                labelText: 'Import',
                isDense: true,
              ),
              items: const [
                DropdownMenuItem(
                  value: 'create_new',
                  child: Text('Import entries'),
                ),
                DropdownMenuItem(
                  value: 'skip',
                  child: Text('Skip this profile'),
                ),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _actions[summary.profile.uuid] = value);
                }
              },
            ),
            if (_existingMonths.isEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Create a Main Balance in PMMS before importing entries.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
