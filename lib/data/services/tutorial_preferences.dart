import 'package:shared_preferences/shared_preferences.dart';

abstract final class TutorialPreferences {
  static const _pendingKey = 'first_use_tutorial_pending';

  /// Read before startup writes preferences on a new installation.
  static Future<bool> isPending({required bool hasSavedCards}) async {
    final prefs = await SharedPreferences.getInstance();
    return !hasSavedCards &&
        (prefs.getBool(_pendingKey) ?? prefs.getKeys().isEmpty);
  }

  static Future<void> setPending(bool pending) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_pendingKey, pending);
  }
}
