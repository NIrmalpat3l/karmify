import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/money.dart';
import '../core/note_parser.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../platform/upi.dart';
import 'done_screen.dart';
import 'return_setup_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Starts [p] in the UPI app. [inside] skips the link the app just declined.
typedef Launch = Future<Handoff> Function(PendingPayment p, {bool inside});

/// Opens the UPI app, stays behind it while you pay, and is what you see on
/// coming back: one tap says whether the payment went through. UPI apps don't
/// report the result of a payment to a person, so Karmify has to ask.
class WaitingScreen extends StatefulWidget {
  const WaitingScreen({super.key, required this.payment, this.launch, this.fills = true});
  final PendingPayment payment;

  /// Null when Karmify was closed while you paid: then it only asks.
  final Launch? launch;

  /// Whether the app is expected to open with the payment filled in.
  final bool fills;

  static Route<void> route(PendingPayment p, {Launch? launch, bool fills = true}) => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, __, ___) => WaitingScreen(payment: p, launch: launch, fills: fills),
        transitionsBuilder: (_, a, __, child) {
          final t = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: t,
            child: SlideTransition(position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(t), child: child),
          );
        },
      );

  @override
  State<WaitingScreen> createState() => _WaitingScreenState();
}

enum _Stage { opening, paying, asking, failed, declined }

class _WaitingScreenState extends State<WaitingScreen> with WidgetsBindingObserver {
  /// Long enough to read "Opening GPay" and for this screen to finish arriving
  /// before the payment app slides in.
  static const _beforeOpening = Duration(milliseconds: 800);

  /// Lets the phone's own app-switching animation finish first.
  static const _afterReturning = Duration(milliseconds: 450);

  late PendingPayment _p = widget.payment;
  late _Stage _stage = widget.launch == null ? _Stage.asking : _Stage.opening;
  bool _opened = true;
  bool _filled = true;
  bool _away = false; // in the UPI app now
  bool _wasAway = false;
  bool _launching = false; // waiting for the UPI app's own reply
  bool _started = true; // false when you left before the app opened
  bool _byLink = false; // the last try was a link, which some apps refuse
  bool _inside = false; // a link was refused, so stay with paying inside
  bool _busy = false; // answering, so ignore a second tap
  bool _comesBack = true; // by itself; offer to turn it on when it doesn't
  Store? _store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkReturn();
    if (widget.launch != null) _launch();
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
    if (state == AppLifecycleState.paused) {
      _away = _wasAway = true;
      // Nothing is drawn while hidden, so on return it only has to fade in.
      if (!_launching) _ask();
    }
    if (state != AppLifecycleState.resumed) return;
    _checkReturn(); // maybe just turned on
    if (!_away) return;
    _away = false;
    Future.delayed(_afterReturning, () {
      if (!mounted || _away || _launching) return;
      _ask();
      if (_stage == _Stage.asking) HapticFeedback.lightImpact();
    });
  }

  void _ask() {
    if (_stage != _Stage.paying && _stage != _Stage.opening) return;
    setState(() => _stage = _Stage.asking);
  }

  /// On top and not on its way out. A closing screen stays mounted for a
  /// moment, and must not open an app or replace the screen below it.
  bool get _showing => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  Future<void> _launch({bool inside = false}) async {
    if (_launching) return;
    _inside = _inside || inside;
    setState(() {
      _launching = true;
      _started = true;
      _stage = _Stage.opening;
      _p = _p.again();
    });
    await Future.delayed(_beforeOpening);
    if (!_showing) return;
    // Left meanwhile: don't open a payment over whatever they went to.
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) {
      setState(() {
        _launching = _started = false;
        _stage = _Stage.failed;
      });
      return;
    }
    _wasAway = false;
    // Changes as the app slides in. Later would be too late: this is the last
    // thing drawn, and so the first thing you see on coming back.
    setState(() {
      _opened = true;
      _filled = widget.fills;
      _stage = _Stage.paying;
    });
    final h = await widget.launch!(_p, inside: _inside);
    if (!mounted) return;
    if (h.status case UpiStatus.success || UpiStatus.failure || UpiStatus.cancelled) {
      await Future.delayed(_afterReturning);
      if (!mounted) return;
    }
    if (h.txn case final t? when _showing) {
      Navigator.of(context).pushReplacement(DoneScreen.route(t, label: 'Paid with ${_p.via}'));
      return;
    }
    if (h.status == UpiStatus.success) {
      // Saved, but something else is on top, or it was answered already.
      _launching = false;
      _onStore();
      return;
    }
    setState(() {
      _launching = false;
      _byLink = h.status != null;
      _opened = h.opened;
      _filled = h.filled;
      _stage = switch (h.status) {
        UpiStatus.failure => _Stage.declined,
        UpiStatus.cancelled => _Stage.failed,
        _ => _Stage.paying,
      };
    });
    // It replied without a clear answer after you had left Karmify.
    if (_wasAway) _ask();
  }

  /// A shared receipt can settle this payment while the screen is open.
  void _onStore() {
    if (_busy || _launching || _stage == _Stage.failed || _stage == _Stage.declined) return;
    if (_store!.isWaiting(_p)) return;
    _busy = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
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
    if (!_showing) return;
    if (t == null) {
      nav.pop();
    } else {
      nav.pushReplacement(DoneScreen.route(t, label: 'Split saved'));
    }
  }

  Future<void> _failed() async {
    if (_busy) return;
    setState(() {
      _busy = _started = true;
      _stage = _Stage.failed;
    });
    await _store!.dropPending(_p);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final app = _p.via ?? 'your UPI app';
    final failed = _stage == _Stage.failed || _stage == _Stage.declined;
    final opening = _stage == _Stage.opening;
    final parsed = parseNote(_p.note, _p.amount);
    final owing = parsed.shares.where((s) => s.person != meKey).toList();
    final (title, hint) = switch (_stage) {
      _Stage.opening => ('Opening $app', 'Karmify stays open behind it and keeps your split ready.'),
      _Stage.paying when !_opened => ('Couldn\'t open $app', 'Open it yourself and paste the UPI ID, which is copied. Then come back here.'),
      _Stage.paying when _filled => ('Waiting for your payment', 'Finish paying in $app, then come back here.'),
      _Stage.paying => ('Waiting for your payment', 'Scan the QR again in $app, or paste the UPI ID, which is copied.'),
      _Stage.asking => ('Did it go through?', 'Check what $app showed you. It\'s saved once you confirm.'),
      _Stage.failed when !_started => ('Payment not started', 'You left before $app opened, so nothing was paid or saved.'),
      _Stage.failed => ('Payment didn\'t go through', 'Nothing was saved, and no one owes you for this.'),
      _Stage.declined => (
          '$app declined it',
          'Nothing was saved. If money left your account, it comes back on its own, usually within 30 minutes. '
              'Some small shops can only be paid from inside the app.',
        ),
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
                      _Orbit(spinning: opening || _stage == _Stage.paying, failed: failed),
                      const SizedBox(height: 28),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        switchInCurve: const Interval(0.35, 1, curve: Curves.easeOut),
                        switchOutCurve: const Interval(0.35, 1, curve: Curves.easeIn),
                        child: Column(key: ValueKey(title), children: [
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
              if (widget.launch != null) ...[
                Pill(_stage == _Stage.declined ? 'Pay inside $app' : 'Try again',
                    style: PillStyle.lime, height: 58, expand: true, onTap: () => _launch(inside: _stage == _Stage.declined)),
                const SizedBox(height: 10),
                // Apps often don't say they refused the link, so offer both.
                if (_stage == _Stage.failed && _started && _byLink) ...[
                  Pill('Pay inside $app', style: PillStyle.ghost, height: 58, expand: true, onTap: () => _launch(inside: true)),
                  const SizedBox(height: 10),
                ],
              ],
              Pill('Close', style: PillStyle.ghost, height: 58, expand: true, onTap: () => Navigator.pop(context)),
            ] else
              // Nothing to answer until the payment app has opened; the space is
              // kept so the screen doesn't jump.
              IgnorePointer(
                ignoring: opening,
                child: AnimatedOpacity(
                  opacity: opening ? 0 : 1,
                  duration: const Duration(milliseconds: 300),
                  child: Column(children: [
                    Pill('It went through', style: _stage == _Stage.asking ? PillStyle.lime : PillStyle.ghost, height: 58, expand: true, onTap: _wentThrough),
                    const SizedBox(height: 10),
                    Pill('It failed', style: PillStyle.ghost, height: 58, expand: true, onTap: _failed),
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text('Not sure yet, ask me on Home', style: body(14, color: K.muted)),
                    ),
                  ]),
                ),
              ),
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
