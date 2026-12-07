import 'package:flutter/material.dart';

import '../../data/services/notification_service.dart';
import '../../data/services/storage_service.dart';
import 'card_preview_screen.dart';
import 'choose_card_template_screen.dart';

Future<Map<String, dynamic>> saveNewCard(
  Map<String, String> result, {
  required String forcedType,
}) async {
  final now = DateTime.now().toIso8601String();

  final Map<String, dynamic> card = {
    'id': result['id'] ?? DateTime.now().millisecondsSinceEpoch.toString(),
    'type': result['type'] ?? forcedType,
    'name': result['name'] ?? '',
    'code': result['code'] ?? '',
    'codeFormat': result['codeFormat'] ?? 'barcode',
    'barcodeSymbology': result['barcodeSymbology'] ?? '',
    'note': result['note'] ?? '',
    'cardNumber': result['cardNumber'] ?? '',
    'pinCode': result['pinCode'] ?? '',
    'initialBalance': result['initialBalance'] ?? '',
    'currentBalance': result['currentBalance'] ?? '',
    'brandId': result['brandId'] ?? '',
    'logoAsset': result['logoAsset'] ?? '',
    'brandColor': result['brandColor'] ?? '',
    for (final entry in result.entries)
      if (entry.key.startsWith('logo') &&
          (entry.key.endsWith('Scale') ||
              entry.key.endsWith('X') ||
              entry.key.endsWith('Y')))
        entry.key: entry.value,
    'customImage': result['customImage'] ?? '',
    'isFavorite': result['isFavorite'] == 'true',
    'createdAt': result['createdAt'] ?? now,
    'updatedAt': result['updatedAt'] ?? now,
    'lastUsedAt': result['lastUsedAt'] ?? '',
    'balanceHistory': result['balanceHistory'] ?? '[]',
    'balanceUpdatedAt': result['balanceUpdatedAt'] ?? '',
    'expiryDate': result['expiryDate'] ?? '',
    'expiryNotificationsEnabled':
        result['expiryNotificationsEnabled'] == 'true',
    'isArchived': result['isArchived'] == 'true',
  };

  await StorageService.addCard(card);
  try {
    await NotificationService.syncGiftCard(card);
  } catch (_) {
    // Saving the card is the primary action; reminders are best effort.
  }
  return card;
}

Future<void> openLoyaltyCardAddFlow(BuildContext context) async {
  final result = await Navigator.push<Map<String, String>>(
    context,
    MaterialPageRoute(
      builder: (_) => const ChooseCardTemplateScreen(type: 'Pasje'),
    ),
  );

  if (!context.mounted || result == null) return;

  final savedCard = await saveNewCard(result, forcedType: 'Pasje');

  if (!context.mounted) return;

  if (result['openPreviewAfterSave'] == 'true') {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CardPreviewScreen(
          item: savedCard.map(
            (key, value) => MapEntry(key, value?.toString() ?? ''),
          ),
        ),
      ),
    );
  }
}
