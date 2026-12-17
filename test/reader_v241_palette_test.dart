// v2.41 · 纸面皮肤不能跟 App 主题串色（真机图4：浅色 App + 墨夜纸 = 深字叠深底）。
//
// 8 组合：A 全玻璃 / B 纸白 / B 米黄 / B 墨夜 × App 浅 / 深。纸面的字色只由纸的
// 明暗决定；SWITCH 主题只影响 A。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/services/reader_settings.dart';
import 'package:readflow/widgets/reader_paper.dart';

void _expectReadable(ReaderPalette p, String label) {
  expect(contrastRatio(p.ink, p.page), greaterThan(7),
      reason: '$label 正文对比度');
  expect(contrastRatio(p.inkSoft, p.page), greaterThanOrEqualTo(4.5),
      reason: '$label 译文/次要文字对比度');
  expect(contrastRatio(p.accent, p.page), greaterThanOrEqualTo(4.5),
      reason: '$label 强调色对比度');
  expect(contrastRatio(p.accent, p.transBg), greaterThanOrEqualTo(4.0),
      reason: '$label 译文底上的强调色');
  expect(contrastRatio(p.accent, p.selectedBg), greaterThanOrEqualTo(4.0),
      reason: '$label 选中底上的强调色');
  expect(contrastRatio(p.inkFaint, p.page), greaterThan(2.5),
      reason: '$label 极淡辅助文字');
  expect(contrastRatio(p.onInk, p.ink), greaterThanOrEqualTo(7),
      reason: '$label 反色文字');
}

void main() {
  final Map<String, V4Skin> themes = <String, V4Skin>{
    '浅色主题': V4Skin.jellyLight,
    '深色主题': V4Skin.jellyDark,
  };

  group('全玻璃 A：跟随 App 主题，2 种都过', () {
    for (final entry in themes.entries) {
      test(entry.key, () {
        final p = glassPalette(entry.value);
        _expectReadable(p, 'A 全玻璃 · ${entry.key}');
      });
    }
  });

  group('纸面 B：纸白/米黄/墨夜在任意 App 主题下都过（图4 回归）', () {
    for (final paper in ReaderPaper.values) {
      for (final entry in themes.entries) {
        test('${paper.label} · ${entry.key}', () {
          final p = paperPalette(paper, entry.value);
          expect(p.page, paperSurfaceOf(paper));
          expect(p.dark, paper == ReaderPaper.night);
          _expectReadable(p, 'B ${paper.label} · ${entry.key}');
        });
      }
    }
  });

  test('同一张纸在浅/深 App 主题下取同一套纸面 token（不与 App 串色）', () {
    for (final paper in ReaderPaper.values) {
      final lightApp = paperPalette(paper, V4Skin.jellyLight);
      final darkApp = paperPalette(paper, V4Skin.jellyDark);
      expect(lightApp.ink, darkApp.ink, reason: '${paper.label}.ink');
      expect(lightApp.inkSoft, darkApp.inkSoft, reason: '${paper.label}.inkSoft');
      expect(lightApp.accent, darkApp.accent, reason: '${paper.label}.accent');
      expect(lightApp.page, darkApp.page, reason: '${paper.label}.page');
      expect(lightApp.onAccent, darkApp.onAccent,
          reason: '${paper.label}.onAccent');
    }
  });

  test('图4 具体组合：浅色 App + 墨夜纸 → 浅字（不是深字）', () {
    final p = paperPalette(ReaderPaper.night, V4Skin.jellyLight);
    expect(p.dark, isTrue);
    expect(p.ink.computeLuminance(), greaterThan(p.page.computeLuminance()));
    expect(contrastRatio(p.ink, p.page), greaterThan(7));
  });

  test('反例：深色 App + 纸白 → 深字（不是浅字）', () {
    final p = paperPalette(ReaderPaper.white, V4Skin.jellyDark);
    expect(p.dark, isFalse);
    expect(p.ink.computeLuminance(), lessThan(p.page.computeLuminance()));
    expect(contrastRatio(p.ink, p.page), greaterThan(7));
  });
}
