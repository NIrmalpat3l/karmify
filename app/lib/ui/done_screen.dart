import 'package:flutter/material.dart';

import '../core/money.dart';
import '../core/note_parser.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'theme.dart';
import 'widgets.dart';

/// Shown after a split is saved: who now owes you what. If it was saved from
/// your UPI PIN alone, this is also where you can say it failed.
class DoneScreen extends StatefulWidget {
  const DoneScreen({super.key, required this.txn, required this.label, this.retry});
  final Txn txn;
  final String label;

  /// Where "It failed" leads, to try the payment again. Home when null.
  final Route<void> Function()? retry;

  static Route<void> route(Txn t, {required String label, Route<void> Function()? retry}) => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => DoneScreen(txn: t, label: label, retry: retry),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      );

  @override
  State<DoneScreen> createState() => _DoneScreenState();
}

class _DoneScreenState extends State<DoneScreen> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  late Store _store;
  bool _failed = false;
  bool _found = false;

  /// As it is now: its receipt or the app may still confirm it.
  Txn get _txn => _store.txns.where((t) => t.id == widget.txn.id).firstOrNull ?? widget.txn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = StoreScope.of(context);
    final there = _store.txns.any((t) => t.id == widget.txn.id);
    if (_found && !there && !_failed) {
      // Removed, because its receipt says it failed.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final route = mounted ? ModalRoute.of(context) : null;
        if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
      });
    }
    _found = there;
    if (reduceMotion(context)) {
      _c.value = 1;
    } else if (_c.value == 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    // You saw it and left it as it is.
    if (_found && !_failed) _store.seen(widget.txn);
    _c.dispose();
    super.dispose();
  }

  Future<void> _itFailed() async {
    if (_failed) return;
    setState(() => _failed = true);
    toast(context, 'Removed. No one owes you for it.');
    final nav = Navigator.of(context);
    await _store.deleteTxn(widget.txn);
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (widget.retry case final again?) {
      nav.pushReplacement(again());
    } else {
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final t = _txn;
    final parsed = parseNote(t.note ?? '', t.amount);
    final owing = parsed.shares.where((s) => s.person != meKey).toList();
    final match = [
      if (store.account(t.accountId) != null) 'From ${store.account(t.accountId)!.label}',
      if (t.reference != null) 'UPI ref ${t.reference}',
      if (t.source == 'manual') 'Recorded by you',
    ].join('\n');

    final pop = CurvedAnimation(parent: _c, curve: const Interval(0, .55, curve: Cubic(.3, 1.6, .5, 1)));
    final draw = CurvedAnimation(parent: _c, curve: const Interval(.3, .85, curve: Curves.easeOutCubic));

    // Not a success the app reported: say so, and don't celebrate it.
    final sure = !t.byPin;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(children: [
            Expanded(
              child: ListView(padding: const EdgeInsets.only(top: 72, bottom: 16), children: [
                Center(
                  child: AnimatedBuilder(
                    animation: _c,
                    builder: (_, __) => Transform.scale(
                      scale: 0.4 + 0.6 * pop.value,
                      child: Opacity(
                        opacity: pop.value.clamp(0, 1),
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            color: sure ? K.lime : K.surface,
                            shape: BoxShape.circle,
                            border: sure ? null : Border.all(color: K.lime, width: 3),
                            boxShadow: sure ? const [BoxShadow(color: Color(0xFF1F2A0B), spreadRadius: 12)] : null,
                          ),
                          child: CustomPaint(size: const Size.square(96), painter: _CheckPainter(draw.value, sure ? K.bg : K.lime)),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Rise(delay: stagger(4), child: Text(sure ? widget.label : 'Saved, not confirmed', textAlign: TextAlign.center, style: body(14, color: K.muted))),
                Rise(delay: stagger(5), child: Text(inr(t.amount), textAlign: TextAlign.center, style: display(52))),
                const SizedBox(height: 4),
                Rise(delay: stagger(6), child: Text(paymentTitle(t).about ?? 'to ${t.party}', textAlign: TextAlign.center, style: body(15, weight: FontWeight.w600))),
                if (!sure) ...[
                  const SizedBox(height: 12),
                  Rise(
                    delay: stagger(7),
                    child: Text('You entered your UPI PIN, but ${t.via ?? 'the app'} didn\'t tell Karmify how it went. If it failed, say so here.',
                        textAlign: TextAlign.center, style: body(13, color: K.muted, height: 1.45)),
                  ),
                ],
                const SizedBox(height: 28),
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
            if (!sure) ...[
              Pill('It failed', onTap: _itFailed, style: PillStyle.ghost, height: 58, expand: true),
              const SizedBox(height: 10),
            ],
            Pill('Done', onTap: () => Navigator.pop(context), style: sure ? PillStyle.ghost : PillStyle.lime, height: 58, expand: true),
          ]),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.t, this.color);
  final double t;
  final Color color;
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
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 * s * 0.75
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.t != t;
}
