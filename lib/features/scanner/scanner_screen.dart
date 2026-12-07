import '../../data/services/barcode_image_service.dart';
import '../../shared/widgets/scanner_camera.dart';
import '../../shared/utils/card_barcode.dart';
import 'package:paskluis_v1/l10n/l10n.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

enum ScannerMode { auto, barcode, qr }

class ScannerResult {
  final String code;
  final String codeFormat;
  final String? barcodeSymbology;

  const ScannerResult({required this.code, required this.codeFormat, this.barcodeSymbology});
}

Future<ScannerMode?> showCodeTypeDialog(
  BuildContext context, {
  VoidCallback? onManualEntry,
}) {
  return showModalBottomSheet<ScannerMode>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
               Text(
                L10n.current.whatTypeOfCodeIsOnThe,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
               Text(L10n.current.automaticDetectionWorksForMostCards),
              const SizedBox(height: 16),
              _CodeTypeTile(
                icon: Icons.auto_awesome,
                title: L10n.current.detectAutomatically,
                subtitle: L10n.current.recommended,
                onTap: () => Navigator.pop(context, ScannerMode.auto),
              ),
              _CodeTypeTile(
                icon: Icons.view_week_outlined,
                title: L10n.current.barcode,
                onTap: () => Navigator.pop(context, ScannerMode.barcode),
              ),
              _CodeTypeTile(
                icon: Icons.qr_code,
                title: L10n.current.qrCode,
                onTap: () => Navigator.pop(context, ScannerMode.qr),
              ),
              if (onManualEntry != null)
                _CodeTypeTile(
                  icon: Icons.keyboard_outlined,
                  title: L10n.current.enterBarcodeManually,
                  onTap: () {
                    onManualEntry();
                    Navigator.pop(context);
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CodeTypeTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  const _CodeTypeTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: const Color(0xFFD51B46)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: subtitle == null ? null : Text(subtitle!),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      );
}

class ScannerScreen extends StatefulWidget {
  final ScannerMode mode;
  final bool showManualAfterDelay;
  final bool detailedResult;

  const ScannerScreen({
    super.key,
    required this.mode,
    this.showManualAfterDelay = false,
    this.detailedResult = false,
  });

  static const manualEntryResult = '__manual_entry__';

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen>
    with SingleTickerProviderStateMixin {
  late final MobileScannerController controller;

  static const barcodeFormats = [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.code93,
      BarcodeFormat.codabar,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.itf2of5,
      BarcodeFormat.itf14,
  ];

  late final AnimationController scanLineController;

  Timer? manualTimer;

  bool scanned = false;
  bool showManualButton = false;
  bool torchEnabled = false;
  bool usingFrontCamera = false;
  bool importingImage = false;

  @override
  void initState() {
    super.initState();

    controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: CameraFacing.back,
      torchEnabled: false,
      formats: switch (widget.mode) {
        ScannerMode.qr => const [BarcodeFormat.qrCode],
        ScannerMode.barcode => barcodeFormats,
        ScannerMode.auto => const [...barcodeFormats, BarcodeFormat.qrCode],
      },
    );

    scanLineController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    if (widget.showManualAfterDelay) {
      manualTimer = Timer(const Duration(seconds: 6), () {
        if (!mounted || scanned) return;
        setState(() => showManualButton = true);
      });
    } else {
      showManualButton = true;
    }
  }

  @override
  void dispose() {
    manualTimer?.cancel();
    scanLineController.dispose();
    controller.dispose();
    super.dispose();
  }

  void handleDetect(BarcodeCapture capture) {
    if (!mounted || scanned || importingImage) return;

    final barcode = capture.barcodes.where((b) => b.rawValue?.trim().isNotEmpty == true).firstOrNull;
    final value = barcode?.rawValue?.trim();

    if (value == null || value.isEmpty) return;

    finishWithCode(value, format: barcode?.format);
  }

  void finishWithCode(String code, {BarcodeFormat? format}) {
    if (!mounted || scanned) return;

    scanned = true;
    final codeFormat = format == BarcodeFormat.qrCode || widget.mode == ScannerMode.qr
        ? 'qr'
        : 'barcode';
    Navigator.pop(
      context,
      widget.detailedResult
          ? ScannerResult(
              code: code,
              codeFormat: codeFormat,
              barcodeSymbology: scannedBarcodeSymbology(format),
            )
          : code,
    );
  }

  Future<void> toggleTorch() async {
    await controller.toggleTorch();

    if (!mounted) return;

    setState(() {
      torchEnabled = !torchEnabled;
    });
  }

  Future<void> switchCamera() async {
    await controller.switchCamera();

    if (!mounted) return;

    setState(() {
      usingFrontCamera = !usingFrontCamera;
    });
  }

  Future<void> openManualEntry() async {
    if (scanned) return;

    final code = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const _ManualBarcodeDialog(),
    );

    if (code == null || code.trim().isEmpty) return;

    finishWithCode(code.trim());
  }

  Future<void> importScreenshot() async {
    if (scanned || importingImage) return;

    setState(() => importingImage = true);

    try {
      await controller.stop();
      final picker = ImagePicker();
      final image = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 100,
        requestFullMetadata: false,
      );
      if (!mounted) return;

      if (image == null) {
        if (mounted) setState(() => importingImage = false);
        return;
      }

      final result = await BarcodeImageService.analyze(image.path, formats: controller.formats);
      final barcode = result?.barcodes.where((b) => b.rawValue?.trim().isNotEmpty == true).firstOrNull;
      final value = barcode?.rawValue?.trim();

      if (value == null || value.isEmpty) {
        if (!mounted) return;

        setState(() => importingImage = false);

        ScaffoldMessenger.of(context).showSnackBar(
           SnackBar(
            content: Text(L10n.current.noBarcodeFoundInThisImage),
          ),
        );
        return;
      }

      finishWithCode(value, format: barcode?.format);
    } catch (_) {
      if (!mounted) return;

      setState(() => importingImage = false);

      ScaffoldMessenger.of(context).showSnackBar(
         SnackBar(content: Text(L10n.current.unableToReadImage)),
      );
    } finally {
      if (mounted) setState(() => importingImage = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    const frameWidth = 330.0;
    const frameHeight = 155.0;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          ScannerCamera(controller: controller, onDetect: handleDetect, paused: importingImage || scanned),
          const IgnorePointer(child: _ScannerOverlay(
            frameWidth: frameWidth,
            frameHeight: frameHeight,
          )),
          IgnorePointer(child: Center(
            child: SizedBox(
              width: frameWidth,
              height: frameHeight,
              child: Stack(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.9),
                        width: 2,
                      ),
                    ),
                  ),
                  const _Corner(
                    alignment: Alignment.topLeft,
                    top: true,
                    left: true,
                  ),
                  const _Corner(
                    alignment: Alignment.topRight,
                    top: true,
                    left: false,
                  ),
                  const _Corner(
                    alignment: Alignment.bottomLeft,
                    top: false,
                    left: true,
                  ),
                  const _Corner(
                    alignment: Alignment.bottomRight,
                    top: false,
                    left: false,
                  ),
                  AnimatedBuilder(
                    animation: scanLineController,
                    builder: (_, __) {
                      return Positioned(
                        top:
                            18 +
                            (scanLineController.value * (frameHeight - 36)),
                        left: 18,
                        right: 18,
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: const Color(0xFFD51B46),
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFD51B46)
                                    .withOpacity(0.65),
                                blurRadius: 14,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          )),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Row(
                children: [
                  _CircleIconButton(
                    icon: Icons.close,
                    onTap: () => Navigator.pop(context),
                  ),
                  const Spacer(),
                   Text(
                    L10n.current.scanBarcode,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Spacer(),
                  _CircleIconButton(
                    icon: torchEnabled
                        ? Icons.flash_on_rounded
                        : Icons.flash_off_rounded,
                    onTap: toggleTorch,
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: MediaQuery.paddingOf(context).bottom + 42,
            child: Column(
              children: [
                 Text(
                  L10n.current.pointYourCameraAtTheBarcodeOn,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    height: 1.25,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  L10n.current.keepTheBarcodeInsideTheFrame,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.72),
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 26),
                Row(
                  children: [
                    Expanded(
                      child: _BottomActionButton(
                        icon: Icons.keyboard_alt_outlined,
                        label: L10n.current.manual,
                        visible: showManualButton,
                        onTap: openManualEntry,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _BottomActionButton(
                        icon: importingImage
                            ? Icons.hourglass_top_rounded
                            : Icons.image_outlined,
                        label: importingImage ? L10n.current.reading : L10n.current.actionImport,
                        visible: true,
                        onTap: importingImage ? null : importScreenshot,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _SecondaryActionButton(
                  icon: Icons.cameraswitch_outlined,
                  label: usingFrontCamera
                      ? L10n.current.useRearCamera
                      : L10n.current.switchCamera,
                  onTap: switchCamera,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScannerOverlay extends StatelessWidget {
  final double frameWidth;
  final double frameHeight;

  const _ScannerOverlay({required this.frameWidth, required this.frameHeight});

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    return CustomPaint(
      painter: _ScannerOverlayPainter(
        frameWidth: frameWidth,
        frameHeight: frameHeight,
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _ScannerOverlayPainter extends CustomPainter {
  final double frameWidth;
  final double frameHeight;

  _ScannerOverlayPainter({required this.frameWidth, required this.frameHeight});

  @override
  void paint(Canvas canvas, Size size) {
    final overlayPaint = Paint()
      ..color = Colors.black.withOpacity(0.68)
      ..style = PaintingStyle.fill;

    final fullPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));

    final left = (size.width - frameWidth) / 2;
    final top = (size.height - frameHeight) / 2;

    final cutoutPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, frameWidth, frameHeight),
          const Radius.circular(24),
        ),
      );

    final overlayPath = Path.combine(
      PathOperation.difference,
      fullPath,
      cutoutPath,
    );

    canvas.drawPath(overlayPath, overlayPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Corner extends StatelessWidget {
  final Alignment alignment;
  final bool top;
  final bool left;

  const _Corner({
    required this.alignment,
    required this.top,
    required this.left,
  });

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    return Align(
      alignment: alignment,
      child: Container(
        width: 34,
        height: 34,
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          border: Border(
            top: top
                ? const BorderSide(color: Color(0xFFD51B46), width: 5)
                : BorderSide.none,
            bottom: !top
                ? const BorderSide(color: Color(0xFFD51B46), width: 5)
                : BorderSide.none,
            left: left
                ? const BorderSide(color: Color(0xFFD51B46), width: 5)
                : BorderSide.none,
            right: !left
                ? const BorderSide(color: Color(0xFFD51B46), width: 5)
                : BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _CircleIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    return Material(
      color: Colors.white.withOpacity(0.13),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 46,
          height: 46,
          child: Icon(icon, color: Colors.white, size: 24),
        ),
      ),
    );
  }
}

class _BottomActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool visible;
  final VoidCallback? onTap;

  const _BottomActionButton({
    required this.icon,
    required this.label,
    required this.visible,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 250),
      child: IgnorePointer(
        ignoring: !visible,
        child: SizedBox(
          height: 56,
          child: FilledButton.icon(
            onPressed: onTap,
            icon: Icon(icon),
            label: Text(label),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFFD51B46),
              disabledBackgroundColor: Colors.white.withOpacity(0.75),
              disabledForegroundColor: const Color(0xFFD51B46),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SecondaryActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SecondaryActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label),
      style: TextButton.styleFrom(
        foregroundColor: Colors.white.withOpacity(0.86),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _ManualBarcodeDialog extends StatefulWidget {
  const _ManualBarcodeDialog();

  @override
  State<_ManualBarcodeDialog> createState() => _ManualBarcodeDialogState();
}

class _ManualBarcodeDialogState extends State<_ManualBarcodeDialog> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    final value = controller.text.trim();
    if (value.isEmpty) return;
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    L10n.watch(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.keyboard_alt_outlined,
              color: Color(0xFFD51B46),
              size: 42,
            ),
            const SizedBox(height: 14),
             Text(
              L10n.current.enterBarcodeManually,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: Color(0xFF333333),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              L10n.current.enterTheNumberBelowTheBarcode,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: Colors.black.withOpacity(0.55),
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => submit(),
              decoration: InputDecoration(
                hintText: L10n.current.eG8712345678901,
                filled: true,
                fillColor: const Color(0xFFF4F4F6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 17,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child:  Text(
                      L10n.current.cancel,
                      style: TextStyle(
                        color: Colors.black54,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD51B46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    child:  Text(
                      L10n.current.actionContinue,
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
