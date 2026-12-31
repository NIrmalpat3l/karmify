import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/categories.dart';
import 'package:karmify/core/statement.dart';
import 'package:karmify/data/models.dart';
import 'package:karmify/data/store.dart';
import 'package:karmify/main.dart';
import 'package:karmify/platform/pdf_words.dart';
import 'package:karmify/platform/statement_files.dart';
import 'package:karmify/platform/upi.dart';
import 'package:karmify/ui/accounts_screen.dart';
import 'package:karmify/ui/done_screen.dart';
import 'package:karmify/ui/import_screen.dart';
import 'package:karmify/ui/pay_request_screen.dart';
import 'package:karmify/ui/pay_sheet.dart';
import 'package:karmify/ui/people_screen.dart';
import 'package:karmify/ui/return_setup_screen.dart';
import 'package:karmify/ui/settings_screen.dart';
import 'package:karmify/ui/shell.dart';
import 'package:karmify/ui/theme.dart';
import 'package:karmify/ui/upi_picker.dart';
import 'package:karmify/ui/waiting_screen.dart';
import 'package:karmify/ui/widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'statements/pdfium.dart';
import 'support.dart';

/// Opens every screen in light, dark and with text twice as large, on a small
/// phone too. A screen that overflows or throws fails.
///
/// To look at them: set KARMIFY_SHOTS to a folder, and they're saved there.
final _shots = Platform.environment['KARMIFY_SHOTS'];

const _gpay = UpiApp('com.google.android.apps.nbu.paisa.user', 'GPay', null);

enum Look2 {
  light(Size(360, 780), 1),
  dark(Size(360, 780), 1),
  large(Size(360, 780), 2),
  small(Size(320, 568), 1.3);

  const Look2(this.size, this.text);
  final Size size;
  final double text;
}

void main() {
  late Store store;
  late List<Word> words;
  var access = false;

  setUpAll(() async {
    await loadFonts();
    await loadPdfium();
    words = await readPdfWords('test/statements/hdfc_email.pdf');
  });

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    access = false;
    Upi.forgetApps();
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('karmify/upi'), (c) async => switch (c.method) {
          'returnAccess' => {'screens': access, 'front': access},
          'apps' => [
              for (final (i, n) in ['GPay', 'super.money', 'PayZapp', 'PhonePe', 'HDFC Bank', 'Paytm'].indexed) {'package': i == 0 ? _gpay.package : 'app$i', 'label': n, 'icon': null},
            ],
          'pay' => <String, Object?>{'resultCode': 0, 'raw': null},
          'lateReplies' => <Object?>[],
          'remind' || 'pinEntered' => null,
          _ => true,
        });
    m.setMockMethodCallHandler(const MethodChannel('karmify/ai'), (c) async => c.method == 'status' ? 'none' : null);
    m.setMockMethodCallHandler(const MethodChannel('karmify/statement'), (c) async => switch (c.method) {
          'pick' => {'path': 'nowhere.pdf', 'name': 'Dec.pdf'},
          'passwords' => <String>[],
          _ => null,
        });
    m.setMockMethodCallHandler(const MethodChannel('karmify/share'), (c) async => null);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('karmify_looks')).path);
    store = await Store.open();
  });

  /// Someone who has used it for a while.
  Future<void> fill() async {
    final now = DateTime.now();
    DateTime ago(int days, [int hours = 0]) => now.subtract(Duration(days: days, hours: hours, minutes: 12));
    for (final (i, n) in ['Rahul', 'Amit', 'Karan', 'Priya', 'Dev Anandkumar'].indexed) {
      await store.savePerson(Person(n.split(' ').first.toLowerCase(), n, vpa: '${n.toLowerCase().split(' ').first}@okaxis', color: i));
    }
    final hdfc = await store.saveAccount(const Account(name: 'HDFC Savings', kind: AccountKind.bank, last4: '4321', opening: 2450000, color: 0));
    final sbi = await store.saveAccount(const Account(name: 'SBI', kind: AccountKind.bank, last4: '0917', opening: 420000, color: 3));
    final cash = await store.saveAccount(const Account(name: 'Cash', kind: AccountKind.cash, opening: 120000, color: 5));
    final card = await store.saveAccount(const Account(name: 'Rupay card', kind: AccountKind.card, last4: '7788', color: 2));
    await store.addIncome(accountId: sbi, amount: 800000, from: 'Home', note: 'Monthly allowance', at: ago(9));
    await store.transfer(from: hdfc, to: cash, amount: 200000, note: 'ATM', at: ago(8));
    await store.recordManual(amount: 64000, note: 'Movie night ### me rahul amit karan', payee: 'PVR Cinemas', via: 'PayZapp', accountId: card, at: ago(7), category: SpendCategory.entertainment);
    await store.recordManual(amount: 21950, note: 'Recharge', payee: 'Airtel', via: 'GPay', accountId: hdfc, at: ago(6), category: SpendCategory.bills);
    await store.recordManual(amount: 112000, note: 'Groceries for the room ### rahul:400 amit:300 me', payee: 'DMart', via: 'GPay', accountId: sbi, at: ago(4), category: SpendCategory.groceries);
    await store.recordManual(amount: 18000, note: 'Maggi run ### me rahul karan', payee: 'Hostel canteen', via: 'Cash', accountId: cash, at: ago(2, 3), category: SpendCategory.food);
    await store.recordManual(amount: 54000, note: 'Biryani night ### me rahul amit', payee: 'Sharma Dhaba', via: 'super.money', accountId: hdfc, at: ago(0, 2), category: SpendCategory.food);
    await store.theyPaid('priya', 31000, 'Auto to station');
  }

  Txn paid(String payee) => store.txns.firstWhere((t) => t.counterparty == payee);
  PendingPayment draft([String note = 'Biryani night ### me rahul amit']) => PendingPayment(54000, note, 'Sharma Dhaba', 'shop@okaxis', DateTime.now(), via: 'GPay', app: _gpay.package);

  void screen(String name, Widget Function() home, {bool filled = true, Future<void> Function()? data, Future<void> Function(WidgetTester t)? then, List<Look2> looks = Look2.values, bool live = false}) {
    for (final look in looks) {
      testWidgets('$name ${look.name}', (t) async {
        t.view.devicePixelRatio = 3;
        t.view.physicalSize = look.size * 3;
        t.view.padding = t.view.viewPadding = const FakeViewPadding(top: 96, bottom: 48);
        t.platformDispatcher.textScaleFactorTestValue = look.text;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(() => K.now = Palette.light);
        await t.runAsync(() async {
          if (filled) await fill();
          await data?.call();
        });
        final picture = GlobalKey();
        await t.pumpWidget(RepaintBoundary(
          key: picture,
          child: StoreScope(store: store, child: KarmifyLook(mode: look == Look2.dark ? ThemeMode.dark : ThemeMode.light, home: home())),
        ));
        await settle(t, times: live ? 4 : 6);
        await then?.call(t);
        await settle(t, times: live ? 1 : 4);
        expect(t.takeException(), isNull);
        if (_shots case final dir?) {
          final image = await t.runAsync(() => (picture.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2));
          final png = await t.runAsync(() => image!.toByteData(format: ui.ImageByteFormat.png));
          File('$dir/$name-${look.name}.png')
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(png!.buffer.asUint8List());
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 6));
      });
    }
  }

  Future<void> tab(WidgetTester t, String label) async {
    await t.tap(find.text(label).last);
    await settle(t, times: 3);
  }

  Future<void> down(WidgetTester t, double by) async {
    await t.drag(find.byType(Scrollable).first, Offset(0, -by), warnIfMissed: false);
    await settle(t, times: 2);
  }

  group('tabs', () {
    screen('home-empty', () => const Shell(), filled: false);
    screen('home', () => const Shell());
    screen('home-down', () => const Shell(), then: (t) => down(t, 420));
    screen('home-busy', () => const Shell(), data: () async {
      await store.recordManual(amount: 23000, note: '', payee: 'Zepto', at: DateTime.now().subtract(const Duration(hours: 5)));
      store.waiting = [draft()];
    }, looks: [Look2.light, Look2.large]);
    screen('activity', () => const Shell(), then: (t) async {
      await tab(t, 'Activity');
      if (DateTime.now().day < 10) await t.tap(find.byTooltip('Previous month'));
    });
    screen('spending', () => const Shell(), then: (t) async {
      await tab(t, 'Activity');
      if (DateTime.now().day < 10) await t.tap(find.byTooltip('Previous month'));
      await settle(t, times: 2);
      await t.tap(find.text('Spending'));
      await settle(t, times: 2);
      await Scrollable.ensureVisible(t.element(find.text('Groceries').first), alignment: .3);
      await settle(t, times: 1);
      await t.tap(find.text('Groceries').first);
    });
    screen('people', () => const Shell(), then: (t) => tab(t, 'People'));
    screen('people-empty', () => const Shell(), filled: false, then: (t) => tab(t, 'People'), looks: [Look2.light]);
    screen('they-paid', () => const Shell(), then: (t) async {
      await tab(t, 'People');
      await t.tap(find.text('They paid'));
    });
    screen('accounts', () => const Shell(), then: (t) => tab(t, 'Accounts'));
    screen('accounts-empty', () => const Shell(), filled: false, then: (t) => tab(t, 'Accounts'), looks: [Look2.light]);
  });

  group('details', () {
    screen('person', () => const PersonScreen(personKey: 'rahul'));
    screen('person-owe', () => const PersonScreen(personKey: 'priya'), looks: [Look2.light, Look2.dark]);
    screen('person-square', () => const PersonScreen(personKey: 'dev'), looks: [Look2.light]);
    screen('settle', () => const PersonScreen(personKey: 'rahul'), then: (t) => t.tap(find.text('Settle up')));
    screen('edit-person', () => const PersonScreen(personKey: 'rahul'), then: (t) => t.tap(find.byTooltip('Edit Rahul')), looks: [Look2.light]);
    screen('account', () => const AccountScreen(accountId: 1));
    screen('account-edit', () => const AccountScreen(accountId: 1), then: (t) => t.tap(find.byTooltip('Edit account')));
    screen('transfer', () => const AccountScreen(accountId: 1), then: (t) => t.tap(find.text('Transfer')));
    screen('settings', () => const SettingsScreen());
    screen('settings-down', () => const SettingsScreen(), then: (t) => down(t, 600), looks: [Look2.light, Look2.large]);
    screen('return-setup', () => const ReturnSetupScreen());
    screen('delete', () => const SettingsScreen(), then: (t) async {
      await t.scrollUntilVisible(find.text('Delete everything'), 200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('Delete everything'));
    }, looks: [Look2.light, Look2.dark]);
  });

  group('paying', () {
    screen('pay', () => const PaySheet.pay());
    screen('add', () => const PaySheet.add());
    screen('tag', () => PaySheet.tag(paid('Sharma Dhaba')));
    screen('tag-down', () => PaySheet.tag(paid('Sharma Dhaba')), then: (t) => down(t, 380));
    screen('tag-custom', () => PaySheet.tag(paid('DMart')), then: (t) => down(t, 420));
    screen('request', () => const PayRequestScreen(PayRequest('upi://pay?pa=foods@hdfc&pn=Test%20Foods&am=249&cu=INR&mc=5812&tr=1', 'Test Foods App')));
    screen('request-bad', () => const PayRequestScreen(PayRequest('upi://nothing', 'Test Foods App')), looks: [Look2.light]);
    screen('picker', () => Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => UpiPicker.show(c, amount: 54000, payee: 'Sharma Dhaba', lastUsed: 'app1'), child: const Text('open')))),
        then: (t) => t.tap(find.text('open')));
    screen('paying', () => WaitingScreen(payment: draft(), launch: (p, {bool inside = false}) => Future.delayed(const Duration(seconds: 5), () => (opened: true, filled: true, status: null, txn: null))),
        live: true);
    screen('asking', () => WaitingScreen(payment: draft()));
    screen('failed', () => WaitingScreen(payment: draft(), failed: true, byLink: true, launch: (p, {bool inside = false}) async => (opened: true, filled: true, status: null, txn: null)));
    screen('done', () => DoneScreen(txn: paid('Sharma Dhaba'), label: 'Paid with GPay'));
    screen('done-alone', () => DoneScreen(txn: paid('Airtel'), label: 'Recorded'), looks: [Look2.light, Look2.dark]);
  });

  group('import', () {
    Widget import({bool locked = false}) => ImportScreen(read: (path, {password, progress}) async => locked ? throw PdfLocked() : words);
    Future<void> choose(WidgetTester t) async {
      await t.tap(find.text('Choose PDF'));
      await settle(t);
    }

    screen('import', import);
    screen('import-locked', () => import(locked: true), then: choose);
    screen('review', import, then: choose);
    screen('review-down', import, then: (t) async {
      await choose(t);
      await down(t, 1500);
    });
    screen('review-answer', import, then: (t) async {
      await choose(t);
      await t.scrollUntilVisible(find.text('Choose…').first, 120, scrollable: find.byType(Scrollable).first);
      await Scrollable.ensureVisible(t.element(find.text('Choose…').first), alignment: .4);
      await settle(t, times: 1);
      await t.tap(find.text('Choose…').first);
    });
    screen('imported', import, then: (t) async {
      await choose(t);
      await t.tap(find.textContaining(RegExp('^Save ')));
    });
    screen('import-failed', () => ImportScreen(file: const StatementFile('x.pdf', 'x.pdf'), read: (path, {password, progress}) async => <Word>[]), looks: [Look2.light]);
  });
}
