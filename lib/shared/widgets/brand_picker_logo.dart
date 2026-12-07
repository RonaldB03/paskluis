import 'package:flutter/material.dart';

import '../../data/templates/card_templates.dart';
import 'brand_logo.dart';

class BrandPickerLogo extends StatelessWidget {
  const BrandPickerLogo({
    super.key,
    required this.brand,
    required this.width,
    required this.height,
  });

  final CardBrandTemplate brand;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: brand.color,
      borderRadius: BorderRadius.circular(10),
    ),
    child: BrandLogo(
      source: brand.logoAsset,
      scale: brand.logoLayout['pickerScale'] ?? 1,
      offsetX: brand.logoLayout['pickerX'] ?? 0,
      offsetY: brand.logoLayout['pickerY'] ?? 0,
    ),
  );
}
