import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ledger.dart';
import '../core/money.dart';
import '../data/models.dart';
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
  const AccountBadge(this.account, {super.key, this.size = 44});
  final Account account;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: K.avatar(account.color), borderRadius: BorderRadius.circular(size * 0.32)),
        child: Icon(accountIcon(account.kind), size: size * 0.48, color: K.bg),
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
    var i = 0;
    Duration next() => stagger(i++, stepMs: 60);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      children: [
        Rise(
          delay: next(),
          child: Row(children: [
            Expanded(child: Text('Accounts', style: display(30))),
            RoundIconButton(icon: Icons.settings_outlined, label: 'Settings', onTap: () => Navigator.push(context, SettingsScreen.route())),
          ]),
        ),
        const SizedBox(height: 18),
        if (active.isEmpty)
          Rise(
            delay: next(),
            child: KCard(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Where is your money?', style: display(24, weight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(
                  'Add your bank accounts, cash and wallets. Each payment then comes out of one, so you always know what\'s left in each.',
                  style: body(14, color: K.muted, height: 1.45),
                ),
                const SizedBox(height: 16),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  Pill('Add an account', style: PillStyle.lime, icon: Icons.add_rounded, onTap: () => AccountEditor.open(context)),
                  Pill('Import a statement', style: PillStyle.ghost, icon: Icons.upload_file_rounded, onTap: () => Navigator.push(context, ImportScreen.route())),
                ]),
              ]),
            ),
          )
        else ...[
          Rise(delay: next(), child: const _TotalCard()),
          const SizedBox(height: 12),
          Rise(
            delay: next(),
            child: Row(children: [
              Expanded(
                child: Pill('Transfer', style: PillStyle.ghost, icon: Icons.swap_horiz_rounded, expand: true, onTap: active.length < 2
                    ? () => toast(context, 'Add a second account to move money between them')
                    : () => MoneySheet.open(context, MoneyMode.transfer)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Pill('Money in', style: PillStyle.ghost, icon: Icons.south_west_rounded, expand: true, onTap: () => MoneySheet.open(context, MoneyMode.income)),
              ),
            ]),
          ),
          const SizedBox(height: 8),
          Rise(
            delay: next(),
            child: Pill('Import a statement', style: PillStyle.ghost, icon: Icons.upload_file_rounded, expand: true, onTap: () => Navigator.push(context, ImportScreen.route())),
          ),
          for (final kind in AccountKind.values)
            if (active.any((a) => a.kind == kind)) ...[
              const SizedBox(height: 22),
              Rise(
                delay: next(),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SectionLabel(kind == AccountKind.card ? 'Credit cards' : kind == AccountKind.cash ? 'Cash' : '${kind.label}s'),
                  KCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Column(children: [
                      for (final (j, a) in active.where((a) => a.kind == kind).indexed)
                        _AccountRow(account: a, balance: bal[a.id] ?? 0, first: j == 0),
                    ]),
                  ),
                ]),
              ),
            ],
          const SizedBox(height: 16),
          Rise(
            delay: next(),
            child: Pill('Add account', style: PillStyle.ghost, icon: Icons.add_rounded, expand: true, onTap: () => AccountEditor.open(context)),
          ),
        ],
        if (archived.isNotEmpty) ...[
          const SizedBox(height: 26),
          const SectionLabel('Archived'),
          for (final a in archived)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Opacity(opacity: .5, child: AccountBadge(a, size: 36)),
                const SizedBox(width: 12),
                Expanded(child: Text(a.label, style: body(14, color: K.muted))),
                TextButton(
                  onPressed: () => store.restoreAccount(a),
                  child: Text('Restore', style: body(13, weight: FontWeight.w600, color: K.lime)),
                ),
              ]),
            ),
        ],
      ],
    );
  }
}

class _TotalCard extends StatelessWidget {
  const _TotalCard();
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
    final n = store.activeAccounts.length;
    return KCard(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Total balance', style: body(14, weight: FontWeight.w600, color: K.muted))),
          Text('$n ${n == 1 ? 'account' : 'accounts'}', style: mono(12, weight: FontWeight.w400, color: K.muted)),
        ]),
        const SizedBox(height: 10),
        TweenAnimationBuilder<int>(
          tween: IntTween(begin: reduceMotion(context) ? total : 0, end: total),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (_, v, __) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text('${v < 0 ? '−' : ''}${inr(v - v % 100)}', style: display(48, color: v < 0 ? K.coral : K.text)),
          ),
        ),
        const SizedBox(height: 14),
        Container(height: 1, color: K.line),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: Row(children: [
              const Icon(Icons.south_west_rounded, size: 14, color: K.blue),
              const SizedBox(width: 6),
              Flexible(child: Text('In ${inr(inflow)}', overflow: TextOverflow.ellipsis, style: mono(13, color: K.blue))),
            ]),
          ),
          Expanded(
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              const Icon(Icons.north_east_rounded, size: 14, color: K.text),
              const SizedBox(width: 6),
              Flexible(child: Text('Out ${inr(outflow)}', overflow: TextOverflow.ellipsis, style: mono(13))),
            ]),
          ),
        ]),
        const SizedBox(height: 4),
        Text('This month, not counting transfers', style: body(11, color: K.faint)),
      ]),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.account, required this.balance, required this.first});
  final Account account;
  final Paise balance;
  final bool first;
  @override
  Widget build(BuildContext context) {
    final card = account.kind == AccountKind.card;
    final (label, color) = card
        ? (balance < 0 ? ('due', K.coral) : ('no dues', K.muted))
        : (balance < 0 ? ('overdrawn', K.coral) : ('', K.muted));
    return Pressable(
      onTap: () => Navigator.push(context, AccountScreen.route(account.id!)),
      semanticLabel: '${account.label}, ${inr(balance)}',
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: first ? Colors.transparent : K.row))),
        child: Row(children: [
          AccountBadge(account, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(account.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600)),
              if (account.last4 != null && account.last4!.isNotEmpty)
                Text('••${account.last4}', style: mono(12, weight: FontWeight.w400, color: K.muted)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text('${balance < 0 ? '−' : ''}${inr(balance)}', key: ValueKey(balance), style: mono(15, color: balance < 0 ? K.coral : K.text)),
            ),
            if (label.isNotEmpty) Text(label, style: body(11, color: color)),
          ]),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right_rounded, size: 18, color: K.faint),
        ]),
      ),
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
    final tint = K.avatar(a.color);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Row(children: [
              RoundIconButton(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.pop(context)),
              const Spacer(),
              RoundIconButton(icon: Icons.edit_outlined, label: 'Edit account', onTap: () => AccountEditor.open(context, account: a)),
            ]),
            const SizedBox(height: 18),
            Rise(
              child: Container(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
                decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(28)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(accountIcon(a.kind), size: 18, color: K.bg),
                    const SizedBox(width: 8),
                    Expanded(child: Text(a.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600, color: K.bg))),
                    Text(a.kind.label, style: mono(12, weight: FontWeight.w400, color: K.bg)),
                  ]),
                  const SizedBox(height: 12),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text('${balance < 0 ? '−' : ''}${inr(balance)}', style: display(48, color: K.bg)),
                  ),
                  if (a.kind == AccountKind.card)
                    Text(balance < 0 ? 'Due on this card' : 'Nothing due', style: body(13, weight: FontWeight.w500, color: K.bg)),
                  const SizedBox(height: 12),
                  Container(height: 1, color: K.bg.withValues(alpha: .15)),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: Text('In ${inr(flow.inflow)}', style: mono(13, color: K.bg))),
                    Text('Out ${inr(flow.outflow)}', style: mono(13, color: K.bg)),
                  ]),
                  Text('This month', style: body(11, color: K.bg.withValues(alpha: .7))),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Rise(
              delay: stagger(1, stepMs: 60),
              child: Row(children: [
                Expanded(
                  child: Pill('Transfer', style: PillStyle.ghost, icon: Icons.swap_horiz_rounded, expand: true, onTap: store.activeAccounts.length < 2
                      ? () => toast(context, 'Add a second account to move money between them')
                      : () => MoneySheet.open(context, MoneyMode.transfer, accountId: accountId)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Pill('Money in', style: PillStyle.ghost, icon: Icons.south_west_rounded, expand: true, onTap: () => MoneySheet.open(context, MoneyMode.income, accountId: accountId)),
                ),
              ]),
            ),
            const SizedBox(height: 22),
            Text('Transactions', style: display(20, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            if (txns.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(child: Text('Nothing in this account yet', style: body(14, color: K.muted))),
              ),
            Rise(
              delay: stagger(2, stepMs: 60),
              child: TxnDayList(txns, viewingAccount: accountId, onTap: (t) => openTxn(context, t)),
            ),
            const SizedBox(height: 10),
            Text('Started with ${a.opening < 0 ? '−' : ''}${inr(a.opening)}', style: body(12, color: K.faint)),
          ],
        ),
      ),
    );
  }
}

class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.label, required this.onTap, this.color = K.text});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: Pressable(
          semanticLabel: label,
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: K.surface, shape: BoxShape.circle, border: Border.all(color: K.line)),
            child: Icon(icon, size: 20, color: color),
          ),
        ),
      );
}

/// A swipeable row of mini account cards. The chosen one lights up in its
/// colour. With [noneLabel], one more card stands for "no account".
class AccountPicker extends StatefulWidget {
  const AccountPicker({super.key, required this.selected, required this.onChanged, this.noneLabel, this.exclude, this.hide = const {}});
  final int? selected;
  final Set<AccountKind> hide; // kinds that can't be used here
  final ValueChanged<int?> onChanged;
  final String? noneLabel;
  final int? exclude;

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

    Widget card({required bool on, required VoidCallback onTap, required Color tint, required IconData icon, required String title, String? sub, Key? key}) =>
        Padding(
          key: key,
          padding: const EdgeInsets.only(right: 10),
          child: Semantics(
            selected: on,
            child: Pressable(
              semanticLabel: title,
              onTap: () {
                HapticFeedback.selectionClick();
                onTap();
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: 148,
                height: 96,
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                decoration: BoxDecoration(
                  color: on ? tint : K.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: on ? tint : K.line2),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(color: on ? K.bg.withValues(alpha: .12) : tint, borderRadius: BorderRadius.circular(9)),
                      child: Icon(icon, size: 16, color: K.bg),
                    ),
                    const Spacer(),
                    AnimatedScale(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutBack,
                      scale: on ? 1 : 0,
                      child: const Icon(Icons.check_circle_rounded, size: 20, color: K.bg),
                    ),
                  ]),
                  const Spacer(),
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w700, color: on ? K.bg : K.text)),
                  if (sub != null)
                    Text(sub, maxLines: 1, style: mono(12, weight: FontWeight.w500, color: on ? K.bg.withValues(alpha: .75) : K.muted)),
                ]),
              ),
            ),
          ),
        );

    return SizedBox(
      height: 96,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        children: [
          for (final a in accounts)
            card(
              key: a.id == widget.selected ? _selectedKey : null,
              on: a.id == widget.selected,
              onTap: () => widget.onChanged(a.id),
              tint: K.avatar(a.color),
              icon: accountIcon(a.kind),
              title: a.last4 == null || a.last4!.isEmpty ? a.name : '${a.name} ••${a.last4}',
              sub: '${(bal[a.id] ?? 0) < 0 ? '−' : ''}${inr(bal[a.id] ?? 0)}',
            ),
          if (widget.noneLabel != null)
            card(
              key: widget.selected == null ? _selectedKey : null,
              on: widget.selected == null,
              onTap: () => widget.onChanged(null),
              tint: K.muted,
              icon: Icons.block_rounded,
              title: widget.noneLabel!,
            ),
        ],
      ),
    );
  }
}

InputDecoration _dec(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: body(15, color: K.faint),
      filled: true,
      fillColor: K.bg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: K.line2)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: K.lime)),
    );

Future<T?> _sheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: K.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: SafeArea(
          child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 16), child: child),
        ),
      ),
    );

Widget _grabber() => Center(
      child: Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 16), decoration: BoxDecoration(color: K.line2, borderRadius: BorderRadius.circular(2))),
    );

/// Add or edit an account.
class AccountEditor extends StatefulWidget {
  const AccountEditor({super.key, this.account});
  final Account? account;

  static Future<int?> open(BuildContext context, {Account? account}) => _sheet<int>(context, AccountEditor(account: account));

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
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(used ? 'Archive ${a.name}?' : 'Delete ${a.name}?', style: display(20, weight: FontWeight.w700)),
        content: Text(
          used
              ? 'It has transactions, so it will be hidden and its history kept. You can restore it from the Accounts tab.'
              : 'It has no transactions. This removes it.',
          style: body(14, color: K.muted, height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Cancel', style: body(14, color: K.muted))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(used ? 'Archive' : 'Delete', style: body(14, weight: FontWeight.w700, color: K.coral))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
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
      _grabber(),
      Text(editing ? 'Edit account' : 'New account', style: display(24, weight: FontWeight.w700)),
      const SizedBox(height: 18),
      const SectionLabel('Type'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final k in AccountKind.values)
          Pressable(
            onTap: () => setState(() => _kind = k),
            semanticLabel: k.label,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: _kind == k ? K.text : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _kind == k ? K.text : K.line2),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(accountIcon(k), size: 16, color: _kind == k ? K.bg : K.text),
                const SizedBox(width: 6),
                Text(k.label, style: body(13, weight: FontWeight.w600, color: _kind == k ? K.bg : K.text)),
              ]),
            ),
          ),
      ]),
      const SizedBox(height: 6),
      Text(_kind.hint, style: body(12, color: K.muted)),
      const SizedBox(height: 16),
      const SectionLabel('Name'),
      TextField(
        controller: _name,
        autofocus: !editing,
        textCapitalization: TextCapitalization.words,
        style: body(15),
        decoration: _dec(switch (_kind) {
          AccountKind.bank => 'HDFC Savings',
          AccountKind.cash => 'Cash',
          AccountKind.wallet => 'Paytm wallet',
          AccountKind.card => 'ICICI Amazon Pay',
        }),
      ),
      if (_kind != AccountKind.cash) ...[
        const SizedBox(height: 14),
        const SectionLabel('Last 4 digits (optional)'),
        TextField(
          controller: _last4,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          style: mono(15, weight: FontWeight.w400),
          decoration: _dec('4321'),
        ),
      ],
      const SizedBox(height: 14),
      SectionLabel(card ? 'Amount due right now (₹)' : editing ? 'Starting balance (₹)' : 'Balance right now (₹)'),
      TextField(
        controller: _opening,
        keyboardType: rupeeKeyboard,
        inputFormatters: rupeeInput,
        style: mono(15, weight: FontWeight.w400),
        decoration: _dec('0'),
      ),
      if (editing) ...[
        const SizedBox(height: 6),
        Text('The balance before any transaction recorded in Karmify.', style: body(12, color: K.muted)),
      ],
      const SizedBox(height: 16),
      const SectionLabel('Colour'),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (var i = 0; i < K.avatars.length; i++)
          Pressable(
            onTap: () => setState(() => _color = i),
            semanticLabel: 'Colour ${i + 1}',
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: K.avatar(i),
                shape: BoxShape.circle,
                border: Border.all(color: _color == i ? K.text : Colors.transparent, width: 3),
              ),
              child: _color == i ? const Icon(Icons.check_rounded, size: 18, color: K.bg) : null,
            ),
          ),
      ]),
      const SizedBox(height: 22),
      Pill(editing ? 'Save changes' : 'Add account', style: PillStyle.lime, height: 56, expand: true, onTap: _save),
      if (editing) ...[
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: _remove,
            child: Text('Remove account', style: body(14, weight: FontWeight.w600, color: K.coral)),
          ),
        ),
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
    return _sheet<void>(context, MoneySheet(mode: mode, accountId: accountId));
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
      _grabber(),
      Text(_transfer ? 'Transfer' : 'Money in', style: display(24, weight: FontWeight.w700)),
      const SizedBox(height: 4),
      Text(
        _transfer ? 'Between your own accounts, like an ATM withdrawal or a card bill.' : 'Allowance, salary, a refund, or anything else that came in.',
        style: body(13, color: K.muted),
      ),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('₹', style: display(36, weight: FontWeight.w700, color: K.faint)),
        const SizedBox(width: 4),
        IntrinsicWidth(
          child: TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: rupeeKeyboard,
            inputFormatters: rupeeInput,
            style: display(52),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: '0',
              hintStyle: display(52, color: K.line2),
              isCollapsed: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      SectionLabel(_transfer ? 'From' : 'Into'),
      AccountPicker(selected: _a, onChanged: (id) => setState(() {
            _a = id;
            if (_b == id) _b = null;
          })),
      if (_transfer) ...[
        const SizedBox(height: 14),
        const SectionLabel('To'),
        AccountPicker(selected: _b, exclude: _a, onChanged: (id) => setState(() => _b = id)),
      ] else ...[
        const SizedBox(height: 14),
        const SectionLabel('From (optional)'),
        TextField(controller: _from, textCapitalization: TextCapitalization.words, style: body(15), decoration: _dec('Home, office, a friend')),
      ],
      const SizedBox(height: 14),
      const SectionLabel('Note (optional)'),
      TextField(controller: _note, textCapitalization: TextCapitalization.sentences, style: body(15), decoration: _dec(_transfer ? 'ATM' : 'Monthly allowance')),
      const SizedBox(height: 22),
      Pill(_transfer ? 'Move money' : 'Add money', style: PillStyle.lime, height: 56, expand: true, icon: Icons.arrow_forward_rounded, onTap: _save),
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
  _sheet<void>(context, _TxnDetail(txn: t));
}

class _TxnDetail extends StatelessWidget {
  const _TxnDetail({required this.txn});
  final Txn txn;
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.read(context);
    final t = txn;
    final from = store.account(t.accountId), to = store.account(t.toAccountId);
    Widget line(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Expanded(child: Text(k, style: body(14, color: K.muted))),
            Flexible(child: Text(v, textAlign: TextAlign.right, style: body(14, weight: FontWeight.w600))),
          ]),
        );
    final d = t.at;
    final when = '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}, '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _grabber(),
      Text(t.isTransfer ? 'Transfer' : 'Money in', style: body(13, weight: FontWeight.w600, color: t.isTransfer ? K.muted : K.blue)),
      const SizedBox(height: 4),
      Text('${t.isTransfer ? '' : '+'}${inr(t.amount)}', style: display(44, color: t.isTransfer ? K.text : K.blue)),
      const SizedBox(height: 12),
      if (t.isTransfer) ...[
        line('From', from?.label ?? 'Removed account'),
        line('To', to?.label ?? 'Removed account'),
      ] else ...[
        line('Into', from?.label ?? 'No account'),
        if (t.counterparty != null) line('From', t.counterparty!),
      ],
      if (t.note != null) line('Note', t.note!),
      line('When', when),
      const SizedBox(height: 16),
      Pill('Delete', style: PillStyle.ghost, icon: Icons.delete_outline_rounded, expand: true, onTap: () async {
        final nav = Navigator.of(context);
        final ok = await confirmDelete(context);
        if (!ok) return;
        await store.deleteTxn(t);
        nav.pop();
      }),
    ]);
  }
}

Future<bool> confirmDelete(BuildContext context, {String what = 'this transaction'}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete $what?', style: display(20, weight: FontWeight.w700)),
        content: Text('Account balances and what people owe are updated. This cannot be undone.', style: body(14, color: K.muted, height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Cancel', style: body(14, color: K.muted))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Delete', style: body(14, weight: FontWeight.w700, color: K.coral))),
        ],
      ),
    ) ??
    false;
