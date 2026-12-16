/// v2.40 播放页大图/页头/日期行为测试（不联网、不出声：注入假播放器/假大图解析器）。
///
/// 用户原话：「听力的图片工作继续做，尤其是点进去后的大图最好能爬取原文图片」。
/// 截图那集：RSS `itunes:image` 是无扩展名的 brightspot 包装 URL（直连 403，
/// 解出的 S3 直链 200）。这里照用户操作顺序断言：
/// 1. 页头拆成「听力 · NPR」+「Life Kit」，不再截成 `NPR · …`；RFC822 变人话日期；
/// 2. 预置本地大图缓存 → 进播放页直接 `Image.file`（不联网）；
/// 3. RSS 有图：立即可见（解 CDN 包装后的直链）；后台升级原文大图成功后换本地图；
/// 4. 切集：上一集迟到的大图不覆盖新集；
/// 5. 无图/解析失败/抛异常：仍是耳机占位、不抛；RSS 有图但升级失败仍保留 RSS 图。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_player_screen.dart';
import 'package:readflow/services/listening/listening_artwork.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_display.dart';
import 'package:readflow/services/listening/listening_store.dart';
import 'package:readflow/services/listening/listening_transcript.dart';

import 'listening_player_fakes.dart';

const List<int> _jpeg = <int>[0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 74, 70, 73, 70];
const String _s3 =
    'https://npr-production-npr.s3.us-east-1.amazonaws.com/17/9c/cover.jpg';

String _brightspot(String inner) =>
    'https://npr.brightspotcdn.com/dims3/default/strip/false/crop/'
    '3000x3000+0+0/resize/3000/quality/66/format/jpg/'
    '?url=${Uri.encodeComponent(inner)}';

ListeningEpisode _ep({
  required String id,
  String link = 'https://example.com/ep',
  String? imageUrl,
  String? published,
}) =>
    ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: 'How to sleep better',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: link,
      imageUrl: imageUrl,
      published: published,
      author: 'NPR',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late Directory artDir;
  late File cachedArtFile;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_player_cover_test');
    artDir = Directory('${tmp.path}${Platform.pathSeparator}art');
    artDir.createSync(recursive: true);
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    // 预置"上一轮已经下载好"的大图缓存（在 setUpAll 真实异步里写盘，
    // 不在 testWidgets 假时钟里 runAsync 写 Hive —— 会与上一用例 dispose 的
    // fire-and-forget 进度写盘抢队列，实测会挂住）
    cachedArtFile = File('${artDir.path}${Platform.pathSeparator}cached-cover.bin')
      ..writeAsBytesSync(_jpeg);
    await Hive.box(AppConstants.hiveBoxSettings).put(
      kListeningArtworkCacheKey,
      <String, Object?>{
        ListeningArtworkService.cacheKeyOf('ep-art-cache'): <String, Object?>{
          'at': DateTime.now().millisecondsSinceEpoch,
          'url': 'https://img.example.com/page-cover.jpg',
          'file': cachedArtFile.path,
          'source': 'page',
        },
      },
    );
    // 假时钟坑：widget 测试里不 await 真实写盘（大图/文稿/笔记服务兜底）
    ListeningArtworkService.debugDisableWrites = true;
    ListeningTranscriptService.debugDisableWrites = true;
    ListeningStudyCache.debugDisableWrites = true;
  });

  tearDownAll(() {
    ListeningArtworkService.debugDisableWrites = false;
    ListeningTranscriptService.debugDisableWrites = false;
    ListeningStudyCache.debugDisableWrites = false;
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  File writeArtFile(String name) {
    final File f = File('${artDir.path}${Platform.pathSeparator}$name');
    f.writeAsBytesSync(_jpeg);
    return f;
  }

  Future<void> pumpPlayer(
    WidgetTester tester, {
    required FakeAudioPort port,
    required ListeningEpisode episode,
    List<ListeningEpisode>? playlist,
    ListeningArtworkResolver? artwork,
    String sourceLabel = 'NPR · Life Kit',
  }) async {
    final List<ListeningEpisode> list =
        playlist ?? <ListeningEpisode>[episode];
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: ListeningPlayerScreen(
          episode: episode,
          sourceLabel: sourceLabel,
          playlist: list,
          debugAudio: port,
          debugResolveArtwork: artwork,
          debugResolveTranscript:
              (ListeningEpisode _, {bool force = false}) async =>
                  const ListeningTranscriptResult.noTranscript(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('页头不再截成 NPR · …：拆分 eyebrow/title；RFC822 日期变人话', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep(
        id: 'ep-hdr',
        published: 'Fri, 27 Nov 2026 08:00:01 +0000',
      ),
      artwork: (_) async => null,
    );
    expect(tester.takeException(), isNull);

    // 页头：eyebrow = 听力 · NPR，title = Life Kit
    expect(find.text('听力 · NPR'), findsOneWidget);
    expect(find.text('Life Kit'), findsOneWidget);
    expect(find.text('NPR · Life Kit'), findsNothing,
        reason: '整串塞进 28 号标题会被 RfPage 截成 NPR · …');
    // 日期：不再出现 RFC822 原始串；显示人话日期（与材料中心同一口径）
    final String expectedDay =
        listeningPublishedLabel('Fri, 27 Nov 2026 08:00:01 +0000');
    expect(expectedDay, isNotEmpty);
    expect(expectedDay, isNot(contains('+0000')));
    expect(find.textContaining('+0000'), findsNothing);
    expect(find.textContaining('Fri, 27 Nov'), findsNothing);
    expect(find.textContaining(expectedDay), findsOneWidget);
    // 元信息行仍保留 作者 · 日期
    expect(find.textContaining('NPR · '), findsOneWidget);
    await port.close();

    // 无分隔符来源：title 原样，不截断
    final FakeAudioPort port2 = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port2,
      episode: _ep(id: 'ep-hdr2'),
      sourceLabel: 'My Podcast',
      artwork: (_) async => null,
    );
    expect(find.text('听力 · 播放'), findsOneWidget);
    expect(find.text('My Podcast'), findsOneWidget);
    await port2.close();
  });

  testWidgets('预置本地大图缓存：进播放页直接 Image.file，不联网', (tester) async {
    const String id = 'ep-art-cache';
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep(id: id, link: 'https://example.com/$id'),
      // 不注入 artwork：真实服务命中 Hive+文件缓存（不联网、不写盘）
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(kListeningCoverImageKey), findsOneWidget);
    final Image img = tester.widget(find.byKey(kListeningCoverImageKey));
    expect(img.image, isA<FileImage>());
    expect((img.image as FileImage).file.path, cachedArtFile.path,
        reason: '本地有缓存大图时优先 Image.file');
    await port.close();
  });

  testWidgets('截图那集：RSS 图立即显示（解 CDN 包装）；后台升级原文大图后换 Image.file', (tester) async {
    const String id = 'ep-art-upgrade';
    final File local = writeArtFile('upgraded-cover.bin');
    final Completer<ListeningArtwork?> gate = Completer<ListeningArtwork?>();
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep(
        id: id,
        imageUrl: _brightspot(_s3), // RSS itunes:image 无扩展名形态
      ),
      artwork: (ListeningEpisode _) => gate.future,
    );

    // 立即：RSS 图 → 网络图；URL 必须是解包装后的 S3 直链（不是 403 的 brightspot）
    expect(find.byKey(kListeningCoverImageKey), findsOneWidget);
    final Image before = tester.widget(find.byKey(kListeningCoverImageKey));
    expect(before.image, isA<NetworkImage>());
    expect((before.image as NetworkImage).url, _s3);

    // 后台原文大图到了 → 升级成本地文件
    gate.complete(ListeningArtwork(
      filePath: local.path,
      url: 'https://img.example.com/page-original.jpg',
      source: 'page',
    ));
    await tester.pump();
    await tester.pump();
    final Image after = tester.widget(find.byKey(kListeningCoverImageKey));
    expect(after.image, isA<FileImage>());
    expect((after.image as FileImage).file.path, local.path,
        reason: '后台抓到原文大图并下载成功后要原地换成本地图');
    expect(tester.takeException(), isNull);
    await port.close();
  });

  testWidgets('RSS 有图但升级失败/无图：保留 RSS 网络图，不回退成耳机占位', (tester) async {
    const String rss = 'https://cdn.example.com/rss-cover.jpg';
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep(id: 'ep-rss-keep', imageUrl: rss),
      artwork: (_) async => null,
    );
    expect(tester.takeException(), isNull);
    final Image img = tester.widget(find.byKey(kListeningCoverImageKey));
    expect(img.image, isA<NetworkImage>());
    expect((img.image as NetworkImage).url, rss);
    await port.close();
  });

  testWidgets('切集：上一集迟到的大图结果不覆盖新集；新集自己的图照常出现', (tester) async {
    final Map<String, Completer<ListeningArtwork?>> pending =
        <String, Completer<ListeningArtwork?>>{};
    Future<ListeningArtwork?> resolver(ListeningEpisode e) {
      final Completer<ListeningArtwork?> c = Completer<ListeningArtwork?>();
      pending[e.id] = c;
      return c.future;
    }

    final File fileA = writeArtFile('cut-a.bin');
    final File fileB = writeArtFile('cut-b.bin');
    final List<ListeningEpisode> list = <ListeningEpisode>[
      _ep(id: 'ep-cut-a'),
      _ep(id: 'ep-cut-b'),
    ];
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: list.first,
      playlist: list,
      artwork: resolver,
    );
    expect(pending.containsKey('ep-cut-a'), isTrue);
    // 大图还在路上时播放不阻塞（假播放器已播 → 暂停图标）
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    await tester.tap(find.byTooltip('下一集'));
    await tester.pump();
    await tester.pump();
    expect(pending.containsKey('ep-cut-b'), isTrue);

    // A 的结果迟到：不能出现在 B 上
    pending['ep-cut-a']!
        .complete(ListeningArtwork(filePath: fileA.path, url: 'https://img.example.com/a.jpg'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(kListeningCoverImageKey), findsNothing,
        reason: '上一集迟到的大图不能盖到新集上（epoch）');

    // B 自己的图到了 → 换图
    pending['ep-cut-b']!
        .complete(ListeningArtwork(filePath: fileB.path, url: 'https://img.example.com/b.jpg'));
    await tester.pump();
    await tester.pump();
    final Image img = tester.widget(find.byKey(kListeningCoverImageKey));
    expect(img.image, isA<FileImage>());
    expect((img.image as FileImage).file.path, fileB.path);
    expect(tester.takeException(), isNull);
    await port.close();
  });

  testWidgets('没有图 / 解析失败 / 解析器抛异常：仍是耳机占位，不抛异常', (tester) async {
    for (final String mode in <String>['null', 'throw']) {
      final FakeAudioPort port = FakeAudioPort(playing: true);
      await pumpPlayer(
        tester,
        port: port,
        episode: _ep(id: 'ep-fallback-$mode'),
        artwork: (ListeningEpisode _) async {
          if (mode == 'throw') throw StateError('解析崩了');
          return null;
        },
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '解析失败不能把播放页炸掉');
      expect(find.byKey(kListeningCoverFallbackKey), findsOneWidget);
      expect(find.byIcon(Icons.headphones_rounded), findsOneWidget);
      expect(find.byKey(kListeningCoverImageKey), findsNothing);
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
      await port.close();
    }
  });
}
