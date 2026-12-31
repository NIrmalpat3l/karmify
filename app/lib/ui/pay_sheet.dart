import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/categories.dart';
import '../core/guess.dart';
import '../core/money.dart';
import '../core/narration.dart';
import '../core/note_parser.dart';
import '../core/receipt_parser.dart';
import '../data/ask_model.dart';
import '../data/models.dart';
import '../platform/phone_model.dart';
import '../platform/upi.dart';
import 'accounts_screen.dart';
import 'category_ui.dart';
import 'done_screen.dart';
import 'pay_request_screen.dart';
import 'scan_screen.dart';
import 'theme.dart';
import 'upi_picker.dart';
import 'waiting_screen.dart';
import 'widgets.dart';

enum SheetMode { pay, tag }

/// Full-screen sheet used both to start a new payment and to tag one that
/// has no note yet.
class PaySheet extends StatefulWidget {
  const PaySheet.pay({super.key, this.scanOnOpen = false, this.alreadyPaid = false})
      : txn = null, mode = SheetMode.pay, receipt = null, pending = null, request = null, byHand = false;

  /// Typing in a payment you made elsewhere, or in cash.
  const PaySheet.add({super.key})
      : txn = null, mode = SheetMode.pay, scanOnOpen = false, alreadyPaid = true, receipt = null, pending = null, request = null, byHand = true;
  const PaySheet.tag(Txn this.txn, {super.key})
      : mode = SheetMode.tag, byHand = false, scanOnOpen = false, alreadyPaid = false, receipt = null, pending = null, request = null;

  /// A payment read from a shared receipt. [pending] is the payment started
  /// from Karmify that it belongs to, whose note and people are kept.
  const PaySheet.receipt(Receipt this.receipt, {super.key, this.pending})
      : mode = SheetMode.pay, txn = null, scanOnOpen = false, alreadyPaid = true, request = null, byHand = false;

  /// A payment another app's checkout asks for.
  const PaySheet.request(PayRequest this.request, {super.key})
      : mode = SheetMode.pay, txn = null, scanOnOpen = false, alreadyPaid = false, receipt = null, pending = null, byHand = false;
  final SheetMode mode;
  final Txn? txn;
  final Receipt? receipt;
  final PendingPayment? pending;
  final PayRequest? request;

  /// Only for typing one in: nothing about paying is shown.
  final bool byHand;

  /// Start on "Already paid".
  final bool alreadyPaid;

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
  late final Paise? _known = widget.txn?.amount ?? widget.pending?.amount ?? widget.receipt?.amount;
  late final _amount = TextEditingController(text: _known == null ? '' : _rupees(_known));
  late final _draft = draftFromNote(widget.txn?.note ?? widget.pending?.note ?? '');
  late final _desc = TextEditingController(text: _draft.description.isEmpty ? _fromBank : _draft.description);

  /// What you typed in the UPI app, for a payment from a statement.
  String get _fromBank {
    final t = widget.txn;
    if (t == null || t.tagged || t.narration == null) return '';
    return StoreScope.read(context).guesser.namesIn(readNarration(t.narration!).note).about;
  }

  late final List<String> _with = _draft.people.isEmpty ? [meKey] : [..._draft.people];
  late final Map<String, TextEditingController> _fixed = {
    for (final e in _draft.fixed.entries) e.key: TextEditingController(text: _rupees(e.value)),
  };
  late bool _custom = _draft.fixed.isNotEmpty;

  /// Who this was for the last times, or whose names are in the UPI note.
  /// Offered until you choose people yourself.
  Guess? get _usual {
    if (_with.length != 1 || _with.single != meKey || _draft.people.isNotEmpty || (widget.txn?.tagged ?? false)) return null;
    final t = widget.txn;
    final payee = _payee.text.isEmpty ? (_qr?.name ?? t?.counterparty) : _payee.text;
    final vpa = _vpa.text.isEmpty ? t?.vpa : _vpa.text;
    final note = t?.narration == null ? null : readNarration(t!.narration!).note;
    final g = _guesser.guess(at: t?.at ?? _at, amount: _paise, payee: payee, vpa: vpa, note: note);
    if (g != null) return g.people.every((k) => k == meKey) ? null : g;
    final ai = _ai;
    return ai == null || _aiFor != _aiKey || (ai.people.every((k) => k == meKey) && (ai.about.isEmpty || _desc.text.trim().isNotEmpty)) ? null : ai;
  }

  late final Guesser _guesser = StoreScope.read(context).guesser;

  // ---------- the phone's AI model ----------

  Guess? _ai;
  String? _aiFor;
  ModelStatus? _model;
  Timer? _soon;

  String get _aiPayee => (widget.txn?.counterparty ?? _payee.text).trim();
  String get _aiKey => '${_aiPayee.toLowerCase()}|$_paise';

  /// Asks the model once you stop typing, if your past payments say nothing.
  void _askSoon() {
    if ((!_tag && !_recordOnly) || (widget.txn?.tagged ?? false) || _model == ModelStatus.none) return;
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 700), _askModel);
  }

  Future<void> _askModel() async {
    final key = _aiKey, t = widget.txn;
    if (!mounted || _aiPayee.length < 3 || _paise <= 0 || _aiFor == key) return;
    if (_guesser.guess(at: t?.at ?? _at, amount: _paise, payee: _aiPayee, vpa: t?.vpa) != null) return;
    _model ??= await PhoneModel.status();
    if (_model != ModelStatus.ready || !mounted) return;
    try {
      final a = await askModel(_guesser, at: t?.at ?? _at, amount: _paise, payee: _aiPayee, note: t?.narration == null ? null : readNarration(t!.narration!).note);
      if (!mounted) return;
      setState(() {
        _aiFor = key;
        _ai = a == null ? null : Guess(people: a.people ?? const [], about: a.about ?? '', category: a.category ?? _guess, sure: .5, why: 'AI guess', from: GuessFrom.model);
      });
    } on PlatformException {
      // Busy, or used too much for now. You can still pick.
    }
  }

  // ---------- typing one in ----------

  DateTime? _day; // null: today, now
  DateTime get _at => _day ?? DateTime.now();

  Future<void> _pickDay() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _day ?? now, firstDate: DateTime(now.year - 5), lastDate: now, helpText: 'When did you pay?');
    if (d != null && mounted) _setDay(d);
  }

  void _setDay(DateTime d) {
    final now = DateTime.now();
    setState(() => _day = d.year == now.year && d.month == now.month && d.day == now.day ? null : DateTime(d.year, d.month, d.day));
  }

  /// Places you paid before that fit what you typed, the usual ones first.
  List<Txn> get _payees {
    final typed = _payee.text.trim().toLowerCase();
    final last = <String, Txn>{}, times = <String, int>{};
    for (final t in StoreScope.read(context).txns) {
      final name = t.counterparty?.toLowerCase();
      if (!t.isPayment || !t.isDebit || name == null || !name.contains(typed)) continue;
      last.putIfAbsent(name, () => t);
      times[name] = (times[name] ?? 0) + 1;
    }
    if (last.containsKey(typed)) return const [];
    return (last.keys.toList()..sort((a, b) => times[b]!.compareTo(times[a]!))).take(4).map((n) => last[n]!).toList();
  }

  void _paidTo(Txn t) {
    HapticFeedback.selectionClick();
    _payee.text = t.counterparty!;
    _vpa.text = t.vpa ?? '';
    final g = _usual;
    if (g != null && g.fills) _useUsual(g);
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _useUsual(Guess g) => setState(() {
        HapticFeedback.selectionClick();
        if (g.people.isNotEmpty) {
          _with
            ..clear()
            ..addAll(g.people);
        }
        if (_desc.text.trim().isEmpty) _desc.text = g.about;
        if (g.category != SpendCategory.other && g.category != _guess) _picked ??= g.category;
      });

  /// The category you picked; null while Karmify's guess is used.
  late SpendCategory? _picked = widget.txn?.category ?? widget.pending?.category;

  SpendCategory get _guess => guessCategory(
        description: _desc.text,
        payee: _payee.text.isEmpty ? (_qr?.name ?? widget.txn?.counterparty) : _payee.text,
        vpa: _vpa.text.isEmpty ? widget.txn?.vpa : _vpa.text,
        mcc: _qr?.mcc,
      );
  SpendCategory get _category => _picked ?? _guess;
  late final _vpa = TextEditingController(text: widget.receipt?.vpa ?? widget.pending?.vpa ?? '');
  late final _payee = TextEditingController(text: widget.receipt?.payee ?? widget.pending?.payee ?? '');
  final _noteFocus = FocusNode();
  final _amountFocus = FocusNode();
  late bool _recordOnly = widget.alreadyPaid;
  late bool _editPayee = widget.receipt != null && _payee.text.isEmpty;
  bool _busy = false;
  bool _hasPersonApp = false;
  int? _accountId;
  bool _accountSet = false;
  UpiQr? _qr; // vendor read from a scanned QR, or the app that asks to be paid

  bool get _tag => widget.mode == SheetMode.tag;

  /// Paying a person now, rather than a shop or something already paid.
  bool get _toPerson => !_tag && !_recordOnly && widget.request == null && !(_qr != null && _shop && _qr!.vpa == _vpa.text.trim());

  /// Some shops' QRs look just like a person's, so you can say which it is.
  bool get _shop => _qr!.merchant || StoreScope.read(context).isShop(_qr!.vpa);

  /// The QR names its own amount, and the payment app will ask for exactly that.
  bool get _amountSet => !_tag && !_recordOnly && (_qr?.amount ?? 0) > 0 && _qr!.vpa == _vpa.text.trim();

  /// UPI can't pay from cash, and a credit card can only pay shops.
  Set<AccountKind> get _hidden => _tag || _recordOnly
      ? const {}
      : {AccountKind.cash, if (_toPerson) AccountKind.card};

  /// The chosen account, or the first usable one if that kind can't pay here.
  int? get _account {
    final store = StoreScope.read(context);
    final a = store.account(_accountId);
    if (a == null || !_hidden.contains(a.kind)) return _accountId;
    return store.activeAccounts.where((x) => !_hidden.contains(x.kind)).firstOrNull?.id;
  }

  static String _rupees(Paise p) => p % 100 == 0 ? '${p ~/ 100}' : (p / 100).toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    if (widget.request case final r?) _useQr(parseUpiQr(r.link)!);
    _noteFocus.addListener(() {
      if (!_noteFocus.hasFocus) _readNames();
    });
    for (final c in [_amount, _vpa, _payee]) {
      c.addListener(() {
        setState(() {});
        if (c != _vpa) _askSoon();
      });
    }
    if (_tag) _askSoon();
    for (final c in _fixed.values) {
      c.addListener(() => setState(() {}));
    }
    _desc.addListener(() => setState(() {}));
    if (!_tag) {
      Upi.personApp().then((a) {
        if (mounted && a != null) setState(() => _hasPersonApp = true);
      }, onError: (_) {});
    }
    if (widget.scanOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 350), () {
            if (mounted) _scan();
          }));
    }
  }

  Future<void> _scan() async {
    final raw = await ScanScreen.open(context);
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
    setState(() => _useQr(qr));
    HapticFeedback.mediumImpact();
    (_paise > 0 ? _noteFocus : _amountFocus).requestFocus();
  }

  void _useQr(UpiQr qr) {
    _qr = qr;
    _recordOnly = false;
    _vpa.text = qr.vpa;
    _payee.text = qr.name;
    if (qr.amount != null && qr.amount! > 0) _amount.text = _rupees(qr.amount!);
  }

  void _close() => widget.request == null ? Navigator.pop(context) : Upi.finishRequest();

  /// Closes the editor when its payment is removed, for example because its
  /// receipt says it failed.
  void _closeIfGone() {
    final store = StoreScope.of(context);
    if (!_tag || store.txns.any((t) => t.id == widget.txn!.id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final route = mounted ? ModalRoute.of(context) : null;
      if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _closeIfGone();
    if (!_accountSet) {
      _accountSet = true;
      final store = StoreScope.read(context);
      _accountId = _tag
          ? widget.txn!.accountId
          : store.accountEnding(widget.receipt?.last4)?.id ?? widget.pending?.accountId ?? store.defaultAccountId;
    }
  }

  Future<void> _delete() async {
    final store = StoreScope.read(context);
    final nav = Navigator.of(context);
    if (!await confirmDelete(context, what: 'this payment')) return;
    await store.deleteTxn(widget.txn!);
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) nav.pop();
  }

  /// What's typed and picked, together. Old habit still works: "### me rahul"
  /// in the description picks those people too.
  SplitDraft get _current {
    final people = [..._with];
    final fixed = {
      if (_custom)
        for (final k in _with)
          if (parseRupees(_fixed[k]?.text ?? '') case final p? when p > 0) k: p,
    };
    if (!_desc.text.contains('###')) return SplitDraft(_desc.text, people, fixed);
    final d = draftFromNote(_desc.text);
    // "### rahul" without "me" means you weren't part of it.
    if (d.people.isNotEmpty && people.length == 1 && people.first == meKey) people.clear();
    return SplitDraft(d.description, [...people, for (final k in d.people) if (!people.contains(k)) k], {...fixed, ...d.fixed});
  }

  /// The note as it will be stored: "dinner ### me rahul:200 amit".
  String get _note {
    final d = _current;
    return noteFromDraft(d.description, d.people, d.fixed);
  }

  /// Turns names typed after "###" into picked people. Done once you leave the
  /// field, so names can be typed out.
  void _readNames() {
    if (_desc.text.contains('###') && mounted) {
      final typed = draftFromNote(_desc.text);
      final d = SplitDraft(typed.description, _current.people, typed.fixed);
      _desc.value = TextEditingValue(text: d.description, selection: TextSelection.collapsed(offset: d.description.length));
      _with
        ..clear()
        ..addAll(d.people);
      for (final e in d.fixed.entries) {
        _fixedFor(e.key).text = _rupees(e.value);
        _custom = true;
      }
    }
    setState(() {});
  }

  TextEditingController _fixedFor(String key) =>
      _fixed.putIfAbsent(key, () => TextEditingController()..addListener(() => setState(() {})));

  void _toggle(String key) {
    HapticFeedback.selectionClick();
    _readNames();
    setState(() => _with.contains(key) ? _with.remove(key) : _with.add(key));
  }

  Future<void> _newPerson() async {
    final store = StoreScope.read(context);
    final typed = await askName(context);
    final key = keyFromName(typed ?? '');
    if (key.isEmpty || key == meKey || !mounted) return;
    if (!store.people.containsKey(key)) {
      await store.savePerson(Person(key, typed!.trim(), color: store.peopleList.length));
    }
    _readNames();
    if (!_with.contains(key)) setState(() => _with.add(key));
  }

  @override
  void dispose() {
    _soon?.cancel();
    for (final c in [_amount, _desc, _vpa, _payee, ..._fixed.values]) {
      c.dispose();
    }
    _noteFocus.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  Paise get _paise => widget.txn?.amount ?? parseRupees(_amount.text) ?? 0;

  String? get _problem {
    if (_paise <= 0) return 'Enter an amount';
    if (!_tag && !_recordOnly && _qr?.vpa != _vpa.text.trim()) {
      final v = _vpa.text.trim();
      if (!RegExp(r'^[\w.\-]{2,}@[a-zA-Z][\w]{1,}$').hasMatch(v)) return 'Enter a UPI ID like name@okaxis';
    }
    return null;
  }

  /// [pick] lets you choose the app even for a person, where GPay is the default.
  Future<void> _submit({bool pick = false}) async {
    final problem = _problem;
    if (problem != null) {
      toast(context, problem);
      return;
    }
    _readNames();
    setState(() => _busy = true);
    final store = StoreScope.read(context);
    final nav = Navigator.of(context);
    final note = _note.trim();
    try {
      if (_tag) {
        final t = await store.edit(widget.txn!, note, accountId: _account, category: _category);
        if (t == null) return; // removed meanwhile, so this closes by itself
        await store.seen(t);
        nav.pushReplacement(DoneScreen.route(t.unsure ? t.seen() : t, label: 'Split saved'));
      } else if (_recordOnly) {
        final payee = _payee.text.trim().isEmpty ? null : _payee.text.trim();
        final vpa = _vpa.text.trim().isEmpty ? null : _vpa.text.trim();
        final receipt = widget.receipt;
        final t = receipt == null
            ? await store.recordManual(amount: _paise, note: note, payee: payee, vpa: vpa, at: _day, accountId: _account, category: _category)
            : await store.saveReceipt(
                Txn(at: receipt.at ?? DateTime.now(), amount: _paise, isDebit: true, source: 'receipt', counterparty: payee,
                    vpa: vpa, via: widget.pending?.via ?? 'UPI', reference: receipt.reference, accountId: _account),
                note,
                pending: widget.pending,
                category: _category,
              );
        nav.pushReplacement(DoneScreen.route(t, label: receipt == null ? 'Recorded' : 'Split saved'));
      } else {
        final vpa = _vpa.text.trim();
        final payee = _payee.text.trim().isEmpty ? vpa : _payee.text.trim();
        // The field itself, or it gets the focus back when the app list closes
        // and the keyboard jumps up over the next screen.
        FocusManager.instance.primaryFocus?.unfocus();
        // Only Google Pay can open a payment to a person filled in, so it's the
        // default for people.
        final only = _toPerson && !pick ? await Upi.personApp() : null;
        if (!mounted) return;
        final request = widget.request;
        final app = only ??
            await UpiPicker.show(context, amount: _paise, payee: payee, lastUsed: store.lastUpiApp, toPerson: _toPerson,
                backTo: request == null ? 'here' : 'to ${request.from ?? 'the app that asked'}');
        if (app == null || !mounted) return;
        final p = PendingPayment(_paise, note, payee, vpa, DateTime.now(),
            via: app.label, app: app.package, accountId: _account, category: _category);
        if (request != null) {
          nav.push(WaitingScreen.route(p,
              typeAmount: !Upi.hasAmount(request.link),
              launch: (p, {bool inside = false}) => store.startUpiPayment(p, app: app, request: request.link),
              onReply: (h) => PayRequestScreen.finish(saved: h.txn, status: h.status)));
          return;
        }
        final qr = _qr?.vpa == vpa ? _qr : null;
        final byLink = Upi.shouldUsePaymentLink(app: app, amount: p.amount, toPerson: _toPerson, qr: qr);
        nav.pushReplacement(WaitingScreen.route(
          p,
          fills: byLink || Upi.canSendQr(app, p.amount),
          launch: (p, {bool inside = false}) => byLink && !inside
              ? store.startUpiPayment(p, app: app, qrRaw: qr?.raw)
              : store.payInsideApp(p, app: app, qrRaw: qr?.raw),
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final parsed = parseNote(_note, _paise);
    // As it is now: its receipt or the app may have confirmed it meanwhile.
    final t = _tag ? store.txns.where((x) => x.id == widget.txn!.id).firstOrNull ?? widget.txn : null;
    final receipt = widget.receipt;
    final cta = _tag || receipt != null
        ? 'Save split'
        : _recordOnly
            ? (_paise > 0 ? 'Save ${inr(_paise)}' : 'Save')
            : _toPerson && _hasPersonApp
                ? 'Pay ${inr(_paise)} with GPay'
                : 'Pay ${inr(_paise)} with UPI app';

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Row(children: [
              Pressable(
                semanticLabel: 'Close',
                onTap: _close,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: K.surface, shape: BoxShape.circle, border: Border.all(color: K.line)),
                  child: const Icon(Icons.close_rounded, size: 20, color: K.text),
                ),
              ),
              Expanded(child: Center(child: Text(_tag ? 'Edit payment' : receipt != null ? 'From your receipt' : widget.request != null ? 'Pay ${widget.request!.from ?? 'with Karmify'}' : widget.byHand ? 'Add a payment' : 'New payment', maxLines: 1, overflow: TextOverflow.ellipsis, style: display(17, weight: FontWeight.w700)))),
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
                            [if (t.bank != null) t.account == null ? t.bank! : '${t.bank} ••${t.account}', ?whenOf(t)].join(' · '),
                            style: mono(12, weight: FontWeight.w400, color: K.muted),
                          ),
                        ]),
                      ),
                      Text(switch (t.source) { 'app' => 'via UPI app', 'pin' || 'seen' => 'saved after PIN', 'receipt' => 'from receipt', 'statement' => 'from statement', _ => 'manual' }, style: body(12, color: K.muted)),
                    ]),
                  )
                else if (receipt == null && widget.request == null && !widget.byHand)
                  Row(children: [
                    Expanded(
                      child: _SegButton(label: 'Pay with UPI app', on: !_recordOnly, onTap: () => setState(() {
                        _recordOnly = false;
                        if (_amountSet) _amount.text = _rupees(_qr!.amount!);
                      })),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SegButton(label: 'Already paid', on: _recordOnly, onTap: () => setState(() => _recordOnly = true)),
                    ),
                  ]),
                if (t != null && t.byPin)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(onPressed: _delete, child: Text('It failed? Remove it', style: body(13, weight: FontWeight.w500, color: K.coral))),
                  ),
                const SizedBox(height: 8),
                // Amount
                Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
                  Text('₹', style: display(40, weight: FontWeight.w700, color: K.faint)),
                  const SizedBox(width: 4),
                  Flexible(
                    child: IntrinsicWidth(
                      child: TextField(
                        controller: _amount,
                        focusNode: _amountFocus,
                        readOnly: _tag || _amountSet,
                        autofocus: !_tag && !widget.scanOnOpen && !_amountSet && (receipt == null || receipt.amount == null),
                        keyboardType: rupeeKeyboard,
                        inputFormatters: rupeeInput,
                        style: display(60),
                        clipBehavior: Clip.none, // or the last digit loses its edge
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
                  ),
                ]),
                if (_amountSet)
                  Center(child: Text(widget.request == null ? 'Set by the QR' : 'Set by ${widget.request!.from ?? 'the app that asked'}', style: body(13, color: K.muted))),
                if (receipt != null && receipt.amount != null && !receipt.amountSure && widget.pending == null)
                  Center(
                    child: Text('Check this amount against the receipt', style: body(13, weight: FontWeight.w600, color: K.coral)),
                  ),
                if (receipt != null && !_editPayee) ...[
                  const SizedBox(height: 8),
                  _ReceiptCard(name: _payee.text, receipt: receipt, onEdit: () => setState(() => _editPayee = true)),
                ] else if (!_tag && _qr != null && !_recordOnly) ...[
                  const SizedBox(height: 8),
                  if (widget.request != null)
                    _VendorCard(qr: _qr!, shop: _qr!.merchant)
                  else ...[
                    _VendorCard(qr: _qr!, shop: _shop, onRescan: _scan, onEdit: () => setState(() => _qr = null)),
                    if (!_qr!.merchant)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => store.setShop(_qr!.vpa, !_shop),
                          child: Text(_shop ? 'Marked as a shop. Some banks decline these after the PIN. Undo' : 'Is this a shop? Open any app filled in',
                              style: body(13, weight: FontWeight.w500, color: _shop ? K.muted : K.lime)),
                        ),
                      ),
                  ],
                ] else if (!_tag && _recordOnly && receipt == null) ...[
                  const SizedBox(height: 8),
                  _Field(controller: _payee, label: 'Paid to', hint: 'Sharma Dhaba'),
                  if (_payees case final past when past.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: SizedBox(
                        height: 44,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: past.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) => ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 220),
                            child: Pill(past[i].counterparty!, style: PillStyle.ghost, onTap: () => _paidTo(past[i])),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),
                  const SectionLabel('When'),
                  _days(),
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
                const SizedBox(height: 20),
                _Field(
                  controller: _desc,
                  focusNode: _noteFocus,
                  label: 'What for',
                  hint: 'Biryani night',
                  autofocus: _tag,
                ),
                const SizedBox(height: 14),
                CategoryPicker(selected: _category, auto: _picked == null, onChanged: (c) => setState(() => _picked = c)),
                const SizedBox(height: 20),
                Row(children: [
                  const Expanded(child: SectionLabel('Split with')),
                  if (_with.length > 1 || (_with.length == 1 && _with.first != meKey))
                    _MiniToggle(
                      options: const ['Equally', 'Custom'],
                      selected: _custom ? 1 : 0,
                      onChanged: (i) => setState(() => _custom = i == 1),
                    ),
                ]),
                if (_usual case final g?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Pill(
                          '${g.why}: ${[
                            if (g.from == GuessFrom.model && g.about.isNotEmpty) g.about,
                            if (g.people.isNotEmpty) [for (final k in g.people) k == meKey ? 'You' : store.person(k).name.split(' ').first].join(', '),
                          ].join(' · ')}',
                          height: 44,
                          onTap: () => _useUsual(g)),
                    ),
                  ),
                const SizedBox(height: 4),
                PeoplePicker(selected: [for (final k in _current.people) if (_with.contains(k) || k == meKey || store.people.containsKey(k)) k], onToggle: _toggle, onAdd: _newPerson),
                AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: !_custom || _with.isEmpty
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: KCard(
                            padding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
                            child: Column(children: [
                              for (final k in _with)
                                _AmountRow(
                                  person: k == meKey ? const Person(meKey, 'You') : store.person(k),
                                  controller: _fixedFor(k),
                                  auto: parsed.shares.where((x) => x.person == k).firstOrNull?.paise ?? 0,
                                ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(0, 6, 0, 8),
                                child: Text('Leave a box empty to share what\'s left equally.', style: body(12, color: K.muted)),
                              ),
                            ]),
                          ),
                        ),
                ),
                const SizedBox(height: 20),
                if (store.activeAccounts.isNotEmpty) ...[
                  SectionLabel(_recordOnly || _tag ? 'Paid from' : 'Paying from'),
                  AccountPicker(
                    selected: _account,
                    hide: _hidden,
                    noneLabel: _tag && _accountId == null ? 'No account' : null,
                    onChanged: (id) => setState(() => _accountId = id),
                  ),
                ] else if (!_tag)
                  Pressable(
                    onTap: () async {
                      final id = await AccountEditor.open(context);
                      if (id != null && mounted) setState(() => _accountId = id);
                    },
                    semanticLabel: 'Add an account',
                    child: Row(children: [
                      const Icon(Icons.add_circle_outline_rounded, size: 18, color: K.lime),
                      const SizedBox(width: 8),
                      Flexible(child: Text('Add an account to track what\'s left in it', style: body(13, weight: FontWeight.w500, color: K.lime))),
                    ]),
                  ),
                const SizedBox(height: 16),
                _Preview(parsed: parsed),
                if (_toPerson && _hasPersonApp && _paise > Upi.qrShareLimit)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      'Over ₹2,000 GPay can\'t open filled in. Karmify copies the UPI ID and you paste it there.',
                      style: body(12, color: K.muted, height: 1.4),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Pill(
                _busy ? 'Working…' : cta,
                onTap: _busy ? null : _submit,
                style: PillStyle.lime,
                height: 58,
                icon: Icons.arrow_forward_rounded,
                expand: true,
              ),
              if (_toPerson && _hasPersonApp)
                TextButton(
                  onPressed: _busy ? null : () => _submit(pick: true),
                  child: Text('Pay with another app', style: body(14, color: K.muted)),
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _days() {
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final earlier = _day != null && _day != yesterday;
    return Row(children: [
      Expanded(child: _SegButton(label: 'Today', on: _day == null, onTap: () => _setDay(now))),
      const SizedBox(width: 8),
      Expanded(child: _SegButton(label: 'Yesterday', on: _day == yesterday, onTap: () => _setDay(yesterday))),
      const SizedBox(width: 8),
      Expanded(child: _SegButton(label: earlier ? dayLabel(_day!) : 'Earlier…', on: earlier, onTap: _pickDay)),
    ]);
  }
}

/// Who a shared receipt says you paid, with its date and reference.
class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.name, required this.receipt, required this.onEdit});
  final String name;
  final Receipt receipt;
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
              decoration: BoxDecoration(color: K.lime, borderRadius: BorderRadius.circular(14)),
              child: const Icon(Icons.receipt_long_rounded, color: K.bg, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  [
                    if (receipt.at != null) relTime(receipt.at!),
                    if (receipt.reference != null) 'UPI ${receipt.reference}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mono(12, weight: FontWeight.w400, color: K.muted),
                ),
              ]),
            ),
            IconButton(onPressed: onEdit, tooltip: 'Change who you paid', icon: const Icon(Icons.edit_outlined, color: K.muted, size: 20)),
          ]),
        ),
      );
}

/// The vendor read from a scanned QR.
class _VendorCard extends StatelessWidget {
  const _VendorCard({required this.qr, required this.shop, this.onRescan, this.onEdit});
  final UpiQr qr;
  final bool shop;
  final VoidCallback? onRescan;
  final VoidCallback? onEdit;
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
                  // Many shops' QRs don't say they are one, so "Person" would be a guess.
                  if (shop) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: K.chip, borderRadius: BorderRadius.circular(6)),
                      child: Text('Shop', style: body(10, weight: FontWeight.w600, color: K.lime)),
                    ),
                  ],
                ]),
                const SizedBox(height: 2),
                Text(qr.vpa, maxLines: 1, overflow: TextOverflow.ellipsis, style: mono(12, weight: FontWeight.w400, color: K.muted)),
              ]),
            ),
            if (onRescan != null) IconButton(onPressed: onRescan, tooltip: 'Scan again', icon: const Icon(Icons.qr_code_scanner_rounded, color: K.text, size: 20)),
            if (onEdit != null) IconButton(onPressed: onEdit, tooltip: 'Enter manually', icon: const Icon(Icons.edit_outlined, color: K.muted, size: 20)),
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
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, weight: FontWeight.w600, color: on ? K.bg : K.text)),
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


/// Asks for the name of someone new. Null if you change your mind.
Future<String?> askName(BuildContext context) {
  final name = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Add someone', style: display(20, weight: FontWeight.w700)),
      content: TextField(
        controller: name,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        style: body(15),
        decoration: const InputDecoration(hintText: 'Name'),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text('Cancel', style: body(14, color: K.muted))),
        TextButton(onPressed: () => Navigator.pop(c, name.text), child: Text('Add', style: body(14, weight: FontWeight.w700, color: K.lime))),
      ],
    ),
  );
}

/// Avatars to tap in and out of a split, most frequent people first.
class PeoplePicker extends StatelessWidget {
  const PeoplePicker({super.key, required this.selected, required this.onToggle, required this.onAdd});
  final List<String> selected;
  final ValueChanged<String> onToggle;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final count = <String, int>{};
    for (final e in store.entries) {
      if (e.kind == 'split') count[e.person] = (count[e.person] ?? 0) + 1;
    }
    final known = [...store.peopleList]..sort((a, b) {
        final c = (count[b.key] ?? 0).compareTo(count[a.key] ?? 0);
        return c != 0 ? c : a.name.compareTo(b.name);
      });
    final people = [
      const Person(meKey, 'You'),
      ...known,
      for (final k in selected)
        if (k != meKey && !store.people.containsKey(k)) store.person(k),
    ];
    return SizedBox(
      height: 92,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        children: [
          for (final p in people) _PersonToggle(person: p, on: selected.contains(p.key), onTap: () => onToggle(p.key)),
          Pressable(
            onTap: onAdd,
            semanticLabel: 'Add someone new',
            child: SizedBox(
              width: 70,
              child: Column(children: [
                Container(
                  width: 54,
                  height: 54,
                  margin: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: K.line2, width: 1.5)),
                  child: const Icon(Icons.add_rounded, color: K.text),
                ),
                const SizedBox(height: 6),
                Text('New', style: body(12, weight: FontWeight.w500, color: K.muted)),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonToggle extends StatelessWidget {
  const _PersonToggle({required this.person, required this.on, required this.onTap});
  final Person person;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        selected: on,
        child: Pressable(
          onTap: onTap,
          semanticLabel: person.name,
          child: SizedBox(
            width: 70,
            child: Column(children: [
              Stack(clipBehavior: Clip.none, children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? K.lime : Colors.transparent, width: 2)),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: on ? 1 : .45,
                    child: Avatar(person, size: 44),
                  ),
                ),
                Positioned(
                  right: 0,
                  top: 2,
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    scale: on ? 1 : 0,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(color: K.lime, shape: BoxShape.circle, border: Border.all(color: K.bg, width: 2)),
                      child: const Icon(Icons.check_rounded, size: 12, color: K.bg),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 4),
              Text(person.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: body(12, weight: on ? FontWeight.w600 : FontWeight.w500, color: on ? K.text : K.muted)),
            ]),
          ),
        ),
      );
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({required this.person, required this.controller, required this.auto});
  final Person person;
  final TextEditingController controller;
  final Paise auto;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Avatar(person, size: 30),
          const SizedBox(width: 10),
          Expanded(child: Text(person.name, style: body(14, weight: FontWeight.w600))),
          SizedBox(
            width: 120,
            child: TextField(
              controller: controller,
              keyboardType: rupeeKeyboard,
              inputFormatters: rupeeInput,
              textAlign: TextAlign.right,
              style: mono(14, weight: FontWeight.w500),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(left: 12, right: 4),
                  child: Text('₹', style: mono(14, weight: FontWeight.w400, color: K.muted)),
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                hintText: (auto / 100).toStringAsFixed(auto % 100 == 0 ? 0 : 2),
                hintStyle: mono(14, weight: FontWeight.w400, color: K.faint),
                filled: true,
                fillColor: K.bg,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: K.line2)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: K.lime)),
              ),
            ),
          ),
        ]),
      );
}

/// Small two-way switch, e.g. Equally / Custom.
class _MiniToggle extends StatelessWidget {
  const _MiniToggle({required this.options, required this.selected, required this.onChanged});
  final List<String> options;
  final int selected;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Container(
        height: 34,
        padding: const EdgeInsets.all(3),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(color: K.surface, borderRadius: BorderRadius.circular(17), border: Border.all(color: K.line)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, o) in options.indexed)
            Pressable(
              onTap: () => onChanged(i),
              semanticLabel: o,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: i == selected ? K.text : Colors.transparent, borderRadius: BorderRadius.circular(14)),
                child: Text(o, style: body(12, weight: FontWeight.w600, color: i == selected ? K.bg : K.muted)),
              ),
            ),
        ]),
      );
}
