import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paskluis_v1/data/services/locale_service.dart';
import 'package:paskluis_v1/data/services/tutorial_preferences.dart';
import 'package:paskluis_v1/data/templates/card_templates.dart';
import 'package:paskluis_v1/features/cards/choose_card_template_screen.dart';
import 'package:paskluis_v1/features/settings/help_center_screen.dart';
import 'package:paskluis_v1/features/tutorial/tutorial_screen.dart';
import 'package:paskluis_v1/l10n/generated/app_localizations.dart';
import 'package:paskluis_v1/shared/widgets/brand_logo.dart';
import 'package:paskluis_v1/shared/widgets/brand_picker_logo.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _open(WidgetTester tester, Widget screen, String country) async {
  tester.platformDispatcher.localeTestValue = Locale('en', country);
  addTearDown(tester.platformDispatcher.clearLocaleTestValue);
  SharedPreferences.setMockInitialValues({'app_language': 'nl'});
  await LocaleService.init();
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('nl'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: screen,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.text(label);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only an unused installation presents the tour automatically', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await TutorialPreferences.isPending(hasSavedCards: true), isFalse);
    expect(await TutorialPreferences.isPending(hasSavedCards: false), isTrue);
    await LocaleService.init();
    await TutorialPreferences.setPending(true);
    expect(await TutorialPreferences.isPending(hasSavedCards: false), isTrue);
    await TutorialPreferences.setPending(false);
    expect(await TutorialPreferences.isPending(hasSavedCards: false), isFalse);

    SharedPreferences.setMockInitialValues({'app_language': 'nl'});
    expect(await TutorialPreferences.isPending(hasSavedCards: false), isFalse);
  });

  const examples = {
    'NL': ['Gall & Gall', 'Albert Heijn', 'HEMA'],
    'BE': ['Colruyt Xtra', 'Delhaize', 'Brico'],
    'DE': ['Klantenkaart'],
  };
  for (final entry in examples.entries) {
    testWidgets('tour uses examples for device region ${entry.key}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 570);
      tester.view.padding = const FakeViewPadding(bottom: 48);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);
      bool? addCard;
      await _open(
        tester,
        TutorialScreen(onExit: (value) => addCard = value),
        entry.key,
      );
      expect(find.text('Welkom bij PasKluis'), findsOneWidget);
      expect(find.text('Overslaan'), findsOneWidget);
      await _tap(tester, 'Bekijk rondleiding');
      final intro = entry.key == 'DE'
          ? 'scan een klantenkaart'
          : entry.value.first;
      expect(find.textContaining(intro), findsOneWidget);
      await _tap(tester, 'Volgende');
      expect(find.byType(BarcodeWidget), findsOneWidget);
      expect(find.text(entry.value.first), findsOneWidget);
      await _tap(tester, 'Volgende');
      for (final name in entry.value) {
        expect(find.text(name), findsOneWidget);
      }
      if (entry.key == 'NL') {
        expect(
          tester
              .widgetList<BrandPickerLogo>(find.byType(BrandPickerLogo))
              .map((logo) => (logo.brand.logoAsset, logo.brand.color)),
          [
            ('assets/logos/managed/gall-gall.png', Colors.white),
            ('assets/logos/managed/albert-heijn.png', const Color(0xFF00A0E2)),
            ('assets/logos/managed/hema.png', const Color(0xFFE81212)),
          ],
        );
      }
      for (final other in examples.entries.where(
        (other) => other.key != entry.key,
      )) {
        for (final name in other.value) {
          expect(find.text(name), findsNothing);
        }
      }
      final addButton = find.ancestor(
        of: find.text('Voeg je eerste kaart toe'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );
      await tester.ensureVisible(addButton);
      await tester.pumpAndSettle();
      expect(tester.getBottomRight(addButton).dy, lessThanOrEqualTo(522));
      await tester.tap(addButton);
      await tester.pumpAndSettle();
      expect(addCard, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tour uses the current catalogue artwork and picker layout', (
    tester,
  ) async {
    const managedGall = CardBrandTemplate(
      id: 'gall-gall',
      name: 'Gall & Gall',
      logoAsset: 'assets/logos/managed/gall-gall.png',
      color: Color(0xFFEEEEEE),
      logoLayout: {'pickerScale': 0.8, 'pickerX': 5, 'pickerY': -3},
    );
    const managedAlbertHeijn = CardBrandTemplate(
      id: 'albert-heijn',
      name: 'Albert Heijn',
      logoAsset: 'assets/logos/managed/albert-heijn.png',
      color: Color(0xFF009DDA),
    );
    await _open(
      tester,
      TutorialScreen(
        onExit: (_) {},
        loadBrands: () async => [managedGall, managedAlbertHeijn],
      ),
      'NL',
    );
    await _tap(tester, 'Bekijk rondleiding');
    await _tap(tester, 'Volgende');

    final gallery = find.byType(BrandPickerLogo);
    expect(tester.widget<BrandPickerLogo>(gallery).brand, same(managedGall));
    final renderedLogo = tester.widget<BrandLogo>(find.byType(BrandLogo));
    expect(renderedLogo.source, managedGall.logoAsset);
    expect(renderedLogo.scale, 0.8);
    expect(renderedLogo.offsetX, 5);
    expect(renderedLogo.offsetY, -3);

    await _tap(tester, 'Volgende');
    final cards = tester.widgetList<BrandPickerLogo>(gallery);
    expect(cards.map((card) => card.brand).take(2), [
      managedGall,
      managedAlbertHeijn,
    ]);
  });

  testWidgets('Help can replay and close the tour or open the card picker', (
    tester,
  ) async {
    await _open(tester, const HelpCenterScreen(), 'BE');
    await _tap(tester, 'Rondleiding');
    await _tap(tester, 'Overslaan');
    expect(find.byType(HelpCenterScreen), findsOneWidget);

    await _tap(tester, 'Rondleiding');
    await _tap(tester, 'Bekijk rondleiding');
    await _tap(tester, 'Volgende');
    await _tap(tester, 'Volgende');
    await _tap(tester, 'Voeg je eerste kaart toe');
    expect(
      tester
          .widget<ChooseCardTemplateScreen>(
            find.byType(ChooseCardTemplateScreen),
          )
          .type,
      'Pasje',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HelpCenterScreen), findsOneWidget);
    expect(find.byType(TutorialScreen), findsNothing);
  });
}
