import 'dart:convert';
import 'dart:io';
import 'package:url_launcher/url_launcher.dart';
import '../../core/config/supabase_config.dart';
import 'account_service.dart';
import 'promotion_claim_storage.dart';
import 'purchase_service.dart';

class PlusOffer {
  const PlusOffer(this.state, {this.code, this.appleAppId});
  final String state;
  final String? code;
  final String? appleAppId;
  bool get visible => ['available', 'pending', 'expired'].contains(state);
  bool get resumable => state == 'pending';
  bool get hasClaim => ['pending', 'confirmed', 'expired'].contains(state);

  Uri redemptionUrl(String platform) {
    if (state != 'pending' ||
        !RegExp(r'^[A-Z0-9]{6,64}$').hasMatch(code ?? '')) {
      throw const FormatException('Invalid store offer');
    }
    if (platform == 'google') {
      return Uri.https('play.google.com', '/redeem', {'code': code!});
    }
    if (platform != 'apple' ||
        !RegExp(r'^[0-9]{6,20}$').hasMatch(appleAppId ?? '')) {
      throw const FormatException('Invalid store app');
    }
    return Uri.https('apps.apple.com', '/redeem', {
      'ctx': 'offercodes',
      'id': appleAppId!,
      'code': code!,
    });
  }
}

class PlusPromotionService {
  String? get platform => Platform.isIOS
      ? 'apple'
      : Platform.isAndroid
      ? 'google'
      : null;
  Future<bool> hasPlus() async =>
      (await AccountService.loadPlusStatus()).isActive;
  Future<void> restore() => PurchaseService.restore();
  Future<bool> open(PlusOffer offer) => launchUrl(
    offer.redemptionUrl(platform!),
    mode: LaunchMode.externalApplication,
  );

  Future<PlusOffer> load() async {
    if (platform == null) return const PlusOffer('hidden');
    return _request('status', await PromotionClaimStorage.read());
  }

  Future<PlusOffer> claim() async {
    if (platform == null) return const PlusOffer('hidden');
    return _request('claim', await PromotionClaimStorage.getOrCreate());
  }

  Future<PlusOffer> _request(String action, String? token) async {
    // A guest request deliberately does not await refresh of an app login.
    final client = HttpClient();
    try {
      return await (() async {
        final request = await client.postUrl(
          Uri.parse('${SupabaseConfig.url}/functions/v1/plus-promotion'),
        );
        request.headers.contentType = ContentType.json;
        request.headers.set('apikey', SupabaseConfig.publishableKey);
        request.headers.set(
          'Authorization',
          'Bearer ${SupabaseConfig.publishableKey}',
        );
        request.write(
          jsonEncode({'action': action, 'platform': platform, 'token': token}),
        );
        final response = await request.close();
        if (response.statusCode != 200) {
          throw StateError('Promotion unavailable');
        }
        final data =
            jsonDecode(await utf8.decoder.bind(response).join())
                as Map<String, dynamic>;
        return PlusOffer(
          data['state'] as String,
          code: data['code'] as String?,
          appleAppId: data['appleAppId'] as String?,
        );
      })().timeout(const Duration(seconds: 8));
    } finally {
      client.close(force: true);
    }
  }
}
