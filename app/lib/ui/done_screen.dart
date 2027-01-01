import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/money.dart';
import '../core/note_parser.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'coupon.dart';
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
        transitionDuration: M.change,
        pageBuilder: (_, __, ___) => DoneScreen(txn: t, label: label, retry: retry),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      );

  @override
  State<DoneScreen> createState() => _DoneScreenState();
}

class _DoneScreenState extends State<DoneScreen> {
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
  }

  @override
  void dispose() {
    // You saw it and left it as it is.
    if (_found && !_failed) _store.seen(widget.txn);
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

    // Not a success the app reported: say so, and don't celebrate it.
    final sure = !t.byPin;
    final main = CouponAmount(amount: t.amount, to: t.party, about: paymentTitle(t).about);
    final color = owing.isEmpty ? K.slip : K.yellow;
    final stubs = [
      for (final s in owing)
        StubRow(
          lead: Avatar(store.person(s.person), size: 28),
          amount: inr(s.paise),
          child: Text('${store.person(s.person).name} owes you', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(16)),
        ),
    ];
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 48, 20, 16), children: [
              Semantics(
                header: true,
                liveRegion: true,
                child: Text(sure ? widget.label : 'Saved, not confirmed', style: display(34, weight: FontWeight.w800)),
              ),
              const SizedBox(height: 8),
              Text(
                sure
                    ? (owing.isEmpty ? 'It\'s in your list.' : 'Karmify keeps a stub for each of them until they pay you back.')
                    : 'You entered your UPI PIN, but ${t.via ?? 'the app'} didn\'t tell Karmify how it went. If it failed, say so here.',
                style: body(17, color: K.muted, height: 1.4),
              ),
              const SizedBox(height: 26),
              if (sure)
                TearingCoupon(main: main, stubs: stubs, color: color, onTorn: HapticFeedback.mediumImpact)
              else
                Coupon(main: main, stubs: stubs, color: color),
              if (match.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(match, style: figure(15, weight: FontWeight.w400, color: K.muted)),
              ],
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (!sure) ...[
                KButton('It failed', big: true, wide: true, onTap: _itFailed),
                const SizedBox(height: 10),
              ],
              KButton('Done', look: Look.primary, big: true, wide: true, onTap: () => Navigator.pop(context)),
            ]),
          ),
        ]),
      ),
    );
  }
}
