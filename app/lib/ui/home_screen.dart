import 'package:flutter/material.dart';

import '../core/money.dart';
import '../data/models.dart';
import 'done_screen.dart';
import 'accounts_screen.dart';
import 'import_screen.dart';
import 'pay_sheet.dart';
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
    var i = 0;
    Duration next() => stagger(i++, stepMs: 60);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        Rise(delay: next(), child: const _Header()),
        const SizedBox(height: 18),
        for (final p in store.waiting) ...[
          Rise(key: ValueKey(p.startedAt), delay: next(), child: KCard(child: WentThrough(p))),
          const SizedBox(height: 12),
        ],
        if (empty)
          Rise(delay: next(), child: const _EmptyCard())
        else ...[
          Rise(delay: next(), child: const _HeroCard()),
          const SizedBox(height: 12),
          Rise(
            delay: next(),
            child: Row(children: [
              Expanded(child: _Quick(Icons.add_rounded, 'Add payment', () => PaySheet.open(context, const PaySheet.add()))),
              const SizedBox(width: 10),
              Expanded(child: _Quick(Icons.upload_file_rounded, 'Import statement', () => Navigator.push(context, ImportScreen.route()))),
            ]),
          ),
          const SizedBox(height: 12),
          Rise(delay: next(), child: _BalanceStrip(onTap: onAccounts)),
          const SizedBox(height: 12),
          for (final t in untagged.take(3)) ...[
            Rise(delay: next(), child: _UntaggedCard(txnId: t.id!)),
            const SizedBox(height: 12),
          ],
          if (untagged.length > 3)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('+${untagged.length - 3} more need a note in Activity', style: body(13, color: K.coral)),
            ),
          Rise(
            delay: next(),
            child: Row(children: [
              Expanded(child: Text('Recent', style: display(20, weight: FontWeight.w700))),
              TextButton(
                onPressed: onSeeAll,
                style: TextButton.styleFrom(minimumSize: const Size(44, 44), foregroundColor: K.muted),
                child: Text('See all', style: body(13, color: K.muted)),
              ),
            ]),
          ),
          Rise(
            delay: next(),
            child: Column(children: [
              for (final t in store.txns.take(5))
                TxnTile(t, onTap: () => openTxn(context, t)),
            ]),
          ),
        ],
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Every rupee finds its way back', style: body(13, color: K.muted)),
            Text.rich(TextSpan(children: [
              TextSpan(text: 'karmify', style: display(30)),
              TextSpan(text: '.', style: display(30, color: K.lime)),
            ])),
          ]),
        ),
      ]);
}

/// The two ways to get past payments in.
class _Quick extends StatelessWidget {
  const _Quick(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: K.surface, borderRadius: BorderRadius.circular(20), border: Border.all(color: K.line)),
          child: Row(children: [
            Icon(icon, size: 19, color: K.lime),
            const SizedBox(width: 8),
            Expanded(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600))),
          ]),
        ),
      );
}

class _HeroCard extends StatelessWidget {
  const _HeroCard();
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final bal = store.balances;
    final pos = bal.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    final owed = store.owedToMe, owe = store.iOwe;

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      decoration: BoxDecoration(color: K.lime, borderRadius: BorderRadius.circular(28)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Hostel owes you', style: body(14, weight: FontWeight.w600, color: K.bg))),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: K.bg, borderRadius: BorderRadius.circular(99)),
            child: Text('${pos.length} ${pos.length == 1 ? 'person' : 'people'}', style: mono(12, weight: FontWeight.w400, color: K.lime)),
          ),
        ]),
        const SizedBox(height: 12),
        TweenAnimationBuilder<int>(
          tween: IntTween(begin: reduceMotion(context) ? owed : 0, end: owed),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (_, v, __) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(inr(v - v % 100), style: display(56, color: K.bg)),
          ),
        ),
        if (pos.isNotEmpty) ...[
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 10,
              child: Row(children: [
                for (final (i, e) in pos.indexed) ...[
                  if (i > 0) const SizedBox(width: 3),
                  Expanded(flex: e.value, child: Container(color: K.barShades[i % 4])),
                ],
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 12, runSpacing: 4, children: [
            for (final (i, e) in pos.indexed)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: K.barShades[i % 4], borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 6),
                Text(store.person(e.key).name, style: body(12, weight: FontWeight.w500, color: K.bg)),
              ]),
          ]),
        ],
        const SizedBox(height: 12),
        Container(height: 1, color: K.bg.withValues(alpha: .15)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text('You owe ${inr(owe)}', style: body(13, weight: FontWeight.w500, color: K.bg))),
          Text('net ${owed >= owe ? '+' : '−'}${inr(owed - owe)}', style: mono(13, color: K.bg)),
        ]),
      ]),
    );
  }
}

/// One line under the hero card: what's in your accounts.
class _BalanceStrip extends StatelessWidget {
  const _BalanceStrip({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final accounts = store.activeAccounts;
    final total = store.netWorth;
    return Pressable(
      onTap: accounts.isEmpty ? () => AccountEditor.open(context) : onTap,
      semanticLabel: accounts.isEmpty ? 'Add an account' : 'Accounts',
      child: KCard(
        radius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          if (accounts.isEmpty)
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: K.chip, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.account_balance_wallet_outlined, size: 18, color: K.text),
            )
          else
            SizedBox(
              width: 36.0 + 14 * (accounts.length.clamp(1, 3) - 1),
              height: 36,
              child: Stack(children: [
                for (final (i, a) in accounts.take(3).indexed)
                  Positioned(
                    left: 14.0 * i,
                    child: Container(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: K.surface, width: 2)),
                      child: AccountBadge(a, size: 32),
                    ),
                  ),
              ]),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: accounts.isEmpty
                ? Text('Add your accounts to track balances', style: body(14, weight: FontWeight.w500))
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('In your accounts', style: body(12, color: K.muted)),
                    Text('${total < 0 ? '−' : ''}${inr(total)}', style: mono(16, color: total < 0 ? K.coral : K.text)),
                  ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: K.faint),
        ]),
      ),
    );
  }
}

class _UntaggedCard extends StatelessWidget {
  const _UntaggedCard({required this.txnId});
  final int txnId;
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final t = store.txns.firstWhere((x) => x.id == txnId);
    return KCard(
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: const Color(0xFF2A2016), borderRadius: BorderRadius.circular(14)),
          child: const Icon(Icons.edit_note_rounded, size: 22, color: K.coral),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const BlinkDot(),
              const SizedBox(width: 6),
              Text('Needs a note', style: body(12, weight: FontWeight.w600, color: K.coral)),
            ]),
            const SizedBox(height: 3),
            Text('${inr(t.amount)} to ${t.party}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(
              [if (t.bank != null) '${t.bank}${t.account != null ? ' ••${t.account}' : ''}', ?whenOf(t)].join(' · '),
              style: mono(12, weight: FontWeight.w400, color: K.muted),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Pill('Tag it', onTap: () => PaySheet.open(context, PaySheet.tag(t))),
      ]),
    );
  }
}

/// Asks about a payment you left without answering on the waiting screen.
class WentThrough extends StatelessWidget {
  const WentThrough(this.payment, {super.key});
  final PendingPayment payment;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final p = payment;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const BlinkDot(color: K.lime),
        const SizedBox(width: 6),
        Text('Did this payment go through?', style: body(12, weight: FontWeight.w600, color: K.lime)),
      ]),
      const SizedBox(height: 4),
      Text('${inr(p.amount)} to ${p.payee}', style: body(15, weight: FontWeight.w600)),
      const SizedBox(height: 2),
      Text('${relTime(p.startedAt)} · ${p.via ?? 'UPI'}. It\'s listed once you confirm it.', style: body(12, color: K.muted, height: 1.4)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: Pill('It didn\'t', style: PillStyle.ghost, expand: true, onTap: () => store.dropPending(p)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Pill('It went through', expand: true, onTap: () async {
            final nav = Navigator.of(context);
            final t = await store.confirmPending(p);
            if (t != null) nav.push(DoneScreen.route(t, label: 'Split saved'));
          }),
        ),
      ]),
    ]);
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard();
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return KCard(
      padding: const EdgeInsets.all(22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Nothing here yet', style: display(24, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('Start with last month: import your bank statement and say who each payment was for. Or add payments yourself, or tap the lime button to scan a QR and pay.',
            style: body(14, color: K.muted, height: 1.45)),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Pill('Import a statement', style: PillStyle.lime, icon: Icons.upload_file_rounded, onTap: () => Navigator.push(context, ImportScreen.route())),
          Pill('Add a payment', style: PillStyle.light, icon: Icons.add_rounded, onTap: () => PaySheet.open(context, const PaySheet.add())),
          Pill('Try sample data', style: PillStyle.ghost, onTap: () => store.loadSample()),
        ]),
      ]),
    );
  }
}
