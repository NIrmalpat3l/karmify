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
        transitionDuration: M.change,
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
    // The camera is dark whatever the theme is, so what's drawn on it is too.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent),
      child: Scaffold(
      backgroundColor: _night,
      body: LayoutBuilder(builder: (context, box) {
        final side = (box.maxWidth * .72).clamp(200.0, 340.0);
        final frame = Rect.fromCenter(center: Offset(box.maxWidth / 2, box.maxHeight * .44), width: side, height: side);
        return Stack(fit: StackFit.expand, children: [
          MobileScanner(
            controller: _camera,
            onDetect: _onDetect,
            placeholderBuilder: (_) => const ColoredBox(color: _night),
            errorBuilder: (_, __) => const ColoredBox(color: _night),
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
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
              child: Column(children: [
                Row(children: [
                  KIcon(Icons.close_rounded, 'Close', () => Navigator.pop(context), color: Colors.white),
                  const SizedBox(width: 4),
                  Expanded(child: Text('Scan to pay', style: display(22, color: Colors.white))),
                  ValueListenableBuilder<MobileScannerState>(
                    valueListenable: _camera,
                    builder: (_, state, __) {
                      final on = state.torchState == TorchState.on;
                      if (state.torchState == TorchState.unavailable || !state.isRunning) return const SizedBox(width: 48);
                      return KIcon(
                        on ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                        on ? 'Turn the light off' : 'Turn the light on',
                        _camera.toggleTorch,
                        color: on ? K.yellow : Colors.white,
                      );
                    },
                  ),
                ]),
                const Spacer(),
                ValueListenableBuilder<MobileScannerState>(
                  valueListenable: _camera,
                  builder: (_, state, __) => state.error != null
                      ? const SizedBox.shrink()
                      : Semantics(
                          liveRegion: true,
                          child: Text(
                            _notUpi ? 'That isn\'t a UPI payment QR. Try another one.' : 'Point at any UPI QR',
                            textAlign: TextAlign.center,
                            style: body(17, weight: FontWeight.w600, color: _notUpi ? K.pink : Colors.white),
                          ),
                        ),
                ),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Pressable(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 56),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(K.corner)),
                      child: Text('Enter UPI ID instead', style: body(18, weight: FontWeight.w600, color: K.ink)),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ]);
      }),
      ),
    );
  }
}

const _night = Color(0xFF0B101E);

class _NoCamera extends StatelessWidget {
  const _NoCamera({required this.denied, required this.onGoogle});
  final bool denied;
  final VoidCallback onGoogle;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.no_photography_outlined, size: 40, color: Colors.white),
            const SizedBox(height: 16),
            Text(denied ? 'Camera is off for Karmify' : 'The camera didn\'t start', textAlign: TextAlign.center, style: display(28, color: Colors.white)),
            const SizedBox(height: 8),
            Text(
              denied
                  ? 'Allow it in Android\'s app settings, or use Google\'s scanner, which doesn\'t need permission.'
                  : 'Another app may be using it. You can use Google\'s scanner instead.',
              textAlign: TextAlign.center,
              style: body(17, color: const Color(0xFFC5CEE2), height: 1.4),
            ),
            const SizedBox(height: 20),
            Pressable(
              onTap: onGoogle,
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                decoration: BoxDecoration(color: K.yellow, borderRadius: BorderRadius.circular(K.corner)),
                child: Text('Use Google\'s scanner', style: body(17, weight: FontWeight.w600, color: K.ink)),
              ),
            ),
          ]),
        ),
      );
}

/// Dims everything but the frame, with coupon-yellow corners and a sweeping line.
class _FramePainter extends CustomPainter {
  _FramePainter(this.frame, this.sweep);
  final Rect frame;
  final double? sweep;

  @override
  void paint(Canvas canvas, Size size) {
    final hole = RRect.fromRectAndRadius(frame, const Radius.circular(K.corner * 2));
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(hole)),
      Paint()..color = _night.withValues(alpha: .72),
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
        ..color = K.yellow,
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
          ..color = K.yellow,
      );
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.sweep != sweep || old.frame != frame;
}
