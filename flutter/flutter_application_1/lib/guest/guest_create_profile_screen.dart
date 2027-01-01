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
  });

  final GuestRepository repository;
  final GuestSyncService? syncService;
  final GuestProfile? existingProfile;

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
  DateTime _autoSyncDate = dateOnly(DateTime.now().add(const Duration(days: 5)));

  bool get _isEditing => widget.existingProfile != null;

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
      widget.repository.getAutoSyncFrequencyDays(existing.uuid).then((days) {
        if (mounted) setState(() => _autoSyncFrequencyDays = days);
      });
      widget.repository.getAutoSyncDate(existing.uuid).then((savedDate) {
        if (mounted && savedDate != null) {
          setState(() => _autoSyncDate = dateOnly(savedDate));
        }
      });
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
