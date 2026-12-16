import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_taxonomy.dart';

/// v2.40「按方向找」选池纯函数：去重（URL 归一 + 跨源同题）、时间排序（无日期
/// 排最后、稳定）、来源均衡（每源/每来源名封顶）、整方向每子分类保底、真题限额。
void main() {
  DateTime day(int daysAgo) =>
      DateTime(2026, 12, 16, 12).subtract(Duration(days: daysAgo));

  DirectionArticle art(
    String sourceId,
    String title, {
    DateTime? at,
    String? url,
  }) {
    final s = directionSourceOf(sourceId)!;
    return DirectionArticle(
      title: title,
      url: url ?? 'https://example.com/$sourceId/${title.hashCode.abs()}-long-slug',
      sourceLabel: s.label,
      sourceId: sourceId,
      kind: s.kind,
      publishedAt: at,
    );
  }
  group('去重与排序（纯函数）', () {
    test('URL 归一（utm/大小写/尾斜杠）+ 标题归一（跨源同题只留先出现的）', () {
      final list = <DirectionArticle>[
        art('npr_science', 'Why deep reading still matters', at: day(2),
            url: 'https://example.com/a?utm_source=x'),
        art('smith_science', 'Why deep reading still matters', at: day(1),
            url: 'https://example.com/other'),
        art('npr_science', 'Different title same URL', at: day(0),
            url: 'https://example.com/a'),
        art('ars', 'Another real article title here', at: day(3)),
      ];
      final out = dedupeDirectionArticles(list);
      expect(out, hasLength(2));
      expect(out.first.title, 'Why deep reading still matters');
      expect(out[1].title, 'Another real article title here');
    });

    test('发布时间新→旧；无日期排最后；同时间保持输入顺序（稳定）', () {
      final list = <DirectionArticle>[
        art('npr_science', 'No date one'),
        art('npr_science', 'Oldest dated article', at: day(5)),
        art('npr_science', 'Newest dated article', at: day(0)),
        art('npr_science', 'Same day first', at: day(2)),
        art('npr_science', 'Same day second', at: day(2)),
        art('npr_science', 'No date two'),
      ];
      final out = sortDirectionArticlesByTime(list);
      expect(
        out.map((a) => a.title).toList(),
        <String>[
          'Newest dated article',
          'Same day first',
          'Same day second',
          'Oldest dated article',
          'No date one',
          'No date two',
        ],
      );
    });
  });

  group('选池：来源均衡 + 子分类保底 + 真题限额（selectDirectionArticles）', () {
    test('单子分类（科学与技术）：每源/每来源名封顶、按时间排、最多 24 篇', () {
      final sel = resolveDirectionSelection(
        direction: MaterialDirection.topic,
        selectedIds: const <String>['sci_tech'],
      );
      final all = <DirectionArticle>[];
      var dayCounter = 0;
      for (final s in sel.feedSources) {
        // 每个源 4 条，时间都新（用来撞每源/每来源名配额）
        for (var i = 0; i < 4; i++) {
          all.add(art(s.id, '${s.label} story number $i from ${s.id}',
              at: day(dayCounter++ % 5)));
        }
      }
      final picked = selectDirectionArticles(all: all, selection: sel);
      expect(picked, hasLength(24));
      final bySource = <String, int>{};
      final byLabel = <String, int>{};
      for (final a in picked) {
        bySource[a.sourceId] = (bySource[a.sourceId] ?? 0) + 1;
        byLabel[a.sourceLabel] = (byLabel[a.sourceLabel] ?? 0) + 1;
      }
      expect(bySource.values.every((c) => c <= 3), isTrue,
          reason: '单子分类每源最多 ceil(24/11)=3：$bySource');
      expect(byLabel.values.every((c) => c <= 4), isTrue,
          reason: '每来源名最多 ceil(24/7)=4（NPR 多 feed 不刷屏）：$byLabel');
      // 结果按发布时间新→旧
      for (var i = 1; i < picked.length; i++) {
        final prev = picked[i - 1].publishedAt!;
        final cur = picked[i].publishedAt!;
        expect(prev.isBefore(cur), isFalse);
      }
      expect(byLabel.length, greaterThanOrEqualTo(5), reason: '来源要多样');
    });

    test('整个方向：每子分类先保底（偏旧的文章也进池），再按时间排满 24', () {
      final sel = resolveDirectionSelection(direction: MaterialDirection.topic);
      final all = <DirectionArticle>[];
      // 每个源 1 条；各子分类的日期刻意错开：sci_tech 最新、旅行/语言最旧
      final oldBySubtopic = <String, int>{
        'sci_tech': 0,
        'business': 2,
        'health': 4,
        'culture': 6,
        'travel': 10,
        'language': 12,
      };
      for (final s in sel.feedSources) {
        final sub = sel.subtopics.firstWhere(
          (sub) => (sel.subtopicSources[sub] ?? const <String>[]).contains(s.id),
        );
        final d = oldBySubtopic[sub] ?? 8;
        all.add(art(s.id, '${s.label} ${s.id} story for $sub', at: day(d)));
      }
      final picked = selectDirectionArticles(all: all, selection: sel);
      expect(picked.length, lessThanOrEqualTo(24));
      // 每个子分类至少保底 1 条进池（含最旧的旅行/语言）
      for (final sub in sel.subtopics) {
        final ids = sel.subtopicSources[sub] ?? const <String>[];
        expect(
          picked.any((a) => ids.contains(a.sourceId)),
          isTrue,
          reason: '子分类 $sub 必须保底进池（防止被最新子分类刷屏）',
        );
      }
      // 最终仍按时间新→旧；最旧的旅行/语言排在后面
      for (var i = 1; i < picked.length; i++) {
        final prev = picked[i - 1].publishedAt;
        final cur = picked[i].publishedAt;
        if (prev == null || cur == null) continue;
        expect(prev.isBefore(cur), isFalse);
      }
      final last = picked.last;
      expect(last.publishedAt, day(12));
      // 来源名封顶 3（整个方向 11 个来源名 → ceil(24/11)=3）
      final byLabel = <String, int>{};
      for (final a in picked) {
        byLabel[a.sourceLabel] = (byLabel[a.sourceLabel] ?? 0) + 1;
      }
      expect(byLabel.values.every((c) => c <= 3), isTrue, reason: '$byLabel');
      expect(picked.map((a) => a.sourceLabel).toSet().length,
          greaterThanOrEqualTo(6));
    });

    test('真题单独限额（最多 8 条）且不占 feed 源配额；无真题信号的已被映射层丢弃', () {
      final sel = resolveDirectionSelection(
        direction: MaterialDirection.form,
        selectedIds: const <String>['cet4'],
      );
      final all = <DirectionArticle>[
        for (var i = 0; i < 12; i++)
          DirectionArticle(
            title: 'CET-4 真题 2024 年 6 月阅读 第 ${i + 1} 套',
            url: 'https://example.com/cet4/2024-set-${i + 1}',
            sourceLabel: '教育考试',
            sourceId: kDirectionExamSourceId,
            kind: 'exam',
            publishedAt: day(i),
            isExam: true,
          ),
      ];
      final picked = selectDirectionArticles(all: all, selection: sel);
      expect(picked, hasLength(8), reason: '真题每批最多 8 条');
      expect(picked.every((a) => a.isExam), isTrue);
    });

    test('多选 [四级真题 + 外刊]：feed 与真题各自限额并存', () {
      final sel = resolveDirectionSelection(
        direction: MaterialDirection.form,
        selectedIds: const <String>['cet4', 'news'],
      );
      final all = <DirectionArticle>[
        for (var i = 0; i < 6; i++)
          DirectionArticle(
            title: 'CET-4 真题 2024 年 6 月阅读 第 ${i + 1} 套',
            url: 'https://example.com/cet4/2024-set-${i + 1}',
            sourceLabel: '教育考试',
            sourceId: kDirectionExamSourceId,
            kind: 'exam',
            publishedAt: day(i),
            isExam: true,
          ),
        for (final s in sel.feedSources.where((s) => <String>{
              'npr_news',
              'sd_top',
              'phys_tech',
              'smith_science',
              'ars',
              'verge',
              'wired',
              'fastco',
            }.contains(s.id)))
          for (var i = 0; i < 2; i++)
            art(s.id, '${s.label} news story $i for the multi select test',
                at: day(i + 1)),
      ];
      final picked = selectDirectionArticles(all: all, selection: sel);
      expect(picked.where((a) => a.isExam).length, 6);
      expect(picked.where((a) => !a.isExam).length, greaterThanOrEqualTo(6),
          reason: '8 个不同来源名各保底进池（每源上限 1 / 每来源名上限 3）');
      expect(picked.length, lessThanOrEqualTo(24));
    });
  });
}
