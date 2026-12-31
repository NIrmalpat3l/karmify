import 'package:flutter/material.dart';

import '../platform/upi.dart';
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
        bottom: false,
        child: Column(children: [
          const TopBar(),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(top: 8, bottom: 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                Inset(
                  bottom: 22,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(ready ? 'Karmify comes back by itself' : 'Come back automatically', style: display(34, weight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    Text(
                      'A few seconds after you enter your UPI PIN, Karmify returns to the front with the payment saved. '
                      'It works with every UPI app. If the bank said no, tap It failed. '
                      'Payments you approve with a fingerprint have no PIN screen, so Karmify asks you about those.',
                      style: body(17, color: K.muted, height: 1.4),
                    ),
                  ]),
                ),
                _Step(
                  number: 1,
                  title: 'Usage access',
                  text: 'Shows Karmify which screen is open, so it knows when the PIN screen closes. It can\'t see what\'s on the screen.',
                  on: _access.screens,
                  onTap: () => _open('screens'),
                ),
                _Step(
                  number: 2,
                  title: 'Appear on top',
                  text: 'Android\'s name for letting Karmify come back to the front. It never draws anything over your payment app.',
                  on: _access.front,
                  onTap: () => _open('front'),
                ),
                Inset(
                  top: 22,
                  child: Text(
                    'Karmify only looks at the five minutes after a payment you started. The screens it sees are never saved or sent. '
                    'You can turn either one off in your phone\'s Settings at any time.',
                    style: body(15, color: K.muted, height: 1.4),
                  ),
                ),
                if (!ready)
                  Inset(
                    top: 22,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Is the switch greyed out?', style: body(17, weight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(
                        'Android blocks these for apps installed outside the Play Store. Open App info, tap the three dots at the top, '
                        'choose Allow restricted settings, then try again.',
                        style: body(16, color: K.muted, height: 1.4),
                      ),
                      const SizedBox(height: 14),
                      KButton('Open App info', onTap: () => _open('info')),
                    ]),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.title, required this.text, required this.on, required this.onTap});
  final int number;
  final String title;
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MarginRow(
        margin: on
            ? Icon(Icons.check_circle_rounded, color: K.good, size: 28, semanticLabel: 'On')
            : Text('$number', style: display(28, color: K.muted)),
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: body(17, weight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(text, style: body(15, color: K.muted, height: 1.35)),
          if (!on) ...[const SizedBox(height: 12), KButton('Turn on', look: Look.primary, onTap: onTap)],
        ]),
      );
}
