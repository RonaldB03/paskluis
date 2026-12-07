import 'dart:async';
import 'package:flutter/material.dart';
import '../../data/services/account_service.dart';
import '../../data/services/locale_service.dart';
import '../../data/services/purchase_service.dart';
import '../../data/services/plus_promotion_service.dart';
import '../../l10n/l10n.dart';
import 'plus_information_screen.dart';

/// Show an upgrade invitation only after inactive access has been confirmed.
class HomePlusPrompt extends StatefulWidget {
  const HomePlusPrompt({super.key, this.promotionService});
  final PlusPromotionService? promotionService;

  @override
  State<HomePlusPrompt> createState() => _HomePlusPromptState();
}

class _HomePlusPromptState extends State<HomePlusPrompt>
    with WidgetsBindingObserver {
  bool _visible = false;
  int _request = 0;
  StreamSubscription<dynamic>? _auth;
  late final _promotion = widget.promotionService ?? PlusPromotionService();
  PlusOffer _offer = const PlusOffer('hidden');
  bool _claiming = false;
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PurchaseService.revision.addListener(_refresh);
    _auth = AccountService.authChanges?.listen((_) => _refresh());
    _refresh(restorePending: true);
  }

  Future<void> _refresh({bool restorePending = false}) async {
    final request = ++_request;
    final userId = AccountService.currentUser?.id;
    if (mounted) setState(() => _visible = false);
    try {
      final active = await _promotion.hasPlus();
      if (!mounted ||
          request != _request ||
          userId != AccountService.currentUser?.id ||
          active) {
        return;
      }
      PlusOffer offer = const PlusOffer('hidden');
      try {
        offer = await _promotion.load();
      } catch (_) {}
      if (!mounted ||
          request != _request ||
          userId != AccountService.currentUser?.id) {
        return;
      }
      setState(() {
        _offer = offer;
        _visible = true;
      });
      if (restorePending && offer.hasClaim && !_restoring) {
        _restoring = true;
        try {
          await _promotion.restore();
        } finally {
          _restoring = false;
        }
        if (mounted) await _refresh();
      }
    } catch (_) {
      if (mounted && request == _request) setState(() => _visible = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh(restorePending: true);
  }

  Future<void> _claim() async {
    if (_claiming) return;
    final nl = LocaleService.languageCode == 'nl';
    final userId = AccountService.currentUser?.id;
    setState(() => _claiming = true);
    try {
      // Recheck just before allocation, including purchases since the banner loaded.
      if (await _promotion.hasPlus()) {
        if (mounted) setState(() => _visible = false);
        return;
      }
      if (!mounted || userId != AccountService.currentUser?.id) return;
      final offer = await _promotion.claim();
      if (!mounted) return;
      setState(() => _offer = offer);
      if (offer.resumable) {
        if (!await _promotion.open(offer)) {
          throw StateError('Store unavailable');
        }
      } else {
        _message(
          offer.state == 'sold_out'
              ? (nl
                    ? 'Alle 100 plekken zijn geclaimd.'
                    : 'All 100 spots have been claimed.')
              : (nl
                    ? 'Deze actie is nu niet beschikbaar.'
                    : 'This offer is currently unavailable.'),
        );
      }
    } catch (_) {
      _message(
        nl
            ? 'Dit lukte niet. Probeer opnieuw zodra je verbinding hebt; je claim blijft bewaard.'
            : 'Please try again when connected. Your claim is saved.',
      );
    } finally {
      if (mounted) setState(() => _claiming = false);
    }
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PurchaseService.revision.removeListener(_refresh);
    _auth?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    if (!_visible) return const SizedBox.shrink();
    final nl = LocaleService.languageCode == 'nl';
    if (_offer.visible) return _promotionCard(nl);
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Material(
        color: const Color(0xFFFFF2CB),
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const PlusInformationScreen(),
              ),
            );
            if (mounted) _refresh();
          },
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.workspace_premium_rounded,
                  color: Color(0xFF876000),
                  size: 32,
                ),
                const SizedBox(height: 12),
                Text(
                  nl
                      ? 'Meer ruimte met PasKluis Plus'
                      : 'More room with PasKluis Plus',
                  style: const TextStyle(
                    color: Color(0xFF513900),
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  nl
                      ? 'Bewaar onbeperkt cadeaukaarten en deel je kaarten. Eén keer kopen, voor altijd Plus.'
                      : 'Store unlimited gift cards and share your cards. Buy once, enjoy Plus forever.',
                  style: const TextStyle(color: Color(0xFF513900), height: 1.4),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        nl ? 'Ontdek PasKluis Plus' : 'Discover PasKluis Plus',
                        style: const TextStyle(
                          color: Color(0xFF513900),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      color: Color(0xFF513900),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _promotionCard(bool nl) {
    final expired = _offer.state == 'expired';
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Card(
        color: const Color(0xFFFFF2CB),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                nl ? 'Gratis PasKluis Plus' : 'Free PasKluis Plus',
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF513900),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                expired
                    ? (nl
                          ? 'Je actiecode is verlopen. Neem contact op via Hulp & support.'
                          : 'Your offer code has expired. Contact Help & support.')
                    : _offer.resumable
                    ? (nl
                          ? 'Je plek is bewaard. Rond de activering af in de winkel en kom daarna terug naar PasKluis.'
                          : 'Your spot is saved. Finish activation in the store, then return to PasKluis.')
                    : (nl
                          ? 'De eerste 100 deelnemers krijgen blijvend gratis Plus. Geen PasKluis-account nodig.'
                          : 'The first 100 participants get free Plus forever. No PasKluis account needed.'),
                style: const TextStyle(color: Color(0xFF513900), height: 1.4),
              ),
              if (!expired) ...[
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _claiming ? null : _claim,
                  child: Text(
                    _claiming
                        ? (nl ? 'Even geduld…' : 'Please wait…')
                        : _offer.resumable
                        ? (nl ? 'Activering afronden' : 'Finish activation')
                        : (nl ? 'Claim gratis Plus' : 'Claim free Plus'),
                  ),
                ),
              ],
              if (_offer.hasClaim)
                TextButton(
                  onPressed: _restoring
                      ? null
                      : () async {
                          setState(() => _restoring = true);
                          try {
                            await _promotion.restore();
                          } catch (_) {
                            _message(
                              nl
                                  ? 'Herstellen lukte niet. Probeer het opnieuw.'
                                  : 'Restoring failed. Please try again.',
                            );
                          } finally {
                            if (mounted) {
                              setState(() => _restoring = false);
                              _refresh();
                            }
                          }
                        },
                  child: Text(
                    nl
                        ? 'Al ingewisseld? Herstel Plus'
                        : 'Already redeemed? Restore Plus',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
