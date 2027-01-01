import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pmms_flutter/guest/guest_database.dart';
import 'package:pmms_flutter/guest/guest_create_profile_screen.dart';
import 'package:pmms_flutter/guest/guest_models.dart';
import 'package:pmms_flutter/guest/guest_repository.dart';
import 'package:pmms_flutter/guest/guest_sync_service.dart';
import 'package:pmms_flutter/main.dart';

void main() {
  group('GuestRepository offline storage & calculations', () {
    late GuestDatabase db;
    late GuestRepository repo;

    setUp(() {
      db = GuestDatabase.forTesting(NativeDatabase.memory());
      repo = GuestRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'creates profiles with and without opening balance and duplicate names',
      () async {
        final p1 = await repo.createProfile(
          name: 'Daily Cash',
          openingBalance: 50000,
        );
        final p2 = await repo.createProfile(name: 'Daily Cash');

        expect(p1.uuid, isNot(equals(p2.uuid)));
        expect(p1.openingBalance, 50000);
        expect(p2.openingBalance, 0);
        expect(p1.syncStatus, 'pending');

        final summaries = await repo.getProfileSummaries();
        expect(summaries.length, 2);
        // Opening balance must NOT be treated as an income transaction.
        final s1 = summaries.firstWhere((s) => s.profile.uuid == p1.uuid);
        expect(s1.totalIncome, 0);
        expect(s1.totalExpense, 0);
        expect(s1.remainingBalance, 50000);
      },
    );

    test('stores the chosen Main Balance for the next import', () async {
      final profile = await repo.createProfile(name: 'Travel');
      await repo.setMainBalanceId(profile.uuid, 42);
      await repo.setMainBalanceMonthId(profile.uuid, 84);

      expect(await repo.getMainBalanceId(profile.uuid), 42);
      expect(await repo.getMainBalanceMonthId(profile.uuid), 84);
      await repo.setMainBalanceId(profile.uuid, null);
      await repo.setMainBalanceMonthId(profile.uuid, null);
      expect(await repo.getMainBalanceId(profile.uuid), isNull);
      expect(await repo.getMainBalanceMonthId(profile.uuid), isNull);
    });

    test('selects the current month from the chosen Main Balance', () {
      final months = [
        {'id': 42, 'balanceId': 7, 'year': 2026, 'month': 11},
        {'id': 43, 'balanceId': 7, 'year': 2026, 'month': 12},
        {'id': 44, 'balanceId': 8, 'year': 2026, 'month': 12},
      ];

      expect(
        mainBalanceMonthFor(
          months,
          balanceId: 7,
          now: DateTime(2026, 12, 12),
        )?['id'],
        43,
      );
      expect(
        mainBalanceMonthFor(
          months,
          balanceId: 8,
          now: DateTime(2026, 12, 12),
        )?['id'],
        44,
      );
      expect(
        mainBalanceMonthFor(
          months,
          balanceId: 7,
          selectedMonthId: 42,
          now: DateTime(2026, 12, 12),
        )?['id'],
        42,
      );
    });

    test('records multiple same-day transactions, calculates balance, allows negative, edit & delete', () async {
      final profile = await repo.createProfile(
        name: 'Shop',
        openingBalance: 10000,
      );
      final day = DateTime(2026, 12, 27);

      final in1 = await repo.addTransaction(
        profileUuid: profile.uuid,
        type: 'in',
        amount: 20000,
        note: 'Sale 1',
        transactionDate: day,
      );
      await repo.addTransaction(
        profileUuid: profile.uuid,
        type: 'in',
        amount: 5000,
        note: 'Sale 2',
        transactionDate: day,
      );
      final out1 = await repo.addTransaction(
        profileUuid: profile.uuid,
        type: 'out',
        amount: 30000,
        note: 'Stock',
        transactionDate: day,
      );
      final out2 = await repo.addTransaction(
        profileUuid: profile.uuid,
        type: 'out',
        amount: 10000,
        note: 'Delivery',
        transactionDate: day,
      );

      var summary = (await repo.getProfileSummary(profile.uuid))!;
      expect(summary.totalIncome, 25000);
      expect(summary.totalExpense, 40000);
      // 10000 + 25000 - 40000 = -5000 (negative balances allowed)
      expect(summary.remainingBalance, -5000);

      // Edit transaction updates balance immediately.
      await repo.updateTransaction(
        uuid: out1.uuid,
        type: 'out',
        amount: 12000,
        note: 'Stock adjusted',
        transactionDate: day,
      );
      summary = (await repo.getProfileSummary(profile.uuid))!;
      expect(summary.remainingBalance, 10000 + 25000 - 22000);

      // Soft-delete transaction updates balance immediately & keeps row for sync.
      await repo.deleteTransaction(out2.uuid);
      summary = (await repo.getProfileSummary(profile.uuid))!;
      expect(summary.remainingBalance, 10000 + 25000 - 12000);
      final unsynced = await repo.getUnsyncedTransactions();
      expect(
        unsynced.any((t) => t.uuid == out2.uuid && t.deletedAt != null),
        isTrue,
      );

      // Grouping by date.
      final activeTxs = await repo.getTransactionsForProfile(profile.uuid);
      final groups = groupTransactionsByDate(activeTxs);
      expect(groups.length, 1);
      expect(groups.first.transactions.length, 3);
      expect(groups.first.transactions.first.uuid, in1.uuid);
    });
  });

  testWidgets('choosing a budget month updates its Main Balance', (
    tester,
  ) async {
    final db = GuestDatabase.forTesting(NativeDatabase.memory());
    final repository = GuestRepository(database: db);
    addTearDown(db.close);

    await tester.pumpWidget(
      MaterialApp(
        home: GuestCreateProfileScreen(
          repository: repository,
          getJson: (_) async => {
            'months': [
              {
                'id': 54,
                'year': 2026,
                'month': 12,
                'monthLabel': 'December 2026',
                'balanceId': 8,
              },
              {
                'id': 53,
                'year': 2026,
                'month': 11,
                'monthLabel': 'November 2026',
                'balanceId': 7,
              },
            ],
            'balances': [
              {'id': 8, 'name': 'December Wallet'},
              {'id': 7, 'name': 'November Wallet'},
            ],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final dropdowns = find.byType(DropdownButtonFormField<int>);
    expect(
      tester.widget<DropdownButtonFormField<int>>(dropdowns.at(0)).initialValue,
      54,
    );
    expect(
      tester.widget<DropdownButtonFormField<int>>(dropdowns.at(1)).initialValue,
      8,
    );

    await tester.tap(dropdowns.at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('November 2026').last);
    await tester.pumpAndSettle();

    expect(
      tester.widget<DropdownButtonFormField<int>>(dropdowns.at(1)).initialValue,
      7,
    );
    await tester.ensureVisible(dropdowns.at(1));
    await tester.pumpAndSettle();
    await tester.tap(dropdowns.at(1));
    await tester.pumpAndSettle();
    expect(find.text('November Wallet'), findsNWidgets(2));
    expect(find.text('December Wallet'), findsNothing);
  });

  group('GuestSyncService offline, failure, and idempotent retry', () {
    late GuestDatabase db;
    late GuestRepository repo;

    setUp(() {
      db = GuestDatabase.forTesting(NativeDatabase.memory());
      repo = GuestRepository(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'stays pending when offline, marks failed on HTTP 500, syncs on retry',
      () async {
        final profile = await repo.createProfile(
          name: 'Offline Test',
          openingBalance: 1000,
        );
        final tx = await repo.addTransaction(
          profileUuid: profile.uuid,
          type: 'in',
          amount: 5000,
          note: 'Cash',
          transactionDate: DateTime(2026, 12, 27),
        );

        // 1) Offline
        final offlineSync = GuestSyncService(
          repository: repo,
          baseUri: Uri.parse('https://example.test/'),
          client: MockClient(
            (_) async => throw const SocketException('offline'),
          ),
        );
        final r1 = await offlineSync.syncNow();
        expect(r1.state, GuestSyncState.offline);
        expect((await repo.getUnsyncedProfiles()).single.syncStatus, 'pending');
        expect(
          (await repo.getUnsyncedTransactions()).single.syncStatus,
          'pending',
        );

        // 2) Server failure (500)
        final failingSync = GuestSyncService(
          repository: repo,
          baseUri: Uri.parse('https://example.test/'),
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/guest/register/') {
              return http.Response(jsonEncode({'guestToken': 'tok-123'}), 201);
            }
            return http.Response(jsonEncode({'error': 'Server error'}), 500);
          }),
        );
        final r2 = await failingSync.syncNow();
        expect(r2.state, GuestSyncState.syncFailed);
        expect((await repo.getUnsyncedProfiles()).single.syncStatus, 'failed');

        // 3) Retry succeeds and marks records synced only after server confirmation.
        final okSync = GuestSyncService(
          repository: repo,
          baseUri: Uri.parse('https://example.test/'),
          client: MockClient((request) async {
            if (request.url.path == '/api/v1/guest/sync/') {
              return http.Response(
                jsonEncode({
                  'ok': true,
                  'syncedProfileUuids': [profile.uuid],
                  'syncedTransactionUuids': [tx.uuid],
                  'failedProfiles': [],
                  'failedTransactions': [],
                }),
                200,
              );
            }
            return http.Response('{}', 404);
          }),
        );
        final r3 = await okSync.syncNow();
        expect(r3.state, GuestSyncState.synced);
        expect(await repo.getUnsyncedProfiles(), isEmpty);
        expect(await repo.getUnsyncedTransactions(), isEmpty);
      },
    );
  });

  testWidgets(
    'HomeScreen and LoginScreen show Quick Offline Money Tracker entry',
    (tester) async {
      final db = GuestDatabase.forTesting(NativeDatabase.memory());
      final repository = GuestRepository(database: db);
      final syncService = GuestSyncService(
        repository: repository,
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      addTearDown(() async {
        syncService.stopAutoRetry();
        await db.close();
      });
      var tappedHome = false;
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            onLogin: () {},
            onRegister: () {},
            onAdminLogin: () {},
            onQuickTracker: () => tappedHome = true,
            repository: repository,
            syncService: syncService,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Quick Offline Money Tracker'), findsOneWidget);
      await tester.tap(find.text('Quick Offline Money Tracker'));
      expect(tappedHome, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: LoginScreen(
            api: Api(client: MockClient((_) async => http.Response('{}', 200))),
            onLogin: (_) {},
            onCancel: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("PMMS by K's"), findsOneWidget);
    },
  );
}
