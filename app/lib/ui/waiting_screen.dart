import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/money.dart';
import '../core/note_parser.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../platform/upi.dart';
import 'done_screen.dart';
import 'return_setup_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// What happened when the UPI app was opened for a payment.
typedef Handoff = ({bool opened, bool filled, PendingPayment payment});

/// Open while you pay in a UPI app, and what you see on coming back: one tap
/// says whether the payment went through. UPI apps don't report the result of
/// a payment to a person, so Karmify has to ask.
class WaitingScreen extends StatefulWidget {
  const WaitingScreen({super.key, required this.payment, this.opened = true, this.filled = false, this.back = false, this.retry});
  final PendingPayment payment;
  final bool opened;
  final bool filled;

  /// Already back from the UPI app, so ask straight away.
  final bool back;

  /// Starts the same payment again. Null when Karmify was closed meanwhile.
  final Future<Handoff> Function()? retry;

  static Route<void> route(PendingPayment p, {bool opened = true, bool filled = false, bool back = false, Future<Handoff> Function()? retry}) =>
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 250),
        pageBuilder: (_, __, ___) => WaitingScreen(payment: p, opened: opened, filled: filled, back: back, retry: retry),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      );

  @override
  State<WaitingScreen> createState() => _WaitingScreenState();
}

enum _Stage { paying, asking, failed }

class _WaitingScreenState extends State<WaitingScreen> with WidgetsBindingObserver {
  late PendingPayment _p = widget.payment;
  late bool _opened = widget.opened;
  late bool _filled = widget.filled;
  late _Stage _stage = widget.back ? _Stage.asking : _Stage.paying;
  bool _left = false; // gone to the UPI app
  bool _busy = false; // answering, so ignore a second tap
  bool _comesBack = true; // by itself; offer to turn it on when it doesn't
  Store? _store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The UPI app may already be in front by the time this screen is built.
    final now = WidgetsBinding.instance.lifecycleState;
    _left = now == AppLifecycleState.paused || now == AppLifecycleState.hidden;
    _checkReturn();
  }

  Future<void> _checkReturn() async {
    final a = await Upi.returnAccess();
    if (mounted) setState(() => _comesBack = a.ready);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = StoreScope.read(context);
    if (store == _store) return;
    _store?.removeListener(_onStore);
    _store = store..addListener(_onStore);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkReturn(); // maybe just turned on
    if (state == AppLifecycleState.paused) _left = true;
    if (state == AppLifecycleState.resumed && _left) {
      _left = false;
      if (_stage == _Stage.paying) setState(() => _stage = _Stage.asking);
    }
  }

  /// A shared receipt can settle this payment while the screen is open.
  void _onStore() {
    if (_busy || _stage == _Stage.failed) return;
    if (_store!.waiting.any((w) => w.startedAt == _p.startedAt)) return;
    _busy = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null) Navigator.of(context).removeRoute(route);
    });
  }

  @override
  void dispose() {
    _store?.removeListener(_onStore);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _wentThrough() async {
    if (_busy) return;
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    final t = await _store!.confirmPending(_p);
    if (!mounted) return;
    if (t == null) {
      nav.pop();
    } else {
      nav.pushReplacement(DoneScreen.route(t, label: 'Split saved'));
    }
  }

  Future<void> _failed() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _stage = _Stage.failed;
    });
    await _store!.dropPending(_p);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _retry() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final h = await widget.retry!();
      if (!mounted) return;
      setState(() {
        _p = h.payment;
        _opened = h.opened;
        _filled = h.filled;
        _stage = _Stage.paying;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final app = _p.via ?? 'your UPI app';
    final failed = _stage == _Stage.failed;
    final parsed = parseNote(_p.note, _p.amount);
    final owing = parsed.shares.where((s) => s.person != meKey).toList();
    final (title, hint) = switch (_stage) {
      _Stage.paying when !_opened => ('Couldn\'t open $app', 'Open it yourself and paste the UPI ID, which is copied. Then come back here.'),
      _Stage.paying when _filled => ('Waiting for your payment', 'Finish paying in $app, then come back here.'),
      _Stage.paying => ('Waiting for your payment', 'The UPI ID is copied. Paste it in $app, pay, then come back here.'),
      _Stage.asking => ('Did it go through?', 'Check what $app showed you. It\'s saved once you confirm.'),
      _Stage.failed => ('Payment didn\'t go through', 'Nothing was saved, and no one owes you for this.'),
    };

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
          child: Column(children: [
            Expanded(
              child: LayoutBuilder(
                builder: (_, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      _Orbit(spinning: _stage == _Stage.paying, failed: failed),
                      const SizedBox(height: 28),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: Column(key: ValueKey((_stage, _opened)), children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(title, textAlign: TextAlign.center, style: display(26, weight: FontWeight.w700)),
                          ),
                          const SizedBox(height: 8),
                          Text(hint, textAlign: TextAlign.center, style: body(14, color: K.muted, height: 1.45)),
                        ]),
                      ),
                      const SizedBox(height: 24),
                      Text(inr(_p.amount), style: display(48, color: failed ? K.muted : K.text)),
                      const SizedBox(height: 4),
                      Text('to ${_p.payee}', textAlign: TextAlign.center, style: body(15, weight: FontWeight.w600)),
                      if (!failed && owing.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        KCard(
                          radius: 18,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          child: Column(children: [
                            for (final s in owing)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Row(children: [
                                  Avatar(store.person(s.person), size: 28),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text('${store.person(s.person).name} will owe you',
                                        maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, color: K.muted)),
                                  ),
                                  Text(inr(s.paise), style: mono(13)),
                                ]),
                              ),
                          ]),
                        ),
                      ],
                      if (_stage == _Stage.asking && !_comesBack) ...[
                        const SizedBox(height: 16),
                        Pressable(
                          semanticLabel: 'Set up coming back automatically',
                          onTap: () => Navigator.push(context, ReturnSetupScreen.route()),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text('Want Karmify to come back by itself? Set it up',
                                textAlign: TextAlign.center, style: body(14, weight: FontWeight.w500, color: K.lime)),
                          ),
                        ),
                      ],
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (failed) ...[
              if (widget.retry != null) ...[
                Pill('Try again', style: PillStyle.lime, height: 58, expand: true, onTap: _retry),
                const SizedBox(height: 10),
              ],
              Pill('Close', style: PillStyle.ghost, height: 58, expand: true, onTap: () => Navigator.pop(context)),
            ] else ...[
              Pill('It went through', style: _stage == _Stage.asking ? PillStyle.lime : PillStyle.ghost, height: 58, expand: true, onTap: _wentThrough),
              const SizedBox(height: 10),
              Pill('It failed', style: PillStyle.ghost, height: 58, expand: true, onTap: _failed),
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text('Not sure yet, ask me on Home', style: body(14, color: K.muted)),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// A rupee coin with a lime arc circling it while you pay. The arc closes into
/// a full ring when you're back, and turns coral if the payment failed.
class _Orbit extends StatefulWidget {
  const _Orbit({required this.spinning, required this.failed});
  final bool spinning;
  final bool failed;
  @override
  State<_Orbit> createState() => _OrbitState();
}

class _OrbitState extends State<_Orbit> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  void _sync() {
    if (widget.spinning && !reduceMotion(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Orbit old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.failed ? K.coral : K.lime;
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.spinning ? 0.25 : 1),
        duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (_, sweep, child) => AnimatedBuilder(
          animation: _c,
          builder: (_, child) => CustomPaint(painter: _OrbitPainter(_c.value, sweep, color), child: child),
          child: child,
        ),
        child: SizedBox(
          width: 116,
          height: 116,
          child: Center(
            child: Container(
              width: 80,
              height: 80,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: K.surface, shape: BoxShape.circle),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: widget.failed
                    ? const Icon(Icons.close_rounded, key: ValueKey('failed'), size: 38, color: K.coral)
                    : const Icon(Icons.currency_rupee_rounded, key: ValueKey('rupee'), size: 34, color: K.lime),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.turn, this.sweep, this.color);
  final double turn;
  final double sweep;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(4);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, ring..color = K.line2);
    canvas.drawArc(rect, (turn - 0.25) * math.pi * 2, sweep * math.pi * 2, false, ring..color = color);
  }

  @override
  bool shouldRepaint(_OrbitPainter old) => old.turn != turn || old.sweep != sweep || old.color != color;
}
