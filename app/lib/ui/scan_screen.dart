import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../platform/scanner.dart';
import '../platform/upi.dart';
import 'theme.dart';
import 'widgets.dart';

/// Karmify's own QR scanner. Returns the text of the first UPI QR it sees, or
/// null when you leave to type the details instead.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  static Future<String?> open(BuildContext context) => Navigator.of(context).push<String>(PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 250),
        pageBuilder: (_, __, ___) => const ScanScreen(),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      ));

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with SingleTickerProviderStateMixin {
  final _camera = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  late final _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));
  bool _done = false;
  bool _notUpi = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _sweep.stop();
    } else if (!_sweep.isAnimating) {
      _sweep.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    _camera.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture found) {
    if (_done || !mounted) return;
    for (final b in found.barcodes) {
      final raw = b.rawValue;
      if (raw != null && parseUpiQr(raw) != null) {
        _done = true;
        HapticFeedback.mediumImpact();
        Navigator.of(context).pop(raw);
        return;
      }
    }
    if (!_notUpi && found.barcodes.isNotEmpty) setState(() => _notUpi = true);
  }

  /// Google's scanner needs no camera permission, so scanning still works for
  /// anyone who says no to it.
  Future<void> _useGoogle() async {
    final nav = Navigator.of(context);
    try {
      final raw = await Scanner.scan();
      if (raw == null || !mounted) return;
      if (parseUpiQr(raw) == null) {
        toast(context, 'That isn\'t a UPI payment QR');
      } else {
        nav.pop(raw);
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      toast(context, e.code == 'DOWNLOADING' ? 'Getting the scanner ready. Try again in a few seconds.' : 'Scanner unavailable. Enter the UPI ID instead.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: K.bg,
      body: LayoutBuilder(builder: (context, box) {
        final side = (box.maxWidth * .72).clamp(200.0, 340.0);
        final frame = Rect.fromCenter(center: Offset(box.maxWidth / 2, box.maxHeight * .44), width: side, height: side);
        return Stack(fit: StackFit.expand, children: [
          MobileScanner(
            controller: _camera,
            onDetect: _onDetect,
            placeholderBuilder: (_) => const ColoredBox(color: K.bg),
            errorBuilder: (_, __) => const ColoredBox(color: K.bg),
          ),
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _camera,
            builder: (_, state, __) => state.error != null
                ? _NoCamera(
                    denied: state.error!.errorCode == MobileScannerErrorCode.permissionDenied,
                    onGoogle: _useGoogle,
                  )
                : IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _sweep,
                      builder: (_, __) => CustomPaint(
                        size: Size.infinite,
                        painter: _FramePainter(frame, reduceMotion(context) ? null : Curves.easeInOut.transform(_sweep.value)),
                      ),
                    ),
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(children: [
                Row(children: [
                  _RoundButton(icon: Icons.close_rounded, label: 'Close', onTap: () => Navigator.pop(context)),
                  Expanded(child: Center(child: Text('Scan to pay', style: display(20, weight: FontWeight.w700)))),
                  ValueListenableBuilder<MobileScannerState>(
                    valueListenable: _camera,
                    builder: (_, state, __) {
                      final on = state.torchState == TorchState.on;
                      if (state.torchState == TorchState.unavailable || !state.isRunning) return const SizedBox(width: 44);
                      return _RoundButton(
                        icon: on ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                        label: on ? 'Turn the light off' : 'Turn the light on',
                        on: on,
                        onTap: _camera.toggleTorch,
                      );
                    },
                  ),
                ]),
                const Spacer(),
                ValueListenableBuilder<MobileScannerState>(
                  valueListenable: _camera,
                  builder: (_, state, __) => state.error != null
                      ? const SizedBox.shrink()
                      : Text(
                          _notUpi ? 'That isn\'t a UPI payment QR. Try another one.' : 'Point at any UPI QR',
                          textAlign: TextAlign.center,
                          style: body(14, weight: FontWeight.w500, color: _notUpi ? K.coral : K.text),
                        ),
                ),
                const SizedBox(height: 16),
                Pill('Enter UPI ID instead', style: PillStyle.light, height: 52, expand: true, onTap: () => Navigator.pop(context)),
              ]),
            ),
          ),
        ]);
      }),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, this.on = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool on;
  @override
  Widget build(BuildContext context) => Pressable(
        semanticLabel: label,
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: on ? K.lime : K.surface, shape: BoxShape.circle, border: Border.all(color: on ? K.lime : K.line)),
          child: Icon(icon, size: 20, color: on ? K.bg : K.text),
        ),
      );
}

class _NoCamera extends StatelessWidget {
  const _NoCamera({required this.denied, required this.onGoogle});
  final bool denied;
  final VoidCallback onGoogle;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.no_photography_outlined, size: 40, color: K.lime),
            const SizedBox(height: 16),
            Text(denied ? 'Camera is off for Karmify' : 'The camera didn\'t start',
                textAlign: TextAlign.center, style: display(24, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
              denied
                  ? 'Allow it in Android\'s app settings, or use Google\'s scanner, which doesn\'t need permission.'
                  : 'Another app may be using it. You can use Google\'s scanner instead.',
              textAlign: TextAlign.center,
              style: body(14, color: K.muted, height: 1.45),
            ),
            const SizedBox(height: 20),
            Pill('Use Google\'s scanner', style: PillStyle.lime, height: 48, onTap: onGoogle),
          ]),
        ),
      );
}

/// Dims everything but the frame, with lime corners and a sweeping line.
class _FramePainter extends CustomPainter {
  _FramePainter(this.frame, this.sweep);
  final Rect frame;
  final double? sweep;

  @override
  void paint(Canvas canvas, Size size) {
    final hole = RRect.fromRectAndRadius(frame, const Radius.circular(28));
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(hole)),
      Paint()..color = K.bg.withValues(alpha: .78),
    );

    // The rounded outline, shown only near the corners.
    final corner = frame.width * .2;
    canvas.save();
    canvas.clipPath(Path()
      ..addRect(Rect.fromLTWH(frame.left - 4, frame.top - 4, corner, corner))
      ..addRect(Rect.fromLTWH(frame.right + 4 - corner, frame.top - 4, corner, corner))
      ..addRect(Rect.fromLTWH(frame.left - 4, frame.bottom + 4 - corner, corner, corner))
      ..addRect(Rect.fromLTWH(frame.right + 4 - corner, frame.bottom + 4 - corner, corner, corner)));
    canvas.drawRRect(
      hole,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = K.lime,
    );
    canvas.restore();

    if (sweep case final s?) {
      final y = frame.top + 24 + (frame.height - 48) * s;
      canvas.drawLine(
        Offset(frame.left + 24, y),
        Offset(frame.right - 24, y),
        Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = K.lime,
      );
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.sweep != sweep || old.frame != frame;
}
