import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'holiday_database.g.dart';

class HolidayRecords extends Table {
  TextColumn get id => text()();
  IntColumn get year => integer()();
  DateTimeColumn get startDate => dateTime().nullable()();
  DateTimeColumn get endDate => dateTime().nullable()();
  TextColumn get nameEn => text()();
  TextColumn get nameMm => text()();
  TextColumn get status => text()();
  TextColumn get category => text()();
  IntColumn get sourceYear => integer()();
  TextColumn get sourceUrl => text()();
  TextColumn get dataQualityNote => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class HolidaySettings extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  BoolColumn get remindersEnabled =>
      boolean().withDefault(const Constant(false))();
  IntColumn get reminderDaysBefore =>
      integer().withDefault(const Constant(1))();
  IntColumn get reminderHour => integer().withDefault(const Constant(9))();
  IntColumn get reminderMinute => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class HolidayMetadata extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(tables: [HolidayRecords, HolidaySettings, HolidayMetadata])
class HolidayDatabase extends _$HolidayDatabase {
  HolidayDatabase() : super(driftDatabase(name: 'pmms_public_holidays'));

  @override
  int get schemaVersion => 1;
}
