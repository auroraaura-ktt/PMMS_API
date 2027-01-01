import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'guest_database.dart';
import 'guest_models.dart';
import 'guest_repository.dart';
import 'guest_sync_service.dart';
import 'guest_widgets.dart';

class GuestTransactionFormScreen extends StatefulWidget {
  const GuestTransactionFormScreen({
    super.key,
    required this.repository,
    required this.profileUuid,
    required this.initialType,
    this.syncService,
    this.existingTransaction,
  });

  final GuestRepository repository;
  final GuestSyncService? syncService;
  final String profileUuid;
  final String initialType; // 'in' or 'out'
  final GuestTransaction? existingTransaction;

  @override
  State<GuestTransactionFormScreen> createState() =>
      _GuestTransactionFormScreenState();
}

class _GuestTransactionFormScreenState
    extends State<GuestTransactionFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late String _type;
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late DateTime _selectedDate;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.existingTransaction != null;
  bool get _isIncome => _type == 'in';

  @override
  void initState() {
    super.initState();
    _type = widget.existingTransaction?.type ?? widget.initialType;
    _amountController = TextEditingController(
      text: widget.existingTransaction?.amount.toString() ?? '',
    );
    _noteController = TextEditingController(
      text: widget.existingTransaction?.note ?? '',
    );
    _selectedDate = dateOnly(
      widget.existingTransaction?.transactionDate ?? DateTime.now(),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = dateOnly(picked));
    }
  }

  Future<void> _save({bool continueAdding = false}) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final amount = int.parse(
        _amountController.text.trim().replaceAll(',', ''),
      );
      final note = _noteController.text.trim();

      if (_isEditing) {
        await widget.repository.updateTransaction(
          uuid: widget.existingTransaction!.uuid,
          type: _type,
          amount: amount,
          note: note,
          transactionDate: _selectedDate,
        );
      } else {
        await widget.repository.addTransaction(
          profileUuid: widget.profileUuid,
          type: _type,
          amount: amount,
          note: note,
          transactionDate: _selectedDate,
        );
      }

      // Trigger non-blocking background sync after saving locally.
      final sync = widget.syncService;
      if (sync != null) {
        unawaited(sync.syncIfPending());
      }

      if (!mounted) return;
      if (continueAdding && !_isEditing) {
        _amountController.clear();
        _noteController.clear();
        _formKey.currentState?.reset();
        setState(() {
          _selectedDate = dateOnly(DateTime.now());
          _saving = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Saved. You can enter another transaction.'),
          ),
        );
        return;
      }
      Navigator.of(context).pop(true);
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
    final accent = _isIncome ? guestIncomeGreen : guestExpenseRed;
    final title = _isEditing
        ? (_isIncome ? 'Edit Money In (+)' : 'Edit Money Out (-)')
        : (_isIncome ? 'Money In (+)' : 'Money Out (-)');

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Form(
                key: _formKey,
                child: Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_isEditing) ...[
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(
                                value: 'in',
                                icon: Icon(Icons.add_circle_outline),
                                label: Text('Money In (+)'),
                              ),
                              ButtonSegment(
                                value: 'out',
                                icon: Icon(Icons.remove_circle_outline),
                                label: Text('Money Out (-)'),
                              ),
                            ],
                            selected: {_type},
                            onSelectionChanged: (values) {
                              setState(() => _type = values.first);
                            },
                          ),
                          const SizedBox(height: 18),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _isIncome
                                    ? Icons.south_west_rounded
                                    : Icons.north_east_rounded,
                                color: accent,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                _isIncome
                                    ? 'Adds money to this profile balance'
                                    : 'Deducts money from this profile balance',
                                style: TextStyle(
                                  color: accent,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        TextFormField(
                          controller: _amountController,
                          autofocus: !_isEditing,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[\d,]')),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Amount (MMK) *',
                            hintText: 'e.g. 15000',
                            prefixIcon: Icon(Icons.payments_outlined),
                            suffixText: 'MMK',
                          ),
                          validator: (value) {
                            final cleaned = (value ?? '').trim().replaceAll(
                              ',',
                              '',
                            );
                            if (cleaned.isEmpty) {
                              return 'Please enter an amount.';
                            }
                            final parsed = int.tryParse(cleaned);
                            if (parsed == null || parsed <= 0) {
                              return 'Enter a positive whole number in MMK.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: _pickDate,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Transaction Date *',
                              prefixIcon: Icon(Icons.calendar_today_outlined),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(formatDateDisplay(_selectedDate)),
                                const Icon(
                                  Icons.edit_calendar_outlined,
                                  size: 18,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _noteController,
                          maxLength: 255,
                          decoration: const InputDecoration(
                            labelText: 'Note (optional)',
                            hintText: 'e.g. Lunch, Salary, Taxi',
                            prefixIcon: Icon(Icons.note_alt_outlined),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        if (_isEditing)
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.white,
                            ),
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
                                : const Icon(Icons.save_outlined),
                            label: Text(_saving ? 'Saving?' : 'Save changes'),
                          )
                        else
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _saving
                                      ? null
                                      : () => _save(continueAdding: true),
                                  icon: const Icon(Icons.add_circle_outline),
                                  label: Text(
                                    _saving ? 'Saving?' : 'Save and continue',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: accent,
                                    foregroundColor: Colors.white,
                                  ),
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
                                      : const Icon(Icons.save_outlined),
                                  label: Text(
                                    _saving ? 'Saving?' : 'Save and exit',
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
