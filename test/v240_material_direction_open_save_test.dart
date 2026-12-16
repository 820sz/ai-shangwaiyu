import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/database.dart';
import 'package:readflow/services/material_library.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.40「按方向找」行为：打开/收藏/我的。
/// - 开始读：抓正文（测试注入）→ 清掉开头导航/Published/站点残渣 → 入库（英文原题
///   + 中文 title_cn）→ 进阅读器（替身页验证路由与 materialId）；
/// - 收藏图标：先抓正文入库再记「保存到我的」→「我的」出现中文主标题材料卡；
/// - 打开过的正文里不含 `CAE in Media` / `Published:` 这类开头残渣。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  // 带开头残渣的"抓回来的原文"：清理后应以 The real article body 开头
  const String rawWithBoilerplate = '''
中文
Home
CAE in Media
Detail
Published: 16 December 2026
The real article body starts here with enough words to pass the quality gate. It explains how AI changes language learning for adult learners in many ways, with clear examples and practical advice for daily study.

A second paragraph continues the argument with data from classrooms and self-study groups around the world, and it offers a short checklist for learners.
''';

  testWidgets('开始读清正文并入库 title_cn；收藏图标→我的可见', (tester) async {
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        channelCard(
          'How AI Is Rewiring the Way We Learn Languages',
          'https://example.com/news/ai-language',
          titleCn: 'AI 如何改写语言学习',
          sourceLabel: 'NPR',
        ),
        channelCard(
          'The Science of Sleep and Memory',
          'https://example.com/paper/sleep',
          titleCn: '睡眠与记忆的科学',
          sourceLabel: 'ScienceDaily',
        ),
      ],
    );

    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: fakeDirectionPool(),
      fetchContent: (String url, String title) async => rawWithBoilerplate,
      readerBuilder: (int materialId) => Scaffold(
        appBar: AppBar(title: const Text('READER_STUB'), backgroundColor: Colors.transparent),
        body: Center(child: Text('READER_STUB_$materialId')),
      ),
    );
    await settleChannel(tester, rounds: 2, ms: 150);
    expect(find.text('AI 如何改写语言学习'), findsOneWidget);
    expect(find.text('睡眠与记忆的科学'), findsOneWidget);

    // 1. 开始读第一张：抓正文→清理→入库→进阅读器
    await tester.tap(find.text('开始读').first);
    await settleChannel(tester, rounds: 4, ms: 300);
    expect(find.text('READER_STUB_1'), findsOneWidget, reason: '进了阅读器（替身页显示 materialId）');
    // 阅读器打开期间「开始读」是 loading（有转圈动画）→ 不能用 pumpAndSettle；
    // 有界推帧让路由返回 + finally 清 busy 即可。
    await tester.pageBack();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    await settleChannel(tester, rounds: 3, ms: 250);

    // 2. 入库核对：英文原题 + 中文 title_cn + 正文已清掉开头残渣
    final Map<String, Object?>? readerItem = await tester.runAsync<Map<String, Object?>?>(() async {
      final shelf = await MaterialLibrary.shelf(limit: 20);
      final ShelfItem item = shelf.firstWhere(
        (e) => e.title == 'How AI Is Rewiring the Way We Learn Languages',
      );
      final chunks = await DatabaseService.getMaterialChunks(item.id);
      final body = chunks.map((c) => '${c['text'] ?? ''}').join('\n');
      return <String, Object?>{
        'id': item.id,
        'title': item.title,
        'titleCn': item.titleCn,
        'body': body,
      };
    });
    expect(readerItem, isNotNull);
    expect(readerItem!['titleCn'], 'AI 如何改写语言学习', reason: '中文译名落库 title_cn');
    final String body = '${readerItem['body']}';
    expect(body, startsWith('The real article body starts here'));
    for (final junk in <String>['中文', 'Home', 'CAE in Media', 'Detail', 'Published:']) {
      expect(body.contains(junk), isFalse, reason: '正文不该残留「$junk」');
    }
    expect(body, contains('A second paragraph continues the argument'));

    // 3. 收藏第二张（书签图标 tooltip=保存到我的）→ 入库 + 保存关系
    final bookmark = find.byTooltip('保存到我的');
    expect(bookmark, findsWidgets);
    await tester.ensureVisible(bookmark.last);
    await tester.pump();
    await tester.tap(bookmark.last);
    await settleChannel(tester, rounds: 4, ms: 300);
    expect(find.byTooltip('已在我的'), findsWidgets, reason: '收藏后书签变为已在我的');

    // 4. 「我的」Tab：出现刚收藏的中文主标题材料卡
    await tester.tap(find.text('我的').first);
    await settleChannel(tester, rounds: 4, ms: 300);
    expect(find.textContaining('频道材料 1 篇'), findsOneWidget);
    expect(find.text('睡眠与记忆的科学'), findsOneWidget);
    expect(find.text('The Science of Sleep and Memory'), findsOneWidget);

    await finishChannel(tester);
  });
}
