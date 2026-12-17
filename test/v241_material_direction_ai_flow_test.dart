import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_direction_ai.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.41 AI 全网选材 · 界面确认/费用（行为）：
/// - 进页首载免费、**不跑 AI**（`aiCalls == 0`）；
/// - 手动刷新（已配 Key / 注入替身）弹轻选择：`用 AI 去全网找好文章`（本次最多约
///   ¥0.03，按成功请求计费） / `只用公开源（免费）`；
/// - 选 AI：目录 + AI 精选一起进池（AI 排最前、站名 `The Atlantic`），元信息卡只加
///   一行 `AI 精选 1 篇 · 本次约 ¥0.025`；快照记 `api_requests=5/cost_cny=0.025` 与封面；
/// - 再刷新选「只用公开源（免费）」：不再调 AI（`aiCalls` 仍 1），AI 文章不再出现，
///   花费归零；
/// - 无 Key/未注入替身（其它 channel 测试）不发任何付费调用、直接免费刷新。
/// 本机无 DeepSeek Key：全程注入 fake runner，**不真发计费调用**。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('手动刷新才问 AI；选 AI 记成本一行；选免费不调 AI；首载不花钱', (tester) async {
    const String dirTitle = 'Science has debunked the curse of the drummer';
    const String dirCn = '科学戳穿了鼓手诅咒的迷思';
    const String dirUrl =
        'https://www.npr.org/2026/12/15/nx-s1-6075936/science-has-debunked-the-so-called-curse-of-the-drummer';
    const String aiTitle = 'The quiet power of deep reading';
    const String aiCn = '深度阅读的安静力量';
    const String aiUrl =
        'https://www.theatlantic.com/ideas/archive/2026/12/deep-reading/123456/';
    const String aiCover = 'https://example.com/covers/deep-reading.jpg';

    final calls = <String>[];
    final pool = fakeDirectionPool(
      feeds: <String, List<FeedItem>>{
        'npr_science': <FeedItem>[
          FeedItem(
            title: dirTitle,
            link: dirUrl,
            published: DateTime.now()
                .subtract(const Duration(hours: 2))
                .toIso8601String(),
          ),
        ],
      },
      calls: calls,
    );
    final translation = fakeTitleTranslation(
      dict: const <String, String>{dirTitle: dirCn, aiTitle: aiCn},
    );
    var aiCalls = 0;
    DirectionAiRunner aiResearcher = (MaterialDirection d, List<String> ids) async {
      aiCalls++;
      return DirectionAiOutcome(
        articles: <DirectionArticle>[
          DirectionArticle(
            title: aiTitle,
            url: aiUrl,
            sourceLabel: 'The Atlantic',
            sourceId: kDirectionAiSourceId,
            kind: 'article',
            publishedAt: DateTime.now().subtract(const Duration(hours: 1)),
            imageUrl: aiCover,
            authority: 2,
            fromSearchApi: true,
            aiPicked: true,
            qualityScore: 88,
            content: 'A long, reported essay about reading, attention and memory. ' * 15,
          ),
        ],
        rawCount: 2,
        requests: 5,
        costCny: 0.025,
      );
    };

    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
      translation: translation,
      aiResearcher: aiResearcher,
    );
    await settleChannel(tester, rounds: 2, ms: 200);

    // 1. 进页首载：免费目录，不跑 AI、没有成本行、没有弹层
    expect(aiCalls, 0, reason: '进页首载绝不自动跑 AI');
    expect(find.text(dirCn), findsOneWidget);
    expect(find.textContaining('AI 精选'), findsNothing);
    expect(find.text('用 AI 去全网找好文章'), findsNothing);
    expect(find.textContaining('共 1 篇'), findsOneWidget);
    final feedCount = resolveDirectionSelection(
      direction: MaterialDirection.topic,
    ).feedSources.length;
    expect(calls.length, feedCount, reason: '首载只拉一轮免费公开源');

    // 2. 点右上刷新：弹轻确认（尚未花钱、尚未拉源）
    await tester.tap(find.byTooltip('刷新公开源（重新拉 feed）').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('用 AI 去全网找好文章'), findsOneWidget);
    expect(find.text('只用公开源（免费）'), findsOneWidget);
    expect(find.textContaining('本次最多约 ¥0.03'), findsOneWidget);
    expect(find.textContaining('按成功请求计费'), findsOneWidget);
    expect(aiCalls, 0, reason: '只是弹确认，用户点选前不调用');
    expect(calls.length, feedCount, reason: '只是弹确认，用户点选前不刷新');

    // 3. 选「用 AI 去全网找好文章」：目录 + AI 一起进池；成本只一行
    await tester.tap(find.text('用 AI 去全网找好文章'));
    await settleChannel(tester, rounds: 4, ms: 300);
    expect(aiCalls, 1);
    expect(calls.length, feedCount * 2, reason: 'AI 刷新也重拉一轮公开源');
    expect(find.text(aiCn), findsOneWidget, reason: 'AI 文章中文主标题');
    expect(find.text(aiTitle), findsOneWidget, reason: '英文副题');
    expect(find.text('The Atlantic'), findsOneWidget, reason: '来源显示站点名');
    expect(find.text(dirCn), findsOneWidget, reason: '目录源照常保留');
    expect(find.textContaining('共 2 篇'), findsOneWidget);
    expect(find.text('AI 精选 1 篇 · 本次约 ¥0.025'), findsOneWidget,
        reason: '只加一行成本说明');
    expect(find.textContaining('DeepSeek'), findsNothing);

    final ChannelRunSnapshot? paid = await tester.runAsync<ChannelRunSnapshot?>(
      () => MaterialChannelStore.loadSnapshot('topic:all', minSchema: 2),
    );
    expect(paid, isNotNull);
    expect(paid!.apiRequests, 5, reason: '快照记本次 AI 成功请求数');
    expect(paid.costCny, closeTo(0.025, 1e-9));
    expect(paid.items.first['url'], aiUrl, reason: 'AI 精选排最前');
    expect(paid.items.first['titleCn'], aiCn);
    expect(paid.items.first['imageUrl'], aiCover, reason: '封面随快照持久化');

    // 4. 再刷新选「只用公开源（免费）」：不调 AI、AI 文章消失、成本归零
    await tester.tap(find.byTooltip('刷新公开源（重新拉 feed）').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('只用公开源（免费）'));
    await settleChannel(tester, rounds: 4, ms: 300);
    expect(aiCalls, 1, reason: '免费刷新绝不悄悄调用付费 AI');
    expect(calls.length, feedCount * 3);
    expect(find.text(aiCn), findsNothing, reason: '免费刷新后只保留公开源结果');
    expect(find.text(dirCn), findsOneWidget);
    expect(find.textContaining('AI 精选'), findsNothing);
    expect(find.textContaining('共 1 篇'), findsOneWidget);
    final ChannelRunSnapshot? free = await tester.runAsync<ChannelRunSnapshot?>(
      () => MaterialChannelStore.loadSnapshot('topic:all', minSchema: 2),
    );
    expect(free!.apiRequests, 0);
    expect(free.costCny, 0);

    await finishChannel(tester);
  });
}
