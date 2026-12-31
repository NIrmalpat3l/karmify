import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/money.dart';
import '../core/note_parser.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'category_ui.dart';
import 'theme.dart';

/// Gives screens access to the store and rebuilds them when it changes.
class StoreScope extends InheritedNotifier<Store> {
  const StoreScope({super.key, required Store store, required super.child}) : super(notifier: store);
  static Store of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
  static Store read(BuildContext context) => context.getInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}

bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// [size] for a box around text, grown along with the phone's text size.
double grown(BuildContext context, double size, {double most = 1.7}) => size * (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(1.0, most);

/// Something that arrives because of what you just did, like a scanned shop.
/// Fades in; without reduced motion it also settles into place.
class Arrive extends StatelessWidget {
  const Arrive({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: M.change,
        curve: M.out,
        builder: (context, v, child) => Opacity(
          opacity: v.clamp(0, 1),
          child: Transform.translate(offset: Offset(0, reduceMotion(context) ? 0 : 8 * (1 - v)), child: child),
        ),
        child: child,
      );
}

/// Gives way slightly while pressed.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, required this.onTap, this.semanticLabel});
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _press(bool down) {
    if (_down != down && mounted) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: widget.onTap != null,
        label: widget.semanticLabel,
        excludeSemantics: widget.semanticLabel != null,
        onTap: widget.semanticLabel == null ? null : widget.onTap,
        child: FocusableActionDetector(
          enabled: widget.onTap != null,
          actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call())},
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: widget.onTap == null ? null : (_) => _press(true),
            onTapCancel: () => _press(false),
            onTapUp: (_) => _press(false),
            onTap: widget.onTap,
            child: AnimatedScale(
              scale: _down && !reduceMotion(context) ? .97 : 1,
              duration: M.quick,
              curve: M.out,
              child: AnimatedOpacity(
                opacity: widget.onTap == null ? .45 : (_down ? .85 : 1),
                duration: M.quick,
                child: widget.child,
              ),
            ),
          ),
        ),
      );
}

/// How a button looks: the one thing to do here, anything else, or either of
/// those written on coloured paper.
enum Look { primary, quiet, ink, inkQuiet }

class KButton extends StatelessWidget {
  const KButton(this.label, {super.key, required this.onTap, this.look = Look.quiet, this.icon, this.wide = false, this.big = false});
  final String label;
  final VoidCallback? onTap;
  final Look look;
  final IconData? icon;

  /// As wide as there is room for.
  final bool wide;

  /// The main button at the bottom of a screen.
  final bool big;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (look) {
      Look.primary => (K.accent, K.onAccent),
      Look.quiet => (K.chip, K.text),
      Look.ink => (K.ink, Colors.white),
      Look.inkQuiet => (K.ink.withValues(alpha: .1), K.ink),
    };
    return Pressable(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: big ? 56 : 48),
        padding: EdgeInsets.symmetric(horizontal: big ? 20 : 16, vertical: 8),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(K.corner)),
        child: Row(
          mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
            Flexible(
              child: Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: body(big ? 18 : 16, weight: FontWeight.w600, color: fg, height: 1.15)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Too little room for things side by side: a small phone, or large text.
bool tight(BuildContext context) => MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1) < 290;

/// Buttons next to each other, or stacked when they'd squeeze their words.
class Buttons extends StatelessWidget {
  const Buttons(this.children, {super.key, this.flex});
  final List<KButton> children;

  /// How to share the width between them, when one says more than the other.
  final List<int>? flex;

  @override
  Widget build(BuildContext context) => tight(context)
      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          for (final (i, b) in children.indexed) ...[if (i > 0) const SizedBox(height: 10), b],
        ])
      : Row(children: [
          for (final (i, b) in children.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            if (b.wide) Expanded(flex: flex?[i] ?? 1, child: b) else b,
          ],
        ]);
}

/// Something with a short thing at its right, like an amount. That goes
/// underneath when there's no room next to it.
class Beside extends StatelessWidget {
  const Beside({super.key, required this.child, required this.side, this.gap = 12});
  final Widget child, side;
  final double gap;
  @override
  Widget build(BuildContext context) => tight(context)
      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [child, const SizedBox(height: 4), side])
      : Row(children: [Expanded(child: child), SizedBox(width: gap), side]);
}

/// An icon on its own, with its name for screen readers and long press.
class KIcon extends StatelessWidget {
  const KIcon(this.icon, this.label, this.onTap, {super.key, this.color});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) => IconButton(onPressed: onTap, tooltip: label, icon: Icon(icon, size: 24, color: color ?? K.text));
}

/// A box for something you act on as a whole. Lists don't use it.
class KCard extends StatelessWidget {
  const KCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: K.surface,
          borderRadius: BorderRadius.circular(K.corner),
          border: Border.all(color: K.rule),
        ),
        child: child,
      );
}

/// Room at the sides for whatever isn't a notebook line. Those run edge to edge.
class Inset extends StatelessWidget {
  const Inset({super.key, required this.child, this.top = 0, this.bottom = 0});
  final Widget child;
  final double top, bottom;
  @override
  Widget build(BuildContext context) => Padding(padding: EdgeInsets.fromLTRB(20, top, 20, bottom), child: child);
}

/// The name of a tab, with its actions on the right.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.text, {super.key, this.actions = const []});
  final String text;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final title = Semantics(
      header: true,
      child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(text, style: display(34, weight: FontWeight.w800))),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        // Icons always fit next to it. A button with words might not.
        child: tight(context) && actions.any((a) => a is! KIcon)
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, const SizedBox(height: 8), ...actions])
            : Row(children: [Expanded(child: title), ...actions]),
      ),
    );
  }
}

/// Back, or close, and what you can do on this screen.
class TopBar extends StatelessWidget {
  const TopBar({super.key, this.title, this.close = false, this.onBack, this.actions = const []});
  final String? title;
  final bool close;
  final VoidCallback? onBack;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: Row(children: [
          KIcon(close ? Icons.close_rounded : Icons.arrow_back_rounded, close ? 'Close' : 'Back', onBack ?? () => Navigator.maybePop(context)),
          Expanded(
            child: title == null
                ? const SizedBox()
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(title!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
                        style: display(22)),
                  ),
          ),
          ...actions,
        ]),
      );
}

class Avatar extends StatelessWidget {
  const Avatar(this.person, {super.key, this.size = 44});
  final Person person;
  final double size;
  @override
  Widget build(BuildContext context) {
    final isMe = person.key == meKey;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: isMe ? K.accent : K.avatar(person.color), shape: BoxShape.circle),
        child: Text(
          person.name.isEmpty ? '?' : person.name[0].toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: display(size * .5, color: isMe ? K.onAccent : K.ink),
        ),
      ),
    );
  }
}

/// Names a field, or a small group of things.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: body(15, weight: FontWeight.w600, color: K.muted)),
      );
}

/// Starts a part of a screen.
class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(text, style: display(24)))),
          ?trailing,
        ]),
      );
}

/// Highlighter over an amount: yellow for what's owed to you, pink for what
/// you owe. The words next to it say which, so the colour never has to.
class Marked extends StatelessWidget {
  const Marked(this.text, {super.key, this.owed = true, this.size = 15});
  final String text;
  final bool owed;
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _MarkerPainter(owed ? K.now.owedMark : K.now.oweMark),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          child: Text(text, style: figure(size, color: owed ? K.now.onOwedMark : K.now.onOweMark)),
        ),
      );
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size s) => canvas.drawPath(
        Path()
          ..moveTo(3, 1)
          ..lineTo(s.width, 0)
          ..lineTo(s.width - 3, s.height)
          ..lineTo(0, s.height - 1)
          ..close(),
        Paint()..color = color,
      );
  @override
  bool shouldRepaint(_MarkerPainter old) => old.color != color;
}

/// One line of a notebook page: something short in the margin, then the rest.
/// Runs from edge to edge of the screen.
class MarginRow extends StatelessWidget {
  const MarginRow({super.key, this.margin, required this.child, this.onTap, this.minHeight = 56, this.semanticLabel, this.padding = const EdgeInsets.symmetric(vertical: 12)});
  final Widget? margin;
  final Widget child;
  final VoidCallback? onTap;
  final double minHeight;
  final String? semanticLabel;
  final EdgeInsets padding;

  static const width = 56.0;

  @override
  Widget build(BuildContext context) {
    final line = DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: K.rule))),
      child: Stack(children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Row(children: [
            SizedBox(width: width, child: Center(child: margin)),
            const SizedBox(width: 13),
            Expanded(child: Padding(padding: padding, child: child)),
            const SizedBox(width: 20),
          ]),
        ),
        Positioned(left: width, top: 0, bottom: 0, width: 1, child: ColoredBox(color: K.margin)),
      ]),
    );
    return onTap == null ? line : _Tinted(onTap: onTap!, semanticLabel: semanticLabel, child: line);
  }
}

/// Press feedback for full-width lines, which would look odd shrinking.
class _Tinted extends StatefulWidget {
  const _Tinted({required this.child, required this.onTap, this.semanticLabel});
  final Widget child;
  final VoidCallback onTap;
  final String? semanticLabel;
  @override
  State<_Tinted> createState() => _TintedState();
}

class _TintedState extends State<_Tinted> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.semanticLabel,
        excludeSemantics: widget.semanticLabel != null,
        onTap: widget.semanticLabel == null ? null : widget.onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onTap,
          child: AnimatedContainer(duration: M.quick, color: _down ? K.chip : K.chip.withValues(alpha: 0), child: widget.child),
        ),
      );
}

String relTime(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays == 1) return 'yesterday';
  if (d.inDays < 7) return const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][t.weekday - 1];
  return shortDay(t);
}

const shortMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String shortDay(DateTime d) => '${d.day} ${shortMonths[d.month - 1]}';

/// When a payment was made. Statements give the day but no time, so theirs
/// says "today" rather than "14 h ago", and nothing under a date header.
String? whenOf(Txn t, {bool showTime = false}) {
  if (t.hasTime) return showTime ? clock(t.at) : relTime(t.at);
  if (showTime) return null;
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day).difference(t.at).inHours / 24;
  return days < 1 ? 'today' : days < 2 ? 'yesterday' : relTime(t.at);
}

/// "−₹540" or "₹540"; the sign of money leaving or coming in.
String signed(Paise v) => '${v < 0 ? '−' : ''}${inr(v)}';

/// One payment in a list: who was paid, what for, then who shared it and from
/// which account.
class TxnTile extends StatelessWidget {
  const TxnTile(this.t, {super.key, this.onTap, this.viewingAccount, this.showTime = false});
  final Txn t;
  final VoidCallback? onTap;

  /// Under a date header: show the time of day instead of "2 h ago" or "Mon".
  final bool showTime;

  /// When shown inside one account's screen, transfers read as in or out of it.
  final int? viewingAccount;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final needsNote = t.isPayment && t.isDebit && !t.tagged;
    final from = store.account(t.accountId)?.name;
    // Inside an account's own screen its name would repeat on every row.
    final shownFrom = viewingAccount != null && viewingAccount == t.accountId ? null : from;
    final String title;
    String? about, who;
    final List<String> rest;
    final IconData icon;
    var amountColor = K.text;
    final String sign;
    if (t.isTransfer) {
      final to = store.account(t.toAccountId)?.name;
      final incoming = viewingAccount != null && viewingAccount == t.toAccountId;
      title = t.note ?? 'Transfer';
      rest = [?whenOf(t, showTime: showTime), '${from ?? 'Removed account'} to ${to ?? 'removed account'}'];
      icon = Icons.swap_horiz_rounded;
      sign = viewingAccount == null ? '' : (incoming ? '+' : '−');
      if (incoming) amountColor = K.good;
    } else {
      final parsed = t.tagged && t.isPayment ? parseNote(t.note!, t.amount) : null;
      if (t.isPayment) {
        (:title, :about) = paymentTitle(t);
      } else {
        title = t.note ?? t.counterparty ?? 'Money in';
      }
      who = parsed == null || parsed.personal ? null : [
              if (parsed.shares.any((s) => s.person == meKey)) 'You',
              for (final s in parsed.shares) if (s.person != meKey) store.person(s.person).name,
            ].join(', ');
      final via = t.via == null || t.via == from ? null : t.via;
      rest = [
        // First, so it's never what gets cut off.
        ?whenOf(t, showTime: showTime),
        if (t.isIncome && t.note != null) ?t.counterparty,
        ?shownFrom,
        ?via,
      ];
      icon = !t.isDebit
          ? Icons.south_west_rounded
          : (!t.tagged ? Icons.edit_note_rounded : (t.category != null ? categoryIcon(t.category!) : Icons.call_split_rounded));
      sign = t.isDebit ? '−' : '+';
      if (!t.isDebit) amountColor = K.good;
    }
    final back = t.isPayment && t.isDebit && t.tagged ? t.amount - t.myShare : 0;
    final narrow = tight(context);
    final what = about;
    final lines = [
      if (needsNote || t.unsure)
        Text([if (needsNote) 'Needs a note', if (t.unsure) 'Not confirmed'].join(', '), style: body(14, weight: FontWeight.w600, color: K.bad)),
      if (what != null) Text(what, maxLines: narrow ? 2 : 1, overflow: TextOverflow.ellipsis, style: body(15)),
      if (who != null) Text(who, maxLines: narrow ? 3 : 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w500)),
      Text(rest.join(', '), maxLines: narrow ? 3 : 1, overflow: TextOverflow.ellipsis, style: body(14, color: K.faint)),
    ];
    // Only the first two lines make room for the amounts. The rest get the full width.
    Widget beside(Widget text, Widget? side) => side == null
        ? text
        : narrow
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [text, side])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: text), const SizedBox(width: 12), side]);

    return MarginRow(
      onTap: onTap,
      minHeight: 64,
      margin: Icon(icon, size: 22, color: needsNote ? K.bad : K.muted),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        beside(Text(title, maxLines: narrow ? 2 : 1, overflow: TextOverflow.ellipsis, style: body(17, weight: FontWeight.w600)),
            Text('$sign${inr(t.amount)}', style: figure(17, color: amountColor))),
        beside(lines.first, back > 0 ? Marked('${inr(back)} back', size: 14) : null),
        ...lines.skip(1),
      ]),
    );
  }
}

/// Keeps an amount field to digits with at most two decimals.
final rupeeInput = <TextInputFormatter>[
  TextInputFormatter.withFunction((old, next) => rupeeTyping.hasMatch(next.text) ? next : old),
];

const rupeeKeyboard = TextInputType.numberWithOptions(decimal: true);

/// The amount, typed large.
class AmountField extends StatelessWidget {
  const AmountField({super.key, required this.controller, this.focusNode, this.readOnly = false, this.autofocus = false, this.onSubmitted, this.size = 64});
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool readOnly, autofocus;
  final ValueChanged<String>? onSubmitted;
  final double size;
  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('₹', style: display(size * .62, weight: FontWeight.w600, color: K.faint)),
          const SizedBox(width: 4),
          IntrinsicWidth(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              readOnly: readOnly,
              autofocus: autofocus,
              keyboardType: rupeeKeyboard,
              inputFormatters: rupeeInput,
              style: display(size, weight: FontWeight.w800, color: K.text),
              clipBehavior: Clip.none, // or the last digit loses its edge
              decoration: InputDecoration(
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: '0',
                hintStyle: display(size, weight: FontWeight.w800, color: K.edge),
                isCollapsed: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
              onSubmitted: onSubmitted,
            ),
          ),
        ]),
      );
}

final _time = DateFormat('h:mm a');
String clock(DateTime t) => _time.format(t).toLowerCase();

/// "Today", "Yesterday", "Mon, 21 Dec" (with the year when it isn't this year).
String dayLabel(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return DateFormat(d.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM y').format(d);
}

/// The date above a day's lines, with the day's total.
class DayRow extends StatelessWidget {
  const DayRow(this.day, {super.key, this.total});
  final DateTime day;
  final String? total;
  @override
  Widget build(BuildContext context) => MarginRow(
        minHeight: 44,
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(dayLabel(day), style: body(15, weight: FontWeight.w600, color: K.muted)))),
          if (total != null) Text(total!, style: figure(14, weight: FontWeight.w400, color: K.faint)),
        ]),
      );
}

/// Transactions under a date header for each day, newest first.
class TxnDayList extends StatelessWidget {
  const TxnDayList(this.txns, {super.key, required this.onTap, this.viewingAccount});
  final List<Txn> txns;
  final void Function(Txn) onTap;
  final int? viewingAccount;

  @override
  Widget build(BuildContext context) {
    final groups = <DateTime, List<Txn>>{};
    for (final t in txns) {
      groups.putIfAbsent(DateTime(t.at.year, t.at.month, t.at.day), () => []).add(t);
    }
    int out(List<Txn> list) =>
        list.where((t) => t.isPayment && t.isDebit && (viewingAccount == null || t.accountId == viewingAccount)).fold<int>(0, (a, t) => a + t.amount);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final MapEntry(key: day, value: list) in groups.entries) ...[
        DayRow(day, total: list.length < 2 || out(list) == 0 ? null : '−${inr(out(list))}'),
        for (final t in list) TxnTile(t, onTap: () => onTap(t), viewingAccount: viewingAccount, showTime: true),
      ],
    ]);
  }
}

/// Choose one of two or three. The marker slides to what you picked.
class Segments extends StatelessWidget {
  const Segments({super.key, required this.options, required this.selected, required this.onChanged, this.small = false});
  final List<String> options;
  final int selected;
  final ValueChanged<int> onChanged;

  /// Only as wide as its words, to sit next to a label.
  final bool small;

  @override
  Widget build(BuildContext context) {
    final h = grown(context, small ? 36 : 40);
    Widget option(int i) => Semantics(
          button: true,
          selected: i == selected,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (i != selected) HapticFeedback.selectionClick();
              onChanged(i);
            },
            // The part you can hit is taller than what you see.
            child: Container(
              height: h + 8,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: AnimatedDefaultTextStyle(
                duration: M.change,
                style: body(15, weight: FontWeight.w600, color: i == selected ? K.text : K.muted),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(options[i], maxLines: 1)),
              ),
            ),
          ),
        );
    final track = Stack(children: [
      Positioned.fill(
        top: 4,
        bottom: 4,
        child: DecoratedBox(decoration: BoxDecoration(color: K.chip, borderRadius: BorderRadius.circular(K.corner))),
      ),
      if (selected >= 0)
        Positioned.fill(
          child: AnimatedAlign(
            duration: reduceMotion(context) ? Duration.zero : M.change,
            curve: M.out,
            alignment: Alignment(options.length < 2 ? 0 : selected / (options.length - 1) * 2 - 1, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / options.length,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 7),
                decoration: BoxDecoration(
                  color: K.isDark ? K.edge.withValues(alpha: .55) : K.surface,
                  borderRadius: BorderRadius.circular(K.corner - 3),
                ),
              ),
            ),
          ),
        ),
      Row(children: [for (var i = 0; i < options.length; i++) Expanded(child: option(i))]),
    ]);
    return small ? SizedBox(width: grown(context, 92.0 * options.length), child: track) : track;
  }
}

/// A small choice among many, like a category.
class KChip extends StatelessWidget {
  const KChip(this.label, {super.key, required this.selected, required this.onTap, this.icon, this.trailing});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final fg = selected ? K.onAccent : K.text;
    return Semantics(
      selected: selected,
      child: Pressable(
        semanticLabel: label,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: M.change,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(color: selected ? K.accent : K.chip, borderRadius: BorderRadius.circular(24)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 19, color: selected ? K.onAccent : K.muted), const SizedBox(width: 7)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600, color: fg))),
            ?trailing,
          ]),
        ),
      ),
    );
  }
}

/// A short remark with an icon.
class Note extends StatelessWidget {
  const Note(this.icon, this.text, {super.key, this.color});
  final IconData icon;
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 20, color: color ?? K.muted),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: body(15, color: color ?? K.muted, height: 1.35))),
      ]);
}

void toast(BuildContext context, String msg, {int ms = 2400}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), duration: Duration(milliseconds: ms)));
}

/// A sheet from the bottom that moves up for the keyboard.
Future<T?> showKSheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: const AnimationStyle(curve: M.drawer, duration: M.sheet, reverseDuration: Duration(milliseconds: 240)),
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: SafeArea(
          child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 16), child: child),
        ),
      ),
    );

/// Asks before doing something. [danger] is for what can't be undone.
Future<bool> askFirst(BuildContext context, {required String title, String? text, required String yes, String no = 'Cancel', bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: text == null ? null : Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), style: TextButton.styleFrom(foregroundColor: K.muted), child: Text(no)),
          TextButton(onPressed: () => Navigator.pop(c, true), style: danger ? TextButton.styleFrom(foregroundColor: K.bad) : null, child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// Scrolls the row that [c] is in until it shows, and nothing else.
/// Scrollable.ensureVisible would move the whole page along with it.
void showInRow(BuildContext c, {required double alignment}) => Scrollable.of(c).position.ensureVisible(
      c.findRenderObject()!,
      alignment: alignment,
      duration: M.change,
      curve: M.out,
    );
