/// v2.41 听力列表/收藏缩略图行为测试（不联网）：
/// - 有本地大图缓存（与播放页 200 同一份）→ `Image.file`，不重复下载；
/// - 只有 RSS 图 → 解 brightspot 包装后的 S3 直链 → `Image.network`（可见才加载）；
/// - 无图 / 坏 URL → 耳机占位（不画假图、不抛）；
/// - 新 `ListeningEpisodeRow` 替代公共 `RfListRow`（标题/副标/tag/点击）。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_episode_row.dart';
import 'package:readflow/services/listening/listening_artwork.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_store.dart';

const List<int> _jpeg = <int>[0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 74, 70, 73, 70];
const String _s3 =
    'https://npr-production-npr.s3.us-east-1.amazonaws.com/17/9c/cover.jpg';

String _brightspot(String inner) =>
    'https://npr.brightspotcdn.com/dims3/default/strip/false/crop/'
    '3000x3000+0+0/resize/3000/quality/66/format/jpg/'
    '?url=${Uri.encodeComponent(inner)}';

ListeningEpisode _ep({
  required String id,
  String? imageUrl,
}) =>
    ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: '第 $id 集',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: 'https://example.com/$id',
      imageUrl: imageUrl,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late Directory artDir;
  late File cachedFile;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_v241_thumb_test');
    artDir = Directory('${tmp.path}${Platform.pathSeparator}art')
      ..createSync(recursive: true);
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningStudyCache.debugDisableWrites = true;
    ListeningArtworkService.debugDisableWrites = true;

    cachedFile = File('${artDir.path}${Platform.pathSeparator}cover.bin')
      ..writeAsBytesSync(_jpeg);
    await Hive.box(AppConstants.hiveBoxSettings).put(
      kListeningArtworkCacheKey,
      <String, Object?>{
        ListeningArtworkService.cacheKeyOf('ep-thumb-file'): <String, Object?>{
          'at': DateTime.now().millisecondsSinceEpoch,
          'url': _s3,
          'file': cachedFile.path,
          'source': 'page',
        },
        ListeningArtworkService.cacheKeyOf('ep-thumb-urlonly'):
            <String, Object?>{
          'at': DateTime.now().millisecondsSinceEpoch,
          'url': 'https://img.example.com/only-url.jpg',
          'file': '${artDir.path}${Platform.pathSeparator}gone.bin',
          'source': 'page',
        },
      },
    );
  });

  tearDownAll(() {
    ListeningStudyCache.debugDisableWrites = false;
    ListeningArtworkService.debugDisableWrites = false;
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> pumpThumb(WidgetTester tester, ListeningEpisode ep) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Center(
            child: ListeningEpisodeThumb(episode: ep, size: 46),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
  }

  testWidgets('有本地大图缓存 → Image.file（与播放页同一份，秒开不重复下）', (tester) async {
    await pumpThumb(tester, _ep(id: 'ep-thumb-file', imageUrl: _brightspot(_s3)));
    expect(tester.takeException(), isNull);
    final Finder img = find.byKey(listeningThumbImageKey('ep-thumb-file'));
    expect(img, findsOneWidget);
    final Image image = tester.widget<Image>(img);
    expect(image.image, isA<FileImage>());
    expect((image.image as FileImage).file.path, cachedFile.path);
    expect(find.byKey(listeningThumbKey('ep-thumb-file')), findsOneWidget);
  });

  testWidgets('只有 RSS 图 → 解 brightspot 包装后的 S3 直链 Image.network', (tester) async {
    await pumpThumb(tester, _ep(id: 'ep-thumb-rss', imageUrl: _brightspot(_s3)));
    expect(tester.takeException(), isNull);
    final Image image =
        tester.widget<Image>(find.byKey(listeningThumbImageKey('ep-thumb-rss')));
    expect(image.image, isA<NetworkImage>());
    expect((image.image as NetworkImage).url, _s3,
        reason: '列表也用解 CDN 包装后的直链，不是会 403 的 brightspot');
  });

  testWidgets('本地文件没了但有缓存 URL → 回退网络图（不白块）', (tester) async {
    await pumpThumb(tester, _ep(id: 'ep-thumb-urlonly'));
    expect(tester.takeException(), isNull);
    final Image image = tester
        .widget<Image>(find.byKey(listeningThumbImageKey('ep-thumb-urlonly')));
    expect((image.image as NetworkImage).url, 'https://img.example.com/only-url.jpg');
  });

  testWidgets('无图 / 非 http 图 → 耳机占位，不造假封面、不抛', (tester) async {
    for (final String id in <String>['ep-thumb-none', 'ep-thumb-ftp']) {
      await pumpThumb(
        tester,
        _ep(
          id: id,
          imageUrl: id == 'ep-thumb-ftp' ? 'ftp://bad/x.jpg' : null,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(listeningThumbImageKey(id)), findsNothing);
      expect(find.byIcon(Icons.headphones_rounded), findsOneWidget);
    }
  });

  testWidgets('网络图首帧前 / 失败都显示带 key 的耳机占位（不留空白格）', (tester) async {
    await pumpThumb(tester, _ep(id: 'ep-thumb-loading', imageUrl: _brightspot(_s3)));
    expect(tester.takeException(), isNull);
    // 46×46 格子任何时候都要有内容：首帧未到显示占位；RSS 图失败 errorBuilder 也回到同一占位。
    expect(
      find.byKey(const ValueKey<String>('listening-thumb-placeholder-ep-thumb-loading')),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.headphones_rounded), findsOneWidget);
  });

  testWidgets('ListeningEpisodeRow：缩略图 + 标题/副标/trailing/点击都正常', (tester) async {
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: ListeningEpisodeRow(
            episode: _ep(id: 'ep-thumb-row', imageUrl: _brightspot(_s3)),
            subtitle: '11-27',
            trailing: const Text('可能打不开'),
            onTap: () => taps++,
            tintIndex: 1,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('第 ep-thumb-row 集'), findsOneWidget);
    expect(find.text('11-27'), findsOneWidget);
    expect(find.text('可能打不开'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
    expect(find.byKey(listeningThumbKey('ep-thumb-row')), findsOneWidget);
    await tester.tap(find.text('第 ep-thumb-row 集'));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}
