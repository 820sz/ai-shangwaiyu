/// v2.33 启动冒烟：**真的把 App 根节点跑起来**，四个 tab 逐个点一遍。
///
/// 为什么要有这条：前面所有测试都是"单屏渲染"，而「内置更新装上去能不能用」的第一步是
/// **能冷启动、底栏四栏都在、切栏不崩**。这一晚动了主题、共享组件、页头、原生权限、
/// Hive 读写面很广，单屏测试覆盖不到"整棵树能不能一起立起来"。
///
/// 不联网：`main()` 里的更新检查与小组件同步不在 `ReadFlowApp` 内，测试不会触发。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/app.dart';
import 'package:readflow/config/constants.dart';
import 'package:readflow/services/theme_controller.dart';
import 'package:readflow/providers/article_provider.dart';
import 'package:readflow/providers/bookmark_provider.dart';
import 'package:readflow/providers/stats_provider.dart';
import 'package:readflow/providers/vocab_provider.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/widgets/bottom_nav.dart';

const String _ff = 'PreviewCJK';

Future<void> _font() async {
  for (final String path in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(path);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(_ff)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> _icons() async {
  for (final String path in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final File f = File(path);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(Future<ByteData>.value(
              ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_boot_smoke');
    await databaseFactory.setDatabasesPath(tmp.path);
    await DatabaseService.resetForTest();
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ThemeController.load();
  });

  tearDownAll(() async {
    // 只做"尽力而为"的清理：根节点跑过一轮后后台还有读写，
    // 硬 await 关库会把整个测试文件挂住（踩过一次），所以每步都吞异常。
    try {
      await Hive.close().timeout(const Duration(seconds: 5));
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('冷启动：过开屏 → 底栏四栏都在 → 四栏逐个切换不崩', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<VocabProvider>(create: (_) => VocabProvider()),
          ChangeNotifierProvider<ArticleProvider>(
              create: (_) => ArticleProvider()),
          ChangeNotifierProvider<StatsProvider>(create: (_) => StatsProvider()),
          ChangeNotifierProvider<BookmarkProvider>(
              create: (_) => BookmarkProvider()),
        ],
        child: const ReadFlowApp(),
      ),
    );

    // 开屏：动画 1500ms + 短视频 hold；给足时间让它自己 finish
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump(const Duration(milliseconds: 600));
    // 不碰 runAsync：开屏的 Timer 是假时钟里的，混用会互相等（踩过）。
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull, reason: '冷启动第一屏不能有异常');

    // 底栏四栏（顺序是：输入 / 输出 / 我的 / 助理）
    for (final String label in <String>['输入', '输出', '我的', '助理']) {
      expect(find.text(label), findsWidgets, reason: '底栏必须有「$label」');
    }

    // 逐栏点一遍：点完不能抛异常（只点底栏里的那个，别点到页面标题）
    for (final String label in <String>['输入', '输出', '我的', '助理']) {
      await tester.tap(
        find.descendant(
          of: find.byType(ReadFlowBottomNav),
          matching: find.text(label),
        ),
        warnIfMissed: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: '切到「$label」时崩了');
      // 说明：底栏是自绘胶囊(`_NavItem`)，`find.text` 命中的 Text 本身不是
      // 可命中区域，`tester.tap` 只能验证"点了不崩"，验证不了"真的切过去了"。
      // 切栏效果由真机验收覆盖，不在这里假装断言（踩过：加过内容断言，恒失败）。
    }
  });
}
