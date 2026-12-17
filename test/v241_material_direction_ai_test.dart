import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_direction_ai.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_discovery.dart';
import 'package:readflow/services/material_taxonomy.dart';

/// v2.41 AI 全网选材纯逻辑：
/// - 查询计划（方向/子分类 → ≤2 条质量查询；真题子分类不跑 AI）；
/// - 质量分与质量闸（正文≥800、结构体检、文章级过滤、质量分≥45、来源洗站名）；
/// - 选池：AI 精选≤4、质量优先在前、同来源名≤2、宁缺勿滥；目录源配额/保底不破；
/// - 聚合器：AI 与 feed 并行；失败/0 篇仍返回目录结果并如实记成本/说明。
void main() {
  DateTime now = DateTime(2026, 12, 17, 1);
  String iso(int daysAgo) => now.subtract(Duration(days: daysAgo)).toIso8601String();

  String goodBody([int paragraphs = 6]) {
    const p =
        'Deep reading is a skill that rewards patience, and a growing body of research suggests that adults who protect quiet time for long articles remember more of what they read and feel calmer about their own attention. '
        'Teachers who ask learners to summarise arguments in their own words see better retention than those who assign skimmed highlights, because summarising forces the reader to notice structure, evidence and uncertainty. '
        'This article looks at the evidence, the limits of the studies and the practical routines that help people finish what they start.';
    return List<String>.generate(paragraphs, (i) => 'Part ${i + 1}. $p').join('\n\n');
  }

  DiscoveredCandidate aiCand({
    String title = 'The Quiet Power of Deep Reading',
    String url =
        'https://www.theatlantic.com/ideas/archive/2026/12/deep-reading-power/123456/',
    String sourceLabel = 'DeepSeek 搜索 · The Atlantic',
    String? content,
    int authority = 2,
    double rerankScore = 80,
    DateTime? date,
    String? imageUrl = 'https://example.com/covers/deep-reading.jpg',
  }) =>
      DiscoveredCandidate(
        title: title,
        url: url,
        sourceLabel: sourceLabel,
        snippet: 'Why long-form reading still matters.',
        imageUrl: imageUrl,
        authority: authority,
        date: date ?? now.subtract(const Duration(hours: 6)),
        rerankScore: rerankScore,
        fromSearchApi: true,
        content: content ?? goodBody(),
      );

  DirectionArticle feedArt(
    String sourceId,
    String title, {
    DateTime? at,
  }) {
    final s = directionSourceOf(sourceId)!;
    return DirectionArticle(
      title: title,
      url: 'https://example.com/news/${sourceId}/${title.hashCode.abs()}-story',
      sourceLabel: s.label,
      sourceId: sourceId,
      kind: s.kind,
      publishedAt: at ?? now.subtract(const Duration(hours: 2)),
      imageUrl: 'https://example.com/feed-$sourceId.jpg',
    );
  }

  group('查询计划（directionAiQueries）', () {
    test('整个方向 → 方向级 2 条质量查询；适用 AI', () {
      final qs = directionAiQueries(MaterialDirection.topic, const <String>[]);
      expect(qs, hasLength(kDirectionAiMaxQueries));
      expect(qs.first, contains('in-depth reported features'));
      expect(directionAiQueries(MaterialDirection.form, const <String>[]), hasLength(2));
      expect(directionAiQueries(MaterialDirection.scene, const <String>[]), hasLength(2));
      expect(directionAiApplicable(MaterialDirection.topic, const <String>[]), isTrue);
    });

    test('单子分类 → 该子分类 2 条；多选 → 每个取第 1 条（≤2）', () {
      final sci = directionAiQueries(MaterialDirection.topic, const <String>['sci_tech']);
      expect(sci, hasLength(2));
      expect(sci.first, 'in-depth science and technology reporting');
      expect(directionAiQueries(MaterialDirection.topic, const <String>['travel']).first,
          contains('travel writing'));
      final multi = directionAiQueries(
        MaterialDirection.topic,
        const <String>['travel', 'language'],
      );
      expect(multi, hasLength(2));
      expect(multi[0], contains('travel writing'));
      expect(multi[1], contains('language learning'));
      expect(directionAiCategoryHint(MaterialDirection.topic, const <String>['sci_tech']),
          contains('科学与技术'));
    });

    test('真题子分类不跑 AI：只选 cet4/cet6/exam → 空；与 news 多选 → 只出 news 查询', () {
      expect(directionAiQueries(MaterialDirection.form, const <String>['cet4']), isEmpty);
      expect(directionAiQueries(MaterialDirection.form, const <String>['cet6']), isEmpty);
      expect(directionAiQueries(MaterialDirection.scene, const <String>['exam']), isEmpty);
      expect(directionAiApplicable(MaterialDirection.scene, const <String>['exam']), isFalse);
      final mixed = directionAiQueries(
        MaterialDirection.form,
        const <String>['cet4', 'news'],
      );
      expect(mixed, isNotEmpty);
      expect(mixed.every((q) => !q.contains('CET')), isTrue);
      expect(mixed.first, contains('journalism'));
      expect(directionAiApplicable(MaterialDirection.form, const <String>['cet4', 'news']),
          isTrue);
    });

    test('费用标签与上限：2 搜索 + 4 抓取 × ¥0.005 = ¥0.03', () {
      expect(kDirectionAiMaxCostCny, closeTo(0.03, 1e-9));
      expect(directionAiCostLabel(kDirectionAiMaxCostCny), '¥0.03');
      expect(directionAiCostLabel(0.025), '¥0.025');
      expect(directionAiCostLabel(0.005), '¥0.005');
      expect(directionAiCostLabel(0), '¥0');
    });
  });

  group('质量分与质量闸（aiArticleFromCandidate）', () {
    test('高质量长文通过：来源洗成站名、带 content/qualityScore/封面、aiPicked', () {
      final a = aiArticleFromCandidate(aiCand(), now: now);
      expect(a, isNotNull);
      expect(a!.aiPicked, isTrue);
      expect(a.qualityScore, greaterThanOrEqualTo(kDirectionAiMinQuality));
      expect(a.sourceLabel, 'The Atlantic', reason: '不显示 DeepSeek 搜索');
      expect(a.sourceLabel.contains('DeepSeek'), isFalse);
      expect(a.content, contains('Deep reading is a skill'));
      expect(a.imageUrl, 'https://example.com/covers/deep-reading.jpg');
      expect(a.sourceId, kDirectionAiSourceId);
      expect(a.url, startsWith('https://www.theatlantic.com/'));
      expect(a.kind, 'article');
    });

    test('正文太短（<800）/来源只剩 DeepSeek 标签 → 拒/回落站点名；正文结构垃圾 → 拒', () {
      expect(
        aiArticleFromCandidate(aiCand(content: 'Too short to be a real article.'), now: now),
        isNull,
      );
      final noLabel = aiArticleFromCandidate(
        aiCand(sourceLabel: 'DeepSeek 搜索'),
        now: now,
      );
      expect(noLabel, isNotNull);
      expect(noLabel!.sourceLabel, 'theatlantic.com',
          reason: '只剩内部标签时回落站点域名，绝不显示 DeepSeek 搜索');
      // 15 行短导航 → MaterialContentReview 判非文章
      final nav = List<String>.generate(16, (i) => 'Section $i').join('\n');
      expect(aiArticleFromCandidate(aiCand(content: nav), now: now), isNull);
    });

    test('栏目/促销/非英文/首页 URL → 拒（AI 也要过文章级过滤）', () {
      expect(
        aiArticleFromCandidate(aiCand(title: 'Nature News & Comment'), now: now),
        isNull,
      );
      expect(
        aiArticleFromCandidate(
          aiCand(title: 'Black Friday deals: save up to 50% on laptops'),
          now: now,
        ),
        isNull,
      );
      expect(
        aiArticleFromCandidate(
          aiCand(
            title: 'Những câu chuyện khoa học mới nhất hôm nay',
            url: 'https://example.com/news/2026/12/viet-stories',
          ),
          now: now,
        ),
        isNull,
      );
      expect(
        aiArticleFromCandidate(
          aiCand(url: 'https://www.theatlantic.com/ideas/'),
          now: now,
        ),
        isNull,
      );
    });

    test('低质量（短正文+弱相关+低权威+很旧+无图）低于阈值 45 → 拒；新鲜/有图/高相关加分', () {
      final weak = aiArticleFromCandidate(
        aiCand(
          content: 'A short note. ' * 60, // ~840 chars
          authority: -1,
          rerankScore: 0,
          date: now.subtract(const Duration(days: 60)),
          imageUrl: null,
        ),
        now: now,
      );
      expect(weak, isNull, reason: '低质量不为凑数入选');
      final fresh = directionAiQualityScore(
        content: goodBody(),
        authority: 2,
        rerankScore: 80,
        publishedAt: now.subtract(const Duration(hours: 2)),
        now: now,
        hasCover: true,
      );
      final oldNoCover = directionAiQualityScore(
        content: goodBody(),
        authority: 2,
        rerankScore: 80,
        publishedAt: now.subtract(const Duration(days: 60)),
        now: now,
        hasCover: false,
      );
      expect(fresh, greaterThan(oldNoCover));
      expect(fresh, greaterThanOrEqualTo(75));
      final weakScore = directionAiQualityScore(
        content: 'A short note. ' * 60,
        authority: -1,
        rerankScore: 0,
        publishedAt: now.subtract(const Duration(days: 60)),
        now: now,
        hasCover: false,
      );
      expect(weakScore, lessThan(kDirectionAiMinQuality));
    });

    test('aiArticlesFromResearch：按质量分高→新排序，最多留 8 条', () {
      final cands = <DiscoveredCandidate>[
        for (var i = 0; i < 10; i++)
          aiCand(
            title: 'A thoughtful long read number $i about learning',
            url: 'https://www.example$i.com/ideas/2026/12/long-read-$i/',
            sourceLabel: 'DeepSeek 搜索 · Site$i',
            rerankScore: 20 + i * 8.0,
            authority: i.isEven ? 2 : 1,
          ),
      ];
      final out = aiArticlesFromResearch(cands, now: now);
      expect(out, hasLength(8));
      for (var i = 1; i < out.length; i++) {
        expect(out[i - 1].qualityScore, greaterThanOrEqualTo(out[i].qualityScore));
      }
      expect(out.every((a) => a.aiPicked && a.sourceLabel.startsWith('Site')), isTrue);
    });
  });

  group('选池：AI 质量优先 + 目录配额不破（selectDirectionArticles）', () {
    final sel = resolveDirectionSelection(
      direction: MaterialDirection.topic,
      selectedIds: const <String>['sci_tech'],
    );

    List<DirectionArticle> dirItems() => <DirectionArticle>[
          for (final s in sel.feedSources)
            for (var i = 0; i < 3; i++)
              feedArt(s.id, '${s.label} report number $i from ${s.id}',
                  at: now.subtract(Duration(hours: i + 1))),
        ];

    DirectionArticle aiArt(
      String label,
      double score, {
      String? url,
      String title = 'A quality AI long read about science and learning',
      DateTime? at,
    }) =>
        DirectionArticle(
          title: '$title $label ${score.toInt()}',
          url: url ?? 'https://www.${label.toLowerCase().replaceAll(' ', '')}.com/ideas/2026/12/$label-${score.toInt()}/',
          sourceLabel: label,
          sourceId: kDirectionAiSourceId,
          kind: 'article',
          publishedAt: at ?? now.subtract(const Duration(hours: 5)),
          imageUrl: 'https://example.com/ai-$label.jpg',
          aiPicked: true,
          qualityScore: score,
          content: goodBody(),
        );

    test('AI 精选最多 4、质量高→低排最前、同来源名≤2；其余目录源仍按配额/时间，总≤24', () {
      final all = <DirectionArticle>[
        ...dirItems(),
        aiArt('The Atlantic', 92),
        aiArt('The Atlantic', 88),
        aiArt('The Atlantic', 80, title: 'Third Atlantic long read'),
        aiArt('MIT Technology Review', 84),
        aiArt('MIT Technology Review', 78),
        aiArt('Aeon', 70),
        aiArt('Nautilus', 30), // 低于阈值不选
      ];
      final picked = selectDirectionArticles(all: all, selection: sel, maxItems: 24);
      final ai = picked.where((a) => a.aiPicked).toList();
      expect(ai, hasLength(kDirectionAiMaxPicked));
      expect(ai.map((a) => a.qualityScore).toList(), <double>[92, 88, 84, 78]);
      expect(ai.map((a) => a.sourceLabel).toList(), <String>[
        'The Atlantic', 'The Atlantic', 'MIT Technology Review', 'MIT Technology Review',
      ]);
      expect(picked.sublist(0, 4).every((a) => a.aiPicked), isTrue, reason: 'AI 精选排最前');
      expect(picked.length, lessThanOrEqualTo(24));
      // 目录部分仍时间新→旧，且来源不刷屏（预算=20 → 每源上限 ceil(20/11)=2）
      final dir = picked.where((a) => !a.aiPicked).toList();
      // 预算 20：每源≤ceil(20/11)=2、每来源名≤ceil(20/7)=3 →
      // NPR 3 + ScienceDaily 3 + Phys.org 3 + TechXplore 2 + Ars 2 + Verge 2 + WIRED 2 = 17
      expect(dir, hasLength(17));
      expect(picked, hasLength(21));
      for (var i = 1; i < dir.length; i++) {
        expect(dir[i - 1].publishedAt!.isBefore(dir[i].publishedAt!), isFalse);
      }
      final bySource = <String, int>{};
      for (final a in dir) {
        bySource[a.sourceId] = (bySource[a.sourceId] ?? 0) + 1;
      }
      expect(bySource.values.every((c) => c <= 2), isTrue, reason: '$bySource');
    });

    test('AI 与目录重复（同 URL/同标题）不重复入选；无 AI 时行为与 v2.40 一致', () {
      final dir = dirItems();
      final dupUrl = dir.first.url;
      final dupTitle = dir[1].title;
      final all = <DirectionArticle>[
        ...dir,
        aiArt('The Atlantic', 90, url: dupUrl),
        DirectionArticle(
          title: dupTitle,
          url: 'https://www.theatlantic.com/ideas/archive/2026/12/same-title/',
          sourceLabel: 'The Atlantic',
          sourceId: kDirectionAiSourceId,
          kind: 'article',
          publishedAt: now,
          aiPicked: true,
          qualityScore: 85,
          content: goodBody(),
        ),
        aiArt('Aeon', 75, title: 'A distinctive AI long read'),
      ];
      final picked = selectDirectionArticles(all: all, selection: sel, maxItems: 24);
      final ai = picked.where((a) => a.aiPicked).toList();
      expect(ai, hasLength(1));
      expect(ai.single.sourceLabel, 'Aeon');
      expect(picked.where((a) => a.url == dupUrl), hasLength(1));
      expect(picked.where((a) => a.title == dupTitle), hasLength(1));
      expect(picked, hasLength(24), reason: '1 AI + 23 目录'); 

      final base = selectDirectionArticles(all: dir, selection: sel, maxItems: 24);
      expect(base, hasLength(24));
      expect(base.every((a) => !a.aiPicked), isTrue);
    });
  });

  group('聚合器 AI 集成（MaterialDirectionPool.load）', () {
    final feeds = <String, List<FeedItem>>{
      'npr_science': <FeedItem>[
        FeedItem(
          title: 'Science has debunked the curse of the drummer',
          link:
              'https://www.npr.org/2026/12/15/nx-s1-6075936/science-has-debunked-the-so-called-curse-of-the-drummer',
          published: iso(1),
        ),
      ],
      'sd_top': <FeedItem>[
        FeedItem(
          title: 'A scorpion the size of a coffee table roamed Earth',
          link: 'https://www.sciencedaily.com/releases/2026/12/261214203434.htm',
          published: iso(1),
        ),
      ],
    };

    test('AI 与 feed 一起进池：AI 排最前、成本/请求数如实记；无 AI 时 aiRan=false', () async {
      final aiRunner = (MaterialDirection d, List<String> ids) async =>
          DirectionAiOutcome(
            articles: <DirectionArticle>[
              aiArticleFromCandidate(aiCand(), now: now)!,
              aiArticleFromCandidate(
                aiCand(
                  title: 'How memory changes when we sleep',
                  url: 'https://www.mit.edu/ideas/2026/12/memory-sleep/',
                  sourceLabel: 'DeepSeek 搜索 · MIT Technology Review',
                  rerankScore: 70,
                ),
                now: now,
              )!,
            ],
            rawCount: 6,
            requests: 5,
            costCny: 0.025,
          );
      final pool = MaterialDirectionPool(
        fetcher: (source) async => feeds[source.id] ?? const <FeedItem>[],
      );
      final res = await pool.load(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['sci_tech'],
        aiRunner: aiRunner,
      );
      expect(res.aiRan, isTrue);
      expect(res.aiPickedCount, 2);
      expect(res.aiRequests, 5);
      expect(res.aiCostCny, closeTo(0.025, 1e-9));
      expect(res.items.take(2).every((a) => a.aiPicked), isTrue);
      expect(res.items[0].sourceLabel, 'The Atlantic');
      expect(res.items[1].sourceLabel, 'MIT Technology Review');
      expect(res.items.skip(2).every((a) => !a.aiPicked), isTrue);
      expect(res.items.skip(2).map((a) => a.sourceLabel).toSet(),
          containsAll(<String>['NPR', 'ScienceDaily']));
      expect(res.rawCount, 4, reason: '2 目录 + 2 AI');
      expect(res.notes, isEmpty);

      final plain = await pool.load(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['sci_tech'],
      );
      expect(plain.aiRan, isFalse);
      expect(plain.aiPickedCount, 0);
      expect(plain.aiRequests, 0);
      expect(plain.aiCostCny, 0);
      expect(plain.items.every((a) => !a.aiPicked), isTrue);
    });

    test('AI 返回 0 篇 / AI 抛错：目录结果仍返回，notes 如实说，成本照记', () async {
      final pool = MaterialDirectionPool(
        fetcher: (source) async => feeds[source.id] ?? const <FeedItem>[],
      );
      final none = await pool.load(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['sci_tech'],
        aiRunner: (d, ids) async => const DirectionAiOutcome(
          requests: 2,
          costCny: 0.01,
          notes: <String>['AI 没找到符合质量要求的新文章'],
        ),
      );
      expect(none.items, hasLength(2), reason: '目录结果不因 AI 0 篇而丢');
      expect(none.aiRan, isTrue);
      expect(none.aiPickedCount, 0);
      expect(none.aiRequests, 2);
      expect(none.aiCostCny, closeTo(0.01, 1e-9));
      expect(none.notes, contains('AI 没找到符合质量要求的新文章'));

      final threw = await pool.load(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['sci_tech'],
        aiRunner: (d, ids) async => throw StateError('search down'),
      );
      expect(threw.items, hasLength(2), reason: 'AI 失败仍保留目录结果');
      expect(threw.aiRan, isTrue);
      expect(threw.aiPickedCount, 0);
      expect(threw.notes.any((n) => n.contains('AI 选材没成功')), isTrue);
    });
  });
}
