import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../invite.dart';
import 'strings.dart';
import 'theme.dart';

/// Reads the QR code on a friend's phone. Returns the code of the room, or of
/// the [friend].
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, this.friend = false});
  final bool friend;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _camera = MobileScannerController(formats: [BarcodeFormat.qrCode]);
  bool _done = false, _other = false;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  void _read(BarcodeCapture capture) {
    if (_done || !mounted) return;
    for (final code in capture.barcodes) {
      final text = code.rawValue ?? '';
      final found = widget.friend ? friendFromText(text) : codeFromQr(text);
      if (found == null) continue;
      _done = true;
      HapticFeedback.mediumImpact();
      Navigator.pop(context, found);
      return;
    }
    if (!_other && capture.barcodes.isNotEmpty) setState(() => _other = true);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.scanQr)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.base),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: MobileScanner(
                    controller: _camera,
                    onDetect: _read,
                    errorBuilder: (context, _) => ColoredBox(
                      color: context.colors.surfaceContainer,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(AppTokens.lg),
                          child: Text(
                            s.cameraRefused,
                            textAlign: TextAlign.center,
                            style: context.text.bodyLarge,
                          ),
                        ),
                      ),
                    ),
                    placeholderBuilder: (context) =>
                        ColoredBox(color: context.colors.surfaceContainer),
                    overlayBuilder: (context, box) => Center(
                      child: Container(
                        width: box.biggest.shortestSide * 0.7,
                        height: box.biggest.shortestSide * 0.7,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            // Bright, to show on what the camera sees.
                            color: context.tokens.leaf,
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppTokens.lg),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _other
                      ? (widget.friend ? s.scanFriend : s.scanOther)
                      : s.scanHint,
                  textAlign: TextAlign.center,
                  style: context.text.bodyLarge!.copyWith(
                    color: _other
                        ? context.colors.error
                        : context.colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
