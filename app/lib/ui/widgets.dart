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

/// Fades and slides its child up once, after [delay].
class Rise extends StatefulWidget {
  const Rise({super.key, required this.child, this.delay = Duration.zero});
  final Widget child;
  final Duration delay;
  @override
  State<Rise> createState() => _RiseState();
}

class _RiseState extends State<Rise> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 550));
  late final _a = CurvedAnimation(parent: _c, curve: const Cubic(.2, .8, .2, 1));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.value = 1;
    } else if (!_c.isAnimating && _c.value == 0) {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _a,
        child: widget.child,
        builder: (_, child) => Opacity(
          opacity: _a.value,
          child: Transform.translate(offset: Offset(0, 14 * (1 - _a.value)), child: child),
        ),
      );
}

Duration stagger(int i, {int baseMs = 0, int stepMs = 50}) => Duration(milliseconds: baseMs + i * stepMs);

/// Shrinks slightly while pressed.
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
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: widget.onTap != null,
        label: widget.semanticLabel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _down ? 0.96 : 1,
            duration: const Duration(milliseconds: 120),
            child: AnimatedOpacity(
              opacity: widget.onTap == null ? 0.4 : 1,
              duration: const Duration(milliseconds: 150),
              child: widget.child,
            ),
          ),
        ),
      );
}

enum PillStyle { lime, light, ghost }

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, required this.onTap, this.style = PillStyle.light, this.height = 44, this.icon, this.expand = false});
  final String label;
  final VoidCallback? onTap;
  final PillStyle style;
  final double height;
  final IconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (style) {
      PillStyle.lime => (K.lime, K.bg, K.lime),
      PillStyle.light => (K.text, K.bg, K.text),
      PillStyle.ghost => (Colors.transparent, K.text, K.line2),
    };
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: Text(label,
              overflow: TextOverflow.ellipsis,
              style: body(height >= 56 ? 16 : 14, weight: FontWeight.w700, color: fg)),
        ),
        if (icon != null) ...[const SizedBox(width: 8), Icon(icon, size: 18, color: fg)],
      ],
    );
    return Pressable(
      onTap: onTap,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(height / 2),
          border: Border.all(color: border),
        ),
        child: content,
      ),
    );
  }
}

class KCard extends StatelessWidget {
  const KCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 22, this.color = K.surface});
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: K.line),
        ),
        child: child,
      );
}

class Avatar extends StatelessWidget {
  const Avatar(this.person, {super.key, this.size = 44});
  final Person person;
  final double size;
  @override
  Widget build(BuildContext context) {
    final isMe = person.key == meKey;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: isMe ? K.text : K.avatar(person.color), shape: BoxShape.circle),
      child: Text(
        person.name.isEmpty ? '?' : person.name[0].toUpperCase(),
        style: display(size * 0.42, color: K.bg),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(text.toUpperCase(), style: body(12, weight: FontWeight.w600, color: K.muted).copyWith(letterSpacing: 0.8)),
      );
}

class BlinkDot extends StatefulWidget {
  const BlinkDot({super.key, this.color = K.coral});
  final Color color;
  @override
  State<BlinkDot> createState() => _BlinkDotState();
}

class _BlinkDotState extends State<BlinkDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c.stop();
      _c.value = 0;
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
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final t = _c.value;
          final o = 1 - 0.75 * (t < .5 ? t * 2 : (1 - t) * 2);
          return Container(width: 6, height: 6, decoration: BoxDecoration(color: widget.color.withValues(alpha: o), shape: BoxShape.circle));
        },
      );
}

String relTime(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'now';
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  if (d.inDays == 1) return 'yesterday';
  if (d.inDays < 7) return const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][t.weekday - 1];
  return '${t.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][t.month - 1]}';
}

/// When a payment was made. Statements give the day but no time, so theirs
/// says "today" rather than "14h", and nothing under a date header.
String? whenOf(Txn t, {bool showTime = false}) {
  if (t.hasTime) return showTime ? clock(t.at) : relTime(t.at);
  if (showTime) return null;
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day).difference(t.at).inHours / 24;
  return days < 1 ? 'today' : days < 2 ? 'yesterday' : relTime(t.at);
}

/// One row in a list of payments.
class TxnTile extends StatelessWidget {
  const TxnTile(this.t, {super.key, this.onTap, this.viewingAccount, this.showTime = false});
  final Txn t;
  final VoidCallback? onTap;

  /// Under a date header: show the time of day instead of "2h" / "Mon".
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
    final String title, sub;
    String? about;
    final IconData icon;
    final Color mark, amountColor;
    final String sign;
    if (t.isTransfer) {
      final to = store.account(t.toAccountId)?.name;
      final incoming = viewingAccount != null && viewingAccount == t.toAccountId;
      title = t.note ?? 'Transfer';
      sub = ['${from ?? '?'} → ${to ?? '?'}', ?whenOf(t, showTime: showTime)].join(' · ');
      icon = Icons.swap_horiz_rounded;
      mark = K.muted;
      sign = viewingAccount == null ? '' : (incoming ? '+' : '−');
      amountColor = incoming ? K.blue : K.text;
    } else {
      final parsed = t.tagged && t.isPayment ? parseNote(t.note!, t.amount) : null;
      if (t.isPayment) {
        (:title, :about) = paymentTitle(t);
      } else {
        title = t.note ?? t.counterparty ?? 'Money in';
      }
      final who = parsed == null || parsed.personal
          ? null
          : parsed.shares.map((s) => s.person == meKey ? 'You' : store.person(s.person).name).join(', ');
      final via = t.via == null || t.via == from ? null : t.via;
      sub = [
        if (needsNote) 'Needs a note',
        if (t.unsure) 'Not confirmed',
        if (t.isIncome && t.note != null) ?t.counterparty,
        ?who,
        ?shownFrom,
        ?via,
        ?whenOf(t, showTime: showTime),
      ].join(' · ');
      icon = !t.isDebit
          ? Icons.south_west_rounded
          : (!t.tagged ? Icons.edit_note_rounded : (t.category != null ? categoryIcon(t.category!) : Icons.call_split_rounded));
      mark = !t.isDebit ? K.blue : (t.tagged ? K.lime : K.coral);
      sign = t.isDebit ? '−' : '+';
      amountColor = t.isDebit ? K.text : K.blue;
    }
    final back = t.isPayment && t.isDebit && t.tagged ? t.amount - t.myShare : 0;

    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: K.row))),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: K.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: K.line)),
            child: Icon(icon, size: 18, color: mark),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              if (about != null) ...[
                Text(about, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, color: K.text)),
                const SizedBox(height: 2),
              ],
              Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: body(12, color: needsNote ? K.coral : K.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('$sign${inr(t.amount)}', style: mono(14, color: amountColor)),
            if (back > 0) ...[
              const SizedBox(height: 2),
              Text('+${inr(back)} back', style: body(12, color: K.lime)),
            ],
          ]),
        ]),
      ),
    );
  }
}

/// Keeps an amount field to digits with at most two decimals.
final rupeeInput = <TextInputFormatter>[
  TextInputFormatter.withFunction((old, next) => rupeeTyping.hasMatch(next.text) ? next : old),
];

const rupeeKeyboard = TextInputType.numberWithOptions(decimal: true);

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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final MapEntry(key: day, value: list) in groups.entries) ...[
        Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 2),
          child: Row(children: [
            Expanded(child: Text(dayLabel(day), style: body(13, weight: FontWeight.w600, color: K.muted))),
            Builder(builder: (_) {
              final out = list.where((t) => t.isPayment && t.isDebit && (viewingAccount == null || t.accountId == viewingAccount)).fold<int>(0, (a, t) => a + t.amount);
              return out == 0 ? const SizedBox() : Text('−${inr(out)}', style: mono(12, weight: FontWeight.w400, color: K.faint));
            }),
          ]),
        ),
        for (final t in list) TxnTile(t, onTap: () => onTap(t), viewingAccount: viewingAccount, showTime: true),
      ],
    ]);
  }
}

void toast(BuildContext context, String msg, {int ms = 2400}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), duration: Duration(milliseconds: ms)));
}

/// Scrolls the row that [c] is in until it shows, and nothing else.
/// Scrollable.ensureVisible would move the whole page along with it.
void showInRow(BuildContext c, {required double alignment}) => Scrollable.of(c).position.ensureVisible(
      c.findRenderObject()!,
      alignment: alignment,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
