import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:paskluis_v1/l10n/l10n.dart';

import '../../data/services/brand_catalog_service.dart';
import '../../data/services/brand_picker_catalog.dart';
import '../../data/templates/card_templates.dart';
import '../../shared/widgets/brand_picker_logo.dart';

const _red = Color(0xFFD51B46);
const _pink = Color(0xFFF9E5EB);
const _ink = Color(0xFF211D27);
const _logo = 'assets/tutorial/paskluis.png';

class TutorialScreen extends StatefulWidget {
  const TutorialScreen({
    super.key,
    required this.onExit,
    this.loadBrands = BrandCatalogService.load,
  });

  final ValueChanged<bool> onExit;
  final Future<List<CardBrandTemplate>> Function() loadBrands;

  @override
  State<TutorialScreen> createState() => _TutorialScreenState();
}

class _TutorialScreenState extends State<TutorialScreen> {
  late final _country = loadBrandPickerCountry();
  List<CardBrandTemplate> _brands = const [];
  int _step = 0;

  @override
  void initState() {
    super.initState();
    widget.loadBrands().then((brands) {
      if (mounted) setState(() => _brands = brands);
    });
  }

  CardBrandTemplate _catalogBrand(CardBrandTemplate fallback) {
    final id = fallback.id.replaceAll('_', '-');
    final name = fallback.name.toLowerCase();
    for (final brand in _brands) {
      if (brand.countryCode.toUpperCase() == fallback.countryCode &&
          brand.logoAsset.isNotEmpty &&
          (brand.id.replaceAll('_', '-') == id ||
              brand.name.toLowerCase() == name)) {
        return brand;
      }
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    final strings = L10n.current;
    return FutureBuilder<String?>(
      future: _country,
      builder: (context, snapshot) {
        final examples = switch (snapshot.data?.toUpperCase()) {
          'NL' => _dutchCards,
          'BE' => _belgianCards,
          _ => [
            CardBrandTemplate(
              id: '',
              name: strings.tutorialExampleCard,
              logoAsset: '',
              color: _pink,
            ),
          ],
        };
        final cards = [
          for (final example in examples)
            if (example.id.isEmpty) example else _catalogBrand(example),
        ];
        final card = cards.first;
        final (title, body, preview, action) = switch (_step) {
          0 => (
            strings.tutorialWelcome,
            strings.tutorialIntro,
            const _WelcomePreview(),
            strings.tutorialStart,
          ),
          1 => (
            strings.tutorialAddTitle,
            card.logoAsset.isEmpty
                ? strings.tutorialAddGenericBody
                : strings.tutorialAddBody(card.name),
            const _AddPreview(),
            strings.next,
          ),
          2 => (
            strings.tutorialCheckoutTitle,
            strings.tutorialCheckoutBody,
            _CheckoutPreview(card: card),
            strings.next,
          ),
          _ => (
            strings.tutorialTryTitle,
            strings.tutorialTryBody,
            _HomePreview(cards: cards),
            strings.tutorialAddFirstCard,
          ),
        };
        final isLastStep = _step == 3;
        return Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    key: ValueKey(_step),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 8, bottom: 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Image.asset(_logo, width: 30, height: 30),
                                    const SizedBox(width: 8),
                                    const Expanded(
                                      child: Text(
                                        'PasKluis',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: _ink,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => widget.onExit(false),
                                      child: Text(
                                        isLastStep
                                            ? strings.close
                                            : strings.tutorialSkip,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                ExcludeSemantics(child: preview),
                                const SizedBox(height: 24),
                                Semantics(
                                  header: true,
                                  child: Text(
                                    title,
                                    style: const TextStyle(
                                      color: _ink,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w900,
                                      height: 1.12,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  body,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    height: 1.45,
                                  ),
                                ),
                                if (_step == 0) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    strings.tutorialWithoutAccount,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_step > 0) ...[
                                  _ProgressDots(step: _step),
                                  const SizedBox(height: 16),
                                ],
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: _red,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size.fromHeight(52),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 12,
                                    ),
                                  ),
                                  onPressed: isLastStep
                                      ? () => widget.onExit(true)
                                      : () => setState(() => _step++),
                                  iconAlignment: IconAlignment.end,
                                  icon: Icon(
                                    isLastStep
                                        ? Icons.add
                                        : Icons.arrow_forward,
                                  ),
                                  label: Text(
                                    action,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProgressDots extends StatelessWidget {
  const _ProgressDots({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) => Semantics(
    label: L10n.current.tutorialStep(step),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var index = 1; index <= 3; index++)
          Container(
            width: index == step ? 22 : 8,
            height: 8,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: index == step ? _red : const Color(0xFFD7D2DB),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
      ],
    ),
  );
}

class _WelcomePreview extends StatelessWidget {
  const _WelcomePreview();

  @override
  Widget build(BuildContext context) => _PreviewPanel(
    color: _pink,
    child: SizedBox(
      height: 151,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Flexible(child: _CoverCard(Icons.credit_card_rounded, -0.18)),
          Image.asset(_logo, width: 76, height: 76),
          const Flexible(child: _CoverCard(Icons.card_giftcard_rounded, 0.18)),
        ],
      ),
    ),
  );
}

class _CoverCard extends StatelessWidget {
  const _CoverCard(this.icon, this.angle);

  final IconData icon;
  final double angle;

  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: angle,
    child: Container(
      width: 66,
      height: 48,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: _red),
    ),
  );
}

class _AddPreview extends StatelessWidget {
  const _AddPreview();

  @override
  Widget build(BuildContext context) {
    final strings = L10n.current;
    final actions = [
      (Icons.document_scanner_outlined, strings.scanCard),
      (Icons.photo_outlined, strings.importPhoto),
      (Icons.edit_outlined, strings.addManually),
    ];
    return _PreviewPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            strings.addLoyaltyCard,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          for (final (icon, label) in actions)
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: icon == Icons.document_scanner_outlined
                    ? _pink
                    : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: icon == Icons.document_scanner_outlined
                    ? Border.all(color: _red)
                    : null,
              ),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: _red),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(label, style: const TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CheckoutPreview extends StatelessWidget {
  const _CheckoutPreview({required this.card});

  final CardBrandTemplate card;

  @override
  Widget build(BuildContext context) => _PreviewPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CardLogo(card: card, height: 54),
        const SizedBox(height: 6),
        Text(
          card.name,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              BarcodeWidget(
                barcode: Barcode.code128(),
                data: '1234567890',
                height: 45,
                drawText: false,
              ),
              const SizedBox(height: 4),
              Text(
                L10n.current.tutorialExample,
                style: const TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _HomePreview extends StatelessWidget {
  const _HomePreview({required this.cards});

  final List<CardBrandTemplate> cards;

  @override
  Widget build(BuildContext context) => _PreviewPanel(
    child: Column(
      children: [
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(Icons.settings_outlined, size: 20),
            Flexible(
              child: Text(
                'PasKluis',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            CircleAvatar(
              radius: 16,
              backgroundColor: _red,
              foregroundColor: Colors.white,
              child: Icon(Icons.add, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              const Icon(Icons.search_rounded, size: 16),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  L10n.current.searchPaskluis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Icon(Icons.star_border_rounded, size: 16),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                L10n.current.favourites,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final card in cards)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    children: [
                      _CardLogo(card: card, height: 50),
                      const SizedBox(height: 5),
                      Text(
                        card.name,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class _PreviewPanel extends StatelessWidget {
  const _PreviewPanel({
    required this.child,
    this.color = const Color(0xFFF5F3F7),
  });

  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(24),
    ),
    child: child,
  );
}

class _CardLogo extends StatelessWidget {
  const _CardLogo({required this.card, required this.height});

  final CardBrandTemplate card;
  final double height;

  @override
  Widget build(BuildContext context) => IconTheme.merge(
    data: const IconThemeData(color: _red),
    child: BrandPickerLogo(brand: card, width: double.infinity, height: height),
  );
}

final _dutchCards = [
  for (final id in const ['gall-gall', 'albert_heijn', 'hema'])
    cardBrandTemplates.firstWhere((brand) => brand.id == id),
];

const _belgianCards = [
  CardBrandTemplate(
    id: 'colruyt-be',
    name: 'Colruyt Xtra',
    countryCode: 'BE',
    logoAsset: 'assets/tutorial/colruyt.png',
    color: Color(0xFFE8F4EB),
  ),
  CardBrandTemplate(
    id: 'delhaize-be',
    name: 'Delhaize',
    countryCode: 'BE',
    logoAsset: 'assets/tutorial/delhaize.png',
    color: Color(0xFFFCEBED),
  ),
  CardBrandTemplate(
    id: 'brico-be',
    name: 'Brico',
    countryCode: 'BE',
    logoAsset: 'assets/tutorial/brico.png',
    color: Color(0xFF252329),
  ),
];
