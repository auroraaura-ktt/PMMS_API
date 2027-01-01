import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'guest_database.dart';
import 'guest_models.dart';
import 'guest_repository.dart';
import 'guest_sync_service.dart';
import 'guest_widgets.dart';

class GuestCreateProfileScreen extends StatefulWidget {
  const GuestCreateProfileScreen({
    super.key,
    required this.repository,
    this.syncService,
    this.existingProfile,
    this.getJson,
  });

  final GuestRepository repository;
  final GuestSyncService? syncService;
  final GuestProfile? existingProfile;
  final GuestGetJson? getJson;

  @override
  State<GuestCreateProfileScreen> createState() =>
      _GuestCreateProfileScreenState();
}

class _GuestCreateProfileScreenState extends State<GuestCreateProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _openingBalanceController;
  bool _saving = false;
  String? _error;
  int _autoSyncFrequencyDays = 5;
  DateTime _autoSyncDate = dateOnly(
    DateTime.now().add(const Duration(days: 5)),
  );
  List<Map<String, dynamic>> _months = const [];
  List<Map<String, dynamic>> _mainBalances = const [];
  int? _selectedMonthId;
  int? _selectedMainBalanceId;
  String? _mainBalanceLoadError;

  bool get _isEditing => widget.existingProfile != null;

  List<Map<String, dynamic>> get _balancesForSelectedMonth {
    final selectedMonth = _months
        .where((month) => month['id'] == _selectedMonthId)
        .firstOrNull;
    final balanceId = selectedMonth?['balanceId'];
    if (balanceId is! int) return const [];
    return _mainBalances
        .where((balance) => balance['id'] == balanceId)
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.existingProfile?.name ?? '',
    );
    final initialBalance = widget.existingProfile?.openingBalance ?? 0;
    _openingBalanceController = TextEditingController(
      text: initialBalance == 0 ? '' : initialBalance.toString(),
    );
    final existing = widget.existingProfile;
    if (existing != null) {
      widget.repository.getMainBalanceId(existing.uuid).then((balanceId) {
        if (mounted) setState(() => _selectedMainBalanceId = balanceId);
      });
      widget.repository.getAutoSyncFrequencyDays(existing.uuid).then((days) {
        if (mounted) setState(() => _autoSyncFrequencyDays = days);
      });
      widget.repository.getAutoSyncDate(existing.uuid).then((savedDate) {
        if (mounted && savedDate != null) {
          setState(() => _autoSyncDate = dateOnly(savedDate));
        }
      });
    }
    final loadBalances = widget.getJson;
    if (loadBalances != null) {
      unawaited(_loadMainBalances(loadBalances));
    }
  }

  Future<void> _loadMainBalances(GuestGetJson getJson) async {
    try {
      final response = await getJson('/api/v1/dashboard/');
      final allMonths = (response['months'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
      final availableBalanceIds = allMonths
          .map((month) => month['balanceId'])
          .whereType<int>()
          .toSet();
      final balances = (response['balances'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .where((balance) => availableBalanceIds.contains(balance['id']))
          .toList(growable: false);
      final balancesById = {
        for (final balance in balances) balance['id'] as int: balance,
      };
      final months = allMonths
          .where((month) => balancesById.containsKey(month['balanceId']))
          .toList(growable: false);
      final existingUuid = widget.existingProfile?.uuid;
      final savedBalanceId = existingUuid == null
          ? null
          : await widget.repository.getMainBalanceId(existingUuid);
      final savedMonthId = existingUuid == null
          ? null
          : await widget.repository.getMainBalanceMonthId(existingUuid);
      final selectedMonth =
          months.where((month) => month['id'] == savedMonthId).firstOrNull ??
          mainBalanceMonthFor(months, balanceId: savedBalanceId) ??
          mainBalanceMonthFor(months);
      if (!mounted) return;
      setState(() {
        _months = months;
        _mainBalances = balances;
        _selectedMonthId = selectedMonth?['id'] as int?;
        _selectedMainBalanceId = selectedMonth?['balanceId'] as int?;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _mainBalanceLoadError = error.toString());
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _openingBalanceController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final name = _nameController.text;
      final rawBalance = _openingBalanceController.text.trim().replaceAll(
        ',',
        '',
      );
      final openingBalance = rawBalance.isEmpty ? 0 : int.parse(rawBalance);

      late final GuestProfile saved;
      if (_isEditing) {
        final existing = widget.existingProfile!;
        await widget.repository.updateProfile(
          uuid: existing.uuid,
          name: name,
          openingBalance: openingBalance,
        );
        saved =
            await widget.repository.getProfileByUuid(existing.uuid) ?? existing;
      } else {
        saved = await widget.repository.createProfile(
          name: name,
          openingBalance: openingBalance,
        );
      }
      await widget.repository.setAutoSyncFrequencyDays(
        saved.uuid,
        _autoSyncFrequencyDays,
      );
      await widget.repository.setAutoSyncDate(saved.uuid, _autoSyncDate);
      await widget.repository.setMainBalanceId(
        saved.uuid,
        _selectedMainBalanceId,
      );
      await widget.repository.setMainBalanceMonthId(
        saved.uuid,
        _selectedMonthId,
      );

      // Save locally first; sync runs asynchronously without blocking offline use.
      final sync = widget.syncService;
      if (sync != null) {
        unawaited(sync.syncIfPending());
      }

      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Profile' : 'Create Profile'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const GuestModeBanner(),
                    const SizedBox(height: 16),
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _isEditing
                                  ? 'Update profile details'
                                  : 'New offline money profile',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Each profile keeps its own separate transactions and MMK balance. Profile names do not need to be unique.',
                              style: TextStyle(
                                fontSize: 13,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 20),
                            TextFormField(
                              controller: _nameController,
                              textCapitalization: TextCapitalization.words,
                              autofocus: !_isEditing,
                              decoration: const InputDecoration(
                                labelText: 'Profile Name *',
                                hintText: 'e.g. Daily Cash, Trip Fund, Shop',
                                prefixIcon: Icon(Icons.folder_outlined),
                              ),
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) {
                                  return 'Please enter a profile name.';
                                }
                                if (value.length > 120) {
                                  return 'Profile name must be 120 characters or less.';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _openingBalanceController,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[\d,-]'),
                                ),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Opening Balance (MMK)',
                                hintText: 'Optional (defaults to 0)',
                                prefixIcon: Icon(
                                  Icons.account_balance_wallet_outlined,
                                ),
                                suffixText: 'MMK',
                                helperText:
                                    'Not counted as an income transaction.',
                              ),
                              validator: (value) {
                                final cleaned = (value ?? '').trim().replaceAll(
                                  ',',
                                  '',
                                );
                                if (cleaned.isEmpty) return null;
                                final parsed = int.tryParse(cleaned);
                                if (parsed == null) {
                                  return 'Enter a whole number in MMK.';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            if (widget.getJson != null) ...[
                              DropdownButtonFormField<int>(
                                initialValue: _selectedMonthId,
                                decoration: const InputDecoration(
                                  labelText: 'Budget Month',
                                  helperText: 'Choose the month for this profile’s Daily Expense import.',
                                  prefixIcon: Icon(
                                    Icons.calendar_month_outlined,
                                  ),
                                ),
                                items: _months
                                    .map(
                                      (month) => DropdownMenuItem<int>(
                                        value: month['id'] as int,
                                        child: Text(
                                          month['monthLabel']?.toString() ??
                                              '${month['month']}/${month['year']}',
                                        ),
                                      ),
                                    )
                                    .toList(growable: false),
                                onChanged: (value) {
                                  final month = _months
                                      .where((item) => item['id'] == value)
                                      .firstOrNull;
                                  setState(() {
                                    _selectedMonthId = value;
                                    _selectedMainBalanceId =
                                        month?['balanceId'] as int?;
                                  });
                                },
                                validator: (value) =>
                                    _months.isNotEmpty && value == null
                                    ? 'Choose a budget month.'
                                    : null,
                              ),
                              const SizedBox(height: 16),
                              DropdownButtonFormField<int>(
                                initialValue: _selectedMainBalanceId,
                                decoration: const InputDecoration(
                                  labelText: 'Main Balance',
                                  helperText: 'The selected wallet receives this profile’s live Daily Expense total.',
                                  prefixIcon: Icon(
                                    Icons.account_balance_outlined,
                                  ),
                                ),
                                items: _balancesForSelectedMonth
                                    .map(
                                      (balance) => DropdownMenuItem<int>(
                                        value: balance['id'] as int,
                                        child: Text(
                                          balance['name']?.toString() ??
                                              'Main Balance',
                                        ),
                                      ),
                                    )
                                    .toList(growable: false),
                                onChanged: (value) => setState(
                                  () => _selectedMainBalanceId = value,
                                ),
                                validator: (value) =>
                                    _balancesForSelectedMonth.isNotEmpty &&
                                        value == null
                                    ? 'Choose a Main Balance.'
                                    : null,
                              ),
                              if (_months.isEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _mainBalanceLoadError == null
                                      ? 'Create a Main Balance with a monthly budget before importing this profile.'
                                      : 'Main Balances could not be loaded. The profile can still be saved offline and imported later.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 16),
                            ],
                            DropdownButtonFormField<int>(
                              initialValue: _autoSyncFrequencyDays,
                              decoration: const InputDecoration(
                                labelText: 'Automatic Main Balance sync',
                                helperText: 'Quick Tracker stays available offline and updates the Main Balance at this frequency after sign-in.',
                                prefixIcon: Icon(Icons.sync_outlined),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 1,
                                  child: Text('Every day'),
                                ),
                                DropdownMenuItem(
                                  value: 2,
                                  child: Text('Every 2 days'),
                                ),
                                DropdownMenuItem(
                                  value: 3,
                                  child: Text('Every 3 days'),
                                ),
                                DropdownMenuItem(
                                  value: 4,
                                  child: Text('Every 4 days'),
                                ),
                                DropdownMenuItem(
                                  value: 5,
                                  child: Text('Every 5 days (default)'),
                                ),
                                DropdownMenuItem(
                                  value: 7,
                                  child: Text('Every week'),
                                ),
                                DropdownMenuItem(
                                  value: 14,
                                  child: Text('Every 2 weeks'),
                                ),
                                DropdownMenuItem(
                                  value: 30,
                                  child: Text('Every 30 days'),
                                ),
                              ],
                              onChanged: (value) {
                                if (value != null) {
                                  setState(
                                    () => _autoSyncFrequencyDays = value,
                                  );
                                }
                              },
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final now = dateOnly(DateTime.now());
                                final initial = _autoSyncDate.isBefore(now)
                                    ? now
                                    : _autoSyncDate;
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate: initial,
                                  firstDate: now.subtract(
                                    const Duration(days: 365),
                                  ),
                                  lastDate: now.add(
                                    const Duration(days: 365 * 5),
                                  ),
                                );
                                if (picked != null && mounted) {
                                  setState(
                                    () => _autoSyncDate = dateOnly(picked),
                                  );
                                }
                              },
                              icon: const Icon(Icons.calendar_today_outlined),
                              label: Text(
                                'Auto-sync date: ${formatDateDisplay(_autoSyncDate)}',
                              ),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 14),
                              Text(
                                _error!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ],
                            const SizedBox(height: 24),
                            FilledButton.icon(
                              onPressed: _saving ? null : _save,
                              icon: _saving
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Icon(
                                      _isEditing
                                          ? Icons.save_outlined
                                          : Icons.add_circle_outline,
                                    ),
                              label: Text(
                                _saving
                                    ? 'Saving…'
                                    : _isEditing
                                    ? 'Save Changes'
                                    : 'Create Profile',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
