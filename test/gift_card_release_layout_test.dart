import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:barcode_widget/barcode_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:paskluis_v1/data/services/settings_service.dart';
import 'package:paskluis_v1/data/services/locale_service.dart';
import 'package:paskluis_v1/features/gift_cards/edit_gift_card_screen.dart';
import 'package:paskluis_v1/features/gift_cards/gift_card_view_screen.dart';
import 'package:paskluis_v1/l10n/generated/app_localizations.dart';
import 'package:paskluis_v1/l10n/l10n.dart';

void main() {
  Future<void> pumpGiftScreen(WidgetTester tester, Widget screen) async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.init();
    await LocaleService.init();
    await LocaleService.setLanguage('nl');

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('nl'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: screen,
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  }

  testWidgets('known expiry remains readable below the used-card action on a narrow phone', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.init();
    await LocaleService.init();
    await LocaleService.setLanguage('nl');
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('nl'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: MediaQuery(
        data: const MediaQueryData(size: Size(360,740),textScaler: TextScaler.linear(1.3)),
        child: GiftBarcodeCard(item: const {
          'name':'Voorbeeldwinkel', 'code':'123456789012', 'currentBalance':'25.50',
          'expiryDate':'2030-12-31', 'type':'Cadeaukaart'
        }, barcode: Barcode.code128(), onDetails: () {}, onUsed: () {}),
      )),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    final expiry=find.text('Geldig t/m 31 december 2030');
    expect(expiry,findsOneWidget);
    expect(tester.getTopLeft(expiry).dy,greaterThan(tester.getBottomLeft(find.text(L10n.current.usedThisCard)).dy));
    expect(tester.getBottomRight(expiry).dx,lessThanOrEqualTo(360));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('Android system navigation', () {
    const screenSize = Size(360, 740);
    const navigationBar = FakeViewPadding(bottom: 48);

    Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = screenSize;
      tester.view.padding = navigationBar;
      tester.view.viewPadding = navigationBar;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);

      await pumpGiftScreen(tester, screen);
    }

    testWidgets('keeps the gift card scanner hint above the system bar', (
      tester,
    ) async {
      await pumpScreen(tester, const GiftCardViewScreen(
        items: [
          {'name': 'Voorbeeldwinkel', 'code': '123456789012'},
          {'name': 'Tweede winkel', 'code': '987654321012'},
        ],
        initialIndex: 0,
      ));

      final hint = find.text(L10n.current.holdYourScreenUpToTheScanner);
      expect(
        tester.getRect(hint).bottom,
        lessThanOrEqualTo(screenSize.height - navigationBar.bottom),
      );
    });

    testWidgets('keeps the gift card edit form above the system bar', (
      tester,
    ) async {
      await pumpScreen(tester, const EditGiftCardScreen(item: {
        'name': 'Voorbeeldwinkel',
        'code': '123456789012',
        'expiryDate': '2030-12-31',
      }));

      final form = find.byType(ListView);
      expect(
        tester.getRect(form).bottom,
        screenSize.height - navigationBar.bottom,
      );
      final save = find.widgetWithText(FilledButton, L10n.current.save);
      final formScroll = find.descendant(
        of: form,
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(save, 200, scrollable: formScroll);
      expect(save.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(save).bottom,
        lessThanOrEqualTo(screenSize.height - navigationBar.bottom),
      );
    });
  });

  group('gift card detail identifiers', () {
    const barcode = '123456789012';
    const cardNumbers = <String, String>{
      'matching card number': barcode,
      'different card number': '009876543210',
      'no card number': '',
    };

    for (final entry in cardNumbers.entries) {
      testWidgets('shows only distinct identifiers with ${entry.key}', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await pumpGiftScreen(
          tester,
          GiftCardViewScreen(
            items: [
              {
                'name': 'Voorbeeldwinkel',
                'code': barcode,
                'cardNumber': entry.value,
              },
            ],
            initialIndex: 0,
          ),
        );

        await tester.tap(find.byTooltip(L10n.current.detailsAndOptions));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text(L10n.current.giftCardDetails424), findsOneWidget);

        final hasCardNumber = entry.value.isNotEmpty;
        final showsBarcode = entry.value != barcode;
        expect(
          find.text('${L10n.current.cardNumber}\n${entry.value}'),
          hasCardNumber ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('${L10n.current.barcode}\n$barcode'),
          showsBarcode ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(L10n.current.copy),
          findsNWidgets(hasCardNumber && showsBarcode ? 2 : 1),
        );
      });
    }
  });
}
