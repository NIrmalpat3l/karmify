import 'package:flutter/material.dart';

import '../core/money.dart';
import '../data/models.dart';
import 'accounts_screen.dart';
import 'coupon.dart';
import 'done_screen.dart';
import 'import_screen.dart';
import 'pay_sheet.dart';
import 'people_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onSeeAll, required this.onAccounts});
  final VoidCallback onSeeAll;
  final VoidCallback onAccounts;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final untagged = store.untagged;
    final empty = store.txns.isEmpty && store.peopleList.isEmpty;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const _Header(),
        for (final p in store.waiting) Inset(key: ValueKey(p.startedAt), bottom: 16, child: WentThrough(p)),
        if (empty)
          const Inset(child: _Start())
        else ...[
          const Inset(child: _Owed()),
          const SizedBox(height: 16),
          Inset(
            child: Buttons(flex: const [3, 2], [
              KButton('Add payment', icon: Icons.add_rounded, wide: true, onTap: () => PaySheet.open(context, const PaySheet.add())),
              KButton('Import', icon: Icons.upload_file_rounded, wide: true, onTap: () => Navigator.push(context, ImportScreen.route())),
            ]),
          ),
          const SizedBox(height: 8),
          _Balance(onTap: onAccounts),
          if (untagged.isNotEmpty) ...[
            const SizedBox(height: 16),
            Inset(child: Heading(untagged.length == 1 ? '1 needs a note' : '${untagged.length} need a note')),
            for (final t in untagged.take(3)) _NeedsNote(t),
            if (untagged.length > 3)
              Inset(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: onSeeAll, style: TextButton.styleFrom(padding: EdgeInsets.zero), child: Text('See ${untagged.length - 3} more in Activity')),
                ),
              ),
          ],
          const SizedBox(height: 16),
          Inset(child: Heading('Recent', trailing: TextButton(onPressed: onSeeAll, child: const Text('See all')))),
          if (store.txns.isEmpty)
            Inset(child: Text('Payments you make or add show up here.', style: body(16, color: K.muted)))
          else
            for (final t in store.txns.take(5)) TxnTile(t, onTap: () => openTxn(context, t)),
        ],
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Semantics(header: true, child: Text('karmify', style: display(30, weight: FontWeight.w800, color: K.accent))),
        ),
      );
}

/// What comes back to you, as a coupon with a stub per person. Under it, on
/// pink paper, what you owe.
class _Owed extends StatelessWidget {
  const _Owed();
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final bal = store.balances;
    final them = bal.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    final me = bal.entries.where((e) => e.value < 0).toList()..sort((a, b) => a.value.compareTo(b.value));
    void open(String key) => Navigator.push(context, PersonScreen.route(key));

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (them.isEmpty)
        Coupon(
          color: K.slip,
          main: Text(me.isEmpty ? 'All square. No one owes anyone.' : 'No one owes you right now.', style: display(24)),
        )
      else
        Coupon(
          main: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Coming back to you', style: body(16, weight: FontWeight.w600)),
            const SizedBox(height: 2),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(inr(store.owedToMe), style: display(64, weight: FontWeight.w800))),
          ]),
          stubs: [_PeopleStubs(them, onOpen: open)],
        ),
      if (me.isNotEmpty) ...[
        const SizedBox(height: 10),
        for (final (i, e) in me.take(2).indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: Coupon(
              color: K.pink,
              padding: EdgeInsets.zero,
              main: StubRow(
                amount: inr(e.value),
                onTap: () => open(e.key),
                semanticLabel: 'You owe ${store.person(e.key).name} ${inr(e.value)}',
                child: Text('You owe ${store.person(e.key).name}', maxLines: 2, overflow: TextOverflow.ellipsis, style: body(17, weight: FontWeight.w600)),
              ),
            ),
          ),
        if (me.length > 2)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('and ${inr(me.skip(2).fold<int>(0, (a, e) => a + e.value))} to ${me.length - 2} more', style: body(15, color: K.muted)),
          ),
      ],
    ]);
  }
}

/// Up to three people side by side, the rest together.
class _PeopleStubs extends StatelessWidget {
  const _PeopleStubs(this.them, {required this.onOpen});
  final List<MapEntry<String, Paise>> them;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final shown = them.take(them.length == 4 ? 4 : 3).toList();
    final rest = them.skip(shown.length).toList();
    final stubs = [
      for (final e in shown) (name: store.person(e.key).name, amount: e.value, open: () => onOpen(e.key)),
      if (rest.isNotEmpty) (name: '${rest.length} more', amount: rest.fold<int>(0, (a, e) => a + e.value), open: null),
    ];
    // Side by side needs room: with large text they go under each other.
    if (MediaQuery.textScalerOf(context).scale(16) > 21) {
      return Column(children: [
        for (final s in stubs) StubRow(amount: inr(s.amount), onTap: s.open, child: Text(s.name, style: body(16, weight: FontWeight.w600))),
      ]);
    }
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, s) in stubs.indexed)
          Expanded(
            child: Pressable(
              onTap: s.open ?? () {},
              semanticLabel: s.open == null ? '${s.name}, ${inr(s.amount)}' : '${s.name} owes you ${inr(s.amount)}',
              child: CustomPaint(
                painter: i == 0 ? null : _Dashes(),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(i == 0 ? 20 : 12, 13, 4, 13),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w500, color: couponInk)),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(inr(s.amount), style: figure(17))),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// The printed line between two stubs.
class _Dashes extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = K.ink.withValues(alpha: .35)
      ..strokeWidth = 1.2;
    for (var y = 10.0; y < size.height - 8; y += 7) {
      canvas.drawLine(Offset(0, y), Offset(0, y + 3.5), p);
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => false;
}

/// One line: what's in your accounts.
class _Balance extends StatelessWidget {
  const _Balance({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final none = store.activeAccounts.isEmpty;
    final total = store.netWorth;
    return Pressable(
      onTap: none ? () => AccountEditor.open(context) : onTap,
      semanticLabel: none ? 'Add an account' : 'In your accounts, ${signed(total)}',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
        child: Row(children: [
          Expanded(
            child: Text(none ? 'Add your accounts to track balances' : 'In your accounts', style: body(16, weight: FontWeight.w500, color: none ? K.accent : K.muted)),
          ),
          if (!none) Text(signed(total), style: figure(19, color: total < 0 ? K.bad : K.text)),
          Icon(Icons.chevron_right_rounded, color: K.faint),
        ]),
      ),
    );
  }
}

class _NeedsNote extends StatelessWidget {
  const _NeedsNote(this.t);
  final Txn t;
  @override
  Widget build(BuildContext context) => MarginRow(
        margin: Icon(Icons.edit_note_rounded, size: 24, color: K.bad),
        onTap: () => PaySheet.open(context, PaySheet.tag(t)),
        semanticLabel: '${inr(t.amount)} to ${t.party} needs a note',
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.party, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(17, weight: FontWeight.w600)),
              Text(
                [inr(t.amount), if (t.bank != null) '${t.bank}${t.account != null ? ' ••${t.account}' : ''}', ?whenOf(t)].join(', '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: body(14, color: K.faint),
              ),
            ]),
          ),
          const SizedBox(width: 12),
          Text('Add note', style: body(16, weight: FontWeight.w600, color: K.accent)),
        ]),
      );
}

/// Asks about a payment you left without answering on the waiting screen.
class WentThrough extends StatelessWidget {
  const WentThrough(this.payment, {super.key});
  final PendingPayment payment;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final p = payment;
    return KCard(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Did this payment go through?', style: display(22)),
        const SizedBox(height: 6),
        Text('${inr(p.amount)} to ${p.payee}', style: body(17, weight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text('${p.via ?? 'UPI'}, ${relTime(p.startedAt)}. It\'s listed once you confirm it.', style: body(15, color: K.muted)),
        const SizedBox(height: 14),
        Buttons(flex: const [2, 3], [
          KButton('It didn\'t', wide: true, onTap: () => store.dropPending(p)),
          KButton('It went through', look: Look.primary, wide: true, onTap: () async {
            final nav = Navigator.of(context);
            final t = await store.confirmPending(p);
            if (t != null) nav.push(DoneScreen.route(t, label: 'Split saved'));
          }),
        ]),
      ]),
    );
  }
}

/// Before the first payment: what this will look like, and three ways to start.
class _Start extends StatelessWidget {
  const _Start();
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Coupon(
        main: Text('Pay for everyone. Get every rupee back.', style: display(34, weight: FontWeight.w800)),
        stubs: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Text('When you pay for friends, this coupon keeps a stub for each of them until they pay you back.', style: body(16, height: 1.35)),
          ),
        ],
      ),
      const SizedBox(height: 24),
      KButton('Import a bank statement', look: Look.primary, big: true, wide: true, icon: Icons.upload_file_rounded, onTap: () => Navigator.push(context, ImportScreen.route())),
      const SizedBox(height: 10),
      KButton('Add a payment yourself', big: true, wide: true, icon: Icons.add_rounded, onTap: () => PaySheet.open(context, const PaySheet.add())),
      const SizedBox(height: 14),
      Text('To pay now, tap the scan button below.', textAlign: TextAlign.center, style: body(15, color: K.muted)),
      Center(child: TextButton(onPressed: store.loadSample, child: const Text('Look around with sample data'))),
    ]);
  }
}
