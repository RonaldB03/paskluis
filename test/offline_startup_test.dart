import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:paskluis_v1/data/services/account_service.dart';
import 'package:paskluis_v1/data/services/storage_service.dart';
import 'package:paskluis_v1/features/cards/card_view_screen.dart';
import 'package:paskluis_v1/features/home/home_screen.dart';
import 'package:paskluis_v1/features/tutorial/tutorial_screen.dart';
import 'package:paskluis_v1/main.dart' as app;

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

/// A connection that never responds, like a phone with unusable mobile data.
/// No real network request leaves the test process.
class _StalledHttpClient implements HttpClient {
  int requests = 0;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    requests++;
    return Completer<HttpClientRequest>().future;
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('The local vault did not become ready while optional services stalled.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'a fresh installation can skip the tour and reopen directly to the vault',
    (tester) async {
      await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'first-use-vault-',
        );
        final originalPaths = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _TestPaths(directory.path);
        tester.platformDispatcher.localeTestValue = const Locale('nl', 'BE');
        final messenger = tester.binding.defaultBinaryMessenger;
        const linksChannel = MethodChannel('com.llfbandit.app_links/messages');
        const linksEvents = MethodChannel('com.llfbandit.app_links/events');
        messenger.setMockMethodCallHandler(linksChannel, (_) async => null);
        messenger.setMockMethodCallHandler(linksEvents, (_) async => null);
        FlutterSecureStorage.setMockInitialValues({});
        SharedPreferences.setMockInitialValues({});
        final timers = <Timer>[];
        try {
          await runZoned(
            () => HttpOverrides.runZoned(() async {
              await tester.pumpWidget(const app.PasKluisBootstrap());
              await _pumpUntil(
                tester,
                () => find.byType(TutorialScreen).evaluate().isNotEmpty,
              );
              expect(find.text('Welkom bij PasKluis'), findsOneWidget);
              expect(AccountService.currentUser, isNull);
              expect(StorageService.cardsBox.isEmpty, isTrue);

              await tester.tap(find.text('Overslaan'));
              await _pumpUntil(
                tester,
                () => find.byType(HomeScreen).evaluate().isNotEmpty,
              );
              expect(find.byType(TutorialScreen), findsNothing);

              await tester.pumpWidget(const SizedBox.shrink());
              await tester.pumpWidget(const app.PasKluisBootstrap());
              await _pumpUntil(
                tester,
                () => find.byType(HomeScreen).evaluate().isNotEmpty,
              );
              expect(find.byType(TutorialScreen), findsNothing);
              expect(tester.takeException(), isNull);
            }, createHttpClient: (_) => _StalledHttpClient()),
            zoneSpecification: ZoneSpecification(
              createPeriodicTimer: (_, parent, zone, duration, callback) {
                final timer = parent.createPeriodicTimer(zone, duration, callback);
                timers.add(timer);
                return timer;
              },
            ),
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          for (final timer in timers) {
            timer.cancel();
          }
          await Supabase.instance.dispose();
          await Hive.close();
          messenger.setMockMethodCallHandler(linksChannel, null);
          messenger.setMockMethodCallHandler(linksEvents, null);
          PathProviderPlatform.instance = originalPaths;
          tester.platformDispatcher.clearLocaleTestValue();
          await directory.delete(recursive: true);
        }
      });
    },
  );

  for (final locked in [false, true]) {
    testWidgets('cold start reads encrypted cards with stalled network and plugins '
        '(app lock: $locked)', (tester) async {
      // Real asynchronous disk I/O and timers; no application build or device
      // is needed. The actual bootstrap and card screens run in this test.
      await tester.runAsync(() async {
        final network = _StalledHttpClient();
        await HttpOverrides.runZoned(() async {
          final directory = await Directory.systemTemp.createTemp(
            'offline-vault-',
          );
          final originalPaths = PathProviderPlatform.instance;
          PathProviderPlatform.instance = _TestPaths(directory.path);
          debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
          IOSFlutterLocalNotificationsPlugin.registerWith();
          final notifications = Completer<bool>();
          final firebase = Completer<Object?>();
          final authentication = Completer<bool>();
          var notificationsRequested = false;
          var firebaseRequested = false;
          var authenticationRequested = false;
          final messenger = tester.binding.defaultBinaryMessenger;
          const notificationChannel = MethodChannel(
            'dexterous.com/flutter/local_notifications',
          );
          const authChannel = MethodChannel('plugins.flutter.io/local_auth');
          const linksChannel = MethodChannel(
            'com.llfbandit.app_links/messages',
          );
          const linksEvents = MethodChannel('com.llfbandit.app_links/events');
          const firebaseChannel = BasicMessageChannel<Object?>(
            'dev.flutter.pigeon.firebase_core_platform_interface.FirebaseCoreHostApi.initializeCore',
            StandardMessageCodec(),
          );

          messenger.setMockDecodedMessageHandler(firebaseChannel, (_) {
            firebaseRequested = true;
            return firebase.future;
          });
          messenger.setMockMethodCallHandler(notificationChannel, (call) async {
            if (call.method == 'initialize') {
              notificationsRequested = true;
              return notifications.future;
            }
            if (call.method == 'getNotificationAppLaunchDetails') {
              return {
                'notificationLaunchedApp': true,
                'notificationResponse': {
                  'notificationResponseType': 0,
                  'payload': 'shared_card:membership-1',
                },
              };
            }
            return null;
          });
          messenger.setMockMethodCallHandler(authChannel, (call) async {
            if (call.method == 'isDeviceSupported') return true;
            if (call.method == 'authenticate') {
              authenticationRequested = true;
              return authentication.future;
            }
            return null;
          });
          messenger.setMockMethodCallHandler(linksChannel, (_) async => null);
          messenger.setMockMethodCallHandler(linksEvents, (_) async => null);

          try {
            const userId = '11111111-1111-4111-8111-111111111111';
            final expiry = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 60;
            String encode(Object value) => base64Url
                .encode(utf8.encode(jsonEncode(value)))
                .replaceAll('=', '');
            final token =
                '${encode({'alg': 'HS256'})}.${encode({'sub': userId, 'exp': expiry})}.test';
            final key = List<int>.generate(32, (index) => index);
            FlutterSecureStorage.setMockInitialValues({
              StorageService.encryptionKeyName: base64Url.encode(key),
              'sb-api-auth-token': jsonEncode({
                'access_token': token,
                'refresh_token': 'offline-test-refresh',
                'token_type': 'bearer',
                'expires_in': 3600,
                'expires_at': expiry,
                'user': {
                  'id': userId,
                  'app_metadata': <String, Object>{},
                  'user_metadata': <String, Object>{},
                  'aud': 'authenticated',
                  'created_at': '2026-01-01T00:00:00Z',
                },
              }),
            });
            SharedPreferences.setMockInitialValues({
              'app_language': 'system',
              'app_lock_enabled': locked,
              'location_cards_enabled': false,
              'auto_brightness': false,
              'keep_screen_awake': false,
            });
            Hive.init(directory.path);
            final box = await Hive.openBox(
              StorageService.cardsBoxName,
              encryptionCipher: HiveAesCipher(key),
            );
            await box.add({
              'id': 'personal-1',
              'type': 'Pasje',
              'name': 'Primark offline',
              'code': '1234567890',
              'isFavorite': true,
            });
            await box.add({
              'id': 'shared-1',
              'type': 'Pasje',
              'name': 'Shared offline card',
              'code': '9876543210',
              'isShared': true,
              'shareMembershipId': 'membership-1',
              'shareRecipientId': userId,
            });
            // Reopen the persisted encrypted vault through the real startup.
            await Hive.close();
            tester.binding.resetEpoch();
            app.main();
            await _pumpUntil(
              tester,
              () =>
                  find
                      .byType(HomeScreen, skipOffstage: false)
                      .evaluate()
                      .isNotEmpty &&
                  notificationsRequested &&
                  firebaseRequested,
            );

            expect(firebase.isCompleted, isFalse);
            expect(notifications.isCompleted, isFalse);
            expect(AccountService.currentUser?.id, userId);
            expect(StorageService.cardsBox.length, 2);
            expect(network.requests, greaterThan(0));

            if (locked) {
              expect(find.text('Primark offline'), findsNothing);
              expect(authenticationRequested, isTrue);
            } else {
              expect(find.text('Primark offline'), findsWidgets);
              await tester.tap(find.text('Primark offline').first);
              await _pumpUntil(
                tester,
                () => find.byType(BarcodeWidget).evaluate().isNotEmpty,
              );
              expect(
                tester
                    .widget<BarcodeWidget>(find.byType(BarcodeWidget).first)
                    .data,
                utf8.encode('1234567890'),
              );
              Navigator.of(tester.element(find.byType(CardViewScreen))).pop();
              await _pumpUntil(
                tester,
                () => find
                    .byType(CardViewScreen, skipOffstage: false)
                    .evaluate()
                    .isEmpty,
              );
            }

            // A late notification must open a cached shared card immediately,
            // even though both session refresh and card sync never respond.
            notifications.complete(true);
            await _pumpUntil(
              tester,
              () => find
                  .byType(CardViewScreen, skipOffstage: false)
                  .evaluate()
                  .isNotEmpty,
            );
            await tester.pump(const Duration(milliseconds: 400));
            if (locked) {
              expect(find.byType(BarcodeWidget), findsNothing);
              authentication.complete(true);
              await _pumpUntil(
                tester,
                () => find.byType(BarcodeWidget).evaluate().isNotEmpty,
              );
            }
            await _pumpUntil(
              tester,
              () => find.byType(BarcodeWidget).evaluate().isNotEmpty,
            );
            expect(
              tester
                  .widget<BarcodeWidget>(find.byType(BarcodeWidget).first)
                  .data,
              utf8.encode('9876543210'),
            );

            // A failed optional plugin must not replace the usable vault with
            // the secure-storage error screen or remove the cached cards.
            firebase.complete([
              'unavailable',
              'Simulated offline plugin failure',
              null,
            ]);
            await tester.pump();
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump();
            expect(find.byType(CardViewScreen), findsOneWidget);
            expect(StorageService.cardsBox.length, 2);
            expect(tester.takeException(), isNull);
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            await Supabase.instance.dispose();
            await Hive.close();
            PathProviderPlatform.instance = originalPaths;
            debugDefaultTargetPlatformOverride = null;
            messenger.setMockDecodedMessageHandler(firebaseChannel, null);
            for (final channel in [
              notificationChannel,
              authChannel,
              linksChannel,
              linksEvents,
            ]) {
              messenger.setMockMethodCallHandler(channel, null);
            }
            await directory.delete(recursive: true);
          }
        }, createHttpClient: (_) => network);
      });
    });
  }
}
