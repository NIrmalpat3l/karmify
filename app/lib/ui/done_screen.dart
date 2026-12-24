import 'package:flutter/material.dart';

import '../core/money.dart';
import '../core/note_parser.dart';
import '../data/models.dart';
import 'theme.dart';
import 'widgets.dart';

/// Shown after a split is saved: who now owes you what.
class DoneScreen extends StatefulWidget {
  const DoneScreen({super.key, required this.txn, required this.label});
  final Txn txn;
  final String label;

  static Route<void> route(Txn t, {required String label}) => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => DoneScreen(txn: t, label: label),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      );

  @override
  State<DoneScreen> createState() => _DoneScreenState();
}

class _DoneScreenState extends State<DoneScreen> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.value = 1;
    } else if (_c.value == 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final t = widget.txn;
    final parsed = parseNote(t.note ?? '', t.amount);
    final owing = parsed.shares.where((s) => s.person != meKey).toList();
    final match = [
      if (t.source == 'sms') 'Matched ${t.bank ?? 'bank'} SMS${t.account != null ? ' ••${t.account}' : ''}',
      if (t.reference != null) 'UPI ref ${t.reference}',
      if (t.source == 'manual') 'Recorded by you',
    ].join('\n');

    final pop = CurvedAnimation(parent: _c, curve: const Interval(0, .55, curve: Cubic(.3, 1.6, .5, 1)));
    final draw = CurvedAnimation(parent: _c, curve: const Interval(.3, .85, curve: Curves.easeOutCubic));

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 72, 24, 16),
          child: Column(children: [
            AnimatedBuilder(
              animation: _c,
              builder: (_, __) => Transform.scale(
                scale: 0.4 + 0.6 * pop.value,
                child: Opacity(
                  opacity: pop.value.clamp(0, 1),
                  child: Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      color: K.lime,
                      shape: BoxShape.circle,
                      boxShadow: const [BoxShadow(color: Color(0xFF1F2A0B), spreadRadius: 12)],
                    ),
                    child: CustomPaint(painter: _CheckPainter(draw.value)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Rise(delay: stagger(4), child: Text(widget.label, style: body(14, color: K.muted))),
            Rise(delay: stagger(5), child: Text(inr(t.amount), style: display(52))),
            const SizedBox(height: 4),
            Rise(delay: stagger(6), child: Text(parsed.description, textAlign: TextAlign.center, style: body(15, weight: FontWeight.w600))),
            const SizedBox(height: 28),
            Expanded(
              child: ListView(children: [
                for (final (i, s) in owing.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Rise(
                      delay: stagger(i, baseMs: 350, stepMs: 80),
                      child: KCard(
                        radius: 18,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(children: [
                          Avatar(store.person(s.person), size: 32),
                          const SizedBox(width: 12),
                          Expanded(child: Text('${store.person(s.person).name} now owes you', style: body(15))),
                          Text('+${inr(s.paise)}', style: mono(14, color: K.lime)),
                        ]),
                      ),
                    ),
                  ),
                if (match.isNotEmpty)
                  Rise(
                    delay: const Duration(milliseconds: 600),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(match, textAlign: TextAlign.center, style: mono(12, weight: FontWeight.w400, color: K.muted).copyWith(height: 1.6)),
                    ),
                  ),
              ]),
            ),
            Pill('Done', onTap: () => Navigator.pop(context), style: PillStyle.ghost, height: 58, expand: true),
          ]),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final s = size.width / 24;
    final path = Path()
      ..moveTo(7.5 * s, 12.5 * s)
      ..lineTo(10.75 * s, 15.75 * s)
      ..lineTo(17 * s, 8.75 * s);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..color = K.bg
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * s * 0.75
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.t != t;
}
