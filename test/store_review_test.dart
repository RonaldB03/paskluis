import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:paskluis_v1/data/services/store_review_service.dart';
import 'package:paskluis_v1/features/settings/store_review_tile.dart';
import 'package:paskluis_v1/shared/widgets/store_review_observer.dart';

class ReviewFixture {
  DateTime now = DateTime.utc(2026, 11, 1);
  String version = '1.9.4';
  int requests = 0, opens = 0;
  bool available = true, fail = false;
  Completer<bool>? availability;
  StoreReviewService service() => StoreReviewService(
    supported: true,
    now: () => now,
    version: () async => version,
    available: () async => availability?.future ?? available,
    request: () async {
      requests++;
      if (fail) throw StateError('Native failure');
    },
    openListing: () async {
      opens++;
      if (fail) throw StateError('Store failure');
    },
  );
  Future<void> qualify(StoreReviewService service) async {
    await service.recordCompletedUse();
    now = now.add(const Duration(days: 1));
    await service.recordCompletedUse();
    now = now.add(const Duration(days: 6));
    for (var i = 0; i < 3; i++) {
      await service.recordCompletedUse();
    }
  }
}

class FakeReviews extends StoreReviewService {
  FakeReviews() : super(supported: true);
  int uses = 0, prompts = 0;
  @override
  Future<void> recordCompletedUse() async {
    uses++;
  }

  @override
  Future<void> maybeRequest({required bool Function() canPresent}) async {
    if (canPresent()) prompts++;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'no launch prompt; requires a week, five uses and three separate days',
    () async {
      final f = ReviewFixture();
      final service = f.service();
      await service.maybeRequest(canPresent: () => true);
      expect(f.requests, 0);
      for (var i = 0; i < 20; i++) {
        await service.recordCompletedUse();
      }
      await service.maybeRequest(canPresent: () => true);
      expect(f.requests, 0);
      f.now = f.now.add(const Duration(days: 7));
      await service.recordCompletedUse();
      await service.maybeRequest(canPresent: () => true);
      expect(f.requests, 0);
      f.now = f.now.add(const Duration(days: 1));
      await service.recordCompletedUse();
      await service.maybeRequest(canPresent: () => true);
      expect(f.requests, 1);
    },
  );
  test(
    'attempt persists across restarts and concurrent calls never double prompt',
    () async {
      final f = ReviewFixture();
      final service = f.service();
      await f.qualify(service);
      await Future.wait(
        List.generate(6, (_) => service.maybeRequest(canPresent: () => true)),
      );
      expect(f.requests, 1);
      expect(f.opens, 0);
      final restarted = f.service();
      f.now = f.now.add(const Duration(days: 121));
      await f.qualify(restarted);
      await restarted.maybeRequest(canPresent: () => true);
      expect(f.requests, 1); // Same app version remains suppressed.
      f.version = '1.9.5';
      await restarted.maybeRequest(canPresent: () => true);
      expect(f.requests, 2);
    },
  );
  test(
    'new version cannot bypass 120-day cooldown, including a native error',
    () async {
      final f = ReviewFixture()..fail = true;
      final service = f.service();
      await f.qualify(service);
      await service.maybeRequest(canPresent: () => true);
      expect(f.requests, 1);
      f.fail = false;
      f.version = '1.9.5';
      await f.qualify(service);
      await service.maybeRequest(canPresent: () => true);
      expect(f.requests, 1);
    },
  );
  test(
    'unavailable native UI never opens store automatically or claims a review',
    () async {
      final f = ReviewFixture()..available = false;
      final service = f.service();
      await f.qualify(service);
      await service.maybeRequest(canPresent: () => true);
      expect(f.requests, 0);
      expect(f.opens, 0);
      final prefs = await SharedPreferences.getInstance();
      final row = jsonDecode(
        prefs.getString(StoreReviewService.preferenceKey)!,
      );
      expect(row['lastAttempt'], isNull);
      expect(row['reviewed'], isNull);
    },
  );
  test('navigation during availability check cancels native request', () async {
    final f = ReviewFixture();
    final service = f.service();
    await f.qualify(service);
    f.availability = Completer<bool>();
    var current = true;
    final pending = service.maybeRequest(canPresent: () => current);
    await Future<void>.delayed(Duration.zero);
    current = false;
    f.availability!.complete(true);
    await pending;
    expect(f.requests, 0);
  });
  test(
    'explicit store link works without prompt eligibility and suppresses later requests',
    () async {
      final f = ReviewFixture();
      final service = f.service();
      expect(await service.openStoreListing(), isTrue);
      expect(f.opens, 1);
      await f.qualify(service);
      await service.maybeRequest(canPresent: () => true);
      expect(f.requests, 0);
      f.fail = true;
      expect(await service.openStoreListing(), isFalse);
    },
  );
  test('clock rollback and unsupported devices do not prompt', () async {
    final f = ReviewFixture();
    final service = f.service();
    await f.qualify(service);
    f.now = f.now.subtract(const Duration(days: 10));
    await service.maybeRequest(canPresent: () => true);
    expect(f.requests, 0);
    final unsupported = StoreReviewService(
      supported: false,
      request: () async {
        f.requests++;
      },
    );
    await unsupported.recordCompletedUse();
    await unsupported.maybeRequest(canPresent: () => true);
    expect(await unsupported.openStoreListing(), isFalse);
    expect(f.requests, 0);
  });
  testWidgets('settings review action opens listing and reports failure', (
    tester,
  ) async {
    final f = ReviewFixture()..fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StoreReviewTile(service: f.service())),
      ),
    );
    await tester.tap(find.text('Beoordeel PasKluis'));
    await tester.pumpAndSettle();
    expect(f.opens, 1);
    expect(f.requests, 0);
    expect(find.textContaining('De winkel kon niet'), findsOneWidget);
  });
  for (final interrupt in ['none', 'tap', 'route', 'background']) {
    testWidgets('review only after card is closed and idle: $interrupt', (
      tester,
    ) async {
      var now = DateTime.utc(2026, 11, 11);
      final service = FakeReviews();
      final observer = StoreReviewObserver(service: service, now: () => now)
        ..start();
      final key = GlobalKey<NavigatorState>();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          navigatorObservers: [observer],
          builder: (_, child) => Listener(
            onPointerDown: (_) => observer.cancelPending(),
            child: child,
          ),
          home: const Scaffold(body: Text('Vault')),
        ),
      );
      key.currentState!.push(
        MaterialPageRoute<void>(
          builder: (context) {
            StoreReviewObserver.trackCard(context);
            return const Scaffold(body: Text('Barcode'));
          },
        ),
      );
      await tester.pumpAndSettle();
      now = now.add(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 10));
      expect(service.prompts, 0);
      key.currentState!.pop();
      await tester.pumpAndSettle();
      expect(service.uses, 1);
      expect(service.prompts, 0);
      if (interrupt == 'tap') await tester.tap(find.text('Vault'));
      if (interrupt == 'route') {
        key.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Other')),
          ),
        );
      }
      if (interrupt == 'background') {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      }
      await tester.pump(const Duration(seconds: 7));
      expect(service.prompts, interrupt == 'none' ? 1 : 0);
      await tester.pumpWidget(const SizedBox());
      observer.dispose();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
  }
}
