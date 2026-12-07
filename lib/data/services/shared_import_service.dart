import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:paskluis_v1/l10n/l10n.dart';

import '../../shared/utils/qr_set_codes.dart';
import 'storage_service.dart';

class SharedImportCode {
  const SharedImportCode({
    required this.value,
    required this.format,
    this.page = 0,
    this.seat = '',
  });

  final String value;
  final String format;
  final int page;
  final String seat;

  bool get isQr => format == 'qr';
}

class SharedImportDraft {
  const SharedImportDraft({
    required this.id,
    required this.fileName,
    required this.name,
    required this.date,
    required this.codes,
    this.approved = false,
    this.gift = false,
    this.incomplete = false,
    this.readFailed = false,
  });

  final String id;
  final String fileName;
  final String name;
  final String date;
  final List<SharedImportCode> codes;
  final bool approved;
  final bool gift;
  final bool incomplete;
  final bool readFailed;

  static SharedImportDraft? parse(String json) {
    final Object? data;
    try {
      data = jsonDecode(json);
    } on FormatException {
      return null;
    }
    if (data is! Map) return null;
    final id = data['id'];
    if (id is! String || !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
      return null;
    }

    final codes = <SharedImportCode>[];
    final seen = <String>{};
    final entries = data['codes'];
    for (final entry in (entries is List ? entries : const []).whereType<Map>()) {
      final value = entry['value'];
      final format = entry['format'];
      if (value is! String ||
          value.trim().isEmpty ||
          format is! String ||
          !seen.add('$format:$value')) {
        continue;
      }
      codes.add(
        SharedImportCode(
          value: value,
          format: format,
          page: entry['page'] is int ? entry['page'] as int : 0,
          seat: _text(entry['seat']),
        ),
      );
    }
    return SharedImportDraft(
      id: id,
      fileName: _text(data['fileName']),
      name: _text(data['name']),
      date: _text(data['date']),
      codes: codes,
      approved: data['approved'] == true,
      gift: data['gift'] == true,
      incomplete: data['incomplete'] == true,
      readFailed: data['readFailed'] == true,
    );
  }

  static String _text(Object? value) => value is String ? value : '';
}

abstract final class SharedImportService {
  static const channel = MethodChannel('nl.paskluis.app/shared-import');

  static Future<List<SharedImportDraft>> pending() async {
    try {
      final rows = await channel.invokeListMethod<String>('pending') ?? [];
      return rows.map(SharedImportDraft.parse).nonNulls.toList();
    } on MissingPluginException {
      return const [];
    }
  }

  static Future<void> remove(String id) =>
      channel.invokeMethod<void>('remove', id);

  static String cardId(String id) => 'shared-import-$id';

  static bool contains(String id) => StorageService.cardsBox.values
      .whereType<Map>()
      .any((card) => card['id'] == cardId(id));

  static Future<void> save({
    required String id,
    required String name,
    required String date,
    required List<SharedImportCode> codes,
  }) async {
    if (contains(id)) {
      await StorageService.cardsBox.flush();
      return;
    }
    final first = codes.first;
    final isSet = first.isQr && codes.length > 1;
    final now = DateTime.now().toIso8601String();
    await StorageService.addCard({
      'id': cardId(id),
      'type': isSet ? 'QR-set' : (first.isQr ? 'QR-code' : 'Pasje'),
      'name': name.trim(),
      'code': isSet ? '' : first.value,
      if (isSet) 'codes': encodeQrSetCodes(codes.map((code) => code.value).toList()),
      if (isSet) 'used': List.filled(codes.length, 'false').join('|||'),
      'codeFormat': first.isQr ? 'qr' : 'barcode',
      if (!first.isQr) 'barcodeSymbology': first.format,
      if (!first.isQr) 'cardNumber': first.value,
      'note': date.trim().isEmpty
          ? ''
          : L10n.current.sharedImportDateNote(date.trim()),
      'isFavorite': false,
      'createdAt': now,
      'updatedAt': now,
    });
  }
}
