import 'package:flutter/material.dart';
import '../../data/services/locale_service.dart';
import '../../data/services/store_review_service.dart';

class StoreReviewTile extends StatefulWidget {
  const StoreReviewTile({super.key, this.service});
  final StoreReviewService? service;
  @override
  State<StoreReviewTile> createState() => _StoreReviewTileState();
}

class _StoreReviewTileState extends State<StoreReviewTile> {
  bool _busy = false;
  late final _service = widget.service ?? StoreReviewService.instance;

  @override
  Widget build(BuildContext context) {
    if (!_service.supported) return const SizedBox.shrink();
    final nl = LocaleService.languageCode == 'nl';
    return Card(
      color: Colors.white,
      elevation: 0,
      child: ListTile(
        leading: const Icon(Icons.rate_review_outlined),
        title: Text(nl ? 'Beoordeel PasKluis' : 'Rate PasKluis'),
        subtitle: Text(
          nl
              ? 'Deel je mening in de App Store of Google Play'
              : 'Share your feedback on the App Store or Google Play',
        ),
        trailing: const Icon(Icons.open_in_new),
        enabled: !_busy,
        onTap: () async {
          setState(() => _busy = true);
          final opened = await _service.openStoreListing();
          if (!mounted || !context.mounted) return;
          setState(() => _busy = false);
          if (!opened) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  nl
                      ? 'De winkel kon niet worden geopend. Probeer het later opnieuw.'
                      : 'Could not open the store. Please try again later.',
                ),
              ),
            );
          }
        },
      ),
    );
  }
}
