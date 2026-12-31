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
/// coming back. The payment is saved by itself if the app reports it, or if the
/// phone saw you enter your UPI PIN. Otherwise one tap says how it went.
class WaitingScreen extends StatefulWidget {
  const WaitingScreen({super.key, required this.payment, this.launch, this.fills = true, this.typeAmount = false, this.onReply, this.failed = false, this.byLink = false});
  final PendingPayment payment;

  /// Null when Karmify was closed while you paid: then it only asks.
  final Launch? launch;

  /// Whether the app is expected to open with the payment filled in.
  final bool fills;

  /// Its link names no amount, so it has to be typed in the app.
  final bool typeAmount;

  /// Set when another app asked for this payment: gets the outcome once you're
  /// back, instead of Karmify asking or showing it.
  final void Function(Handoff h)? onReply;

  /// Opens on "didn't go through", to try again. [byLink] says it was a link
  /// that failed, so paying inside the app may still work.
  final bool failed;
  final bool byLink;

  static Route<void> route(PendingPayment p, {Launch? launch, bool fills = true, bool typeAmount = false, void Function(Handoff h)? onReply, bool failed = false, bool byLink = false}) => PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, __, ___) => WaitingScreen(payment: p, launch: launch, fills: fills, typeAmount: typeAmount, onReply: onReply, failed: failed, byLink: byLink),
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

enum _Stage { opening, paying, checking, asking, failed, declined }

class _WaitingScreenState extends State<WaitingScreen> with WidgetsBindingObserver {
  /// Long enough to read "Opening GPay" and for this screen to finish arriving
  /// before the payment app slides in.
  static const _beforeOpening = Duration(milliseconds: 800);

  /// Lets the phone's own app-switching animation finish first.
  static const _afterReturning = Duration(milliseconds: 450);

  late PendingPayment _p = widget.payment;
  late _Stage _stage = widget.failed ? _Stage.failed : widget.launch == null ? _Stage.asking : _Stage.opening;
  bool _opened = true;
  bool _filled = true;
  bool _away = false; // in the UPI app now
  bool _wasAway = false;
  bool _launching = false; // waiting for the UPI app's own reply
  bool _started = true; // false when you left before the app opened
  late bool _byLink = widget.byLink; // the last try was a link, which some apps refuse
  bool _inside = false; // a link was refused, so stay with paying inside
  bool _busy = false; // answering, so ignore a second tap
  bool _comesBack = true; // by itself; offer to turn it on when it doesn't
  bool _seesPin = false; // so it can tell by itself that you paid
  bool _handedBack = false; // the app that asked has its answer
  bool _pending = false; // the app says the bank is still deciding
  bool _left = false; // the UPI app has been in front since it was opened
  Handoff? _reply; // came early, while the app was still open
  Store? _store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkReturn();
    if (widget.launch != null && !widget.failed) _launch();
  }

  Future<void> _checkReturn() async {
    final a = await Upi.returnAccess();
    if (!mounted) return;
    setState(() {
      _comesBack = a.ready;
      _seesPin = a.screens;
    });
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
    if (state != AppLifecycleState.resumed) {
      _left = true;
      // The app that asked is waiting, so an answer must not be passed on while
      // the UPI app is still opening on top.
      if (widget.onReply != null) _away = true;
    }
    if (state == AppLifecycleState.paused) {
      _away = _wasAway = true;
      // Nothing is drawn while hidden, so on return it only has to fade in.
      if (!_launching) _rest();
    }
    if (state != AppLifecycleState.resumed) return;
    _checkReturn(); // maybe just turned on
    if (!_away) return;
    _away = false;
    Future.delayed(_afterReturning, () {
      if (!mounted || _away || _launching) return;
      _settle();
    });
  }

  bool get _open => switch (_stage) { _Stage.failed || _Stage.declined => false, _ => true };

  /// What to show until you're back and it's known how it went.
  void _rest() {
    if (_open) setState(() => _stage = _seesPin && _p.app != null && !_pending ? _Stage.checking : _Stage.asking);
  }

  /// You're back: save the payment if the phone saw your PIN, or else ask.
  Future<void> _settle() async {
    if (_busy || !_open) return;
    // Its receipt is being read, or is open on top: that decides, not the PIN.
    if (_store!.receiptComing || !_showing) {
      setState(() => _stage = _Stage.asking);
      return _onStore();
    }
    _busy = true; // it's off the waiting list before it's on screen as saved
    Txn? t;
    try {
      if (_seesPin) t = await _store!.settleByPin(_p);
      // You're being asked now, so don't answer it yourself later on.
      if (t == null) await _store!.askAbout(_p);
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    if (widget.onReply != null) {
      if (_reply case final r?) _handBack((opened: true, filled: true, status: r.status, txn: t ?? r.txn));
      return;
    }
    HapticFeedback.lightImpact();
    if (t == null) {
      setState(() => _stage = _Stage.asking);
      _onStore(); // answered elsewhere in the meantime
    } else if (_showing) {
      Navigator.of(context).pushReplacement(DoneScreen.route(t, label: 'Paid with ${_p.via}', retry: _retry(_byLink)));
    } else {
      _onStore();
    }
  }

  /// This screen again, for when a payment saved from the PIN did fail.
  Route<void> Function()? _retry(bool byLink) => widget.launch == null
      ? null
      : () => WaitingScreen.route(_p, launch: widget.launch, fills: widget.fills, typeAmount: widget.typeAmount, failed: true, byLink: byLink);

  /// Tells the app that asked, once. The window closes after this.
  void _handBack(Handoff h) {
    if (_handedBack) return;
    _handedBack = _busy = true;
    widget.onReply!(h);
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
    _wasAway = _left = _pending = false;
    // Changes as the app slides in. Later would be too late: this is the last
    // thing drawn, and so the first thing you see on coming back.
    setState(() {
      _opened = true;
      _filled = widget.fills;
      _stage = _Stage.paying;
    });
    Handoff h;
    try {
      h = await widget.launch!(_p, inside: _inside);
    } catch (e) {
      // Whatever went wrong here, the payment may have been made: ask.
      debugPrint('launch failed: ${e.runtimeType}');
      h = (opened: true, filled: widget.fills, status: null, txn: null);
    }
    if (!mounted) return;
    if (widget.onReply != null) {
      await Future.delayed(_afterReturning);
      // An answer before the app was ever in front: give it time to open.
      for (var i = 0; i < 6 && mounted && h.opened && !_left; i++) {
        await Future.delayed(const Duration(milliseconds: 500));
      }
      if (!mounted) return;
      _launching = false;
      if (!h.opened) {
        await _store!.dropPending(_p);
        if (!mounted) return;
        toast(context, 'Couldn\'t open ${_p.via}. Pick another app.');
        if (_showing) Navigator.pop(context);
      } else if (_away) {
        // Some apps answer the moment they open. Wait until you're back.
        _reply = h;
      } else {
        _handBack(h);
      }
      return;
    }
    if (h.status case UpiStatus.success || UpiStatus.failure || UpiStatus.cancelled) {
      await Future.delayed(_afterReturning);
      if (!mounted) return;
    }
    if (h.txn case final t? when _showing) {
      Navigator.of(context).pushReplacement(DoneScreen.route(t, label: 'Paid with ${_p.via}', retry: _retry(h.status != null)));
      return;
    }
    if (h.status == UpiStatus.success || h.txn != null) {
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
      _pending = h.status == UpiStatus.submitted;
      _stage = switch (h.status) {
        UpiStatus.failure => _Stage.declined,
        UpiStatus.cancelled => _Stage.failed,
        _ => _Stage.paying,
      };
    });
    // It replied without a clear answer after you had left Karmify.
    if (!_wasAway || !_open) return;
    if (_away) {
      _rest();
    } else {
      setState(() => _stage = _Stage.asking);
    }
  }

  /// A shared receipt can settle this payment while the screen is open.
  void _onStore() {
    if (_busy || _launching || widget.onReply != null) return;
    // Called a failure, but its receipt says otherwise and saved it.
    if (_open ? _store!.isWaiting(_p) : !_started || _store!.savedLike(_p) == null) return;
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

  /// Some apps report a failure for a payment that worked.
  Future<void> _itDidGoThrough() async {
    if (_busy) return;
    _busy = true;
    final nav = Navigator.of(context);
    final t = await _store!.recordAnyway(_p);
    if (_showing) nav.pushReplacement(DoneScreen.route(t, label: 'Split saved'));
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
    // Nothing to answer yet.
    final quiet = opening || _stage == _Stage.checking || widget.onReply != null;
    final parsed = parseNote(_p.note, _p.amount);
    final owing = parsed.shares.where((s) => s.person != meKey).toList();
    final (title, hint) = switch (_stage) {
      _Stage.opening => ('Opening $app', 'Karmify stays open behind it and keeps your split ready.'),
      _Stage.paying when widget.typeAmount => ('Waiting for your payment', 'Type ${inr(_p.amount)} in $app: this shop didn\'t fill in the amount.'),
      _Stage.paying when !_opened => ('Couldn\'t open $app', 'Open it yourself and paste the UPI ID, which is copied. Then come back here.'),
      _Stage.paying when _filled => ('Waiting for your payment', 'Finish paying in $app, then come back here.'),
      _Stage.paying => ('Waiting for your payment', 'Scan the QR again in $app, or paste the UPI ID, which is copied.'),
      _Stage.checking => ('Checking your payment', 'This takes a second.'),
      _Stage.asking when _pending => ('Did it go through?', '$app says the bank is still working on it. Leave it for later, or say how it went.'),
      _Stage.asking => ('Did it go through?', 'Check what $app showed you. It\'s saved once you confirm.'),
      _Stage.failed when !_started => ('Payment not started', 'You left before $app opened, so nothing was paid or saved.'),
      _Stage.failed => ('Payment didn\'t go through', 'Nothing was saved, and no one owes you for this.'),
      _Stage.declined => (
          '$app declined it',
          'Nothing was saved. If money left your account, it comes back on its own, usually within 30 minutes. '
              'Some small shops can only be paid from inside the app.',
        ),
    };

    final screen = Scaffold(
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
                      _Orbit(spinning: opening || _stage == _Stage.paying || _stage == _Stage.checking, failed: failed),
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
              if (_started)
                TextButton(onPressed: _itDidGoThrough, child: Text('It did go through', style: body(14, color: K.muted))),
            ] else
              // The space is kept so the screen doesn't jump.
              IgnorePointer(
                ignoring: quiet,
                child: AnimatedOpacity(
                  opacity: quiet ? 0 : 1,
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
    if (widget.onReply == null) return screen;
    // The UPI app has the payment, so going back must not offer to pay it
    // again. It ends the checkout, and Home asks how it went.
    return PopScope(
      canPop: opening || failed,
      onPopInvokedWithResult: (left, _) {
        if (!left) _handBack(_reply ?? (opened: true, filled: true, status: null, txn: null));
      },
      child: screen,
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
