import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'holiday_database.dart';
import 'holiday_notifications.dart';
import 'holiday_repository.dart';

class PublicHolidaysScreen extends StatefulWidget {
  const PublicHolidaysScreen({super.key, required this.notifications});

  final FlutterLocalNotificationsPlugin notifications;

  @override
  State<PublicHolidaysScreen> createState() => _PublicHolidaysScreenState();
}

class _PublicHolidaysScreenState extends State<PublicHolidaysScreen> {
  final HolidayRepository _repository = holidayRepository;
  late final HolidayNotificationService _notificationService =
      HolidayNotificationService(widget.notifications);
  _HolidayScreenData? _data;
  Object? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool forceImport = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _repository.initialize(forceImport: forceImport);
      final holidays = await _repository.getHolidays();
      final settings = await _repository.getSettings();
      final sources = await _repository.getSources();
      final generatedOn = await _repository.getMetadata('generated_on');
      final datasetDetails = await _repository.getDatasetDetails();
      if (settings.remindersEnabled) {
        await _notificationService.reschedule(
          repository: _repository,
          holidays: holidays,
          settings: settings,
        );
      }
      if (!mounted) return;
      setState(() {
        _data = _HolidayScreenData(
          holidays: holidays,
          settings: settings,
          sources: sources,
          generatedOn: generatedOn,
          datasetDetails: datasetDetails,
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _setRemindersEnabled(bool enabled) async {
    if (_busy || _data == null) return;
    setState(() => _busy = true);
    try {
      if (enabled && !await _notificationService.requestPermission()) {
        _showMessage(
          'Notification permission was not granted. Reminders remain off.',
        );
        return;
      }
      final settings = _data!.settings;
      await _repository.saveSettings(
        remindersEnabled: enabled,
        reminderDaysBefore: settings.reminderDaysBefore,
        reminderHour: settings.reminderHour,
        reminderMinute: settings.reminderMinute,
      );
      final updated = await _repository.getSettings();
      await _notificationService.reschedule(
        repository: _repository,
        holidays: _data!.holidays,
        settings: updated,
      );
      if (mounted) {
        setState(() {
          _data = _data!.copyWith(settings: updated);
        });
      }
    } catch (error) {
      _showMessage('Could not update holiday reminders: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateReminder({int? daysBefore, TimeOfDay? time}) async {
    if (_busy || _data == null) return;
    setState(() => _busy = true);
    try {
      final settings = _data!.settings;
      await _repository.saveSettings(
        remindersEnabled: settings.remindersEnabled,
        reminderDaysBefore: daysBefore ?? settings.reminderDaysBefore,
        reminderHour: time?.hour ?? settings.reminderHour,
        reminderMinute: time?.minute ?? settings.reminderMinute,
      );
      final updated = await _repository.getSettings();
      await _notificationService.reschedule(
        repository: _repository,
        holidays: _data!.holidays,
        settings: updated,
      );
      if (mounted) {
        setState(() {
          _data = _data!.copyWith(settings: updated);
        });
      }
    } catch (error) {
      _showMessage('Could not update holiday reminders: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickReminderTime() async {
    if (_data == null) return;
    final settings = _data!.settings;
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: settings.reminderHour,
        minute: settings.reminderMinute,
      ),
    );
    if (selected != null) await _updateReminder(time: selected);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Myanmar public holidays'),
      actions: [
        IconButton(
          tooltip: 'Reload bundled holiday data',
          onPressed: _loading || _busy ? null : () => _load(forceImport: true),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? _LoadError(error: _error!, onRetry: _load)
        : _data == null
        ? const Center(child: Text('Holiday data is unavailable.'))
        : _buildContent(_data!),
  );

  Widget _buildContent(_HolidayScreenData data) {
    final records = [...data.holidays]
      ..sort((a, b) {
        final aDate = a.startDate;
        final bDate = b.startDate;
        if (aDate == null) return bDate == null ? 0 : 1;
        if (bDate == null) return -1;
        return aDate.compareTo(bDate);
      });
    final grouped = <int, List<HolidayRecord>>{};
    for (final record in records) {
      grouped.putIfAbsent(record.year, () => []).add(record);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Offline holiday list',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'The ${data.datasetDetails['country_name_en'] ?? 'Myanmar'} '
                  '(${data.datasetDetails['country_name_mm'] ?? 'မြန်မာ'}) '
                  'bilingual dataset is stored in a separate '
                  'local database. It does not change or access your PMMS '
                  'financial records.',
                ),
                if (data.generatedOn != null) ...[
                  const SizedBox(height: 8),
                  Text('Dataset prepared ${data.generatedOn}'),
                ],
                const SizedBox(height: 8),
                Text(
                  'Updates to the holiday list require a new bundled dataset. '
                  'Unconfirmed dates and records with a data-quality warning '
                  'are not scheduled.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Text(
                  'The dataset does not include a redistribution license. '
                  'Verify usage rights before publishing the app.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                for (final note
                    in (data.datasetDetails['notes'] as List? ?? const []))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      note.toString(),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Holiday reminders'),
                subtitle: const Text(
                  'Schedule one local reminder for each eligible holiday.',
                ),
                value: data.settings.remindersEnabled,
                onChanged: _busy ? null : _setRemindersEnabled,
              ),
              if (data.settings.remindersEnabled) ...[
                const Divider(height: 1),
                ListTile(
                  title: const Text('Remind me'),
                  subtitle: const Text('Before the holiday starts'),
                  trailing: DropdownButton<int>(
                    value: data.settings.reminderDaysBefore,
                    onChanged: _busy
                        ? null
                        : (value) {
                            if (value != null) {
                              unawaited(_updateReminder(daysBefore: value));
                            }
                          },
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('Same day')),
                      DropdownMenuItem(value: 1, child: Text('1 day before')),
                      DropdownMenuItem(value: 3, child: Text('3 days before')),
                      DropdownMenuItem(value: 7, child: Text('7 days before')),
                    ],
                  ),
                ),
                ListTile(
                  title: const Text('Reminder time'),
                  subtitle: const Text('Uses the device local timezone'),
                  trailing: TextButton(
                    onPressed: _busy ? null : _pickReminderTime,
                    child: Text(
                      TimeOfDay(
                        hour: data.settings.reminderHour,
                        minute: data.settings.reminderMinute,
                      ).format(context),
                    ),
                  ),
                ),
              ],
              if (_busy) const LinearProgressIndicator(minHeight: 2),
            ],
          ),
        ),
        for (final year in grouped.keys)
          Card(
            child: ExpansionTile(
              initiallyExpanded: year == DateTime.now().year,
              title: Text('$year holidays (${grouped[year]!.length})'),
              children: [
                for (final holiday in grouped[year]!)
                  _HolidayTile(holiday: holiday),
              ],
            ),
          ),
        Card(
          child: ExpansionTile(
            title: const Text('Data sources'),
            children: [
              for (final source in data.sources)
                ListTile(
                  title: Text('${source['publisher']} (${source['year']})'),
                  subtitle: SelectableText(source['url'] as String),
                ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            'Holiday records are shown with their reported status and source. '
            'Check the cited government notice for the latest changes.',
          ),
        ),
      ],
    );
  }
}

class _HolidayTile extends StatelessWidget {
  const _HolidayTile({required this.holiday});

  final HolidayRecord holiday;

  @override
  Widget build(BuildContext context) {
    final status = switch (holiday.status) {
      'pending_date' => 'Date pending',
      'reported_announced' => 'Reported announcement',
      _ => 'Published',
    };
    return ListTile(
      leading: Icon(
        holiday.status == 'pending_date'
            ? Icons.pending_actions
            : Icons.event_available,
      ),
      title: Text('${holiday.nameEn}\n${holiday.nameMm}'),
      subtitle: Text(
        '${_formatDateRange(holiday.startDate, holiday.endDate)} · $status'
        '${holiday.dataQualityNote == null ? '' : '\n${holiday.dataQualityNote}'}',
      ),
      isThreeLine: holiday.dataQualityNote != null,
    );
  }

  String _formatDateRange(DateTime? start, DateTime? end) {
    if (start == null || end == null) return 'Date to be announced';
    if (start == end) return _formatDate(start);
    return '${_formatDate(start)} – ${_formatDate(end)}';
  }

  String _formatDate(DateTime date) {
    const months = [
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
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 40),
          const SizedBox(height: 12),
          Text('Could not load holiday data: $error'),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

class _HolidayScreenData {
  const _HolidayScreenData({
    required this.holidays,
    required this.settings,
    required this.sources,
    required this.generatedOn,
    required this.datasetDetails,
  });

  final List<HolidayRecord> holidays;
  final HolidaySetting settings;
  final List<Map<String, dynamic>> sources;
  final String? generatedOn;
  final Map<String, dynamic> datasetDetails;

  _HolidayScreenData copyWith({HolidaySetting? settings}) => _HolidayScreenData(
    holidays: holidays,
    settings: settings ?? this.settings,
    sources: sources,
    generatedOn: generatedOn,
    datasetDetails: datasetDetails,
  );
}
