import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Installation capability, independent of PasKluis sign-in and card backups.
abstract final class PromotionClaimStorage {
  static const _storage = FlutterSecureStorage();
  static const _key = 'plus_promotion_claim_v1';
  static Future<String>? _creating;

  static Future<String?> read() => _storage.read(key: _key);

  static Future<String> getOrCreate() =>
      _creating ??= _create().whenComplete(() => _creating = null);

  static Future<String> _create() async {
    final existing = await read();
    if (existing != null) return existing;
    final random = Random.secure();
    final token = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    // Persist before reserving a code: a lost response must be retryable.
    await _storage.write(key: _key, value: token);
    return token;
  }
}
