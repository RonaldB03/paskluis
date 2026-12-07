import 'package:flutter/material.dart';
import 'package:paskluis_v1/l10n/l10n.dart';

import '../../data/services/shared_import_service.dart';
import '../gift_cards/add_gift_card_screen.dart';
import '../premium/premium_gate.dart';

Future<bool> addSharedGiftCard(
  BuildContext context, {
  required String id,
  required String name,
  required SharedImportCode code,
}) async {
  if (!await PremiumGate.canAddGiftCard(context) || !context.mounted) {
    return false;
  }
  final saved = await Navigator.push<Map<String, String>>(
    context,
    MaterialPageRoute(
      builder: (_) => AddGiftCardScreen(
        initialId: SharedImportService.cardId(id),
        initialName: name,
        initialCode: code.value,
        initialCodeFormat: code.isQr ? 'qr' : 'barcode',
        initialBarcodeSymbology: code.isQr ? null : code.format,
      ),
    ),
  );
  return saved?['persisted'] == 'true';
}

class SharedImportScreen extends StatefulWidget {
  const SharedImportScreen({super.key, required this.draft});

  final SharedImportDraft draft;

  @override
  State<SharedImportScreen> createState() => _SharedImportScreenState();
}

class _SharedImportScreenState extends State<SharedImportScreen> {
  static const _red = Color(0xFFD51B46);
  late final _name = TextEditingController(text: widget.draft.name);
  late final _date = TextEditingController(text: widget.draft.date);
  late final _hasQr = widget.draft.codes.any((code) => code.isQr);
  late final _codes = widget.draft.codes
      .where((code) => code.isQr == _hasQr)
      .toList();
  late final _selected = {
    if (_hasQr)
      for (var index = 0; index < _codes.length; index++) index
    else if (_codes.isNotEmpty)
      0,
  };
  bool _gift = false;
  bool _saving = false;
  bool _saved = false;

  @override
  void dispose() {
    _name.dispose();
    _date.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _selected.isEmpty) return;
    final name = _name.text.trim();
    final codes = [
      for (var index = 0; index < _codes.length; index++)
        if (_selected.contains(index)) _codes[index],
    ];
    setState(() => _saving = true);
    try {
      if (_gift) {
        final saved = await addSharedGiftCard(
          context,
          id: widget.draft.id,
          name: name,
          code: codes.single,
        );
        if (!saved) return;
      } else {
        await SharedImportService.save(
          id: widget.draft.id,
          name: name.isEmpty
              ? (_hasQr ? L10n.current.qrCode : L10n.current.cardTypeLoyalty)
              : name,
          date: _date.text,
          codes: codes,
        );
      }
      if (mounted) setState(() => _saved = true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L10n.current.sharedImportSaveFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    final strings = L10n.current;
    final count = _selected.length;
    final empty = _codes.isEmpty;
    final name = _name.text.trim();
    final labels = _hasQr && _codes.length > 1
        ? strings.sharedImportQrFound(_codes.length)
        : _hasQr
        ? strings.sharedImportOneQrFound
        : strings.sharedImportBarcodeFound;
    final button = _saved || empty
        ? strings.done
        : _gift
        ? strings.next
        : !_hasQr
        ? strings.save
        : count == 0
        ? strings.sharedImportSelectTickets
        : count == 1
        ? strings.sharedImportSaveTicket
        : strings.sharedImportSaveTickets(count);

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: Text(strings.sharedImportTitle),
          leading: BackButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
          ),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Image.asset('assets/tutorial/paskluis.png', height: 54),
                  const SizedBox(height: 18),
                  if (_saved) ...[
                    Text(
                      !_hasQr
                          ? strings.sharedImportCardSaved
                          : count == 1
                          ? strings.sharedImportTicketSaved
                          : strings.sharedImportQrSetSaved,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    if (name.isNotEmpty)
                      Text(name, textAlign: TextAlign.center),
                    Text(
                      strings.sharedImportOffline,
                      textAlign: TextAlign.center,
                    ),
                  ] else ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.description_outlined),
                      title: Text(
                        widget.draft.fileName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (widget.draft.incomplete && !empty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(strings.sharedImportIncomplete),
                      ),
                    if (empty)
                      Text(
                        widget.draft.readFailed
                            ? strings.sharedImportReadFailed
                            : strings.sharedImportNoCodes,
                      )
                    else ...[
                      TextField(
                        controller: _name,
                        enabled: !_saving,
                        maxLength: 80,
                        decoration: InputDecoration(
                          labelText: _hasQr && count > 1
                              ? strings.sharedImportQrSetName
                              : strings.sharedImportName,
                          counterText: '',
                          border: const OutlineInputBorder(),
                        ),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 12),
                      if (_hasQr)
                        TextField(
                          controller: _date,
                          enabled: !_saving,
                          maxLength: 50,
                          decoration: InputDecoration(
                            labelText: strings.sharedImportDate,
                            counterText: '',
                            border: const OutlineInputBorder(),
                          ),
                        )
                      else
                        DropdownButtonFormField<bool>(
                          initialValue: _gift,
                          items: [
                            DropdownMenuItem(
                              value: false,
                              child: Text(strings.cardTypeLoyalty),
                            ),
                            DropdownMenuItem(
                              value: true,
                              child: Text(strings.cardTypeGift),
                            ),
                          ],
                          onChanged: _saving
                              ? null
                              : (gift) => setState(() => _gift = gift == true),
                        ),
                      const SizedBox(height: 20),
                      Text(labels, style: Theme.of(context).textTheme.titleMedium),
                      for (var index = 0; index < _codes.length; index++)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          secondary: Icon(
                            _hasQr ? Icons.qr_code_rounded : Icons.barcode_reader,
                            color: _red,
                          ),
                          title: Text(
                            _hasQr
                                ? strings.sharedImportTicket(index + 1)
                                : _codes[index].value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: _codes[index].seat.isNotEmpty
                              ? Text(_codes[index].seat)
                              : _codes[index].page > 0
                              ? Text(strings.sharedImportPage(_codes[index].page))
                              : null,
                          value: _selected.contains(index),
                          onChanged: _saving
                              ? null
                              : (selected) => setState(() {
                                  if (!_hasQr) _selected.clear();
                                  if (selected == true) {
                                    _selected.add(index);
                                  } else {
                                    _selected.remove(index);
                                  }
                                }),
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: _red,
              foregroundColor: Colors.white,
            ),
            onPressed: _saving
                ? null
                : _saved || empty
                ? () => Navigator.pop(context)
                : count == 0
                ? null
                : _save,
            child: _saving
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(button),
          ),
        ),
      ),
    );
  }
}
