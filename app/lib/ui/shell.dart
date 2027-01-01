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

/// Bottom tabs, with "scan and pay" in the middle.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  final _seen = {0};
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

  void _go(int i) => setState(() {
        _tab = i;
        _seen.add(i);
      });

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(onSeeAll: () => _go(1), onAccounts: () => _go(3)),
      const ActivityScreen(),
      const PeopleScreen(),
      const AccountsScreen(),
    ];
    return PopScope(
      // Back goes to Home before it leaves the app.
      canPop: _tab == 0,
      onPopInvokedWithResult: (left, _) {
        if (!left) _go(0);
      },
      child: Scaffold(
        // Each tab keeps its place, and is only built once you open it.
        body: SafeArea(
          bottom: false,
          child: IndexedStack(index: _tab, children: [
            for (final (i, s) in screens.indexed) _seen.contains(i) ? TickerMode(enabled: i == _tab, child: s) : const SizedBox(),
          ]),
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(color: K.surface, border: Border(top: BorderSide(color: K.rule))),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                _TabButton(icon: Icons.home_outlined, chosen: Icons.home_rounded, label: 'Home', on: _tab == 0, onTap: () => _go(0)),
                _TabButton(icon: Icons.receipt_long_outlined, chosen: Icons.receipt_long_rounded, label: 'Activity', on: _tab == 1, onTap: () => _go(1)),
                Expanded(
                  child: Center(
                    heightFactor: 1,
                    child: Pressable(
                      semanticLabel: 'Scan and pay',
                      onTap: () => PaySheet.open(context, const PaySheet.pay(scanOnOpen: true)),
                      child: Container(
                        width: 60,
                        height: 52,
                        decoration: BoxDecoration(color: K.accent, borderRadius: BorderRadius.circular(K.corner)),
                        child: Icon(Icons.qr_code_scanner_rounded, color: K.onAccent, size: 28),
                      ),
                    ),
                  ),
                ),
                _TabButton(icon: Icons.group_outlined, chosen: Icons.group_rounded, label: 'People', on: _tab == 2, onTap: () => _go(2)),
                _TabButton(icon: Icons.account_balance_wallet_outlined, chosen: Icons.account_balance_wallet_rounded, label: 'Accounts', on: _tab == 3, onTap: () => _go(3)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.icon, required this.chosen, required this.label, required this.on, required this.onTap});
  final IconData icon, chosen;
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = on ? K.accent : K.muted;
    return Expanded(
      child: Semantics(
        selected: on,
        child: Pressable(
          onTap: onTap,
          semanticLabel: label,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(on ? chosen : icon, size: 24, color: c),
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label,
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                      style: body(13, weight: on ? FontWeight.w700 : FontWeight.w500, color: c, height: 1.15)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
