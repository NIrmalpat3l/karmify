import 'package:flutter/material.dart';

import '../platform/statement_files.dart';
import '../platform/upi.dart';
import 'return_setup_screen.dart';
import 'theme.dart';
import 'upi_picker.dart';
import 'widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static Route<void> route() => MaterialPageRoute(builder: (_) => const SettingsScreen());

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);

    Widget row(IconData icon, String title, String sub, {VoidCallback? onTap, String? action, Color? color}) => MarginRow(
          onTap: onTap,
          margin: Icon(icon, size: 22, color: K.muted),
          child: Beside(
            side: action == null ? const SizedBox() : Text(action, style: body(16, weight: FontWeight.w600, color: color ?? K.accent)),
            gap: action == null ? 0 : 14,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: body(17, weight: FontWeight.w600)),
              const SizedBox(height: 1),
              Text(sub, style: body(15, color: K.muted, height: 1.35)),
            ]),
          ),
        );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          const TopBar(),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                const ScreenTitle('Settings'),
                const Inset(child: Heading('Appearance')),
                Inset(
                  bottom: 20,
                  child: ValueListenableBuilder(
                    valueListenable: store.appearance,
                    builder: (_, mode, _) => Segments(
                      options: const ['System', 'Light', 'Dark'],
                      selected: mode.index,
                      onChanged: (i) {
                        store.setAppearance(ThemeMode.values[i]);
                        Upi.setNight(ThemeMode.values[i].name);
                      },
                    ),
                  ),
                ),
                const Inset(child: Heading('After you pay')),
                row(Icons.reply_rounded, 'Come back automatically', 'Karmify returns by itself after you enter your UPI PIN in another app',
                    action: 'Open', onTap: () => Navigator.push(context, ReturnSetupScreen.route())),
                const SizedBox(height: 20),
                const Inset(child: Heading('UPI apps on this phone')),
                const Inset(child: _Apps()),
                const SizedBox(height: 24),
                const Inset(child: Heading('Privacy')),
                row(Icons.phone_android_rounded, 'Stays on this phone',
                    'Karmify never reads your SMS and has no server or account. Your payments, statements, people and balances live only in this app.'),
                row(Icons.auto_awesome_outlined, 'AI suggestions',
                    'On phones that have it, Google\'s Gemini Nano suggests who a payment was for. It runs on the phone. Google may collect usage and error data about it, not your payments.'),
                row(Icons.lock_outline_rounded, 'Statement passwords', 'The ones you chose to keep, encrypted on this phone', action: 'Forget', color: K.bad, onTap: () async {
                  await PdfPasswords.forgetAll();
                  if (context.mounted) toast(context, 'Statement passwords forgotten');
                }),
                const SizedBox(height: 20),
                const Inset(child: Heading('Data')),
                row(Icons.science_outlined, 'Sample data', 'Adds a few example payments to try things out', action: 'Add', onTap: () async {
                  await store.loadSample();
                  if (context.mounted) toast(context, 'Sample payments added');
                }),
                row(Icons.delete_outline_rounded, 'Delete everything', 'Removes all payments, accounts, people and balances from this phone',
                    action: 'Delete', color: K.bad, onTap: () async {
                  if (await askFirst(context, title: 'Delete all data?', text: 'All your payments, people and accounts go. This can\'t be undone.', yes: 'Delete', danger: true)) {
                    await store.wipe();
                  }
                }),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _Apps extends StatelessWidget {
  const _Apps();
  @override
  Widget build(BuildContext context) => FutureBuilder<List<UpiApp>>(
        future: Upi.apps(),
        builder: (context, snap) {
          final apps = snap.data ?? const <UpiApp>[];
          if (snap.connectionState != ConnectionState.done) {
            return const SizedBox(height: 48, child: Align(alignment: Alignment.centerLeft, child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3))));
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              apps.isEmpty ? 'None found. Install GPay, PhonePe or any other UPI app.' : 'Karmify can pay through any of these. You pick one each time.',
              style: body(16, color: K.muted, height: 1.35),
            ),
            if (apps.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(spacing: 12, runSpacing: 12, children: [
                for (final a in apps) Semantics(label: a.label, image: true, child: Tooltip(message: a.label, excludeFromSemantics: true, child: AppIcon(a, size: 44))),
              ]),
            ],
          ]);
        },
      );
}
