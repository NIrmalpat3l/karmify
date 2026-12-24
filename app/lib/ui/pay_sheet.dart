import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/money.dart';
import '../core/note_parser.dart';
import '../data/models.dart';
import '../platform/scanner.dart';
import '../platform/upi.dart';
import 'accounts_screen.dart';
import 'done_screen.dart';
import 'theme.dart';
import 'upi_picker.dart';
import 'widgets.dart';

enum SheetMode { pay, tag }

/// Full-screen sheet used both to start a new payment and to tag one that
/// has no note yet.
class PaySheet extends StatefulWidget {
  const PaySheet.pay({super.key, this.scanOnOpen = false}) : txn = null, mode = SheetMode.pay;
  const PaySheet.tag(Txn this.txn, {super.key}) : mode = SheetMode.tag, scanOnOpen = false;
  final SheetMode mode;
  final Txn? txn;

  /// Open the QR scanner as soon as the sheet appears.
  final bool scanOnOpen;

  static Future<void> open(BuildContext context, PaySheet sheet) => Navigator.of(context).push(PageRouteBuilder(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => sheet,
        transitionsBuilder: (context, a, __, child) {
          if (reduceMotion(context)) return child;
          final curve = CurvedAnimation(parent: a, curve: const Cubic(.2, .9, .25, 1), reverseCurve: Curves.easeInCubic);
          return SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(curve), child: child);
        },
      ));

  @override
  State<PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<PaySheet> {
  late final _amount = TextEditingController(text: widget.txn == null ? '' : _rupees(widget.txn!.amount));
  late final _note = TextEditingController(text: widget.txn?.note ?? '');
  final _vpa = TextEditingController();
  final _payee = TextEditingController();
  final _noteFocus = FocusNode();
  final _amountFocus = FocusNode();
  bool _recordOnly = false;
  bool _busy = false;
  int? _accountId;
  bool _accountSet = false;
  UpiQr? _qr; // vendor read from a scanned QR

  bool get _tag => widget.mode == SheetMode.tag;

  static String _rupees(Paise p) => p % 100 == 0 ? '${p ~/ 100}' : (p / 100).toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    for (final c in [_amount, _note, _vpa, _payee]) {
      c.addListener(() => setState(() {}));
    }
    if (widget.scanOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 350), _scan));
    }
  }

  Future<void> _scan() async {
    String? raw;
    try {
      raw = await Scanner.scan();
    } on PlatformException catch (e) {
      if (mounted) {
        toast(context, e.code == 'DOWNLOADING'
            ? 'Getting the scanner ready. Try again in a few seconds.'
            : 'Scanner unavailable. Enter the UPI ID instead.');
      }
      return;
    }
    if (!mounted) return;
    if (raw == null) {
      if (_qr == null) _amountFocus.requestFocus();
      return;
    }
    final qr = parseUpiQr(raw);
    if (qr == null) {
      toast(context, 'That isn\'t a UPI payment QR');
      return;
    }
    setState(() {
      _qr = qr;
      _recordOnly = false;
      _vpa.text = qr.vpa;
      _payee.text = qr.name;
      if (qr.amount != null && qr.amount! > 0) _amount.text = _rupees(qr.amount!);
    });
    HapticFeedback.mediumImpact();
    (_paise > 0 ? _noteFocus : _amountFocus).requestFocus();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_accountSet) {
      _accountSet = true;
      _accountId = _tag ? widget.txn!.accountId : StoreScope.read(context).defaultAccountId;
    }
  }

  Future<void> _delete() async {
    final store = StoreScope.read(context);
    final nav = Navigator.of(context);
    if (!await confirmDelete(context, what: 'this payment')) return;
    await store.deleteTxn(widget.txn!);
    nav.pop();
  }

  @override
  void dispose() {
    for (final c in [_amount, _note, _vpa, _payee]) {
      c.dispose();
    }
    _noteFocus.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  Paise get _paise => widget.txn?.amount ?? parseRupees(_amount.text) ?? 0;

  String? get _problem {
    if (_paise <= 0) return 'Enter an amount';
    if (!_tag && !_recordOnly) {
      final v = _vpa.text.trim();
      if (!RegExp(r'^[\w.\-]{2,}@[a-zA-Z][\w]{1,}$').hasMatch(v)) return 'Enter a UPI ID like name@okaxis';
    }
    return null;
  }

  void _addPerson(String key) {
    var text = _note.text.trimRight();
    if (!text.contains('###')) text = '${text.isEmpty ? '' : '$text '}###';
    final after = text.substring(text.indexOf('###') + 3).toLowerCase().split(RegExp(r'\s+'));
    if (after.any((t) => t.split(':').first == key)) return;
    _note.text = '$text $key';
    _note.selection = TextSelection.collapsed(offset: _note.text.length);
  }

  Future<void> _submit() async {
    final problem = _problem;
    if (problem != null) {
      toast(context, problem);
      return;
    }
    setState(() => _busy = true);
    final store = StoreScope.read(context);
    final nav = Navigator.of(context);
    final note = _note.text.trim();
    try {
      if (_tag) {
        final t = await store.tag(widget.txn!.withAccount(_accountId), note);
        nav.pushReplacement(DoneScreen.route(t, label: 'Split saved'));
      } else if (_recordOnly) {
        final t = await store.recordManual(
          amount: _paise,
          note: note,
          payee: _payee.text.trim().isEmpty ? null : _payee.text.trim(),
          vpa: _vpa.text.trim().isEmpty ? null : _vpa.text.trim(),
          accountId: _accountId,
        );
        nav.pushReplacement(DoneScreen.route(t, label: 'Recorded'));
      } else {
        final vpa = _vpa.text.trim();
        final payee = _payee.text.trim().isEmpty ? vpa : _payee.text.trim();
        FocusScope.of(context).unfocus();
        final app = await UpiPicker.show(context, amount: _paise, payee: payee, lastUsed: store.lastUpiApp);
        if (app == null || !mounted) return;
        final r = await store.startUpiPayment(amount: _paise, note: note, payee: payee, vpa: vpa, app: app, accountId: _accountId);
        if (!mounted) return;
        switch (r.status) {
          case UpiStatus.success:
            nav.pushReplacement(DoneScreen.route(r.txn!, label: 'Paid with ${app.label}'));
          case UpiStatus.cancelled:
            toast(context, 'Payment cancelled. Nothing was saved.');
          case UpiStatus.failure:
            toast(context, '${app.label} says the payment failed. Nothing was saved.');
          case UpiStatus.submitted:
          case UpiStatus.unknown:
            if (r.txn != null) {
              nav.pushReplacement(DoneScreen.route(r.txn!, label: 'Paid and matched'));
            } else {
              nav.pop();
            }
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final parsed = parseNote(_note.text, _paise);
    final t = widget.txn;
    final cta = _tag
        ? 'Save split'
        : _recordOnly
            ? 'Record ${inr(_paise)}'
            : 'Pay ${inr(_paise)} with UPI app';

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Row(children: [
              Pressable(
                semanticLabel: 'Close',
                onTap: () => Navigator.pop(context),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: K.surface, shape: BoxShape.circle, border: Border.all(color: K.line)),
                  child: const Icon(Icons.close_rounded, size: 20, color: K.text),
                ),
              ),
              Expanded(child: Center(child: Text(_tag ? 'Edit payment' : 'New payment', style: display(17, weight: FontWeight.w700)))),
              if (_tag)
                RoundIconButton(icon: Icons.delete_outline_rounded, label: 'Delete payment', color: K.coral, onTap: _delete)
              else
                const SizedBox(width: 44),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              children: [
                if (t != null)
                  KCard(
                    radius: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: K.text, borderRadius: BorderRadius.circular(12)),
                        child: Text(t.party[0].toUpperCase(), style: display(18, color: K.bg)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(t.party, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600)),
                          Text(
                            [if (t.bank != null) '${t.bank} ••${t.account ?? ''}', relTime(t.at)].join(' · '),
                            style: mono(12, weight: FontWeight.w400, color: K.muted),
                          ),
                        ]),
                      ),
                      Text(t.source == 'app' ? 'via UPI app' : 'manual', style: body(12, color: K.muted)),
                    ]),
                  )
                else
                  Row(children: [
                    Expanded(
                      child: _SegButton(label: 'Pay with UPI app', on: !_recordOnly, onTap: () => setState(() => _recordOnly = false)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SegButton(label: 'Already paid', on: _recordOnly, onTap: () => setState(() => _recordOnly = true)),
                    ),
                  ]),
                const SizedBox(height: 8),
                // Amount
                Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
                  Text('₹', style: display(40, weight: FontWeight.w700, color: K.faint)),
                  const SizedBox(width: 4),
                  IntrinsicWidth(
                    child: TextField(
                      controller: _amount,
                      focusNode: _amountFocus,
                      readOnly: _tag,
                      autofocus: !_tag && !widget.scanOnOpen,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      style: display(60),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: '0',
                        hintStyle: display(60, color: K.line2),
                        isCollapsed: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onSubmitted: (_) => _noteFocus.requestFocus(),
                    ),
                  ),
                ]),
                if (!_tag && _qr != null && !_recordOnly) ...[
                  const SizedBox(height: 8),
                  _VendorCard(qr: _qr!, onRescan: _scan, onEdit: () => setState(() => _qr = null)),
                ] else if (!_tag) ...[
                  if (!_recordOnly) ...[
                    const SizedBox(height: 8),
                    Pill('Scan QR', style: PillStyle.ghost, icon: Icons.qr_code_scanner_rounded, expand: true, height: 52, onTap: _scan),
                    const SizedBox(height: 4),
                    Center(child: Text('or enter it yourself', style: body(12, color: K.faint))),
                  ],
                  const SizedBox(height: 8),
                  _Field(controller: _vpa, label: _recordOnly ? 'Paid to (UPI ID, optional)' : 'Pay to (UPI ID)', hint: 'shop@okaxis', mono: true),
                  const SizedBox(height: 12),
                  _Field(controller: _payee, label: 'Name (optional)', hint: 'Sharma Dhaba'),
                ],
                const SizedBox(height: 16),
                if (store.activeAccounts.isNotEmpty) ...[
                  SectionLabel(_recordOnly || _tag ? 'Paid from' : 'Paying from'),
                  AccountPicker(
                    selected: _accountId,
                    noneLabel: _tag && _accountId == null ? 'No account' : null,
                    onChanged: (id) => setState(() => _accountId = id),
                  ),
                  const SizedBox(height: 16),
                ] else if (!_tag) ...[
                  Pressable(
                    onTap: () async {
                      final id = await AccountEditor.open(context);
                      if (id != null && mounted) setState(() => _accountId = id);
                    },
                    semanticLabel: 'Add an account',
                    child: Row(children: [
                      const Icon(Icons.add_circle_outline_rounded, size: 18, color: K.lime),
                      const SizedBox(width: 8),
                      Text('Add an account to track what\'s left in it', style: body(13, weight: FontWeight.w500, color: K.lime)),
                    ]),
                  ),
                  const SizedBox(height: 16),
                ],
                _Field(
                  controller: _note,
                  focusNode: _noteFocus,
                  label: 'What & who',
                  hint: 'biryani night ### me karan priya',
                  mono: true,
                  autofocus: _tag,
                ),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(style: body(12, color: K.muted), children: [
                    const TextSpan(text: 'After '),
                    TextSpan(text: '###', style: mono(12, weight: FontWeight.w400)),
                    const TextSpan(text: ' list names. Use '),
                    TextSpan(text: 'name:120', style: mono(12, weight: FontWeight.w400)),
                    const TextSpan(text: ' for an exact amount.'),
                  ]),
                ),
                if (store.peopleList.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final p in [Person(meKey, 'me'), ...store.peopleList])
                      Pressable(
                        onTap: () => _addPerson(p.key),
                        semanticLabel: 'Add ${p.name}',
                        child: Container(
                          height: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: K.line2)),
                          child: Text('+ ${p.key == meKey ? 'me' : p.name}', style: body(13, weight: FontWeight.w500)),
                        ),
                      ),
                  ]),
                ],
                const SizedBox(height: 16),
                _Preview(parsed: parsed),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Pill(
              _busy ? 'Working…' : cta,
              onTap: _busy ? null : _submit,
              style: PillStyle.lime,
              height: 58,
              icon: Icons.arrow_forward_rounded,
              expand: true,
            ),
          ),
        ]),
      ),
    );
  }
}

/// The vendor read from a scanned QR.
class _VendorCard extends StatelessWidget {
  const _VendorCard({required this.qr, required this.onRescan, required this.onEdit});
  final UpiQr qr;
  final VoidCallback onRescan;
  final VoidCallback onEdit;
  @override
  Widget build(BuildContext context) => Rise(
        child: KCard(
          radius: 20,
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: K.lime, borderRadius: BorderRadius.circular(14)),
              child: Text(qr.name.isEmpty ? '?' : qr.name[0].toUpperCase(), style: display(20, color: K.bg)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(qr.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600))),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: K.chip, borderRadius: BorderRadius.circular(6)),
                    child: Text(qr.merchant ? 'Merchant' : 'Person', style: body(10, weight: FontWeight.w600, color: K.lime)),
                  ),
                ]),
                const SizedBox(height: 2),
                Text(qr.vpa, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(12, weight: FontWeight.w400, color: K.muted)),
              ]),
            ),
            IconButton(onPressed: onRescan, tooltip: 'Scan again', icon: const Icon(Icons.qr_code_scanner_rounded, color: K.text, size: 20)),
            IconButton(onPressed: onEdit, tooltip: 'Enter manually', icon: const Icon(Icons.edit_outlined, color: K.muted, size: 20)),
          ]),
        ),
      );
}

class _SegButton extends StatelessWidget {
  const _SegButton({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        selected: on,
        child: Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? K.text : K.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: on ? K.text : K.line),
            ),
            child: Text(label, style: body(13, weight: FontWeight.w600, color: on ? K.bg : K.text)),
          ),
        ),
      );
}

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.label, required this.hint, this.mono = false, this.focusNode, this.autofocus = false});
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool mono;
  final FocusNode? focusNode;
  final bool autofocus;
  @override
  Widget build(BuildContext context) {
    final style = mono ? monoStyle(14) : body(15);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionLabel(label),
      TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        autocorrect: false,
        enableSuggestions: !mono,
        style: style,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: style.copyWith(color: K.faint),
          filled: true,
          fillColor: K.surface,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: K.line2)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: K.lime)),
        ),
      ),
    ]);
  }
}

TextStyle monoStyle(double size) => mono(size, weight: FontWeight.w400);

class _Preview extends StatelessWidget {
  const _Preview({required this.parsed});
  final ParsedNote parsed;
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return KCard(
      radius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(parsed.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600))),
          Text(parsed.personal ? 'Just you' : 'Split ${parsed.shares.length} ways', style: body(12, color: K.muted)),
        ]),
        const SizedBox(height: 12),
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final s in parsed.shares)
              _Chip(
                key: ValueKey(s.person),
                person: s.person == meKey ? Person(meKey, 'You') : store.person(s.person),
                amount: s.paise,
                isNew: s.person != meKey && !store.people.containsKey(s.person),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        const _Dashed(),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Text('Comes back to you', style: body(13, color: K.muted))),
          Text(inr(parsed.owedToMe), style: mono(13, color: K.lime)),
        ]),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.person, required this.amount, required this.isNew});
  final Person person;
  final Paise amount;
  final bool isNew;
  @override
  Widget build(BuildContext context) {
    final chip = Container(
      height: 32,
      padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
      decoration: BoxDecoration(color: K.chip, borderRadius: BorderRadius.circular(16)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Avatar(person, size: 24),
        const SizedBox(width: 6),
        Text(person.name, style: body(13)),
        const SizedBox(width: 6),
        Text(inr(amount), style: mono(13, weight: FontWeight.w400, color: K.muted)),
        if (isNew) ...[const SizedBox(width: 6), Text('new', style: body(11, weight: FontWeight.w600, color: K.lime))],
      ]),
    );
    if (reduceMotion(context)) return chip;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.4, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.elasticOut,
      builder: (_, v, child) => Transform.scale(scale: v, child: Opacity(opacity: ((v - 0.4) / 0.6).clamp(0, 1), child: child)),
      child: chip,
    );
  }
}

class _Dashed extends StatelessWidget {
  const _Dashed();
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, c) => Row(
          children: List.generate(
            (c.maxWidth / 6).floor(),
            (i) => Container(width: 3, height: 1, margin: const EdgeInsets.only(right: 3), color: K.line2),
          ),
        ),
      );
}
