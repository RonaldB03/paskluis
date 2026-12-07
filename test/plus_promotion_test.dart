import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paskluis_v1/data/services/plus_promotion_service.dart';
import 'package:paskluis_v1/data/services/promotion_claim_storage.dart';
import 'package:paskluis_v1/data/services/purchase_service.dart';
import 'package:paskluis_v1/features/premium/home_plus_prompt.dart';

class FakePromotion extends PlusPromotionService {
  bool active = false;
  bool fail = false;
  bool failOpen = false;
  int loads = 0, claims = 0, opens = 0, restores = 0;
  Completer<PlusOffer>? waiting;
  PlusOffer offer = const PlusOffer('available');
  @override
  Future<bool> hasPlus() async => active;
  @override
  Future<PlusOffer> load() async {
    loads++;
    if (fail) throw StateError('Offline');
    return waiting != null ? waiting!.future : offer;
  }

  @override
  Future<PlusOffer> claim() async {
    claims++;
    return offer = const PlusOffer(
      'pending',
      code: 'APPLE123',
      appleAppId: '123456789',
    );
  }

  @override
  Future<bool> open(PlusOffer offer) async {
    opens++;
    return !failOpen;
  }

  @override
  Future<void> restore() async {
    restores++;
  }
}

void main() {
  Future<void> mount(WidgetTester tester, FakePromotion service) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HomePlusPrompt(promotionService: service)),
      ),
    );
    await tester.pumpAndSettle();
  }

  test(
    'concurrent claim taps persist one token, reused after later calls',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final tokens = await Future.wait(
        List.generate(12, (_) => PromotionClaimStorage.getOrCreate()),
      );
      expect(tokens.toSet(), hasLength(1));
      expect(tokens.first, matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(await PromotionClaimStorage.read(), tokens.first);
      expect(await PromotionClaimStorage.getOrCreate(), tokens.first);
    },
  );
  test('redemption URLs only open official stores and validate data', () {
    const offer = PlusOffer('pending', code: 'ABC123', appleAppId: '123456789');
    expect(
      offer.redemptionUrl('apple').toString(),
      'https://apps.apple.com/redeem?ctx=offercodes&id=123456789&code=ABC123',
    );
    expect(
      offer.redemptionUrl('google').toString(),
      'https://play.google.com/redeem?code=ABC123',
    );
    expect(() => offer.redemptionUrl('other'), throwsFormatException);
    expect(
      () => const PlusOffer(
        'pending',
        code: 'javascript:bad',
      ).redemptionUrl('google'),
      throwsFormatException,
    );
  });
  testWidgets('Plus users see nothing and never request the campaign', (
    tester,
  ) async {
    final service = FakePromotion()..active = true;
    await mount(tester, service);
    expect(find.text('Claim gratis Plus'), findsNothing);
    expect(find.byType(Card), findsNothing);
    expect(find.text('Ontdek PasKluis Plus'), findsNothing);
    expect(service.loads, 0);
  });
  testWidgets('guest claims with one tap and can retry a failed store launch', (
    tester,
  ) async {
    final service = FakePromotion()..failOpen = true;
    await mount(tester, service);
    await tester.tap(find.text('Claim gratis Plus'));
    await tester.pumpAndSettle();
    expect(service.claims, 1);
    expect(service.opens, 1);
    expect(find.text('Activering afronden'), findsOneWidget);
    service.failOpen = false;
    await tester.tap(find.text('Activering afronden'));
    await tester.pumpAndSettle();
    expect(service.opens, 2);
    expect(tester.takeException(), isNull);
  });
  testWidgets('pending claim restores without login after app restart', (
    tester,
  ) async {
    final service = FakePromotion()..offer = const PlusOffer('pending');
    await mount(tester, service);
    expect(service.restores, 1);
    expect(find.text('Activering afronden'), findsOneWidget);
  });
  testWidgets(
    'Plus acquired during slow campaign request cannot reveal stale offer',
    (tester) async {
      final service = FakePromotion()..waiting = Completer<PlusOffer>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: HomePlusPrompt(promotionService: service)),
        ),
      );
      await tester.pump();
      service.active = true;
      PurchaseService.revision.value++;
      await tester.pump();
      service.waiting!.complete(const PlusOffer('available'));
      await tester.pumpAndSettle();
      expect(find.text('Claim gratis Plus'), findsNothing);
      expect(find.text('Ontdek PasKluis Plus'), findsNothing);
    },
  );
  testWidgets('claim rechecks Plus immediately before reserving a place', (
    tester,
  ) async {
    final service = FakePromotion();
    await mount(tester, service);
    service.active = true;
    await tester.tap(find.text('Claim gratis Plus'));
    await tester.pumpAndSettle();
    expect(service.claims, 0);
    expect(find.byType(Card), findsNothing);
  });
  testWidgets(
    'paused, full and offline campaign preserve ordinary upgrade invitation',
    (tester) async {
      for (final state in ['hidden', 'sold_out', 'offline']) {
        await tester.pumpWidget(const SizedBox.shrink());
        final service = FakePromotion()
          ..offer = PlusOffer(state)
          ..fail = state == 'offline';
        await mount(tester, service);
        expect(find.text('Claim gratis Plus'), findsNothing);
        expect(find.text('Ontdek PasKluis Plus'), findsOneWidget);
      }
    },
  );
}
