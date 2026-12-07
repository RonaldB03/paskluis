import 'package:flutter/material.dart';

class CardBrandTemplate {
  final String id;
  final String name;
  final String countryCode;
  final String logoAsset;
  final Color color;
  final Map<String, double> logoLayout;
  final bool isFeatured;
  final List<String> searchTerms;
  final List<String> recognitionKeywords;
  final List<String> barcodePrefixes;

  /// 👇 NIEUW
  final List<String> supportedTypes;

  const CardBrandTemplate({
    required this.id,
    required this.name,
    required this.logoAsset,
    required this.color,
    this.countryCode = 'NL',
    this.logoLayout = const {},
    this.isFeatured = false,
    this.searchTerms = const [],
    this.recognitionKeywords = const [],
    this.barcodePrefixes = const [],
    this.supportedTypes = const ['Pasje'], // 👈 backward compatible
  });
}

CardBrandTemplate cardBrandTemplateFromJson(Map<String, dynamic> json) {
  final rawColor = (json['brand_color']?.toString() ?? '#D51B46')
      .replaceFirst('#', '');
  final colorValue = int.tryParse('FF$rawColor', radix: 16) ?? 0xFFD51B46;
  final supportedTypes = <String>[
    if (json['supports_loyalty_card'] == true) 'Pasje',
    if (json['supports_gift_card'] == true) 'Cadeaukaart',
  ];

  return CardBrandTemplate(
    id: json['slug']?.toString() ?? '',
    name: json['name']?.toString() ?? '',
    countryCode: json['country_code']?.toString() ?? 'NL',
    logoAsset: json['logo_path']?.toString() ?? '',
    color: Color(colorValue),
    isFeatured: json['is_featured'] == true,
    searchTerms: (json['aliases'] as List<dynamic>? ?? const [])
        .map((value) => value.toString().toLowerCase())
        .toList(),
    recognitionKeywords: (json['recognition_keywords'] as List? ?? const []).map((v) => v.toString()).toList(),
    barcodePrefixes: (json['barcode_prefixes'] as List? ?? const []).map((v) => v.toString()).toList(),
    logoLayout: {
      for (final context in const ['home', 'loyalty', 'gift', 'detail', 'picker'])
        ...{
          '${context}Scale': _layoutValue(json['logo_${context}_scale'], 1),
          '${context}X': _layoutValue(json['logo_${context}_x'], 0),
          '${context}Y': _layoutValue(json['logo_${context}_y'], 0),
        },
    },
    supportedTypes: supportedTypes,
  );
}

double _layoutValue(Object? value, double fallback) =>
    double.tryParse(value?.toString() ?? '') ?? fallback;

Map<String, String> logoLayoutCardFields(CardBrandTemplate brand) => {
  for (final entry in brand.logoLayout.entries)
    'logo${entry.key[0].toUpperCase()}${entry.key.substring(1)}':
        entry.value.toString(),
};

/// 🔥 ALLE MERKEN (CENTRAAL)
const List<CardBrandTemplate> cardBrandTemplates = [
  CardBrandTemplate(
    id: 'albert_heijn',
    name: 'Albert Heijn',
    logoAsset: 'assets/logos/managed/albert-heijn.png',
    color: Color(0xFF00A0E2),
    isFeatured: true,
    supportedTypes: ['Pasje', 'Cadeaukaart'],
  ),
  CardBrandTemplate(
    id: 'kruidvat',
    name: 'Kruidvat',
    logoAsset: 'assets/logos/kruidvat.png',
    color: Color(0xFFE30613),
    isFeatured: true,
    supportedTypes: ['Pasje'],
  ),
  CardBrandTemplate(
    id: 'jumbo',
    name: 'Jumbo',
    logoAsset: 'assets/logos/jumbo.png',
    color: Color(0xFFFFC400),
    isFeatured: true,
    supportedTypes: ['Pasje', 'Cadeaukaart'],
  ),
  CardBrandTemplate(
    id: 'hema',
    name: 'HEMA',
    logoAsset: 'assets/logos/managed/hema.png',
    color: Color(0xFFE81212),
    supportedTypes: ['Pasje', 'Cadeaukaart'],
  ),
  CardBrandTemplate(
    id: 'gall-gall',
    name: 'Gall & Gall',
    logoAsset: 'assets/logos/managed/gall-gall.png',
    color: Colors.white,
    isFeatured: true,
    supportedTypes: ['Pasje', 'Cadeaukaart'],
  ),
];

/// 🎯 FILTER HELPER (BELANGRIJK)
List<CardBrandTemplate> getTemplatesByType(String type) {
  return cardBrandTemplates
      .where((brand) => brand.supportedTypes.contains(type))
      .toList();
}
