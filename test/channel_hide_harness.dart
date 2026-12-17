import 'dart:convert';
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
import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_cover_backfill.dart'
    show CoverFetchFailure, CoverFetchResult;
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_covers.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_discovery.dart';
import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_taxonomy.dart';
import 'package:readflow/services/material_title_translation.dart';
import 'package:readflow/widgets/material_result_list.dart';

/// 频道页行为测试的公共脚手架（v2.39「按方向找」/ 隐藏 / 换一批 / TTL）。
///
/// 为什么单拆一个文件:重异步页面（Hive 写盘 + FFI SQLite + 可能的网络）在同一个
/// 测试文件里连跑多个用例会挂（T6/T10）—— 每个行为用例放自己的 `*_test.dart`，
/// 整套环境（Hive / FFI SQLite）在 `setUpAll` 里只开一次，每个用例前用
/// [seedChannel] 把快照和账本重置到同一状态。
///
/// v2.40：`topic/form/scene` 走**公开源聚合**（`MaterialDirectionPool`），测试用
/// [fakeDirectionPool] 注入假 feed（不联网）；`need` 方向与真题搜索仍用
/// `debugSwapDiscover` 注入假检索；标题译名用 [fakeTitleTranslation] 注入假翻译。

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
  // 频道卡会为"没有 imageUrl"的条目懒加载页面 og:image（真网络）。测试里注入
  // "抓不到"：不联网、不拖慢、也不让 example.com 的 400 刷满日志。
  MaterialCoverProbeCache.debugReset();
  MaterialCoverProbeCache.debugOverride = (_) async => null;
  return tmp;
}

/// 收掉测试环境。**不 await Hive.close()**：项目纪律（v2.35 曾因此挂死 30 分钟）。
Future<void> tearDownChannelTestEnv(Directory tmp) async {
  MaterialCoverProbeCache.debugReset();
  await DatabaseService.resetForTest();
  if (tmp.existsSync()) {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// 一条快照条目（v2.40 契约字段里的关键几项）。[date] 传 ISO 字符串（发布时间）；
/// [titleCn] 传中文译名（方向页卡片主标题）。
Map<String, Object?> channelCard(
  String title,
  String url, {
  String? date,
  String? titleCn,
  String? imageUrl,
  String sourceLabel = 'NPR',
  String kind = 'news',
}) =>
    <String, Object?>{
      'title': title,
      'titleCn': titleCn,
      'url': url,
      'imageUrl': imageUrl,
      'sourceLabel': sourceLabel,
      'kind': kind,
      'snippet': '',
      'authority': 2,
      if (date != null) 'date': date,
    };

/// 有界推帧 + 多轮真实时间窗口（频道页要读 Hive 快照 + FFI SQLite）。
Future<void> settleChannel(
  WidgetTester tester, {
  int rounds = 6,
  int ms = 350,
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
/// [updatedAt] 传旧时间 = 写一份"已过 TTL 的旧快照"（自动更新测试用；
/// `saveRun` 只能写"现在"，所以这里直接写 Hive 快照 JSON）。不传 = 新鲜快照。
/// [channelId] 默认 [kTestChannelId]；切子分类的用例传对应频道 id。
Future<void> seedChannel(
  WidgetTester tester, {
  List<Map<String, Object?>>? items,
  DateTime? updatedAt,
  String channelId = kTestChannelId,
}) async {
  final list = items ??
      <Map<String, Object?>>[
        channelCard('Alpha climate report', 'https://example.com/alpha'),
        channelCard('Beta language study', 'https://example.com/beta'),
      ];
  await tester.runAsync(() async {
    await MaterialHideLedger.clearAllForTest();
    await MaterialChannelStore.clearAllForTest();
    if (updatedAt == null) {
      await MaterialChannelStore.saveRun(
        channelId,
        items: list,
        apiRequests: 1,
        costCny: 0.005,
        queriesUsed: const <String>['climate'],
        schema: kDirectionSnapshotSchema,
      );
      return;
    }
    await Hive.box(AppConstants.hiveBoxSettings).put(
      '${MaterialChannelStore.boxKeyPrefix}$channelId',
      jsonEncode(<String, Object?>{
        'items': list,
        // v2.41 方向快照带 schema；旧版无 schema 会被方向页当无快照。
        'schema': kDirectionSnapshotSchema,
        'updated_at': updatedAt.toIso8601String(),
        'api_requests': 1,
        'cost_cny': 0.005,
        'queries_used': const <String>['climate'],
      }),
    );
  });
}

/// 默认测试封面补抓替身：立即返回"页面没有配图"（不联网、不拖慢；失败表照记）。
Future<CoverFetchResult> _noCoverFetcher(String url) async =>
    const CoverFetchResult.failed(
      CoverFetchFailure.pageNoImage,
      '测试默认无图',
    );

/// 假 feed 抓取器：按源 id 返回固定条目；[failing] 里的源抛错模拟未连上；
/// [calls] 记录每个源被拉了几次（验证"每源一次"与"不循环重跑"）。
DirectionFeedFetcher fakeFeedFetcher(
  Map<String, List<FeedItem>> bySourceId, {
  Set<String> failing = const <String>{},
  List<String>? calls,
}) {
  return (DirectionSource source) async {
    calls?.add(source.id);
    if (failing.contains(source.id)) {
      throw StateError('offline:${source.id}');
    }
    return bySourceId[source.id] ?? const <FeedItem>[];
  };
}

/// 假公开源聚合池（不联网）。
MaterialDirectionPool fakeDirectionPool({
  Map<String, List<FeedItem>> feeds = const <String, List<FeedItem>>{},
  Set<String> failing = const <String>{},
  List<String>? calls,
}) =>
    MaterialDirectionPool(
      fetcher: fakeFeedFetcher(feeds, failing: failing, calls: calls),
    );

/// 假标题翻译（不调模型）：[dict] 英文标题 → 中文译名；[batchSizes] 记录每批大小。
MaterialTitleTranslation fakeTitleTranslation({
  Map<String, String> dict = const <String, String>{},
  List<int>? batchSizes,
}) =>
    MaterialTitleTranslation(
      translator: (List<String> titles) async {
        batchSizes?.add(titles.length);
        return <String, String>{
          for (final t in titles)
            if (dict.containsKey(t)) t: dict[t]!,
        };
      },
    );

/// 打进频道页（默认 `topic` 方向 = 公开源聚合；`need` = 原搜索链路）。
Future<void> pumpChannel(
  WidgetTester tester, {
  Future<List<DiscoveredCandidate>> Function(Set<String> exclude)? swap,
  MaterialDirectionPool? pool,
  MaterialTitleTranslation? translation,
  Future<String?> Function(String url, String title)? fetchContent,
  Widget Function(int materialId)? readerBuilder,
  MaterialDirection direction = MaterialDirection.topic,
  String? initialSubtopic,
  bool waitForIdle = true,
  Key? key,
  DirectionCoverFetcher? coverFetcher,
  ImageProvider? Function(String url)? coverImageProvider,
  DirectionAiRunner? aiResearcher,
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
          direction: direction,
          initialSubtopic: initialSubtopic,
          debugSwapDiscover: swap,
          debugDirectionPool: pool,
          debugTitleTranslation: translation ?? fakeTitleTranslation(),
          debugFetchContent: fetchContent,
          debugReaderBuilder: readerBuilder,
          debugCoverFetcher: coverFetcher ?? _noCoverFetcher,
          debugCoverImageProvider: coverImageProvider,
          debugSkipCoverBackfill: coverFetcher == null,
          debugAiResearcher: aiResearcher,
        ),
      ),
    ),
  );
  // 等真实 I/O 链走完（读快照 + 保存关系 + 移除表 + 材料库）：以"分段 Tab 出现"
  // 为加载完成信号；`waitForIdle` 时再等公开源刷新/翻译收尾（自动更新挂起用例
  // 传 false，停在"正在更新"态）。
  for (var r = 0; r < 24; r++) {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    var ready = find.text('发现').evaluate().isNotEmpty;
    if (ready && waitForIdle) {
      final busy = find.textContaining('正在更新公开源').evaluate().isNotEmpty ||
          find.textContaining('正在更新…').evaluate().isNotEmpty;
      if (busy) ready = false;
    }
    if (ready) break;
  }
  // 让 AppStagger 入场（假时钟 40ms×index，最多 240ms）与首帧滚动回调走完
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// 用例收尾:让 SnackBar 的 4 秒计时走完、再把页面卸掉，
/// 免得残留 timer 把测试进程拖住。
Future<void> finishChannel(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}
