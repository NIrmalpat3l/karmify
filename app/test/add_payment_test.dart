import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/categories.dart';
import 'package:karmify/data/models.dart';
import 'package:karmify/data/store.dart';
import 'package:karmify/ui/home_screen.dart';
import 'package:karmify/ui/theme.dart';
import 'package:karmify/ui/widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Store store;
  var model = 'none';
  final prompts = <String>[];
  final now = DateTime.now();
  DateTime day(int ago) => DateTime(now.year, now.month, now.day - ago);

  setUpAll(() => plainFonts = true);
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    model = 'none';
    prompts.clear();
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('karmify/ai'), (c) async {
      if (c.method == 'status') return model;
      prompts.add((c.arguments as Map)['prompt'] as String);
      return 'movie | fun | me amit';
    });
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final dir = await Directory.systemTemp.createTemp('karmify_add');
    await databaseFactory.setDatabasesPath(dir.path);
    store = await Store.open();
    await store.savePerson(const Person('rahul', 'Rahul Kumar'));
    await store.savePerson(const Person('amit', 'Amit Singh', color: 1));
    await store.recordManual(amount: 30000, note: 'dinner ### me rahul', payee: 'Sharma Dhaba', at: day(9));
    await store.recordManual(amount: 34000, note: 'dinner ### me rahul', payee: 'Sharma Dhaba', at: day(5));
    await store.recordManual(amount: 4000, note: 'chai', payee: 'Tapri', at: day(3));
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> show(WidgetTester t, {Size size = const Size(1080, 2340)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(StoreScope(store: store, child: MaterialApp(theme: ThemeData.dark(), home: Scaffold(body: HomeScreen(onSeeAll: () {}, onAccounts: () {})))));
    await settle(t);
    await t.scrollUntilVisible(find.text('Add payment'), 80, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Add payment'));
    await settle(t);
    expect(find.text('Add a payment'), findsOneWidget);
    expect(find.text('Pay with UPI app'), findsNothing, reason: 'nothing about paying');
  }

  testWidgets('a place you know fills in the usual split', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField).at(0), '450');
    await t.enterText(find.byType(TextField).at(1), 'sha');
    await settle(t);
    expect(find.widgetWithText(Pill, 'Tapri'), findsNothing);
    await t.tap(find.widgetWithText(Pill, 'Sharma Dhaba'));
    await settle(t);
    await t.scrollUntilVisible(find.text('Split 2 ways'), 100, scrollable: find.byType(Scrollable).first);
    await t.scrollUntilVisible(find.text('Yesterday'), -100, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Yesterday'));
    await settle(t);
    await t.tap(find.text('Save ₹450'));
    await settle(t);

    final x = store.txns.firstWhere((x) => x.amount == 45000);
    expect((x.counterparty, x.note, x.category, x.at, x.hasTime), ('Sharma Dhaba', 'dinner ### me rahul', SpendCategory.food, day(1), false));
    expect(store.balances['rahul'], 15000 + 17000 + 22500);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('today is saved with the time, for just you', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField).at(0), '20.50');
    await settle(t);
    await t.tap(find.textContaining('Save ₹20'));
    await settle(t);
    final x = store.txns.firstWhere((x) => x.amount == 2050);
    expect((x.hasTime, x.counterparty, store.balances['amit'] ?? 0), (true, null, 0));
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('the AI model is asked about a new place, and only suggests', (t) async {
    model = 'ready';
    await show(t);
    await t.enterText(find.byType(TextField).at(0), '600');
    await t.enterText(find.byType(TextField).at(1), 'PVR Cinemas');
    await settle(t);
    expect(prompts.single, contains('PVR Cinemas | 600'));
    final guess = find.textContaining('AI guess');
    await t.scrollUntilVisible(guess, 100, scrollable: find.byType(Scrollable).first);
    // One place in the examples isn't enough to say who shared it.
    expect(find.text('AI guess: movie'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Just you'), 100, scrollable: find.byType(Scrollable).first);
    expect(find.text('Untitled payment'), findsOneWidget, reason: 'not filled in by itself');
    await t.scrollUntilVisible(guess, -100, scrollable: find.byType(Scrollable).first);
    await t.tap(guess);
    await settle(t);
    await t.scrollUntilVisible(find.text('Just you'), 100, scrollable: find.byType(Scrollable).first);
    expect(find.text('movie'), findsWidgets);
  });

  testWidgets('fits a small phone with large text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await show(t, size: const Size(960, 1700));
    expect(t.takeException(), isNull);
  });
}
