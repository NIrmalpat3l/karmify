import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/money.dart';
import '../data/models.dart';
import '../platform/upi.dart';
import 'accounts_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final bal = store.balances;
    final people = [...store.peopleList]..sort((a, b) => (bal[b.key] ?? 0).abs().compareTo((bal[a.key] ?? 0).abs()));

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        Rise(
          child: Row(children: [
            Expanded(child: Text('Hostel mates', style: display(30))),
            Pill('They paid', style: PillStyle.ghost, icon: Icons.add_rounded, onTap: () => _theyPaidDialog(context)),
          ]),
        ),
        const SizedBox(height: 18),
        if (people.isEmpty)
          Rise(
            delay: stagger(1),
            child: Text('People appear here when you split a payment with them, e.g. "dinner ### me rahul amit".',
                style: body(14, color: K.muted, height: 1.5)),
          ),
        for (final (i, p) in people.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Rise(delay: stagger(i + 1), child: _PersonCard(person: p, balance: bal[p.key] ?? 0)),
          ),
      ],
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({required this.person, required this.balance});
  final Person person;
  final Paise balance;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.read(context);
    final v = balance;
    final (label, color) = v > 0 ? ('owes you', K.lime) : v < 0 ? ('you owe', K.coral) : ('all square', K.muted);

    return KCard(
      child: Column(children: [
        Pressable(
          onTap: () => _editPerson(context, person),
          semanticLabel: 'Edit ${person.name}',
          child: Row(children: [
            Avatar(person),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(person.name, style: body(15, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(person.vpa ?? 'Tap to add UPI ID', style: mono(12, weight: FontWeight.w400, color: K.muted)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(label, style: body(12, color: K.muted)),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(v == 0 ? '₹0' : inr(v), key: ValueKey(v), style: mono(17, color: color)),
              ),
            ]),
          ]),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          child: v == 0
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Row(children: [
                    Expanded(
                      child: Pill(
                        v < 0 ? 'Pay via UPI' : 'Remind',
                        style: PillStyle.ghost,
                        expand: true,
                        onTap: () => v < 0 ? _pay(context, person, -v) : _remind(context, person, v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Pill('Mark settled', expand: true, onTap: () async {
                        final r = await _settleDialog(context, person, v);
                        if (r != null) {
                          await store.settle(person.key, accountId: r.accountId);
                          if (context.mounted) toast(context, '${person.name} is all square');
                        }
                      }),
                    ),
                  ]),
                ),
        ),
      ]),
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
  final ok = await Upi.pay(vpa: p.vpa!, name: p.name, amount: amount, note: 'Settling up');
  if (!ok && context.mounted) toast(context, 'No UPI app found');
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
        content: SingleChildScrollView(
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
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
