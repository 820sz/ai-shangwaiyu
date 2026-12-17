import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/input/need_search_screen.dart';
import 'package:readflow/services/material_library.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/services/material_prefs.dart';
import 'package:readflow/widgets/material_result_list.dart';

/// 2026-11-07 用户真机反馈：覆盖率 0% 的卡片还显示「为什么推:难度 0%」。
/// 这里钉住「为什么推」的阈值：没有真实分析 / 覆盖率过低 → 不显示理由。
void main() {
  MaterialResultItem item({double? coverage}) => MaterialResultItem(
        title: 'CET-4 真题 2024 阅读',
        url: 'https://example.com/cet4/2024',
        sourceLabel: 'DeepSeek 搜索',
        kind: 'exam',
        seq: 0,
        analysis: coverage == null
            ? null
            : MaterialAnalysis(
                wordCount: 1000,
                uniqueWords: 400,
                newTypes: 50,
                estMinutes: 6,
                coverage: coverage,
                knownTokenRatio: coverage,
                newWordDensity: 5,
                cefr: 'B1',
                topNewWords: const <String>[],
              ),
      );

  group('needSearchReasonFor — 理由阈值', () {
    test('没有 analysis（没抓正文）→ 不显示理由', () {
      expect(
        needSearchReasonFor(
          item: item(),
          need: const MaterialNeed(),
          goals: const <String>[],
        ),
        isNull,
      );
    });

    test('覆盖率 0% / 5% / 9% → 不显示理由（低于阈值 10%）', () {
      for (final coverage in <double>[0.0, 0.05, 0.09]) {
        expect(
          needSearchReasonFor(
            item: item(coverage: coverage),
            need: const MaterialNeed(band: MaterialBand.i10),
            goals: const <String>['四六级'],
          ),
          isNull,
          reason: '覆盖率 $coverage 低于阈值时不该显示「为什么推」',
        );
      }
    });

    test('覆盖率 ≥ 10% → 一句人话：有难度档说「刚好在你选的难度上」+ 目标', () {
      final reason = needSearchReasonFor(
        item: item(coverage: 0.96),
        need: const MaterialNeed(band: MaterialBand.i10),
        goals: const <String>['四六级'],
      );
      expect(reason, '刚好在你选的难度上 · 四六级');
      // v2.41：不再有「为什么推:」标签、数字、i+1、引号堆叠
      expect(reason, isNot(contains('为什么推')));
      expect(reason, isNot(contains('%')));
      expect(reason, isNot(contains('i+1')));
      expect(reason, isNot(contains('难度 96')));
    });

    test('不限难度档：按你的水平挑的 · 目标；没有目标就只说前一句', () {
      expect(
        needSearchReasonFor(
          item: item(coverage: 0.9),
          need: const MaterialNeed(),
          goals: const <String>['兴趣阅读', '四六级'],
        ),
        '按你的水平挑的 · 兴趣阅读',
      );
      expect(
        needSearchReasonFor(
          item: item(coverage: 0.9),
          need: const MaterialNeed(),
          goals: const <String>[],
        ),
        '按你的水平挑的',
      );
      expect(
        needSearchReasonFor(
          item: item(coverage: 0.9),
          need: const MaterialNeed(band: MaterialBand.i10),
          goals: const <String>[],
        ),
        '刚好在你选的难度上',
      );
    });

    test('阈值常量 = 0.10（与注释口径一致）', () {
      expect(needSearchMinReasonCoverage, 0.10);
      // 恰好等于阈值时应显示（条件用的是 <）
      expect(
        needSearchReasonFor(
          item: item(coverage: needSearchMinReasonCoverage),
          need: const MaterialNeed(),
          goals: const <String>[],
        ),
        isNotNull,
      );
    });
  });
}
