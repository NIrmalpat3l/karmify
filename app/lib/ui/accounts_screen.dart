import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ledger.dart';
import '../core/money.dart';
import '../data/models.dart';
import 'coupon.dart';
import 'pay_sheet.dart';
import 'import_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'widgets.dart';

IconData accountIcon(AccountKind k) => switch (k) {
      AccountKind.bank => Icons.account_balance_outlined,
      AccountKind.cash => Icons.payments_outlined,
      AccountKind.wallet => Icons.account_balance_wallet_outlined,
      AccountKind.card => Icons.credit_card_rounded,
    };

/// Square tile with the account's colour and type icon.
class AccountBadge extends StatelessWidget {
  const AccountBadge(this.account, {super.key, this.size = 36});
  final Account account;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: K.avatar(account.color), borderRadius: BorderRadius.circular(size * .28)),
        child: Icon(accountIcon(account.kind), size: size * .56, color: K.ink),
      );
}

/// Tab listing every account and what's in it.
class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final active = store.activeAccounts;
    final archived = store.accounts.where((a) => a.archived).toList();
    final bal = store.accountBalance;
    void import() => Navigator.push(context, ImportScreen.route());

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        ScreenTitle('Accounts', actions: [
          if (active.isNotEmpty) KIcon(Icons.add_rounded, 'Add account', () => AccountEditor.open(context)),
          KIcon(Icons.settings_outlined, 'Settings', () => Navigator.push(context, SettingsScreen.route())),
        ]),
        if (active.isEmpty)
          Inset(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Add your bank accounts, cash and wallets. Each payment then comes out of one, so you always know what\'s left.',
                  style: body(17, color: K.muted, height: 1.4)),
              const SizedBox(height: 20),
              KButton('Add an account', look: Look.primary, big: true, wide: true, icon: Icons.add_rounded, onTap: () => AccountEditor.open(context)),
              const SizedBox(height: 10),
              KButton('Import a bank statement', big: true, wide: true, icon: Icons.upload_file_rounded, onTap: import),
            ]),
          )
        else ...[
          const Inset(child: _Total()),
          const SizedBox(height: 18),
          Inset(
            child: Buttons([
              KButton('Transfer', icon: Icons.swap_horiz_rounded, wide: true, onTap: () => _transfer(context)),
              KButton('Money in', icon: Icons.south_west_rounded, wide: true, onTap: () => MoneySheet.open(context, MoneyMode.income)),
            ]),
          ),
          const SizedBox(height: 10),
          Inset(child: KButton('Import a statement', icon: Icons.upload_file_rounded, wide: true, onTap: import)),
          for (final kind in AccountKind.values)
            if (active.any((a) => a.kind == kind)) ...[
              const SizedBox(height: 18),
              Inset(child: Heading(kind == AccountKind.card ? 'Credit cards' : kind == AccountKind.cash ? 'Cash' : '${kind.label}s')),
              for (final a in active.where((a) => a.kind == kind)) _AccountRow(account: a, balance: bal[a.id] ?? 0),
            ],
        ],
        if (archived.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Inset(child: Heading('Archived')),
          for (final a in archived)
            MarginRow(
              padding: const EdgeInsets.symmetric(vertical: 4),
              margin: Opacity(opacity: .55, child: AccountBadge(a)),
              child: Row(children: [
                Expanded(child: Text(a.label, style: body(16, color: K.muted))),
                TextButton(onPressed: () => store.restoreAccount(a), child: const Text('Restore')),
              ]),
            ),
        ],
      ],
    );
  }
}

void _transfer(BuildContext context, {int? from}) => StoreScope.read(context).activeAccounts.length < 2
    ? toast(context, 'Add a second account to move money between them')
    : MoneySheet.open(context, MoneyMode.transfer, accountId: from);

/// Money in and out this month.
class _Flow extends StatelessWidget {
  const _Flow({required this.inflow, required this.outflow, this.color});
  final Paise inflow, outflow;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final soft = color ?? K.muted;
    Widget one(IconData icon, String label, Paise v) => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18, color: soft),
          const SizedBox(width: 4),
          Text.rich(TextSpan(children: [
            TextSpan(text: '$label ', style: body(15, color: soft)),
            TextSpan(text: inr(v), style: figure(15)),
          ])),
        ]);
    return Wrap(spacing: 18, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
      one(Icons.south_west_rounded, 'In', inflow),
      one(Icons.north_east_rounded, 'Out', outflow),
      Text('this month', style: body(15, color: soft)),
    ]);
  }
}

class _Total extends StatelessWidget {
  const _Total();
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final total = store.netWorth;
    final now = DateTime.now();
    var inflow = 0, outflow = 0;
    final own = store.activeAccounts.map((a) => a.id).toSet();
    for (final t in store.txns) {
      if (t.at.year != now.year || t.at.month != now.month || t.isTransfer) continue;
      if (!own.contains(t.accountId)) continue;
      if (t.isIncome || (t.isPayment && !t.isDebit)) inflow += t.amount;
      if (t.isPayment && t.isDebit) outflow += t.amount;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('In all of them', style: body(15, color: K.muted)),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(signed(total), style: display(56, weight: FontWeight.w800, color: total < 0 ? K.bad : K.text)),
      ),
      const SizedBox(height: 4),
      _Flow(inflow: inflow, outflow: outflow),
    ]);
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.account, required this.balance});
  final Account account;
  final Paise balance;
  @override
  Widget build(BuildContext context) {
    final card = account.kind == AccountKind.card;
    final state = card ? (balance < 0 ? 'due' : 'nothing due') : (balance < 0 ? 'overdrawn' : null);
    return MarginRow(
      onTap: () => Navigator.push(context, AccountScreen.route(account.id!)),
      semanticLabel: '${account.label}, ${signed(balance)}${state == null ? '' : ', $state'}',
      minHeight: 64,
      padding: const EdgeInsets.symmetric(vertical: 10),
      margin: AccountBadge(account),
      child: Row(children: [
        Expanded(
          child: Beside(
            side: Column(crossAxisAlignment: tight(context) ? CrossAxisAlignment.start : CrossAxisAlignment.end, children: [
              Text(signed(balance), style: figure(17, color: balance < 0 ? K.bad : K.text)),
              if (state != null) Text(state, style: body(14, color: K.faint)),
            ]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(account.name, maxLines: tight(context) ? 2 : 1, overflow: TextOverflow.ellipsis, style: body(17, weight: FontWeight.w600)),
              if (account.last4 != null && account.last4!.isNotEmpty) Text('ending ${account.last4}', style: body(14, color: K.faint)),
            ]),
          ),
        ),
        const SizedBox(width: 4),
        Icon(Icons.chevron_right_rounded, size: 20, color: K.faint),
      ]),
    );
  }
}

/// One account: its balance, this month's flow and every transaction in it.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, required this.accountId});
  final int accountId;

  static Route<void> route(int id) => MaterialPageRoute(builder: (_) => AccountScreen(accountId: id));

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final a = store.account(accountId);
    if (a == null) return const Scaffold();
    final balance = store.accountBalance[accountId] ?? 0;
    final flow = accountFlow(accountId, store.txns, DateTime.now());
    final txns = store.txnsFor(accountId);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          TopBar(actions: [KIcon(Icons.edit_outlined, 'Edit account', () => AccountEditor.open(context, account: a))]),
          Expanded(
            child: ListView(
              padding: EdgeInsets.only(top: 8, bottom: 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                Inset(
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(color: K.ink),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                      decoration: BoxDecoration(color: K.avatar(a.color), borderRadius: BorderRadius.circular(K.corner)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Icon(accountIcon(a.kind), size: 22, color: K.ink),
                          const SizedBox(width: 8),
                          Expanded(child: Text(a.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(17, weight: FontWeight.w600))),
                        ]),
                        const SizedBox(height: 18),
                        if (a.kind == AccountKind.card) Text(balance < 0 ? 'Due on this card' : 'Nothing due', style: body(15)),
                        FittedBox(fit: BoxFit.scaleDown, child: Text(signed(balance), style: display(56, weight: FontWeight.w800))),
                        const SizedBox(height: 4),
                        _Flow(inflow: flow.inflow, outflow: flow.outflow, color: couponInk),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Inset(
                  child: Buttons([
                    KButton('Transfer', icon: Icons.swap_horiz_rounded, wide: true, onTap: () => _transfer(context, from: accountId)),
                    KButton('Money in', icon: Icons.south_west_rounded, wide: true, onTap: () => MoneySheet.open(context, MoneyMode.income, accountId: accountId)),
                  ]),
                ),
                const SizedBox(height: 18),
                const Inset(child: Heading('Transactions')),
                if (txns.isEmpty) Inset(child: Text('Nothing in this account yet.', style: body(17, color: K.muted))),
                TxnDayList(txns, viewingAccount: accountId, onTap: (t) => openTxn(context, t)),
                Inset(top: 14, child: Text('Started with ${signed(a.opening)}', style: body(15, color: K.faint))),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// A swipeable row of mini account cards. The chosen one lights up in its
/// colour. With [noneLabel], one more card stands for "no account".
class AccountPicker extends StatefulWidget {
  const AccountPicker({super.key, required this.selected, required this.onChanged, this.noneLabel, this.exclude, this.hide = const {}, this.inset = 20});
  final int? selected;
  final Set<AccountKind> hide; // kinds that can't be used here
  final ValueChanged<int?> onChanged;
  final String? noneLabel;
  final int? exclude;

  /// The space at the sides of the screen, which the row scrolls through.
  final double inset;

  @override
  State<AccountPicker> createState() => _AccountPickerState();
}

class _AccountPickerState extends State<AccountPicker> {
  final _selectedKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Bring the chosen card into view when it isn't the first one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _selectedKey.currentContext;
      if (c != null) showInRow(c, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final bal = store.accountBalance;
    final accounts = store.activeAccounts.where((a) => a.id != widget.exclude && !widget.hide.contains(a.kind)).toList();

    Widget card({required bool on, required VoidCallback onTap, required Color tint, required IconData icon, required String title, String? last4, String? sub, Key? key}) {
      final fg = on ? K.ink : K.text;
      return Padding(
        key: key,
        padding: const EdgeInsets.only(right: 10),
        child: Semantics(
          selected: on,
          child: Pressable(
            semanticLabel: [title, if (last4 != null) 'ending $last4', ?sub].join(', '),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: AnimatedContainer(
              duration: M.change,
              curve: M.out,
              width: grown(context, 150),
              height: grown(context, 92),
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
              decoration: BoxDecoration(
                color: on ? tint : K.surface,
                borderRadius: BorderRadius.circular(K.corner),
                border: Border.all(color: on ? tint : K.rule),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(icon, size: 22, color: on ? K.ink : K.muted),
                  const SizedBox(width: 6),
                  Expanded(child: Text(last4 ?? '', maxLines: 1, style: figure(14, weight: FontWeight.w500, color: on ? couponInk : K.muted))),
                  AnimatedOpacity(duration: M.quick, opacity: on ? 1 : 0, child: const Icon(Icons.check_circle_rounded, size: 22, color: K.ink)),
                ]),
                const Spacer(),
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(16, weight: FontWeight.w600, color: fg, height: 1.2)),
                if (sub != null) Text(sub, maxLines: 1, style: figure(14, weight: FontWeight.w400, color: on ? couponInk : K.muted)),
              ]),
            ),
          ),
        ),
      );
    }

    // Not a lazy list: the chosen one has to exist to be scrolled to.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: widget.inset == 0 ? Clip.none : Clip.hardEdge,
      padding: EdgeInsets.symmetric(horizontal: widget.inset),
      child: Row(children: [
        for (final a in accounts)
          card(
            key: a.id == widget.selected ? _selectedKey : null,
            on: a.id == widget.selected,
            onTap: () => widget.onChanged(a.id),
            tint: K.avatar(a.color),
            icon: accountIcon(a.kind),
            title: a.name,
            last4: a.last4 == null || a.last4!.isEmpty ? null : a.last4,
            sub: signed(bal[a.id] ?? 0),
          ),
        if (widget.noneLabel != null)
          card(
            key: widget.selected == null ? _selectedKey : null,
            on: widget.selected == null,
            onTap: () => widget.onChanged(null),
            tint: K.slip,
            icon: Icons.block_rounded,
            title: widget.noneLabel!,
          ),
      ]),
    );
  }
}

/// Add or edit an account.
class AccountEditor extends StatefulWidget {
  const AccountEditor({super.key, this.account});
  final Account? account;

  static Future<int?> open(BuildContext context, {Account? account}) => showKSheet<int>(context, AccountEditor(account: account));

  @override
  State<AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<AccountEditor> {
  late final _name = TextEditingController(text: widget.account?.name ?? '');
  late final _last4 = TextEditingController(text: widget.account?.last4 ?? '');
  late final _opening = TextEditingController(text: _initialOpening());
  late AccountKind _kind = widget.account?.kind ?? AccountKind.bank;
  late int _color = widget.account?.color ?? 0;

  String _initialOpening() {
    final a = widget.account;
    if (a == null || a.opening == 0) return '';
    final v = a.kind == AccountKind.card ? -a.opening : a.opening;
    return v % 100 == 0 ? '${v ~/ 100}' : (v / 100).toStringAsFixed(2);
  }

  @override
  void initState() {
    super.initState();
    if (widget.account == null) {
      final n = StoreScope.read(context).accounts.length;
      _color = n % K.avatars.length;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _last4.dispose();
    _opening.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      toast(context, 'Give the account a name');
      return;
    }
    final raw = _opening.text.trim();
    var opening = raw.isEmpty ? 0 : parseRupees(raw);
    if (opening == null) {
      toast(context, 'Enter the balance as a number');
      return;
    }
    if (_kind == AccountKind.card) opening = -opening; // what's due is money you owe
    final store = StoreScope.read(context);
    final nav = Navigator.of(context);
    final id = await store.saveAccount(Account(
      id: widget.account?.id,
      name: name,
      kind: _kind,
      last4: _last4.text.trim().isEmpty ? null : _last4.text.trim(),
      opening: opening,
      color: _color,
      archived: widget.account?.archived ?? false,
    ));
    nav.pop(id);
  }

  Future<void> _remove() async {
    final a = widget.account!;
    final store = StoreScope.read(context);
    final used = store.txns.any((t) => t.accountId == a.id || t.toAccountId == a.id);
    final ok = await askFirst(
      context,
      title: used ? 'Archive ${a.name}?' : 'Delete ${a.name}?',
      text: used
          ? 'It has transactions, so it will be hidden and its history kept. You can restore it from the Accounts tab.'
          : 'It has no transactions. This removes it.',
      yes: used ? 'Archive' : 'Delete',
      danger: true,
    );
    if (!ok || !mounted) return;
    final nav = Navigator.of(context);
    await store.removeAccount(a);
    nav.pop();
    if (nav.canPop()) nav.pop(); // leave the account's own screen too
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.account != null;
    final card = _kind == AccountKind.card;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(editing ? 'Edit account' : 'New account', style: display(28)),
      const SizedBox(height: 18),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final k in AccountKind.values) KChip(k.label, icon: accountIcon(k), selected: _kind == k, onTap: () => setState(() => _kind = k)),
      ]),
      const SizedBox(height: 8),
      Text(_kind.hint, style: body(15, color: K.muted)),
      const SizedBox(height: 18),
      const FieldLabel('Name'),
      TextField(
        controller: _name,
        autofocus: !editing,
        textCapitalization: TextCapitalization.words,
        style: body(17),
        decoration: InputDecoration(
          hintText: switch (_kind) {
            AccountKind.bank => 'HDFC Savings',
            AccountKind.cash => 'Cash',
            AccountKind.wallet => 'Paytm wallet',
            AccountKind.card => 'ICICI Amazon Pay',
          },
        ),
      ),
      if (_kind != AccountKind.cash) ...[
        const SizedBox(height: 16),
        const FieldLabel('Last 4 digits (optional)'),
        TextField(
          controller: _last4,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          style: figure(17, weight: FontWeight.w400),
          decoration: const InputDecoration(hintText: '4321'),
        ),
      ],
      const SizedBox(height: 16),
      FieldLabel(card ? 'Amount due right now' : editing ? 'Starting balance' : 'Balance right now'),
      TextField(
        controller: _opening,
        keyboardType: rupeeKeyboard,
        inputFormatters: rupeeInput,
        style: figure(17, weight: FontWeight.w400),
        decoration: InputDecoration(hintText: '0', prefixText: '₹ ', prefixStyle: figure(17, weight: FontWeight.w400, color: K.muted)),
      ),
      if (editing) ...[
        const SizedBox(height: 8),
        Text('The balance before any transaction recorded in Karmify.', style: body(15, color: K.muted)),
      ],
      const SizedBox(height: 18),
      const FieldLabel('Colour'),
      Wrap(children: [
        for (var i = 0; i < K.avatars.length; i++)
          Semantics(
            selected: _color == i,
            child: Pressable(
              onTap: () => setState(() => _color = i),
              semanticLabel: 'Colour ${i + 1}',
              child: Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                child: AnimatedContainer(
                  duration: M.change,
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: K.avatar(i),
                    shape: BoxShape.circle,
                    border: Border.all(color: _color == i ? K.text : Colors.transparent, width: 2.5),
                  ),
                  child: _color == i ? const Icon(Icons.check_rounded, size: 20, color: K.ink) : null,
                ),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 24),
      KButton(editing ? 'Save changes' : 'Add account', look: Look.primary, big: true, wide: true, onTap: _save),
      if (editing) ...[
        const SizedBox(height: 6),
        Center(child: TextButton(onPressed: _remove, style: TextButton.styleFrom(foregroundColor: K.bad), child: const Text('Remove account'))),
      ],
    ]);
  }
}

enum MoneyMode { transfer, income }

/// Move money between your accounts, or record money coming in.
class MoneySheet extends StatefulWidget {
  const MoneySheet({super.key, required this.mode, this.accountId});
  final MoneyMode mode;
  final int? accountId;

  static Future<void> open(BuildContext context, MoneyMode mode, {int? accountId}) {
    if (StoreScope.read(context).activeAccounts.isEmpty) {
      return AccountEditor.open(context);
    }
    return showKSheet<void>(context, MoneySheet(mode: mode, accountId: accountId));
  }

  @override
  State<MoneySheet> createState() => _MoneySheetState();
}

class _MoneySheetState extends State<MoneySheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _from = TextEditingController();
  int? _a, _b; // transfer: from / to. income: _a is the account

  bool get _transfer => widget.mode == MoneyMode.transfer;

  @override
  void initState() {
    super.initState();
    final store = StoreScope.read(context);
    final ids = store.activeAccounts.map((a) => a.id!).toList();
    _a = widget.accountId ?? store.defaultAccountId;
    if (_transfer) {
      final cash = store.activeAccounts.where((a) => a.kind == AccountKind.cash && a.id != _a).map((a) => a.id).firstOrNull;
      _b = cash ?? ids.where((id) => id != _a).firstOrNull;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _from.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseRupees(_amount.text) ?? 0;
    if (amount <= 0) {
      toast(context, 'Enter an amount');
      return;
    }
    if (_a == null || (_transfer && (_b == null || _a == _b))) {
      toast(context, _transfer ? 'Pick two different accounts' : 'Pick an account');
      return;
    }
    final store = StoreScope.read(context);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (_transfer) {
      await store.transfer(from: _a!, to: _b!, amount: amount, note: _note.text);
    } else {
      await store.addIncome(accountId: _a!, amount: amount, from: _from.text, note: _note.text);
    }
    HapticFeedback.mediumImpact();
    nav.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(_transfer
            ? 'Moved ${inr(amount)} to ${store.account(_b)?.name}'
            : 'Added ${inr(amount)} to ${store.account(_a)?.name}'),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(_transfer ? 'Transfer' : 'Money in', style: display(28)),
      const SizedBox(height: 4),
      Text(
        _transfer ? 'Between your own accounts, like an ATM withdrawal or a card bill.' : 'Allowance, salary, a refund, or anything else that came in.',
        style: body(16, color: K.muted),
      ),
      const SizedBox(height: 8),
      AmountField(controller: _amount, autofocus: true, size: 56),
      const SizedBox(height: 12),
      FieldLabel(_transfer ? 'From' : 'Into'),
      AccountPicker(selected: _a, inset: 0, onChanged: (id) => setState(() {
            _a = id;
            if (_b == id) _b = null;
          })),
      const SizedBox(height: 16),
      if (_transfer) ...[
        const FieldLabel('To'),
        AccountPicker(selected: _b, inset: 0, exclude: _a, onChanged: (id) => setState(() => _b = id)),
      ] else ...[
        const FieldLabel('From (optional)'),
        TextField(controller: _from, textCapitalization: TextCapitalization.words, style: body(17), decoration: const InputDecoration(hintText: 'Home, office, a friend')),
      ],
      const SizedBox(height: 16),
      const FieldLabel('Note (optional)'),
      TextField(controller: _note, textCapitalization: TextCapitalization.sentences, style: body(17), decoration: InputDecoration(hintText: _transfer ? 'ATM' : 'Monthly allowance')),
      const SizedBox(height: 24),
      KButton(_transfer ? 'Move money' : 'Add money', look: Look.primary, big: true, wide: true, onTap: _save),
    ]);
  }
}

/// Opens the right thing for a transaction: the split editor for payments,
/// a small detail sheet for transfers and money in.
void openTxn(BuildContext context, Txn t) {
  if (t.isPayment && t.isDebit) {
    PaySheet.open(context, PaySheet.tag(t));
    return;
  }
  showKSheet<void>(context, _TxnDetail(txn: t));
}

class _TxnDetail extends StatelessWidget {
  const _TxnDetail({required this.txn});
  final Txn txn;
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.read(context);
    final t = txn;
    final from = store.account(t.accountId), to = store.account(t.toAccountId);
    Widget line(String k, String v) => DecoratedBox(
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: K.rule))),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(children: [
              Text(k, style: body(16, color: K.muted)),
              const SizedBox(width: 16),
              Expanded(child: Text(v, textAlign: TextAlign.right, style: body(16, weight: FontWeight.w600))),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t.isTransfer ? 'Transfer' : 'Money in', style: body(16, weight: FontWeight.w600, color: K.muted)),
      Align(
        alignment: Alignment.centerLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('${t.isTransfer ? '' : '+'}${inr(t.amount)}', style: display(52, weight: FontWeight.w800, color: t.isTransfer ? K.text : K.good)),
        ),
      ),
      const SizedBox(height: 8),
      if (t.isTransfer) ...[
        line('From', from?.label ?? 'Removed account'),
        line('To', to?.label ?? 'Removed account'),
      ] else ...[
        line('Into', from?.label ?? 'No account'),
        if (t.counterparty != null) line('From', t.counterparty!),
      ],
      if (t.note != null) line('Note', t.note!),
      line('When', '${dayLabel(t.at)}${t.hasTime ? ', ${clock(t.at)}' : ''}'),
      const SizedBox(height: 20),
      KButton('Delete', icon: Icons.delete_outline_rounded, wide: true, onTap: () async {
        final nav = Navigator.of(context);
        final ok = await confirmDelete(context);
        if (!ok) return;
        await store.deleteTxn(t);
        nav.pop();
      }),
    ]);
  }
}

Future<bool> confirmDelete(BuildContext context, {String what = 'this transaction'}) => askFirst(
      context,
      title: 'Delete $what?',
      text: 'Account balances and what people owe are updated. This can\'t be undone.',
      yes: 'Delete',
      danger: true,
    );
