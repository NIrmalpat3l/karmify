import 'dart:async';
import 'dart:math' as math;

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
import '../data/store.dart';
import '../platform/phone_model.dart';
import '../platform/upi.dart';
import 'accounts_screen.dart';
import 'category_ui.dart';
import 'coupon.dart';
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
        transitionDuration: M.sheet,
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, __, ___) => sheet,
        transitionsBuilder: (context, a, __, child) {
          if (reduceMotion(context)) return FadeTransition(opacity: a, child: child);
          final curve = CurvedAnimation(parent: a, curve: M.drawer, reverseCurve: Curves.easeInCubic);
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
            : '${_paise > 0 ? 'Pay ${inr(_paise)}' : 'Pay'} with ${_toPerson && _hasPersonApp ? 'GPay' : 'a UPI app'}';

    final title = _tag
        ? 'Edit payment'
        : receipt != null
            ? 'From your receipt'
            : widget.request != null
                ? 'Pay ${widget.request!.from ?? 'with Karmify'}'
                : widget.byHand
                    ? 'Add a payment'
                    : 'New payment';

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          TopBar(
            title: title,
            close: true,
            onBack: _close,
            actions: [if (_tag) KIcon(Icons.delete_outline_rounded, 'Delete payment', _delete, color: K.bad)],
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: 12, bottom: 20),
              children: [
                if (t == null && receipt == null && widget.request == null && !widget.byHand)
                  Inset(
                    child: Segments(
                      options: const ['Pay with UPI app', 'Already paid'],
                      selected: _recordOnly ? 1 : 0,
                      onChanged: (i) => setState(() {
                        _recordOnly = i == 1;
                        if (!_recordOnly && _amountSet) _amount.text = _rupees(_qr!.amount!);
                      }),
                    ),
                  ),
                Inset(
                  top: 4,
                  child: Center(
                    child: AmountField(
                      controller: _amount,
                      focusNode: _amountFocus,
                      readOnly: _tag || _amountSet,
                      autofocus: !_tag && !widget.scanOnOpen && !_amountSet && (receipt == null || receipt.amount == null),
                      onSubmitted: (_) => _noteFocus.requestFocus(),
                    ),
                  ),
                ),
                if (t != null)
                  Inset(
                    child: Column(children: [
                      Text('to ${t.party}', textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: body(18, weight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (t.bank != null) t.account == null ? t.bank! : '${t.bank} ••${t.account}',
                          ?whenOf(t),
                          switch (t.source) { 'app' => 'told by the UPI app', 'pin' || 'seen' => 'saved after your PIN', 'receipt' => 'from a receipt', 'statement' => 'from a statement', _ => 'added by you' },
                        ].join(', '),
                        textAlign: TextAlign.center,
                        style: body(15, color: K.muted),
                      ),
                      if (t.byPin)
                        TextButton(onPressed: _delete, style: TextButton.styleFrom(foregroundColor: K.bad), child: const Text('It failed? Remove it')),
                    ]),
                  ),
                if (_amountSet)
                  Inset(child: Text(widget.request == null ? 'Set by the QR' : 'Set by ${widget.request!.from ?? 'the app that asked'}', textAlign: TextAlign.center, style: body(15, color: K.muted))),
                if (receipt != null && receipt.amount != null && !receipt.amountSure && widget.pending == null)
                  Inset(child: Text('Check this amount against the receipt', textAlign: TextAlign.center, style: body(15, weight: FontWeight.w600, color: K.bad))),
                Inset(top: 14, child: _payeePart(store, receipt)),
                const SizedBox(height: 22),
                Inset(
                  child: _Field(controller: _desc, focusNode: _noteFocus, label: 'What for', hint: 'Biryani night', autofocus: _tag && !widget.txn!.tagged),
                ),
                const SizedBox(height: 12),
                CategoryPicker(selected: _category, auto: _picked == null, onChanged: (c) => setState(() => _picked = c)),
                const SizedBox(height: 22),
                Inset(
                  bottom: 4,
                  child: Beside(
                    side: _with.length > 1 || (_with.length == 1 && _with.first != meKey)
                        ? Segments(small: true, options: const ['Equally', 'Custom'], selected: _custom ? 1 : 0, onChanged: (i) => setState(() => _custom = i == 1))
                        : const SizedBox(),
                    child: const FieldLabel('Split with'),
                  ),
                ),
                if (_usual case final g?)
                  Inset(
                    bottom: 10,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: KButton(
                        '${g.why}: ${[
                          if (g.from == GuessFrom.model && g.about.isNotEmpty) g.about,
                          if (g.people.isNotEmpty) [for (final k in g.people) k == meKey ? 'You' : store.person(k).name.split(' ').first].join(', '),
                        ].join(', with ')}',
                        icon: g.from == GuessFrom.model ? Icons.auto_awesome_rounded : Icons.history_rounded,
                        onTap: () => _useUsual(g),
                      ),
                    ),
                  ),
                PeoplePicker(selected: [for (final k in _current.people) if (_with.contains(k) || k == meKey || store.people.containsKey(k)) k], onToggle: _toggle, onAdd: _newPerson),
                AnimatedSize(
                  duration: reduceMotion(context) ? Duration.zero : M.change,
                  curve: M.out,
                  alignment: Alignment.topCenter,
                  child: !_custom || _with.isEmpty
                      ? const SizedBox(width: double.infinity)
                      : Inset(
                          top: 10,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            for (final k in _with)
                              _AmountRow(
                                person: k == meKey ? const Person(meKey, 'You') : store.person(k),
                                controller: _fixedFor(k),
                                auto: parsed.shares.where((x) => x.person == k).firstOrNull?.paise ?? 0,
                              ),
                            const SizedBox(height: 4),
                            Text('Leave a box empty to share what\'s left equally.', style: body(15, color: K.muted)),
                          ]),
                        ),
                ),
                Inset(child: _Preview(parsed: parsed)),
                const SizedBox(height: 24),
                if (store.activeAccounts.isNotEmpty) ...[
                  Inset(child: FieldLabel(_recordOnly || _tag ? 'Paid from' : 'Paying from')),
                  AccountPicker(
                    selected: _account,
                    hide: _hidden,
                    noneLabel: _tag && _accountId == null ? 'No account' : null,
                    onChanged: (id) => setState(() => _accountId = id),
                  ),
                ] else if (!_tag)
                  Inset(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        onPressed: () async {
                          final id = await AccountEditor.open(context);
                          if (id != null && mounted) setState(() => _accountId = id);
                        },
                        icon: const Icon(Icons.add_rounded, size: 20),
                        label: const Text('Add an account to track its balance'),
                      ),
                    ),
                  ),
                if (_toPerson && _hasPersonApp && _paise > Upi.qrShareLimit)
                  Inset(
                    top: 14,
                    child: const Note(Icons.content_copy_rounded, 'Over ₹2,000 GPay can\'t open filled in. Karmify copies the UPI ID and you paste it there.'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              KButton(_busy ? 'Working…' : cta, look: Look.primary, big: true, wide: true, onTap: _busy ? null : _submit),
              if (_toPerson && _hasPersonApp) TextButton(onPressed: _busy ? null : () => _submit(pick: true), child: const Text('Pay with another app', textAlign: TextAlign.center)),
            ]),
          ),
        ]),
      ),
    );
  }

  /// Who it goes, or went, to: read from a receipt or QR, or typed in.
  Widget _payeePart(Store store, Receipt? receipt) {
    if (_tag) return const SizedBox();
    if (receipt != null && !_editPayee) {
      return _Payee(
        icon: Icons.receipt_long_rounded,
        name: _payee.text,
        sub: [if (receipt.at != null) relTime(receipt.at!), if (receipt.reference != null) 'UPI ${receipt.reference}'].join(', '),
        actions: [KIcon(Icons.edit_outlined, 'Change who you paid', () => setState(() => _editPayee = true))],
      );
    }
    if (_qr case final qr? when !_recordOnly) {
      final asked = widget.request != null;
      final shop = asked ? qr.merchant : _shop;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Payee(
          name: qr.name,
          // Many shops' QRs don't say they are one, so "Person" would be a guess.
          sub: shop ? '${qr.vpa}, shop' : qr.vpa,
          actions: [
            if (!asked) KIcon(Icons.qr_code_scanner_rounded, 'Scan again', _scan),
            if (!asked) KIcon(Icons.edit_outlined, 'Enter manually', () => setState(() => _qr = null)),
          ],
        ),
        if (!asked && !qr.merchant)
          TextButton(
            onPressed: () => store.setShop(qr.vpa, !shop),
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4), foregroundColor: shop ? K.muted : K.accent, alignment: Alignment.centerLeft),
            child: Text(shop ? 'Marked as a shop. Some banks decline these after the PIN. Undo' : 'Is this a shop? Open any app filled in'),
          ),
      ]);
    }
    if (_recordOnly && receipt == null) {
      final past = _payees;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _Field(controller: _payee, label: 'Paid to', hint: 'Sharma Dhaba'),
        if (past.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(children: [
                for (final t in past)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: KButton(t.counterparty!, onTap: () => _paidTo(t))),
                  ),
              ]),
            ),
          ),
        const SizedBox(height: 22),
        const FieldLabel('When'),
        _days(),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!_recordOnly) ...[
        KButton('Scan a QR', icon: Icons.qr_code_scanner_rounded, big: true, wide: true, onTap: _scan),
        const SizedBox(height: 18),
      ],
      _Field(controller: _vpa, label: _recordOnly ? 'Paid to (UPI ID, optional)' : 'Or type a UPI ID', hint: 'shop@okaxis', code: true),
      const SizedBox(height: 16),
      _Field(controller: _payee, label: 'Name (optional)', hint: 'Sharma Dhaba'),
    ]);
  }

  Widget _days() {
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final earlier = _day != null && _day != yesterday;
    return Segments(
      options: ['Today', 'Yesterday', earlier ? dayLabel(_day!) : 'Earlier…'],
      selected: _day == null ? 0 : _day == yesterday ? 1 : 2,
      onChanged: (i) => i == 0 ? _setDay(now) : i == 1 ? _setDay(yesterday) : _pickDay(),
    );
  }
}

/// Who gets the money, when that was read from a QR or a receipt.
class _Payee extends StatelessWidget {
  const _Payee({required this.name, required this.sub, this.icon, this.actions = const []});
  final String name, sub;
  final IconData? icon;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Arrive(
        child: KCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: K.chip, borderRadius: BorderRadius.circular(12)),
              child: icon != null
                  ? Icon(icon, size: 22, color: K.text)
                  : Text(name.isEmpty ? '?' : name[0].toUpperCase(), textScaler: TextScaler.noScaling, style: display(24, color: K.text)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(17, weight: FontWeight.w600)),
                if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, color: K.muted)),
              ]),
            ),
            if (actions.isEmpty) const SizedBox(width: 10),
            ...actions,
          ]),
        ),
      );
}

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.label, required this.hint, this.code = false, this.focusNode, this.autofocus = false});
  final TextEditingController controller;
  final String label;
  final String hint;

  /// A UPI ID rather than words.
  final bool code;
  final FocusNode? focusNode;
  final bool autofocus;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FieldLabel(label),
        TextField(
          controller: controller,
          focusNode: focusNode,
          autofocus: autofocus,
          autocorrect: false,
          enableSuggestions: !code,
          keyboardType: code ? TextInputType.emailAddress : TextInputType.text,
          textCapitalization: code ? TextCapitalization.none : TextCapitalization.sentences,
          style: body(17),
          decoration: InputDecoration(hintText: hint),
        ),
      ]);
}

/// The split so far, as the coupon it will become: a stub for each person.
class _Preview extends StatelessWidget {
  const _Preview({required this.parsed});
  final ParsedNote parsed;
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final mine = parsed.shares.where((s) => s.person == meKey).firstOrNull?.paise;
    final others = [for (final s in parsed.shares) if (s.person != meKey) s];
    return AnimatedSize(
      duration: reduceMotion(context) ? Duration.zero : M.change,
      curve: M.out,
      alignment: Alignment.topCenter,
      // A coupon is for getting money back. Paying for just yourself needs none.
      child: others.isEmpty ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 18), child: Coupon(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        main: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Beside(
            side: Text('Split ${parsed.shares.length} ways', style: body(15, color: couponInk)),
            child: Text(parsed.description, maxLines: tight(context) ? 2 : 1, overflow: TextOverflow.ellipsis, style: body(17, weight: FontWeight.w600)),
          ),
          const SizedBox(height: 4),
          Text(
            mine == null ? '${inr(parsed.owedToMe)} comes back to you' : '${inr(parsed.owedToMe)} comes back, ${inr(mine)} is yours',
            style: body(15),
          ),
        ]),
        stubs: [
          for (final s in others)
            StubRow(
              key: ValueKey(s.person),
              lead: Avatar(store.person(s.person), size: 28),
              amount: inr(s.paise),
              child: Text(
                store.people.containsKey(s.person) ? store.person(s.person).name : '${store.person(s.person).name} (new)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: body(16, weight: FontWeight.w500),
              ),
            ),
        ],
      )),
    );
  }
}

/// Asks for the name of someone new. Null if you change your mind.
Future<String?> askName(BuildContext context) {
  final name = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Add someone'),
      content: TextField(
        controller: name,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        style: body(17),
        decoration: const InputDecoration(hintText: 'Name'),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), style: TextButton.styleFrom(foregroundColor: K.muted), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(c, name.text), child: const Text('Add')),
      ],
    ),
  );
}

/// Avatars to tap in and out of a split, most frequent people first.
class PeoplePicker extends StatelessWidget {
  const PeoplePicker({super.key, required this.selected, required this.onToggle, required this.onAdd, this.me = true, this.inset = 20});
  final List<String> selected;
  final ValueChanged<String> onToggle;
  final VoidCallback onAdd;

  /// Whether you can be picked too.
  final bool me;

  /// The space at the sides of the screen, which the row scrolls through.
  final double inset;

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
      if (me) const Person(meKey, 'You'),
      ...known,
      for (final k in selected)
        if (k != meKey && !store.people.containsKey(k)) store.person(k),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: inset == 0 ? Clip.none : Clip.hardEdge,
      padding: EdgeInsets.symmetric(horizontal: math.max(0, inset - 8)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final p in people) _PersonToggle(person: p, on: selected.contains(p.key), onTap: () => onToggle(p.key)),
        Pressable(
          onTap: onAdd,
          semanticLabel: 'Add someone new',
          child: SizedBox(
            width: grown(context, 74),
            child: Column(children: [
              Container(
                width: 52,
                height: 52,
                margin: const EdgeInsets.all(3),
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: K.edge)),
                child: Icon(Icons.add_rounded, color: K.text),
              ),
              const SizedBox(height: 4),
              Text('New', style: body(14, weight: FontWeight.w500, color: K.muted)),
            ]),
          ),
        ),
      ]),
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
            width: grown(context, 74),
            child: Column(children: [
              Stack(clipBehavior: Clip.none, children: [
                AnimatedContainer(
                  duration: M.change,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? K.accent : Colors.transparent, width: 2.5)),
                  child: AnimatedOpacity(duration: M.change, opacity: on ? 1 : .62, child: Avatar(person, size: 47)),
                ),
                Positioned(
                  right: -2,
                  top: -2,
                  child: AnimatedOpacity(
                    duration: M.quick,
                    opacity: on ? 1 : 0,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(color: K.accent, shape: BoxShape.circle, border: Border.all(color: K.bg, width: 2)),
                      child: Icon(Icons.check_rounded, size: 14, color: K.onAccent),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 4),
              Text(person.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: on ? FontWeight.w600 : FontWeight.w500, color: on ? K.text : K.muted)),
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
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Avatar(person, size: 32),
          const SizedBox(width: 12),
          Expanded(child: Text(person.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(16, weight: FontWeight.w600))),
          const SizedBox(width: 12),
          SizedBox(
            width: grown(context, 128),
            child: TextField(
              controller: controller,
              keyboardType: rupeeKeyboard,
              inputFormatters: rupeeInput,
              textAlign: TextAlign.right,
              style: figure(17),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                prefixIcon: Padding(padding: const EdgeInsets.only(left: 12, right: 4), child: Text('₹', style: figure(17, weight: FontWeight.w400, color: K.muted))),
                prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                hintText: (auto / 100).toStringAsFixed(auto % 100 == 0 ? 0 : 2),
                hintStyle: figure(17, weight: FontWeight.w400, color: K.faint),
              ),
            ),
          ),
        ]),
      );
}
