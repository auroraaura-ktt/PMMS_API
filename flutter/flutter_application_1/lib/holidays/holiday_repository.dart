import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';

import 'holiday_database.dart';
import 'holiday_dataset.dart';

class HolidayRepository {
  HolidayRepository({HolidayDatabase? database})
    : database = database ?? HolidayDatabase();

  static const datasetAsset = 'assets/data/myanmar_public_holidays.json';
  static const _datasetVersionKey = 'dataset_version';
  static const _generatedOnKey = 'generated_on';
  static const _datasetDetailsKey = 'dataset_details';
  static const _sourcesKey = 'sources';
  static const scheduledNotificationIdsKey = 'scheduled_notification_ids';

  final HolidayDatabase database;
  Future<void>? _initializing;

  Future<void> initialize({bool forceImport = false}) async {
    final activeInitialization = _initializing;
    if (activeInitialization != null) {
      await activeInitialization;
      if (!forceImport) return;
    }
    final initialization = _initialize(forceImport: forceImport);
    _initializing = initialization;
    try {
      await initialization;
    } finally {
      _initializing = null;
    }
  }

  Future<void> _initialize({required bool forceImport}) async {
    final dataset = HolidayDataset.fromJson(
      await rootBundle.loadString(datasetAsset),
    );
    final storedVersion = await _readMetadata(_datasetVersionKey);
    final storedGeneratedOn = await _readMetadata(_generatedOnKey);
    final isCurrent =
        storedVersion == dataset.version &&
        storedGeneratedOn == dataset.generatedOn;

    if (!forceImport && isCurrent) {
      await _ensureSettings();
      return;
    }

    final rows = dataset.holidays
        .map(
          (holiday) => HolidayRecordsCompanion.insert(
            id: holiday.id,
            year: holiday.year,
            startDate: Value(holiday.startDate),
            endDate: Value(holiday.endDate),
            nameEn: holiday.nameEn,
            nameMm: holiday.nameMm,
            status: holiday.status,
            category: holiday.category,
            sourceYear: holiday.sourceYear,
            sourceUrl: holiday.sourceUrl,
            dataQualityNote: Value(holiday.dataQualityNote),
          ),
        )
        .toList(growable: false);

    await database.transaction(() async {
      await database.delete(database.holidayRecords).go();
      await database.batch((batch) {
        batch.insertAll(database.holidayRecords, rows);
      });
      await _writeMetadata(_datasetVersionKey, dataset.version);
      await _writeMetadata(_generatedOnKey, dataset.generatedOn);
      await _writeMetadata(
        _datasetDetailsKey,
        jsonEncode({
          'country_name_en': dataset.countryNameEn,
          'country_name_mm': dataset.countryNameMm,
          'timezone': dataset.timezone,
          'coverage_years': dataset.coverageYears,
          'language_fields': dataset.languageFields,
          'notes': dataset.notes,
        }),
      );
      await _writeMetadata(
        _sourcesKey,
        jsonEncode(
          dataset.sources
              .map((source) => source.details)
              .toList(growable: false),
        ),
      );
      await _ensureSettings();
    });
  }

  Future<List<HolidayRecord>> getHolidays() =>
      (database.select(database.holidayRecords)..orderBy([
            (row) =>
                OrderingTerm(expression: row.startDate, mode: OrderingMode.asc),
            (row) => OrderingTerm(expression: row.nameEn),
          ]))
          .get();

  Future<HolidaySetting> getSettings() async {
    await _ensureSettings();
    return (database.select(
      database.holidaySettings,
    )..where((row) => row.id.equals(1))).getSingle();
  }

  Future<void> saveSettings({
    required bool remindersEnabled,
    required int reminderDaysBefore,
    required int reminderHour,
    required int reminderMinute,
  }) async {
    await (database.update(
      database.holidaySettings,
    )..where((row) => row.id.equals(1))).write(
      HolidaySettingsCompanion(
        remindersEnabled: Value(remindersEnabled),
        reminderDaysBefore: Value(reminderDaysBefore),
        reminderHour: Value(reminderHour),
        reminderMinute: Value(reminderMinute),
      ),
    );
  }

  Future<String?> getMetadata(String key) => _readMetadata(key);

  Future<List<Map<String, dynamic>>> getSources() async {
    final sourceJson = await _readMetadata(_sourcesKey);
    if (sourceJson == null) return const [];
    final decoded = jsonDecode(sourceJson);
    if (decoded is! List) {
      throw const FormatException('Stored holiday source data is invalid.');
    }
    return decoded
        .map((source) {
          if (source is! Map<String, dynamic>) {
            throw const FormatException('Stored holiday source is invalid.');
          }
          return source;
        })
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> getDatasetDetails() async {
    final detailsJson = await _readMetadata(_datasetDetailsKey);
    if (detailsJson == null) return const {};
    final decoded = jsonDecode(detailsJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Stored holiday dataset metadata is invalid.',
      );
    }
    return decoded;
  }

  Future<void> saveScheduledNotificationIds(List<int> ids) =>
      _writeMetadata(scheduledNotificationIdsKey, jsonEncode(ids));

  Future<void> _ensureSettings() async {
    final existing = await (database.select(
      database.holidaySettings,
    )..where((row) => row.id.equals(1))).getSingleOrNull();
    if (existing == null) {
      await database
          .into(database.holidaySettings)
          .insert(HolidaySettingsCompanion.insert());
    }
  }

  Future<String?> _readMetadata(String key) async {
    final row = await (database.select(
      database.holidayMetadata,
    )..where((metadata) => metadata.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> _writeMetadata(String key, String value) async {
    await database
        .into(database.holidayMetadata)
        .insertOnConflictUpdate(
          HolidayMetadataCompanion.insert(key: key, value: value),
        );
  }
}

final holidayRepository = HolidayRepository();
