import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:paskluis_v1/data/services/locale_service.dart';
import 'package:paskluis_v1/data/services/shared_import_service.dart';
import 'package:paskluis_v1/data/services/storage_service.dart';
import 'package:paskluis_v1/features/shared_import/shared_import_screen.dart';
import 'package:paskluis_v1/l10n/generated/app_localizations.dart';
import 'package:paskluis_v1/shared/utils/qr_set_codes.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _id = 'c0d0e0f0-1234-4567-89ab-c0d0e0f00001';
const _codes = [
  SharedImportCode(value: '1|||TICKET', format: 'qr', page: 1),
  SharedImportCode(value: 'TICKET 2', format: 'qr', page: 2),
  SharedImportCode(value: ' TICKET 3 ', format: 'qr', page: 3),
];

Future<Directory> _openVault() async {
  final folder = await Directory.systemTemp.createTemp('paskluis-shared-import-');
  Hive.init(folder.path);
  await Hive.openBox(StorageService.cardsBoxName);
  return folder;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'app_language': 'nl'});
    await LocaleService.init();
  });

  test('reads native drafts and keeps exact barcode and QR payloads', () {
    final draft = SharedImportDraft.parse(jsonEncode({
      'id': _id,
      'approved': true,
      'codes': [
        {'value': ' A|||B ', 'format': 'qr'},
        {'value': ' A|||B ', 'format': 'qr'},
        {'value': '001234567', 'format': 'code128', 'seat': 'Stoel 12', 'page': 2},
      ],
    }))!;
    expect(draft.approved, isTrue);
    expect(draft.codes.map((code) => code.value), [' A|||B ', '001234567']);
    expect(draft.codes.last.seat, 'Stoel 12');
    expect(draft.codes.last.page, 2);
    expect(decodeQrSetCodes('ABC|||DEF'), ['ABC', 'DEF']);
    expect(decodeQrSetCodes(encodeQrSetCodes(['qr-set:v1:ABC', 'X|||Y'])),
        ['qr-set:v1:ABC', 'X|||Y']);
  });

  test('confirmed imports can retry without duplicating a saved set', () async {
    final folder = await _openVault();
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        await SharedImportService.save(
          id: _id,
          name: 'Nacht aan de Haven',
          date: '26 juni 2027',
          codes: _codes,
        );
      }
      final item = StorageService.cardsBox.values.single as Map;
      expect(item['id'], SharedImportService.cardId(_id));
      expect(item['type'], 'QR-set');
      expect(item['note'], 'Datum: 26 juni 2027');
      expect(decodeQrSetCodes(item['codes'] as String),
          _codes.map((code) => code.value));
    } finally {
      await Hive.close();
      await folder.delete(recursive: true);
    }
  });

  testWidgets('review saves only the two selected tickets as one QR set', (tester) async {
    await tester.runAsync(() async {
      final folder = await _openVault();
      try {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(340, 640);
        tester.view.padding = const FakeViewPadding(bottom: 48);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetPadding);
        await tester.pumpWidget(
          const MaterialApp(
            locale: Locale('nl'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SharedImportScreen(
              draft: SharedImportDraft(
                id: _id,
                fileName: 'Concerttickets.pdf',
                name: 'Nacht aan de Haven',
                date: '26 juni 2027',
                codes: _codes,
              ),
            ),
          ),
        );
        final ticket = find.text('Ticket 2');
        await tester.scrollUntilVisible(
          ticket,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(ticket);
        await tester.pump();
        final save = find.text('Bewaar 2 tickets');
        expect(tester.getBottomRight(save).dy, lessThan(592));
        await tester.tap(save);
        for (var attempt = 0; attempt < 80; attempt++) {
          await tester.pump(const Duration(milliseconds: 20));
          if (find.text('QR-set bewaard').evaluate().isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(find.text('QR-set bewaard'), findsOneWidget);
        final item = StorageService.cardsBox.values.single as Map;
        expect(item['type'], 'QR-set');
        expect(decodeQrSetCodes(item['codes'] as String), [_codes[0].value, _codes[2].value]);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await Hive.close();
        await folder.delete(recursive: true);
      }
    });
  });
}
