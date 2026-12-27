import 'package:flutter/material.dart';

import '../platform/upi.dart';
import 'accounts_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Turns on "come back automatically": two phone settings, each with what it
/// lets Karmify do and what it doesn't.
class ReturnSetupScreen extends StatefulWidget {
  const ReturnSetupScreen({super.key});

  static Route<void> route() => MaterialPageRoute(builder: (_) => const ReturnSetupScreen());

  @override
  State<ReturnSetupScreen> createState() => _ReturnSetupScreenState();
}

class _ReturnSetupScreenState extends State<ReturnSetupScreen> with WidgetsBindingObserver {
  ReturnAccess _access = const ReturnAccess(screens: false, front: false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check(); // back from Settings
  }

  Future<void> _check() async {
    final a = await Upi.returnAccess();
    if (mounted) setState(() => _access = a);
  }

  Future<void> _open(String which) async {
    final ok = await Upi.openSetting(which);
    if (!ok && mounted) toast(context, 'Couldn\'t open that page. Find Karmify in your phone\'s Settings.');
  }

  @override
  Widget build(BuildContext context) {
    final ready = _access.ready;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Row(children: [RoundIconButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.pop(context))]),
            const SizedBox(height: 20),
            Text(ready ? 'Karmify comes back by itself' : 'Come back automatically', style: display(30)),
            const SizedBox(height: 10),
            Text(
              'A few seconds after you enter your UPI PIN, Karmify returns to the front with the payment saved. '
              'It works with every UPI app. If the bank said no, tap It failed. '
              'Payments you approve with a fingerprint have no PIN screen, so Karmify asks you about those.',
              style: body(14, color: K.muted, height: 1.5),
            ),
            const SizedBox(height: 22),
            _Step(
              title: 'Usage access',
              text: 'Shows Karmify which screen is open, so it knows when the PIN screen closes. It can\'t see what\'s on the screen.',
              on: _access.screens,
              onTap: () => _open('screens'),
            ),
            const SizedBox(height: 10),
            _Step(
              title: 'Appear on top',
              text: 'Android\'s name for letting Karmify come back to the front. It never draws anything over your payment app.',
              on: _access.front,
              onTap: () => _open('front'),
            ),
            const SizedBox(height: 22),
            Text(
              'Karmify only looks at the five minutes after a payment you started. The screens it sees are never saved or sent. '
              'You can turn either one off in your phone\'s Settings at any time.',
              style: body(13, color: K.muted, height: 1.5),
            ),
            if (!ready) ...[
              const SizedBox(height: 22),
              Text('Is the switch greyed out?', style: body(14, weight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                'Android blocks these for apps installed outside the Play Store. Open App info, tap ⋮ at the top, '
                'choose Allow restricted settings, then try again.',
                style: body(13, color: K.muted, height: 1.5),
              ),
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerLeft, child: Pill('Open App info', style: PillStyle.ghost, onTap: () => _open('info'))),
            ],
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.title, required this.text, required this.on, required this.onTap});
  final String title;
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => KCard(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: body(15, weight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(text, style: body(13, color: K.muted, height: 1.4)),
            ]),
          ),
          const SizedBox(width: 12),
          if (on)
            Semantics(label: 'On', child: const Icon(Icons.check_circle_rounded, color: K.lime, size: 28))
          else
            Pill('Turn on', style: PillStyle.lime, onTap: onTap),
        ]),
      );
}
