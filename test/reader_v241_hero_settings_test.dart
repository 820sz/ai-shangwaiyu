// v2.41 · 阅读器：有封面 → 标题 → 插图 → 正文；无封面不占位；阅读设置删 slop 小字。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/input/material_reader_screen.dart';
import 'package:readflow/services/database.dart';

import 'reader_v239_harness.dart';

Future<void> _pumpHero(
  WidgetTester tester,
  int materialId, {
  required Widget Function(BuildContext context, String url) coverBuilder,
}) async {
  tester.view.physicalSize = const Size(390, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: readerTestTheme(dark: false),
    home: MaterialReaderScreen(
      materialId: materialId,
      heroCoverBuilder: coverBuilder,
    ),
  ));
  await settleReader(tester);
}

Future<void> _setCover(WidgetTester tester, int id, String? url) async {
  await tester.runAsync(() async {
    final db = await DatabaseService.database;
    await db.update(
      'materials',
      <String, Object?>{'cover_url': url},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v241_hero');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('有封面：标题 → 插图 → 正文', (tester) async {
    await _setCover(tester, env.materialId, 'https://example.com/quiet-cover.jpg');
    await _pumpHero(
      tester,
      env.materialId,
      coverBuilder: (BuildContext context, String url) => const ColoredBox(
        key: ValueKey<String>('test-hero-image'),
        color: Color(0xFF5B6DB3),
      ),
    );
    expect(find.byKey(const ValueKey<String>('reader-dock-toolbox')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-hero-cover')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('test-hero-image')), findsOneWidget);

    final double titleY = tester.getTopLeft(find.text('The Quiet Hour')).dy;
    final double coverY =
        tester.getTopLeft(find.byKey(const ValueKey<String>('reader-hero-cover'))).dy;
    final double bodyY = tester
        .getTopLeft(find.textContaining('For decades the office celebrated'))
        .dy;
    expect(titleY, lessThan(coverY), reason: '插图应在标题之后');
    expect(coverY, lessThan(bodyY), reason: '插图应在正文之前（标题→插图→正文）');
    await disposeReader(tester);
  });

  testWidgets('无封面不占位；阅读设置没有两条 slop 小字', (tester) async {
    await _setCover(tester, env.materialId, null);
    await _pumpHero(
      tester,
      env.materialId,
      coverBuilder: (BuildContext context, String url) => const SizedBox.shrink(),
    );
    expect(find.byKey(const ValueKey<String>('reader-hero-cover')), findsNothing,
        reason: '没有封面就不占位');
    expect(find.text('The Quiet Hour'), findsOneWidget);

    await openReaderSettings(tester);
    expect(find.text('皮肤、纸张与字号存进本机设置，下次打开还是这个样子。'),
        findsNothing,
        reason: '阅读设置脚注是 slop，已删');
    expect(
      find.text('全玻璃阅读的纸面颜色跟随 App 的浅色 / 深色主题；工具坞与弹层始终是玻璃。'),
      findsNothing,
      reason: 'A 皮肤工程解释是 slop，已删',
    );
    // 必要内容还在
    expect(find.textContaining('阅读设置'), findsWidgets);
    expect(find.textContaining('字号'), findsWidgets);
    await closeSheet(tester);
    await disposeReader(tester);
  });
}
