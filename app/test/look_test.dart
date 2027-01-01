import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/data/store.dart';
import 'package:karmify/main.dart';
import 'package:karmify/platform/upi.dart';
import 'package:karmify/ui/coupon.dart';
import 'package:karmify/ui/theme.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

/// Light, dark, and moving less when the phone asks for that.
void main() {
  late Store store;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Upi.forgetApps();
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('karmify/upi'), (c) async => c.method == 'apps' || c.method == 'lateReplies' ? <Object?>[] : null);
    m.setMockMethodCallHandler(const MethodChannel('karmify/share'), (c) async => null);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await databaseFactory.setDatabasesPath((await Directory.systemTemp.createTemp('karmify_look')).path);
    store = await Store.open();
    await store.loadSample();
  });
  tearDown(() => K.now = Palette.light);

  Future<List<int>> picture(WidgetTester t) async {
    final image = await t.runAsync(() => t.renderObject<RenderRepaintBoundary>(find.byKey(const Key('picture'))).toImage());
    return (await t.runAsync(() => image!.toByteData(format: ui.ImageByteFormat.rawRgba)))!.buffer.asUint8List();
  }

  Widget app({Key? key}) => RepaintBoundary(key: const Key('picture'), child: KarmifyApp(key: key, store: store));

  testWidgets('choosing dark recolours everything already on screen, and light brings it back', (t) async {
    await t.pumpWidget(app(key: UniqueKey()));
    await settle(t);
    final light = await picture(t);

    await t.runAsync(() => store.setAppearance(ThemeMode.dark));
    await settle(t);
    final switched = await picture(t);
    expect(switched, isNot(light));

    // Exactly what you'd see had it been dark from the start.
    await t.pumpWidget(app(key: UniqueKey()));
    await settle(t);
    expect(await picture(t), switched);

    await t.runAsync(() => store.setAppearance(ThemeMode.light));
    await settle(t);
    expect(await picture(t), light);
  });

  testWidgets('System follows the phone', (t) async {
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    await t.pumpWidget(app());
    await settle(t);
    expect(K.isDark, isFalse);
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await settle(t);
    expect(K.isDark, isTrue);
  });

  test('the choice is kept, and outlives deleting everything', () async {
    await store.setAppearance(ThemeMode.dark);
    expect((await Store.open()).appearance.value, ThemeMode.dark);
    await store.wipe();
    expect(store.appearance.value, ThemeMode.dark);
    expect((await Store.open()).appearance.value, ThemeMode.dark);
  });

  testWidgets('the coupon tears, or is simply torn when the phone asks for less motion', (t) async {
    double torn() => t.widget<Coupon>(find.byType(Coupon)).torn;
    Widget coupon(bool still) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: TearingCoupon(key: ValueKey(still), main: const Text('main'), stubs: const [Text('a'), Text('b')]),
          ),
        );
    await t.pumpWidget(coupon(false));
    expect(torn(), 0);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(torn(), inExclusiveRange(0, 1));
    await t.pumpAndSettle();
    expect(torn(), 1);

    await t.pumpWidget(coupon(true));
    expect(torn(), 1);
  });

  testWidgets('what you tap says what it is, and is big enough to hit', (t) async {
    final semantics = t.ensureSemantics();
    t.view.devicePixelRatio = 3;
    t.view.physicalSize = const Size(1080, 2340);
    addTearDown(t.view.reset);
    await t.pumpWidget(app());
    await settle(t);
    for (final tab in ['Home', 'Activity', 'People', 'Accounts']) {
      await t.tap(find.text(tab).last);
      await settle(t, times: 3);
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline), reason: tab);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline), reason: tab);
      await expectLater(t, meetsGuideline(textContrastGuideline), reason: tab);
    }
    semantics.dispose();
  });
}
