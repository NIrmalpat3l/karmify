import 'package:flutter/material.dart';

import '../platform/statement_files.dart';
import '../platform/upi.dart';
import 'accounts_screen.dart';
import 'return_setup_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static Route<void> route() => MaterialPageRoute(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Row(children: [RoundIconButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.pop(context))]),
              ),
              const Expanded(child: SettingsScreen()),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);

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
        Rise(child: Text('Settings', style: display(30))),
        const SizedBox(height: 18),
        Rise(
          delay: stagger(1, stepMs: 60),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SectionLabel('UPI apps on this phone'),
            KCard(
              padding: const EdgeInsets.all(16),
              child: FutureBuilder<List<UpiApp>>(
                future: Upi.apps(),
                builder: (context, snap) {
                  final apps = snap.data ?? const <UpiApp>[];
                  if (snap.connectionState != ConnectionState.done) {
                    return const SizedBox(height: 48, child: Center(child: CircularProgressIndicator(color: K.lime, strokeWidth: 2)));
                  }
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      apps.isEmpty ? 'No UPI apps found. Install GPay, PhonePe or any UPI app.' : 'Karmify can pay through any of these. You pick one each time.',
                      style: body(13, color: K.muted, height: 1.4),
                    ),
                    if (apps.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(spacing: 10, runSpacing: 10, children: [
                        for (final a in apps)
                          Tooltip(
                            message: a.label,
                            child: Container(
                              width: 44,
                              height: 44,
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: K.chip,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: a.package == store.lastUpiApp ? K.lime : K.line),
                              ),
                              child: a.icon == null
                                  ? Center(child: Text(a.label[0], style: display(16)))
                                  : ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.memory(a.icon!)),
                            ),
                          ),
                      ]),
                    ],
                  ]);
                },
              ),
            ),
          ]),
        ),
        const SizedBox(height: 22),
        Rise(
          delay: stagger(2, stepMs: 60),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SectionLabel('After you pay'),
            KCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: row(
                'Come back automatically',
                'Karmify returns by itself after you enter your UPI PIN in another app',
                last: true,
                trailing: TextButton(
                  onPressed: () => Navigator.push(context, ReturnSetupScreen.route()),
                  child: Text('Open', style: body(14, weight: FontWeight.w600, color: K.lime)),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 22),
        Rise(
          delay: stagger(3, stepMs: 60),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SectionLabel('Privacy'),
            KCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [
                row(
                  'Stays on this phone',
                  'Karmify never reads your SMS and has no server or account. Your payments, statements, people and balances live only in this app.',
                ),
                row(
                  'AI suggestions',
                  'On phones that have it, Google\'s Gemini Nano suggests who a payment was for. It runs on the phone. Google may collect usage and error data about it, not your payments.',
                ),
                row(
                  'Statement passwords',
                  'The ones you chose to keep, encrypted on this phone',
                  last: true,
                  trailing: TextButton(
                    onPressed: () async {
                      await PdfPasswords.forgetAll();
                      if (context.mounted) toast(context, 'Statement passwords forgotten');
                    },
                    child: Text('Forget', style: body(14, weight: FontWeight.w600, color: K.coral)),
                  ),
                ),
              ]),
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
                row('Delete everything', 'Removes all payments, accounts, people and balances from this phone',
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
