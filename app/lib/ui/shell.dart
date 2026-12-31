import 'package:flutter/material.dart';

import '../platform/share_inbox.dart';
import '../platform/upi.dart';
import 'accounts_screen.dart';
import 'activity_screen.dart';
import 'done_screen.dart';
import 'home_screen.dart';
import 'import_screen.dart';
import 'pay_sheet.dart';
import 'people_screen.dart';
import 'receipt_intake.dart';
import 'theme.dart';
import 'waiting_screen.dart';
import 'widgets.dart';

/// Bottom tabs plus the lime "scan and pay" button.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: () {
      Upi.forgetApps();
      _catchUp();
    });
    // After the first frame, so there's a screen to open the receipt on.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ShareInbox.listen(
        onReading: () {
          if (!mounted) return;
          StoreScope.read(context).receiptComing = true; // it answers for the payment
          toast(context, 'Reading your receipt…');
        },
        onReceipt: (lines) {
          if (mounted) takeReceipt(context, lines);
        },
        onStatement: (file) {
          if (mounted) Navigator.of(context).push(ImportScreen.route(file: file));
        },
      );
      _askAgain();
    });
  }

  /// Payments made meanwhile through another app's checkout.
  Future<void> _catchUp() async {
    final store = StoreScope.read(context);
    await store.refresh();
    await store.readLateReplies();
  }

  /// Android may close Karmify while you pay. If it did, pick up where you
  /// left off instead of only leaving a card on Home.
  void _askAgain() {
    // A shared receipt can also be what opened Karmify; let it arrive first.
    Future.delayed(const Duration(milliseconds: 600), () async {
      if (!mounted) return;
      final store = StoreScope.read(context);
      await store.readLateReplies();
      if (!mounted || store.receiptComing) return;
      final saved = await store.settleWaiting();
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
      bool recent(DateTime at) => DateTime.now().difference(at).inMinutes < 30;
      if (saved.firstOrNull case final t? when recent(t.at)) {
        Navigator.of(context).push(DoneScreen.route(t, label: 'Paid with ${t.via}'));
      } else if (store.waiting.firstOrNull case final p? when recent(p.startedAt)) {
        Navigator.of(context).push(WaitingScreen.route(p));
      }
    });
  }

  @override
  void dispose() {
    ShareInbox.stop();
    _life.dispose();
    super.dispose();
  }

  void _go(int i) => setState(() => _tab = i);

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(onSeeAll: () => _go(1), onAccounts: () => _go(3)),
      const ActivityScreen(),
      const PeopleScreen(),
      const AccountsScreen(),
    ];
    return Scaffold(
      body: SafeArea(bottom: false, child: KeyedSubtree(key: ValueKey(_tab), child: screens[_tab])),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(color: K.bg, border: Border(top: BorderSide(color: K.row))),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 72,
            child: Row(children: [
              _TabButton(icon: Icons.home_outlined, label: 'Home', on: _tab == 0, onTap: () => _go(0)),
              _TabButton(icon: Icons.receipt_long_outlined, label: 'Activity', on: _tab == 1, onTap: () => _go(1)),
              Expanded(
                child: Center(
                  child: Pressable(
                    semanticLabel: 'Scan and pay',
                    onTap: () => PaySheet.open(context, const PaySheet.pay(scanOnOpen: true)),
                    child: Transform.translate(
                      offset: const Offset(0, -14),
                      child: Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: K.lime,
                          borderRadius: BorderRadius.circular(22),
                          boxShadow: const [BoxShadow(color: K.bg, spreadRadius: 6)],
                        ),
                        child: const Icon(Icons.qr_code_scanner_rounded, color: K.bg, size: 28),
                      ),
                    ),
                  ),
                ),
              ),
              _TabButton(icon: Icons.group_outlined, label: 'People', on: _tab == 2, onTap: () => _go(2)),
              _TabButton(icon: Icons.account_balance_wallet_outlined, label: 'Accounts', on: _tab == 3, onTap: () => _go(3)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.icon, required this.label, required this.on, required this.onTap});
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = on ? K.lime : K.muted;
    return Expanded(
      child: Semantics(
        selected: on,
        child: Pressable(
          onTap: onTap,
          child: SizedBox(
            height: 56,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: Icon(icon, key: ValueKey(on), size: 22, color: c)),
              const SizedBox(height: 4),
              Text(label, style: body(11, weight: FontWeight.w500, color: c)),
            ]),
          ),
        ),
      ),
    );
  }
}
