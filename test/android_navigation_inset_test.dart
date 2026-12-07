import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paskluis_v1/data/services/settings_service.dart';
import 'package:paskluis_v1/features/cards/add_card_screen.dart';
import 'package:paskluis_v1/features/cards/card_view_screen.dart';
import 'package:paskluis_v1/features/cards/choose_card_template_screen.dart';
import 'package:paskluis_v1/features/cards/edit_card_screen.dart';
import 'package:paskluis_v1/features/qr_codes/add_qr_code_screen.dart';
import 'package:paskluis_v1/features/qr_codes/choose_qr_code_screen.dart';
import 'package:paskluis_v1/features/qr_codes/edit_qr_set_screen.dart';
import 'package:paskluis_v1/features/qr_codes/qr_codes_screen.dart';
import 'package:paskluis_v1/l10n/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const screenSize = Size(450, 740);
  const systemBar = FakeViewPadding(bottom: 48);

  Future<void> pumpScreen(WidgetTester tester, Widget screen) async {
    SharedPreferences.setMockInitialValues({});
    await SettingsService.init();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = screenSize;
    tester.view.padding = systemBar;
    tester.view.viewPadding = systemBar;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);

    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  }

  testWidgets('loyalty card scan hint stays above the Android system bar', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const CardViewScreen(
        items: [
          {'name': 'Shop', 'code': '123456789012'},
        ],
        initialIndex: 0,
      ),
    );

    final hint = find.text(L10n.current.holdTheBarcodeUpToTheScanner);
    expect(
      tester.getRect(hint).bottom,
      lessThanOrEqualTo(screenSize.height - systemBar.bottom),
    );
  });

  const scrollableScreens = <String, Widget>{
    'loyalty card chooser': ChooseCardTemplateScreen(type: 'Pasje'),
    'add loyalty card': AddCardScreen(),
    'edit loyalty card': EditCardScreen(item: {}),
    'QR code chooser': ChooseQrCodeScreen(),
    'add QR code': AddQrCodeScreen(),
    'edit QR code': AddQrCodeScreen(isEditing: true),
    'edit QR set': EditQrSetScreen(item: {'codes': 'first|||second'}),
    'QR code display': QrCodeViewScreen(
      items: [
        {'name': 'Test code', 'code': 'fixture', 'type': 'QR-code'},
      ],
      initialIndex: 0,
    ),
    'QR set display': QrCodeViewScreen(
      items: [
        {'name': 'Test set', 'codes': 'first|||second', 'type': 'QR-set'},
      ],
      initialIndex: 0,
    ),
  };

  for (final entry in scrollableScreens.entries) {
    testWidgets('${entry.key} scrolls above the Android system bar', (
      tester,
    ) async {
      await pumpScreen(tester, entry.value);
      final list = find.byType(ListView);
      expect(tester.getRect(list).bottom, screenSize.height - systemBar.bottom);
    });
  }
}
