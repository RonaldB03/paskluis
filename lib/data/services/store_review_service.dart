import 'dart:convert';
import 'dart:io';
import 'package:in_app_review/in_app_review.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only local usage counters and request dates; no card data or review results.
class StoreReviewService {
  StoreReviewService({
    Future<SharedPreferences> Function()? preferences,
    DateTime Function()? now,
    Future<String> Function()? version,
    Future<bool> Function()? available,
    Future<void> Function()? request,
    Future<void> Function()? openListing,
    bool? supported,
  }) : _preferences = preferences ?? SharedPreferences.getInstance,
       _now = now ?? DateTime.now,
       _version =
           version ?? (() async => (await PackageInfo.fromPlatform()).version),
       _available = available ?? InAppReview.instance.isAvailable,
       _request = request ?? InAppReview.instance.requestReview,
       _openListing =
           openListing ??
           (() =>
               InAppReview.instance.openStoreListing(appStoreId: '6764876159')),
       supported = supported ?? (Platform.isIOS || Platform.isAndroid);

  static final instance = StoreReviewService();
  static const preferenceKey = 'store_review_usage_v1';
  final bool supported;
  final Future<SharedPreferences> Function() _preferences;
  final DateTime Function() _now;
  final Future<String> Function() _version;
  final Future<bool> Function() _available;
  final Future<void> Function() _request;
  final Future<void> Function() _openListing;
  Future<void> _queue = Future.value();

  Future<void> _serial(Future<void> Function() operation) {
    final next = _queue.then((_) => operation());
    _queue = next.catchError((Object _) {});
    return next;
  }

  Map<String, dynamic> _read(SharedPreferences prefs) {
    try {
      return Map<String, dynamic>.from(
        jsonDecode(prefs.getString(preferenceKey) ?? '{}') as Map,
      );
    } catch (_) {
      return {};
    }
  }

  DateTime? _date(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;
  int _uses(Map<String, dynamic> row) =>
      row['uses'] is int ? (row['uses'] as int).clamp(0, 5) : 0;
  List<String> _days(Map<String, dynamic> row) => row['days'] is List
      ? (row['days'] as List).whereType<String>().take(3).toList()
      : [];

  Future<void> recordCompletedUse() async {
    if (!supported) return;
    try {
      await _serial(() async {
        final prefs = await _preferences();
        final row = _read(prefs);
        final now = _now().toUtc();
        final last = _date(row['lastUse']);
        if (last != null && now.isBefore(last)) return;
        row['firstUse'] ??= now.toIso8601String();
        row['lastUse'] = now.toIso8601String();
        row['uses'] = (_uses(row) + 1).clamp(0, 5);
        final days = _days(row);
        final day = now.toIso8601String().substring(0, 10);
        if (!days.contains(day) && days.length < 3) days.add(day);
        row['days'] = days;
        await prefs.setString(preferenceKey, jsonEncode(row));
      });
    } catch (_) {
      // A review request must never interfere with the vault.
    }
  }

  bool _eligible(Map<String, dynamic> row, DateTime now, String version) {
    final first = _date(row['firstUse']);
    final last = _date(row['lastUse']);
    final attempt = _date(row['lastAttempt']);
    return version.isNotEmpty &&
        first != null &&
        last != null &&
        !now.isBefore(last) &&
        now.difference(first) >= const Duration(days: 7) &&
        _uses(row) >= 5 &&
        _days(row).length >= 3 &&
        row['lastVersion'] != version &&
        (attempt == null ||
            now.difference(attempt) >= const Duration(days: 120));
  }

  Future<void> _saveAttempt(
    SharedPreferences prefs,
    Map<String, dynamic> row,
    String version,
  ) async {
    row['lastAttempt'] = _now().toUtc().toIso8601String();
    row['lastVersion'] = version;
    row['uses'] = 0;
    row['days'] = <String>[];
    if (!await prefs.setString(preferenceKey, jsonEncode(row))) {
      throw StateError('Cannot save review cooldown');
    }
  }

  Future<void> maybeRequest({required bool Function() canPresent}) async {
    if (!supported) return;
    try {
      await _serial(() async {
        final prefs = await _preferences();
        final row = _read(prefs);
        final version = await _version();
        if (!canPresent() || !_eligible(row, _now().toUtc(), version)) return;
        if (!await _available().timeout(const Duration(seconds: 3)) ||
            !canPresent()) {
          return;
        }
        // Count attempts, not successful reviews: stores do not disclose that.
        // Persist before invoking native UI, even if the store suppresses it.
        await _saveAttempt(prefs, row, version);
        if (!canPresent()) return;
        await _request().timeout(const Duration(seconds: 15));
      });
    } catch (_) {
      // No custom prompt or automatic store redirect when the native UI is unavailable.
    }
  }

  /// Explicit settings action opens the store; it does not depend on prompt quotas.
  Future<bool> openStoreListing() async {
    if (!supported) return false;
    try {
      await _serial(() async {
        await _openListing().timeout(const Duration(seconds: 15));
        try {
          final prefs = await _preferences();
          await _saveAttempt(prefs, _read(prefs), await _version());
        } catch (_) {}
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}
