import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/money.dart';
import '../core/note_parser.dart';
import '../data/models.dart';
import '../platform/upi.dart';
import 'accounts_screen.dart';
import 'category_ui.dart';
import 'coupon.dart';
import 'pay_sheet.dart';
import 'theme.dart';
import 'upi_picker.dart';
import 'widgets.dart';

class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final bal = store.balances;
    int of(Person p) => bal[p.key] ?? 0;
    final people = [...store.peopleList]..sort((a, b) {
        final x = of(b).abs().compareTo(of(a).abs());
        return x != 0 ? x : a.name.compareTo(b.name);
      });
    final groups = [
      (title: 'Owe you', total: inr(store.owedToMe), people: people.where((p) => of(p) > 0).toList()),
      (title: 'You owe', total: inr(store.iOwe), people: people.where((p) => of(p) < 0).toList()),
      (title: 'All square', total: null, people: people.where((p) => of(p) == 0).toList()),
    ];

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        ScreenTitle('Hostel mates', actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: KButton('They paid', icon: Icons.add_rounded, onTap: () => _theyPaidDialog(context)),
          ),
        ]),
        if (people.isEmpty)
          Inset(
            child: Text('People show up here once you split a payment with them. If someone paid for you, tap They paid.', style: body(17, color: K.muted, height: 1.4)),
          ),
        for (final g in groups)
          if (g.people.isNotEmpty) ...[
            Inset(child: Heading(g.title, trailing: g.total == null ? null : Text(g.total!, style: figure(17, color: K.muted)))),
            for (final p in g.people) _PersonRow(person: p, balance: of(p)),
            const SizedBox(height: 16),
          ],
      ],
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({required this.person, required this.balance});
  final Person person;
  final Paise balance;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final v = balance;
    int count(String kind) => store.entriesFor(person.key).where((e) => e.kind == kind).length;
    final shared = count('split'), theirs = count('they_paid');
    return MarginRow(
      onTap: () => Navigator.push(context, PersonScreen.route(person.key)),
      semanticLabel: '${person.name}, ${v > 0 ? 'owes you ${inr(v)}' : v < 0 ? 'you owe ${inr(v)}' : 'all square'}',
      minHeight: 64,
      padding: const EdgeInsets.symmetric(vertical: 10),
      margin: Avatar(person, size: 36),
      child: Row(children: [
        Expanded(
          child: Beside(
            side: v == 0 ? const SizedBox() : Marked(inr(v), owed: v > 0, size: 17),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(person.name, maxLines: tight(context) ? 2 : 1, overflow: TextOverflow.ellipsis, style: body(17, weight: FontWeight.w600)),
              Text(
                [
                  if (shared > 0) '$shared shared ${shared == 1 ? 'payment' : 'payments'}',
                  if (theirs > 0) shared == 0 ? 'Paid for you ${theirs == 1 ? 'once' : '$theirs times'}' : 'paid for you ${theirs == 1 ? 'once' : '$theirs times'}',
                  if (shared + theirs == 0) 'Nothing shared yet',
                ].join(', '),
                style: body(14, color: K.faint),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 4),
        Icon(Icons.chevron_right_rounded, size: 20, color: K.faint),
      ]),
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
    final entries = store.entriesFor(personKey)..sort((a, b) => b.at.compareTo(a.at));
    final txnById = {for (final t in store.txns) t.id: t};

    final groups = <DateTime, List<Entry>>{};
    for (final e in entries) {
      groups.putIfAbsent(DateTime(e.at.year, e.at.month, e.at.day), () => []).add(e);
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          TopBar(actions: [KIcon(Icons.edit_outlined, 'Edit ${person.name}', () => _editPerson(context, person))]),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(top: 8, bottom: 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                Inset(
                  bottom: 18,
                  child: Row(children: [
                    Avatar(person, size: 56),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Semantics(header: true, child: Text(person.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(34, weight: FontWeight.w800))),
                        Text(person.vpa ?? 'No UPI ID yet', maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, color: K.muted)),
                      ]),
                    ),
                  ]),
                ),
                Inset(bottom: 20, child: _Debt(person: person, balance: store.balances[personKey] ?? 0)),
                const Inset(child: Heading('History')),
                if (entries.isEmpty) Inset(child: Text('Nothing with ${person.name} yet.', style: body(17, color: K.muted))),
                for (final MapEntry(key: day, value: list) in groups.entries) ...[
                  DayRow(day),
                  for (final e in list) _EntryTile(entry: e, txn: e.txnId == null ? null : txnById[e.txnId], person: person),
                ],
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// The coupon between you and one person. Settling up tears it off.
class _Debt extends StatefulWidget {
  const _Debt({required this.person, required this.balance});
  final Person person;
  final Paise balance;
  @override
  State<_Debt> createState() => _DebtState();
}

class _DebtState extends State<_Debt> with SingleTickerProviderStateMixin {
  late final AnimationController _tear;
  Paise? _settling; // what it said, while it's being torn off

  @override
  void initState() {
    super.initState();
    // Here, not where it's first used: that could be while closing, which is too late.
    _tear = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  }

  @override
  void dispose() {
    _tear.dispose();
    super.dispose();
  }

  Future<void> _settle() async {
    final store = StoreScope.read(context);
    final p = widget.person, v = widget.balance;
    final r = await _settleDialog(context, p, v);
    if (r == null) return;
    setState(() => _settling = v);
    await store.settle(p.key, accountId: r.accountId);
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    if (!reduceMotion(context)) await _tear.forward(from: 0);
    if (!mounted) return;
    setState(() => _settling = null);
    toast(context, '${p.name} is all square');
  }

  @override
  Widget build(BuildContext context) {
    final v = _settling ?? widget.balance;
    final p = widget.person;
    if (v == 0) {
      return Coupon(
        color: K.slip,
        main: Row(children: [
          const Icon(Icons.check_rounded, size: 28),
          const SizedBox(width: 12),
          Expanded(child: Text('All square', style: display(28))),
        ]),
      );
    }
    final coupon = Coupon(
      color: v > 0 ? K.yellow : K.pink,
      main: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(v > 0 ? '${p.name} owes you' : 'You owe ${p.name}', style: body(16, weight: FontWeight.w600)),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, child: Text(inr(v), style: display(56, weight: FontWeight.w800))),
      ]),
      stubs: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Buttons([
            KButton('Settle up', look: Look.ink, wide: true, onTap: _settling == null ? _settle : () {}),
            KButton(
              v < 0 ? 'Pay via UPI' : 'Remind',
              look: Look.inkQuiet,
              wide: true,
              icon: v < 0 ? Icons.north_east_rounded : Icons.chat_bubble_outline_rounded,
              onTap: () => v < 0 ? _pay(context, p, -v) : _remind(context, p, v),
            ),
          ]),
        ),
      ],
    );
    if (_settling == null) return coupon;
    return AnimatedBuilder(
      animation: _tear,
      child: coupon,
      builder: (_, child) {
        final t = Curves.easeInOutCubic.transform(_tear.value);
        return Opacity(
          opacity: (1 - t * 1.2).clamp(0, 1),
          child: Transform.translate(offset: Offset(t * 90, t * 46), child: Transform.rotate(angle: t * .16, alignment: Alignment.topLeft, child: child)),
        );
      },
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
    switch (e.kind) {
      case 'split':
        final parsed = t?.note == null ? null : parseNote(t!.note!, t.amount);
        final top = t == null ? null : paymentTitle(t);
        title = top?.title ?? e.memo ?? 'Shared payment';
        sub = t == null ? 'Their share' : [?top?.about, 'you paid ${inr(t.amount)}, split ${parsed?.shares.length ?? 1} ways'].join(', ');
        // What it was, like everywhere else. That it's split is what the line says.
        icon = t?.category != null ? categoryIcon(t!.category!) : Icons.call_split_rounded;
      case 'they_paid':
        title = e.memo ?? 'Paid for you';
        sub = '${person.name} paid for you';
        icon = Icons.south_west_rounded;
      default:
        title = 'Settled up';
        sub = e.amount < 0 ? '${person.name} paid you back' : 'You paid ${person.name} back';
        icon = Icons.check_rounded;
    }
    final settled = e.kind != 'split' && e.kind != 'they_paid';
    return MarginRow(
      onTap: t == null ? null : () => openTxn(context, t),
      minHeight: 64,
      margin: Icon(icon, size: 22, color: K.muted),
      child: Beside(
        side: settled ? Text(inr(e.amount), style: figure(17, color: K.muted)) : Marked(inr(e.amount), owed: e.amount > 0, size: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, maxLines: tight(context) ? 2 : 1, overflow: TextOverflow.ellipsis, style: body(17, weight: FontWeight.w600)),
          Text('${sub[0].toUpperCase()}${sub.substring(1)}', maxLines: tight(context) ? 4 : 2, overflow: TextOverflow.ellipsis, style: body(14, color: K.faint)),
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
  return showKSheet<({int? accountId})>(
    context,
    StatefulBuilder(
      builder: (c, setState) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Settle with ${p.name}?', style: display(28)),
        const SizedBox(height: 4),
        Text(v > 0 ? '${p.name} paid you ${inr(v)}.' : 'You paid ${p.name} ${inr(-v)}.', style: body(16, color: K.muted)),
        if (store.activeAccounts.isNotEmpty) ...[
          const SizedBox(height: 20),
          FieldLabel(v > 0 ? 'Received in' : 'Paid from'),
          AccountPicker(selected: account, inset: 0, noneLabel: 'Don\'t record', onChanged: (id) => setState(() => account = id)),
        ],
        const SizedBox(height: 24),
        KButton('Settle up', look: Look.primary, big: true, wide: true, onTap: () => Navigator.pop(c, (accountId: account))),
      ]),
    ),
  );
}

Future<void> _editPerson(BuildContext context, Person p) async {
  final store = StoreScope.read(context);
  final name = TextEditingController(text: p.name);
  final vpa = TextEditingController(text: p.vpa ?? '');
  final saved = await showKSheet<bool>(
    context,
    Builder(
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Edit ${p.name}', style: display(28)),
        const SizedBox(height: 18),
        const FieldLabel('Name'),
        TextField(controller: name, textCapitalization: TextCapitalization.words, style: body(17)),
        const SizedBox(height: 16),
        const FieldLabel('UPI ID'),
        TextField(controller: vpa, autocorrect: false, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(hintText: 'name@okaxis'), style: body(17)),
        const SizedBox(height: 10),
        Text('With their UPI ID, money they send you is matched to them. In notes, keep using "${p.key}".', style: body(15, color: K.muted, height: 1.35)),
        const SizedBox(height: 24),
        KButton('Save', look: Look.primary, big: true, wide: true, onTap: () => Navigator.pop(c, true)),
      ]),
    ),
  );
  if (saved == true) {
    final v = vpa.text.trim().toLowerCase();
    await store.savePerson(Person(p.key, name.text.trim().isEmpty ? p.name : name.text.trim(), vpa: v.isEmpty ? null : v, color: p.color));
  }
}

Future<void> _theyPaidDialog(BuildContext context) => showKSheet<void>(context, const _TheyPaid());

/// Something a friend paid for you.
class _TheyPaid extends StatefulWidget {
  const _TheyPaid();
  @override
  State<_TheyPaid> createState() => _TheyPaidState();
}

class _TheyPaidState extends State<_TheyPaid> {
  final _amount = TextEditingController(), _memo = TextEditingController();
  String? _who;
  String? _problem;

  @override
  void dispose() {
    _amount.dispose();
    _memo.dispose();
    super.dispose();
  }

  Future<void> _new() async {
    final store = StoreScope.read(context);
    final typed = await askName(context);
    final key = keyFromName(typed ?? '');
    if (key.isEmpty || key == meKey) return;
    if (!store.people.containsKey(key)) await store.savePerson(Person(key, typed!.trim(), color: store.peopleList.length));
    if (mounted) setState(() => _who = key);
  }

  Future<void> _add() async {
    final p = parseRupees(_amount.text) ?? 0;
    if (p == 0 || _who == null) {
      setState(() => _problem = p == 0 ? 'Enter your share first' : 'Pick who paid');
      return;
    }
    final nav = Navigator.of(context);
    await StoreScope.read(context).theyPaid(_who!, p, _memo.text.trim().isEmpty ? 'Paid for you' : _memo.text.trim());
    nav.pop();
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Someone paid for you', style: display(28)),
        const SizedBox(height: 8),
        AmountField(controller: _amount, autofocus: true, size: 56),
        Text('your share', textAlign: TextAlign.center, style: body(15, color: K.muted)),
        const SizedBox(height: 18),
        const FieldLabel('Who paid?'),
        PeoplePicker(selected: [?_who], me: false, inset: 0, onToggle: (k) => setState(() => _who = _who == k ? null : k), onAdd: _new),
        const SizedBox(height: 16),
        const FieldLabel('What for (optional)'),
        TextField(controller: _memo, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Auto to station'), style: body(17)),
        const SizedBox(height: 20),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(liveRegion: true, child: Text(_problem!, textAlign: TextAlign.center, style: body(15, weight: FontWeight.w600, color: K.bad))),
          ),
        KButton('Add', look: Look.primary, big: true, wide: true, onTap: _add),
      ]);
}
