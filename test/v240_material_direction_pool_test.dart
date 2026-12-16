import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_direction_quality.dart'
    show rejectExamCandidate;
import 'package:readflow/services/material_discovery.dart';
import 'package:readflow/services/material_taxonomy.dart';

/// v2.40「按方向找」数据层：feed → 文章级候选 → 去重/时间排序/来源均衡/
/// 子分类保底/真题限额 → 池；测试注入假 fetcher / 假真题搜索，不连真网。
void main() {
  DateTime day(int daysAgo) =>
      DateTime(2026, 12, 16, 12).subtract(Duration(days: daysAgo));

  String iso(int daysAgo) => day(daysAgo).toUtc().toIso8601String();

  FeedItem feedItem(
    String sourceId,
    String title, {
    String? link,
    String? published,
    String? imageUrl,
  }) =>
      FeedItem(
        title: title,
        link: link ?? 'https://example.com/news/2026/12/$sourceId-story-${title.hashCode.abs()}',
        published: published,
        imageUrl: imageUrl,
      );

  DirectionArticle art(
    String sourceId,
    String title, {
    DateTime? at,
    String? url,
  }) {
    final s = directionSourceOf(sourceId)!;
    return DirectionArticle(
      title: title,
      url: url ?? 'https://example.com/${sourceId}/${title.hashCode.abs()}-long-slug',
      sourceLabel: s.label,
      sourceId: sourceId,
      kind: s.kind,
      publishedAt: at,
    );
  }

  DirectionFeedFetcher fetcherOf(
    Map<String, List<FeedItem>> bySource, {
    Set<String> failing = const <String>{},
    List<String>? calls,
  }) =>
      (DirectionSource source) async {
        calls?.add(source.id);
        if (failing.contains(source.id)) throw StateError('offline:${source.id}');
        return bySource[source.id] ?? const <FeedItem>[];
      };

  group('单条映射（FeedItem → DirectionArticle）', () {
    test('RFC822 发布时间解析成本地时间；来源名/类型/图/URL 原样带', () {
      final src = directionSourceOf('npr_science')!;
      final a = articleFromFeedItem(
        source: src,
        item: const FeedItem(
          title: 'Science has debunked the so-called &apos;curse of the drummer&apos;',
          link:
              'https://www.npr.org/2026/12/15/nx-s1-6075936/science-has-debunked-the-so-called-curse-of-the-drummer',
          published: 'Tue, 15 Dec 2026 19:01:38 -0500',
          imageUrl: 'https://media.npr.org/assets/img/photo.jpg',
        ),
      );
      expect(a, isNotNull);
      expect(a!.title, "Science has debunked the so-called 'curse of the drummer'");
      expect(a.sourceLabel, 'NPR');
      expect(a.sourceId, 'npr_science');
      expect(a.kind, 'news');
      expect(a.titleCn, '');
      expect(a.isExam, isFalse);
      expect(a.imageUrl, 'https://media.npr.org/assets/img/photo.jpg');
      expect(a.publishedAt!.toUtc(), DateTime.utc(2026, 12, 16, 0, 1, 38));
    });

    test('栏目页/首页/促销条目在映射层直接丢弃（返回 null）', () {
      final src = directionSourceOf('npr_science')!;
      expect(
        articleFromFeedItem(
          source: src,
          item: feedItem('npr_science', 'Nature News & Comment'),
        ),
        isNull,
      );
      expect(
        articleFromFeedItem(
          source: src,
          item: feedItem('npr_science', 'A real looking title',
              link: 'https://www.npr.org/sections/science/'),
        ),
        isNull,
      );
      expect(
        articleFromFeedItem(
          source: src,
          item: feedItem('npr_science', 'Ulta Promo Codes: Up to 20% Off in December 2026'),
        ),
        isNull,
      );
      // 无日期保持 null（不编造）
      final noDate = articleFromFeedItem(
        source: src,
        item: feedItem('npr_science', 'A real story title about science and learning'),
      );
      expect(noDate, isNotNull);
      expect(noDate!.publishedAt, isNull);
    });

    test('Gutenberg 书号 / arXiv abs 链接按各自 kind 放行', () {
      final g = articleFromFeedItem(
        source: directionSourceOf('gutenberg_popular')!,
        item: const FeedItem(
          title: 'The Time Machine',
          link: 'https://www.gutenberg.org/ebooks/35',
        ),
      );
      expect(g, isNotNull);
      expect(g!.kind, 'book');
      expect(g.sourceLabel, 'Project Gutenberg');
      final p = articleFromFeedItem(
        source: directionSourceOf('arxiv_cl')!,
        item: feedItem('arxiv_cl', 'Some Rude Prompts Beat Polite Ones After Retries',
            link: 'https://arxiv.org/abs/2612.24854v1',
            published: '2026-12-15T16:43:31Z'),
      );
      expect(p, isNotNull);
      expect(p!.kind, 'paper');
      expect(p.publishedAt!.toUtc(), DateTime.utc(2026, 12, 15, 16, 43, 31));
    });

    test('真题候选 → DirectionArticle：来源名洗掉"DeepSeek 搜索"；只收真题文章页', () {
      final ok = examArticleFromCandidate(const DiscoveredCandidate(
        title: 'CET-4 真题 2024 年 6 月阅读（附答案解析）',
        url: 'https://example.com/cet4/2024-06-reading',
        sourceLabel: 'DeepSeek 搜索 · 教育考试',
        kind: 'exam',
        snippet: '大学英语四级真题阅读，含答案解析。',
        date: null,
      ));
      expect(ok, isNotNull);
      expect(ok!.sourceLabel, '教育考试');
      expect(ok.sourceLabel.contains('DeepSeek'), isFalse);
      expect(ok.isExam, isTrue);
      expect(ok.kind, 'exam');
      expect(ok.sourceId, kDirectionExamSourceId);

      expect(
        examArticleFromCandidate(const DiscoveredCandidate(
          title: 'Climate change and coastal cities',
          url: 'https://example.com/news/2026/climate-cities',
          sourceLabel: 'DeepSeek 搜索',
          kind: 'article',
          snippet: '',
        )),
        isNull,
      );
      expect(
        examArticleFromCandidate(const DiscoveredCandidate(
          title: '四六级真题_考试频道_教育网',
          url: 'https://exam.example.com/cet4/',
          sourceLabel: 'DeepSeek 搜索',
          kind: 'article',
          snippet: '',
        )),
        isNull,
      );
      expect(
        rejectExamCandidate(
          title: '2024年6月大学英语四级真题免费下载',
          url: 'https://example.com/exam/cet4-2024',
          snippet: '百度云网盘资料打包下载',
        ),
        isNotNull,
      );
    });

    test('humanDirectionSourceLabel：任意内部标签都洗成人话来源名', () {
      expect(humanDirectionSourceLabel('DeepSeek 搜索 · 教育考试'), '教育考试');
      expect(humanDirectionSourceLabel('DeepSeek 搜索', url: 'https://www.exam.edu.cn/a/b'), 'exam.edu.cn');
      expect(humanDirectionSourceLabel('NPR'), 'NPR');
      expect(humanDirectionSourceLabel(''), '公开源');
    });
  });

  group('MaterialDirectionPool.load（假 fetcher / 假真题搜索）', () {
    test('多源成功：按源各拉一次；过滤/去重/排序/选池；notes 为空', () async {
      final calls = <String>[];
      final pool = MaterialDirectionPool(
        fetcher: fetcherOf(
          <String, List<FeedItem>>{
            'npr_science': <FeedItem>[
              feedItem('npr_science', 'Science has debunked the curse of the drummer',
                  published: iso(1)),
              feedItem('npr_science', 'Nature News & Comment'),
            ],
            'npr_tech': <FeedItem>[
              feedItem('npr_tech', 'AI is rewriting the language classroom now',
                  published: iso(2)),
            ],
            'sd_top': <FeedItem>[
              feedItem('sd_top', 'A scorpion the size of a coffee table roamed Earth',
                  published: iso(0)),
            ],
            'phys_tech': <FeedItem>[
              feedItem('phys_tech', 'Safeguarding journalism requires critical AI literacy',
                  published: iso(3)),
            ],
            'ars': <FeedItem>[
              feedItem('ars', 'FDA approves unproven blood test for multiple cancers',
                  published: iso(1)),
            ],
          },
          calls: calls,
        ),
      );
      final sel = resolveDirectionSelection(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['sci_tech'],
      );
      final res = await pool.load(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['sci_tech'],
      );
      expect(calls.toSet(), sel.feedSources.map((s) => s.id).toSet(),
          reason: '每个源恰好拉一次');
      expect(calls.length, sel.feedSources.length);
      expect(res.sourcesTotal, sel.feedSources.length);
      expect(res.sourcesFailedCount, 0);
      expect(res.sourcesFailed, isEmpty);
      expect(res.notes, isEmpty);
      expect(res.rawCount, 5, reason: '6 条 feed 里 1 条栏目页在映射层被丢弃 → 5 条合格');
      expect(res.items, hasLength(5));
      expect(res.items.first.title, 'A scorpion the size of a coffee table roamed Earth');
      expect(res.items.first.publishedAt, isNotNull);
      expect(res.items.map((a) => a.sourceLabel).toSet(),
          containsAll(<String>['NPR', 'ScienceDaily', 'TechXplore', 'Ars Technica']));
      // 没有任何条目能是栏目页/促销
      for (final a in res.items) {
        expect(a.title, isNot('Nature News & Comment'));
        expect(a.title.contains('Promo Codes'), isFalse);
      }
    });

    test('单源失败：其余照常出池 + 如实记「N 个源未连上」/未连上的源名', () async {
      final pool = MaterialDirectionPool(
        fetcher: fetcherOf(
          <String, List<FeedItem>>{
            'smith_travel': <FeedItem>[
              feedItem('smith_travel',
                  'Discover the Wonders of Norway',
                  link: 'https://www.smithsonianmag.com/travel/discover-the-wonders-of-norway-180989881/',
                  published: iso(1)),
            ],
          },
          failing: <String>{'gutenberg_travel'},
        ),
      );
      final res = await pool.load(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['travel'],
      );
      expect(res.items, hasLength(1));
      expect(res.items.single.sourceLabel, 'Smithsonian');
      expect(res.sourcesTotal, 2);
      expect(res.sourcesFailedCount, 1);
      expect(res.sourcesFailed, <String>['Project Gutenberg']);
      expect(res.notes, <String>['未连上的源：Project Gutenberg']);
    });

    test('全部源失败：空池 + note「公开源这次都没连上…」（错误态用）', () async {
      final pool = MaterialDirectionPool(
        fetcher: fetcherOf(
          const <String, List<FeedItem>>{},
          failing: <String>{'smith_travel', 'gutenberg_travel'},
        ),
      );
      final res = await pool.load(
        direction: MaterialDirection.scene,
        selectedIds: const <String>['travel'],
      );
      expect(res.items, isEmpty);
      expect(res.sourcesTotal, 2);
      expect(res.sourcesFailedCount, 2);
      expect(res.sourcesFailed, <String>['Smithsonian', 'Project Gutenberg']);
      expect(res.notes.first, contains('都没连上'));
      expect(res.sourcesFailedCount, greaterThanOrEqualTo(res.sourcesTotal));
    });

    test('整个方向：不调用真题搜索（不自动花钱）；只拉 feed', () async {
      var examCalls = 0;
      final pool = MaterialDirectionPool(
        fetcher: fetcherOf(<String, List<FeedItem>>{
          'npr_news': <FeedItem>[
            feedItem('npr_news', 'A real news story from NPR today about the economy',
                published: iso(1)),
          ],
          'gutenberg_popular': <FeedItem>[
            const FeedItem(
              title: 'Pride and Prejudice',
              link: 'https://www.gutenberg.org/ebooks/1342',
            ),
          ],
        }),
      );
      final res = await pool.load(
        direction: MaterialDirection.form,
        examSearcher: (List<String> q) async {
          examCalls++;
          return const <DiscoveredCandidate>[];
        },
      );
      expect(examCalls, 0, reason: '整个方向不自动搜真题');
      expect(res.items.any((a) => a.isExam), isFalse);
      expect(res.sourcesTotal, resolveDirectionSelection(direction: MaterialDirection.form).feedSources.length);
    });

    test('真题子分类：走注入的真题搜索，只留真题文章页、最多 8 条；空结果给诚实 note', () async {
      final queriesSeen = <String>[];
      final pool = MaterialDirectionPool(
        fetcher: fetcherOf(const <String, List<FeedItem>>{}),
      );
      final res = await pool.load(
        direction: MaterialDirection.form,
        selectedIds: const <String>['cet4'],
        examSearcher: (List<String> queries) async {
          queriesSeen.addAll(queries);
          return <DiscoveredCandidate>[
            for (var i = 1; i <= 9; i++)
              DiscoveredCandidate(
                title: 'CET-4 真题 2024 年 6 月阅读 第 $i 套',
                url: 'https://example.com/cet4/2024-set-$i',
                sourceLabel: 'DeepSeek 搜索 · 教育考试',
                kind: 'exam',
                snippet: '大学英语四级真题阅读',
                date: day(i),
              ),
            const DiscoveredCandidate(
              title: 'Climate change and coastal cities',
              url: 'https://example.com/news/2026/climate-cities',
              sourceLabel: 'DeepSeek 搜索',
              kind: 'article',
            ),
            const DiscoveredCandidate(
              title: '四六级真题_考试频道_教育网',
              url: 'https://exam.example.com/cet4/',
              sourceLabel: 'DeepSeek 搜索',
              kind: 'article',
            ),
          ];
        },
      );
      expect(queriesSeen.any((q) => q.contains('CET-4')), isTrue);
      expect(res.items, hasLength(8), reason: '真题每批最多 8 条');
      expect(res.items.every((a) => a.isExam && a.kind == 'exam'), isTrue);
      expect(res.items.every((a) => a.sourceLabel == '教育考试'), isTrue);
      expect(res.items.any((a) => a.title.contains('Climate')), isFalse);
      expect(res.items.any((a) => a.title.contains('考试频道')), isFalse);
      expect(res.sourcesTotal, 1);
      expect(res.sourcesFailedCount, 0);
      expect(res.notes, isEmpty);

      // 空结果：note 提醒"真题源有限，建议去『找材料』按考试搜"
      final empty = await pool.load(
        direction: MaterialDirection.form,
        selectedIds: const <String>['cet4'],
        examSearcher: (List<String> q) async => const <DiscoveredCandidate>[],
      );
      expect(empty.items, isEmpty);
      expect(empty.notes.any((n) => n.contains('真题源有限')), isTrue);
    });

    test('真题搜索失败/未接入：记 failed「真题」并如实提示，不抛', () async {
      final pool = MaterialDirectionPool(
        fetcher: fetcherOf(const <String, List<FeedItem>>{}),
      );
      final failed = await pool.load(
        direction: MaterialDirection.scene,
        selectedIds: const <String>['exam'],
        examSearcher: (List<String> q) async => throw StateError('search down'),
      );
      expect(failed.items, isEmpty);
      expect(failed.sourcesTotal, 1);
      expect(failed.sourcesFailed, contains('真题'));
      expect(failed.sourcesFailedCount, 1);
      expect(failed.notes, isNotEmpty);
      final noSearcher = await pool.load(
        direction: MaterialDirection.scene,
        selectedIds: const <String>['exam'],
      );
      expect(noSearcher.items, isEmpty);
      expect(noSearcher.sourcesFailed, contains('真题'));
    });

    test('多选 [四级真题 + 外刊]：feed 与真题都出现，各自按规则过滤/限额', () async {
      final pool = MaterialDirectionPool(
        fetcher: fetcherOf(<String, List<FeedItem>>{
          'npr_news': <FeedItem>[
            feedItem('npr_news', 'A real NPR news story about learning today',
                published: iso(0)),
          ],
          'npr_world': <FeedItem>[
            feedItem('npr_world', 'Another real NPR world story worth reading',
                published: iso(1)),
          ],
        }),
      );
      final res = await pool.load(
        direction: MaterialDirection.form,
        selectedIds: const <String>['cet4', 'news'],
        examSearcher: (List<String> q) async => <DiscoveredCandidate>[
          const DiscoveredCandidate(
            title: 'CET-4 真题 2024 年 6 月阅读',
            url: 'https://example.com/cet4/2024-reading',
            sourceLabel: 'DeepSeek 搜索 · 教育考试',
            kind: 'exam',
            snippet: '四级真题阅读',
          ),
        ],
      );
      expect(res.items.where((a) => a.isExam).length, 1);
      expect(res.items.where((a) => a.kind == 'news').length, 2);
      expect(res.items.length, 3);
      expect(res.sourcesFailedCount, 0);
    });

    test('feed 无日期（Gutenberg 检索）排在带日期文章之后；不编日期', () async {
      final pool = MaterialDirectionPool(
        fetcher: fetcherOf(<String, List<FeedItem>>{
          'smith_travel': <FeedItem>[
            feedItem('smith_travel', 'Discover the Wonders of Norway',
                link: 'https://www.smithsonianmag.com/travel/discover-the-wonders-of-norway-180989881/',
                published: iso(1)),
          ],
          'gutenberg_travel': <FeedItem>[
            const FeedItem(
              title: 'The Innocents Abroad',
              link: 'https://www.gutenberg.org/ebooks/3176',
            ),
          ],
        }),
      );
      final res = await pool.load(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['travel'],
      );
      expect(res.items, hasLength(2));
      expect(res.items.first.sourceLabel, 'Smithsonian');
      expect(res.items.first.publishedAt, isNotNull);
      expect(res.items.last.sourceLabel, 'Project Gutenberg');
      expect(res.items.last.publishedAt, isNull, reason: 'Gutenberg 检索没日期，不编造');
    });
  });
}
