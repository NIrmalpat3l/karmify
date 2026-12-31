import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/categories.dart';
import '../core/guess.dart';
import '../core/money.dart';
import '../core/note_parser.dart';
import '../core/statement.dart';
import '../data/ask_model.dart';
import '../data/models.dart';
import '../data/statement_import.dart';
import '../data/store.dart';
import '../platform/pdf_words.dart';
import '../platform/phone_model.dart';
import '../platform/statement_files.dart';
import 'accounts_screen.dart';
import 'category_ui.dart';
import 'pay_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

typedef PdfReader = Future<List<Word>> Function(String path, {String? password, void Function(int page, int of)? progress});

enum _Step { choose, reading, locked, failed, review, done }

/// Imports a bank or card statement: choose the PDF, answer who the unclear
/// payments were for, save. The PDF is read on the phone.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key, this.file, this.read = readPdfWords});
  final StatementFile? file; // already chosen, by sharing it to Karmify
  final PdfReader read;

  static Route<void> route({StatementFile? file}) => MaterialPageRoute(builder: (_) => ImportScreen(file: file));

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  _Step _step = _Step.choose;
  StatementFile? _file;
  String _problem = '';
  int _page = 0, _pages = 0;

  final _password = TextEditingController();
  bool _wrong = false, _keep = true, _show = false;

  Statement? _statement;
  StatementImport? _import;
  Imported? _result;
  bool _saving = false;

  ModelStatus _model = ModelStatus.none;
  int _asked = 0, _toAsk = 0;
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    if (widget.file case final f?) _open(f);
  }

  @override
  void dispose() {
    _file?.discard();
    _password.dispose();
    _import?.dispose();
    super.dispose();
  }

  // ---------- reading ----------

  Future<void> _pick() async {
    try {
      final f = await StatementFile.pick();
      if (f != null && mounted) _open(f);
    } on PlatformException catch (e) {
      if (mounted) toast(context, e.message ?? 'That file couldn\'t be opened');
    }
  }

  Future<void> _open(StatementFile f) async {
    _file?.discard();
    _file = f;
    _wrong = false;
    _password.clear();
    setState(() => _step = _Step.reading);
    // Without a password, then with the ones you had Karmify remember.
    if (await _try(null)) return;
    for (final p in await PdfPasswords.all()) {
      if (!mounted || _file != f) return;
      if (await _try(p)) return;
    }
    if (mounted) setState(() => _step = _Step.locked);
  }

  /// False if the PDF needs another password.
  Future<bool> _try(String? password) async {
    final f = _file!;
    final store = StoreScope.read(context);
    try {
      _page = _pages = 0;
      final words = await widget.read(f.path, password: password, progress: (p, of) {
        if (!mounted) return;
        setState(() {
          _page = p;
          _pages = of;
        });
      });
      if (!mounted) return true;
      await f.discard(); // it isn't needed any more
      final s = readStatement(words);
      if (words.isEmpty) {
        _fail('This PDF is a picture of a statement, with no text in it. Download the statement from your bank\'s app or website instead.');
      } else if (s.rows.isEmpty) {
        _fail('Karmify found no payments in this PDF. Make sure it\'s an account or credit card statement, not a bill or receipt.');
      } else {
        _statement = s;
        await _review(_accountFor(s, store));
      }
    } on PdfLocked {
      return false;
    } on PdfUnreadable {
      _fail('This file can\'t be opened. It may be damaged, or not a PDF.');
    }
    return true;
  }

  void _fail(String problem) {
    if (!mounted) return;
    setState(() {
      _step = _Step.failed;
      _problem = problem;
    });
  }

  Future<void> _unlock() async {
    final p = _password.text.trim();
    if (p.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _step = _Step.reading);
    if (await _try(p)) {
      if (_keep && _step == _Step.review) await PdfPasswords.remember(p);
    } else if (mounted) {
      setState(() {
      _step = _Step.locked;
      _wrong = true;
    });
    }
  }

  // ---------- which account ----------

  /// The account the statement belongs to: the one with its last 4 digits, the
  /// one it was saved in before, or the one bank account you added without any
  /// digits. Otherwise a new one.
  static Account _accountFor(Statement s, Store store) {
    if (store.accountEnding(s.last4) case final a?) return a;
    if (store.accountWith(s) case final a?) return a;
    final kind = s.card ? AccountKind.card : AccountKind.bank;
    final word = (s.bank ?? '').split(' ').first.toLowerCase();
    final like = [
      for (final a in store.activeAccounts)
        if (a.kind == kind && (a.last4 ?? '').isEmpty && word.isNotEmpty && a.name.toLowerCase().contains(word)) a,
    ];
    return like.length == 1 ? like.single : _newAccount(s, store);
  }

  static Account _newAccount(Statement s, Store store) => Account(
      name: s.bank == null ? (s.card ? 'Credit card' : 'Bank') : (s.card && !s.bank!.contains('Card') ? '${s.bank} card' : s.bank!),
      kind: s.card ? AccountKind.card : AccountKind.bank,
      last4: s.last4,
      color: store.accounts.length);

  Future<void> _review(Account a) async {
    final imp = await StoreScope.read(context).review(_statement!, a);
    if (!mounted) return imp.dispose();
    _import?.dispose();
    setState(() {
      _import = imp;
      _step = _Step.review;
    });
    _askModel(imp);
  }

  Future<void> _changeAccount() async {
    final store = StoreScope.read(context);
    final s = _statement!;
    final fresh = _newAccount(s, store);
    final a = await showModalBottomSheet<Account>(
      context: context,
      backgroundColor: K.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 20, 20, 16), children: [
          Text('Which account is this?', style: display(22, weight: FontWeight.w700)),
          const SizedBox(height: 10),
          for (final a in [for (final a in store.activeAccounts) if (a.kind != AccountKind.cash) a, fresh])
            Pressable(
              onTap: () => Navigator.pop(c, a),
              child: Container(
                constraints: const BoxConstraints(minHeight: 60),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: K.chip))),
                child: Row(children: [
                  AccountBadge(a, size: 36),
                  const SizedBox(width: 12),
                  Expanded(child: Text(a.id == null ? 'Add ${a.label} as a new account' : a.label, style: body(15, weight: FontWeight.w600))),
                  if (a.id != null && a.id == _import?.account.id || a.id == null && _import?.account.id == null) const Icon(Icons.check_rounded, color: K.lime),
                ]),
              ),
            ),
        ]),
      ),
    );
    if (a != null && a.id != _import?.account.id && mounted) await _review(a);
  }

  // ---------- the phone's AI model ----------

  /// Asks the model about payments your past ones say nothing about. It only
  /// ever makes suggestions.
  Future<void> _askModel(StatementImport imp) async {
    List<List<ImportItem>> open() => [
          for (final q in imp.questions)
            if (q.first.guess == null) q,
        ];
    if (open().isEmpty) return;
    final status = await PhoneModel.status();
    if (!mounted || imp != _import) return;
    setState(() => _model = status);
    if (status != ModelStatus.ready) return;
    final asked = <ImportItem>{};
    setState(() {
      _asked = 0;
      _toAsk = open().length.clamp(0, 25);
    });
    var failures = 0;
    while (asked.length < 25 && failures < 3) {
      final q = open().where((q) => !asked.contains(q.first)).firstOrNull;
      if (q == null) break;
      final i = q.first;
      asked.add(i);
      try {
        final a = await askModel(imp.guesser, at: i.row.at, amount: i.row.amount, payee: i.payee, note: i.text.note);
        if (a != null) imp.modelSays(q, about: a.about, category: a.category, people: a.people);
      } on PlatformException {
        failures++; // busy, or used too much for now
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      if (!mounted || imp != _import || _step != _Step.review) return;
      setState(() => _asked++);
    }
    if (mounted && imp == _import) setState(() => _toAsk = 0);
  }

  Future<void> _getModel() async {
    setState(() => _downloading = true);
    final ok = await PhoneModel.download();
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _model = ok ? ModelStatus.ready : _model;
    });
    if (ok) {
      _askModel(_import!);
    } else {
      toast(context, 'The download didn\'t finish. Check your internet and try again.');
    }
  }

  // ---------- saving ----------

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final r = await StoreScope.read(context).saveImport(_import!);
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      setState(() {
        _result = r;
        _step = _Step.done;
      });
    } catch (_) {
      if (mounted) toast(context, 'It couldn\'t be saved. Nothing was changed.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _undo() async {
    await _result!.undo();
    if (!mounted) return;
    toast(context, 'Import undone');
    Navigator.pop(context);
  }

  Future<bool> _mayLeave() async {
    if (_step != _Step.review || !_import!.items.any((i) => i.byYou)) return true;
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('Leave without saving?', style: display(20, weight: FontWeight.w700)),
            content: Text('Your answers for this statement will be lost.', style: body(14, color: K.muted)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text('Stay', style: body(14, weight: FontWeight.w700, color: K.lime))),
              TextButton(onPressed: () => Navigator.pop(c, true), child: Text('Leave', style: body(14, color: K.coral))),
            ],
          ),
        ) ==
        true;
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) async {
          if (did) return;
          final nav = Navigator.of(context);
          if (await _mayLeave()) nav.pop();
        },
        child: Scaffold(
          body: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Row(children: [
                  RoundIconButton(icon: _step == _Step.done ? Icons.close_rounded : Icons.arrow_back_rounded, label: 'Back', onTap: () => Navigator.maybePop(context)),
                ]),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: reduceMotion(context) ? 0 : 250),
                  child: KeyedSubtree(
                    key: ValueKey(_step),
                    child: switch (_step) {
                      _Step.choose => _Choose(onPick: _pick),
                      _Step.reading => _Reading(page: _page, pages: _pages),
                      _Step.locked => _locked(),
                      _Step.failed => _Failed(problem: _problem, onPick: _pick),
                      _Step.review => ListenableBuilder(listenable: _import!, builder: (_, _) => _reviewList()),
                      _Step.done => _Done(result: _result!, statement: _statement!, onUndo: _undo),
                    },
                  ),
                ),
              ),
            ]),
          ),
        ),
      );

  Widget _locked() => ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 28), children: [
        Text('This PDF is locked', style: display(30)),
        const SizedBox(height: 8),
        Text('Banks lock statements with a password. The email it came with says what yours is.', style: body(14, color: K.muted, height: 1.45)),
        const SizedBox(height: 20),
        TextField(
          controller: _password,
          autofocus: true,
          obscureText: !_show,
          enableSuggestions: false,
          autocorrect: false,
          style: mono(17),
          onSubmitted: (_) => _unlock(),
          decoration: InputDecoration(
            hintText: 'PDF password',
            hintStyle: body(15, color: K.faint),
            errorText: _wrong ? 'That password didn\'t open it' : null,
            errorStyle: body(13, color: K.coral),
            filled: true,
            fillColor: K.surface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            suffixIcon: IconButton(
              tooltip: _show ? 'Hide' : 'Show',
              icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: K.muted),
              onPressed: () => setState(() => _show = !_show),
            ),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: K.line2)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: K.lime)),
            errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: K.coral)),
            focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: K.coral)),
          ),
        ),
        const SizedBox(height: 14),
        KCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Usually it is', style: body(13, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('HDFC: your Customer ID\nSBI: last 5 digits of your mobile number, then your date of birth as DDMMYY', style: body(13, color: K.muted, height: 1.5)),
          ]),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Remember it', style: body(15, weight: FontWeight.w600)),
              Text('Encrypted, on this phone only', style: body(12, color: K.muted)),
            ]),
          ),
          Switch(value: _keep, activeThumbColor: K.bg, activeTrackColor: K.lime, onChanged: (v) => setState(() => _keep = v)),
        ]),
        const SizedBox(height: 16),
        Pill('Open statement', style: PillStyle.lime, height: 56, expand: true, onTap: _unlock),
      ]);

  Widget _reviewList() {
    final imp = _import!, s = _statement!;
    final questions = imp.questions;
    final filled = imp.at(Place.filled), moneyIn = imp.at(Place.moneyIn), known = imp.at(Place.known);
    final n = imp.newCount, more = imp.completes, fix = imp.fixes;
    final first = s.rows.first.date, last = s.rows.last.date;
    final untouched = questions.where((q) => q.first.guess == null).length;

    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
          Text(_range(first, last), style: body(13, color: K.muted)),
          const SizedBox(height: 2),
          Pressable(
            onTap: _changeAccount,
            semanticLabel: 'For ${imp.account.label}. Change account',
            child: Row(children: [
              Flexible(child: Text(imp.account.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(30))),
              const SizedBox(width: 6),
              const Icon(Icons.expand_more_rounded, color: K.muted),
              if (imp.account.id == null) ...[const SizedBox(width: 6), const _Tag('New account')],
            ]),
          ),
          const SizedBox(height: 14),
          _Trust(s, imp),
          if (imp.fixes > 0) ...[
            const SizedBox(height: 10),
            _Note(Icons.build_circle_outlined, '${imp.fixes} ${imp.fixes == 1 ? 'payment was' : 'payments were'} saved the wrong way round before. Saving puts ${imp.fixes == 1 ? 'it' : 'them'} right.'),
          ],
          if (imp.corrected != null) ...[
            const SizedBox(height: 10),
            const _Note(Icons.account_balance_outlined, 'Karmify had this down as a credit card. Saving makes it a bank account.'),
          ],
          if (imp.newAccounts.isNotEmpty) ...[
            const SizedBox(height: 10),
            _Note(Icons.account_balance_outlined, 'Some were paid from ${_and([for (final a in imp.newAccounts.values) a.label])}. Saving adds ${imp.newAccounts.length == 1 ? 'that account' : 'those accounts'} too.'),
          ],
          if (questions.isNotEmpty) ...[
            const SizedBox(height: 26),
            Text('Who was this for?', style: display(22, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            _ModelLine(status: _model, asked: _asked, toAsk: _toAsk, downloading: _downloading, onDownload: _getModel),
            if (imp.suggested > 1) ...[
              const SizedBox(height: 10),
              Pill('Use all ${imp.suggested} suggestions', style: PillStyle.lime, icon: Icons.done_all_rounded, height: 48, expand: true, onTap: () {
                HapticFeedback.selectionClick();
                imp.acceptSuggestions();
              }),
            ],
            const SizedBox(height: 10),
            for (final q in questions.take(40)) ...[
              _Question(key: ValueKey(q.first.key), group: q, import: imp, onEdit: () => _edit(q)),
              const SizedBox(height: 10),
            ],
            if (questions.length > 40) Text('+${questions.length - 40} more after these', style: body(13, color: K.muted)),
            if (untouched > 1)
              Pill('The other $untouched were just me', style: PillStyle.ghost, height: 48, expand: true,
                  onTap: () => imp.justMe([for (final q in imp.questions) if (q.first.guess == null) q])),
          ],
          if (filled.isNotEmpty) ...[
            const SizedBox(height: 26),
            _Fold(
              title: 'Sorted',
              count: filled.length,
              hint: 'Tap one to change it',
              open: filled.length <= 8 || questions.isEmpty,
              children: [for (final i in filled) _Line(i, onTap: () => _edit([i]))],
            ),
          ],
          if (moneyIn.isNotEmpty) ...[
            const SizedBox(height: 18),
            _Fold(
              title: 'Money in',
              count: moneyIn.length,
              hint: 'Tap if a friend paid you back',
              open: moneyIn.length <= 6,
              children: [for (final i in moneyIn) _Line(i, onTap: () => _editMoneyIn(i))],
            ),
          ],
          if (known.isNotEmpty) ...[
            const SizedBox(height: 18),
            _Fold(
              title: 'Already in Karmify',
              count: known.length,
              hint: 'Not added again',
              open: false,
              children: [for (final i in known) _Line(i, onTap: imp.canTurn(i) ? () => _bottomSheet(_KnownSheet(item: i, import: imp)) : null)],
            ),
          ],
        ]),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        decoration: const BoxDecoration(color: K.bg, border: Border(top: BorderSide(color: K.row))),
        child: Column(children: [
          if (imp.unsorted > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('${imp.unsorted} without an answer will wait on Home', style: body(13, color: K.muted)),
            ),
          Pill(
            fix > 0 ? (n > 0 ? 'Save $n and fix $fix' : 'Fix $fix ${fix == 1 ? 'payment' : 'payments'}') : n > 0 ? 'Save $n ${n == 1 ? 'payment' : 'payments'}' : more > 0 ? 'Update $more ${more == 1 ? 'payment' : 'payments'}' : 'Nothing new in this statement',
            style: PillStyle.lime,
            height: 56,
            expand: true,
            onTap: _saving || n + more + fix == 0 ? null : _save,
          ),
        ]),
      ),
    ]);
  }

  Future<void> _edit(List<ImportItem> group) => _bottomSheet(_AnswerSheet(group: group, import: _import!));
  Future<void> _editMoneyIn(ImportItem i) => _bottomSheet(_MoneyInSheet(item: i, import: _import!));

  Future<void> _bottomSheet(Widget child) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: K.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (c) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
          child: SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 16), child: child)),
        ),
      );
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _day(DateTime d) => '${d.day} ${_months[d.month - 1]}';
String _range(DateTime a, DateTime b) => a == b ? _day(a) : a.month == b.month && a.year == b.year ? '${a.day} – ${_day(b)} ${b.year}' : '${_day(a)} – ${_day(b)} ${b.year}';

/// "You, Rahul, Amit", or "Just me".
String _names(Store store, List<String> people) => people.every((k) => k == meKey)
    ? 'Just me'
    : [if (people.contains(meKey)) 'You', for (final k in people) if (k != meKey) store.person(k).name.split(' ').first].join(', ');

/// "Priya, Karan and Dev"
String _and(List<String> names) => names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

/// Asks for a name and adds them to your people. Returns their key.
Future<String?> _addPerson(BuildContext context, StatementImport imp) async {
  final store = StoreScope.read(context);
  final typed = await askName(context);
  final key = keyFromName(typed ?? '');
  if (key.isEmpty || key == meKey) return null;
  if (!store.people.containsKey(key)) await store.savePerson(Person(key, typed!.trim(), color: store.peopleList.length));
  imp.addPerson(store.person(key));
  return key;
}

class _Choose extends StatelessWidget {
  const _Choose({required this.onPick});
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, String title, String sub) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: K.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: K.line)),
              child: Icon(icon, size: 19, color: K.lime),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: body(15, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(sub, style: body(13, color: K.muted, height: 1.4)),
              ]),
            ),
          ]),
        );
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 20), children: [
          Rise(child: Text('Bring in a whole month at once', style: display(34))),
          const SizedBox(height: 14),
          Rise(
            delay: stagger(1, stepMs: 60),
            child: Column(children: [
              step(Icons.picture_as_pdf_outlined, 'Choose your statement', 'The PDF from your bank\'s app, website or email, or the one from Google Pay, PhonePe or Paytm. Credit cards work too.'),
              step(Icons.auto_awesome_rounded, 'Karmify fills in what it can', 'Names you typed in the UPI note, and people you usually split with at each place.'),
              step(Icons.touch_app_outlined, 'You tap who the rest were for', 'One tap covers every payment to the same place.'),
            ]),
          ),
          const SizedBox(height: 14),
          Rise(
            delay: stagger(2, stepMs: 60),
            child: Row(children: [
              const Icon(Icons.lock_outline_rounded, size: 16, color: K.muted),
              const SizedBox(width: 8),
              Expanded(child: Text('Read on this phone. The PDF isn\'t uploaded anywhere.', style: body(13, color: K.muted))),
            ]),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(children: [
          Pill('Choose PDF', style: PillStyle.lime, height: 56, expand: true, onTap: onPick),
          const SizedBox(height: 10),
          Text('Or open the PDF anywhere, tap Share and pick Karmify', textAlign: TextAlign.center, style: body(13, color: K.muted)),
        ]),
      ),
    ]);
  }
}

class _Reading extends StatelessWidget {
  const _Reading({required this.page, required this.pages});
  final int page, pages;
  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 34, height: 34, child: CircularProgressIndicator(color: K.lime, strokeWidth: 3)),
          const SizedBox(height: 18),
          Text('Reading your statement', style: body(16, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(pages > 1 ? 'Page $page of $pages' : ' ', style: mono(12, weight: FontWeight.w400, color: K.muted)),
        ]),
      );
}

class _Failed extends StatelessWidget {
  const _Failed({required this.problem, required this.onPick});
  final String problem;
  final VoidCallback onPick;
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 28), children: [
        Text('Couldn\'t read that one', style: display(30)),
        const SizedBox(height: 8),
        Text(problem, style: body(15, color: K.muted, height: 1.45)),
        const SizedBox(height: 20),
        Pill('Choose another PDF', style: PillStyle.lime, height: 56, expand: true, onTap: onPick),
      ]);
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: K.chip, borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: body(11, weight: FontWeight.w600, color: K.muted)),
      );
}

/// Whether what was read can be relied on, checked against the bank's own
/// running balance.
class _Trust extends StatelessWidget {
  const _Trust(this.s, this.imp);
  final Statement s;
  final StatementImport imp;
  @override
  Widget build(BuildContext context) {
    final wrong = s.wrong + s.unread;
    final n = s.rows.length;
    int sum(bool out) => imp.items.where((i) => i.row.debit == out).fold<int>(0, (a, i) => a + i.row.amount);
    final spent = sum(true), got = sum(false);
    final unsure = imp.items.where((i) => !i.row.sure && !i.byYou).length;
    final proven = !imp.anyTurned && (s.addsUp || (s.totalsSeen && unsure == 0));
    final (IconData icon, Color color, String title, String sub) = wrong > 0
        ? (Icons.error_outline_rounded, K.coral, '$wrong ${wrong == 1 ? 'line doesn\'t' : 'lines don\'t'} add up', 'Compare the payments with your PDF before saving')
        : proven
            ? (Icons.verified_outlined, K.lime, 'All $n lines read', !s.addsUp ? 'They add up to the totals on the statement' : s.closingSeen ? 'They add up to your bank\'s closing balance of ${inr(s.rows.last.balance!)}' : 'They add up to ${inr(s.rows.last.balance!)}. Check that\'s your closing balance')
            : unsure > 0
                ? (Icons.help_outline_rounded, K.coral, 'Money in or out?', 'This statement doesn\'t say for $unsure ${unsure == 1 ? 'line' : 'lines'}, so check ${unsure == 1 ? 'it' : 'them'} before saving')
                : (Icons.info_outline_rounded, K.blue, '$n ${n == 1 ? 'line' : 'lines'} read', '${inr(spent)} out, ${inr(got)} in. ${s.card ? 'Check it against your card bill' : 'Check that this looks right'}');
    return KCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(crossAxisAlignment: proven || s.addsUp ? CrossAxisAlignment.center : CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: body(15, weight: FontWeight.w600)),
            const SizedBox(height: 1),
            Text(sub, style: body(13, color: K.muted, height: 1.35)),
            if (!proven && !s.addsUp) ...[
              const SizedBox(height: 10),
              Pill('Swap all in and out', style: PillStyle.ghost, icon: Icons.swap_vert_rounded, height: 44, onTap: () {
                HapticFeedback.selectionClick();
                imp.turnAll();
              }),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.icon, this.text);
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 17, color: K.lime),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: body(13, color: K.muted, height: 1.4))),
        ]),
      );
}

/// Turns a line around: money in becomes money out.
class _Turn extends StatelessWidget {
  const _Turn(this.group, this.import);
  final List<ImportItem> group;
  final StatementImport import;
  @override
  Widget build(BuildContext context) => Center(
        child: TextButton.icon(
          onPressed: () {
            HapticFeedback.selectionClick();
            Navigator.pop(context);
            import.turn(group);
          },
          icon: const Icon(Icons.swap_vert_rounded, size: 18, color: K.muted),
          label: Text(group.first.row.debit ? 'This was money in' : 'This was money out', style: body(14, weight: FontWeight.w600, color: K.muted)),
        ),
      );
}

/// A line that's already saved. All there is to change is its direction.
class _KnownSheet extends StatelessWidget {
  const _KnownSheet({required this.item, required this.import});
  final ImportItem item;
  final StatementImport import;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(item.payee, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(24, weight: FontWeight.w700))),
          const SizedBox(width: 12),
          Text('${item.row.debit ? '−' : '+'}${inr(item.row.amount)}', style: mono(18, color: item.row.debit ? K.text : K.blue)),
        ]),
        const SizedBox(height: 6),
        Text(item.row.narration, maxLines: 3, overflow: TextOverflow.ellipsis, style: mono(11, weight: FontWeight.w400, color: K.faint)),
        const SizedBox(height: 16),
        Text('Saved as money ${item.row.debit ? 'out' : 'in'}.', style: body(14, color: K.muted)),
        const SizedBox(height: 8),
        _Turn([item], import),
      ]);
}

class _ModelLine extends StatelessWidget {
  const _ModelLine({required this.status, required this.asked, required this.toAsk, required this.downloading, required this.onDownload});
  final ModelStatus status;
  final int asked, toAsk;
  final bool downloading;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    Text line(String t) => Text(t, style: body(13, color: K.muted, height: 1.4));
    if (toAsk > 0 && asked < toAsk) {
      return Row(children: [
        const Icon(Icons.auto_awesome_rounded, size: 15, color: K.lime),
        const SizedBox(width: 6),
        Expanded(child: line('Your phone\'s AI is looking at them: $asked of $toAsk')),
      ]);
    }
    if (status == ModelStatus.download || downloading) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: KCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Your phone has its own AI model', style: body(15, weight: FontWeight.w600)),
            const SizedBox(height: 4),
            line('It can suggest answers for places you haven\'t paid before. It works on the phone, so your payments aren\'t sent anywhere. It\'s a large download from Google, best on Wi-Fi.'),
            const SizedBox(height: 12),
            Pill(downloading ? 'Downloading…' : 'Download it once', style: PillStyle.ghost, onTap: downloading ? null : onDownload),
          ]),
        ),
      );
    }
    return line('One tap answers every payment to the same place');
  }
}

/// Payments to one payee, with the likely answers to tap.
class _Question extends StatelessWidget {
  const _Question({super.key, required this.group, required this.import, required this.onEdit});
  final List<ImportItem> group;
  final StatementImport import;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final i = group.first, g = i.guess, imp = import;
    final total = group.fold<int>(0, (a, x) => a + x.row.amount);
    final friend = imp.guesser.personNamed(i.text.payee, i.text.vpa)?.key;
    final name = friend == null ? null : store.person(friend).name.split(' ').first;

    void answer(List<String> people) {
      HapticFeedback.selectionClick();
      imp.answer(group, people, about: g != null && identical(people, g.people) ? g.about : null, category: g != null && identical(people, g.people) ? g.category : null);
    }

    String label(List<String> p) => name != null && p.length == 1 && p.single == friend ? 'I lent it to $name' : _names(store, p);
    bool same(List<String> a, List<String> b) => a.toSet().length == b.toSet().length && a.toSet().containsAll(b);
    final groups = [
      for (final p in imp.guesser.usualGroups(payee: i.text.payee, vpa: i.text.vpa, category: i.category))
        if (g == null || !same(p, g.people)) p,
    ].take(g == null ? 3 : 2);

    return KCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.payee, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(16, weight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                [
                  if (group.length > 1) '${group.length} payments' else _day(i.row.date),
                  if (i.text.note case final t?) '“$t”' else if (i.about.isNotEmpty) i.about,
                  if (i.category != SpendCategory.other) i.category.label,
                  if (i.wrong != null) 'was saved as money in',
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: body(13, color: K.muted),
              ),
            ]),
          ),
          const SizedBox(width: 10),
          Text(inr(total), style: mono(16)),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (g != null) _Answer(label(g.people), lead: true, icon: g.from == GuessFrom.model ? Icons.auto_awesome_rounded : Icons.history_rounded, onTap: () => answer(g.people)),
          for (final p in groups) _Answer(label(p), onTap: () => answer(p)),
          if (g == null || g.people.isNotEmpty) _Answer('Just me', onTap: () => answer(const [])),
          if (name != null)
            _Answer('I paid $name back', onTap: () {
              HapticFeedback.selectionClick();
              imp.settleWith(group, friend);
            }),
          if (!i.row.sure)
            _Answer('It was money in', icon: Icons.swap_vert_rounded, onTap: () {
              HapticFeedback.selectionClick();
              imp.turn(group);
            }),
          _Answer('Choose…', onTap: onEdit),
        ]),
        if (g != null) ...[
          const SizedBox(height: 8),
          Text(
            g.from == GuessFrom.model
                ? 'AI guess, so check it'
                : g.fresh.isNotEmpty
                    ? 'Adds ${_and([for (final k in g.fresh) store.person(k).name])} to your people'
                    : g.why,
            style: body(12, color: K.faint),
          ),
        ],
      ]),
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer(this.label, {required this.onTap, this.lead = false, this.icon});
  final String label;
  final VoidCallback onTap;
  final bool lead;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, maxWidth: 280),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: lead ? K.text : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: lead ? K.text : K.line2),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 15, color: lead ? K.bg : K.muted), const SizedBox(width: 6)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600, color: lead ? K.bg : K.text))),
          ]),
        ),
      );
}

/// A section that can be folded away.
class _Fold extends StatefulWidget {
  const _Fold({required this.title, required this.count, required this.hint, required this.open, required this.children});
  final String title, hint;
  final int count;
  final bool open;
  final List<Widget> children;
  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> {
  bool? _open;
  @override
  Widget build(BuildContext context) {
    final open = _open ?? widget.open;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        expanded: open,
        child: Pressable(
          onTap: () => setState(() => _open = !open),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: '${widget.title}  ', style: display(18, weight: FontWeight.w700)),
                    TextSpan(text: '${widget.count}', style: mono(13, color: K.muted)),
                  ])),
                  if (open) Text(widget.hint, style: body(12, color: K.faint)),
                ]),
              ),
              Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: K.muted),
            ]),
          ),
        ),
      ),
      if (open) ...widget.children,
    ]);
  }
}

/// One line of the statement and what it will be saved as.
class _Line extends StatelessWidget {
  const _Line(this.i, {this.onTap});
  final ImportItem i;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final known = i.place == Place.known;
    final name = i.person == null ? null : store.person(i.person!).name.split(' ').first;
    final what = i.skip
        ? 'Left out'
        : known
            ? (i.match?.note == null ? 'Matched' : paymentTitle(i.match!).about ?? 'Matched')
            : i.kind == TxnKind.transfer
                ? i.why ?? 'Moved between your accounts'
                : name != null
                    ? (i.row.debit ? 'You paid $name back' : '$name paid you back')
                    : i.kind == TxnKind.income
                        ? 'Money in'
                        : _names(store, i.people);
    final why = i.skip ? i.why : i.wrong != null ? 'Was saved as money ${i.row.debit ? 'in' : 'out'}' : (known || i.kind == TxnKind.transfer || i.byYou ? null : i.why);
    return Opacity(
      opacity: i.skip ? .45 : 1,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: K.row))),
          child: Row(children: [
            SizedBox(width: 48, child: Text(_day(i.row.date), style: mono(11, weight: FontWeight.w400, color: K.faint))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(i.payee, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600)),
                const SizedBox(height: 1),
                Text([what, if (i.about.isNotEmpty && i.kind == TxnKind.payment && !known && name == null) i.about].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: body(13, color: i.people.length > 1 || name != null ? K.text : K.muted)),
                if (why != null) Text(why, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(12, color: K.faint)),
              ]),
            ),
            const SizedBox(width: 8),
            Text('${i.row.debit ? '−' : '+'}${inr(i.row.amount)}', style: mono(13, color: i.row.debit ? K.text : K.blue)),
          ]),
        ),
      ),
    );
  }
}

/// Choose people, what it was for and the category yourself.
class _AnswerSheet extends StatefulWidget {
  const _AnswerSheet({required this.group, required this.import});
  final List<ImportItem> group;
  final StatementImport import;
  @override
  State<_AnswerSheet> createState() => _AnswerSheetState();
}

class _AnswerSheetState extends State<_AnswerSheet> {
  late final ImportItem _i = widget.group.first;
  late final List<String> _with = [
    ...switch (_i.sorted ? _i.people : _i.guess?.people ?? const <String>[]) { [] => [meKey], final p => p },
  ];
  late final _about = TextEditingController(text: _i.about);
  late SpendCategory _category = _i.category;
  bool _picked = false;

  @override
  void dispose() {
    _about.dispose();
    super.dispose();
  }

  Future<void> _new() async {
    final key = await _addPerson(context, widget.import);
    if (key == null || !mounted) return;
    setState(() {
      if (!_with.contains(key)) _with.add(key);
      // Their name isn't what it was for: "lunch rahul" becomes "lunch".
      if (_about.text == _i.about) _about.text = widget.import.guesser.namesIn(_i.text.note).about;
    });
  }

  @override
  Widget build(BuildContext context) {
    final i = _i, group = widget.group;
    final total = group.fold<int>(0, (a, x) => a + x.row.amount);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(i.payee, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(24, weight: FontWeight.w700))),
        const SizedBox(width: 12),
        Text(inr(total), style: mono(18)),
      ]),
      const SizedBox(height: 6),
      Text(i.row.narration, maxLines: 3, overflow: TextOverflow.ellipsis, style: mono(11, weight: FontWeight.w400, color: K.faint)),
      if (group.length > 1) ...[
        const SizedBox(height: 4),
        Row(children: [
          Expanded(child: Text('For all ${group.length} payments', style: body(13, color: K.muted))),
          TextButton(
            onPressed: () {
              widget.import.split(group);
              Navigator.pop(context);
            },
            child: Text('Answer one by one', style: body(13, weight: FontWeight.w600, color: K.lime)),
          ),
        ]),
      ],
      const SizedBox(height: 16),
      const SectionLabel('Split equally between'),
      PeoplePicker(
        selected: _with,
        onToggle: (k) => setState(() => _with.contains(k) ? _with.remove(k) : _with.add(k)),
        onAdd: _new,
      ),
      const SizedBox(height: 14),
      TextField(
        controller: _about,
        style: body(16),
        textCapitalization: TextCapitalization.sentences,
        onChanged: (t) {
          final c = categoryFromText(t);
          if (!_picked && c != null) setState(() => _category = c);
        },
        decoration: InputDecoration(
          labelText: 'What for',
          labelStyle: body(14, color: K.muted),
          filled: true,
          fillColor: K.bg,
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: K.line2)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: K.lime)),
        ),
      ),
      const SizedBox(height: 14),
      CategoryPicker(selected: _category, auto: !_picked, onChanged: (c) => setState(() {
      _category = c;
      _picked = true;
    })),
      const SizedBox(height: 18),
      Row(children: [
        if (group.length == 1 && i.isNew) ...[
          Pill(i.skip ? 'Put back' : 'Leave out', style: PillStyle.ghost, height: 52, onTap: () {
            widget.import.toggleSkip(i);
            Navigator.pop(context);
          }),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Pill('Done', style: PillStyle.lime, height: 52, expand: true, onTap: _with.isEmpty
              ? null
              : () {
                  widget.import.answer(group, _with.length == 1 && _with.single == meKey ? const [] : [..._with], about: _about.text.trim(), category: _category);
                  Navigator.pop(context);
                }),
        ),
      ]),
      const SizedBox(height: 6),
      _Turn(group, widget.import),
    ]);
  }
}

class _MoneyInSheet extends StatelessWidget {
  const _MoneyInSheet({required this.item, required this.import});
  final ImportItem item;
  final StatementImport import;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final i = item;
    void close(void Function() f) {
      f();
      Navigator.pop(context);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(i.payee, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(24, weight: FontWeight.w700))),
        const SizedBox(width: 12),
        Text('+${inr(i.row.amount)}', style: mono(18, color: K.blue)),
      ]),
      const SizedBox(height: 6),
      Text(i.row.narration, maxLines: 3, overflow: TextOverflow.ellipsis, style: mono(11, weight: FontWeight.w400, color: K.faint)),
      const SizedBox(height: 18),
      const SectionLabel('Did someone pay you back?'),
      PeoplePicker(
        selected: [if (i.person != null) i.person! else meKey],
        onToggle: (k) => close(() => import.settleWith([i], k == meKey ? null : k)),
        onAdd: () async {
          final key = await _addPerson(context, import);
          if (key == null || !context.mounted) return;
          close(() => import.settleWith([i], key));
        },
      ),
      const SizedBox(height: 8),
      Text(i.person == null ? 'Tap who sent it. It comes off what they owe you.' : 'It comes off what ${store.person(i.person!).name} owes you. Tap You if it\'s just money in.', style: body(13, color: K.muted, height: 1.4)),
      const SizedBox(height: 18),
      Pill(i.skip ? 'Put back' : 'Leave out', style: PillStyle.ghost, height: 52, expand: true, onTap: () => close(() => import.toggleSkip(i))),
      const SizedBox(height: 6),
      _Turn([i], import),
    ]);
  }
}

class _Done extends StatelessWidget {
  const _Done({required this.result, required this.statement, required this.onUndo});
  final Imported result;
  final Statement statement;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final r = result;
    final month = DateTime(statement.rows.last.date.year, statement.rows.last.date.month);
    final stats = store.monthStats(month);
    final owing = store.balances.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));

    Widget fact(IconData icon, String text, {Color color = K.lime}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: body(15, height: 1.35))),
          ]),
        );
    String count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 20), children: [
          Rise(
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(color: K.lime, borderRadius: BorderRadius.circular(28)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('You spent in ${_months[month.month - 1]}', style: body(14, weight: FontWeight.w600, color: K.bg)),
                const SizedBox(height: 8),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(inr(stats.mine), style: display(52, color: K.bg))),
                const SizedBox(height: 6),
                Text(stats.fronted > 0 ? 'and paid ${inr(stats.fronted)} for others' : 'all of it for yourself', style: body(14, color: K.bg)),
              ]),
            ),
          ),
          const SizedBox(height: 18),
          Rise(
            delay: stagger(1, stepMs: 60),
            child: Column(children: [
              if (r.added > 0) fact(Icons.check_rounded, '${count(r.added, 'payment', 'payments')} added'),
              if (r.fixed > 0) fact(Icons.build_circle_outlined, '${count(r.fixed, 'payment', 'payments')} put right: money in and out were swapped'),
              if (r.completed > 0) fact(Icons.link_rounded, '${count(r.completed, 'payment', 'payments')} you already had, now matched with your bank'),
              if (r.balanced) fact(Icons.account_balance_outlined, '${r.account.label} is at ${inr(store.accountBalance[r.account.id] ?? 0)}, going by your bank\'s own balance'),
              if (r.unsorted > 0) fact(Icons.edit_note_rounded, '${count(r.unsorted, 'payment waits', 'payments wait')} on Home for you to say who it was for', color: K.coral),
            ]),
          ),
          if (owing.isNotEmpty) ...[
            const SizedBox(height: 18),
            Rise(
              delay: stagger(2, stepMs: 60),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SectionLabel('Who owes you now'),
                KCard(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Column(children: [
                    for (final e in owing.take(6))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(children: [
                          Avatar(store.person(e.key), size: 32),
                          const SizedBox(width: 12),
                          Expanded(child: Text(store.person(e.key).name, style: body(15, weight: FontWeight.w600))),
                          Text(inr(e.value), style: mono(14, color: K.lime)),
                        ]),
                      ),
                  ]),
                ),
              ]),
            ),
          ],
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Row(children: [
          Pill('Undo', style: PillStyle.ghost, height: 56, onTap: onUndo),
          const SizedBox(width: 10),
          Expanded(child: Pill('Done', style: PillStyle.lime, height: 56, expand: true, onTap: () => Navigator.pop(context))),
        ]),
      ),
    ]);
  }
}
