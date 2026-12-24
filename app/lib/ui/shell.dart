import 'package:flutter/material.dart';

import 'activity_screen.dart';
import 'done_screen.dart';
import 'home_screen.dart';
import 'pay_sheet.dart';
import 'people_screen.dart';
import 'sources_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Bottom tabs plus the lime "new payment" button. Also checks for new bank
/// SMS whenever the app comes back to the foreground (e.g. after paying in
/// a UPI app).
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final store = StoreScope.read(context);
    final r = await store.importSms();
    if (!mounted) return;
    if (r.matchedPending != null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      Navigator.of(context).push(DoneScreen.route(r.matchedPending!, label: 'Paid and matched'));
    } else if (r.added > 0 && store.untagged.isNotEmpty) {
      toast(context, '${r.added} new payment${r.added == 1 ? '' : 's'} from SMS');
    }
  }

  void _go(int i) => setState(() => _tab = i);

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(onSeeAll: () => _go(1)),
      const ActivityScreen(),
      const PeopleScreen(),
      const SourcesScreen(),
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
              _TabButton(icon: Icons.power_outlined, label: 'Sources', on: _tab == 3, onTap: () => _go(3)),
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
