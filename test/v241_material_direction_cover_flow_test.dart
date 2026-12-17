import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/database.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_cover_backfill.dart'
    show CoverFetchFailure, CoverFetchResult;
import 'package:readflow/services/material_library.dart';
import 'package:readflow/services/material_taxonomy.dart';
import 'package:readflow/widgets/material_result_list.dart';

import 'channel_hide_harness.dart';

/// v2.41 封面回归（真实页面行为，全链）：
/// - 有 `imageUrl` 的条目：卡片画 104px 真封面（本地真实照片 fixture 注入
///   MemoryImage；生产是 `Image.network`）；
/// - feed 没图的条目：后台补抓（fake fetcher，不联网）→ 卡片换真封面 + 回写快照；
/// - 「开始读 / 保存」入库：`materials.cover_url` 写同一张图（阅读器 hero / 「我的」卡
///   都读它）；
/// - 「我的」卡显示封面（`MaterialResultCoverThumb`）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  const String aTitle = 'How AI Is Rewiring the Way We Learn Languages';
  const String aCn = 'AI 如何改写语言学习';
  const String aUrl = 'https://example.com/news/ai-is-rewiring-language-learning';
  const String aCover = 'https://example.com/img/a-cover.jpg';
  const String bTitle = 'The Science of Sleep and Memory';
  const String bCn = '睡眠与记忆的科学';
  const String bUrl = 'https://example.com/news/the-science-of-sleep-and-memory';
  const String bBackfill = 'https://example.com/img/backfilled-sleep-cover.jpg';

  const String rawBody = '''
中文
Home
CAE in Media
Detail
Published: 16 December 2026
The real article body starts here with enough words to pass the quality gate. It explains how AI changes language learning for adult learners in many ways, with clear examples and practical advice for daily study.

A second paragraph continues the argument with data from classrooms and self-study groups around the world, and it offers a short checklist for learners.
''';

  testWidgets('有图=卡片真封面；无图=后台补抓→换卡+回写快照；保存/开始读写 cover_url；我的卡有封面', (tester) async {
    final coverBytes = File('test/fixtures/v241/cover_1.jpg').readAsBytesSync();
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        channelCard(
          aTitle,
          aUrl,
          titleCn: aCn,
          imageUrl: aCover,
          sourceLabel: 'The Atlantic',
        ),
        channelCard(
          bTitle,
          bUrl,
          titleCn: bCn,
          sourceLabel: 'ScienceDaily',
        ),
      ],
    );

    final fetched = <String>[];
    Future<CoverFetchResult> coverFetcher(String url) async {
      fetched.add(url);
      if (url == bUrl) return const CoverFetchResult.found(bBackfill);
      return const CoverFetchResult.failed(CoverFetchFailure.pageNoImage, 'no');
    }

    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: fakeDirectionPool(),
      coverFetcher: coverFetcher,
      coverImageProvider: (String url) => MemoryImage(coverBytes),
      fetchContent: (String url, String title) async => rawBody,
      readerBuilder: (int materialId) => Scaffold(
        appBar: AppBar(title: const Text('READER_STUB'), backgroundColor: Colors.transparent),
        body: Center(child: Text('READER_STUB_$materialId')),
      ),
    );
    // 等后台补抓完成：两张卡都出现真实 Image（补抓前 B 只有占位）
    for (var i = 0; i < 8 && find.byType(Image).evaluate().length < 2; i++) {
      await settleChannel(tester, rounds: 1, ms: 250);
    }
    await settleChannel(tester, rounds: 2, ms: 200);

    expect(fetched, <String>[bUrl], reason: '只给没图的 B 补抓一次；有图的 A 不抓');
    expect(find.byType(Image), findsNWidgets(2), reason: 'A 原有真封面 + B 补抓到后换真封面');
    expect(find.text(aCn), findsOneWidget);
    expect(find.text(aTitle), findsOneWidget);
    expect(find.text(bCn), findsOneWidget);
    expect(find.text(bTitle), findsOneWidget);
    expect(find.text('The Atlantic'), findsOneWidget);
    expect(find.text('ScienceDaily'), findsOneWidget);

    // 快照（schema 2）里两张封面都在（A 原有 + B 补抓回写）
    final ChannelRunSnapshot? snap = await tester.runAsync<ChannelRunSnapshot?>(
      () => MaterialChannelStore.loadSnapshot('topic:all', minSchema: 2),
    );
    expect(snap, isNotNull);
    Map<String, Object?> byUrl(String u) =>
        snap!.items.firstWhere((m) => m['url'] == u);
    expect(byUrl(aUrl)['imageUrl'], aCover);
    expect(byUrl(bUrl)['imageUrl'], bBackfill, reason: '补抓结果回写快照');
    expect(byUrl(bUrl)['titleCn'], bCn);

    // 1. 保存 A（书签）→ 入库 materials.cover_url == A 卡片那张图
    final bookmark = find.byTooltip('保存到我的');
    expect(bookmark, findsNWidgets(2));
    await tester.ensureVisible(bookmark.first);
    await tester.pump();
    await tester.tap(bookmark.first);
    for (var i = 0; i < 16 && find.byTooltip('已在我的').evaluate().isEmpty; i++) {
      await settleChannel(tester, rounds: 1, ms: 250);
    }
    expect(find.byTooltip('已在我的'), findsWidgets);

    // 2. 开始读 B（无图→补抓图）→ 入库 cover_url == 补抓的那张图 → 阅读器替身
    final readB = find.text('开始读').last;
    await tester.ensureVisible(readB);
    await tester.pump();
    await tester.tap(readB);
    for (var i = 0; i < 8 && find.textContaining('READER_STUB_').evaluate().isEmpty; i++) {
      await settleChannel(tester, rounds: 1, ms: 300);
    }
    expect(find.textContaining('READER_STUB_'), findsOneWidget, reason: '进入阅读器');
    await tester.pageBack();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    await settleChannel(tester, rounds: 3, ms: 250);

    final List<ShelfItem> shelf = await tester.runAsync<List<ShelfItem>>(
          () => MaterialLibrary.shelf(limit: 20),
        ) ??
        const <ShelfItem>[];
    ShelfItem byTitle(String t) => shelf.firstWhere((e) => e.title == t);
    expect(byTitle(aTitle).coverUrl, aCover, reason: '保存 A：cover_url 写同一张图');
    expect(byTitle(aTitle).titleCn, aCn);
    expect(byTitle(bTitle).coverUrl, bBackfill, reason: '开始读 B：cover_url 写补抓到的同一张图');
    expect(byTitle(bTitle).titleCn, bCn);

    // 3. 「我的」Tab：A 已保存 → 卡有封面（MaterialResultCoverThumb）
    await tester.tap(find.text('我的').first);
    await settleChannel(tester, rounds: 4, ms: 300);
    expect(find.textContaining('频道材料 1 篇'), findsOneWidget);
    expect(find.text(aCn), findsOneWidget);
    expect(find.byType(MaterialResultCoverThumb), findsOneWidget,
        reason: '我的卡显示 cover_url 真封面');

    await finishChannel(tester);
  });
}
