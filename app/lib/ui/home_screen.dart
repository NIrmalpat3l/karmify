import 'package:flutter/material.dart';

import '../core/money.dart';
import '../data/store.dart';
import 'done_screen.dart';
import 'pay_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onSeeAll});
  final VoidCallback onSeeAll;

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
        if (store.pending != null) ...[Rise(delay: next(), child: const _PendingCard()), const SizedBox(height: 12)],
        if (store.smsEnabled && !store.smsGranted) ...[Rise(delay: next(), child: const _SmsAskCard()), const SizedBox(height: 12)],
        if (empty)
          Rise(delay: next(), child: const _EmptyCard())
        else ...[
          Rise(delay: next(), child: const _HeroCard()),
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
                TxnTile(t, onTap: t.isDebit ? () => PaySheet.open(context, PaySheet.tag(t)) : null),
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
          child: const Icon(Icons.sms_outlined, size: 20, color: K.coral),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const BlinkDot(),
              const SizedBox(width: 6),
              Text('Untagged · from bank SMS', style: body(12, weight: FontWeight.w600, color: K.coral)),
            ]),
            const SizedBox(height: 3),
            Text('${inr(t.amount)} to ${t.party}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(
              [if (t.bank != null) '${t.bank}${t.account != null ? ' ••${t.account}' : ''}', relTime(t.at)].join(' · '),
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

class _PendingCard extends StatelessWidget {
  const _PendingCard();
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final p = store.pending!;
    return KCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const BlinkDot(color: K.lime),
          const SizedBox(width: 6),
          Text('Waiting for the bank SMS', style: body(12, weight: FontWeight.w600, color: K.lime)),
        ]),
        const SizedBox(height: 4),
        Text('${inr(p.amount)} to ${p.payee}', style: body(15, weight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text('Started ${relTime(p.startedAt)} ago. It will match automatically when the SMS arrives.', style: body(12, color: K.muted)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: Pill('Cancel', style: PillStyle.ghost, expand: true, onTap: () => store.dropPending()),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Pill('It went through', expand: true, onTap: () async {
              final nav = Navigator.of(context);
              final r = await store.importSms();
              final t = r.matchedPending ?? await store.confirmPending();
              if (t != null) nav.push(DoneScreen.route(t, label: 'Split saved'));
            }),
          ),
        ]),
      ]),
    );
  }
}

class _SmsAskCard extends StatelessWidget {
  const _SmsAskCard();
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return KCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Let Karmify read bank SMS', style: body(15, weight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text('Debits and credits get picked up on their own, from every bank and UPI app. Messages never leave this phone.',
            style: body(13, color: K.muted, height: 1.45)),
        const SizedBox(height: 12),
        Pill('Allow SMS access', style: PillStyle.lime, onTap: () async {
          final r = await store.importSms(askPermission: true);
          if (context.mounted) _report(context, r);
        }),
      ]),
    );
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
        Text('Tap the lime button to pay or record a payment, or read your bank SMS to pull in recent ones.',
            style: body(14, color: K.muted, height: 1.45)),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (store.smsGranted || !store.smsEnabled)
            Pill('Read bank SMS', style: PillStyle.lime, onTap: () async {
              final r = await store.importSms(askPermission: true);
              if (context.mounted) _report(context, r);
            }),
          Pill('Try sample data', style: PillStyle.ghost, onTap: () => store.loadSample()),
        ]),
      ]),
    );
  }
}

void _report(BuildContext context, ImportResult r) {
  if (r.error != null) {
    toast(context, r.error!.contains('permission') ? 'SMS access was not allowed' : 'Could not read SMS');
  } else {
    toast(context, r.added == 0 ? 'No new bank payments found' : 'Picked up ${r.added} payment${r.added == 1 ? '' : 's'}');
  }
}
