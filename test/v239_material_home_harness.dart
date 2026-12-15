import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_center_screen.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_daily.dart';
import 'package:readflow/services/material_daily_cache.dart';
import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_library.dart';

/// 材料中心首页（v2.39）**行为测试**的公共脚手架。
///
/// 为什么一个行为用例一个文件：页面里同时有 Hive（缓存/账本/SQLite 设置）+
/// FFI SQLite（书架）+ 假公开源三路真实异步；DESIGN-PITFALLS T6：同一个测试文件
/// 里连跑多个重异步页面用例，第 2~3 个起会挂（单独跑都过）。所以每个
/// `v239_material_home_*_test.dart` 只放一个 `testWidgets`，共用本文件。
///
/// 测试里**不连真网**：公开源用 [FakeDailyFeed] 注入（`MaterialCenterScreen.debugListItems`），
/// 时钟用固定 `DateTime`（`debugNow`），缓存用 `MaterialDailyStore` 真实写 Hive。
///
/// 固定"现在"：2026-12-16 10:00（Asia/Shanghai）。缓存 7 小时前 = 03:00 同日过期；
/// 1 小时前 = 09:00 同日新鲜；昨天 22:00 = 跨天（哪怕只过了一夜）。
final DateTime kHomeNow = DateTime(2026, 12, 16, 10, 0);

/// 可注入的假公开源：记录调用次数/参数，可设闸门（观察"旧内容先显示、拉取中"）或失败。
class FakeDailyFeed {
  /// sourceId → 条目。
  final Map<String, List<FeedItem>> items;

  /// true = 所有源都抛异常（模拟离线/源站全挂）。
  final bool fail;

  int calls = 0;
  final List<String> requested = <String>[];
  final List<int> limits = <int>[];

  /// 非空时所有调用先等这个闸门（测试可先断言"旧缓存已显示 + 正在更新"，再放行）。
  Completer<void>? gate;

  FakeDailyFeed({this.items = const <String, List<FeedItem>>{}, this.fail = false});

  Future<List<FeedItem>> call(String sourceId, {int limit = 4}) async {
    calls++;
    requested.add(sourceId);
    limits.add(limit);
    final Completer<void>? g = gate;
    if (g != null) await g.future;
    if (fail) throw Exception('fake offline');
    return items[sourceId] ?? const <FeedItem>[];
  }
}

/// 打开整套测试环境（Hive + FFI SQLite），返回临时目录。
Future<Directory> setUpMaterialHomeEnv() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final Directory tmp = await Directory.systemTemp.createTemp('rf_material_home');
  await databaseFactory.setDatabasesPath(tmp.path);
  await DatabaseService.resetForTest();
  Hive.init(tmp.path);
  await Hive.openBox(AppConstants.hiveBoxSettings);
  // 预热 SQLite（建表/迁移是慢的那一步）：在真实异步区跑掉，页面首帧后的
  // `MaterialLibrary.shelf` 就只剩一次查询，行为测试不用靠"多等几轮"硬凑。
  try {
    await MaterialLibrary.shelf(limit: 1);
  } catch (_) {
    // 预热失败不影响用例：页面自己会再读
  }
  return tmp;
}

/// 收掉测试环境。**不 await Hive.close()**（项目纪律：v2.35 曾因此挂死 30 分钟）。
Future<void> tearDownMaterialHomeEnv(Directory tmp) async {
  await DatabaseService.resetForTest();
  if (tmp.existsSync()) {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// 干净账本（隐藏 / 首屏记录 / 今日缓存）——每个用例从同一状态开始。
Future<void> resetMaterialHomeLedgers() async {
  await MaterialHideLedger.clearAllForTest();
  await MaterialDailyStore.clearForTest();
}

/// 写一份"上次的今日精读缓存"（真实写 Hive）。[fetchedAt] 决定新鲜度与 day。
Future<void> seedDailyCache({
  required DateTime fetchedAt,
  required List<MaterialHubDaily> items,
}) async {
  await MaterialDailyStore.write(
    publicItems: items,
    fetchedAt: fetchedAt,
    now: fetchedAt,
  );
}

/// 造一条缓存/假公开源条目（默认带发布时间，来源 NPR）。
MaterialHubDaily cachedDaily(
  String title, {
  String url = '',
  String sourceId = 'npr',
  DateTime? publishedAt,
  String sourceLabel = 'NPR News',
  String kind = 'news',
}) =>
    MaterialHubDaily(
      title: title,
      url: url.isEmpty ? 'https://example.com/${title.hashCode.abs()}' : url,
      sourceId: sourceId,
      sourceLabel: sourceLabel,
      kind: kind,
      levelLabel: 'Lv7',
      wordCount: 900,
      estMinutes: 5,
      adviceLine: '预计 B1~B2 · 中等',
      reason: '公开源最新发布的一篇',
      publishedAt: publishedAt,
    );

/// 造一条 RSS 条目（[published] 传 RFC 822 原字符串 → 页面应解析成本地时间）。
FeedItem feedItem(String title, String link, {String? published}) =>
    FeedItem(title: title, link: link, published: published);

/// 打进材料中心首页（注入假公开源 + 固定时钟）。
Future<void> pumpMaterialHome(
  WidgetTester tester, {
  required FakeDailyFeed feed,
  DateTime? now,
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: MaterialCenterScreen(
        debugListItems: feed.call,
        debugNow: () => now ?? kHomeNow,
      ),
    ),
  );
}

/// 有界推帧 + 多轮真实时间窗口：页面加载是"读缓存 → 读 SQLite 书架 → 拉源"的
/// 串行真实 I/O 链，一次 runAsync 只能推进一步；交替"推帧 + 给真实 I/O 时间"若干轮。
Future<void> settleMaterialHome(
  WidgetTester tester, {
  int rounds = 6,
  int ms = 100,
}) async {
  for (int r = 0; r < rounds; r++) {
    for (int i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.runAsync(
      () => Future<void>.delayed(Duration(milliseconds: ms)),
    );
  }
  for (int i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// 等到条件成立再收手（最多 [maxRounds] 轮"推帧 + 真实时间窗口"）。
///
/// 比固定轮数稳：页面打开 = 读 Hive 缓存 + 读 SQLite 书架 + 发 5 个公开源，任何一步
/// 晚一拍，固定轮数就会在"卡片还没出来"时断言失败。条件都是纯 Widget 树/计数器查询。
Future<bool> settleUntil(
  WidgetTester tester,
  bool Function() done, {
  int maxRounds = 40,
  int ms = 100,
}) async {
  for (int r = 0; r < maxRounds; r++) {
    for (int i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.runAsync(
      () => Future<void>.delayed(Duration(milliseconds: ms)),
    );
    if (done()) {
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      return true;
    }
  }
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
  return false;
}

/// 用例收尾：让 SnackBar 的 4 秒计时走完、把页面卸掉，免得残留 timer 拖住进程。
Future<void> finishMaterialHome(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}
