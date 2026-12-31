import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/guess.dart';
import 'package:karmify/core/model_prompt.dart';
import 'package:karmify/core/categories.dart';
import 'package:karmify/core/statement.dart';
import 'package:karmify/data/models.dart';
import 'package:karmify/data/store.dart';
import 'package:karmify/platform/pdf_words.dart';
import 'package:karmify/ui/import_screen.dart';
import 'package:karmify/ui/theme.dart';
import 'package:karmify/ui/widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'layouts_test.dart' as made;
import 'statements/pdfium.dart';

void main() {
  late Store store;
  late List<Word> words;
  final kept = <String>[];
  var model = 'none';
  final prompts = <String>[];

  setUpAll(() async {
    plainFonts = true;
    await loadPdfium();
    words = await readPdfWords('test/statements/hdfc_email.pdf');
  });

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    kept.clear();
    prompts.clear();
    model = 'none';
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('karmify/statement'), (c) async => switch (c.method) {
          'pick' => {'path': 'nowhere.pdf', 'name': 'Dec.pdf'},
          'passwords' => [...kept],
          'remember' => kept.add(c.arguments as String),
          _ => null,
        });
    m.setMockMethodCallHandler(const MethodChannel('karmify/ai'), (c) async {
      if (c.method == 'status') return model;
      if (c.method == 'ask') {
        prompts.add((c.arguments as Map)['prompt'] as String);
        return 'pizza night | food | me rahul stranger';
      }
      return null;
    });
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = await Directory.systemTemp.createTemp('karmify_screen');
    await databaseFactory.setDatabasesPath(dir.path);
    store = await Store.open();
    await store.savePerson(const Person('rahul', 'Rahul Kumar'));
    await store.savePerson(const Person('amit', 'Amit Singh', color: 1));
  });

  Future<void> show(WidgetTester t, {String? lock}) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: ImportScreen(
          read: (path, {password, progress}) async => lock == null || password == lock ? words : throw PdfLocked(),
        ),
      ),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('Choose PDF'));
    await settle(t);
  }

  testWidgets('a locked statement, answers, saving and undo', (t) async {
    await t.runAsync(() async {});
    await show(t, lock: '98765432');
    expect(find.text('This PDF is locked'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'nope');
    await t.tap(find.text('Open statement'));
    await settle(t);
    expect(find.text('That password didn\'t open it'), findsOneWidget);
    await t.enterText(find.byType(TextField), '98765432');
    await t.tap(find.text('Open statement'));
    await settle(t);
    expect(kept, ['98765432']);

    expect(find.text('HDFC ••4321'), findsOneWidget);
    expect(find.text('New account'), findsOneWidget);
    expect(find.text('All 15 lines read'), findsOneWidget);
    expect(find.text('Who was this for?'), findsOneWidget);
    // Two to the canteen, as one question.
    await t.scrollUntilVisible(find.text('Hostel Canteen'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('2 payments'), findsOneWidget);

    await t.scrollUntilVisible(find.textContaining('were just me'), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.textContaining('were just me'));
    await settle(t);
    expect(find.text('Save 15 payments'), findsOneWidget);
    await t.tap(find.text('Save 15 payments'));
    await settle(t);
    expect(find.text('You spent in Dec'), findsOneWidget);
    expect(store.txns.length, 15);
    expect(store.balances['rahul'], isPositive);

    await t.tap(find.text('Undo'));
    await settle(t);
    expect(store.txns, isEmpty);
    expect(store.accounts, isEmpty);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('choosing people for one payment', (t) async {
    await show(t);
    final list = find.byType(Scrollable).first;
    await t.scrollUntilVisible(find.text('Decathlon Sports In'), 200, scrollable: list);
    final choose = find.descendant(of: find.ancestor(of: find.text('Decathlon Sports In'), matching: find.byType(KCard)), matching: find.text('Choose…'));
    await Scrollable.ensureVisible(t.element(find.text('Decathlon Sports In')), alignment: .2); // clear of the Save bar
    await settle(t);
    await t.tap(choose);
    await settle(t);
    await t.tap(find.text('Rahul Kumar').last);
    await t.enterText(find.byType(TextField), 'football');
    await settle(t);
    await t.tap(find.text('Done'));
    await settle(t);
    await t.scrollUntilVisible(find.textContaining('You, Rahul · football'), 200, scrollable: list);
    // Leaving asks first.
    await t.tap(find.byIcon(Icons.arrow_back_rounded));
    await settle(t);
    expect(find.text('Leave without saving?'), findsOneWidget);
    await t.tap(find.text('Stay'));
    await settle(t);
  });

  testWidgets('new names in a note are added with one tap', (t) async {
    await show(t);
    final list = find.byType(Scrollable).first;
    await t.scrollUntilVisible(find.text('Adds Priya and Karan to your people'), 200, scrollable: list);
    await Scrollable.ensureVisible(t.element(find.text('Pizza Point')), alignment: .2);
    await settle(t);
    await t.tap(find.text('You, Priya, Karan'));
    await settle(t);
    expect(find.text('Adds Priya and Karan to your people'), findsNothing);
    await t.scrollUntilVisible(find.textContaining('You, Priya, Karan · pizza'), 200, scrollable: list);
    await t.tap(find.textContaining('Save 15'));
    await settle(t);
    expect(store.balances['priya'], 32000);
    expect(store.people['karan']!.name, 'Karan');
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('the AI model fills the gaps, but can\'t invent people', (t) async {
    model = 'ready';
    await show(t);
    await settle(t);
    expect(prompts, isNotEmpty);
    expect(prompts.first, contains('People: me, amit, rahul'));
    // "stranger" isn't anyone you know, so that part is dropped.
    expect(find.textContaining('AI guess'), findsNothing);
    await t.scrollUntilVisible(find.textContaining('pizza night'), 200, scrollable: find.byType(Scrollable).first);
  });

  testWidgets('swapping money in and out, and putting saved ones right', (t) async {
    // As it was read before: all of it money in.
    List<Word> page(bool flip) {
      final p = made.Page()..at(30, 'SOME BANK')..next(30)..at(30, 'Date')..at(100, 'Particulars')..at(300, flip ? 'Credit' : 'Debit')..at(420, flip ? 'Debit' : 'Credit')..next();
      for (final (d, n, a) in [('01', 'SHARMA DHABA', '450.00'), ('02', 'CANTEEN', '60.00')]) {
        p..at(30, '$d/12/2026')..at(100, 'POS $n')..at(330, a, right: true)..next();
      }
      return p.words;
    }

    final hdfc = words;
    addTearDown(() => words = hdfc);
    words = page(true);
    await show(t);
    expect(find.text('2 lines read'), findsOneWidget);
    expect(find.textContaining('₹0 out, ₹510 in'), findsOneWidget);
    await t.tap(find.text('Save 2 payments'));
    await settle(t);
    expect(store.txns.every((x) => x.isIncome), isTrue);
    await t.tap(find.byIcon(Icons.close_rounded));
    await settle(t);

    words = page(false);
    await t.pumpWidget(const SizedBox());
    await show(t);
    expect(find.textContaining('2 payments were saved the wrong way round'), findsOneWidget);
    expect(find.textContaining('was saved as money in'), findsWidgets);
    // There and back again.
    await t.tap(find.text('Swap all in and out'));
    await settle(t);
    expect(find.text('Update 2 payments'), findsOneWidget);
    await t.tap(find.text('Swap all in and out'));
    await settle(t);
    await t.tap(find.text('Fix 2 payments'));
    await settle(t);
    expect(find.textContaining('2 payments put right'), findsOneWidget);
    expect(store.txns.length, 2);
    expect(store.txns.every((x) => x.isPayment), isTrue);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('fits a small phone with large text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await show(t);
    t.view.physicalSize = const Size(960, 1700);
    await settle(t);
    expect(t.takeException(), isNull);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await settle(t);
    expect(t.takeException(), isNull);
  });

  test('reading the model\'s answer', () {
    const people = <Known>[(key: 'rahul', name: 'Rahul', vpa: null)];
    final a = readModelAnswer('Lunch | food | me rahul', people)!;
    expect((a.about, a.category, a.people!.join(' ')), ('lunch', SpendCategory.food, 'me rahul'));
    expect(readModelAnswer('- = tea | food | me', people)!.people, isEmpty);
    expect(readModelAnswer('x | food | bob', people)!.people, isNull);
    expect(readModelAnswer('I think this was lunch.', people), isNull);
    expect(readModelAnswer(null, people), isNull);
  });
}

/// The database answers in real time, so give it some between frames.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 150));
  }
}
