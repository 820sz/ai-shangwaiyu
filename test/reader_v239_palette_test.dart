// 阅读器 v2.39 · 两套皮肤的调色板 / 字阶 / 持久化（纯函数 + Hive 单测）。
//
// 「两套皮肤都要可读」是验收线：正文/译文/强调/选中态逐项过 WCAG AA
// （正文 ≥7、译文 ≥4.5、强调 ≥4.5；选中态上的强调 ≥4.0）。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/services/reader_settings.dart';
import 'package:readflow/widgets/reader_paper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v2.39 字阶（默认正文 17 / 标题 26 / 首段 20 / 译文 13.5）', () {
    test('默认档：17 号正文', () {
      final t = ReaderType.fromSettings();
      expect(t.body, 17);
      expect(t.lineHeight, 1.8);
      expect(t.title, closeTo(26, 0.01));
      expect(t.lead, closeTo(20, 0.01));
      expect(t.translation, closeTo(13.5, 0.01));
      expect(t.kicker, closeTo(11, 0.01));
      expect(t.signature, closeTo(12, 0.01));
    });

    test('五档号数：17 / 18.5 / 20 / 21.5 / 23', () {
      expect(ReaderSettings.cFontSizes, [17, 18.5, 20, 21.5, 23]);
      expect(ReaderSettings.cLineHeights, [1.6, 1.8, 2.0]);
    });
  });

  group('A 全玻璃皮肤：强调色 = 全局靛青（不再有第二套砖红）', () {
    for (final dark in <bool>[false, true]) {
      final s = dark ? V4Skin.jellyDark : V4Skin.jellyLight;
      test('${dark ? '深色' : '浅色'}：正文/译文/强调/选中态都达标', () {
        final p = glassPalette(s);
        expect(p.accent, s.accent, reason: 'A 皮肤的强调色必须是全局强调色');
        expect(p.onAccent, s.onAccent);
        expect(p.dark, dark);
        // 正文在玻璃纸卡上（卡底色 ≈ s.surface 叠在 pageBg 上，取更严的 pageBg 也算）
        expect(contrastRatio(p.ink, s.surface), greaterThan(7));
        expect(contrastRatio(p.inkSoft, s.surface), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(p.accent, s.surface), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(p.accent, p.transBg), greaterThanOrEqualTo(4.0));
        expect(contrastRatio(p.accent, p.selectedBg), greaterThanOrEqualTo(4.0));
        expect(contrastRatio(p.inkFaint, s.surface), greaterThan(2.5));
        expect(contrastRatio(p.onInk, p.ink), greaterThanOrEqualTo(7));
      });
    }
  });

  group('B 纸面皮肤：三张纸都达标（纸白 / 米黄 / 墨夜）', () {
    for (final paper in ReaderPaper.values) {
      final s = paper == ReaderPaper.night
          ? V4Skin.jellyDark
          : V4Skin.jellyLight;
      test('${paper.label}：正文 / 译文 / 强调 / 选中态都达标', () {
        final p = paperPalette(paper, s);
        expect(p.page, paperSurfaceOf(paper));
        expect(p.accent, s.accent, reason: 'B 也用全局强调色，不引入第二套强调色');
        expect(p.dark, paper == ReaderPaper.night);
        expect(contrastRatio(p.ink, p.page), greaterThan(7),
            reason: '${paper.label} 正文字色在纸底上太浅');
        expect(contrastRatio(p.inkSoft, p.page), greaterThanOrEqualTo(4.5),
            reason: '${paper.label} 译文色对比度不足');
        expect(contrastRatio(p.accent, p.page), greaterThanOrEqualTo(4.5),
            reason: '${paper.label} 强调色在纸底上对比度不足');
        expect(contrastRatio(p.accent, p.transBg), greaterThanOrEqualTo(4.0));
        expect(contrastRatio(p.accent, p.selectedBg), greaterThanOrEqualTo(4.0));
        expect(contrastRatio(p.inkFaint, p.page), greaterThan(2.5));
        expect(contrastRatio(p.onInk, p.ink), greaterThanOrEqualTo(7));
      });
    }

    test('三张纸的底色：纸白 #F4F4F1 / 米黄 #F4EFE3 / 墨夜 #16181C', () {
      expect(paperSurfaceOf(ReaderPaper.white), const Color(0xFFF4F4F1));
      expect(paperSurfaceOf(ReaderPaper.beige), const Color(0xFFF4EFE3));
      expect(paperSurfaceOf(ReaderPaper.night), const Color(0xFF16181C));
    });

    test('readerPaletteFor：A 跟主题明暗；B 跟所选纸张', () {
      final light = V4Skin.jellyLight;
      final dark = V4Skin.jellyDark;
      expect(readerPaletteFor(ReaderSkin.glass, ReaderPaper.beige, dark).page,
          dark.pageBg);
      expect(readerPaletteFor(ReaderSkin.paper, ReaderPaper.beige, dark).page,
          paperSurfaceOf(ReaderPaper.beige));
      expect(readerPaletteFor(ReaderSkin.paper, ReaderPaper.night, light).dark,
          isTrue);
    });
  });

  group('皮肤 / 纸张 / 字号持久化（settings Hive box）', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('rf_reader_v239_palette');
      Hive.init(tmp.path);
      await Hive.openBox(AppConstants.hiveBoxSettings);
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('默认皮肤 = A 全玻璃；默认纸 = 纸白', () {
      expect(ReaderSettings.skin(), ReaderSkin.glass);
      expect(ReaderSettings.paper(), ReaderPaper.white);
    });

    test('切到 B 纸面 + 米黄能读回来', () async {
      await ReaderSettings.setSkin(ReaderSkin.paper);
      await ReaderSettings.setPaper(ReaderPaper.beige);
      expect(ReaderSettings.skin(), ReaderSkin.paper);
      expect(ReaderSettings.paper(), ReaderPaper.beige);
      expect(
        Hive.box(AppConstants.hiveBoxSettings).get(ReaderSettings.keyReaderSkin),
        'paper',
      );
    });

    test('Hive 里是脏数据 → 回默认，不炸', () async {
      final box = Hive.box(AppConstants.hiveBoxSettings);
      await box.put(ReaderSettings.keyReaderSkin, '不存在的皮肤');
      expect(ReaderSettings.skin(), ReaderSkin.glass);
      await box.put(ReaderSettings.keyReaderSkin, 99);
      expect(ReaderSettings.skin(), ReaderSkin.glass);
      await box.put(ReaderSettings.keyReaderSkin, 1);
      expect(ReaderSettings.skin(), ReaderSkin.paper);
    });
  });
}
