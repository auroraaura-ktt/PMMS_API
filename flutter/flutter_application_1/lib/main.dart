import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import 'firebase_options.dart';
import 'guest/guest_import_dialog.dart';
import 'guest/guest_models.dart';
import 'guest/guest_profile_list_screen.dart';
import 'guest/guest_repository.dart';
import 'guest/guest_sync_service.dart';
import 'guest/quick_tracker_detail_screen.dart';
import 'holidays/holiday_notifications.dart';
import 'holidays/holiday_repository.dart';
import 'holidays/public_holidays_screen.dart';
import 'services/http_client.dart';

final FlutterLocalNotificationsPlugin _localNotifications =
    FlutterLocalNotificationsPlugin();

const AndroidNotificationChannel _pmmsNotificationChannel =
    AndroidNotificationChannel(
      'pmms_notifications',
      'PMMS Notifications',
      description: 'Notifications from Pocket Money Management System',
      importance: Importance.high,
    );

Future<void> _initializeLocalNotifications({
  DidReceiveNotificationResponseCallback? onNotificationResponse,
}) async {
  const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
  const darwinSettings = DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
  );

  const settings = InitializationSettings(
    android: androidSettings,
    iOS: darwinSettings,
    macOS: darwinSettings,
  );

  await _localNotifications.initialize(
    settings: settings,
    onDidReceiveNotificationResponse: onNotificationResponse,
  );

  await _localNotifications
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()
      ?.createNotificationChannel(_pmmsNotificationChannel);
}

Future<void> _showPmmsNotification(RemoteMessage message) async {
  final messageTitle =
      message.notification?.title ?? message.data['title']?.toString();
  final body = message.notification?.body ?? message.data['body']?.toString();
  if ((messageTitle == null || messageTitle.trim().isEmpty) &&
      (body == null || body.trim().isEmpty)) {
    return;
  }
  final title = messageTitle == null || messageTitle.trim().isEmpty
      ? 'PMMS'
      : messageTitle;

  await _localNotifications.show(
    id:
        (message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch) &
        0x3fffffff,
    title: title,
    body: body,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        'pmms_notifications',
        'PMMS Notifications',
        channelDescription: 'Notifications from Pocket Money Management System',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    ),
    payload: jsonEncode(message.data),
  );
}

final _pmmsThemeMode = ValueNotifier<ThemeMode>(ThemeMode.light);

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  runApp(
    ValueListenableBuilder<ThemeMode>(
      valueListenable: _pmmsThemeMode,
      builder: (_, mode, _) => PmmsApp(themeMode: mode),
    ),
  );
}

const ink = Color(0xFF1F2937);
const navy = Color(0xFF123B72);
const teal = Color(0xFF2463D3);
const canvas = Color(0xFFF5F7FB);

class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = _pmmsThemeMode.value == ThemeMode.dark;
    return IconButton(
      tooltip: isDark ? 'Switch to light theme' : 'Switch to dark theme',
      onPressed: () {
        _pmmsThemeMode.value = isDark ? ThemeMode.light : ThemeMode.dark;
      },
      icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
    );
  }
}

class Api {
  Api({
    http.Client? client,
    SessionCookieStorage? sessionStorage,
    this.persistSession = false,
  }) : client = client ?? createPmmsHttpClient(),
       _sessionStorage = sessionStorage ?? const SessionCookieStorage();

  static const _sessionCookiesKey = 'pmms_session_cookies';

  final http.Client client;
  final SessionCookieStorage _sessionStorage;
  final bool persistSession;
  final Map<String, String> _cookies = {};
  VoidCallback? onUnauthorized;
  String? csrfToken;

  Uri get _apiBaseUri {
    const configuredApiBaseUrl = String.fromEnvironment('PMMS_API_BASE_URL');
    if (configuredApiBaseUrl.isNotEmpty) return Uri.parse(configuredApiBaseUrl);
    return kIsWeb ? Uri.base : Uri.parse('https://pmms-api-w6at.vercel.app/');
  }

  bool get _shouldPersistCookies =>
      persistSession &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;

  Future<void> restoreSession() async {
    if (!_shouldPersistCookies) return;
    final savedCookies = await _sessionStorage.read(_sessionCookiesKey);
    if (savedCookies == null) return;

    final decoded = jsonDecode(savedCookies);
    if (decoded is! Map<String, dynamic> ||
        decoded.values.any((value) => value is! String)) {
      throw const FormatException('Saved PMMS sign-in data is invalid.');
    }
    _cookies.addAll(decoded.cast<String, String>());
  }

  Map<String, String> _requestHeaders() {
    final headers = <String, String>{'Accept': 'application/json'};
    if (!kIsWeb && _apiBaseUri.scheme == 'https') {
      headers['Referer'] = Uri(
        scheme: _apiBaseUri.scheme,
        host: _apiBaseUri.host,
        port: _apiBaseUri.hasPort ? _apiBaseUri.port : null,
        path: '/',
      ).toString();
    }
    if (!kIsWeb && _cookies.isNotEmpty) {
      headers['Cookie'] = _cookies.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
    }
    return headers;
  }

  Future<void> _rememberCookies(http.Response response) async {
    if (kIsWeb) return;
    final setCookie = response.headers['set-cookie'];
    if (setCookie == null) return;

    var changed = false;
    for (final cookie in setCookie.split(RegExp(r',\s*(?=[^;,]+=)'))) {
      final parts = cookie.split(';');
      final pair = parts.first.trim();
      final separator = pair.indexOf('=');
      if (separator <= 0) continue;

      final name = pair.substring(0, separator).trim();
      final value = pair.substring(separator + 1).trim();
      final expired =
          value.isEmpty ||
          parts
              .skip(1)
              .any(
                (attribute) => attribute.trim().toLowerCase() == 'max-age=0',
              );
      if (expired) {
        changed = _cookies.remove(name) != null || changed;
      } else if (_cookies[name] != value) {
        _cookies[name] = value;
        changed = true;
      }
    }

    if (!changed || !_shouldPersistCookies) return;
    if (_cookies.isEmpty) {
      await _sessionStorage.delete(_sessionCookiesKey);
    } else {
      await _sessionStorage.write(_sessionCookiesKey, jsonEncode(_cookies));
    }
  }

  Uri uri(String path) {
    return _apiBaseUri.resolve(path);
  }

  Future<Map<String, dynamic>> get(
    String path, {
    bool notifyUnauthorized = true,
  }) async {
    final timer = Stopwatch()..start();
    final response = await client
        .get(uri(path), headers: _requestHeaders())
        .timeout(
          const Duration(seconds: 20),
          onTimeout: () => throw ApiException(
            0,
            'The server took too long to respond. Try again.',
          ),
        );
    await _rememberCookies(response);
    final parseTimer = Stopwatch()..start();
    try {
      return _decode(response, notifyUnauthorized: notifyUnauthorized);
    } finally {
      _trace(
        'GET',
        path,
        response.statusCode,
        timer.elapsedMilliseconds,
        parseTimer.elapsedMilliseconds,
      );
    }
  }

  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    if (csrfToken == null) {
      final seed = await client.get(
        uri('/api/v1/csrf/'),
        headers: _requestHeaders(),
      );
      await _rememberCookies(seed);
      csrfToken = _decode(seed)['csrfToken'] as String?;
    }
    final response = await client.post(
      uri(path),
      headers: {
        ..._requestHeaders(),
        'Content-Type': 'application/json',
        'X-CSRFToken': csrfToken ?? '',
      },
      body: jsonEncode(body),
    );
    await _rememberCookies(response);
    final decoded = _decode(response);
    if (path == '/api/v1/auth/passkeys/login/' ||
        path == '/api/v1/auth/passkeys/register/') {
      csrfToken = null;
    }
    return decoded;
  }

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, String> fields,
  ) async {
    if (csrfToken == null) {
      final timer = Stopwatch()..start();
      final seed = await client
          .get(uri('/api/v1/csrf/'), headers: _requestHeaders())
          .timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw ApiException(
              0,
              'The server took too long to respond. Try again.',
            ),
          );
      await _rememberCookies(seed);
      final parseTimer = Stopwatch()..start();
      try {
        csrfToken = _decode(seed)['csrfToken'] as String?;
      } finally {
        _trace(
          'GET',
          '/api/v1/csrf/',
          seed.statusCode,
          timer.elapsedMilliseconds,
          parseTimer.elapsedMilliseconds,
        );
      }
    }
    final timer = Stopwatch()..start();
    final response = await client
        .post(
          uri(path),
          headers: {
            ..._requestHeaders(),
            'Content-Type': 'application/x-www-form-urlencoded',
            'X-CSRFToken': csrfToken ?? '',
          },
          body: fields,
        )
        .timeout(
          const Duration(seconds: 20),
          onTimeout: () => throw ApiException(
            0,
            'The server took too long to respond. Try again.',
          ),
        );
    await _rememberCookies(response);
    final parseTimer = Stopwatch()..start();
    late final Map<String, dynamic> decoded;
    try {
      decoded = _decode(response);
    } finally {
      _trace(
        'POST',
        path,
        response.statusCode,
        timer.elapsedMilliseconds,
        parseTimer.elapsedMilliseconds,
      );
    }
    // Django rotates the CSRF token when authentication changes. Do not block
    // the post-login transition on a second request: fetch the new token only
    // when the user next performs a protected write.
    if (path == '/api/v1/auth/login/' ||
        path == '/api/v1/auth/register/' ||
        path == '/api/v1/auth/logout/') {
      csrfToken = null;
    }
    return decoded;
  }

  Map<String, dynamic> _decode(
    http.Response response, {
    bool notifyUnauthorized = true,
  }) {
    dynamic decoded;
    try {
      decoded = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body);
    } on FormatException {
      final message = response.statusCode == 404
          ? 'The configured server does not provide this PMMS API route (HTTP 404).'
          : 'The server returned an invalid response (HTTP ${response.statusCode}).';
      throw ApiException(response.statusCode, message);
    }
    if (response.statusCode == 401 && notifyUnauthorized) {
      onUnauthorized?.call();
    }
    if (decoded is Map<String, dynamic> && response.statusCode < 400) {
      return decoded;
    }
    final detail = decoded is Map
        ? (decoded['errors'] ?? decoded['error'] ?? decoded['detail'])
        : null;
    throw ApiException(
      response.statusCode,
      _formatError(detail) ?? 'Request failed (${response.statusCode}).',
    );
  }

  void _trace(
    String method,
    String path,
    int status,
    int requestMs,
    int parseMs,
  ) {
    if (!kDebugMode) return;
    final safePath = path.replaceAll(RegExp(r'/\d+(?=/|$)'), '/:id');
    debugPrint(
      'PMMS $method $safePath status=$status request=${requestMs}ms parse=${parseMs}ms',
    );
  }
}

String? _formatError(dynamic value) {
  if (value is String) return value;
  if (value is List) {
    final items = value.map(_formatError).whereType<String>().toList();
    return items.isEmpty ? null : items.join(' ');
  }
  if (value is Map) {
    final messages = <String>[];
    for (final entry in value.entries) {
      final label = entry.key == '__all__' ? '' : '${entry.key}: ';
      final message = _formatError(entry.value);
      if (message != null) messages.add('$label$message');
    }
    return messages.isEmpty ? null : messages.join('\n');
  }
  return null;
}

class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => message;
}

class SessionCookieStorage {
  const SessionCookieStorage();

  static const _channel = MethodChannel('pmms/session_storage');

  Future<String?> read(String key) =>
      _channel.invokeMethod<String>('read', {'key': key});

  Future<void> write(String key, String value) =>
      _channel.invokeMethod<void>('write', {'key': key, 'value': value});

  Future<void> delete(String key) =>
      _channel.invokeMethod<void>('delete', {'key': key});
}

typedef PmmsPushRegistrationHandler = Future<void> Function(
  String installationId,
);

class PmmsApp extends StatefulWidget {
  PmmsApp({
    super.key,
    Api? api,
    this.themeMode = ThemeMode.light,
    this.onPushRegistration,
    this.onNotificationOpened,
    this.guestRepositoryOverride,
    this.guestSyncServiceOverride,
  }) : api = api ?? Api(persistSession: true);

  final Api api;
  final ThemeMode themeMode;
  final PmmsPushRegistrationHandler? onPushRegistration;
  final ValueChanged<Map<String, dynamic>>? onNotificationOpened;
  final GuestRepository? guestRepositoryOverride;
  final GuestSyncService? guestSyncServiceOverride;

  @override
  State<PmmsApp> createState() => _PmmsAppState();
}

class _PmmsAppState extends State<PmmsApp> with WidgetsBindingObserver {
  late final Api api = widget.api;
  GuestRepository get _guestRepository =>
      widget.guestRepositoryOverride ?? guestRepository;
  GuestSyncService get _guestSyncService =>
      widget.guestSyncServiceOverride ?? guestSyncService;
  final navigatorKey = GlobalKey<NavigatorState>();
  Map<String, dynamic>? user;
  bool checking = true;
  bool showLogin = true;
  bool registering = false;
  bool adminLogin = false;
  bool _showBrandIntro = true;
  StreamSubscription<RemoteMessage>? _foregroundMessageSubscription;
  StreamSubscription<RemoteMessage>? _notificationOpenedSubscription;
  StreamSubscription<String>? _messagingRegistrationSubscription;
  String? _pendingPushToken;
  Future<void>? _holidayRefresh;
  Future<void>? _quickTrackerAutoSync;
  Timer? _quickTrackerAutoSyncTimer;
  int _authGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future<void>.delayed(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      setState(() {
        _showBrandIntro = false;
      });
    });
    unawaited(_setupPushNotifications());
    api.onUnauthorized = _sessionExpired;
    final sessionCheckGeneration = _authGeneration;
    api
        .restoreSession()
        .then((_) => api.get('/api/v1/auth/me/', notifyUnauthorized: false))
        .then((value) {
          if (mounted &&
              checking &&
              _authGeneration == sessionCheckGeneration) {
            setState(() {
              user = value;
              checking = false;
            });
            _startQuickTrackerAutoSync();
            unawaited(_autoSyncQuickTracker());
            final token = _pendingPushToken;
            if (token != null) {
              unawaited(_registerPushInstallation(token));
            }
          }
        })
        .catchError((_) {
          if (mounted &&
              checking &&
              _authGeneration == sessionCheckGeneration) {
            setState(() {
              checking = false;
            });
          }
        });
  }

  Future<void> _setupPushNotifications() async {
    if (!{
      TargetPlatform.android,
      TargetPlatform.iOS,
    }.contains(defaultTargetPlatform)) {
      return;
    }

    try {
      await _initializeLocalNotifications(
        onNotificationResponse: _handleLocalNotificationResponse,
      );
      unawaited(_refreshHolidayReminders());
      if (Firebase.apps.isEmpty) return;

      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (permission.authorizationStatus == AuthorizationStatus.denied) {
        debugPrint('PMMS notifications permission denied.');
        return;
      }

      if (!mounted) return;

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: false,
          badge: false,
          sound: false,
        );
      }

      _foregroundMessageSubscription = FirebaseMessaging.onMessage.listen(
        (message) => unawaited(_showForegroundNotification(message)),
        onError: (Object error, StackTrace stackTrace) =>
            _reportNotificationError(error, stackTrace, 'receiving a message'),
      );
      _notificationOpenedSubscription = FirebaseMessaging.onMessageOpenedApp
          .listen(
            (message) => _handleNotificationOpened(message.data),
            onError: (Object error, StackTrace stackTrace) =>
                _reportNotificationError(
                  error,
                  stackTrace,
                  'opening a notification',
                ),
          );
      _messagingRegistrationSubscription = messaging.onRegistered.listen(
        _registerPushInstallation,
        onError: (Object error, StackTrace stackTrace) =>
            _reportNotificationError(
              error,
              stackTrace,
              'registering for push notifications',
            ),
      );
      await messaging.register();
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        _handleNotificationOpened(initialMessage.data);
      }
    } catch (error, stackTrace) {
      _reportNotificationError(
        error,
        stackTrace,
        'initializing push notifications',
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshHolidayReminders());
      unawaited(_guestSyncService.syncIfPending());
      unawaited(_autoSyncQuickTracker());
    }
  }

  Future<void> _refreshHolidayReminders() async {
    final activeRefresh = _holidayRefresh;
    if (activeRefresh != null) {
      await activeRefresh;
      return;
    }
    final refresh = _refreshHolidayRemindersOnce();
    _holidayRefresh = refresh;
    try {
      await refresh;
    } finally {
      _holidayRefresh = null;
    }
  }

  Future<void> _refreshHolidayRemindersOnce() async {
    try {
      await holidayRepository.initialize();
      final settings = await holidayRepository.getSettings();
      if (!settings.remindersEnabled) return;
      await HolidayNotificationService(_localNotifications).reschedule(
        repository: holidayRepository,
        holidays: await holidayRepository.getHolidays(),
        settings: settings,
      );
    } catch (error, stackTrace) {
      _reportNotificationError(
        error,
        stackTrace,
        'refreshing holiday reminders',
      );
    }
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    try {
      await _showPmmsNotification(message);
    } catch (error, stackTrace) {
      _reportNotificationError(error, stackTrace, 'showing a notification');
    }
  }

  void _handleLocalNotificationResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;

    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Notification payload must be an object.');
      }
      _handleNotificationOpened(decoded);
    } catch (error, stackTrace) {
      _reportNotificationError(
        error,
        stackTrace,
        'reading a notification payload',
      );
    }
  }

  void _handleNotificationOpened(Map<String, dynamic> data) {
    try {
      widget.onNotificationOpened?.call(data);
    } catch (error, stackTrace) {
      _reportNotificationError(
        error,
        stackTrace,
        'handling a notification tap',
      );
    }
  }

  Future<void> _registerPushInstallation(String installationId) async {
    _pendingPushToken = installationId;
    if (user == null) return;
    final handler = widget.onPushRegistration;
    try {
      if (handler != null) {
        await handler(installationId);
      } else {
        await api.post('/api/v1/push/register/', {
          'token': installationId,
          'platform': defaultTargetPlatform.name,
        });
      }
    } catch (error, stackTrace) {
      _reportNotificationError(
        error,
        stackTrace,
        'saving the push registration',
      );
    }
  }

  void _reportNotificationError(
    Object error,
    StackTrace stackTrace,
    String operation,
  ) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'PMMS notifications',
        context: ErrorDescription('while $operation'),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _quickTrackerAutoSyncTimer?.cancel();
    unawaited(_foregroundMessageSubscription?.cancel());
    unawaited(_notificationOpenedSubscription?.cancel());
    unawaited(_messagingRegistrationSubscription?.cancel());
    super.dispose();
  }

  void signedIn(Map<String, dynamic> value) {
    _authGeneration++;
    setState(() {
      user = value['user'] as Map<String, dynamic>?;
      checking = false;
    });
    _startQuickTrackerAutoSync();
    unawaited(_autoSyncQuickTracker());
    final token = _pendingPushToken;
    if (token != null) {
      unawaited(_registerPushInstallation(token));
    }
  }

  void signedOut() {
    _authGeneration++;
    _quickTrackerAutoSyncTimer?.cancel();
    _quickTrackerAutoSyncTimer = null;
    setState(() {
      user = null;
    });
  }

  void _startQuickTrackerAutoSync() {
    _quickTrackerAutoSyncTimer ??= Timer.periodic(
      const Duration(hours: 1),
      (_) => unawaited(_autoSyncQuickTracker()),
    );
  }

  Future<void> _autoSyncQuickTracker() async {
    final active = _quickTrackerAutoSync;
    if (active != null) return active;
    if (user == null) return;
    final sync = _runQuickTrackerAutoSync();
    _quickTrackerAutoSync = sync;
    try {
      await sync;
    } finally {
      _quickTrackerAutoSync = null;
    }
  }

  Future<void> _runQuickTrackerAutoSync() async {
    try {
      await _guestSyncService.syncIfPending();
      final profiles = await _guestRepository.getProfileSummaries();
      if (profiles.isEmpty || user == null) return;

      final dashboard = await api.get('/api/v1/dashboard/');
      final months = (dashboard['months'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
      if (months.isEmpty) return;
      final now = DateTime.now();
      final dueProfiles = <Map<String, dynamic>>[];
      final dueUuids = <String>[];

      for (final summary in profiles) {
        final uuid = summary.profile.uuid;
        final balanceId = await _guestRepository.getMainBalanceId(uuid);
        if (balanceId == null) continue;
        final selectedMonthId = await _guestRepository.getMainBalanceMonthId(
          uuid,
        );
        final targetMonth = mainBalanceMonthFor(
          months,
          balanceId: balanceId,
          selectedMonthId: selectedMonthId,
          now: now,
        );
        if (targetMonth == null) {
          throw StateError(
            'No budget month is available for the selected Main Balance.',
          );
        }
        final frequency = await _guestRepository.getAutoSyncFrequencyDays(uuid);
        final lastImport = await _guestRepository.getLastAutoImportAt(uuid);
        final scheduledDate = await _guestRepository.getAutoSyncDate(uuid);
        if (lastImport == null && scheduledDate != null) {
          final today = DateTime(now.year, now.month, now.day);
          final target = DateTime(
            scheduledDate.year,
            scheduledDate.month,
            scheduledDate.day,
          );
          if (today.isBefore(target)) {
            continue;
          }
        }
        if (lastImport != null &&
            now.difference(lastImport.toLocal()).inDays < frequency) {
          continue;
        }
        final transactions = await _guestRepository.getTransactionsForProfile(
          uuid,
        );
        dueUuids.add(uuid);
        dueProfiles.add({
          'action': 'create_new',
          'targetBudgetMonthId': targetMonth['id'],
          'importDate': formatDateIso(
            DateTime(
              targetMonth['year'] as int,
              targetMonth['month'] as int,
              now.day
                  .clamp(
                    1,
                    DateTime(
                      targetMonth['year'] as int,
                      (targetMonth['month'] as int) + 1,
                      0,
                    ).day,
                  )
                  .toInt(),
            ),
          ),
          'profile': {
            'uuid': uuid,
            'name': summary.profile.name,
            'openingBalance': summary.profile.openingBalance,
            'syncPeriodDays': frequency,
            'createdAt': summary.profile.createdAt.toUtc().toIso8601String(),
            'updatedAt': summary.profile.updatedAt.toUtc().toIso8601String(),
          },
          'transactions': transactions
              .map(
                (tx) => {
                  'uuid': tx.uuid,
                  'type': tx.type,
                  'amount': tx.amount,
                  'note': tx.note,
                  'transactionDate': formatDateIso(tx.transactionDate),
                  'createdAt': tx.createdAt.toUtc().toIso8601String(),
                  'updatedAt': tx.updatedAt.toUtc().toIso8601String(),
                },
              )
              .toList(growable: false),
        });
      }
      if (dueProfiles.isEmpty) return;

      final installationUuid = await _guestRepository
          .getOrCreateInstallationUuid();
      final response = await api.postJson('/api/v1/guest/import/', {
        'installationUuid': installationUuid,
        'imports': dueProfiles,
      });
      final results = (response['results'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
      final username = user?['username']?.toString() ?? '';
      for (final result in results) {
        if (result['ok'] != true || result['action'] == 'skip') continue;
        final uuid = result['profileUuid']?.toString() ?? '';
        if (!dueUuids.contains(uuid)) continue;
        final importedUuids =
            (result['importedTransactionUuids'] as List? ?? [])
                .map((value) => value.toString())
                .toList(growable: false);
        await _guestRepository.markImported(
          profileUuid: uuid,
          transactionUuids: importedUuids,
          username: username,
        );
        await _guestRepository.setLastAutoImportAt(uuid, now);
      }
    } catch (error, stackTrace) {
      _reportNotificationError(
        error,
        stackTrace,
        'automatically syncing Quick Tracker profiles',
      );
    }
  }

  void _sessionExpired() {
    if (!mounted || user == null) return;
    _authGeneration++;
    _quickTrackerAutoSyncTimer?.cancel();
    _quickTrackerAutoSyncTimer = null;
    setState(() {
      user = null;
      showLogin = false;
    });
    navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => HomeScreen(
          onLogin: () => _openLogin(),
          onRegister: () => _openLogin(registering: true),
          onAdminLogin: () => _openLogin(admin: true),
          onQuickTracker: _openQuickTracker,
          repository: _guestRepository,
          syncService: _guestSyncService,
        ),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: navigatorKey,
    title: "PMMS by K's",
    themeMode: widget.themeMode,
    debugShowCheckedModeBanner: false,
    builder: (context, child) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: Theme.of(context).brightness == Brightness.dark
              ? const [Color(0xFF101A2B), Color(0xFF17283B), Color(0xFF102C31)]
              : const [Color(0xFFE9F4FF), Color(0xFFF8FBFF), Color(0xFFE6F7F6)],
        ),
      ),
      child: child ?? const SizedBox.shrink(),
    ),
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: Colors.transparent,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF1678C8),
        primary: navy,
        surface: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xD9FFFFFF),
        foregroundColor: navy,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: Color(0xCFFFFFFF),
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shadowColor: const Color(0x140F2747),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.symmetric(vertical: 8),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xBFFFFFFF),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFD7DFEA)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFD7DFEA)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: teal, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: const BorderSide(color: Color(0xFFB9C8DC)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dividerTheme: const DividerThemeData(color: Color(0xFFE1E7F0), space: 1),
    ),
    darkTheme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: Colors.transparent,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF78A9FF),
        brightness: Brightness.dark,
        surface: const Color(0xFF182233),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF182233),
        foregroundColor: Color(0xFFEAF0FA),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: const Color(0xC91A2739),
        surfaceTintColor: Colors.transparent,
        elevation: 1,
        shadowColor: Colors.black26,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.symmetric(vertical: 8),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xB3202E42),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF3A4A61)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF8CB5FF), width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: const BorderSide(color: Color(0xFF4B5B72)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dividerTheme: const DividerThemeData(color: Color(0xFF334155), space: 1),
    ),
    home: _showBrandIntro
        ? const BrandIntroScreen()
        : checking
        ? showLogin
              ? LoginScreen(
                  api: api,
                  onLogin: signedIn,
                  onCancel: () => setState(() {
                    showLogin = false;
                  }),
                  initiallyRegistering: registering,
                  adminOnly: adminLogin,
                )
              : HomeScreen(
                  onLogin: () => _openLogin(),
                  onRegister: () => _openLogin(registering: true),
                  onAdminLogin: () => _openLogin(admin: true),
                  onQuickTracker: _openQuickTracker,
                  repository: _guestRepository,
                  syncService: _guestSyncService,
                )
        : user == null
        ? showLogin
              ? LoginScreen(
                  api: api,
                  onLogin: signedIn,
                  onCancel: () => setState(() {
                    showLogin = false;
                  }),
                  initiallyRegistering: registering,
                  adminOnly: adminLogin,
                )
              : HomeScreen(
                  onLogin: () => _openLogin(),
                  onRegister: () => _openLogin(registering: true),
                  onAdminLogin: () => _openLogin(admin: true),
                  onQuickTracker: _openQuickTracker,
                  repository: _guestRepository,
                  syncService: _guestSyncService,
                )
        : DashboardScreen(
            api: api,
            user: user!,
            onLogout: signedOut,
            repository: _guestRepository,
            syncService: _guestSyncService,
          ),
  );

  void _openLogin({bool registering = false, bool admin = false}) {
    setState(() {
      showLogin = true;
      this.registering = registering;
      adminLogin = admin;
    });
  }

  void _openQuickTracker() {
    navigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => GuestProfileListScreen(
          repository: _guestRepository,
          syncService: _guestSyncService,
        ),
      ),
    );
  }
}

class BrandIntroScreen extends StatefulWidget {
  const BrandIntroScreen({super.key});

  @override
  State<BrandIntroScreen> createState() => _BrandIntroScreenState();
}

class _BrandIntroScreenState extends State<BrandIntroScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..forward();

  late final Animation<double> _logoOpacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.68, curve: Curves.easeOut),
  );
  late final Animation<double> _logoScale = Tween<double>(begin: 0.76, end: 1)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0, 0.82, curve: Curves.easeOutBack),
        ),
      );
  late final Animation<double> _nameOpacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.24, 0.9, curve: Curves.easeOut),
  );
  late final Animation<Offset> _nameOffset =
      Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero).animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.2, 0.92, curve: Curves.easeOutCubic),
        ),
      );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FadeTransition(
            opacity: _logoOpacity,
            child: ScaleTransition(
              scale: _logoScale,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Image.asset(
                  'assets/pmms-logo.jpg',
                  width: 240,
                  height: 120,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          FadeTransition(
            opacity: _nameOpacity,
            child: SlideTransition(
              position: _nameOffset,
              child: Text(
                "PMMS by K's",
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.onLogin,
    required this.onRegister,
    required this.onAdminLogin,
    required this.onQuickTracker,
    this.repository,
    this.syncService,
  });
  final VoidCallback onLogin;
  final VoidCallback onRegister;
  final VoidCallback onAdminLogin;
  final VoidCallback onQuickTracker;
  final GuestRepository? repository;
  final GuestSyncService? syncService;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Theme.of(context).colorScheme.surfaceContainerLowest,
            Theme.of(context).colorScheme.surface,
            Theme.of(context).colorScheme.surfaceContainerLow,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: Theme.of(context).colorScheme.surface
                .withValues(alpha: 0.96),
            title: Image.asset(
              'assets/pmms-logo.jpg',
              height: 52,
              fit: BoxFit.contain,
            ),
            actions: [
              const ThemeToggleButton(),
              TextButton(onPressed: onLogin, child: const Text('Login')),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: onRegister,
                  child: const Text('Register'),
                ),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1240),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 36, 24, 48),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final compact = constraints.maxWidth < 760;
                          final copy = Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'SMARTER SPENDING  ·  BRIGHTER FUTURE',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.4,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                "PMMS by K's",
                                style: Theme.of(context).textTheme.displaySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                      fontWeight: FontWeight.w800,
                                    ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Pocket Money Management System',
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Track your budget, manage daily expenses, and get insightful reports in one place.',
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                  height: 1.6,
                                ),
                              ),
                              const SizedBox(height: 24),
                              Wrap(
                                spacing: 12,
                                runSpacing: 10,
                                children: [
                                  FilledButton.icon(
                                    onPressed: onRegister,
                                    icon: const Icon(Icons.arrow_forward),
                                    label: const Text('Get started'),
                                  ),
                                  OutlinedButton(
                                    onPressed: onLogin,
                                    child: const Text('Sign in'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: onQuickTracker,
                                    icon: const Icon(Icons.wallet_outlined),
                                    label: const Text(
                                      'Quick Offline Money Tracker',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          );
                          final art = ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              Uri.base
                                  .resolve('/static/images/hero-wallet.jpg')
                                  .toString(),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => ColoredBox(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest,
                                child: Center(
                                  child: Icon(
                                    Icons.account_balance_wallet_outlined,
                                    size: 96,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                ),
                              ),
                            ),
                          );
                          return compact
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    copy,
                                    const SizedBox(height: 28),
                                    SizedBox(height: 260, child: art),
                                  ],
                                )
                              : Row(
                                  children: [
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          right: 36,
                                        ),
                                        child: copy,
                                      ),
                                    ),
                                    Expanded(
                                      child: AspectRatio(
                                        aspectRatio: 1.35,
                                        child: art,
                                      ),
                                    ),
                                  ],
                                );
                        },
                      ),
                      const SizedBox(height: 38),
                      Text(
                        'Offline Money Tracker',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Your locally saved profiles and transactions are available here before you sign in.',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 520,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: GuestProfileListScreen(
                            embedded: true,
                            repository: repository,
                            syncService: syncService,
                          ),
                        ),
                      ),
                      const SizedBox(height: 30),
                      Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: const [
                          _HomeFeature(
                            icon: Icons.account_balance_wallet_outlined,
                            title: 'Budget planning',
                            text:
                                'Set monthly balances and category estimates.',
                          ),
                          _HomeFeature(
                            icon: Icons.edit_calendar_outlined,
                            title: 'Daily tracking',
                            text: 'Record direct and Sub Balance spending.',
                          ),
                          _HomeFeature(
                            icon: Icons.query_stats_outlined,
                            title: 'Smart reports',
                            text: 'After signing in, Summary shows available money, spending, remaining balances, and category comparisons.',
                          ),
                        ],
                      ),
                      const SizedBox(height: 32),
                      const Divider(),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              "PMMS by K's · Small steps. Better habits. Bigger goals.",
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: onAdminLogin,
                            icon: const Icon(
                              Icons.admin_panel_settings_outlined,
                            ),
                            label: const Text('Administrator login'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _HomeFeature extends StatelessWidget {
  const _HomeFeature({
    required this.icon,
    required this.title,
    required this.text,
  });
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 360,
    child: Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    text,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.api,
    required this.onLogin,
    required this.onCancel,
    this.initiallyRegistering = false,
    this.adminOnly = false,
  });
  final Api api;
  final ValueChanged<Map<String, dynamic>> onLogin;
  final VoidCallback onCancel;
  final bool initiallyRegistering;
  final bool adminOnly;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const _passkeyChannel = MethodChannel('pmms/passkeys');
  final username = TextEditingController();
  final password = TextEditingController();
  final email = TextEditingController();
  final confirm = TextEditingController();
  late bool registering = widget.initiallyRegistering;
  bool busy = false;
  String? error;

  Future<void> signInWithPasskey() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final options = await widget.api.get(
        '/api/v1/auth/passkeys/login/options/',
      );
      final response = await _passkeyChannel.invokeMapMethod<String, dynamic>(
        'getPasskey',
        {'options': jsonEncode(options)},
      );
      if (response == null) {
        throw Exception('Passkey sign-in was cancelled.');
      }
      final result = await widget.api.postJson(
        '/api/v1/auth/passkeys/login/',
        response,
      );
      if (result['ok'] != true) {
        throw Exception(
          result['error']?.toString() ??
              'Passkey sign-in could not be confirmed by the server.',
        );
      }
      final authenticatedUser = result['user'] as Map<String, dynamic>?;
      if (authenticatedUser == null ||
          authenticatedUser['username']?.toString().isEmpty == true) {
        throw Exception(
          'Passkey sign-in did not return an authenticated user.',
        );
      }
      if (widget.adminOnly && authenticatedUser['isStaff'] != true) {
        await widget.api.post('/api/v1/auth/logout/', {});
        if (mounted) {
          setState(() {
            error = 'This account does not have administrator privileges.';
          });
        }
        return;
      }
      // Verify the session cookie is active immediately after passkey login.
      final verifiedMe = await widget.api.get(
        '/api/v1/auth/me/',
        notifyUnauthorized: false,
      );
      // A second authenticated endpoint confirms the session is usable by
      // dashboard features before the app transitions out of the login form.
      await widget.api.get('/api/v1/dashboard/');
      widget.onLogin({'ok': true, 'user': verifiedMe});
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    final loginTimer = Stopwatch()..start();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.post(
        registering ? '/api/v1/auth/register/' : '/api/v1/auth/login/',
        registering
            ? {
                'username': username.text,
                'email': email.text,
                'password1': password.text,
                'password2': confirm.text,
              }
            : {'username': username.text, 'password': password.text},
      );
      final authenticatedUser = result['user'] as Map<String, dynamic>? ?? {};
      if (widget.adminOnly && authenticatedUser['isStaff'] != true) {
        await widget.api.post('/api/v1/auth/logout/', {});
        if (mounted) {
          setState(() {
            error = 'This account does not have administrator privileges.';
          });
        }
        return;
      }
      // Authentication has succeeded and Django's login response already
      // identifies the authorized user. Show the dashboard shell immediately;
      // its own FutureBuilder keeps protected data gated by the API response.
      widget.onLogin(result);
      if (kDebugMode) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          debugPrint(
            'PMMS login-flow authenticated-screen=${loginTimer.elapsedMilliseconds}ms',
          );
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
        });
      }
    }
    if (mounted) {
      setState(() {
        busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text("PMMS by K's"),
      leading: IconButton(
        tooltip: 'Back to home',
        onPressed: widget.onCancel,
        icon: const Icon(Icons.arrow_back),
      ),
      actions: const [ThemeToggleButton()],
    ),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight - 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Card(
                  margin: const EdgeInsets.all(24),
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Image.asset(
                          'assets/pmms-logo.jpg',
                          height: 88,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.account_balance_wallet,
                            size: 64,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          widget.adminOnly
                              ? 'Administrator Login'
                              : registering
                              ? 'Create your account'
                              : 'Welcome back',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          controller: username,
                          decoration: const InputDecoration(
                            labelText: 'Username',
                          ),
                        ),
                        if (registering) ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: email,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          controller: password,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Password',
                          ),
                        ),
                        if (registering) ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: confirm,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'Confirm password',
                            ),
                          ),
                        ],
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: busy ? null : submit,
                          child: Text(
                            busy
                                ? 'Please wait…'
                                : registering
                                ? 'Create account'
                                : 'Sign in',
                          ),
                        ),
                        if (!widget.adminOnly &&
                            !registering &&
                            defaultTargetPlatform ==
                                TargetPlatform.android) ...[
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: busy ? null : signInWithPasskey,
                            icon: const Icon(Icons.fingerprint),
                            label: const Text('Sign in with a passkey'),
                          ),
                        ],
                        TextButton(
                          onPressed: widget.onCancel,
                          child: const Text('Back'),
                        ),
                        if (!widget.adminOnly)
                          TextButton(
                            onPressed: () => setState(() {
                              registering = !registering;
                              error = null;
                            }),
                            child: Text(
                              registering
                                  ? 'Already registered? Sign in'
                                  : 'Create an account',
                            ),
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
    ),
  );
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.api,
    required this.user,
    required this.onLogout,
    this.repository,
    this.syncService,
  });
  final Api api;
  final Map<String, dynamic> user;
  final VoidCallback onLogout;
  final GuestRepository? repository;
  final GuestSyncService? syncService;
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  GuestRepository get _guestRepository => widget.repository ?? guestRepository;
  GuestSyncService get _guestSyncService =>
      widget.syncService ?? guestSyncService;
  late Future<Map<String, dynamic>> future;
  List<Map<String, dynamic>> balances = [];
  List<Map<String, dynamic>> months = [];
  int selectedTab = 3;
  @override
  void initState() {
    super.initState();
    future = widget.api.get('/api/v1/dashboard/');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_autoImportGuestProfiles());
    });
  }

  Future<void> _autoImportGuestProfiles() async {
    try {
      if (!await _guestRepository.hasLocalGuestData() || !mounted) return;
      final profiles = await _guestRepository.getProfileSummaries();
      if (profiles.isEmpty) return;
      final dashboard = await widget.api.get('/api/v1/dashboard/');
      final months = (dashboard['months'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
      if (months.isEmpty) return;
      final now = DateTime.now();
      final imports = <Map<String, dynamic>>[];
      final selectedUuids = <String>{};
      for (final summary in profiles) {
        final uuid = summary.profile.uuid;
        final balanceId = await _guestRepository.getMainBalanceId(uuid);
        if (balanceId == null) continue;
        final selectedMonthId = await _guestRepository.getMainBalanceMonthId(
          uuid,
        );
        final month = mainBalanceMonthFor(
          months,
          balanceId: balanceId,
          selectedMonthId: selectedMonthId,
          now: now,
        );
        if (month == null) {
          throw StateError(
            'No budget month is available for the selected Main Balance.',
          );
        }
        final monthYear = month['year'] as int;
        final monthNumber = month['month'] as int;
        final lastDay = DateTime(monthYear, monthNumber + 1, 0).day;
        final importDate = DateTime(
          monthYear,
          monthNumber,
          now.day.clamp(1, lastDay).toInt(),
        );
        final frequency = await _guestRepository.getAutoSyncFrequencyDays(uuid);
        final lastImport = await _guestRepository.getLastAutoImportAt(uuid);
        final scheduledDate = await _guestRepository.getAutoSyncDate(uuid);
        if (lastImport != null &&
            now.difference(lastImport.toLocal()).inDays < frequency) {
          continue;
        }
        if (lastImport == null &&
            scheduledDate != null &&
            DateTime(now.year, now.month, now.day).isBefore(
              DateTime(
                scheduledDate.year,
                scheduledDate.month,
                scheduledDate.day,
              ),
            )) {
          continue;
        }
        final transactions = await _guestRepository.getTransactionsForProfile(
          uuid,
        );
        imports.add({
          'action': 'create_new',
          'targetBudgetMonthId': month['id'],
          'importDate': formatDateIso(importDate),
          'profile': {
            'uuid': uuid,
            'name': summary.profile.name,
            'openingBalance': summary.profile.openingBalance,
            'syncPeriodDays': frequency,
            'createdAt': summary.profile.createdAt.toUtc().toIso8601String(),
            'updatedAt': summary.profile.updatedAt.toUtc().toIso8601String(),
          },
          'transactions': transactions
              .map(
                (tx) => {
                  'uuid': tx.uuid,
                  'type': tx.type,
                  'amount': tx.amount,
                  'note': tx.note,
                  'transactionDate': formatDateIso(tx.transactionDate),
                  'createdAt': tx.createdAt.toUtc().toIso8601String(),
                  'updatedAt': tx.updatedAt.toUtc().toIso8601String(),
                },
              )
              .toList(growable: false),
        });
        selectedUuids.add(uuid);
      }
      if (imports.isEmpty) return;
      final installationUuid = await _guestRepository
          .getOrCreateInstallationUuid();
      final response = await widget.api.postJson('/api/v1/guest/import/', {
        'installationUuid': installationUuid,
        'imports': imports,
      });
      for (final result
          in (response['results'] as List? ?? [])
              .whereType<Map<String, dynamic>>()) {
        if (result['ok'] != true) continue;
        final uuid = result['profileUuid']?.toString() ?? '';
        if (!selectedUuids.contains(uuid)) continue;
        final txUuids = (result['importedTransactionUuids'] as List? ?? [])
            .map((value) => value.toString())
            .toList(growable: false);
        await _guestRepository.markImported(
          profileUuid: uuid,
          transactionUuids: txUuids,
          username: widget.user['username']?.toString() ?? '',
        );
        await _guestRepository.setLastAutoImportAt(uuid, now);
      }
      if (mounted) reload();
    } catch (error) {
      if (mounted) _message('Quick Tracker import failed: $error');
    }
  }

  Future<void> _checkGuestImport({bool forceDialog = false}) async {
    try {
      final hasData = await _guestRepository.hasLocalGuestData();
      if (!hasData || !mounted) {
        if (forceDialog && mounted) {
          _message('No Offline Money Tracker profiles found on this device.');
        }
        return;
      }
      final imported = await GuestImportDialog.showIfHasData(
        context,
        repository: _guestRepository,
        postJson: widget.api.postJson,
        username: widget.user['username']?.toString() ?? '',
      );
      if (imported && mounted) {
        reload();
      }
    } catch (_) {
      // Never block dashboard loading if guest DB check fails.
    }
  }

  void reload() => setState(() {
    future = widget.api.get('/api/v1/dashboard/');
  });

  Future<void> logout() async {
    try {
      await widget.api.post('/api/v1/auth/logout/', {});
      widget.onLogout();
    } catch (e) {
      _message(e.toString());
    }
  }

  Future<void> createMonth() async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => CreateMonthDialog(balances: balances),
    );
    if (values == null) return;
    try {
      await widget.api.post('/api/v1/dashboard/actions/', {
        'action': 'create_budget',
        ...values,
      });
      reload();
    } catch (e) {
      _message(e.toString());
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Image.asset(
        'assets/pmms-logo.jpg',
        height: 48,
        fit: BoxFit.contain,
      ),
      actions: [
        const ThemeToggleButton(),
        TextButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => HowMuchScreen(api: widget.api, months: months),
            ),
          ),
          icon: const Icon(Icons.insights),
          label: const Text('How Much'),
        ),
        TextButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ReportsScreen(api: widget.api, months: months),
            ),
          ),
          icon: const Icon(Icons.bar_chart),
          label: const Text('Reports'),
        ),
        PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'logout') {
              logout();
            }
            if (value == 'password') {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PasswordScreen(api: widget.api),
                ),
              );
            }
            if (value == 'passkeys') {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PasskeysScreen(api: widget.api),
                ),
              );
            }
            if (value == 'holidays') {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      PublicHolidaysScreen(notifications: _localNotifications),
                ),
              );
            }
            if (value == 'guest_import') {
              unawaited(_checkGuestImport(forceDialog: true));
            }
            if (value == 'admin') {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => AdminScreen(api: widget.api)),
              );
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              enabled: false,
              child: Text('Signed in as ${widget.user['username'] ?? ''}'),
            ),
            const PopupMenuItem(
              value: 'holidays',
              child: Text('Myanmar public holidays'),
            ),
            const PopupMenuItem(
              value: 'guest_import',
              child: Text('Manual Import Offline Money Tracker entries'),
            ),
            const PopupMenuItem(
              value: 'password',
              child: Text('Change password'),
            ),
            const PopupMenuItem(
              value: 'passkeys',
              child: Text('Passkey settings'),
            ),
            if (widget.user['isStaff'] == true)
              const PopupMenuItem(value: 'admin', child: Text('Admin tools')),
            const PopupMenuItem(value: 'logout', child: Text('Sign out')),
          ],
        ),
      ],
    ),
    body: selectedTab == 4
        ? GuestProfileListScreen(
            embedded: true,
            repository: _guestRepository,
            syncService: _guestSyncService,
            postJson: widget.api.postJson,
            getJson: widget.api.get,
            username: widget.user['username']?.toString(),
            onProfilesDeleted: reload,
          )
        : FutureBuilder<Map<String, dynamic>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const LinearProgressIndicator(minHeight: 2);
              }
              if (snapshot.hasError) {
                return ErrorPanel(
                  message: snapshot.error.toString(),
                  onRetry: reload,
                );
              }
              final data = snapshot.data!;
              months = (data['months'] as List? ?? [])
                  .cast<Map<String, dynamic>>();
              balances = (data['balances'] as List? ?? [])
                  .cast<Map<String, dynamic>>();
              return _tabContent(data);
            },
          ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: selectedTab,
      onDestinationSelected: (index) => setState(() => selectedTab = index),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.tune), label: 'Setup'),
        NavigationDestination(
          icon: Icon(Icons.pie_chart_outline),
          label: 'Budget',
        ),
        NavigationDestination(
          icon: Icon(Icons.receipt_long),
          label: 'Expenses',
        ),
        NavigationDestination(icon: Icon(Icons.insights), label: 'Summary'),
        NavigationDestination(
          icon: Icon(Icons.wallet_outlined),
          label: 'Tracker',
        ),
      ],
    ),
  );

  Widget _tabContent(Map<String, dynamic> data) {
    switch (selectedTab) {
      case 0:
        return SetupTab(
          api: widget.api,
          data: data,
          onChanged: reload,
          onCreateMonth: createMonth,
        );
      case 1:
        return BudgetTab(api: widget.api, data: data, onChanged: reload);
      case 2:
        return ExpensesTab(api: widget.api, data: data, onChanged: reload);
      default:
        return SummaryTab(api: widget.api, data: data);
    }
  }
}

class HowMuchScreen extends StatefulWidget {
  const HowMuchScreen({super.key, required this.api, required this.months});

  final Api api;
  final List<Map<String, dynamic>> months;

  @override
  State<HowMuchScreen> createState() => _HowMuchScreenState();
}

class _HowMuchScreenState extends State<HowMuchScreen> {
  late final List<Map<String, dynamic>> monthOptions;
  String? selectedPeriod;
  String selectedBalanceId = 'all';
  late Future<Map<String, dynamic>> future;

  @override
  void initState() {
    super.initState();
    final periods = <String, Map<String, dynamic>>{};
    for (final item in widget.months) {
      final key = '${item['year']}-${item['month']}';
      periods.putIfAbsent(key, () => item);
    }
    monthOptions = periods.values.toList()
      ..sort((a, b) {
        final aKey = (a['year'] as int) * 100 + (a['month'] as int);
        final bKey = (b['year'] as int) * 100 + (b['month'] as int);
        return bKey.compareTo(aKey);
      });
    if (monthOptions.isNotEmpty) {
      final latest = monthOptions.first;
      selectedPeriod = '${latest['year']}-${latest['month']}';
    }
    future = _fetch();
  }

  Future<Map<String, dynamic>> _fetch() {
    if (selectedPeriod == null) return Future.value({});
    final parts = selectedPeriod!.split('-');
    return widget.api.get(
      '/api/v1/how-much/?year=${parts[0]}&month=${parts[1]}'
      '&main_balance_id=$selectedBalanceId',
    );
  }

  void _reload() {
    setState(() => future = _fetch());
  }

  Future<void> _setLearning(bool enabled) async {
    try {
      await widget.api.post('/api/v1/how-much/learning/', {
        'enabled': enabled.toString(),
      });
      _reload();
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  Future<void> _saveReview(
    Map<String, dynamic> review,
    String decision,
    String groupName,
    String feedback,
  ) async {
    try {
      await widget.api.post('/api/v1/how-much/reviews/', {
        'category_name': review['categoryName']?.toString() ?? '',
        'side': review['side']?.toString() ?? '',
        'decision': decision,
        'group_name': groupName,
        'feedback_text': feedback,
      });
      _reload();
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('How Much')),
    body: monthOptions.isEmpty
        ? const Center(child: Text('Create a Main Balance to see analysis.'))
        : FutureBuilder<Map<String, dynamic>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return ErrorPanel(
                  message: snapshot.error.toString(),
                  onRetry: _reload,
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.data!;
              final totals = (data['totals'] as Map? ?? {})
                  .cast<String, dynamic>();
              final groups = (data['groups'] as List? ?? [])
                  .cast<Map<String, dynamic>>();
              final budgetRows = (data['budgetReviewRows'] as List? ?? [])
                  .cast<Map<String, dynamic>>();
              final actualRows = (data['actualReviewRows'] as List? ?? [])
                  .cast<Map<String, dynamic>>();
              final balances = (data['balances'] as List? ?? [])
                  .cast<Map<String, dynamic>>();
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedPeriod,
                    decoration: const InputDecoration(labelText: 'Month'),
                    items: monthOptions.map((item) {
                      final key = '${item['year']}-${item['month']}';
                      return DropdownMenuItem(
                        value: key,
                        child: Text(item['monthLabel']?.toString() ?? key),
                      );
                    }).toList(),
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        selectedPeriod = value;
                        selectedBalanceId = 'all';
                        future = _fetch();
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedBalanceId,
                    decoration: const InputDecoration(
                      labelText: 'Main Balance',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 'all',
                        child: Text('All Main Balances'),
                      ),
                      ...balances.map(
                        (balance) => DropdownMenuItem(
                          value: balance['id'].toString(),
                          child: Text(balance['name'].toString()),
                        ),
                      ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        selectedBalanceId = value;
                        future = _fetch();
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const LinearProgressIndicator(),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Opt in to AI learning'),
                    subtitle: const Text(
                      'Allow confirmed category reviews to be stored as future training examples.',
                    ),
                    value: data['aiLearningEnabled'] == true,
                    onChanged: _setLearning,
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _metric('Budget estimate', totals['budget']),
                      _metric('Actual spending', totals['actual']),
                      _metric('Remaining budget', totals['remaining']),
                      _metric(
                        'Main Balance left',
                        totals['mainBalanceRemaining'],
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  if (budgetRows.isNotEmpty || actualRows.isNotEmpty) ...[
                    Text(
                      'Review category groups',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    for (final row in [...budgetRows, ...actualRows])
                      _HowMuchReviewCard(
                        key: ValueKey('${row['side']}:${row['categoryName']}'),
                        review: row,
                        onSave: _saveReview,
                      ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    'Category groups',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  if (groups.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'No budget or spending records for this period.',
                        ),
                      ),
                    ),
                  for (final group in groups)
                    Card(
                      child: ListTile(
                        title: Text(group['name']?.toString() ?? ''),
                        subtitle: Text(
                          '${group['status']} · Budget ${group['budget']} · '
                          'Spent ${group['actual']} · Remaining ${group['remaining']}',
                        ),
                        isThreeLine: true,
                      ),
                    ),
                ],
              );
            },
          ),
  );

  Widget _metric(String label, dynamic amount) => SizedBox(
    width: 160,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 6),
            Text(
              '${amount ?? '0'} MMK',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
      ),
    ),
  );
}

class _HowMuchReviewCard extends StatefulWidget {
  const _HowMuchReviewCard({
    super.key,
    required this.review,
    required this.onSave,
  });

  final Map<String, dynamic> review;
  final Future<void> Function(Map<String, dynamic>, String, String, String)
  onSave;

  @override
  State<_HowMuchReviewCard> createState() => _HowMuchReviewCardState();
}

class _HowMuchReviewCardState extends State<_HowMuchReviewCard> {
  late final TextEditingController groupController;
  final feedbackController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final review = widget.review['review'] as Map?;
    groupController = TextEditingController(
      text:
          review?['groupName']?.toString() ??
          widget.review['suggestedGroup']?.toString() ??
          '',
    );
  }

  @override
  void dispose() {
    groupController.dispose();
    feedbackController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${widget.review['categoryName']} · ${widget.review['side']}'),
          Text(
            'Suggestion: ${widget.review['suggestedGroup']?.toString().isNotEmpty == true ? widget.review['suggestedGroup'] : 'Unclassified'}'
            ' (${widget.review['reviewStatus']})',
          ),
          TextField(
            controller: groupController,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Group name'),
          ),
          TextField(
            controller: feedbackController,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Optional feedback'),
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: groupController.text.trim().isEmpty
                    ? null
                    : () => widget.onSave(
                        widget.review,
                        'approved',
                        groupController.text.trim(),
                        feedbackController.text.trim(),
                      ),
                child: const Text('Approve'),
              ),
              TextButton(
                onPressed: groupController.text.trim().isEmpty
                    ? null
                    : () => widget.onSave(
                        widget.review,
                        'manual',
                        groupController.text.trim(),
                        feedbackController.text.trim(),
                      ),
                child: const Text('Save group'),
              ),
              TextButton(
                onPressed: () => widget.onSave(
                  widget.review,
                  'rejected',
                  '',
                  feedbackController.text.trim(),
                ),
                child: const Text('Reject'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _FormFieldSpec {
  const _FormFieldSpec(
    this.name,
    this.label, {
    this.initial = '',
    this.required = false,
    this.choices,
    this.allowEmptyChoice = false,
  });
  final String name;
  final String label;
  final String initial;
  final bool required;
  final Map<String, String>? choices;
  final bool allowEmptyChoice;
}

class _DataFormDialog extends StatefulWidget {
  const _DataFormDialog({
    required this.title,
    required this.fields,
    this.submitLabel = 'Save',
  });
  final String title;
  final List<_FormFieldSpec> fields;
  final String submitLabel;
  @override
  State<_DataFormDialog> createState() => _DataFormDialogState();
}

class _DataFormDialogState extends State<_DataFormDialog> {
  final formKey = GlobalKey<FormState>();
  late final Map<String, TextEditingController> controllers = {
    for (final field in widget.fields)
      field.name: TextEditingController(text: field.initial),
  };
  final selections = <String, String?>{};

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: widget.fields.map((field) {
              final choices = field.choices;
              if (choices != null) {
                final selected =
                    selections[field.name] ??
                    (choices.containsKey(field.initial) ? field.initial : null);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DropdownButtonFormField<String>(
                    initialValue: selected,
                    decoration: InputDecoration(labelText: field.label),
                    items: choices.entries
                        .map(
                          (entry) => DropdownMenuItem(
                            value: entry.key,
                            child: Text(
                              entry.value,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    validator: field.required || !field.allowEmptyChoice
                        ? (value) => value == null
                              ? 'Select ${field.label.toLowerCase()}.'
                              : null
                        : null,
                    onChanged: (value) => setState(() {
                      selections[field.name] = value;
                    }),
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  controller: controllers[field.name],
                  keyboardType:
                      field.name.contains('amount') ||
                          field.name == 'year' ||
                          field.name == 'month'
                      ? TextInputType.number
                      : TextInputType.text,
                  decoration: InputDecoration(labelText: field.label),
                  validator:
                      field.required &&
                          field.name != 'amount' &&
                          field.name != 'total_money'
                      ? (value) => value == null || value.trim().isEmpty
                            ? 'Enter ${field.label.toLowerCase()}.'
                            : null
                      : null,
                ),
              );
            }).toList(),
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (!formKey.currentState!.validate()) return;
          final result = <String, String>{
            for (final field in widget.fields)
              field.name: field.choices == null
                  ? controllers[field.name]!.text.trim()
                  : selections[field.name] ?? field.initial,
          };
          Navigator.pop(context, result);
        },
        child: Text(widget.submitLabel),
      ),
    ],
  );
}

class _DailySpendDialog extends StatefulWidget {
  const _DailySpendDialog({
    required this.title,
    required this.categories,
    required this.subBalances,
    required this.subMode,
    required this.initialSubBalanceId,
    required this.submitLabel,
  });

  final String title;
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> subBalances;
  final bool subMode;
  final int? initialSubBalanceId;
  final String submitLabel;

  @override
  State<_DailySpendDialog> createState() => _DailySpendDialogState();
}

class _DailySpendDialogState extends State<_DailySpendDialog> {
  final List<GlobalKey<FormState>> formKeys = [GlobalKey<FormState>()];
  final List<TextEditingController> amountControllers = [
    TextEditingController(),
  ];
  final List<TextEditingController> noteControllers = [TextEditingController()];
  final List<TextEditingController> manualCategoryControllers = [
    TextEditingController(),
  ];
  final List<DateTime> selectedDates = [DateTime.now()];
  late int? selectedSubBalanceId = widget.subMode
      ? (widget.subBalances.any(
              (item) => item['id'] == widget.initialSubBalanceId,
            )
            ? widget.initialSubBalanceId
            : (widget.subBalances.isEmpty
                  ? null
                  : widget.subBalances.first['id'] as int))
      : null;
  final List<int?> selectedCategoryIds = [null];

  List<Map<String, dynamic>> get availableCategories => widget.categories
      .where(
        (item) => widget.subMode
            ? item['sub_balance_id'] == selectedSubBalanceId
            : item['sub_balance_id'] == null,
      )
      .toList();

  @override
  void dispose() {
    for (final controller in amountControllers) {
      controller.dispose();
    }
    for (final controller in noteControllers) {
      controller.dispose();
    }
    for (final controller in manualCategoryControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = availableCategories;
    for (var index = 0; index < selectedCategoryIds.length; index++) {
      final selectedCategoryId = selectedCategoryIds[index];
      if (selectedCategoryId != null &&
          !categories.any((item) => item['id'] == selectedCategoryId)) {
        selectedCategoryIds[index] = null;
      }
    }
    return AlertDialog(
      title: Text(widget.title),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.subMode)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: selectedSubBalanceId,
                  decoration: const InputDecoration(labelText: 'Sub-Balance'),
                  items: widget.subBalances
                      .map(
                        (item) => DropdownMenuItem<int>(
                          value: item['id'] as int,
                          child: Text(
                            item['name'].toString(),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  validator: (value) =>
                      value == null ? 'Select a Sub-Balance.' : null,
                  onChanged: (value) => setState(() {
                    selectedSubBalanceId = value;
                    for (
                      var index = 0;
                      index < selectedCategoryIds.length;
                      index++
                    ) {
                      selectedCategoryIds[index] = null;
                    }
                  }),
                ),
              ),
            if (categories.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'No saved categories yet. Enter a category name below to create one while recording spending.',
                ),
              ),
            for (var index = 0; index < amountControllers.length; index++)
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Form(
                    key: formKeys[index],
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Expense ${index + 1}',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                            if (amountControllers.length > 1)
                              IconButton(
                                tooltip: 'Remove expense',
                                onPressed: () => setState(() {
                                  amountControllers.removeAt(index).dispose();
                                  noteControllers.removeAt(index).dispose();
                                  manualCategoryControllers
                                      .removeAt(index)
                                      .dispose();
                                  selectedDates.removeAt(index);
                                  selectedCategoryIds.removeAt(index);
                                  formKeys.removeAt(index);
                                }),
                                icon: const Icon(Icons.delete_outline),
                              ),
                          ],
                        ),
                        if (categories.isNotEmpty) ...[
                          DropdownButtonFormField<int>(
                            isExpanded: true,
                            initialValue: selectedCategoryIds[index],
                            decoration: const InputDecoration(
                              labelText: 'Category',
                              hintText: 'Choose a category',
                            ),
                            items: categories
                                .map(
                                  (item) => DropdownMenuItem<int>(
                                    value: item['id'] as int,
                                    child: Text(
                                      item['name'].toString(),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            validator: (value) =>
                                value == null &&
                                    manualCategoryControllers[index].text
                                        .trim()
                                        .isEmpty
                                ? 'Choose a category or enter one below.'
                                : null,
                            onChanged: (value) => setState(
                              () => selectedCategoryIds[index] = value,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        TextFormField(
                          controller: manualCategoryControllers[index],
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Or enter category name',
                            helperText:
                                'Leave blank to use the selected category.',
                          ),
                        ),
                        const SizedBox(height: 8),
                        InputDecorator(
                          decoration: const InputDecoration(labelText: 'Date'),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${selectedDates[index].year}-${selectedDates[index].month.toString().padLeft(2, '0')}-${selectedDates[index].day.toString().padLeft(2, '0')}',
                                ),
                              ),
                              IconButton(
                                tooltip: 'Choose date',
                                onPressed: () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: selectedDates[index],
                                    firstDate: DateTime(1900),
                                    lastDate: DateTime(2100),
                                  );
                                  if (picked != null) {
                                    setState(
                                      () => selectedDates[index] = picked,
                                    );
                                  }
                                },
                                icon: const Icon(Icons.calendar_month_outlined),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: amountControllers[index],
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Amount (MMK)',
                          ),
                          validator: (value) {
                            final amount = int.tryParse((value ?? '').trim());
                            return amount == null || amount <= 0
                                ? 'Enter an amount greater than zero.'
                                : null;
                          },
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: noteControllers[index],
                          decoration: const InputDecoration(
                            labelText: 'Note (optional)',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => setState(() {
                  formKeys.add(GlobalKey<FormState>());
                  amountControllers.add(TextEditingController());
                  noteControllers.add(TextEditingController());
                  manualCategoryControllers.add(TextEditingController());
                  selectedDates.add(selectedDates.last);
                  selectedCategoryIds.add(null);
                }),
                icon: const Icon(Icons.add),
                label: const Text('Add another expense'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: widget.subMode && widget.subBalances.isEmpty
              ? null
              : () {
                  if (!formKeys.every((key) => key.currentState!.validate())) {
                    return;
                  }
                  Navigator.pop(context, [
                    for (
                      var index = 0;
                      index < amountControllers.length;
                      index++
                    )
                      <String, String>{
                        if (widget.subMode)
                          'sub_balance': '$selectedSubBalanceId',
                        'category':
                            selectedCategoryIds[index]?.toString() ?? '',
                        'manual_category_name': manualCategoryControllers[index]
                            .text
                            .trim(),
                        'expense_date':
                            '${selectedDates[index].year.toString().padLeft(4, '0')}-${selectedDates[index].month.toString().padLeft(2, '0')}-${selectedDates[index].day.toString().padLeft(2, '0')}',
                        'amount': amountControllers[index].text.trim(),
                        'note': noteControllers[index].text.trim(),
                      },
                  ]);
                },
          child: Text(
            widget.subMode ? widget.submitLabel : 'Add daily expense',
          ),
        ),
      ],
    );
  }
}

Future<bool> _confirmAction(
  BuildContext context,
  String title,
  String detail,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;

class _MainBalancePicker extends StatefulWidget {
  const _MainBalancePicker({required this.months});
  final List<Map<String, dynamic>> months;
  @override
  State<_MainBalancePicker> createState() => _MainBalancePickerState();
}

class _MainBalancePickerState extends State<_MainBalancePicker> {
  late int selected = widget.months.first['id'] as int;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Select Main Balance'),
    content: DropdownButtonFormField<int>(
      initialValue: selected,
      decoration: const InputDecoration(labelText: 'Main Balance'),
      items: widget.months
          .map(
            (month) => DropdownMenuItem(
              value: month['id'] as int,
              child: Text('${month['name']} · ${month['monthLabel']}'),
            ),
          )
          .toList(),
      onChanged: (value) {
        if (value != null) {
          setState(() {
            selected = value;
          });
        }
      },
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, selected),
        child: const Text('Continue'),
      ),
    ],
  );
}

class SetupTab extends StatelessWidget {
  const SetupTab({
    super.key,
    required this.api,
    required this.data,
    required this.onChanged,
    required this.onCreateMonth,
  });
  final Api api;
  final Map<String, dynamic> data;
  final VoidCallback onChanged;
  final VoidCallback onCreateMonth;

  Future<void> _createBalance(BuildContext context) async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _DataFormDialog(
        title: 'Add wallet group',
        fields: [_FormFieldSpec('name', 'Wallet group name', required: true)],
        submitLabel: 'Add',
      ),
    );
    if (!context.mounted || values == null) return;
    try {
      await api.post('/api/v1/dashboard/actions/', {
        'action': 'create_balance',
        ...values,
      });
      onChanged();
    } catch (error) {
      if (context.mounted) _showError(context, error);
    }
  }

  Future<void> _createSubBalance(
    BuildContext context,
    List<Map<String, dynamic>> months,
  ) async {
    if (months.isEmpty) return;
    final monthId = await showDialog<int>(
      context: context,
      builder: (_) => _MainBalancePicker(months: months),
    );
    if (!context.mounted || monthId == null) return;
    final month = months.firstWhere((item) => item['id'] == monthId);
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => SubBalanceDialog(
        year: month['year'] as int,
        month: month['month'] as int,
      ),
    );
    if (!context.mounted || values == null) return;
    try {
      await api.post('/api/v1/dashboard/actions/', {
        'action': 'create_sub_balance',
        'budget_month': '$monthId',
        ...values,
      });
      onChanged();
    } catch (error) {
      if (context.mounted) _showError(context, error);
    }
  }

  Future<void> _editMonth(
    BuildContext context,
    Map<String, dynamic> month,
  ) async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _DataFormDialog(
        title: 'Edit Main Balance',
        fields: [
          _FormFieldSpec(
            'name',
            'Main Balance name',
            initial: month['name'].toString(),
            required: true,
          ),
          _FormFieldSpec(
            'total_money',
            'Total Main Balance (MMK)',
            initial: month['totalMoney'].toString(),
            required: true,
          ),
        ],
        submitLabel: 'Save changes',
      ),
    );
    if (!context.mounted || values == null) return;
    try {
      await api.post('/api/v1/dashboard/actions/', {
        'action': 'edit_budget_month',
        'budget_month_id': '${month['id']}',
        ...values,
      });
      onChanged();
    } catch (error) {
      if (context.mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final months = (data['months'] as List? ?? []).cast<Map<String, dynamic>>();
    final groups = (data['balances'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    return RefreshIndicator(
      onRefresh: () async => onChanged(),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Dashboard · Setup',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Manage wallet groups, Main Balances, and named Sub Balances.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton.icon(
                onPressed: () => _createBalance(context),
                icon: const Icon(Icons.account_balance_wallet_outlined),
                label: const Text('Add wallet group'),
              ),
              FilledButton.icon(
                onPressed: onCreateMonth,
                icon: const Icon(Icons.add),
                label: const Text('Create Main Balance'),
              ),
              OutlinedButton.icon(
                onPressed: months.isEmpty
                    ? null
                    : () => _createSubBalance(context, months),
                icon: const Icon(Icons.savings_outlined),
                label: const Text('Create Sub Balance'),
              ),
            ],
          ),
          const SectionTitle('Wallet Groups'),
          if (groups.isEmpty) const _EmptyMessage('No wallet groups yet.'),
          ...groups.map(
            (group) => Card(
              child: ListTile(
                leading: Icon(
                  Icons.wallet_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(group['name'].toString()),
                subtitle: Text(
                  '${months.where((month) => '${month['balance']}' == group['name']).length} Main Balances',
                ),
                trailing: IconButton(
                  tooltip: 'Delete wallet group',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final yes = await _confirmAction(
                      context,
                      'Delete wallet group?',
                      'Its Main Balances must be deleted first.',
                    );
                    if (!yes || !context.mounted) return;
                    try {
                      await api.post('/api/v1/dashboard/actions/', {
                        'action': 'delete_balance',
                        'balance_id': '${group['id']}',
                      });
                      onChanged();
                    } catch (error) {
                      if (context.mounted) _showError(context, error);
                    }
                  },
                ),
              ),
            ),
          ),
          const SectionTitle('Your Main Balances'),
          if (months.isEmpty)
            const _EmptyMessage(
              'No Main Balances yet. Create one to get started.',
            ),
          ...months.map(
            (month) => Card(
              child: Column(
                children: [
                  ListTile(
                    title: Text(
                      month['name'].toString(),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${month['monthLabel']} · ${month['balance'] ?? 'Wallet'} · ${_money(month['totalMoney'])} MMK',
                    ),
                    trailing: IconButton(
                      tooltip: 'Open Main Balance',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              MonthScreen(id: month['id'] as int, api: api),
                        ),
                      ).then((_) => onChanged()),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      children: [
                        TextButton.icon(
                          onPressed: () => _editMonth(context, month),
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Edit'),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            final yes = await _confirmAction(
                              context,
                              'Delete Main Balance?',
                              'This also deletes its Sub Balances, categories, transactions, and report history.',
                            );
                            if (!yes || !context.mounted) return;
                            try {
                              await api.post('/api/v1/dashboard/actions/', {
                                'action': 'delete_budget_month',
                                'budget_month_id': '${month['id']}',
                              });
                              onChanged();
                            } catch (error) {
                              if (context.mounted) _showError(context, error);
                            }
                          },
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Delete'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 48),
        ],
      ),
    );
  }
}

class BudgetTab extends StatefulWidget {
  const BudgetTab({
    super.key,
    required this.api,
    required this.data,
    required this.onChanged,
  });
  final Api api;
  final Map<String, dynamic> data;
  final VoidCallback onChanged;
  @override
  State<BudgetTab> createState() => _BudgetTabState();
}

class _BudgetTabState extends State<BudgetTab> {
  int? monthId;
  Future<Map<String, dynamic>>? detail;

  void _selectMonth(int? id) {
    setState(() {
      monthId = id;
      detail = id == null ? null : widget.api.get('/api/v1/main-balances/$id/');
    });
  }

  Future<void> _periodBudget(
    Map<String, dynamic> month,
    List<Map<String, dynamic>> categories,
  ) async {
    final period = {
      for (final index in [1, 2, 3])
        'period_$index':
            categories
                .where((item) => item['period_index'] == index)
                .map((item) => item['estimated_amount'].toString())
                .firstOrNull ??
            '0',
    };
    final fields = <_FormFieldSpec>[
      for (var index = 1; index <= 3; index++)
        _FormFieldSpec(
          'period_$index',
          'Days ${index == 1
              ? '1-10'
              : index == 2
              ? '11-20'
              : '21-end'} (MMK)',
          initial: period['period_$index']!,
        ),
      for (var index = 1; index <= 5; index++) ...[
        _FormFieldSpec(
          'custom_name_$index',
          'Custom category $index name',
          initial:
              categories
                  .where((item) => item['period_index'] == null)
                  .map((item) => item['name'].toString())
                  .elementAtOrNull(index - 1) ??
              '',
        ),
        _FormFieldSpec(
          'custom_amount_$index',
          'Custom category $index amount (MMK)',
          initial:
              categories
                  .where((item) => item['period_index'] == null)
                  .map((item) => item['estimated_amount'].toString())
                  .elementAtOrNull(index - 1) ??
              '0',
        ),
      ],
    ];
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _DataFormDialog(
        title: 'Set Category Budget Estimates',
        fields: fields,
        submitLabel: 'Save budgets',
      ),
    );
    if (!mounted || values == null) return;
    try {
      await widget.api.post('/api/v1/dashboard/actions/', {
        'action': 'save_period_budget',
        'budget_month': '${month['id']}',
        ...values,
      });
      widget.onChanged();
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  Future<void> _customBudget(
    Map<String, dynamic> month,
    List<Map<String, dynamic>> categories,
  ) async {
    final options = {
      '': 'Create new category',
      for (final item in categories.where(
        (item) => item['period_index'] == null,
      ))
        '${item['id']}': item['name'].toString(),
    };
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _DataFormDialog(
        title: 'Manage Custom Expense Category',
        fields: [
          _FormFieldSpec(
            'category',
            'Existing custom category',
            choices: options,
            allowEmptyChoice: true,
          ),
          const _FormFieldSpec(
            'new_category_name',
            'Or write a new category name',
          ),
          const _FormFieldSpec('estimated_amount', 'Budget amount (MMK)'),
        ],
        submitLabel: 'Save category budget',
      ),
    );
    if (!mounted || values == null) return;
    try {
      await widget.api.post('/api/v1/dashboard/actions/', {
        'action': 'save_custom_category_budget',
        'budget_month': '${month['id']}',
        'category': values['category'] ?? '',
        'new_category_name':
            values['category'] == null || values['category']!.isEmpty
            ? (values['new_category_name'] ?? '')
            : '',
        'estimated_amount': values['estimated_amount'] ?? '0',
      });
      widget.onChanged();
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final months = (widget.data['months'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    final selectedId =
        monthId ?? (months.isEmpty ? null : months.first['id'] as int);
    final month = months.where((item) => item['id'] == selectedId).firstOrNull;
    if (month != null && detail == null) {
      monthId = selectedId;
      detail = widget.api.get('/api/v1/main-balances/$selectedId/');
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Dashboard · Budget',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 16),
        if (months.isEmpty)
          const _EmptyMessage(
            'Create a Main Balance first to set category budgets.',
          )
        else
          DropdownButtonFormField<int>(
            initialValue: selectedId,
            decoration: const InputDecoration(labelText: 'Budget Month'),
            items: months
                .map(
                  (item) => DropdownMenuItem(
                    value: item['id'] as int,
                    child: Text('${item['monthLabel']} · ${item['name']}'),
                  ),
                )
                .toList(),
            onChanged: _selectMonth,
          ),
        if (month != null)
          FutureBuilder<Map<String, dynamic>>(
            future: detail,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return ErrorPanel(
                  message: snapshot.error.toString(),
                  onRetry: () => _selectMonth(month['id'] as int),
                );
              }
              final categories = (snapshot.data?['categories'] as List? ?? [])
                  .cast<Map<String, dynamic>>();
              final mainCategories = categories
                  .where((item) => item['sub_balance_id'] == null)
                  .toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 18),
                  Text(
                    'Set budgets for the three reporting periods and up to five custom categories. Django retains the existing total-money behavior.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _periodBudget(month, mainCategories),
                        icon: const Icon(Icons.tune),
                        label: const Text('Set period budgets'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _customBudget(month, mainCategories),
                        icon: const Icon(Icons.add),
                        label: const Text('Add or update custom budget'),
                      ),
                    ],
                  ),
                  const SectionTitle('Current Category Budgets'),
                  if (mainCategories.isEmpty)
                    const _EmptyMessage(
                      'No categories available for this Main Balance.',
                    ),
                  ...mainCategories.map(
                    (item) => Card(
                      child: ListTile(
                        title: Text(item['name'].toString()),
                        subtitle: Text(
                          item['period_index'] == null
                              ? 'Custom category'
                              : _periodLabel(item['period_index'] as int),
                        ),
                        trailing: Wrap(
                          spacing: 4,
                          children: [
                            TextButton(
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                final values =
                                    await showDialog<Map<String, String>>(
                                      context: context,
                                      builder: (_) => _DataFormDialog(
                                        title: 'Update ${item['name']} budget',
                                        fields: [
                                          _FormFieldSpec(
                                            'estimated_amount',
                                            'Estimated amount (MMK)',
                                            initial: item['estimated_amount']
                                                .toString(),
                                            required: true,
                                          ),
                                        ],
                                      ),
                                    );
                                if (!mounted || values == null) return;
                                try {
                                  await widget.api.post(
                                    '/api/v1/dashboard/actions/',
                                    {
                                      'action': 'update_category_budget',
                                      'category': '${item['id']}',
                                      ...values,
                                    },
                                  );
                                  widget.onChanged();
                                } catch (error) {
                                  if (mounted) {
                                    messenger.showSnackBar(
                                      SnackBar(content: Text(error.toString())),
                                    );
                                  }
                                }
                              },
                              child: const Text('Edit'),
                            ),
                            IconButton(
                              tooltip: 'Delete category budget',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                final yes = await _confirmAction(
                                  context,
                                  'Delete category budget?',
                                  'A category with expense or report history cannot be deleted.',
                                );
                                if (!yes || !mounted) return;
                                try {
                                  await widget.api.post(
                                    '/api/v1/dashboard/actions/',
                                    {
                                      'action': 'delete_category_budget',
                                      'category_id': '${item['id']}',
                                    },
                                  );
                                  widget.onChanged();
                                } catch (error) {
                                  if (mounted) {
                                    messenger.showSnackBar(
                                      SnackBar(content: Text(error.toString())),
                                    );
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                        leading: Text(
                          _money(item['estimated_amount']),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class SummaryTab extends StatefulWidget {
  const SummaryTab({super.key, required this.api, required this.data});
  final Api api;
  final Map<String, dynamic> data;

  @override
  State<SummaryTab> createState() => _SummaryTabState();
}

class _SummaryTabState extends State<SummaryTab> {
  final Map<int, Future<Map<String, dynamic>>> _reports = {};

  void _loadReport(int monthId) {
    if (_reports.containsKey(monthId)) return;
    setState(() {
      _reports[monthId] = widget.api.get(
        '/api/v1/main-balances/$monthId/report/',
      );
    });
  }

  Future<void> _retryReport(int monthId) async {
    final request = widget.api.get('/api/v1/main-balances/$monthId/report/');
    setState(() => _reports[monthId] = request);
    try {
      await request;
    } catch (_) {
      // FutureBuilder displays the request error and offers another retry.
    }
  }

  @override
  Widget build(BuildContext context) {
    final months = (widget.data['months'] as List? ?? [])
        .cast<Map<String, dynamic>>();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Dashboard � Summary',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Monthly overview for balances, spending, and remaining cash.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),
        ...months.map((month) {
          final monthId = month['id'] as int;
          final dashboardReport = (month['report'] as Map?) ?? const {};
          final reportFuture = _reports[monthId];
          return Card(
            child: ExpansionTile(
              title: Text('${month['monthLabel']} � ${month['name']}'),
              subtitle: Text(
                'Available ${_money(month['totalMoney'])} � Recorded spending ${_money(dashboardReport['total_actual_spent'])} MMK',
              ),
              onExpansionChanged: (expanded) {
                if (expanded) _loadReport(monthId);
              },
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                if (reportFuture == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Open this balance to load its report.'),
                  )
                else
                  FutureBuilder<Map<String, dynamic>>(
                    future: reportFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      if (snapshot.hasError) {
                        return ErrorPanel(
                          message: snapshot.error.toString(),
                          onRetry: () => _retryReport(monthId),
                        );
                      }
                      return _SummaryReport(report: snapshot.data!);
                    },
                  ),
              ],
            ),
          );
        }),
        if (months.isEmpty)
          const _EmptyMessage(
            'Create a Main Balance to unlock the Summary dashboard.',
          ),
      ],
    );
  }
}

class _SummaryReport extends StatelessWidget {
  const _SummaryReport({required this.report});
  final Map<String, dynamic> report;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          SummaryTile(
            label: 'Available money',
            value: _money(report['total_money']),
            icon: Icons.account_balance_wallet_outlined,
          ),
          SummaryTile(
            label: 'Main Balance direct spending',
            value: _money(report['direct_actual_spent']),
            icon: Icons.payments_outlined,
          ),
          SummaryTile(
            label: 'Sub Balance spending',
            value: _money(report['sub_balance_total_actual_spent']),
            icon: Icons.savings_outlined,
          ),
          SummaryTile(
            label: 'Combined spending',
            value: _money(report['combined_actual_spent']),
            icon: Icons.shopping_cart_outlined,
          ),
          SummaryTile(
            label: 'Remaining Balance',
            value: _money(report['remaining_balance']),
            icon: Icons.account_balance_outlined,
          ),
          SummaryTile(
            label: 'Monthly ${report['overall_status']}',
            value: _money(report['overall_difference']),
            icon: Icons.query_stats_outlined,
          ),
        ],
      ),
      const SectionTitle('Category Comparison'),
      ...(report['period_reports'] as List? ?? []).map(
        (row) => ListTile(
          title: Text(row['category_name'].toString()),
          subtitle: Text(
            '${row['status']} � Budget ${_money(row['budget_amount'])} � Actual ${_money(row['actual_amount'])}',
          ),
          trailing: Text(_money(row['difference'].toString())),
        ),
      ),
      const SectionTitle('Sub Balance Overview'),
      ...(report['sub_balance_rows'] as List? ?? []).map(
        (row) => ListTile(
          title: Text(row['name'].toString()),
          subtitle: Text(
            'Allocated ${_money(row['balance_amount'])} � Actual ${_money(row['total_actual_spent'])} � Remaining ${_money(row['remaining_balance'])}',
          ),
        ),
      ),
      if ((report['zero_spend_periods'] as List? ?? []).isNotEmpty)
        Text(
          'No spending: ${(report['zero_spend_periods'] as List).join(', ')}',
          style: TextStyle(color: Theme.of(context).colorScheme.tertiary),
        ),
    ],
  );
}

class _EmptyMessage extends StatelessWidget {
  const _EmptyMessage(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
  );
}

String _periodLabel(int index) => switch (index) {
  1 => 'Days 1-10',
  2 => 'Days 11-20',
  _ => 'Days 21-end',
};

void _showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(error.toString())));
}

class ExpensesTab extends StatefulWidget {
  const ExpensesTab({
    super.key,
    required this.api,
    required this.data,
    required this.onChanged,
  });
  final Api api;
  final Map<String, dynamic> data;
  final VoidCallback onChanged;
  @override
  State<ExpensesTab> createState() => _ExpensesTabState();
}

class _ExpensesTabState extends State<ExpensesTab> {
  int? monthId;
  int? subBalanceId;
  bool subMode = false;
  Future<Map<String, dynamic>>? detail;

  List<Map<String, dynamic>> get months =>
      (widget.data['months'] as List? ?? []).cast<Map<String, dynamic>>();

  void _loadMonth(int? id) {
    setState(() {
      monthId = id;
      subBalanceId = null;
      detail = id == null ? null : widget.api.get('/api/v1/main-balances/$id/');
    });
  }

  void _refresh() {
    final id = monthId;
    setState(() {
      detail = id == null ? null : widget.api.get('/api/v1/main-balances/$id/');
    });
    widget.onChanged();
  }

  Future<void> _submitAction(Map<String, String> fields) async {
    try {
      await widget.api.post('/api/v1/dashboard/actions/', fields);
      if (mounted) _refresh();
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  Future<void> _createExpense(
    Map<String, dynamic> month,
    List<Map<String, dynamic>> categories,
    List<Map<String, dynamic>> subs,
  ) async {
    final entries = await showDialog<List<Map<String, String>>>(
      context: context,
      builder: (_) => _DailySpendDialog(
        title: subMode
            ? 'Add Actual Money to a Sub-Balance'
            : 'Add Daily Expense',
        categories: categories,
        subBalances: subs,
        subMode: subMode,
        initialSubBalanceId: subBalanceId,
        submitLabel: subMode ? 'Add actual money' : 'Add expense',
      ),
    );
    if (entries == null) return;
    for (final entry in entries) {
      await _submitAction({
        'action': 'add_expense',
        'expense_type': subMode ? 'sub' : 'main',
        'budget_month': '${month['id']}',
        ...entry,
      });
    }
  }

  Future<void> _addExtraMoney(
    Map<String, dynamic> month,
    List<Map<String, dynamic>> categories,
  ) async {
    final mainCategories = categories.where(
      (item) => item['sub_balance_id'] == null,
    );
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _DataFormDialog(
        title: 'Add Unexpected Money',
        fields: [
          _FormFieldSpec(
            'category',
            'Existing category (optional)',
            choices: {
              '': 'Choose a category',
              for (final item in mainCategories)
                '${item['id']}': item['name'].toString(),
            },
          ),
          const _FormFieldSpec('new_category_name', 'Or create a new category'),
          _FormFieldSpec(
            'expense_date',
            'Date (YYYY-MM-DD)',
            initial:
                '${month['year']}-${month['month'].toString().padLeft(2, '0')}-01',
            required: true,
          ),
          const _FormFieldSpec('amount', 'Amount (MMK)', required: true),
          const _FormFieldSpec('note', 'Note (optional)'),
        ],
        submitLabel: 'Add extra money',
      ),
    );
    if (values == null) return;
    await _submitAction({
      'action': 'add_extra_money',
      'budget_month': '${month['id']}',
      ...values,
    });
  }

  Future<void> _editExpense(
    Map<String, dynamic> month,
    Map<String, dynamic> expense,
    List<Map<String, dynamic>> categories,
    List<Map<String, dynamic>> subs,
  ) async {
    final expenseSubId = expense['sub_balance_id'];
    final selectedCategories = categories.where(
      (item) => item['sub_balance_id'] == expenseSubId,
    );
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _DataFormDialog(
        title: 'Update Expense',
        fields: [
          _FormFieldSpec(
            'category',
            'Category',
            required: true,
            initial: '${expense['category_id']}',
            choices: {
              for (final item in selectedCategories)
                '${item['id']}': item['name'].toString(),
            },
          ),
          _FormFieldSpec(
            'expense_date',
            'Date (YYYY-MM-DD)',
            initial: expense['expense_date'].toString(),
            required: true,
          ),
          _FormFieldSpec(
            'amount',
            'Amount (MMK)',
            initial: expense['amount'].toString(),
            required: true,
          ),
          _FormFieldSpec(
            'note',
            'Note (optional)',
            initial: expense['note']?.toString() ?? '',
          ),
        ],
        submitLabel: 'Update expense',
      ),
    );
    if (values == null) return;
    await _submitAction({
      'action': 'update_expense',
      'expense_type': expenseSubId == null ? 'main' : 'sub',
      'expense_id': '${expense['id']}',
      'budget_month': '${month['id']}',
      if (expenseSubId != null) 'sub_balance': '$expenseSubId',
      ...values,
    });
  }

  Future<void> _deleteExpense(Map<String, dynamic> expense) async {
    final profileUuid = expense['source_profile_uuid']?.toString();
    final isQuickTracker = profileUuid != null && profileUuid.isNotEmpty;
    final profileName =
        (expense['quick_tracker_profile_name'] ?? expense['note'] ?? '')
            .toString();
    final yes = await _confirmAction(
      context,
      isQuickTracker ? 'Delete Quick Tracker profile?' : 'Delete this expense?',
      isQuickTracker
          ? 'This will permanently delete "$profileName", all of its entries, balances, and synchronized Daily Expense records, and stop auto-sync for it.'
          : 'The record will be permanently removed.',
    );
    if (!yes) return;
    await _submitAction({
      'action': 'delete_expense',
      'expense_id': '${expense['id']}',
      if (isQuickTracker) 'delete_profile': 'true',
    });
    if (isQuickTracker) {
      await guestRepository.deleteProfile(profileUuid);
      await guestRepository.purgeDeletedProfiles([profileUuid]);
    }
  }

  Future<void> _finishMonth(Map<String, dynamic> month) async {
    final yes = await _confirmAction(
      context,
      'Finish and email monthly report?',
      'Django will generate the report and send it using the existing email service.',
    );
    if (!yes) return;
    await _submitAction({
      'action': 'finish_month',
      'budget_month_id': '${month['id']}',
    });
  }

  @override
  Widget build(BuildContext context) {
    final selectedId =
        monthId ?? (months.isEmpty ? null : months.first['id'] as int);
    final month = months.where((item) => item['id'] == selectedId).firstOrNull;
    if (month != null && detail == null) {
      monthId = selectedId;
      detail = widget.api.get('/api/v1/main-balances/$selectedId/');
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Dashboard · Daily Expenses',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 16),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Main Balance')),
            ButtonSegment(value: true, label: Text('Sub-Balance')),
          ],
          selected: {subMode},
          onSelectionChanged: (value) => setState(() {
            subMode = value.first;
          }),
        ),
        const SizedBox(height: 14),
        if (months.isEmpty)
          const _EmptyMessage(
            'Create a Main Balance before recording expenses.',
          )
        else
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: selectedId,
            decoration: const InputDecoration(labelText: 'Budget Month'),
            items: months
                .map(
                  (item) => DropdownMenuItem(
                    value: item['id'] as int,
                    child: Text(
                      '${item['monthLabel']} · ${item['name']}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: _loadMonth,
          ),
        if (month != null)
          FutureBuilder<Map<String, dynamic>>(
            future: detail,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return ErrorPanel(
                  message: snapshot.error.toString(),
                  onRetry: () => _loadMonth(selectedId),
                );
              }
              final payload = snapshot.data!;
              final categories = (payload['categories'] as List? ?? [])
                  .cast<Map<String, dynamic>>();
              final subs = (payload['subBalances'] as List? ?? [])
                  .cast<Map<String, dynamic>>();
              final subNames = {
                for (final sub in subs) sub['id']: sub['name'].toString(),
              };
              final expenses = (payload['expenses'] as List? ?? [])
                  .cast<Map<String, dynamic>>()
                  .where(
                    (item) => subMode
                        ? item['sub_balance_id'] != null
                        : item['sub_balance_id'] == null,
                  )
                  .where(
                    (item) =>
                        !subMode ||
                        subBalanceId == null ||
                        item['sub_balance_id'] == subBalanceId,
                  )
                  .toList();
              final report = (payload['report'] as Map).cast<String, dynamic>();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (subMode && subs.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      isExpanded: true,
                      initialValue:
                          subBalanceId != null &&
                              subs.any((item) => item['id'] == subBalanceId)
                          ? subBalanceId
                          : null,
                      decoration: const InputDecoration(
                        labelText: 'Filter Sub-Balance records',
                      ),
                      items: [
                        const DropdownMenuItem<int>(
                          value: null,
                          child: Text(
                            'All Sub-Balances',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ...subs.map(
                          (item) => DropdownMenuItem(
                            value: item['id'] as int,
                            child: Text(
                              item['name'].toString(),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (value) => setState(() {
                        subBalanceId = value;
                      }),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: () =>
                            _createExpense(month, categories, subs),
                        icon: const Icon(Icons.add_card),
                        label: Text(
                          subMode ? 'Add Actual Money' : 'Add Daily Expense',
                        ),
                      ),
                      if (!subMode)
                        OutlinedButton.icon(
                          onPressed: () => _addExtraMoney(month, categories),
                          icon: const Icon(Icons.add_circle_outline),
                          label: const Text('Add Unexpected Money'),
                        ),
                    ],
                  ),
                  if (subMode && subBalanceId != null) ...[
                    const SectionTitle('Sub-Balance totals'),
                    ...subs
                        .where((item) => item['id'] == subBalanceId)
                        .map(
                          (item) => Card(
                            child: ListTile(
                              title: Text(item['name'].toString()),
                              subtitle: Text(
                                'Opening balance ${_money(item['balance_amount'])} MMK',
                              ),
                            ),
                          ),
                        ),
                  ] else if (!subMode) ...[
                    const SectionTitle('Main Balance totals'),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SummaryTile(
                          label: 'Total money',
                          value: _money(report['total_money']),
                          icon: Icons.account_balance_wallet_outlined,
                        ),
                        SummaryTile(
                          label: 'Direct actual spending',
                          value: _money(report['direct_actual_spent']),
                          icon: Icons.payments_outlined,
                        ),
                        SummaryTile(
                          label: 'Combined actual spending',
                          value: _money(report['combined_actual_spent']),
                          icon: Icons.shopping_cart_outlined,
                        ),
                        SummaryTile(
                          label: 'Remaining balance',
                          value: _money(report['remaining_balance']),
                          icon: Icons.savings_outlined,
                        ),
                      ],
                    ),
                  ],
                  const SectionTitle('Actual Money'),
                  if (expenses.isEmpty)
                    _EmptyMessage(
                      subMode
                          ? 'No Sub-Balance Actual Money recorded for this Main Balance month yet.'
                          : 'No expenses recorded yet.',
                    ),
                  ...expenses.map((item) {
                    final profileUuid = item['source_profile_uuid']?.toString();
                    final isQuickTracker =
                        profileUuid != null && profileUuid.isNotEmpty;
                    final displayName = isQuickTracker
                        ? (item['quick_tracker_profile_name'] ??
                                  item['note'] ??
                                  '')
                              .toString()
                        : item['category__name'].toString();
                    return Card(
                      child: ListTile(
                        title: Text(
                          '$displayName · ${_money(item['amount'])} MMK',
                        ),
                        subtitle: isQuickTracker
                            ? null
                            : Text(
                                '${item['expense_date']} · ${subMode ? '${subNames[item['sub_balance_id']] ?? 'Sub-Balance'} · ' : ''}${item['note'] ?? ''}',
                              ),
                        onTap: !isQuickTracker
                            ? null
                            : () async {
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => QuickTrackerDetailScreen(
                                      profileUuid: profileUuid,
                                      initialName: displayName,
                                      getJson: widget.api.get,
                                      postJson: widget.api.postJson,
                                      repository: guestRepository,
                                    ),
                                  ),
                                );
                                _refresh();
                              },
                        trailing: Wrap(
                          spacing: 0,
                          children: [
                            if (!isQuickTracker)
                              IconButton(
                                tooltip: 'Edit expense',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () =>
                                    _editExpense(month, item, categories, subs),
                              ),
                            IconButton(
                              tooltip: isQuickTracker
                                  ? 'Delete Quick Tracker profile'
                                  : 'Delete expense',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _deleteExpense(item),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  if (!subMode) ...[
                    const SectionTitle('Budget vs Actual by Category'),
                    ...(report['period_reports'] as List? ?? []).map(
                      (item) => ListTile(
                        title: Text(item['category_name'].toString()),
                        subtitle: Text(
                          '${item['status']} · ${_periodLabel((item['start_day'] ?? 21) <= 10
                              ? 1
                              : (item['start_day'] ?? 21) <= 20
                              ? 2
                              : 3)}',
                        ),
                        trailing: Text(
                          '${_money(item['budget_amount'])} / ${_money(item['actual_amount'])} MMK',
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.tonalIcon(
                        onPressed: () => _finishMonth(month),
                        icon: const Icon(Icons.mark_email_read_outlined),
                        label: const Text('Finish and Email Monthly Report'),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
      ],
    );
  }
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.api, required this.months});
  final Api api;
  final List<Map<String, dynamic>> months;
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  int? selectedMonthId;
  final Map<int, Map<String, dynamic>> reports = {};
  final Set<int> loadingReports = {};
  final Map<int, Object> reportErrors = {};

  @override
  void initState() {
    super.initState();
    if (widget.months.isNotEmpty) {
      selectedMonthId = widget.months.first['id'] as int;
      _loadReport(selectedMonthId!);
    }
  }

  Future<void> _loadReport(int monthId) async {
    if (reports.containsKey(monthId) || loadingReports.contains(monthId)) {
      return;
    }
    setState(() {
      loadingReports.add(monthId);
      reportErrors.remove(monthId);
    });
    try {
      final report = await widget.api.get(
        '/api/v1/main-balances/$monthId/report/',
      );
      if (mounted) {
        setState(() {
          reports[monthId] = report;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          reportErrors[monthId] = error;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          loadingReports.remove(monthId);
        });
      }
    }
  }

  void _selectMonth(int? monthId) {
    setState(() {
      selectedMonthId = monthId;
    });
    if (monthId != null) _loadReport(monthId);
  }

  @override
  Widget build(BuildContext context) {
    final selected =
        selectedMonthId ??
        (widget.months.isEmpty ? null : widget.months.first['id'] as int);
    final month = widget.months
        .where((item) => item['id'] == selected)
        .firstOrNull;
    final report = selected == null ? null : reports[selected];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reports'),
        actions: const [ThemeToggleButton()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Reports',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Compare Main Balance direct category budgets with actual spending, separately from Sub-Balances.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          if (widget.months.isEmpty)
            const _EmptyMessage('Create a Main Balance to generate a report.')
          else
            DropdownButtonFormField<int>(
              initialValue: selected,
              decoration: const InputDecoration(labelText: 'Budget Month'),
              items: widget.months
                  .map(
                    (item) => DropdownMenuItem(
                      value: item['id'] as int,
                      child: Text('${item['monthLabel']} · ${item['name']}'),
                    ),
                  )
                  .toList(),
              onChanged: _selectMonth,
            ),
          if (selected != null && loadingReports.contains(selected))
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (selected != null && reportErrors.containsKey(selected))
            ErrorPanel(
              message: reportErrors[selected].toString(),
              onRetry: () {
                setState(() {
                  reportErrors.remove(selected);
                });
                _loadReport(selected);
              },
            ),
          if (report != null && month != null) ...[
            const SectionTitle('Monthly Summary'),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SummaryTile(
                  label: 'Total Money (Available)',
                  value: _money(report['total_money']),
                  icon: Icons.account_balance_wallet_outlined,
                ),
                SummaryTile(
                  label: 'Direct Actual Spending',
                  value: _money(report['direct_actual_spent']),
                  icon: Icons.payments_outlined,
                ),
                SummaryTile(
                  label: 'Combined Actual Spending',
                  value: _money(report['combined_actual_spent']),
                  icon: Icons.shopping_cart_outlined,
                ),
                SummaryTile(
                  label: 'Remaining Balance',
                  value: _money(report['remaining_balance']),
                  icon: Icons.savings_outlined,
                ),
                SummaryTile(
                  label: 'Adjusted Available Money',
                  value: _money(report['adjusted_total_money']),
                  icon: Icons.account_balance_outlined,
                ),
                SummaryTile(
                  label: 'Overall ${report['overall_status']}',
                  value: _money(report['overall_difference']),
                  icon: Icons.query_stats_outlined,
                ),
              ],
            ),
            if ((report['zero_spend_periods'] as List? ?? []).isNotEmpty)
              Text(
                'No spend: ${(report['zero_spend_periods'] as List).join(', ')}',
              ),
            const SectionTitle('Category Comparison (Budget vs Actual)'),
            ...((report['period_reports'] as List? ?? []).map(
              (item) => Card(
                child: ListTile(
                  title: Text(item['category_name'].toString()),
                  subtitle: Text(
                    '${item['start_day'] == null ? 'Monthly' : 'Days ${item['start_day']}-${item['end_day']}'} · ${item['status']}',
                  ),
                  trailing: Text(
                    'Budget ${_money(item['budget_amount'])}\nActual ${_money(item['actual_amount'])}',
                    textAlign: TextAlign.right,
                  ),
                ),
              ),
            )),
            const SectionTitle('Sub-Balance Actual Spending'),
            ...((report['sub_balance_rows'] as List? ?? []).map(
              (item) => Card(
                child: ExpansionTile(
                  title: Text(item['name'].toString()),
                  subtitle: Text(
                    'Allocated ${_money(item['balance_amount'])} · Actual ${_money(item['total_actual_spent'])} · Remaining ${_money(item['remaining_balance'])}',
                  ),
                  children: [
                    ...(item['categories'] as List? ?? []).map(
                      (category) => ListTile(
                        title: Text(category['name'].toString()),
                        subtitle: Text(
                          'Budget ${_money(category['budget_amount'])} · Actual ${_money(category['actual_amount'])}',
                        ),
                      ),
                    ),
                    ...(item['transactions'] as List? ?? []).map(
                      (transaction) => ListTile(
                        title: Text(transaction['category_name'].toString()),
                        subtitle: Text(
                          '${transaction['date']} · ${transaction['note'] ?? 'No note'}',
                        ),
                        trailing: Text('${_money(transaction['amount'])} MMK'),
                      ),
                    ),
                  ],
                ),
              ),
            )),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: () async {
                  try {
                    await widget.api.post(
                      '/api/v1/main-balances/$selected/report/actions/',
                      {'action': 'email'},
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Report email sent.')),
                      );
                    }
                  } catch (error) {
                    if (context.mounted) _showError(context, error);
                  }
                },
                icon: const Icon(Icons.email_outlined),
                label: Text('Send Total Report to ${month['name']}'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class MonthCard extends StatelessWidget {
  const MonthCard({
    super.key,
    required this.month,
    required this.api,
    required this.onChanged,
  });
  final Map<String, dynamic> month;
  final Api api;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) {
    final report = (month['report'] as Map?)?.cast<String, dynamic>() ?? {};
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => MonthScreen(id: month['id'] as int, api: api),
          ),
        ).then((_) => onChanged()),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      month['name']?.toString() ?? 'Main Balance',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '${month['monthLabel']}  ·  ${month['balance'] ?? 'Wallet'}',
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 22,
                runSpacing: 8,
                children: [
                  Metric(
                    label: 'Available',
                    value: _money(
                      report['remaining_balance'] ?? month['totalMoney'],
                    ),
                  ),
                  Metric(
                    label: 'Spent',
                    value: _money(report['combined_actual_spent']),
                  ),
                  Metric(label: 'Total', value: _money(month['totalMoney'])),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MonthScreen extends StatefulWidget {
  const MonthScreen({super.key, required this.id, required this.api});
  final int id;
  final Api api;
  @override
  State<MonthScreen> createState() => _MonthScreenState();
}

class _MonthScreenState extends State<MonthScreen> {
  late Future<Map<String, dynamic>> future;
  bool submitting = false;
  @override
  void initState() {
    super.initState();
    future = widget.api.get('/api/v1/main-balances/${widget.id}/');
  }

  void reload() => setState(() {
    future = widget.api.get('/api/v1/main-balances/${widget.id}/');
  });

  Future<void> _editMonth(Map<String, dynamic> data) async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _DataFormDialog(
        title: 'Edit Main Balance',
        fields: [
          _FormFieldSpec(
            'name',
            'Main Balance name',
            initial: data['name'].toString(),
            required: true,
          ),
          _FormFieldSpec(
            'total_money',
            'Total Main Balance (MMK)',
            initial: data['totalMoney'].toString(),
            required: true,
          ),
        ],
        submitLabel: 'Save changes',
      ),
    );
    if (!mounted || values == null) return;
    await _mainAction({'action': 'edit', ...values});
  }

  Future<void> _mainAction(Map<String, String> fields) async {
    if (submitting) return;
    setState(() {
      submitting = true;
    });
    try {
      await widget.api.post(
        '/api/v1/main-balances/${widget.id}/actions/',
        fields,
      );
      if (mounted) reload();
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) {
        setState(() {
          submitting = false;
        });
      }
    }
  }

  Future<void> _deleteMonth() async {
    final yes = await _confirmAction(
      context,
      'Delete Main Balance?',
      'This also deletes its Sub Balances, categories, transactions, and report history. This cannot be undone.',
    );
    if (!mounted || !yes || submitting) return;
    setState(() {
      submitting = true;
    });
    try {
      await widget.api.post('/api/v1/main-balances/${widget.id}/actions/', {
        'action': 'delete',
      });
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) {
        setState(() {
          submitting = false;
        });
      }
    }
  }

  Future<void> _subAction(int id, Map<String, String> fields) async {
    if (submitting) return;
    setState(() {
      submitting = true;
    });
    try {
      await widget.api.post('/api/v1/sub-balances/$id/actions/', fields);
      if (mounted) reload();
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) {
        setState(() {
          submitting = false;
        });
      }
    }
  }

  Future<void> _editSubBalance(Map<String, dynamic> sub) async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _DataFormDialog(
        title: 'Edit Sub Balance',
        fields: [
          _FormFieldSpec(
            'name',
            'Sub Balance name',
            initial: sub['name'].toString(),
            required: true,
          ),
          _FormFieldSpec(
            'balance_amount',
            'Opening Balance Amount (MMK)',
            initial: sub['balance_amount'].toString(),
          ),
          _FormFieldSpec(
            'balance_date',
            'Date (YYYY-MM-DD)',
            initial: sub['balance_date'].toString(),
            required: true,
          ),
        ],
      ),
    );
    if (!mounted || values == null) return;
    await _subAction(sub['id'] as int, {'action': 'edit', ...values});
  }

  Future<void> _handleSubAction(String action, Map<String, dynamic> sub) async {
    final id = sub['id'] as int;
    if (action == 'view') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SubScreen(id: id, api: widget.api),
        ),
      );
      if (mounted) reload();
    } else if (action == 'edit') {
      await _editSubBalance(sub);
    } else if (action == 'delete') {
      final yes = await _confirmAction(
        context,
        'Delete Sub Balance?',
        'Sub Balances with financial or report history cannot be deleted.',
      );
      if (mounted && yes) await _subAction(id, {'action': 'delete'});
    } else if (action == 'finish') {
      final yes = await _confirmAction(
        context,
        'Finish and email this Sub Balance?',
        'Django will generate and send its current report.',
      );
      if (mounted && yes) await _subAction(id, {'action': 'finish'});
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Main Balance'),
      actions: const [ThemeToggleButton()],
    ),
    body: FutureBuilder<Map<String, dynamic>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ErrorPanel(
            message: snapshot.error.toString(),
            onRetry: reload,
          );
        }
        final data = snapshot.data!;
        final report = (data['report'] as Map).cast<String, dynamic>();
        final subs = (data['subBalances'] as List).cast<Map<String, dynamic>>();
        final categories = (data['categories'] as List)
            .cast<Map<String, dynamic>>();
        final expenses = (data['expenses'] as List)
            .cast<Map<String, dynamic>>();
        return RefreshIndicator(
          onRefresh: () async => reload(),
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Text(
                data['name'].toString(),
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(data['monthLabel'].toString()),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: submitting ? null : () => _editMonth(data),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit Main Balance'),
                  ),
                  OutlinedButton.icon(
                    onPressed: submitting ? null : _deleteMonth,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete Main Balance'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _addExpense(data, categories),
                    icon: const Icon(Icons.add_card),
                    label: const Text('Record expense'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _addMoneyEntry(),
                    icon: const Icon(Icons.savings_outlined),
                    label: const Text('Add money entry'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _addCategoryBudget(data['id'] as int),
                    icon: const Icon(Icons.category_outlined),
                    label: const Text('Add custom category'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _sendReport(data['id'] as int),
                    icon: const Icon(Icons.email_outlined),
                    label: const Text('Email report'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _addSubBalance(data),
                    icon: const Icon(Icons.savings_outlined),
                    label: const Text('Add Sub Balance'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SummaryTile(
                    label: 'Main Balance',
                    value: _money(report['total_money']),
                    icon: Icons.account_balance,
                  ),
                  SummaryTile(
                    label: 'Main remaining',
                    value: _money(report['remaining_balance']),
                    icon: Icons.savings_outlined,
                  ),
                  SummaryTile(
                    label: 'Spent total',
                    value: _money(report['combined_actual_spent']),
                    icon: Icons.payments_outlined,
                  ),
                ],
              ),
              SectionTitle('Sub Balances'),
              if (subs.isEmpty) const Text('No Sub Balances'),
              ...subs.map(
                (sub) => Card(
                  child: ListTile(
                    title: Text(sub['name'].toString()),
                    subtitle: Text(
                      'Opening amount ${_money(sub['balance_amount'])} MMK',
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            SubScreen(id: sub['id'] as int, api: widget.api),
                      ),
                    ).then((_) => reload()),
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) => _handleSubAction(action, sub),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'view', child: Text('View')),
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                        PopupMenuItem(
                          value: 'finish',
                          child: Text('Finish and email'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SectionTitle('Money entries'),
              if ((data['inputBalances'] as List? ?? []).isEmpty)
                const Text('No money entries'),
              ...(data['inputBalances'] as List? ?? [])
                  .cast<Map<String, dynamic>>()
                  .map(
                    (entry) => ListTile(
                      title: Text(entry['category']?.toString() ?? 'Income'),
                      subtitle: Text(entry['note']?.toString() ?? ''),
                      trailing: Text('${_money(entry['amount'])} MMK'),
                    ),
                  ),
              SectionTitle('Budget categories'),
              ...categories
                  .where((c) => c['sub_balance_id'] == null)
                  .map(
                    (c) => ListTile(
                      title: Text(c['name'].toString()),
                      trailing: TextButton(
                        onPressed: () => _updateCategory(c),
                        child: Text('${_money(c['estimated_amount'])} MMK'),
                      ),
                    ),
                  ),
              SectionTitle('Recent expenses'),
              if (expenses.isEmpty) const Text('No recorded expenses'),
              ...expenses
                  .where((expense) => expense['sub_balance_id'] == null)
                  .map(
                    (e) => ListTile(
                      title: Text(e['category__name']?.toString() ?? 'Expense'),
                      subtitle: Text(
                        '${e['expense_date']} · ${e['note'] ?? ''}',
                      ),
                      trailing: Text('${_money(e['amount'])} MMK'),
                    ),
                  ),
              SectionTitle('Monthly report'),
              ...(report['period_reports'] as List).map(
                (p) => ListTile(
                  title: Text(p['category_name'].toString()),
                  subtitle: Text(p['status'].toString()),
                  trailing: Text(
                    '${_money(p['actual_amount'])} / ${_money(p['budget_amount'])}',
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  Future<void> _addMoneyEntry() async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _DataFormDialog(
        title: 'Add money entry',
        fields: [
          _FormFieldSpec(
            'category',
            'Category',
            initial: 'Income',
            required: true,
          ),
          _FormFieldSpec('amount', 'Amount (MMK)', required: true),
          _FormFieldSpec('note', 'Note (optional)'),
        ],
        submitLabel: 'Save',
      ),
    );
    if (!mounted || values == null) return;
    try {
      await widget.api.post('/api/v1/dashboard/actions/', {
        'action': 'add_money_entry',
        'budget_month': '${widget.id}',
        ...values,
      });
      reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _addExpense(
    Map<String, dynamic> month,
    List<Map<String, dynamic>> allCategories,
  ) async {
    final fields = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => ExpenseDialog(
        monthId: widget.id,
        year: month['year'] as int,
        month: month['month'] as int,
        categories: allCategories
            .where((c) => c['sub_balance_id'] == null)
            .toList(),
      ),
    );
    if (fields == null) return;
    try {
      await widget.api.post('/api/v1/dashboard/actions/', {
        'action': 'add_expense',
        'expense_type': 'main',
        ...fields,
      });
      reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _addCategoryBudget(int monthId) async {
    final fields = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const CategoryBudgetDialog(),
    );
    if (fields == null) return;
    try {
      await widget.api.post('/api/v1/dashboard/actions/', {
        'action': 'save_custom_category_budget',
        'budget_month': '$monthId',
        ...fields,
      });
      reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _updateCategory(Map<String, dynamic> category) async {
    final amount = TextEditingController(
      text: category['estimated_amount'].toString(),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Update ${category['name']} budget'),
        content: TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Estimated amount (MMK)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (accepted != true) return;
    try {
      await widget.api.post('/api/v1/dashboard/actions/', {
        'action': 'update_category_budget',
        'category': '${category['id']}',
        'estimated_amount': amount.text,
      });
      reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _sendReport(int monthId) async {
    try {
      await widget.api.post('/api/v1/main-balances/$monthId/report/actions/', {
        'action': 'email',
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Report email request processed.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _addSubBalance(Map<String, dynamic> month) async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => SubBalanceDialog(
        year: month['year'] as int,
        month: month['month'] as int,
      ),
    );
    if (values == null) return;
    try {
      await widget.api.post('/api/v1/main-balances/${widget.id}/actions/', {
        'action': 'create_sub_balance',
        ...values,
      });
      reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }
}

class SubScreen extends StatefulWidget {
  const SubScreen({super.key, required this.id, required this.api});
  final int id;
  final Api api;
  @override
  State<SubScreen> createState() => _SubScreenState();
}

class _SubScreenState extends State<SubScreen> {
  late Future<Map<String, dynamic>> future;
  bool submitting = false;
  @override
  void initState() {
    super.initState();
    future = widget.api.get('/api/v1/sub-balances/${widget.id}/');
  }

  void reload() => setState(() {
    future = widget.api.get('/api/v1/sub-balances/${widget.id}/');
  });

  Future<bool> _post(Map<String, String> fields) async {
    if (submitting) return false;
    setState(() {
      submitting = true;
    });
    try {
      await widget.api.post(
        '/api/v1/sub-balances/${widget.id}/actions/',
        fields,
      );
      if (mounted) reload();
      return true;
    } catch (error) {
      if (mounted) _showError(context, error);
      return false;
    } finally {
      if (mounted) {
        setState(() {
          submitting = false;
        });
      }
    }
  }

  Future<Map<String, String>?> _form(
    String title,
    List<_FormFieldSpec> fields, {
    String submitLabel = 'Save',
  }) => showDialog<Map<String, String>>(
    context: context,
    builder: (_) =>
        _DataFormDialog(title: title, fields: fields, submitLabel: submitLabel),
  );

  Future<void> _edit(Map<String, dynamic> data) async {
    final values = await _form('Edit Sub Balance', [
      _FormFieldSpec(
        'name',
        'Sub Balance name',
        initial: data['name'].toString(),
        required: true,
      ),
      _FormFieldSpec(
        'balance_amount',
        'Opening Balance Amount (MMK)',
        initial: data['balanceAmount'].toString(),
      ),
      _FormFieldSpec(
        'balance_date',
        'Date (YYYY-MM-DD)',
        initial: data['balanceDate'].toString(),
        required: true,
      ),
    ]);
    if (!mounted || values == null) return;
    await _post({'action': 'edit', ...values});
  }

  Future<void> _delete(Map<String, dynamic> data) async {
    final yes = await _confirmAction(
      context,
      'Delete Sub Balance?',
      'Sub Balances with financial or report history cannot be deleted.',
    );
    if (!mounted || !yes) return;
    if (await _post({'action': 'delete'}) && mounted) Navigator.pop(context);
  }

  Future<void> _addCategory() async {
    final values = await _form('Add Sub Balance category', [
      const _FormFieldSpec('name', 'Category name', required: true),
    ], submitLabel: 'Add category');
    if (!mounted || values == null) return;
    await _post({'action': 'add_category', ...values});
  }

  Future<void> _deleteCategory(Map<String, dynamic> category) async {
    final yes = await _confirmAction(
      context,
      'Delete category?',
      'A category used by an existing transaction cannot be deleted.',
    );
    if (!mounted || !yes) return;
    await _post({
      'action': 'delete_category',
      'category_id': '${category['id']}',
    });
  }

  Future<void> _addTransaction(
    List<Map<String, dynamic>> categories,
    String monthLabel,
  ) async {
    if (categories.isEmpty) {
      _showError(context, 'Create a category before recording spending.');
      return;
    }
    final values = await _form('Add transaction', [
      _FormFieldSpec(
        'category',
        'Category',
        required: true,
        choices: {
          for (final item in categories)
            '${item['id']}': item['name'].toString(),
        },
      ),
      const _FormFieldSpec('expense_date', 'Date (YYYY-MM-DD)', required: true),
      const _FormFieldSpec('amount', 'Amount (MMK)', required: true),
      const _FormFieldSpec('note', 'Note (optional)'),
    ], submitLabel: 'Record spending');
    if (!mounted || values == null) return;
    await _post({'action': 'add_transaction', ...values});
  }

  Future<void> _editTransaction(
    Map<String, dynamic> item,
    List<Map<String, dynamic>> categories,
  ) async {
    final values = await _form('Update transaction', [
      _FormFieldSpec(
        'category',
        'Category',
        required: true,
        initial: '${item['category_id']}',
        choices: {
          for (final category in categories)
            '${category['id']}': category['name'].toString(),
        },
      ),
      _FormFieldSpec(
        'expense_date',
        'Date (YYYY-MM-DD)',
        initial: item['expense_date'].toString(),
        required: true,
      ),
      _FormFieldSpec(
        'amount',
        'Amount (MMK)',
        initial: item['amount'].toString(),
        required: true,
      ),
      _FormFieldSpec(
        'note',
        'Note (optional)',
        initial: item['note']?.toString() ?? '',
      ),
    ], submitLabel: 'Update');
    if (!mounted || values == null) return;
    await _post({
      'action': 'update_transaction',
      'transaction_id': '${item['id']}',
      ...values,
    });
  }

  Future<void> _deleteTransaction(Map<String, dynamic> item) async {
    final yes = await _confirmAction(
      context,
      'Delete transaction?',
      'This transaction will be permanently removed.',
    );
    if (!mounted || !yes) return;
    await _post({
      'action': 'delete_transaction',
      'transaction_id': '${item['id']}',
    });
  }

  Future<void> _finish() async {
    final yes = await _confirmAction(
      context,
      'Finish and email this Sub Balance?',
      'Django will generate and send the current Sub Balance report. Its independent scheduled report remains active.',
    );
    if (!mounted || !yes) return;
    if (await _post({'action': 'finish'}) && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Sub Balance report sent.')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Sub Balance'),
      actions: const [ThemeToggleButton()],
    ),
    body: FutureBuilder<Map<String, dynamic>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ErrorPanel(
            message: snapshot.error.toString(),
            onRetry: () => setState(() {
              future = widget.api.get('/api/v1/sub-balances/${widget.id}/');
            }),
          );
        }
        final data = snapshot.data!;
        final categories = (data['categories'] as List)
            .cast<Map<String, dynamic>>();
        final expenses = (data['expenses'] as List)
            .cast<Map<String, dynamic>>();
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(
              data['name'].toString(),
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            Text(data['monthLabel'].toString()),
            Text('Opening date ${data['balanceDate']}'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _edit(data),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _delete(data),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SummaryTile(
                  label: 'Allocated',
                  value: _money(data['allocatedAmount']),
                  icon: Icons.account_balance_wallet_outlined,
                ),
                SummaryTile(
                  label: 'Spent',
                  value: _money(data['totalActualSpent']),
                  icon: Icons.payments_outlined,
                ),
                SummaryTile(
                  label: 'Remaining',
                  value: _money(data['remainingBalance']),
                  icon: Icons.savings_outlined,
                ),
              ],
            ),
            SectionTitle('Categories'),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _addCategory,
                icon: const Icon(Icons.add),
                label: const Text('Add category'),
              ),
            ),
            if (categories.isEmpty) const _EmptyMessage('No categories yet.'),
            ...categories.map(
              (item) => ListTile(
                title: Text(item['name'].toString()),
                subtitle: Text(
                  'Budget ${_money(item['estimated_amount'])} · Actual ${_money(item['actual_amount'])} MMK',
                ),
                trailing: IconButton(
                  tooltip: 'Delete category',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _deleteCategory(item),
                ),
              ),
            ),
            SectionTitle('Add transaction'),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: () =>
                    _addTransaction(categories, data['monthLabel'].toString()),
                icon: const Icon(Icons.add_card),
                label: const Text('Record spending'),
              ),
            ),
            SectionTitle('Transactions'),
            if (expenses.isEmpty) const _EmptyMessage('No transactions yet.'),
            ...expenses.map(
              (item) => Card(
                child: ListTile(
                  title: Text(
                    '${item['category__name']} · ${_money(item['amount'])} MMK',
                  ),
                  subtitle: Text(
                    '${item['expense_date']} · ${item['note'] ?? 'No note'}',
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) {
                      if (action == 'edit') _editTransaction(item, categories);
                      if (action == 'delete') _deleteTransaction(item);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 32),
            Text(
              '15-day report: ${data['scheduledSent'] == true ? 'Sent' : (data['today'].toString().compareTo(data['reportDueDate'].toString()) >= 0 ? 'Due; next scheduler run will send it' : 'Scheduled')}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            Text(
              'Finish report: ${data['finishSent'] == true ? 'Sent before; you can send it again' : 'Not sent yet'}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            Text(
              'Finish sends only this Sub Balance. It does not close it or cancel its independent 15-day report.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _finish,
                icon: const Icon(Icons.email_outlined),
                label: const Text('Finish and Email This Sub Balance'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class CreateMonthDialog extends StatefulWidget {
  const CreateMonthDialog({super.key, required this.balances});
  final List<Map<String, dynamic>> balances;
  @override
  State<CreateMonthDialog> createState() => _CreateMonthDialogState();
}

class _CreateMonthDialogState extends State<CreateMonthDialog> {
  static const _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  final name = TextEditingController();
  final amount = TextEditingController();
  final category = TextEditingController(text: 'General');
  final year = TextEditingController(text: DateTime.now().year.toString());
  int selectedMonth = DateTime.now().month;
  String? selectedBalance;
  String? validationError;

  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    category.dispose();
    year.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final contentWidth = (media.size.width - 48).clamp(0.0, 420.0);
    final contentHeight = (media.size.height - media.viewInsets.bottom - 190)
        .clamp(100.0, 480.0);

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      title: const Text('Create Main Balance'),
      content: SizedBox(
        width: contentWidth,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: contentHeight),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 14),
                if (widget.balances.isNotEmpty)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue:
                        selectedBalance ??
                        widget.balances.first['id'].toString(),
                    decoration: const InputDecoration(
                      labelText: 'Wallet group',
                    ),
                    items: widget.balances
                        .map(
                          (b) => DropdownMenuItem(
                            value: b['id'].toString(),
                            child: Text(
                              b['name'].toString(),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() {
                      selectedBalance = value;
                    }),
                  )
                else
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'A default "Main Wallet" group will be created automatically.',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                const SizedBox(height: 14),
                TextField(
                  controller: year,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Year'),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: selectedMonth,
                  decoration: const InputDecoration(labelText: 'Month'),
                  items: List.generate(
                    12,
                    (index) => DropdownMenuItem(
                      value: index + 1,
                      child: Text('${index + 1} - ${_monthNames[index]}'),
                    ),
                  ),
                  onChanged: (value) {
                    if (value != null) setState(() => selectedMonth = value);
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d,]')),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Total money (MMK)',
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: category,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    hintText: 'e.g. Salary, allowance, or savings',
                  ),
                ),
                if (validationError != null) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      validationError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final cleanName = name.text.trim();
            final cleanYear = year.text.trim();
            final cleanAmount = amount.text.trim().replaceAll(',', '');
            final cleanCategory = category.text.trim().isEmpty
                ? 'General'
                : category.text.trim();
            final parsedYear = int.tryParse(cleanYear);
            final parsedAmount = int.tryParse(cleanAmount);
            if (cleanName.isEmpty) {
              setState(() => validationError = 'Enter a Main Balance name.');
              return;
            }
            if (parsedYear == null || parsedYear < 2020 || parsedYear > 2100) {
              setState(
                () => validationError = 'Enter a year from 2020 through 2100.',
              );
              return;
            }
            if (parsedAmount == null || parsedAmount <= 0) {
              setState(
                () => validationError = 'Enter an amount greater than 0 MMK.',
              );
              return;
            }
            Navigator.pop(context, {
              'name': cleanName,
              'balance':
                  selectedBalance ??
                  (widget.balances.isEmpty
                      ? ''
                      : widget.balances.first['id'].toString()),
              'year': parsedYear.toString(),
              'month': selectedMonth.toString(),
              'total_money': parsedAmount.toString(),
              'category': cleanCategory,
            });
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class ExpenseDialog extends StatefulWidget {
  const ExpenseDialog({
    super.key,
    required this.monthId,
    required this.year,
    required this.month,
    required this.categories,
  });
  final int monthId, year, month;
  final List<Map<String, dynamic>> categories;
  @override
  State<ExpenseDialog> createState() => _ExpenseDialogState();
}

class _ExpenseDialogState extends State<ExpenseDialog> {
  final amount = TextEditingController(), note = TextEditingController();
  late DateTime date = DateTime(widget.year, widget.month, 1);
  String? categoryId;
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Record expense'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: categoryId,
              decoration: const InputDecoration(
                labelText: 'Category',
                hintText: 'Choose a category',
              ),
              items: widget.categories
                  .map(
                    (c) => DropdownMenuItem(
                      value: c['id'].toString(),
                      child: Text(
                        c['name'].toString(),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() {
                categoryId = v;
              }),
            ),
            TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Amount (MMK)'),
            ),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: 'Note'),
            ),
            TextButton.icon(
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: DateTime(widget.year, widget.month, 1),
                  lastDate: DateTime(widget.year, widget.month + 1, 0),
                );
                if (picked != null) {
                  setState(() {
                    date = picked;
                  });
                }
              },
              icon: const Icon(Icons.calendar_month),
              label: Text(
                '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (categoryId == null) return;
            Navigator.pop(context, {
              'budget_month': '${widget.monthId}',
              'category': categoryId!,
              'expense_date':
                  '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
              'amount': amount.text,
              'note': note.text,
            });
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class CategoryBudgetDialog extends StatefulWidget {
  const CategoryBudgetDialog({super.key});
  @override
  State<CategoryBudgetDialog> createState() => _CategoryBudgetDialogState();
}

class SubBalanceDialog extends StatefulWidget {
  const SubBalanceDialog({super.key, required this.year, required this.month});
  final int year, month;
  @override
  State<SubBalanceDialog> createState() => _SubBalanceDialogState();
}

class _SubBalanceDialogState extends State<SubBalanceDialog> {
  final name = TextEditingController(),
      amount = TextEditingController(text: '0');
  late DateTime date = DateTime(widget.year, widget.month, 1);

  @override
  void dispose() {
    name.dispose();
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final contentWidth = (media.size.width - 48).clamp(0.0, 440.0);
    final contentHeight = (media.size.height - media.viewInsets.bottom - 190)
        .clamp(100.0, 480.0);

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      title: const Text('Create Sub Balance'),
      content: SizedBox(
        width: contentWidth,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: contentHeight),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Opening amount (MMK)',
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(widget.year, widget.month, 1),
                      lastDate: DateTime(widget.year, widget.month + 1, 0),
                    );
                    if (picked != null) {
                      setState(() {
                        date = picked;
                      });
                    }
                  },
                  icon: const Icon(Icons.calendar_month),
                  label: Text(
                    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, {
            'name': name.text,
            'balance_amount': amount.text,
            'balance_date':
                '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
          }),
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class PasskeysScreen extends StatefulWidget {
  const PasskeysScreen({super.key, required this.api});
  final Api api;

  @override
  State<PasskeysScreen> createState() => _PasskeysScreenState();
}

class _PasskeysScreenState extends State<PasskeysScreen> {
  static const _channel = MethodChannel('pmms/passkeys');
  late Future<Map<String, dynamic>> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _future = widget.api.get('/api/v1/auth/passkeys/');
  }

  Future<void> _create() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Passkey setup is currently available in the Android APK.',
          ),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final options = await widget.api.get(
        '/api/v1/auth/passkeys/register/options/',
      );
      final credential = await _channel.invokeMapMethod<String, dynamic>(
        'createPasskey',
        {'options': jsonEncode(options)},
      );
      if (credential == null) {
        throw Exception('The passkey setup was cancelled.');
      }
      await widget.api.postJson('/api/v1/auth/passkeys/register/', credential);
      if (mounted) {
        setState(() => _future = widget.api.get('/api/v1/auth/passkeys/'));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Passkey added to your account.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(int id) async {
    setState(() => _busy = true);
    try {
      await widget.api.post('/api/v1/auth/passkeys/$id/delete/', {});
      setState(() => _future = widget.api.get('/api/v1/auth/passkeys/'));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Passkey settings')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Passkeys let you sign in with your device screen lock or a security key. Your password sign-in remains available.',
          style: TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _busy ? null : _create,
          icon: const Icon(Icons.fingerprint),
          label: Text(_busy ? 'Please wait…' : 'Add a passkey'),
        ),
        const SizedBox(height: 16),
        FutureBuilder<Map<String, dynamic>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Text(snapshot.error.toString());
            }
            final items =
                (snapshot.data?['passkeys'] as List<dynamic>? ?? const []);
            if (items.isEmpty) {
              return const ListTile(
                leading: Icon(Icons.key_off),
                title: Text('No passkeys added'),
              );
            }
            return Column(
              children: items.map((raw) {
                final item = raw as Map<String, dynamic>;
                final id = item['id'] as int;
                return ListTile(
                  leading: const Icon(Icons.key),
                  title: const Text('Passkey'),
                  subtitle: Text('Added ${item['createdAt'] ?? ''}'),
                  trailing: IconButton(
                    onPressed: _busy ? null : () => _delete(id),
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Remove passkey',
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    ),
  );
}

class PasswordScreen extends StatefulWidget {
  const PasswordScreen({super.key, required this.api});
  final Api api;
  @override
  State<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<PasswordScreen> {
  final old = TextEditingController(),
      next = TextEditingController(),
      confirm = TextEditingController();
  String? message;
  bool busy = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Change password'),
      actions: const [ThemeToggleButton()],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Card(
          margin: const EdgeInsets.all(20),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: old,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Current password',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: next,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'New password'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirm,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm new password',
                  ),
                ),
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(message!),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() {
                            busy = true;
                            message = null;
                          });
                          try {
                            await widget.api.post('/api/v1/profile/password/', {
                              'old_password': old.text,
                              'new_password1': next.text,
                              'new_password2': confirm.text,
                            });
                            setState(() {
                              message = 'Password changed.';
                            });
                          } catch (e) {
                            setState(() {
                              message = e.toString();
                            });
                          }
                          setState(() {
                            busy = false;
                          });
                        },
                  child: Text(busy ? 'Saving…' : 'Update password'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.api});
  final Api api;
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  late Future<Map<String, dynamic>> dashboard;
  late Future<Map<String, dynamic>> users;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    dashboard = widget.api.get('/api/v1/admin/dashboard/');
    users = widget.api.get('/api/v1/admin/users/');
  }

  void reload() => setState(_load);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Admin tools'),
      actions: const [ThemeToggleButton()],
    ),
    body: RefreshIndicator(
      onRefresh: () async => reload(),
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          FutureBuilder<Map<String, dynamic>>(
            future: dashboard,
            builder: (context, s) {
              if (s.connectionState == ConnectionState.waiting) {
                return const LinearProgressIndicator();
              }
              if (s.hasError) {
                return ErrorPanel(message: s.error.toString(), onRetry: reload);
              }
              final d = s.data!;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SummaryTile(
                    label: 'Users',
                    value: '${d['total_users']}',
                    icon: Icons.people_outline,
                  ),
                  SummaryTile(
                    label: 'Main Balances',
                    value: '${d['total_months']}',
                    icon: Icons.account_balance_wallet_outlined,
                  ),
                  SummaryTile(
                    label: 'Expenses',
                    value: '${d['total_expenses']}',
                    icon: Icons.receipt_long_outlined,
                  ),
                  SummaryTile(
                    label: 'Allocated',
                    value: _money(d['total_allocated']),
                    icon: Icons.payments_outlined,
                  ),
                  SummaryTile(
                    label: 'Spent',
                    value: _money(d['total_spent']),
                    icon: Icons.shopping_cart_outlined,
                  ),
                ],
              );
            },
          ),
          const SectionTitle('User accounts'),
          FutureBuilder<Map<String, dynamic>>(
            future: users,
            builder: (context, s) {
              if (s.connectionState == ConnectionState.waiting) {
                return const LinearProgressIndicator();
              }
              if (s.hasError) {
                return ErrorPanel(message: s.error.toString(), onRetry: reload);
              }
              final rows = (s.data!['users'] as List)
                  .cast<Map<String, dynamic>>();
              return Column(
                children: rows
                    .map(
                      (u) => Card(
                        child: ListTile(
                          title: Text(u['name'].toString()),
                          subtitle: Text(
                            '${u['email']} | ${u['username'] ?? 'No login'} | ${u['isStaff'] == true ? 'Staff | ' : ''}${u['isActive'] == true ? 'Active' : 'Disabled'} | ${u['monthCount']} months',
                          ),
                          trailing: PopupMenuButton<String>(
                            onSelected: (action) async {
                              if (action == 'delete_user' &&
                                  !await _confirmDelete(
                                    context,
                                    u['name'].toString(),
                                  )) {
                                return;
                              }
                              Map<String, String> fields = {
                                'action': action,
                                'user_id': '${u['id']}',
                              };
                              try {
                                await widget.api.post(
                                  '/api/v1/admin/users/actions/',
                                  fields,
                                );
                                reload();
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(e.toString())),
                                  );
                                }
                              }
                            },
                            itemBuilder: (_) => [
                              if (u['username'] != null)
                                PopupMenuItem(
                                  value: 'toggle_active',
                                  child: Text(
                                    u['isActive'] == true
                                        ? 'Disable account'
                                        : 'Activate account',
                                  ),
                                ),
                              const PopupMenuItem(
                                value: 'delete_user',
                                child: Text('Delete user'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                    .toList(),
              );
            },
          ),
          const SectionTitle('Admin overview'),
          const _EmptyMessage('Admin data is loaded above.'),
        ],
      ),
    ),
  );

  Future<bool> _confirmDelete(BuildContext context, String name) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete user?'),
          content: Text('Delete $name and all associated data?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ) ??
      false;
}

class _CategoryBudgetDialogState extends State<CategoryBudgetDialog> {
  final name = TextEditingController(), amount = TextEditingController();
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add custom category'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'Category name'),
        ),
        TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Budget amount (MMK)'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, {
          'new_category_name': name.text,
          'estimated_amount': amount.text,
        }),
        child: const Text('Add'),
      ),
    ],
  );
}

class SummaryTile extends StatelessWidget {
  const SummaryTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
  });
  final String label, value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 220,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class Metric extends StatelessWidget {
  const Metric({super.key, required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 12,
        ),
      ),
      Text(
        value,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    ],
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.bold,
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off,
            size: 44,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

String _money(dynamic value) {
  if (value == null) return '0';
  final number = num.tryParse(value.toString()) ?? 0;
  final raw = number.abs().round().toString();
  final grouped = raw.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '${number < 0 ? '-' : ''}$grouped';
}
