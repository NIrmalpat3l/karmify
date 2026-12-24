import 'package:flutter/material.dart';

import 'theme.dart';
import 'widgets.dart';

class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final accounts = <String>{
      for (final t in store.txns)
        if (t.bank != null) '${t.bank}${t.account != null ? ' ••${t.account}' : ''}',
    }.toList()
      ..sort();
    final status = !store.smsEnabled
        ? 'Off'
        : !store.smsGranted
            ? 'Needs SMS permission'
            : store.lastImport == null
                ? 'On'
                : 'On · checked ${relTime(store.lastImport!)} ago';

    Widget row(String title, String sub, {Widget? trailing, bool last = false}) => Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: last ? Colors.transparent : K.chip))),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: body(15, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(sub, style: body(12, color: K.muted, height: 1.35)),
              ]),
            ),
            ?trailing,
          ]),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        Rise(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Sources', style: display(30)),
            const SizedBox(height: 6),
            Text('Where Karmify picks up payments. Everything stays on this phone.', style: body(13, color: K.muted, height: 1.5)),
          ]),
        ),
        const SizedBox(height: 18),
        Rise(
          delay: stagger(1, stepMs: 60),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SectionLabel('Bank SMS'),
            KCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [
                row('Read bank SMS', status,
                    last: accounts.isEmpty,
                    trailing: Switch(
                      value: store.smsEnabled,
                      onChanged: store.setSmsEnabled,
                      activeTrackColor: K.lime,
                      activeThumbColor: K.bg,
                      inactiveTrackColor: K.line,
                      inactiveThumbColor: K.faint,
                      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
                    )),
                for (final (i, a) in accounts.indexed) row(a, 'Seen in your SMS', last: i == accounts.length - 1),
              ]),
            ),
            const SizedBox(height: 12),
            Pill('Check SMS now', style: PillStyle.ghost, icon: Icons.refresh_rounded, onTap: () async {
              final r = await store.importSms(askPermission: true);
              if (!context.mounted) return;
              toast(context, r.error != null ? 'Could not read SMS' : (r.added == 0 ? 'No new bank payments' : 'Picked up ${r.added}'));
            }),
          ]),
        ),
        const SizedBox(height: 22),
        Rise(
          delay: stagger(2, stepMs: 60),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SectionLabel('UPI apps'),
            KCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: row('Any UPI app', 'Paying from Karmify opens your phone\'s UPI app list: GPay, PhonePe, super.money, PayZapp or any other. The note is saved first, then matched to the bank SMS.', last: true),
            ),
          ]),
        ),
        const SizedBox(height: 22),
        Rise(
          delay: stagger(3, stepMs: 60),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SectionLabel('Data'),
            KCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [
                row('Sample data', 'Add a few example payments to try things out',
                    trailing: TextButton(onPressed: store.loadSample, child: Text('Add', style: body(14, weight: FontWeight.w600, color: K.lime)))),
                row('Delete everything', 'Removes all payments, people and balances from this phone',
                    last: true,
                    trailing: TextButton(
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: Text('Delete all data?', style: display(20, weight: FontWeight.w700)),
                            content: Text('This cannot be undone.', style: body(14, color: K.muted)),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Cancel', style: body(14, color: K.muted))),
                              TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Delete', style: body(14, weight: FontWeight.w700, color: K.coral))),
                            ],
                          ),
                        );
                        if (ok == true) await store.wipe();
                      },
                      child: Text('Delete', style: body(14, weight: FontWeight.w600, color: K.coral)),
                    )),
              ]),
            ),
          ]),
        ),
      ],
    );
  }
}
