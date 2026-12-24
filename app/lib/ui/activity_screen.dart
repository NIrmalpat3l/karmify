import 'package:flutter/material.dart';

import '../core/money.dart';
import 'pay_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});

  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = DateTime.now();
    final s = store.monthStats(now);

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
        Rise(child: Text(_months[now.month - 1], style: display(30))),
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
        const SizedBox(height: 14),
        Rise(
          delay: stagger(2, stepMs: 60),
          child: Text(
            'Every payment is stored once. The part you paid for others becomes what they owe you, so nothing is entered twice.',
            style: body(13, color: K.muted, height: 1.5),
          ),
        ),
        const SizedBox(height: 8),
        if (store.txns.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Center(child: Text('No payments yet', style: body(14, color: K.muted))),
          ),
        Rise(
          delay: stagger(3, stepMs: 60),
          child: Column(children: [
            for (final t in store.txns)
              TxnTile(t, onTap: t.isDebit ? () => PaySheet.open(context, PaySheet.tag(t)) : null),
          ]),
        ),
      ],
    );
  }
}
