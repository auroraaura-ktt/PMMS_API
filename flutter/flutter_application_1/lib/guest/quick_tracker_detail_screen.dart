import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'guest_models.dart';
import 'guest_repository.dart';
import 'guest_widgets.dart';

typedef QuickTrackerGetJson = Future<Map<String, dynamic>> Function(String path);
typedef QuickTrackerPostJson = Future<Map<String, dynamic>> Function(
  String path,
  Map<String, dynamic> body,
);

/// Database-backed Details View for a Quick Tracker profile opened from the
/// Dashboard's Daily Expense section. Supports full CRUD (Create, Read, Update,
/// Delete) on individual entries and complete profile deletion.
class QuickTrackerDetailScreen extends StatefulWidget {
  const QuickTrackerDetailScreen({
    super.key,
    required this.profileUuid,
    required this.initialName,
    required this.getJson,
    required this.postJson,
    this.repository,
  });

  final String profileUuid;
  final String initialName;
  final QuickTrackerGetJson getJson;
  final QuickTrackerPostJson postJson;
  final GuestRepository? repository;

  @override
  State<QuickTrackerDetailScreen> createState() =>
      _QuickTrackerDetailScreenState();
}

class _QuickTrackerDetailScreenState extends State<QuickTrackerDetailScreen> {
  bool _loading = true;
  bool _mutating = false;
  String? _error;
  Map<String, dynamic>? _profile;
  List<Map<String, dynamic>> _transactions = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await widget.getJson(
        '/api/v1/guest/profiles/${widget.profileUuid}/detail/',
      );
      if (!mounted) return;
      setState(() {
        _profile = response['profile'] as Map<String, dynamic>?;
        _transactions = (response['transactions'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList(growable: false);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  Future<void> _openEntryDialog({
    required String defaultType,
    Map<String, dynamic>? existing,
  }) async {
    final isEdit = existing != null;
    var txType = existing?['type']?.toString() ?? defaultType;
    final amountController = TextEditingController(
      text: isEdit ? _asInt(existing['amount']).toString() : '',
    );
    final noteController = TextEditingController(
      text: isEdit ? (existing['note']?.toString() ?? '') : '',
    );
    DateTime txDate = isEdit
        ? (DateTime.tryParse(existing['transactionDate']?.toString() ?? '') ??
              DateTime.now())
        : DateTime.now();

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(isEdit ? 'Edit Entry' : 'Add Entry'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'in',
                      label: Text('Money In (+)'),
                      icon: Icon(Icons.add_circle_outline),
                    ),
                    ButtonSegment(
                      value: 'out',
                      label: Text('Money Out (-)'),
                      icon: Icon(Icons.remove_circle_outline),
                    ),
                  ],
                  selected: {txType},
                  onSelectionChanged: (selection) =>
                      setDialogState(() => txType = selection.first),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amountController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d,]')),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Amount (MMK)',
                    suffixText: 'MMK',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  decoration: const InputDecoration(
                    labelText: 'Note',
                    hintText: 'Optional description',
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('Date: ${formatDateDisplay(txDate)}'),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: txDate,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      setDialogState(() => txDate = picked);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final cleaned = amountController.text.trim().replaceAll(
                  ',',
                  '',
                );
                final parsed = int.tryParse(cleaned);
                if (parsed == null || parsed <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Enter a positive amount in MMK.'),
                    ),
                  );
                  return;
                }
                Navigator.pop(context, {
                  'action': isEdit ? 'update' : 'create',
                  if (isEdit) 'uuid': existing['uuid'],
                  'type': txType,
                  'amount': parsed,
                  'note': noteController.text.trim(),
                  'transactionDate': formatDateIso(txDate),
                });
              },
              child: Text(isEdit ? 'Save' : 'Add'),
            ),
          ],
        ),
      ),
    );

    if (result == null) return;
    setState(() => _mutating = true);
    try {
      await widget.postJson(
        '/api/v1/guest/profiles/${widget.profileUuid}/entries/',
        result,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEdit ? 'Entry updated.' : 'Entry added.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _deleteEntry(Map<String, dynamic> tx) async {
    final amount = _asInt(tx['amount']);
    final isIncome = tx['type'] == 'in';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete entry?'),
        content: Text(
          'Permanently delete ${isIncome ? '+' : '-'}${formatMmk(amount)}'
          '${(tx['note']?.toString().isNotEmpty ?? false) ? ' (${tx['note']})' : ''}?',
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
    setState(() => _mutating = true);
    try {
      await widget.postJson(
        '/api/v1/guest/profiles/${widget.profileUuid}/entries/',
        {'action': 'delete', 'uuid': tx['uuid']},
      );
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _deleteEntireProfile() async {
    final profileName = _profile?['name']?.toString() ?? widget.initialName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Quick Tracker profile?'),
        content: Text(
          'This will permanently delete "$profileName", all of its income and expense entries, '
          'its Opening and Remaining Balances, and all synchronized Daily Expense records. '
          'Auto-sync for this profile will stop completely.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: guestExpenseRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete Permanently'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _mutating = true);
    try {
      await widget.postJson(
        '/api/v1/guest/profiles/${widget.profileUuid}/delete/',
        {},
      );
      final repo = widget.repository;
      if (repo != null) {
        await repo.deleteProfile(widget.profileUuid);
        await repo.purgeDeletedProfiles([widget.profileUuid]);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileName = _profile?['name']?.toString() ?? widget.initialName;
    final opening = _asInt(_profile?['openingBalance']);
    final totalIncome = _asInt(_profile?['totalIncome']);
    final totalExpense = _asInt(_profile?['totalExpense']);
    final remaining = _asInt(_profile?['remainingBalance']);

    return Scaffold(
      appBar: AppBar(
        title: Text(profileName),
        actions: [
          IconButton(
            tooltip: 'Delete profile permanently',
            onPressed: _mutating ? null : _deleteEntireProfile,
            icon: const Icon(Icons.delete_forever_outlined),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('Retry')),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  if (_mutating) const LinearProgressIndicator(minHeight: 2),
                  Card(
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
                                  color: remaining < 0
                                      ? const Color(0xFFFFD6D6)
                                      : Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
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
                                  value: formatMmk(opening),
                                  color: Theme.of(context).colorScheme.primary,
                                  icon: Icons.flag_outlined,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: GuestMetricTile(
                                  label: 'Income',
                                  value: formatMmk(totalIncome, showSign: true),
                                  color: guestIncomeGreen,
                                  icon: Icons.south_west_rounded,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: GuestMetricTile(
                                  label: 'Expenses',
                                  value: formatMmk(-totalExpense),
                                  color: guestExpenseRed,
                                  icon: Icons.north_east_rounded,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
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
                          onPressed: _mutating
                              ? null
                              : () => _openEntryDialog(defaultType: 'in'),
                          icon: const Icon(Icons.add_circle_outline),
                          label: const Text('Add Income (+)'),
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
                          onPressed: _mutating
                              ? null
                              : () => _openEntryDialog(defaultType: 'out'),
                          icon: const Icon(Icons.remove_circle_outline),
                          label: const Text('Add Expense (-)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Individual Entries',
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
                  if (_transactions.isEmpty)
                    const Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: Text('No entries recorded for this profile.'),
                        ),
                      ),
                    )
                  else
                    for (final tx in _transactions) _buildEntryTile(context, tx),
                ],
              ),
            ),
      floatingActionButton: _loading || _error != null
          ? null
          : FloatingActionButton.extended(
              onPressed: _mutating
                  ? null
                  : () => _openEntryDialog(defaultType: 'out'),
              icon: const Icon(Icons.add),
              label: const Text('Add Entry'),
            ),
    );
  }

  Widget _buildEntryTile(BuildContext context, Map<String, dynamic> tx) {
    final isIncome = tx['type'] == 'in';
    final amount = _asInt(tx['amount']);
    final color = isIncome ? guestIncomeGreen : guestExpenseRed;
    final note = tx['note']?.toString() ?? '';
    final dateStr = tx['transactionDate']?.toString() ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.1),
          foregroundColor: color,
          child: Icon(isIncome ? Icons.add_rounded : Icons.remove_rounded),
        ),
        title: Text(
          note.isNotEmpty ? note : (isIncome ? 'Money In' : 'Money Out'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text('$dateStr · ${isIncome ? 'Income' : 'Expense'}'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatMmk(isIncome ? amount : -amount, showSign: true),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'edit') {
                  _openEntryDialog(
                    defaultType: tx['type']?.toString() ?? 'out',
                    existing: tx,
                  );
                } else if (value == 'delete') {
                  _deleteEntry(tx);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
        onTap: () => _openEntryDialog(
          defaultType: tx['type']?.toString() ?? 'out',
          existing: tx,
        ),
      ),
    );
  }
}
