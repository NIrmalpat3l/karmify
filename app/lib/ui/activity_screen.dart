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

/// "‹  December 2026  ›" with the arrows stopping at the first month that has
/// data and at this month.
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
    Widget arrow(IconData icon, String label, bool on, int step) => Opacity(
      opacity: on ? 1 : .3,
      child: RoundIconButton(icon: icon, label: label, onTap: on ? () => onChanged(DateTime(month.year, month.month + step)) : () {}),
    );
    return Row(
      children: [
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
            layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
            child: Column(
              key: ValueKey(month),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(monthNames[month.month - 1], style: display(30)),
                Text(
                  '${month.year}',
                  style: mono(13, weight: FontWeight.w400, color: K.muted),
                ),
              ],
            ),
          ),
        ),
        arrow(Icons.chevron_left_rounded, 'Previous month', canBack, -1),
        const SizedBox(width: 8),
        arrow(Icons.chevron_right_rounded, 'Next month', canNext, 1),
      ],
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

    Widget stat(String label, Paise v, {Color color = K.text}) => Expanded(
      child: KCard(
        radius: 18,
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: body(12, color: K.muted)),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(inr(v), style: mono(16, color: color)),
            ),
          ],
        ),
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        Rise(
          child: MonthSwitcher(month: _month, first: first, onChanged: (m) => setState(() => _month = m)),
        ),
        const SizedBox(height: 16),
        Rise(
          delay: stagger(1, stepMs: 60),
          child: SegToggle(
            options: const ['Transactions', 'Spending'],
            selected: _spending ? 1 : 0,
            onChanged: (i) => setState(() => _spending = i == 1),
          ),
        ),
        const SizedBox(height: 14),
        if (_spending)
          SpendingView(key: ValueKey(_month), month: _month)
        else ...[
          Rise(
            delay: stagger(1, stepMs: 60),
            child: Row(
              children: [
                stat('Paid out', s.spent),
                const SizedBox(width: 8),
                stat('Your share', s.mine),
                const SizedBox(width: 8),
                stat('Fronted', s.fronted, color: K.lime),
              ],
            ),
          ),
          if (txns.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 48),
              child: Center(
                child: Text('Nothing in ${monthNames[_month.month - 1]}', style: body(14, color: K.muted)),
              ),
            )
          else
            Rise(
              key: ValueKey(_month),
              delay: stagger(2, stepMs: 60),
              child: TxnDayList(txns, onTap: (t) => openTxn(context, t)),
            ),
        ],
      ],
    );
  }
}

/// Full-width two-way switch.
class SegToggle extends StatelessWidget {
  const SegToggle({super.key, required this.options, required this.selected, required this.onChanged});
  final List<String> options;
  final int selected;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Container(
    height: 44,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: K.surface,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: K.line),
    ),
    child: Row(
      children: [
        for (final (i, o) in options.indexed)
          Expanded(
            child: Semantics(
              selected: i == selected,
              child: Pressable(
                onTap: () => onChanged(i),
                semanticLabel: o,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: i == selected ? K.text : Colors.transparent, borderRadius: BorderRadius.circular(18)),
                  child: Text(
                    o,
                    style: body(13, weight: FontWeight.w600, color: i == selected ? K.bg : K.muted),
                  ),
                ),
              ),
            ),
          ),
      ],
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Rise(
          child: KCard(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _mine ? 'Your spending' : 'Total paid out',
                        style: body(13, weight: FontWeight.w600, color: K.muted),
                      ),
                    ),
                    _Chip2(label: 'Your share', on: _mine, onTap: () => setState(() => _mine = true)),
                    const SizedBox(width: 6),
                    _Chip2(label: 'Paid out', on: !_mine, onTap: () => setState(() => _mine = false)),
                  ],
                ),
                const SizedBox(height: 8),
                TweenAnimationBuilder<int>(
                  tween: IntTween(begin: reduceMotion(context) ? total : 0, end: total),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => Text(inr(v - v % 100), style: display(44)),
                ),
                const SizedBox(height: 4),
                if (prev > 0 && total > 0)
                  Row(
                    children: [
                      Icon(diff > 0 ? Icons.north_east_rounded : Icons.south_east_rounded, size: 14, color: diff > 0 ? K.coral : K.lime),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          diff == 0
                              ? 'Same as ${monthNames[prevMonth.month - 1]}'
                              : '${inr(diff)} ${diff > 0 ? 'more' : 'less'} than ${monthNames[prevMonth.month - 1]} (${inr(prev)})',
                          style: body(12, color: K.muted),
                        ),
                      ),
                    ],
                  )
                else
                  Text(
                    _mine ? 'Only your share of split payments counts.' : 'Everything you paid, including others\' shares.',
                    style: body(12, color: K.muted),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 30),
            child: Center(
              child: Text('No spending in ${monthNames[m.month - 1]}', style: body(14, color: K.muted)),
            ),
          ),
        for (final (i, r) in rows.indexed)
          Rise(
            delay: stagger(i + 1, stepMs: 40),
            child: _CategoryRow(
              category: r.category,
              amount: r.amount,
              count: r.count,
              share: total == 0 ? 0 : r.amount / total,
              fill: r.amount / top,
              open: _open == r.category,
              onTap: () => setState(() => _open = _open == r.category ? null : r.category),
              txns: _open == r.category
                  ? store.txns
                        .where(
                          (t) =>
                              t.isPayment &&
                              t.isDebit &&
                              (t.category ?? SpendCategory.other) == r.category &&
                              t.at.year == m.year &&
                              t.at.month == m.month,
                        )
                        .toList()
                  : const [],
            ),
          ),
      ],
    );
  }
}

class _Chip2 extends StatelessWidget {
  const _Chip2({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    semanticLabel: label,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? K.chip : Colors.transparent,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: on ? K.line2 : Colors.transparent),
      ),
      child: Text(
        label,
        style: body(12, weight: FontWeight.w600, color: on ? K.text : K.faint),
      ),
    ),
  );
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Pressable(
        onTap: onTap,
        semanticLabel: '${category.label}, ${inr(amount)}, ${(share * 100).round()} percent',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: K.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: K.line),
                ),
                child: Icon(categoryIcon(category), size: 19, color: K.text),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(category.label, style: body(15, weight: FontWeight.w600)),
                        ),
                        Text(inr(amount), style: mono(14)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Thin bar, scaled to the biggest category.
                    LayoutBuilder(
                      builder: (_, c) => Stack(
                        children: [
                          Container(
                            height: 6,
                            decoration: BoxDecoration(color: K.chip, borderRadius: BorderRadius.circular(3)),
                          ),
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: reduceMotion(context) ? fill : 0, end: fill),
                            duration: const Duration(milliseconds: 700),
                            curve: Curves.easeOutCubic,
                            builder: (_, v, __) => Container(
                              width: (c.maxWidth * v).clamp(6, c.maxWidth),
                              height: 6,
                              decoration: BoxDecoration(color: K.lime, borderRadius: BorderRadius.circular(3)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text('$count ${count == 1 ? 'payment' : 'payments'}', style: body(12, color: K.muted)),
                        ),
                        Text(
                          '${(share * 100).toStringAsFixed(share < .1 ? 1 : 0)}%',
                          style: mono(12, weight: FontWeight.w400, color: K.muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              AnimatedRotation(
                turns: open ? .25 : 0,
                duration: const Duration(milliseconds: 200),
                child: const Icon(Icons.chevron_right_rounded, size: 18, color: K.faint),
              ),
            ],
          ),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: txns.isEmpty
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(left: 54, bottom: 8),
                child: TxnDayList(txns, onTap: (t) => openTxn(context, t)),
              ),
      ),
    ],
  );
}
