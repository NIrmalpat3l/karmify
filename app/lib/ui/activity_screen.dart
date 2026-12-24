import 'package:flutter/material.dart';

import '../core/money.dart';
import 'accounts_screen.dart';
import 'theme.dart';
import 'widgets.dart';

const monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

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
          child: RoundIconButton(
            icon: icon,
            label: label,
            onTap: on ? () => onChanged(DateTime(month.year, month.month + step)) : () {},
          ),
        );
    return Row(children: [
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
              Text('${month.year}', style: mono(13, weight: FontWeight.w400, color: K.muted)),
            ],
          ),
        ),
      ),
      arrow(Icons.chevron_left_rounded, 'Previous month', canBack, -1),
      const SizedBox(width: 8),
      arrow(Icons.chevron_right_rounded, 'Next month', canNext, 1),
    ]);
  }
}

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});
  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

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
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: body(12, color: K.muted)),
              const SizedBox(height: 6),
              FittedBox(fit: BoxFit.scaleDown, child: Text(inr(v), style: mono(16, color: color))),
            ]),
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        Rise(child: MonthSwitcher(month: _month, first: first, onChanged: (m) => setState(() => _month = m))),
        const SizedBox(height: 18),
        Rise(
          delay: stagger(1, stepMs: 60),
          child: Row(children: [
            stat('Paid out', s.spent),
            const SizedBox(width: 8),
            stat('Your share', s.mine),
            const SizedBox(width: 8),
            stat('Fronted', s.fronted, color: K.lime),
          ]),
        ),
        if (txns.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Center(child: Text('Nothing in ${monthNames[_month.month - 1]}', style: body(14, color: K.muted))),
          )
        else
          Rise(
            key: ValueKey(_month),
            delay: stagger(2, stepMs: 60),
            child: TxnDayList(txns, onTap: (t) => openTxn(context, t)),
          ),
      ],
    );
  }
}
