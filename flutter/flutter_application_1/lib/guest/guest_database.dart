import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'guest_database.g.dart';

class GuestProfiles extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get name => text()();
  IntColumn get openingBalance => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  TextColumn get lastSyncError => text().nullable()();
  DateTimeColumn get syncedAt => dateTime().nullable()();
  TextColumn get importedToUser => text().nullable()();
  DateTimeColumn get importedAt => dateTime().nullable()();
}

class GuestTransactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get profileUuid => text()();
  TextColumn get type => text()(); // 'in' or 'out'
  IntColumn get amount => integer()(); // positive integer MMK
  TextColumn get note => text().withDefault(const Constant(''))();
  DateTimeColumn get transactionDate => dateTime()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  TextColumn get lastSyncError => text().nullable()();
  DateTimeColumn get syncedAt => dateTime().nullable()();
  TextColumn get importedToUser => text().nullable()();
  DateTimeColumn get importedAt => dateTime().nullable()();
}

class GuestMetadata extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(tables: [GuestProfiles, GuestTransactions, GuestMetadata])
class GuestDatabase extends _$GuestDatabase {
  GuestDatabase() : super(driftDatabase(name: 'pmms_guest_tracker'));

  GuestDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_guest_tx_profile_date '
        'ON guest_transactions (profile_uuid, transaction_date);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_guest_tx_sync_status '
        'ON guest_transactions (sync_status);',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_guest_profiles_sync_status '
        'ON guest_profiles (sync_status);',
      );
    },
  );
}
