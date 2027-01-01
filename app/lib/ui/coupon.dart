import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/money.dart';
import 'theme.dart';
import 'widgets.dart';

/// Outline of one piece of a coupon. Where it joins the next piece, the corners
/// are bitten off and the edge is a row of half holes: together two pieces show
/// a perforation, and apart each has the ragged edge of a torn ticket.
class StubBorder extends ShapeBorder {
  const StubBorder({this.top = false, this.bottom = false, this.side = BorderSide.none});

  /// Whether another piece joins above, and below.
  final bool top, bottom;
  final BorderSide side;

  static const _corner = K.corner;
  static const _bite = 7.0;
  static const _hole = 1.6;
  static const _pitch = 7.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect r, {TextDirection? textDirection}) {
    final p = Path();
    const c = Radius.circular(_corner), b = Radius.circular(_bite), h = Radius.circular(_hole);
    // The holes, spread evenly between the two bites.
    final from = r.left + _bite, width = r.width - _bite * 2;
    final n = math.max(1, (width / _pitch).floor());
    final step = width / n;

    if (top) {
      p.moveTo(r.left, r.top + _bite);
      p.arcToPoint(Offset(from, r.top), radius: b, clockwise: false);
      for (var i = 0; i < n; i++) {
        final x = from + step * (i + .5);
        p.lineTo(x - _hole, r.top);
        p.arcToPoint(Offset(x + _hole, r.top), radius: h, clockwise: false);
      }
      p.lineTo(r.right - _bite, r.top);
      p.arcToPoint(Offset(r.right, r.top + _bite), radius: b, clockwise: false);
    } else {
      p.moveTo(r.left, r.top + _corner);
      p.arcToPoint(Offset(r.left + _corner, r.top), radius: c);
      p.lineTo(r.right - _corner, r.top);
      p.arcToPoint(Offset(r.right, r.top + _corner), radius: c);
    }
    if (bottom) {
      p.lineTo(r.right, r.bottom - _bite);
      p.arcToPoint(Offset(r.right - _bite, r.bottom), radius: b, clockwise: false);
      for (var i = n - 1; i >= 0; i--) {
        final x = from + step * (i + .5);
        p.lineTo(x + _hole, r.bottom);
        p.arcToPoint(Offset(x - _hole, r.bottom), radius: h, clockwise: false);
      }
      p.lineTo(from, r.bottom);
      p.arcToPoint(Offset(r.left, r.bottom - _bite), radius: b, clockwise: false);
    } else {
      p.lineTo(r.right, r.bottom - _corner);
      p.arcToPoint(Offset(r.right - _corner, r.bottom), radius: c);
      p.lineTo(r.left + _corner, r.bottom);
      p.arcToPoint(Offset(r.left, r.bottom - _corner), radius: c);
    }
    return p..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawPath(getOuterPath(rect), side.toPaint());
  }

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) => other is StubBorder && other.top == top && other.bottom == bottom && other.side == side;
  @override
  int get hashCode => Object.hash(top, bottom, side);
}

/// A mess coupon: a main part, and a stub to tear off for each person.
///
/// Yellow is money coming to you, pink is money you owe. [torn] goes from 0,
/// in one piece, to 1, with every stub torn off.
class Coupon extends StatelessWidget {
  const Coupon({super.key, required this.main, this.stubs = const [], this.color = K.yellow, this.torn = 0, this.waiting = false, this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 18)});
  final Widget main;
  final List<Widget> stubs;
  final Color color;
  final double torn;

  /// Runs a mark along the first perforation while something is going on.
  final bool waiting;
  final EdgeInsets padding;

  static const _gap = 9.0;

  @override
  Widget build(BuildContext context) {
    Widget piece(int i, Widget child) {
      // Each stub goes a moment after the one above it.
      final late = stubs.length < 2 ? 0.0 : (i - 1) / (stubs.length - 1) * .45;
      final t = i == 0 ? 0.0 : Curves.easeOutBack.transform(((torn - late) / .55).clamp(0.0, 1.0));
      final paper = DecoratedBox(
        decoration: ShapeDecoration(color: color, shape: StubBorder(top: i > 0, bottom: i < stubs.length)),
        child: child,
      );
      return Padding(
        padding: EdgeInsets.only(top: i == 0 ? 0 : math.max(0, _gap * t)),
        child: t == 0 ? paper : Transform.rotate(angle: (i.isOdd ? -1 : 1) * .009 * t, child: paper),
      );
    }

    return AnimatedDefaultTextStyle(
      duration: Duration.zero,
      style: DefaultTextStyle.of(context).style.copyWith(color: K.ink),
      child: IconTheme.merge(
        data: const IconThemeData(color: K.ink),
        child: RepaintBoundary(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Stack(fit: StackFit.passthrough, clipBehavior: Clip.none, children: [
              piece(0, Padding(padding: padding, child: main)),
              if (waiting) const Positioned(left: 0, right: 0, bottom: -3, height: 6, child: _Perforating()),
            ]),
            for (final (i, s) in stubs.indexed) piece(i + 1, s),
          ]),
        ),
      ),
    );
  }
}

/// The main part of a payment's coupon: how much, to whom, what for.
class CouponAmount extends StatelessWidget {
  const CouponAmount({super.key, required this.amount, required this.to, this.about});
  final Paise amount;
  final String to;
  final String? about;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(inr(amount), style: display(64, weight: FontWeight.w800))),
        Text('to $to', maxLines: 2, overflow: TextOverflow.ellipsis, style: body(17, weight: FontWeight.w600)),
        if (about != null) Text(about!, maxLines: 2, overflow: TextOverflow.ellipsis, style: body(16)),
      ]);
}

/// Soft ink for the smaller print on coloured paper.
final couponInk = K.ink.withValues(alpha: .78);

/// One person's stub: a name and an amount, or anything else in a line.
class StubRow extends StatelessWidget {
  const StubRow({super.key, required this.child, required this.amount, this.lead, this.onTap, this.semanticLabel});
  final Widget child;
  final String amount;
  final Widget? lead;
  final VoidCallback? onTap;
  final String? semanticLabel;
  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Row(children: [
        if (lead != null) ...[lead!, const SizedBox(width: 12)],
        Expanded(child: child),
        const SizedBox(width: 12),
        Text(amount, style: figure(17)),
      ]),
    );
    return onTap == null ? row : Pressable(onTap: onTap, semanticLabel: semanticLabel, child: row);
  }
}

/// Holes filling with ink one after another along the perforation.
class _Perforating extends StatefulWidget {
  const _Perforating();
  @override
  State<_Perforating> createState() => _PerforatingState();
}

class _PerforatingState extends State<_Perforating> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: CustomPaint(painter: _PerforatingPainter(_c)));
}

class _PerforatingPainter extends CustomPainter {
  _PerforatingPainter(this.at) : super(repaint: at);
  final Animation<double> at;

  @override
  void paint(Canvas canvas, Size size) {
    const bite = StubBorder._bite;
    final width = size.width - bite * 2;
    final n = math.max(1, (width / StubBorder._pitch).floor());
    final step = width / n;
    const run = 12;
    final head = at.value * (n + run);
    for (var i = 0; i < n; i++) {
      final behind = head - i;
      if (behind < 0 || behind > run) continue;
      canvas.drawCircle(
        Offset(bite + step * (i + .5), size.height / 2),
        2.4,
        Paint()..color = Palette.light.accent.withValues(alpha: 1 - behind / run),
      );
    }
  }

  @override
  bool shouldRepaint(_PerforatingPainter old) => old.at != at;
}

/// A coupon that tears once, when it first shows: the moment a split is saved.
class TearingCoupon extends StatefulWidget {
  const TearingCoupon({super.key, required this.main, required this.stubs, this.color = K.yellow, this.onTorn});
  final Widget main;
  final List<Widget> stubs;
  final Color color;
  final VoidCallback? onTorn;
  @override
  State<TearingCoupon> createState() => _TearingCouponState();
}

class _TearingCouponState extends State<TearingCoupon> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: M.tear);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (reduceMotion(context) || widget.stubs.isEmpty) {
      _c.value = 1;
      return;
    }
    // Long enough to see it in one piece first.
    Future.delayed(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      widget.onTorn?.call();
      _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Coupon(main: widget.main, stubs: widget.stubs, color: widget.color, torn: _c.value),
      );
}
