import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/money.dart';
import '../core/note_parser.dart';
import '../data/models.dart';
import '../platform/upi.dart';
import 'accounts_screen.dart';
import 'theme.dart';
import 'upi_picker.dart';
import 'widgets.dart';

class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final bal = store.balances;
    final people = [...store.peopleList]..sort((a, b) {
        final x = (bal[b.key] ?? 0).abs().compareTo((bal[a.key] ?? 0).abs());
        return x != 0 ? x : a.name.compareTo(b.name);
      });

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        Rise(
          child: Row(children: [
            Expanded(child: Text('Hostel mates', style: display(30))),
            Pill('They paid', style: PillStyle.ghost, icon: Icons.add_rounded, onTap: () => _theyPaidDialog(context)),
          ]),
        ),
        const SizedBox(height: 14),
        if (people.isEmpty)
          Rise(
            delay: stagger(1),
            child: Text('People appear here when you split a payment with them.', style: body(14, color: K.muted, height: 1.5)),
          )
        else ...[
          Rise(
            delay: stagger(1),
            child: Row(children: [
              Expanded(child: _Total(label: 'They owe you', value: store.owedToMe, color: K.lime)),
              const SizedBox(width: 8),
              Expanded(child: _Total(label: 'You owe', value: store.iOwe, color: K.coral)),
            ]),
          ),
          const SizedBox(height: 12),
          Rise(
            delay: stagger(2),
            child: KCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(children: [
                for (final (i, p) in people.indexed) _PersonRow(person: p, balance: bal[p.key] ?? 0, first: i == 0),
              ]),
            ),
          ),
        ],
      ],
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.label, required this.value, required this.color});
  final String label;
  final Paise value;
  final Color color;
  @override
  Widget build(BuildContext context) => KCard(
        radius: 18,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: body(12, color: K.muted)),
          const SizedBox(height: 4),
          Text(inr(value), style: mono(17, color: value == 0 ? K.muted : color)),
        ]),
      );
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({required this.person, required this.balance, required this.first});
  final Person person;
  final Paise balance;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final v = balance;
    final (label, color) = v > 0 ? ('owes you', K.lime) : v < 0 ? ('you owe', K.coral) : ('settled', K.muted);
    final shared = store.entriesFor(person.key).where((e) => e.kind == 'split').length;
    return Pressable(
      onTap: () => Navigator.push(context, PersonScreen.route(person.key)),
      semanticLabel: '${person.name}, $label ${inr(v)}',
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: first ? Colors.transparent : K.row))),
        child: Row(children: [
          Avatar(person, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(person.name, style: body(15, weight: FontWeight.w600)),
              Text('$shared shared ${shared == 1 ? 'payment' : 'payments'}', style: body(12, color: K.muted)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(v == 0 ? '₹0' : inr(v), key: ValueKey(v), style: mono(15, color: color)),
            ),
            Text(label, style: body(11, color: v == 0 ? K.faint : color)),
          ]),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right_rounded, size: 18, color: K.faint),
        ]),
      ),
    );
  }
}

/// One person: what they owe, how to settle, and every payment with them.
class PersonScreen extends StatelessWidget {
  const PersonScreen({super.key, required this.personKey});
  final String personKey;

  static Route<void> route(String key) => MaterialPageRoute(builder: (_) => PersonScreen(personKey: key));

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final person = store.person(personKey);
    final v = store.balances[personKey] ?? 0;
    final entries = store.entriesFor(personKey)..sort((a, b) => b.at.compareTo(a.at));
    final txnById = {for (final t in store.txns) t.id: t};
    final (label, color) = v > 0 ? ('owes you', K.lime) : v < 0 ? ('you owe', K.coral) : ('all square', K.muted);

    final groups = <DateTime, List<Entry>>{};
    for (final e in entries) {
      groups.putIfAbsent(DateTime(e.at.year, e.at.month, e.at.day), () => []).add(e);
    }

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Row(children: [
              RoundIconButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.pop(context)),
              const Spacer(),
              RoundIconButton(icon: Icons.edit_outlined, label: 'Edit ${person.name}', onTap: () => _editPerson(context, person)),
            ]),
            const SizedBox(height: 16),
            Rise(
              child: Row(children: [
                Avatar(person, size: 60),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(person.name, style: display(28)),
                    const SizedBox(height: 2),
                    Text(person.vpa ?? 'No UPI ID yet', style: mono(12, weight: FontWeight.w400, color: K.muted)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 18),
            Rise(
              delay: stagger(1, stepMs: 60),
              child: KCard(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: body(13, weight: FontWeight.w600, color: K.muted)),
                  const SizedBox(height: 4),
                  Text(v == 0 ? '₹0' : inr(v), style: display(42, color: color)),
                  if (v != 0) ...[
                    const SizedBox(height: 14),
                    Row(children: [
                      Expanded(
                        child: Pill(
                          v < 0 ? 'Pay via UPI' : 'Remind',
                          style: PillStyle.ghost,
                          expand: true,
                          icon: v < 0 ? Icons.north_east_rounded : Icons.chat_bubble_outline_rounded,
                          onTap: () => v < 0 ? _pay(context, person, -v) : _remind(context, person, v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Pill('Settle up', style: PillStyle.lime, expand: true, onTap: () async {
                          final r = await _settleDialog(context, person, v);
                          if (r != null) {
                            await store.settle(person.key, accountId: r.accountId);
                            if (context.mounted) toast(context, '${person.name} is all square');
                          }
                        }),
                      ),
                    ]),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: 22),
            Text('History', style: display(20, weight: FontWeight.w700)),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(child: Text('Nothing with ${person.name} yet', style: body(14, color: K.muted))),
              ),
            for (final MapEntry(key: day, value: list) in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 18, bottom: 2),
                child: Text(dayLabel(day), style: body(13, weight: FontWeight.w600, color: K.muted)),
              ),
              for (final e in list) _EntryTile(entry: e, txn: e.txnId == null ? null : txnById[e.txnId], person: person),
            ],
          ],
        ),
      ),
    );
  }
}

/// One change to a person's balance: their share of a payment, something
/// they paid for you, or settling up.
class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.txn, required this.person});
  final Entry entry;
  final Txn? txn;
  final Person person;

  @override
  Widget build(BuildContext context) {
    final e = entry, t = txn;
    final String title, sub;
    final IconData icon;
    final Color c;
    switch (e.kind) {
      case 'split':
        final parsed = t?.note == null ? null : parseNote(t!.note!, t.amount);
        final top = t == null ? null : paymentTitle(t);
        title = top?.title ?? e.memo ?? 'Shared payment';
        sub = t == null
            ? 'Their share'
            : [?top?.about, 'You paid ${inr(t.amount)}', 'split ${parsed?.shares.length ?? 1} ways'].join(' · ');
        icon = Icons.call_split_rounded;
        c = K.lime;
      case 'they_paid':
        title = e.memo ?? 'Paid for you';
        sub = '${person.name} paid for you';
        icon = Icons.south_west_rounded;
        c = K.coral;
      default:
        title = 'Settled up';
        sub = e.amount < 0 ? '${person.name} paid you back' : 'You paid ${person.name} back';
        icon = Icons.check_rounded;
        c = K.muted;
    }
    return Pressable(
      onTap: t == null ? null : () => openTxn(context, t),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: K.row))),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: K.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: K.line)),
            child: Icon(icon, size: 18, color: c),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text('$sub · ${clock(e.at)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, color: K.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          Text('${e.amount > 0 ? '+' : '−'}${inr(e.amount)}', style: mono(14, color: c)),
        ]),
      ),
    );
  }
}

Future<void> _remind(BuildContext context, Person p, Paise amount) async {
  final msg = 'Hey ${p.name}, you owe me ${inr(amount)} from our hostel expenses. Karmify says hi.';
  final wa = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}');
  if (!await launchUrl(wa, mode: LaunchMode.externalApplication)) {
    await Clipboard.setData(ClipboardData(text: msg));
    if (context.mounted) toast(context, 'Reminder copied to clipboard');
  }
}

Future<void> _pay(BuildContext context, Person p, Paise amount) async {
  if (p.vpa == null) {
    toast(context, 'Add ${p.name}\'s UPI ID first');
    await _editPerson(context, p);
    return;
  }
  final store = StoreScope.read(context);
  final app = await Upi.personApp() ??
      (context.mounted ? await UpiPicker.show(context, amount: amount, payee: p.name, lastUsed: store.lastUpiApp, toPerson: true) : null);
  if (app == null) return;
  final fills = Upi.canSendQr(app, amount);
  await Upi.remind('Paid ${inr(amount)} to ${p.name}?', 'Tap to settle up in Karmify', app,
      vpa: fills ? null : p.vpa, amount: fills ? null : amount);
  final filled = fills &&
      await Upi.sendQr(app, Upi.payUri(vpa: p.vpa!, name: p.name, amount: amount, note: 'Settling up'));
  if (!filled) await Clipboard.setData(ClipboardData(text: p.vpa!));
  final opened = filled || await Upi.open(app);
  if (!context.mounted) return;
  toast(
    context,
    !opened
        ? 'Couldn\'t open ${app.label}. The UPI ID is copied.'
        : filled
            ? 'Once it\'s paid, tap Settle up here.'
            : 'UPI ID copied. Pay ${inr(amount)} in ${app.label}, then tap Settle up here.',
    ms: 5000,
  );
}

/// Asks to confirm settling up and, when you have accounts, which account
/// the money went into (or came out of).
Future<({int? accountId})?> _settleDialog(BuildContext context, Person p, Paise v) {
  final store = StoreScope.read(context);
  int? account = store.defaultAccountId;
  return showDialog<({int? accountId})>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text('Settle with ${p.name}?', style: display(20, weight: FontWeight.w700)),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v > 0 ? '${p.name} paid you ${inr(v)}.' : 'You paid ${p.name} ${inr(-v)}.', style: body(14, color: K.muted)),
            if (store.activeAccounts.isNotEmpty) ...[
              const SizedBox(height: 16),
              SectionLabel(v > 0 ? 'Received in' : 'Paid from'),
              AccountPicker(selected: account, noneLabel: 'Don\'t record', onChanged: (id) => setState(() => account = id)),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text('Cancel', style: body(14, color: K.muted))),
          TextButton(onPressed: () => Navigator.pop(c, (accountId: account)), child: Text('Settle', style: body(14, weight: FontWeight.w700, color: K.lime))),
        ],
      ),
    ),
  );
}

InputDecoration _dec(String label, {String? hint}) => InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: body(13, color: K.muted),
      hintStyle: body(14, color: K.faint),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: K.line2)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: K.lime)),
    );

Future<void> _editPerson(BuildContext context, Person p) async {
  final store = StoreScope.read(context);
  final name = TextEditingController(text: p.name);
  final vpa = TextEditingController(text: p.vpa ?? '');
  final saved = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(p.name, style: display(20, weight: FontWeight.w700)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, decoration: _dec('Name'), style: body(15)),
        const SizedBox(height: 12),
        TextField(controller: vpa, decoration: _dec('UPI ID', hint: 'name@okaxis'), style: mono(14, weight: FontWeight.w400)),
        const SizedBox(height: 8),
        Text('With their UPI ID, money they send you is matched to them automatically. In notes, keep using "${p.key}".',
            style: body(12, color: K.muted, height: 1.4)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Cancel', style: body(14, color: K.muted))),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Save', style: body(14, weight: FontWeight.w700, color: K.lime))),
      ],
    ),
  );
  if (saved == true) {
    final v = vpa.text.trim().toLowerCase();
    await store.savePerson(Person(p.key, name.text.trim().isEmpty ? p.name : name.text.trim(), vpa: v.isEmpty ? null : v, color: p.color));
  }
}

Future<void> _theyPaidDialog(BuildContext context) async {
  final store = StoreScope.read(context);
  final who = TextEditingController();
  final amount = TextEditingController();
  final memo = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Someone paid for you', style: display(20, weight: FontWeight.w700)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: who, decoration: _dec('Who', hint: 'priya'), style: body(15)),
        const SizedBox(height: 12),
        TextField(
          controller: amount,
          keyboardType: rupeeKeyboard,
          inputFormatters: rupeeInput,
          decoration: _dec('Your share (₹)'),
          style: mono(15, weight: FontWeight.w400),
        ),
        const SizedBox(height: 12),
        TextField(controller: memo, decoration: _dec('For', hint: 'Auto to station'), style: body(15)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Cancel', style: body(14, color: K.muted))),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Add', style: body(14, weight: FontWeight.w700, color: K.lime))),
      ],
    ),
  );
  if (ok != true) return;
  final key = who.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.\-]'), '');
  final p = parseRupees(amount.text);
  if (key.isEmpty || p == null || p == 0) {
    if (context.mounted) toast(context, 'Enter a name and an amount');
    return;
  }
  await store.theyPaid(key, p, memo.text.trim().isEmpty ? 'Paid for you' : memo.text.trim());
}
