import 'package:flutter/material.dart';

import '../core/categories.dart';
import '../core/money.dart';
import '../data/models.dart';
import 'accounts_screen.dart';
import 'category_ui.dart';
import 'theme.dart';
import 'widgets.dart';

const monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// The month, with arrows stopping at the first month that has data and at
/// this month.
class MonthSwitcher extends StatelessWidget {
  const MonthSwitcher({super.key, required this.month, required this.first, required this.onChanged});
  final DateTime month;
  final DateTime first;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final canBack = month.isAfter(DateTime(first.year, first.month));
    final canNext = month.isBefore(DateTime(now.year, now.month));
    Widget arrow(IconData icon, String label, bool on, int step) =>
        KIcon(icon, label, on ? () => onChanged(DateTime(month.year, month.month + step)) : null, color: on ? K.text : K.edge);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
      child: Row(children: [
        Expanded(
          child: Semantics(
            header: true,
            liveRegion: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(TextSpan(children: [
                TextSpan(text: monthNames[month.month - 1], style: display(34, weight: FontWeight.w800)),
                if (month.year != now.year) TextSpan(text: '  ${month.year}', style: display(24, weight: FontWeight.w600, color: K.muted)),
              ])),
            ),
          ),
        ),
        arrow(Icons.chevron_left_rounded, 'Previous month', canBack, -1),
        arrow(Icons.chevron_right_rounded, 'Next month', canNext, 1),
      ]),
    );
  }
}

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});
  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _spending = false;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final s = store.monthStats(_month);
    final txns = store.txns.where((t) => t.at.year == _month.year && t.at.month == _month.month).toList();
    final first = store.txns.isEmpty ? _month : store.txns.last.at;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        MonthSwitcher(month: _month, first: first, onChanged: (m) => setState(() => _month = m)),
        Inset(
          bottom: 16,
          child: Segments(
            options: const ['Payments', 'Spending'],
            selected: _spending ? 1 : 0,
            onChanged: (i) => setState(() => _spending = i == 1),
          ),
        ),
        if (_spending)
          SpendingView(key: ValueKey(_month), month: _month)
        else if (txns.isEmpty)
          _Nothing(_month, store.txns.isEmpty ? 'Payments you make, add or import are listed here by day.' : 'No payments in ${monthNames[_month.month - 1]}.')
        else ...[
          if (s.spent > 0) Inset(bottom: 4, child: _PaidOut(s)),
          TxnDayList(txns, onTap: (t) => openTxn(context, t)),
        ],
      ],
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.month, this.text);
  final DateTime month;
  final String text;
  @override
  Widget build(BuildContext context) => Inset(top: 20, child: Text(text, style: body(17, color: K.muted, height: 1.4)));
}

/// What you paid out in a month, and how much of it was really yours.
class _PaidOut extends StatelessWidget {
  const _PaidOut(this.s);
  final ({Paise spent, Paise mine, Paise fronted}) s;

  @override
  Widget build(BuildContext context) {
    Widget part(String label, Paise v, Color c, {bool end = false}) => Column(crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 6),
            Flexible(child: Text(label, style: body(14, color: K.muted))),
          ]),
          Text(inr(v), style: figure(17)),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Paid out', style: body(15, color: K.muted)),
      FittedBox(fit: BoxFit.scaleDown, child: Text(inr(s.spent), style: display(44, weight: FontWeight.w800))),
      if (s.fronted > 0) ...[
        const SizedBox(height: 10),
        ExcludeSemantics(
          child: Row(children: [
            if (s.mine > 0) Expanded(flex: (s.mine * 1000 ~/ s.spent).clamp(30, 970), child: _bar(K.accent, left: true)),
            if (s.mine > 0) const SizedBox(width: 2),
            Expanded(flex: (s.fronted * 1000 ~/ s.spent).clamp(30, 1000), child: _bar(K.yellow, left: s.mine == 0, right: true)),
          ]),
        ),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: part('Your share', s.mine, K.accent)),
          Expanded(child: part('For others', s.fronted, K.yellow, end: true)),
        ]),
      ],
    ]);
  }

  static Widget _bar(Color c, {bool left = false, bool right = false}) => Container(
        height: 14,
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.horizontal(left: Radius.circular(left ? 4 : 0), right: Radius.circular(right ? 4 : 0)),
        ),
      );
}

/// Where the month's money went, by category.
class SpendingView extends StatefulWidget {
  const SpendingView({super.key, required this.month});
  final DateTime month;
  @override
  State<SpendingView> createState() => _SpendingViewState();
}

class _SpendingViewState extends State<SpendingView> {
  bool _mine = true;
  SpendCategory? _open;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final m = widget.month;
    final prevMonth = DateTime(m.year, m.month - 1);
    final rows = store.categorySpend(m, mine: _mine);
    final total = rows.fold<int>(0, (a, r) => a + r.amount);
    final prev = store.categorySpend(prevMonth, mine: _mine).fold<int>(0, (a, r) => a + r.amount);
    final top = rows.isEmpty ? 1 : rows.first.amount;
    final diff = total - prev;
    final before = monthNames[prevMonth.month - 1];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Inset(
          bottom: 12,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Beside(
              side: Segments(small: true, options: const ['My share', 'All'], selected: _mine ? 0 : 1, onChanged: (i) => setState(() => _mine = i == 0)),
              child: Text(_mine ? 'You spent' : 'Paid out', style: body(15, color: K.muted)),
            ),
            FittedBox(fit: BoxFit.scaleDown, child: Text(inr(total), style: display(44, weight: FontWeight.w800))),
            const SizedBox(height: 4),
            Text(
              prev > 0 && total > 0
                  ? (diff == 0 ? 'The same as $before' : '${inr(diff)} ${diff > 0 ? 'more' : 'less'} than $before (${inr(prev)})')
                  : _mine
                      ? 'Only your share of split payments counts.'
                      : 'Everything you paid, including other people\'s shares.',
              style: body(15, color: K.muted),
            ),
          ]),
        ),
        if (rows.isEmpty) Inset(top: 8, child: Text('No spending in ${monthNames[m.month - 1]}.', style: body(17, color: K.muted))),
        for (final r in rows)
          _CategoryRow(
            category: r.category,
            amount: r.amount,
            count: r.count,
            share: total == 0 ? 0 : r.amount / total,
            fill: r.amount / top,
            open: _open == r.category,
            onTap: () => setState(() => _open = _open == r.category ? null : r.category),
            txns: _open != r.category
                ? const []
                : [
                    for (final t in store.txns)
                      if (t.isPayment && t.isDebit && (t.category ?? SpendCategory.other) == r.category && t.at.year == m.year && t.at.month == m.month) t,
                  ],
          ),
      ],
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.amount,
    required this.count,
    required this.share,
    required this.fill,
    required this.open,
    required this.onTap,
    required this.txns,
  });
  final SpendCategory category;
  final Paise amount;
  final int count;
  final double share, fill;
  final bool open;
  final VoidCallback onTap;
  final List<Txn> txns;

  @override
  Widget build(BuildContext context) {
    final percent = '${(share * 100).toStringAsFixed(share < .1 ? 1 : 0)}%';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        expanded: open,
        child: MarginRow(
          onTap: onTap,
          minHeight: 72,
          semanticLabel: '${category.label}, ${inr(amount)}, $percent, $count ${count == 1 ? 'payment' : 'payments'}',
          margin: Icon(categoryIcon(category), size: 22, color: K.muted),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(category.label, style: body(17, weight: FontWeight.w600))),
              Text(inr(amount), style: figure(17)),
            ]),
            const SizedBox(height: 6),
            // Scaled to the biggest category.
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: fill.clamp(.02, 1),
                child: Container(height: 8, decoration: BoxDecoration(color: K.accent, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)))),
              ),
            ),
            const SizedBox(height: 4),
            Row(children: [
              Expanded(child: Text('$count ${count == 1 ? 'payment' : 'payments'}', style: body(14, color: K.faint))),
              Text(percent, style: figure(14, weight: FontWeight.w400, color: K.faint)),
              AnimatedRotation(
                turns: open ? .5 : 0,
                duration: reduceMotion(context) ? Duration.zero : M.change,
                child: Icon(Icons.expand_more_rounded, size: 20, color: K.faint),
              ),
            ]),
          ]),
        ),
      ),
      AnimatedSize(
        duration: reduceMotion(context) ? Duration.zero : M.change,
        curve: M.out,
        alignment: Alignment.topCenter,
        child: txns.isEmpty ? const SizedBox(width: double.infinity) : ColoredBox(color: K.surface, child: TxnDayList(txns, onTap: (t) => openTxn(context, t))),
      ),
    ]);
  }
}
