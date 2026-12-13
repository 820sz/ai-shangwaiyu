import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/providers/vocab_provider.dart';
import 'package:readflow/screens/input/material_channel_screen.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_discovery.dart';
import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_taxonomy.dart';

/// 频道页行为测试的公共脚手架（B4-1「不感兴趣 / 换一批」）。
///
/// 为什么单拆一个文件:三个行为用例（隐藏 / 换一批 / 换一批空结果）各自放在
/// 自己的 `*_test.dart` 里跑。**同一个测试文件里连着跑多个频道页用例会挂**
/// （实测第二个用例 6 分钟不返回,单独跑都过）—— 页面里有 Hive 写盘 + SQLite
/// 读 + 封面懒加载三路真实异步,前一个用例的尾巴会和后一个的假时钟打架。
/// 分成独立的测试进程（每个文件一份）就完全不互扰。
///
/// 又因为整套环境（Hive / FFI SQLite）在 `setUpAll` 里只开一次,
/// 每个用例开始前用 [seedChannel] 把快照和账本重置到同一状态。

/// 频道 id（与 `MaterialChannelScreen` 注释约定一致:topic 无子分类 = topic:all）
const String kTestChannelId = 'topic:all';

/// 打开整套测试环境（Hive + FFI SQLite），返回临时目录。
Future<Directory> setUpChannelTestEnv() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final tmp = await Directory.systemTemp.createTemp('rf_channel_hide');
  await databaseFactory.setDatabasesPath(tmp.path);
  await DatabaseService.resetForTest();
  Hive.init(tmp.path);
  await Hive.openBox(AppConstants.hiveBoxSettings);
  return tmp;
}

/// 收掉测试环境。
///
/// **不 await Hive.close()**：项目纪律（v2.35 曾因此在 tearDownAll 挂死 30 分钟）。
Future<void> tearDownChannelTestEnv(Directory tmp) async {
  await DatabaseService.resetForTest();
  if (tmp.existsSync()) {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// 一条发现结果（快照 9 字段里的关键几项）。
Map<String, Object?> channelCard(String title, String url) =>
    <String, Object?>{
      'title': title,
      'url': url,
      'sourceLabel': 'NPR',
      'kind': 'news',
      'snippet': '摘要:$title',
      'authority': 2,
    };

/// 有界推帧 + 多轮真实时间窗口（频道页要读 Hive 快照 + FFI SQLite）。
///
/// 为什么要**多轮**:`_reloadAll` 是"读快照 → 读保存关系 → 读移除表 → 读材料库"
/// 的**串行真实 I/O 链**。一次 `runAsync` 只能推进一步:窗口关掉之后,链上下一个
/// I/O 要等下一个窗口才动。所以这里交替"推帧(把续接的 microtask 放掉) +
/// runAsync(给真实 I/O 时间)"若干轮,直到整条链走完。
Future<void> settleChannel(
  WidgetTester tester, {
  int rounds = 4,
  int ms = 300,
}) async {
  for (var r = 0; r < rounds; r++) {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.runAsync(
      () => Future<void>.delayed(Duration(milliseconds: ms)),
    );
  }
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// 预置"上次的发现结果"+ 清空账本（每个用例从同一干净状态开始）。
///
/// Hive 写盘是真实 I/O，必须包在 `tester.runAsync` 里，否则假时钟下永久挂住。
Future<void> seedChannel(
  WidgetTester tester, {
  List<Map<String, Object?>>? items,
}) async {
  final list = items ??
      <Map<String, Object?>>[
        channelCard('Alpha climate report', 'https://example.com/alpha'),
        channelCard('Beta language study', 'https://example.com/beta'),
      ];
  await tester.runAsync(() async {
    await MaterialHideLedger.clearAllForTest();
    await MaterialChannelStore.clearAllForTest();
    await MaterialChannelStore.saveRun(
      kTestChannelId,
      items: list,
      apiRequests: 1,
      costCny: 0.005,
      queriesUsed: const <String>['climate'],
    );
  });
}

/// 打进频道页（"换一批"的检索实现可注入假候选，不联网）。
Future<void> pumpChannel(
  WidgetTester tester, {
  Future<List<DiscoveredCandidate>> Function(Set<String> exclude)? swap,
  Key? key,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      key: key,
      providers: [
        ChangeNotifierProvider<VocabProvider>(create: (_) => VocabProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: MaterialChannelScreen(
          direction: MaterialDirection.topic,
          debugSwapDiscover: swap,
        ),
      ),
    ),
  );
  await settleChannel(tester);
}

/// 用例收尾:让 SnackBar 的 4 秒计时走完、再把页面卸掉，
/// 免得残留 timer 把测试进程拖住。
Future<void> finishChannel(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}
