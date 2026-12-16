import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_quality.dart';
import 'package:readflow/services/material_direction_text.dart';
import 'package:readflow/services/material_taxonomy.dart';

/// v2.40「按方向找」纯函数层：
/// 1. 方向 → 子分类 → 公开源映射（按方向找 = 读公开源新文章，不是关键词网页搜索）；
/// 2. 文章级过滤（栏目名/站点简介/促销/导航 URL 拒收；真题只收真题文章页）；
/// 3. 正文清理（删开头导航/元信息/重复标题/Published 残留/图片说明，不误删首段）。
void main() {
  group('方向 → 公开源映射（catalog）', () {
    test('按题材 · 整个方向：6 个子分类全聚合；真题不会被自动搜索（无付费）', () {
      final sel = resolveDirectionSelection(direction: MaterialDirection.topic);
      expect(sel.subtopics, <String>[
        'sci_tech', 'business', 'health', 'culture', 'travel', 'language',
      ]);
      expect(sel.hasExam, isFalse, reason: '整个方向不自动发起官方搜索');
      expect(sel.feedSources.length, greaterThanOrEqualTo(15));
      final ids = sel.feedSources.map((s) => s.id).toSet();
      expect(ids, containsAll(<String>['npr_science', 'npr_tech', 'sd_top', 'phys_tech', 'ars', 'verge', 'wired', 'smith_travel', 'gutenberg_travel', 'gutenberg_language', 'npr_education']));
      // 源清单以本机实测可达为准：NASA 429 / Life Kit 超大不收
      expect(ids.any((id) => id.contains('nasa')), isFalse);
      expect(ids.any((id) => id.contains('lifekit')), isFalse);
      // 所有 feed 源都是 https
      for (final s in sel.feedSources) {
        if (s.fetcher == 'feed' || s.fetcher == 'arxiv') {
          expect(s.feedUrl, startsWith('https://'), reason: '${s.id} 必须 https');
        }
        expect(s.label.trim(), isNotEmpty);
      }
    });

    test('按题材 · 科学与技术：只聚合科技子分类的实测源（含 arXiv/Gutenberg 否）', () {
      final sel = resolveDirectionSelection(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['sci_tech'],
      );
      final ids = sel.feedSources.map((s) => s.id).toSet();
      expect(ids, containsAll(<String>['npr_science', 'npr_tech', 'sd_top', 'sd_computers', 'sd_earth', 'phys_tech', 'phys_space', 'phys_earth', 'ars', 'verge', 'wired']));
      expect(ids.contains('gutenberg_travel'), isFalse);
      expect(sel.subtopics, <String>['sci_tech']);
      expect(sel.hasExam, isFalse);
    });

    test('按形式 · 整个方向：feed 子分类聚合，真题子分类不自动查（省钱）', () {
      final sel = resolveDirectionSelection(direction: MaterialDirection.form);
      expect(sel.hasExam, isFalse);
      expect(sel.subtopics, containsAll(<String>['textbook', 'book', 'news', 'paper', 'fragment', 'other']));
      expect(sel.subtopics.contains('cet4'), isFalse);
      final ids = sel.feedSources.map((s) => s.id).toSet();
      expect(ids, containsAll(<String>['gutenberg_popular', 'gutenberg_textbook', 'arxiv_cl', 'arxiv_ai', 'npr_news']));
    });

    test('按形式 · 四级真题：只走真题搜索（examOnly），搜索词是四级词', () {
      final sel = resolveDirectionSelection(
        direction: MaterialDirection.form,
        selectedIds: const <String>['cet4'],
      );
      expect(sel.examOnly, isTrue);
      expect(sel.feedSources, isEmpty);
      expect(sel.hasExam, isTrue);
      expect(sel.examQueries, isNotEmpty);
      expect(sel.examQueries.any((q) => q.contains('CET-4')), isTrue);
      expect(sel.examQueries.any((q) => q.contains('CET-6')), isFalse);
    });

    test('按形式多选 [四级真题 + 外刊]：feed 与真题搜索并存（各自限额）', () {
      final sel = resolveDirectionSelection(
        direction: MaterialDirection.form,
        selectedIds: const <String>['cet4', 'news'],
      );
      expect(sel.examOnly, isFalse);
      expect(sel.hasExam, isTrue);
      expect(sel.subtopics, containsAll(<String>['cet4', 'news']));
      expect(sel.subtopicSources['cet4'], <String>[kDirectionExamSourceId]);
      expect(sel.subtopicSources['news'], contains('npr_news'));
      expect(sel.feedSources.length, greaterThan(10));
    });

    test('按场景：exam=真题搜索；travel/daily/productivity 各有专属源', () {
      final exam = resolveDirectionSelection(
        direction: MaterialDirection.scene,
        selectedIds: const <String>['exam'],
      );
      expect(exam.examOnly, isTrue);
      final travel = resolveDirectionSelection(
        direction: MaterialDirection.scene,
        selectedIds: const <String>['travel'],
      );
      expect(travel.feedSources.map((s) => s.id).toSet(),
          <String>{'smith_travel', 'gutenberg_travel'});
      final daily = resolveDirectionSelection(
        direction: MaterialDirection.scene,
        selectedIds: const <String>['daily'],
      );
      expect(daily.feedSources.map((s) => s.label).toSet(),
          <String>{'NPR', 'ScienceDaily'});
      final prod = resolveDirectionSelection(
        direction: MaterialDirection.scene,
        selectedIds: const <String>['productivity'],
      );
      expect(prod.feedSources.map((s) => s.id).toSet(), containsAll(<String>['npr_business', 'npr_economy', 'npr_tech', 'fastco', 'wired']));
    });

    test('页头副标题短版（不截断）+ 范围下方来源行（一行放得下）', () {
      final sel = resolveDirectionSelection(direction: MaterialDirection.topic);
      expect(directionSourceIntro(sel),
          '来自 ${directionSourceLabels(sel).length} 个公开源 · 按发布时间排序');
      expect(directionSourceIntro(sel).length, lessThanOrEqualTo(24));
      final line = directionSourceLine(sel);
      // 来源名按映射顺序（sci_tech 先 NPR → ScienceDaily → TechXplore/Phys.org）
      expect(line, '公开源：NPR、ScienceDaily、TechXplore 等');
      // 「N 个公开源」只出现一次（在页头副标题），来源行不重复数字/排序口径
      expect(line.contains('个'), isFalse);
      expect(line.contains('按发布时间排序'), isFalse);
      // 单子分类：Smithsonian + Project Gutenberg 两个（≤3 个不加「等」）
      final travel = resolveDirectionSelection(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['travel'],
      );
      expect(directionSourceLine(travel), '公开源：Smithsonian、Project Gutenberg');
      // 只有真题：说明它是官方搜索、只收真题文章页
      final exam = resolveDirectionSelection(
        direction: MaterialDirection.form,
        selectedIds: const <String>['exam'],
      );
      expect(directionSourceIntro(exam), '只收真题文章页 · 按发布时间排序');
      expect(directionSourceLine(exam), contains('官方搜索'));
    });

    test('未知/跨方向的子分类 id 被忽略（不炸、不拉无关源）', () {
      final sel = resolveDirectionSelection(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['cet4', 'no_such', 'business'],
      );
      expect(sel.subtopics, <String>['business']);
      expect(sel.feedSources.map((s) => s.id).toSet(),
          <String>{'npr_business', 'npr_politics', 'npr_economy', 'npr_news', 'fastco'});
    });
  });

  group('标题清洗（cleanDirectionTitle）', () {
    test('去实体/标签/多余空白/开头 #', () {
      expect(
        cleanDirectionTitle("Science has debunked the so-called &apos;curse of the drummer&apos;"),
        "Science has debunked the so-called 'curse of the drummer'",
      );
      expect(
        cleanDirectionTitle('  # Latest science news, discoveries and analysis  '),
        'Latest science news, discoveries and analysis',
      );
      expect(
        cleanDirectionTitle('<b>Real</b>   title   here'),
        'Real title here',
      );
    });

    test('去 arXiv id 后缀与分类前缀', () {
      expect(
        cleanDirectionTitle('Language Models Learn to Reason (arXiv:2612.24854v1)'),
        'Language Models Learn to Reason',
      );
      expect(
        cleanDirectionTitle('[cs.CL] Language Models Learn to Reason'),
        'Language Models Learn to Reason',
      );
    });

    test('只剥「确实像站点名/来源名」的尾段；正文里的 - 保留', () {
      expect(
        cleanDirectionTitle(
          'The Ten Best Books About Travel of 2026 - Smithsonian Magazine',
          sourceLabel: 'Smithsonian',
        ),
        'The Ten Best Books About Travel of 2026',
      );
      expect(
        cleanDirectionTitle('Why deep reading still matters | NPR',
            sourceLabel: 'NPR'),
        'Why deep reading still matters',
      );
      expect(
        cleanDirectionTitle('AI - what it means for learners'),
        'AI - what it means for learners',
        reason: '尾段不是站点名，不能把真标题拆没了',
      );
    });
  });

  group('文章级过滤（只收文章页，拒栏目/站点简介/促销/导航）', () {
    test('栏目名/站点名/简介（旧频道出 Nature News & Comment 的根因）全部拒收', () {
      for (final t in <String>[
        'Nature News & Comment',
        'NPR News',
        'ScienceDaily',
        'Smithsonian Magazine',
        'The Verge',
        'Latest science news, discoveries and analysis',
        '# Latest science news, discoveries and analysis',
        'Top Science News',
        'Home',
        'Science',
      ]) {
        expect(
          rejectDirectionCandidate(
            title: t,
            url: 'https://www.nature.com/news/some-real-article-slug-2026',
          ),
          isNotNull,
          reason: '「$t」是栏目/站点简介，不能当文章',
        );
      }
    });

    test('促销/优惠码/导购/订阅/招聘都拒（WIRED 前 15 条是优惠码）', () {
      final samples = <String>[
        'Ulta Promo Codes: Up to 20% Off in December 2026',
        'HBO Max Promo Code: 50% Off | December 2026',
        'Vimeo Promo Codes: 40% Off This December 2026',
        'Motorola Coupon Code for December 2026',
        "Best Wireless Earbuds I'd Buy Right Now (2026): Apple, Beats, Bose",
        'Gift Ideas for Friends (2026): Wellness Tech, Kitchen Essentials',
        '11 Peculiar Gifts Sure to Please the Weirdest Person You Know',
        'Sign up for our newsletter to get the best deals',
        'Save up to 50% on laptops this Black Friday',
      ];
      for (final t in samples) {
        expect(
          rejectDirectionTitle(t),
          isNotNull,
          reason: '「$t」是促销/导购，不该进阅读列表',
        );
      }
      // 正常标题不误杀
      expect(rejectDirectionTitle('The Ten Best Books About Travel of 2026'), isNull);
      expect(rejectDirectionTitle('Why We Read: The Case for Deep Reading'), isNull);
      expect(rejectDirectionTitle('A field guide to better notes'), isNull);
      expect(rejectDirectionTitle('How AI Is Rewiring the Way We Learn Languages'), isNull);
    });

    test('URL 只收文章页：首页/栏目根/标签/作者/搜索/订阅源都拒', () {
      const goodTitle = 'How AI Is Rewiring the Way We Learn Languages';
      final bad = <String>[
        'https://www.npr.org/',
        'https://www.npr.org/sections/science/',
        'https://www.npr.org/tags/12345',
        'https://www.npr.org/author/jane-doe',
        'https://www.npr.org/search?query=ai',
        'https://www.sciencedaily.com/rss/all.xml',
        'https://www.smithsonianmag.com/travel/',
        'https://www.arstechnica.com/category/tech/',
        'https://www.nasa.gov/feed/',
        'ftp://example.com/article/1234567890',
        'https://example.com/',
      ];
      for (final u in bad) {
        expect(
          rejectDirectionCandidate(title: goodTitle, url: u),
          isNotNull,
          reason: '「$u」不是文章页',
        );
      }
    });

    test('真实来源的文章 URL 与标题都通过（NPR/ScienceDaily/Phys.org/Ars/Verge/Wired/FastCo/Smithsonian/Gutenberg/arXiv）', () {
      final good = <(String, String, String)>[
        (
          'Science has debunked the so-called curse of the drummer',
          'https://www.npr.org/2026/12/15/nx-s1-6075936/science-has-debunked-the-so-called-curse-of-the-drummer',
          'news',
        ),
        (
          'A scorpion the size of a coffee table roamed Earth before trees existed',
          'https://www.sciencedaily.com/releases/2026/12/261214203434.htm',
          'news',
        ),
        (
          'Safeguarding journalism requires critical AI literacy',
          'https://techxplore.com/news/2026-12-safeguarding-journalism-requires-critical-ai.html',
          'news',
        ),
        (
          'Discover the Wonders of Norway',
          'https://www.smithsonianmag.com/travel/discover-the-wonders-of-norway-180989881/',
          'article',
        ),
        (
          'FDA approves unproven blood test for multiple cancers; experts wary',
          'https://arstechnica.com/health/2026/12/fda-approves-unproven-blood-test-for-multiple-cancers-experts-wary/',
          'news',
        ),
        (
          'Sky blue is the future of LG’s RGB LED TVs',
          'https://www.theverge.com/tech/1057184/lg-quad-color-announcement-ces-2027',
          'news',
        ),
        (
          'The forgotten story of how USB went from useless to universal',
          'https://www.fastcompany.com/91643374/usb-history',
          'news',
        ),
        (
          'The Time Machine',
          'https://www.gutenberg.org/ebooks/35',
          'book',
        ),
        (
          'Some Rude Prompts Beat Polite Ones After Retries in Multilingual Code Generation and Repair',
          'https://arxiv.org/abs/2612.24854v1',
          'paper',
        ),
      ];
      for (final (title, url, kind) in good) {
        expect(
          rejectDirectionCandidate(title: title, url: url, kind: kind),
          isNull,
          reason: '$title @ $url 是真实文章页，应通过',
        );
      }
    });

    test('非英文/公告/商品/无英文标题按规则拒收', () {
      expect(
        rejectDirectionCandidate(
          title: 'Tin tức khoa học mới nhất hôm nay',
          url: 'https://example.com/news/2026/12/abc123456789',
        ),
        isNotNull,
      );
      expect(
        rejectDirectionCandidate(
          title: 'Apply now for the 2027 scholarship program',
          url: 'https://example.com/news/2026/apply-scholarship',
        ),
        isNotNull,
      );
      expect(
        rejectDirectionCandidate(
          title: 'Add to cart: the best English grammar course',
          url: 'https://example.com/course/grammar-2026',
        ),
        isNotNull,
      );
      // allowCjk：中文真题标题可通过（标题层）
      expect(
        rejectDirectionTitle('2024年6月大学英语四级真题（第一套）', allowCjk: true),
        isNull,
      );
    });
  });

  group('真题候选（只收真题文章页；不拿栏目/商品页凑数）', () {
    test('真题信号标题 + 文章 URL 通过；并带真题级别识别', () {
      expect(
        rejectExamCandidate(
          title: 'CET-4 真题 2024 年 6 月阅读（附答案解析）',
          url: 'https://example.com/cet4/2024-06-reading',
          snippet: '大学英语四级真题阅读部分，含答案解析。',
        ),
        isNull,
      );
      expect(
        rejectExamCandidate(
          title: '2024年6月大学英语四级真题（第一套）',
          url: 'https://example.com/exam/2024-cet4-set1',
        ),
        isNull,
      );
      expect(hasExamSignal(title: 'CET-6 真题 2023 年 12 月阅读', url: 'https://x/cet6/reading'), isTrue);
      expect(hasExamSignal(title: 'Climate change and coastal cities', url: 'https://x/a'), isFalse);
    });

    test('无真题信号 / 栏目页 / 下载站 / 商品页都拒', () {
      expect(
        rejectExamCandidate(
          title: 'Climate change and coastal cities',
          url: 'https://example.com/news/2026/climate-cities',
        ),
        isNotNull,
        reason: '普通文章不是真题',
      );
      expect(
        rejectExamCandidate(
          title: '四六级真题_考试频道_教育网',
          url: 'https://exam.example.com/cet4/',
        ),
        isNotNull,
        reason: '栏目根不是真题文章页',
      );
      expect(
        rejectExamCandidate(
          title: '2024年6月大学英语四级真题免费下载',
          url: 'https://example.com/exam/cet4-2024',
          snippet: '百度云网盘资料打包下载',
        ),
        isNotNull,
        reason: '资料下载聚合页不是文章页',
      );
      expect(
        rejectExamCandidate(
          title: 'CET-4 真题 2024 年 6 月阅读 - 加入购物车',
          url: 'https://example.com/shop/cet4-2024',
        ),
        isNotNull,
      );
    });
  });

  group('catalog 数据完整性', () {
    test('每个 feed 源 id 唯一、都有 https URL 或 gutenberg/arxiv fetcher；映射里的 id 都存在', () {
      final ids = kDirectionSources.map((s) => s.id).toList();
      expect(ids.toSet().length, ids.length, reason: 'source id 不能重复');
      for (final s in kDirectionSources) {
        expect(s.label.trim(), isNotEmpty, reason: '${s.id} 缺展示名');
        if (s.fetcher == 'feed' || s.fetcher == 'arxiv') {
          expect(s.feedUrl, startsWith('https://'), reason: '${s.id} 必须 https');
        }
        if (s.fetcher == 'arxiv') {
          expect(s.query, isNotEmpty);
          expect(s.timeoutSeconds, greaterThanOrEqualTo(10), reason: 'arXiv API 偏慢 → 12s');
        }
        if (s.fetcher == 'gutenberg') {
          expect(s.query.isNotEmpty || s.popular, isTrue,
              reason: '${s.id} 要么给检索词，要么走热门书单');
        }
      }
      for (final e in kDirectionPlans.entries) {
        for (final id in e.value.sourceIds) {
          expect(directionSourceOf(id), isNotNull,
              reason: '${e.key} 引用了不存在的源 $id');
        }
      }
      for (final d in <MaterialDirection>[
        MaterialDirection.topic,
        MaterialDirection.form,
        MaterialDirection.scene,
      ]) {
        final subs = MaterialTaxonomy.of(d).subtopics.map((s) => s.id);
        for (final id in subs) {
          expect(kDirectionPlans.containsKey('${d.name}:$id'), isTrue,
              reason: '${d.name}:$id 缺抓取计划');
        }
      }
    });
  });
}
