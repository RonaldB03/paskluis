import 'dart:convert';

const _separator = '|||';
const _jsonPrefix = 'qr-set:v1:';

/// Keep existing sets readable and preserve imported payloads containing pipes.
List<String> decodeQrSetCodes(String stored) {
  if (stored.startsWith(_jsonPrefix)) {
    try {
      final decoded = jsonDecode(stored.substring(_jsonPrefix.length));
      if (decoded is List && decoded.every((code) => code is String)) {
        return decoded.cast<String>().toList();
      }
    } on FormatException {
      // Older records may start with these characters as part of a QR payload.
    }
  }
  return stored.split(_separator).where((code) => code.trim().isNotEmpty).toList();
}

String encodeQrSetCodes(List<String> codes) {
  final legacy = codes.join(_separator);
  if (legacy.startsWith(_jsonPrefix) ||
      codes.any((code) => code.contains(_separator))) {
    return '$_jsonPrefix${jsonEncode(codes)}';
  }
  return legacy;
}
