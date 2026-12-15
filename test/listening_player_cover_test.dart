/// v2.39 播放页封面行为测试(不联网、不出声:注入假播放器/假封面解析器)。
///
/// 用户要求「有封面的听力材料也要让 AI 爬取」「没有就回落耳机图标」。
/// 照用户真实操作顺序断言:
/// 1. 预置缓存封面 → 进播放页封面位原地换图;播放状态机不回退(已在播=暂停图标);
/// 2. 解析失败/解析器抛异常 → 仍是耳机占位、不抛异常;
/// 3. 切集 → 上一集迟到的封面结果不覆盖新集;新集自己的封面照常出现;
/// 4. RSS 已有可用封面 → 直接显示,不调用解析器(不重复联网);
/// 5. 封面还在路上时播放不阻塞(已载入/已播)。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_player_screen.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_cover.dart';
import 'package:readflow/services/material_cover_backfill.dart';

import 'listening_player_fakes.dart';

ListeningEpisode _ep({
  required String id,
  String link = 'https://example.com/ep',
  String? imageUrl,
}) =>
    ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: '第 $id 集',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: link,
      imageUrl: imageUrl,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_player_cover_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    // 假时钟坑(AGENTS.md):widget 测试里不 await 真实写盘;封面服务在命中
    // 缓存时不写盘,这里关掉落盘兜底,防止某条路径意外挂住。
    ListeningCoverService.debugDisableWrites = true;
  });

  // 假时钟坑(AGENTS.md):tearDownAll 不 await Hive.close()
  tearDownAll(() {
    ListeningCoverService.debugDisableWrites = false;
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> pumpPlayer(
    WidgetTester tester, {
    required FakeAudioPort port,
    ListeningEpisode? episode,
    List<ListeningEpisode>? playlist,
    ListeningCoverResolver? resolver,
  }) async {
    final List<ListeningEpisode> list = playlist ??
        <ListeningEpisode>[episode ?? _ep(id: 'ep-v239-default')];
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: ListeningPlayerScreen(
          episode: list.first,
          sourceLabel: 'NPR · Life Kit',
          playlist: list,
          debugAudio: port,
          debugResolveCover: resolver,
        ),
      ),
    );
    // 封面解析是 unawaited 的:再 pump 两次让解析结果/重建跑完
    await tester.pump();
    await tester.pump();
  }

  testWidgets('预置缓存封面:进播放页封面原地出现,播放状态机不回退', (tester) async {
    const String id = 'ep-v239-cache';
    const String cover = 'https://img.example.com/v239-cover.jpg';
    await tester.runAsync(() async {
      await Hive.box(AppConstants.hiveBoxSettings).put(
        kListeningCoverCacheKey,
        <String, Object?>{
          ListeningCoverService.cacheKeyOf(id): <String, Object?>{
            'url': cover,
            'at': DateTime.now().millisecondsSinceEpoch,
          },
        },
      );
    });

    int fetched = 0;
    final FakeAudioPort port = FakeAudioPort(playing: true, buffering: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep(id: id, link: 'https://example.com/$id'),
      // 真实服务 + 假 fetcher:命中缓存就不该调用 fetcher(不重复联网)
      resolver: (ListeningEpisode ep) => ListeningCoverService.resolve(
        ep,
        fetch: (String pageUrl) async {
          fetched++;
          return const CoverFetchResult.found(
            'https://img.example.com/should-not-fetch.jpg',
          );
        },
      ),
    );
    expect(tester.takeException(), isNull);
    expect(fetched, 0, reason: '预置缓存命中:不该发抓取请求');
    expect(find.byKey(kListeningCoverImageKey), findsOneWidget,
        reason: '缓存里的封面要在播放页原地出现');
    final Image image = tester.widget(find.byKey(kListeningCoverImageKey));
    expect(image.image, isA<NetworkImage>());
    expect((image.image as NetworkImage).url, cover);

    // v2.38 的状态机不能被封面解析带退:已在播 + 仍在缓冲 → 暂停图标,不转圈
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await port.close();
  });

  testWidgets('没抓到封面(解析返回 null):仍是耳机占位,不抛异常', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep(id: 'ep-v239-none'),
      resolver: (ListeningEpisode ep) async => null,
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(kListeningCoverFallbackKey), findsOneWidget);
    expect(find.byIcon(Icons.headphones_rounded), findsOneWidget);
    expect(find.byKey(kListeningCoverImageKey), findsNothing);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    await port.close();
  });

  testWidgets('解析器抛异常:页面吞掉,仍回落耳机占位、不抛', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep(id: 'ep-v239-throw'),
      resolver: (ListeningEpisode ep) async => throw StateError('解析崩了'),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(kListeningCoverFallbackKey), findsOneWidget);
    expect(find.byIcon(Icons.headphones_rounded), findsOneWidget);
    expect(find.byKey(kListeningCoverImageKey), findsNothing);
    await port.close();
  });

  testWidgets('切集:上一集迟到的封面结果不覆盖新集;新集封面照常出现', (tester) async {
    final Map<String, Completer<String?>> pending =
        <String, Completer<String?>>{};
    Future<String?> resolver(ListeningEpisode ep) {
      final Completer<String?> c = Completer<String?>();
      pending[ep.id] = c;
      return c.future;
    }

    final List<ListeningEpisode> list = <ListeningEpisode>[
      _ep(id: 'ep-v239-a', link: 'https://example.com/a'),
      _ep(id: 'ep-v239-b', link: 'https://example.com/b'),
    ];
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(tester, port: port, playlist: list, resolver: resolver);

    // 第 1 集的封面还在路上:播放不能被阻塞(已载入 + 已在播 → 暂停图标)
    expect(pending.containsKey('ep-v239-a'), isTrue);
    expect(port.loadCalls, 1);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.byKey(kListeningCoverImageKey), findsNothing);

    // 切到下一集
    await tester.tap(find.byTooltip('下一集'));
    await tester.pump();
    await tester.pump();
    expect(pending.containsKey('ep-v239-b'), isTrue);

    // 上一集的封面结果迟到:不能出现在新集的封面位上
    pending['ep-v239-a']!.complete('https://img.example.com/a.jpg');
    await tester.pump();
    await tester.pump();
    expect(find.byKey(kListeningCoverImageKey), findsNothing,
        reason: '上一集迟到的封面不能盖到新集上(epoch 作废)');
    expect(find.byKey(kListeningCoverFallbackKey), findsOneWidget);

    // 新集自己的封面到了 → 换图
    pending['ep-v239-b']!.complete('https://img.example.com/b.jpg');
    await tester.pump();
    await tester.pump();
    expect(find.byKey(kListeningCoverImageKey), findsOneWidget);
    final Image image = tester.widget(find.byKey(kListeningCoverImageKey));
    expect((image.image as NetworkImage).url, 'https://img.example.com/b.jpg');
    expect(tester.takeException(), isNull);

    await port.close();
  });

  testWidgets('RSS 已带可用封面:直接用,不调用解析器(不重复联网)', (tester) async {
    int resolved = 0;
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep(
        id: 'ep-v239-rss',
        link: 'https://example.com/rss',
        imageUrl: 'https://cdn.example.com/rss-cover.jpg',
      ),
      resolver: (ListeningEpisode ep) async {
        resolved++;
        return 'https://img.example.com/should-not-use.jpg';
      },
    );
    expect(resolved, 0, reason: 'RSS 已有封面就不该再走抓取');
    expect(find.byKey(kListeningCoverImageKey), findsOneWidget);
    final Image image = tester.widget(find.byKey(kListeningCoverImageKey));
    expect(
      (image.image as NetworkImage).url,
      'https://cdn.example.com/rss-cover.jpg',
    );
    expect(tester.takeException(), isNull);
    await port.close();
  });
}
