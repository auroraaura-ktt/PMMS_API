import 'dart:async';

import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pmms_flutter/guest/guest_database.dart';
import 'package:pmms_flutter/guest/guest_repository.dart';
import 'package:pmms_flutter/guest/guest_sync_service.dart';
import 'package:pmms_flutter/main.dart';

Future<void> _startPmmsWithoutNativeNotifications(
  WidgetTester tester,
  Api api,
) async {
  final database = GuestDatabase.forTesting(NativeDatabase.memory());
  final repository = GuestRepository(database: database);
  final syncService = GuestSyncService(
    repository: repository,
    client: MockClient((_) async => http.Response('{}', 200)),
  );
  addTearDown(() async {
    syncService.stopAutoRetry();
    await database.close();
  });
  await tester.pumpWidget(
    PmmsApp(
      api: api,
      guestRepositoryOverride: repository,
      guestSyncServiceOverride: syncService,
    ),
  );
  await tester.pump(const Duration(milliseconds: 1800));
  await tester.pump();
}

void main() {
  test(
    'native API requests retain and rotate Django session cookies',
    () async {
      final requests = <http.Request>[];
      final api = Api(
        client: MockClient((request) async {
          requests.add(request);
          switch (request.url.path) {
            case '/api/v1/csrf/':
              return http.Response(
                '{"csrfToken":"csrf-before"}',
                200,
                headers: {
                  'content-type': 'application/json',
                  'set-cookie': 'csrftoken=csrf-before; Path=/; SameSite=Lax',
                },
              );
            case '/api/v1/auth/login/':
              return http.Response(
                '{"ok":true}',
                200,
                headers: {
                  'content-type': 'application/json',
                  'set-cookie': 'csrftoken=csrf-after; Path=/; SameSite=Lax, sessionid=session-value; HttpOnly; Path=/; SameSite=Lax',
                },
              );
            case '/api/v1/dashboard/':
              return http.Response(
                '{"months":[],"balances":[]}',
                200,
                headers: {'content-type': 'application/json'},
              );
            default:
              return http.Response('Unexpected request', 500);
          }
        }),
      );

      await api.post('/api/v1/auth/login/', {
        'username': 'tester',
        'password': 'safe-password',
      });
      await api.get('/api/v1/dashboard/');

      final loginRequest = requests.firstWhere(
        (request) => request.url.path == '/api/v1/auth/login/',
      );
      String headerValue(http.Request request, String name) => request
          .headers
          .entries
          .firstWhere(
            (entry) => entry.key.toLowerCase() == name,
            orElse: () => const MapEntry('', ''),
          )
          .value;
      expect(
        headerValue(loginRequest, 'cookie'),
        contains('csrftoken=csrf-before'),
      );
      expect(headerValue(loginRequest, 'x-csrftoken'), 'csrf-before');
      final dashboardRequest = requests.firstWhere(
        (request) => request.url.path == '/api/v1/dashboard/',
      );
      expect(
        headerValue(dashboardRequest, 'cookie'),
        contains('sessionid=session-value'),
      );
      expect(
        headerValue(dashboardRequest, 'cookie'),
        contains('csrftoken=csrf-after'),
      );
    },
  );

  test(
    'non-JSON API responses report the HTTP status without exposing HTML',
    () async {
      final api = Api(
        client: MockClient(
          (_) async => http.Response('<html>Vercel not found</html>', 404),
        ),
      );

      await expectLater(
        api.get('/api/v1/dashboard/'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.status, 'status', 404)
              .having(
                (error) => error.message,
                'message',
                contains('does not provide this PMMS API route'),
              ),
        ),
      );
    },
  );

  testWidgets(
    'sign-in is available while the startup session check is pending',
    (tester) async {
      final pendingSessionCheck = Completer<http.Response>();
      final api = Api(
        client: MockClient((request) async {
          if (request.url.path == '/api/v1/auth/me/') {
            return pendingSessionCheck.future;
          }
          return http.Response('Unexpected request', 500);
        }),
      );

      await _startPmmsWithoutNativeNotifications(tester, api);

      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      pendingSessionCheck.complete(
        http.Response(
          '{"error":"Authentication required."}',
          401,
          headers: {'content-type': 'application/json'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'a late signed-out session check cannot undo a successful login',
    (tester) async {
      final pendingSessionCheck = Completer<http.Response>();
      final api = Api(
        client: MockClient((request) async {
          switch (request.url.path) {
            case '/api/v1/auth/me/':
              return pendingSessionCheck.future;
            case '/api/v1/csrf/':
              return http.Response(
                '{"csrfToken":"csrf-before-login"}',
                200,
                headers: {'content-type': 'application/json'},
              );
            case '/api/v1/auth/login/':
              return http.Response(
                '{"ok":true,"user":{"username":"tester","isStaff":false}}',
                200,
                headers: {'content-type': 'application/json'},
              );
            case '/api/v1/dashboard/':
              return http.Response(
                '{"user":{"username":"tester","name":"Test User"},"balances":[],"months":[]}',
                200,
                headers: {'content-type': 'application/json'},
              );
            default:
              return http.Response('Unexpected request', 500);
          }
        }),
      );

      await _startPmmsWithoutNativeNotifications(tester, api);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'tester');
      await tester.enterText(fields.at(1), 'safe-password');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      expect(find.byType(DashboardScreen), findsOneWidget);
      pendingSessionCheck.complete(
        http.Response(
          '{"error":"Authentication required."}',
          401,
          headers: {'content-type': 'application/json'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DashboardScreen), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'successful login opens dashboard without a post-login CSRF or duplicate session request',
    (tester) async {
      final requests = <http.Request>[];
      final api = Api(
        client: MockClient((request) async {
          requests.add(request);
          switch (request.url.path) {
            case '/api/v1/auth/me/':
              return http.Response(
                '{"error":"Authentication required."}',
                401,
                headers: {'content-type': 'application/json'},
              );
            case '/api/v1/csrf/':
              return http.Response(
                '{"csrfToken":"csrf-before-login"}',
                200,
                headers: {'content-type': 'application/json'},
              );
            case '/api/v1/auth/login/':
              return http.Response(
                '{"ok":true,"user":{"username":"tester","isStaff":false}}',
                200,
                headers: {'content-type': 'application/json'},
              );
            case '/api/v1/dashboard/':
              return http.Response(
                '{"user":{"username":"tester","name":"Test User"},"balances":[],"months":[]}',
                200,
                headers: {'content-type': 'application/json'},
              );
            default:
              return http.Response('Unexpected request', 500);
          }
        }),
      );

      await _startPmmsWithoutNativeNotifications(tester, api);
      expect(find.text('Welcome back'), findsOneWidget);

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'tester');
      await tester.enterText(fields.at(1), 'safe-password');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();

      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(
        requests.where((request) => request.url.path == '/api/v1/csrf/').length,
        1,
        reason:
            'Only the pre-login token request is needed; the next write can '
            'fetch the rotated token when required.',
      );
      expect(requests.map((request) => request.url.path), [
        '/api/v1/auth/me/',
        '/api/v1/csrf/',
        '/api/v1/auth/login/',
        '/api/v1/dashboard/',
      ]);
      expect(
        requests
            .where((request) => request.url.path == '/api/v1/auth/me/')
            .length,
        1,
        reason: 'Login should reuse its successful authentication response instead of rechecking the session.',
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'daily expense category starts unselected and validation stays scrollable',
    (tester) async {
      tester.view.physicalSize = const Size(360, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = Api(
        client: MockClient(
          (_) async => http.Response(
            '{"categories":[{"id":7,"name":"Groceries","sub_balance_id":null}],"subBalances":[],"expenses":[],"report":{"total_money":10000,"direct_actual_spent":0,"combined_actual_spent":0,"remaining_balance":10000,"period_reports":[]}}',
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExpensesTab(
              api: api,
              data: {
                'months': [
                  {
                    'id': 1,
                    'monthLabel': 'December 2026',
                    'name': 'Test balance',
                    'year': 2026,
                    'month': 12,
                  },
                ],
              },
              onChanged: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add Daily Expense'));
      await tester.tap(find.text('Add Daily Expense'));
      await tester.pumpAndSettle();

      final categoryDropdown = find.byType(DropdownButtonFormField<int>).last;
      expect(
        tester
            .widget<DropdownButtonFormField<int>>(categoryDropdown)
            .initialValue,
        isNull,
      );

      await tester.tap(find.text('Add daily expense'));
      await tester.pumpAndSettle();

      expect(
        find.text('Choose a category or enter one below.'),
        findsOneWidget,
      );
      expect(find.text('Enter an amount greater than zero.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
