import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/providers/article_provider.dart';
import 'package:readflow/providers/vocab_provider.dart';
import 'package:readflow/screens/input/input_home.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/material_cover_backfill.dart';
import 'package:readflow/services/material_resume.dart';
import 'package:readflow/widgets/material_cover.dart';

/// 输入首页（「继续读」）相关行为测试的公共脚手架。
///
/// 为什么要拆一个文件、并且**每个用例单独一个 `*_test.dart`**：
/// 同一份测试里连着跑 3 个输入首页用例时，最后一个会挂（实测 9 分钟不返回）——
/// 页面里有 DB 读 + Hive 写 + 封面补抓三路真实异步，前一个用例的尾巴会和后一个
/// 用例的假时钟打架。拆成独立测试进程（一个文件 = 一次 flutter test 实例）就稳。
///
/// 环境（Hive + FFI SQLite）在 `setUpAll` 里只开一次，用例内用 [resetInputHomeData]
/// 清库 + 清偏好回到干净状态。

/// 打开测试环境（Hive + FFI SQLite），返回临时目录。
Future<Directory> setUpInputHomeTestEnv() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final tmp = await Directory.systemTemp.createTemp('rf_input_home');
  await databaseFactory.setDatabasesPath(tmp.path);
  await DatabaseService.resetForTest();
  Hive.init(tmp.path);
  await Hive.openBox(AppConstants.hiveBoxSettings);
  return tmp;
}

/// 收掉测试环境。
///
/// **不 await Hive.close()**：项目纪律（v2.35 曾因此在 tearDownAll 挂死 30 分钟）。
Future<void> tearDownInputHomeTestEnv(Directory tmp) async {
  await DatabaseService.resetForTest();
  if (tmp.existsSync()) {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// 清库 + 清偏好，让每个用例从同一状态开始（真实 I/O，调用方负责包 runAsync）。
Future<void> resetInputHomeData() async {
  final db = await DatabaseService.database;
  for (final t in <String>[
    'material_progress',
    'material_content',
    'materials',
  ]) {
    try {
      await db.delete(t);
    } catch (_) {}
  }
  await ReadingResumePin.clearAllForTest();
  await MaterialCoverBackfill.clearAllForTest();
}

/// 插一份"读到一半"的材料（继续读卡片只认 percent > 0 且未读完）。
///
/// [ago] = 上次进度在多久以前（自动顺延规则要用）；[coverUrl] 为空 = 老数据的样子。
Future<int> seedReadingMaterial({
  required String title,
  String? coverUrl,
  String url = '',
  double percent = 42,
  Duration ago = const Duration(minutes: 5),
  bool finished = false,
}) async {
  final db = await DatabaseService.database;
  final at = DateTime.now().subtract(ago);
  final id = await db.insert('materials', <String, Object?>{
    'kind': 'news',
    'source': 'npr',
    'source_id': 'seed-$title',
    'title': title,
    'title_cn': title,
    'url': url,
    'cover_url': coverUrl,
    'cefr': 'B2',
    'word_count': 900,
    'est_minutes': 6,
    'coverage': 0.95,
    'origin': 'feed',
    'created_at': at.toIso8601String(),
  });
  await db.insert('material_progress', <String, Object?>{
    'material_id': id,
    'percent': percent,
    'minutes': 3,
    'updated_at': at.toIso8601String(),
    'finished_at': finished ? at.toIso8601String() : null,
  });
  return id;
}

/// 载入中文字体 + Material 图标（渲染测试必须：flutter_tester 没有中文字体）。
Future<void> loadInputHomeTestFonts() async {
  for (final path in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    final bytes =
        Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()));
    await (FontLoader('Roboto')..addFont(bytes)).load();
    await (FontLoader('PreviewCJK')..addFont(bytes)).load();
    break;
  }
  for (final path in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(
              Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    break;
  }
}

/// 进输入首页，并等首帧后的异步读（书架 → 进度时间 → 补抓封面 → 词库）跑完。
///
/// 这些是**串行真实 I/O**：一次 `runAsync` 只推进一步，所以交替
/// "推帧（放掉 microtask）+ 真实时间窗口"多轮。
Future<void> pumpInputHome(
  WidgetTester tester, {
  MaterialCoverFetcher? coverFetcher,
  Key? key,
  bool dark = false,
  GlobalKey? boundaryKey,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  final Widget app = MultiProvider(
      key: key,
      providers: [
        ChangeNotifierProvider<VocabProvider>(create: (_) => VocabProvider()),
        ChangeNotifierProvider<ArticleProvider>(
          create: (_) => ArticleProvider(),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: 'PreviewCJK'),
          primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'PreviewCJK'),
        ),
        // 关掉入场动画的 Future.delayed，避免用例结束时残留 pending timer
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: InputHomeScreen(debugCoverFetcher: coverFetcher),
      ),
  );
  await tester.pumpWidget(
    boundaryKey == null ? app : RepaintBoundary(key: boundaryKey, child: app),
  );
  await tester.pump();
  for (var r = 0; r < 5; r++) {
    await tester.pump(const Duration(milliseconds: 120));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Hive 写盘是真实 I/O：点完"要写偏好"的动作后，必须给几轮真实时间窗口，
/// 否则 setState 还没发生，断言看到的是旧 Hero。
Future<void> settleAfterTap(WidgetTester tester) async {
  for (var r = 0; r < 4; r++) {
    await tester.pump(const Duration(milliseconds: 120));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
  }
  await tester.pumpAndSettle();
}

/// 用例收尾：把页面的异步尾巴（补抓超时计时器、词库/文章加载）放干净，再卸页面。
/// 不收尾的话 flutter_test 会报 "A Timer is still pending"。
Future<void> finishInputHome(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(seconds: 2)),
  );
  await tester.pumpWidget(const SizedBox.shrink());
  // 假时钟往前推，让后台补抓那 12 秒超时计时器走完（不等真实 12 秒）
  await tester.pump(const Duration(seconds: 15));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
  await tester.pump();
}

/// 「继续读」Hero 上那个封面组件（页面上第一个 MaterialCover）。
MaterialCover continueCover(WidgetTester tester) {
  final finder = find.byType(MaterialCover);
  expect(finder, findsWidgets, reason: '继续读卡片必须有封面位（有图显示图，没图显示排版封面）');
  return tester.widget<MaterialCover>(finder.first);
}

/// 兼容用：DB 文件名（诊断时打路径用）
String debugDbPath(Directory tmp) => p.join(tmp.path, AppConstants.dbName);
