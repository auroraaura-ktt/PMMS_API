import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;

import 'holiday_database.dart';
import 'holiday_repository.dart';

class HolidayNotificationService {
  HolidayNotificationService(this.notifications);

  static const _channel = AndroidNotificationChannel(
    'public_holiday_reminders',
    'Public holiday reminders',
    description: 'Reminders for Myanmar public holidays',
    importance: Importance.defaultImportance,
  );

  final FlutterLocalNotificationsPlugin notifications;

  Future<bool> requestPermission() async {
    final android = notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }

    final ios = notifications
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }

    throw UnsupportedError(
      'Holiday reminders are supported on Android and iOS only.',
    );
  }

  Future<void> reschedule({
    required HolidayRepository repository,
    required List<HolidayRecord> holidays,
    required HolidaySetting settings,
  }) async {
    final oldIds = await _readScheduledIds(repository);
    for (final id in oldIds) {
      await notifications.cancel(id: id);
    }
    await repository.saveScheduledNotificationIds(const []);

    if (!settings.remindersEnabled) return;

    timezone_data.initializeTimeZones();
    final localTimezone = await FlutterTimezone.getLocalTimezone();
    timezone.setLocalLocation(timezone.getLocation(localTimezone.identifier));

    final android = notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(_channel);

    final now = timezone.TZDateTime.now(timezone.local);
    final scheduledIds = <int>{};
    for (final holiday in holidays) {
      if (holiday.startDate == null ||
          holiday.status == 'pending_date' ||
          (holiday.dataQualityNote?.trim().isNotEmpty ?? false)) {
        continue;
      }

      final holidayDate = holiday.startDate!;
      final reminderDate = DateTime.utc(
        holidayDate.year,
        holidayDate.month,
        holidayDate.day,
      ).subtract(Duration(days: settings.reminderDaysBefore));
      final scheduledDate = timezone.TZDateTime(
        timezone.local,
        reminderDate.year,
        reminderDate.month,
        reminderDate.day,
        settings.reminderHour,
        settings.reminderMinute,
      );
      if (!scheduledDate.isAfter(now)) continue;

      final id = _notificationId(holiday.id);
      if (!scheduledIds.add(id)) {
        throw StateError(
          'Holiday notification ID collision for ${holiday.id}.',
        );
      }

      await notifications.zonedSchedule(
        id: id,
        title: 'Myanmar public holiday',
        body: '${holiday.nameEn} — ${holiday.nameMm}',
        scheduledDate: scheduledDate,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'public_holiday_reminders',
            'Public holiday reminders',
            channelDescription: 'Reminders for Myanmar public holidays',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: jsonEncode({
          'type': 'public_holiday',
          'holiday_id': holiday.id,
        }),
      );
      await repository.saveScheduledNotificationIds(
        scheduledIds.toList(growable: false)..sort(),
      );
    }
  }

  Future<List<int>> _readScheduledIds(HolidayRepository repository) async {
    final value = await repository.getMetadata(
      HolidayRepository.scheduledNotificationIdsKey,
    );
    if (value == null) return const [];
    final decoded = jsonDecode(value);
    if (decoded is! List || decoded.any((id) => id is! int)) {
      throw const FormatException(
        'Stored holiday notification IDs are invalid.',
      );
    }
    return decoded.cast<int>();
  }

  int _notificationId(String holidayId) {
    var hash = 0x811c9dc5;
    for (final unit in holidayId.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return 0x40000000 | (hash & 0x3fffffff);
  }
}
