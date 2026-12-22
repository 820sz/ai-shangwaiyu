import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/screens/output/widgets/paper_kit.dart';

/// 深色模式(v2.2)的回归测试。
///
/// 主题这种"看一眼就知道对不对"的东西,**恰恰最难自动化** —— 但它是可以测的:
/// 1. 亮度关系(页面 < 卡片 < 输入框)是设计约定,可以断言;
/// 2. WCAG 对比度是可以算的(正文 4.5:1),深色最容易在这里翻车
///    (配色好看但看不清);
/// 3. 散落在 40 多个界面文件里的**浅色专用硬编码颜色**(`Colors.grey[800]`
///    这种)不会因为改了主题就自动适配 —— 它们必须被清扫干净,
///    否则深色模式下会冒出亮块和看不清的黑字。下面第 3 组就是这道闸门。
void main() {
  double contrast(Color a, Color b) {
    final l1 = a.computeLuminance();
    final l2 = b.computeLuminance();
    final hi = l1 > l2 ? l1 : l2;
    final lo = l1 > l2 ? l2 : l1;
    return (hi + 0.05) / (lo + 0.05);
  }

  group('主题色板', () {
    test('明暗两套主题各自报告正确的 brightness', () {
      expect(AppTheme.lightTheme.brightness, Brightness.light);
      expect(AppTheme.darkTheme.brightness, Brightness.dark);
      expect(AppTheme.lightTheme.colorScheme.brightness, Brightness.light);
      expect(AppTheme.darkTheme.colorScheme.brightness, Brightness.dark);
    });

    test('深色:页面/卡片/输入框三层亮度递增(层次靠亮度,不靠阴影)', () {
      final t = AppTheme.darkTheme;
      final scaffold = t.scaffoldBackgroundColor.computeLuminance();
      final card = t.cardTheme.color!.computeLuminance();
      final fill = t.inputDecorationTheme.fillColor!.computeLuminance();
      expect(scaffold, lessThan(0.05), reason: '深色页面底不能是浅色');
      expect(card, greaterThan(scaffold), reason: '卡片要在页面之上"浮起"');
      expect(fill, greaterThan(scaffold), reason: '输入框填充要与页面有色差');
      // 纯黑底会放大白色光晕:深色底不许用纯黑
      expect(t.scaffoldBackgroundColor, isNot(const Color(0xFF000000)));
    });

    test('浅色:页面/卡片都在亮端,输入框靠描边区分层级', () {
      final t = AppTheme.lightTheme;
      expect(t.scaffoldBackgroundColor.computeLuminance(), greaterThan(0.7));
      expect(t.cardTheme.color!.computeLuminance(), greaterThan(0.7));
      // 浅色下输入框填充与页面同色(原有设计,靠描边区分),所以这里只要求
      // "不比页面更亮" —— 深色下必须更亮,浅色下不能更亮,两边都不能反
      expect(
        t.inputDecorationTheme.fillColor!.computeLuminance(),
        lessThanOrEqualTo(t.scaffoldBackgroundColor.computeLuminance()),
      );
      expect(t.inputDecorationTheme.enabledBorder, isNotNull);
    });

    test('两套主题的正文对比度都达到 WCAG AA(4.5:1)', () {
      for (final entry in {
        'light': AppTheme.lightTheme,
        'dark': AppTheme.darkTheme,
      }.entries) {
        final cs = entry.value.colorScheme;
        final bg = entry.value.scaffoldBackgroundColor;
        final card = entry.value.cardTheme.color!;
        expect(
          contrast(cs.onSurface, bg),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key}:正文/页面底',
        );
        expect(
          contrast(cs.onSurface, card),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key}:正文/卡片',
        );
        expect(
          contrast(cs.onSurfaceVariant, card),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key}:次要文字/卡片',
        );
        expect(
          contrast(cs.onPrimary, cs.primary),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key}:实心按钮文字/按钮底',
        );
      }
    });

    test('深色主色必须是亮色(浅色的近黑主色在深底上等于隐形)', () {
      final dark = AppTheme.darkTheme.colorScheme;
      expect(dark.primary.computeLuminance(), greaterThan(0.2));
      // 深色模式的实心按钮 = 亮底深字(M3 规则),不能是亮底白字
      expect(
        dark.onPrimary.computeLuminance(),
        lessThan(dark.primary.computeLuminance()),
      );
      final light = AppTheme.lightTheme.colorScheme;
      expect(
        light.onPrimary.computeLuminance(),
        greaterThan(light.primary.computeLuminance()),
      );
    });

    // ── 浅色模式看不清(v2.4 用户反馈"很多地方都看不清")────────────────
    // 用户在真机上看到:识图保存弹窗里的目录/词性标签"完全是泛白的"。
    // 根因是浅色下把次要文字压在带色阶的容器色上 —— 数值一算就现形:
    // onSurfaceVariant(#6C757D) 压 surfaceContainerHighest 只有 ~3.7:1,
    // 小字号下就是"看不清"。这组断言把**实际会用到的每一对**都量一遍。
    test('浅色:次要文字在容器色上必须达到 4.5:1(修"泛白看不清")', () {
      final t = AppTheme.lightTheme;
      final cs = t.colorScheme;
      final pairs = <String, List<Color>>{
        '次要文字/卡片': [cs.onSurfaceVariant, t.cardTheme.color!],
        '次要文字/页面': [cs.onSurfaceVariant, t.scaffoldBackgroundColor],
        // 复选/筛选 chip 的未选中底(材料中心、学习偏好、保存弹窗都在用)
        '次要文字/浅色容器': [cs.onSurfaceVariant, cs.surfaceContainerHighest],
        '次要文字/输入框底': [
          cs.onSurfaceVariant,
          t.inputDecorationTheme.fillColor!,
        ],
        '正文/浅色容器': [cs.onSurface, cs.surfaceContainerHighest],
        '实心按钮文字/主色': [cs.onPrimary, cs.primary],
      };
      final failures = <String>[];
      pairs.forEach((label, colors) {
        final ratio = contrast(colors[0], colors[1]);
        if (ratio < 4.5) failures.add('$label = ${ratio.toStringAsFixed(2)}:1');
      });
      expect(failures, isEmpty,
          reason: '浅色下这些组合低于 WCAG AA 4.5:1,真机上就是"看不清":\\n'
              '${failures.join('\\n')}');
    });

    // ── chip 文字对比(v2.6:用户实测"快捷回复/文件名看不清")──────────
    // M3 默认给未选中 chip 的 label 用 onSurfaceVariant 混色,浅色下糊在底上。
    // 现在主题层钉死 labelStyle=onSurface、side=outline,这组守住它。
    test('chip 标签文字对 chip 底 ≥4.5:1,描边 ≥3:1(明暗都要)', () {
      final failures = <String>[];
      for (final entry in {
        'light': AppTheme.lightTheme,
        'dark': AppTheme.darkTheme,
      }.entries) {
        final t = entry.value;
        final chip = t.chipTheme;
        final bg = chip.backgroundColor!;
        final label = chip.labelStyle!.color!;
        final r1 = contrast(label, bg);
        if (r1 < 4.5) {
          failures.add('${entry.key}:chip 文字/底 = ${r1.toStringAsFixed(2)}:1');
        }
        final r2 = contrast(chip.side!.color, bg);
        if (r2 < 3.0) {
          failures.add('${entry.key}:chip 描边/底 = ${r2.toStringAsFixed(2)}:1');
        }
      }
      expect(failures, isEmpty, reason: 'chip 是快捷回复/筛选/历史分类的主要控件:\n${failures.join('\n')}');
    });

    test('浅色:描边/分隔线对底色的对比 ≥3:1(WCAG 非文字元素标准)', () {      final t = AppTheme.lightTheme;
      final cs = t.colorScheme;
      final fill = t.inputDecorationTheme.fillColor!;
      final card = t.cardTheme.color!;
      final cases = <String, List<Color>>{
        'outline/卡片': [cs.outline, card],
        'outlineVariant/卡片': [cs.outlineVariant, card],
        '输入框描边/填充底': [
          t.inputDecorationTheme.enabledBorder!.borderSide.color,
          fill,
        ],
        'chip 描边/卡片': [
          t.chipTheme.side!.color,
          card,
        ],
      };
      final failures = <String>[];
      cases.forEach((label, colors) {
        final ratio = contrast(colors[0], colors[1]);
        if (ratio < 3.0) failures.add('$label = ${ratio.toStringAsFixed(2)}:1');
      });
      expect(failures, isEmpty,
          reason: '浅色下描边太淡会看不出边界(卡片/输入框/标签都会"泛白"):\\n'
              '${failures.join('\\n')}');
    });

    // ── 语义色(v2.5,U2)──────────────────────────────────────────
    // 写译批改的分数、材料源可用性、任务状态都用这三个色。以前直接用
    // `Colors.green/orange/red` —— 在白底上只有 2.5~3.1:1,真机上就是"看不清"。
    // 语义色必须**随明暗切换**(同一档不可能两头都对),这组把两档都量一遍。
    test('语义色:浅色档对白卡片、深色档对深卡片都达到 4.5:1', () {
      final lightCard = AppTheme.lightTheme.cardTheme.color!;
      final darkCard = AppTheme.darkTheme.cardTheme.color!;
      final cases = <String, List<Color>>{
        'success(浅)': [AppTheme.lightSuccess, lightCard],
        'warning(浅)': [AppTheme.lightWarning, lightCard],
        'danger(浅)': [AppTheme.lightDanger, lightCard],
        'success(深)': [AppTheme.darkSuccess, darkCard],
        'warning(深)': [AppTheme.darkWarning, darkCard],
        'danger(深)': [AppTheme.darkDanger, darkCard],
      };
      final failures = <String>[];
      cases.forEach((label, colors) {
        final ratio = contrast(colors[0], colors[1]);
        if (ratio < 4.5) failures.add('$label = ${ratio.toStringAsFixed(2)}:1');
      });
      expect(failures, isEmpty,
          reason: '语义色在真机上会变成看不清的字(且深浅两档都要达标):\\n'
              '${failures.join('\\n')}');
    });
  });

  // ── 全 App 取色入口(v2.5,U3 收敛)──────────────────────────────
  // 掌握度色与词条类型色以前在 5 个文件里各写一份 Colors.orange/blue/green;
  // 现在只允许走这两个入口。这里守住"同一个语义在明暗两套主题下都取到语义色"。
  group('语义取色入口', () {
    Future<Map<String, Color>> capture(
      WidgetTester tester, {
      required bool dark,
    }) async {
      final result = <String, Color>{};
      await tester.pumpWidget(
        // 直接用 Theme 而不是 MaterialApp:MaterialApp 会套一层 AnimatedTheme
        // 做 200ms 明暗过渡,而 brightness 在插值时取的是"过半才切",
        // 第一帧读到的可能还是旧亮度 —— 这里要的是确定的主题数据
        Theme(
          data: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          child: Builder(
            builder: (ctx) {
              result['mastery0'] = AppTheme.masteryColor(ctx, 0);
              result['mastery1'] = AppTheme.masteryColor(ctx, 1);
              result['mastery2'] = AppTheme.masteryColor(ctx, 2);
              result['word'] = AppTheme.wordTypeColor(ctx, 'word');
              result['phrase'] = AppTheme.wordTypeColor(ctx, 'phrase');
              result['sentence'] = AppTheme.wordTypeColor(ctx, 'sentence');
              result['success'] = AppTheme.successColor(ctx);
              result['warning'] = AppTheme.warningColor(ctx);
              result['danger'] = AppTheme.dangerColor(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return result;
    }

    testWidgets('掌握度:新词=琥珀 / 学习中=主色 / 已掌握=成功', (tester) async {
      final light = await capture(tester, dark: false);
      expect(light['mastery0'], AppTheme.lightWarning);
      expect(light['mastery2'], AppTheme.lightSuccess);
      expect(light['mastery0'], isNot(light['mastery2']),
          reason: '新词与已掌握必须能一眼区分');
      final dark = await capture(tester, dark: true);
      expect(dark['mastery0'], AppTheme.darkWarning);
      expect(dark['mastery2'], AppTheme.darkSuccess);
    });

    testWidgets('词条类型:单词/短语/句子三种颜色互不相同,且随明暗切换', (tester) async {
      final light = await capture(tester, dark: false);
      expect(light['word'], isNot(light['phrase']));
      expect(light['phrase'], isNot(light['sentence']));
      final dark = await capture(tester, dark: true);
      expect(dark['phrase'], AppTheme.darkWarning);
      expect(dark['phrase'], isNot(light['phrase']),
          reason: '深色下必须换成深色档,否则对比度不够');
    });

    testWidgets('语义色在深色主题下取的是深色档(不是浅色档)', (tester) async {
      final dark = await capture(tester, dark: true);
      expect(dark['success'], AppTheme.darkSuccess);
      expect(dark['warning'], AppTheme.darkWarning);
      expect(dark['danger'], AppTheme.darkDanger);
    });
  });

  // ── 品牌色点亮(v2.5)──────────────────────────────────────────
  // AI 厂商头像用品牌色(不能换主题色,换了分不清是谁),但深色下
  // 百度蓝 #2932E1 对深卡片只有 2.07:1、通义紫 #6B4CE6 2.99:1,
  // 低于 WCAG 非文字元素的 3:1 —— readableOn 只提亮度让它达标。
  group('品牌色在深色下可见', () {
    const brandColors = <String, Color>{
      'baidu': Color(0xFF2932E1),
      'qwen': Color(0xFF6B4CE6),
      'deepseek': Color(0xFF4A6CF7),
      'doubao': Color(0xFF3D7A5C),
      'kimi': Color(0xFF8B5CF6),
    };

    testWidgets('深色:每个品牌色都对卡片底达到 3:1', (tester) async {
      late Map<String, Color> adjusted;
      await tester.pumpWidget(
        Theme(
          data: AppTheme.darkTheme,
          child: Builder(builder: (ctx) {
            adjusted = {
              for (final e in brandColors.entries)
                e.key: AppTheme.readableOn(ctx, e.value),
            };
            return const SizedBox.shrink();
          }),
        ),
      );
      final bg = AppTheme.darkTheme.cardTheme.color!;
      final failures = <String>[];
      adjusted.forEach((name, color) {
        final r = AppTheme.contrastRatio(color, bg);
        if (r < 3.0) {
          failures.add('$name = ${r.toStringAsFixed(2)}:1');
        }
      });
      expect(failures, isEmpty, reason: '深色下这些品牌色会发闷到看不出边界:\n${failures.join('\n')}');
    });

    testWidgets('深色:只提亮度不改色相(仍是同一个色系)', (tester) async {
      late Color changed;
      await tester.pumpWidget(
        Theme(
          data: AppTheme.darkTheme,
          child: Builder(builder: (ctx) {
            changed = AppTheme.readableOn(ctx, const Color(0xFF2932E1));
            return const SizedBox.shrink();
          }),
        ),
      );
      // 蓝分量应仍是最高的(没被提成灰色)
      expect(changed.b, greaterThan(changed.r));
      expect(changed.b, greaterThan(changed.g));
      expect(changed, isNot(const Color(0xFF2932E1)), reason: '原本不达标就必须被点亮');
    });

    testWidgets('浅色:原样返回(白底上品牌色本来就够)', (tester) async {
      late Color same;
      await tester.pumpWidget(
        Theme(
          data: AppTheme.lightTheme,
          child: Builder(builder: (ctx) {
            same = AppTheme.readableOn(ctx, const Color(0xFF2932E1));
            return const SizedBox.shrink();
          }),
        ),
      );
      expect(same, const Color(0xFF2932E1));
    });
  });

  // ── 图表系列色(v2.5)──────────────────────────────────────────
  group('图表系列色', () {
    testWidgets('明暗两档都达标,且都还是"蓝"', (tester) async {
      late Color light;
      late Color dark;
      await tester.pumpWidget(
        Theme(
          data: AppTheme.lightTheme,
          child: Builder(builder: (ctx) {
            light = AppTheme.chartSeries(ctx);
            return const SizedBox.shrink();
          }),
        ),
      );
      await tester.pumpWidget(
        Theme(
          data: AppTheme.darkTheme,
          child: Builder(builder: (ctx) {
            dark = AppTheme.chartSeries(ctx);
            return const SizedBox.shrink();
          }),
        ),
      );
      expect(
        AppTheme.contrastRatio(light, AppTheme.lightTheme.cardTheme.color!),
        greaterThanOrEqualTo(3.0),
      );
      expect(
        AppTheme.contrastRatio(dark, AppTheme.darkTheme.cardTheme.color!),
        greaterThanOrEqualTo(3.0),
      );
      // 保留蓝色调:蓝分量最高(以前写死 #4A90D9 就是蓝)
      for (final c in [light, dark]) {
        expect(c.b, greaterThan(c.r));
        expect(c.b, greaterThan(c.g));
      }
      expect(light, isNot(dark), reason: '两档必须不同,否则总有一档看不清');
    });
  });

  group('主题档位解析', () {
    test('三种档位互转且可往返', () {
      for (final id in AppConstants.themeModeOptions.keys) {
        final mode = AppTheme.themeModeOf(id);
        expect(AppTheme.themeModeId(mode), id, reason: '$id 往返必须一致');
      }
      expect(AppTheme.themeModeOf('light'), ThemeMode.light);
      expect(AppTheme.themeModeOf('dark'), ThemeMode.dark);
      expect(AppTheme.themeModeOf('system'), ThemeMode.system);
    });

    test('脏数据/缺失一律回退到跟随系统(宁可跟随系统,不能崩)', () {
      expect(AppTheme.themeModeOf(null), ThemeMode.system);
      expect(AppTheme.themeModeOf(''), ThemeMode.system);
      expect(AppTheme.themeModeOf('DARK'), ThemeMode.system);
      expect(AppTheme.themeModeOf('深色'), ThemeMode.system);
    });
  });

  // ── 纸面工作台深色(v2.31,B)────────────────────────────────────
  // 输出/写译板块用自建纸面皮肤(paper_kit):两套令牌都必须成立 ——
  // 浅纸看"墨够不够黑",暗纸看"字够不够亮、面差能不能分出层次"。
  group('纸面深色令牌', () {
    test('暗纸:正文/次要字/极淡字对卡面都够读', () {
      final d = PaperPalette.dark;
      expect(contrast(d.ink, d.surface), greaterThanOrEqualTo(10));
      expect(contrast(d.inkSoft, d.surface), greaterThanOrEqualTo(4.5));
      expect(contrast(d.inkFaint, d.surface), greaterThanOrEqualTo(4.0),
          reason: '极淡字用于元信息(年份/题数),深色下不能掉到 3:1 以下');
      expect(contrast(d.accent, d.surface), greaterThanOrEqualTo(4.0),
          reason: '砖红在暗纸上必须提亮(原 #9A452C 只有 ~2.8:1)');
      expect(contrast(d.ink, d.bg), greaterThanOrEqualTo(10));
    });

    test('暗纸:页 < 卡 < 次级面,层级靠亮度差 + 细边交代', () {
      final d = PaperPalette.dark;
      expect(d.surface.computeLuminance(),
          greaterThan(d.bg.computeLuminance()));
      expect(d.surfaceAlt.computeLuminance(),
          greaterThan(d.surface.computeLuminance()));
      expect(d.hairline.computeLuminance(),
          greaterThan(d.surface.computeLuminance()),
          reason: '1px 细边要比卡面亮;深色没有阴影,只能靠它交代边界');
    });

    test('浅/暗两套令牌必须不同;暗纸主行动是反色(纸白底 + 深字)', () {
      final l = PaperPalette.light;
      final d = PaperPalette.dark;
      expect(d.bg, isNot(l.bg));
      expect(d.surface, isNot(l.surface));
      expect(contrast(d.primary, d.bg), greaterThanOrEqualTo(4.5),
          reason: '主行动(实心按钮)在暗纸上要够显眼');
      expect(contrast(d.onAccent, d.primary), greaterThanOrEqualTo(4.5),
          reason: '主行动上的字必须能读');
    });

    testWidgets('paperThemeOf 深色下真的换档,并同步 cardTheme/textTheme',
        (tester) async {
      late ThemeData light;
      late ThemeData dark;
      await tester.pumpWidget(Theme(
        data: AppTheme.lightTheme,
        child: Builder(builder: (ctx) {
          light = paperThemeOf(ctx);
          return const SizedBox.shrink();
        }),
      ));
      await tester.pumpWidget(Theme(
        data: AppTheme.darkTheme,
        child: Builder(builder: (ctx) {
          dark = paperThemeOf(ctx);
          return const SizedBox.shrink();
        }),
      ));
      expect(dark.brightness, Brightness.dark);
      expect(dark.cardTheme.color, PaperPalette.dark.surface,
          reason: 'AppCard 取 cardTheme.color —— 不同步就会出现"深卡纸字"');
      expect(dark.textTheme.bodyMedium?.color, PaperPalette.dark.ink);
      expect(dark.scaffoldBackgroundColor, PaperPalette.dark.bg);
      expect(dark.colorScheme.surface, PaperPalette.dark.surface);
      expect(light.cardTheme.color, PaperPalette.light.surface);
      expect(light.textTheme.bodyMedium?.color, PaperPalette.light.ink);
      expect(light.scaffoldBackgroundColor, PaperPalette.light.bg);
    });
  });

  // ── 大肥鱼(v2.42):可选皮肤 token / ThemeData 配对 / 默认果冻不动 ──
  group('大肥鱼主题（fishLight / fishDark）', () {
    const Map<String, V4Skin> fishSkins = <String, V4Skin>{
      '海盐奶油': V4Skin.fishLight,
      '深海夜航': V4Skin.fishDark,
    };

    void need(
      List<String> failures,
      String label,
      Color fg,
      Color bg,
      double min,
    ) {
      final double ratio = contrast(fg, bg);
      if (ratio < min) {
        failures.add('$label = ${ratio.toStringAsFixed(2)}:1（要求 ≥$min）');
      }
    }

    test('token 带 fish 标记；深浅两套成立；默认仍指向果冻', () {
      expect(V4Skin.fishLight.flavor, V4Flavor.fish);
      expect(V4Skin.fishDark.flavor, V4Flavor.fish);
      expect(V4Skin.fishLight.dark, isFalse);
      expect(V4Skin.fishDark.dark, isTrue);
      expect(V4Skin.fishLight.pageBg, isNot(V4Skin.fishDark.pageBg));
      // 深海夜航:页面 < 卡片 < 输入框,靠亮度差分层,不用纯黑。
      expect(
        V4Skin.fishDark.surface.computeLuminance(),
        greaterThan(V4Skin.fishDark.pageBg.computeLuminance()),
      );
      expect(
        V4Skin.fishDark.surfaceAlt.computeLuminance(),
        greaterThan(V4Skin.fishDark.surface.computeLuminance()),
      );
      expect(V4Skin.fishDark.pageBg, isNot(const Color(0xFF000000)));
      // 默认两套 getter 仍是果冻;forFlavor(fish) 才拿鱼 token。
      expect(AppTheme.lightTheme.extension<V4Skin>(), same(V4Skin.jellyLight));
      expect(AppTheme.darkTheme.extension<V4Skin>(), same(V4Skin.jellyDark));
      final ThemeData fishLight = AppTheme.forFlavor(
        flavor: V4Flavor.fish,
        brightness: Brightness.light,
      );
      final ThemeData fishDark = AppTheme.forFlavor(
        flavor: V4Flavor.fish,
        brightness: Brightness.dark,
      );
      expect(fishLight.extension<V4Skin>(), same(V4Skin.fishLight));
      expect(fishDark.extension<V4Skin>(), same(V4Skin.fishDark));
    });

    test('正文 / 次要 / 极淡字 / 链接 / 按钮都过 WCAG AA(4.5:1)', () {
      final failures = <String>[];
      for (final entry in fishSkins.entries) {
        final V4Skin s = entry.value;
        final Map<String, Color> bgs = <String, Color>{
          'pageBg': s.pageBg,
          'surface': s.surface,
          'surfaceAlt': s.surfaceAlt,
        };
        bgs.forEach((String bgName, Color bg) {
          need(failures, '${entry.key}/正文 ink on $bgName', s.ink, bg, 4.5);
          need(
            failures,
            '${entry.key}/次要 inkSoft on $bgName',
            s.inkSoft,
            bg,
            4.5,
          );
          need(
            failures,
            '${entry.key}/极淡 inkFaint on $bgName',
            s.inkFaint,
            bg,
            4.5,
          );
          need(
            failures,
            '${entry.key}/链接 accent on $bgName',
            s.accent,
            bg,
            4.5,
          );
          need(
            failures,
            '${entry.key}/辅色 accentAlt on $bgName',
            s.accentAlt,
            bg,
            4.5,
          );
        });
        need(
          failures,
          '${entry.key}/onAccent on accent',
          s.onAccent,
          s.accent,
          4.5,
        );
        for (var i = 0; i < s.accentGradient.length; i++) {
          need(
            failures,
            '${entry.key}/onAccent on accentGradient[$i]',
            s.onAccent,
            s.accentGradient[i],
            4.5,
          );
        }
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
    });

    test('边界/输入框/Chip 达非文字 3:1;Chip 文字达 AA', () {
      final failures = <String>[];
      for (final (String name, ThemeData t) in <(String, ThemeData)>[
        (
          '海盐奶油',
          AppTheme.forFlavor(
            flavor: V4Flavor.fish,
            brightness: Brightness.light,
          ),
        ),
        (
          '深海夜航',
          AppTheme.forFlavor(
            flavor: V4Flavor.fish,
            brightness: Brightness.dark,
          ),
        ),
      ]) {
        final ColorScheme cs = t.colorScheme;
        final Color card = t.cardTheme.color!;
        final Color fill = t.inputDecorationTheme.fillColor!;
        need(failures, '$name/outline/card', cs.outline, card, 3.0);
        need(
          failures,
          '$name/outlineVariant/card',
          cs.outlineVariant,
          card,
          3.0,
        );
        need(failures, '$name/outline/surfaceAlt', cs.outline, fill, 3.0);
        need(
          failures,
          '$name/输入框描边/填充底',
          t.inputDecorationTheme.enabledBorder!.borderSide.color,
          fill,
          3.0,
        );
        final ChipThemeData chip = t.chipTheme;
        final Color chipBg = chip.backgroundColor!;
        need(failures, '$name/chip 文字/底', chip.labelStyle!.color!, chipBg, 4.5);
        need(failures, '$name/chip 描边/底', chip.side!.color, chipBg, 3.0);
        need(failures, '$name/chip 描边/卡片', chip.side!.color, card, 3.0);
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
    });

    test('成功 / 警告 / 危险语义色在 fish 两套底上仍 ≥4.5', () {
      final failures = <String>[];
      need(
        failures,
        'light success/surface',
        AppTheme.lightSuccess,
        V4Skin.fishLight.surface,
        4.5,
      );
      need(
        failures,
        'light warning/surface',
        AppTheme.lightWarning,
        V4Skin.fishLight.surface,
        4.5,
      );
      need(
        failures,
        'light danger/surface',
        AppTheme.lightDanger,
        V4Skin.fishLight.surface,
        4.5,
      );
      need(
        failures,
        'dark success/surface',
        AppTheme.darkSuccess,
        V4Skin.fishDark.surface,
        4.5,
      );
      need(
        failures,
        'dark warning/surface',
        AppTheme.darkWarning,
        V4Skin.fishDark.surface,
        4.5,
      );
      need(
        failures,
        'dark danger/surface',
        AppTheme.darkDanger,
        V4Skin.fishDark.surface,
        4.5,
      );
      expect(failures, isEmpty, reason: failures.join('\n'));
    });

    test('ThemeData 的 ColorScheme / 按钮 / 输入 / Chip / 底栏随 fish 配对', () {
      for (final (String name, V4Skin s) in <(String, V4Skin)>[
        ('海盐奶油', V4Skin.fishLight),
        ('深海夜航', V4Skin.fishDark),
      ]) {
        final ThemeData t = AppTheme.forFlavor(
          flavor: V4Flavor.fish,
          brightness: s.dark ? Brightness.dark : Brightness.light,
        );
        final ColorScheme cs = t.colorScheme;
        expect(cs.primary, s.accent, reason: name);
        expect(cs.onPrimary, s.onAccent, reason: name);
        expect(cs.secondary, s.accentAlt, reason: name);
        expect(cs.onSecondary, s.onAccent, reason: name);
        expect(cs.surface, s.surface, reason: name);
        expect(cs.onSurface, s.ink, reason: name);
        expect(cs.onSurfaceVariant, s.inkSoft, reason: name);
        expect(cs.surfaceContainerHighest, s.surfaceAlt, reason: name);
        expect(t.scaffoldBackgroundColor, s.pageBg, reason: name);
        expect(t.cardTheme.color, s.surface, reason: name);
        expect(t.dividerColor, s.hairline, reason: name);
        expect(t.inputDecorationTheme.fillColor, s.surfaceAlt, reason: name);
        expect(
          t.inputDecorationTheme.hintStyle?.color,
          s.inkSoft,
          reason: name,
        );
        expect(t.chipTheme.backgroundColor, s.surfaceAlt, reason: name);
        expect(t.chipTheme.labelStyle?.color, s.ink, reason: name);
        expect(t.chipTheme.side?.color, cs.outline, reason: name);
        expect(
          t.bottomNavigationBarTheme.backgroundColor,
          s.surface,
          reason: name,
        );
        expect(
          t.bottomNavigationBarTheme.selectedItemColor,
          s.accent,
          reason: name,
        );
        expect(
          t.bottomNavigationBarTheme.unselectedItemColor,
          s.inkSoft,
          reason: name,
        );
        expect(t.appBarTheme.foregroundColor, s.ink, reason: name);
        expect(t.dialogTheme.backgroundColor, s.surface, reason: name);
        expect(t.bottomSheetTheme.backgroundColor, s.surface, reason: name);
        final ButtonStyle filled = t.filledButtonTheme.style!;
        expect(
          filled.backgroundColor!.resolve(<WidgetState>{}),
          s.accent,
          reason: name,
        );
        expect(
          filled.foregroundColor!.resolve(<WidgetState>{}),
          s.onAccent,
          reason: name,
        );
        final ButtonStyle outlined = t.outlinedButtonTheme.style!;
        expect(
          outlined.foregroundColor!.resolve(<WidgetState>{}),
          s.ink,
          reason: name,
        );
        expect(
          outlined.side!.resolve(<WidgetState>{})?.color,
          cs.outline,
          reason: name,
        );
        expect(
          t.snackBarTheme.backgroundColor,
          s.dark ? s.surfaceAlt : s.ink,
          reason: name,
        );
        expect(
          t.snackBarTheme.contentTextStyle?.color,
          s.dark ? s.ink : s.surface,
          reason: name,
        );
      }
    });

    test('flavor 解析:仅 fish/jelly 可往返；缺失/坏值回退果冻；mono 不落盘', () {
      expect(AppTheme.flavorOf('fish'), V4Flavor.fish);
      expect(AppTheme.flavorOf('jelly'), V4Flavor.jelly);
      for (final String? bad in <String?>[
        null,
        '',
        'mono',
        'DARK',
        '大肥鱼',
        'fish ',
        'bigfish',
      ]) {
        expect(AppTheme.flavorOf(bad), V4Flavor.jelly, reason: 'bad=$bad');
      }
      expect(AppTheme.flavorId(V4Flavor.fish), 'fish');
      expect(AppTheme.flavorId(V4Flavor.jelly), 'jelly');
      expect(AppTheme.flavorId(V4Flavor.mono), 'jelly');
      expect(AppConstants.themeFlavorOptions.keys.toSet(), <String>{
        'jelly',
        'fish',
      });
      for (final String id in AppConstants.themeFlavorOptions.keys) {
        expect(AppTheme.flavorId(AppTheme.flavorOf(id)), id);
      }
    });

    test('默认果冻 ThemeData 关键值保持原样（重构不回归）', () {
      final ThemeData l = AppTheme.lightTheme;
      final ThemeData d = AppTheme.darkTheme;
      expect(l.scaffoldBackgroundColor, AppTheme.background);
      expect(l.cardTheme.color, AppTheme.surface);
      expect(l.dividerColor, AppTheme.divider);
      expect(l.colorScheme.primary, AppTheme.primary);
      expect(l.colorScheme.surface, AppTheme.surface);
      expect(l.inputDecorationTheme.fillColor, AppTheme.surfaceAlt);
      expect(l.chipTheme.backgroundColor, AppTheme.surfaceAlt);
      expect(l.chipTheme.side?.color, AppTheme.outlineLight);
      expect(
        l.filledButtonTheme.style!.backgroundColor!.resolve(<WidgetState>{}),
        AppTheme.primary,
      );
      expect(
        l.filledButtonTheme.style!.foregroundColor!.resolve(<WidgetState>{}),
        Colors.white,
      );
      expect(d.scaffoldBackgroundColor, AppTheme.darkBackground);
      expect(d.cardTheme.color, AppTheme.darkSurface);
      expect(d.colorScheme.primary, AppTheme.darkPrimary);
      expect(d.inputDecorationTheme.fillColor, AppTheme.darkSurfaceVariant);
      expect(d.chipTheme.backgroundColor, AppTheme.darkSurfaceVariant);
      expect(d.chipTheme.side?.color, const Color(0xFF767E8D));
      expect(
        d.filledButtonTheme.style!.foregroundColor!.resolve(<WidgetState>{}),
        const Color(0xFF14161F),
      );
    });
  });

  group('硬编码浅色闸门', () {
    /// 允许保留的行(判断依据是"它在两种模式下都成立")
    ///
    /// 逐条给理由,不做整体豁免 —— 豁免范围一旦写宽,闸门就失效了。
    /// `Colors.black54` + `Colors.white` 不在这里:它们是"叠在图片上的角标"
    /// 专用(黑白在两种模式下都对),所以干脆没进 forbidden 列表。
    const allowed = <String>[
      // 全屏看图/预览时的黑色遮罩,与主题无关
      'barrierColor: Colors.black87',
      // 全屏预览里的"白底按钮 + 深色字":它压在黑色遮罩上,浅色主题下反而看不清
      'foregroundColor: Colors.black87',
    ];

    /// 一律禁止:这些颜色在浅色下正常、在深色下必然出问题
    ///
    /// 两类:
    /// 1. 灰阶的极端档位(grey[50..800] / black87):深色下变成亮块或黑字;
    /// 2. **淡彩色填充**(`Colors.blue[50]` 这种 ≤200 的档位):浅色下是"淡淡的
    ///    语义底色",深色下就是一整块近白的面板 —— 这类最容易漏,因为它看起来
    ///    "很语义"。正确写法是半透明色相(`Colors.blue.withAlpha(28)`):
    ///    浅色下观感几乎一致,深色下自动变成深底上的淡色调。
    final forbidden = RegExp(
      r'Colors\.(black87|black45|black38)'
      r'|Colors\.grey\[(50|100|200|300|400|500|600|700|800|850)\]'
      r'|Colors\.grey\.shade(50|100|200|300|400|500|600|700|800|850)'
      r'|Colors\.[a-z]+\[(50|100|200)\]'
      // v2.4:文字色别再自己调透明度 —— onSurface/onSurfaceVariant 打 47%~70%
      // 透明后,浅色下只有 3.0~3.9:1,正是用户说的"看不清/发灰"。
      // 次要文字直接用 onSurfaceVariant(主题已保证 ≥4.5:1)。
      r'|onSurface\.withAlpha\(|onSurfaceVariant\.withAlpha\(',
    );

    test('lib/ 下不再有浅色专用硬编码颜色(theme.dart 除外)', () {
      final offenders = <String>[];
      final root = Directory('lib');
      expect(root.existsSync(), isTrue, reason: '测试必须从项目根目录运行');

      for (final entity in root.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll(r'\', '/');
        if (path.endsWith('config/theme.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (!forbidden.hasMatch(line)) continue;
          if (allowed.any(line.contains)) continue;
          offenders.add('$path:${i + 1}  ${line.trim()}');
        }
      }

      expect(
        offenders,
        isEmpty,
        reason: '这些颜色在深色模式下会变成亮块或看不清的字,'
            '请改成 theme.colorScheme.*(文字 onSurface/onSurfaceVariant、'
            '边框 outlineVariant、浅底填充 surfaceContainerHighest)。'
            '确有语义上必须写死颜色的,把理由写进本测试的 allowed 列表:\n'
            '${offenders.join('\n')}',
      );
    });

    /// v2.31(B)新增:浅色**面**的十六进制硬编码(`Color(0xFFF5F3EC)` 这类)。
    ///
    /// 老闸门只拦 `Colors.grey/tint`:纸面皮肤(#F5F3EC 暖纸白)正是从这里
    /// 漏过去的 —— 深色下整页变白卡。新闸门把"浅色面"也纳入,逐条给理由:
    /// 允许保留的只有**自带明暗双档的调色板 / 插图自绘 / 品牌色**,
    /// 页面与组件里不许再写死浅色面。
    const allowedLightHexFiles = <String, String>{
      'config/theme.dart': 'Material 主题色板本体(明暗两套都在这个文件)',
      'config/v4_theme.dart': 'V4Skin 果冻色板(light/dark 双档)',
      'screens/output/widgets/paper_kit.dart': '纸面令牌(PaperPalette light/dark 双档)',
      'widgets/brief_kit.dart': '简报皮肤(light/dark 双档)',
      'widgets/reader_paper.dart': '阅读器纸张(白/米黄/墨夜三档)',
      'widgets/bookshelf_view.dart': '书架自绘配色(明暗双档)',
      'widgets/splash_graphics.dart': '启动页插图(明暗双档)',
      'widgets/graphics/graphics_palette.dart': '插图调色板(明暗共用)',
      'widgets/shelf_carousel_view.dart': '书架封面插图配色(画在书封上,与页面底色无关)',
      'widgets/dash_kit.dart': '看板语义色(明暗双档)',
      'services/bookshelf.dart': '书脊可读字色(按底色亮度计算,非固定浅色)',
      'screens/input/widgets/model_avatars.dart': 'AI 厂商品牌色(不随主题变)',
    };

    test('lib/ 下不再有浅色面硬编码(调色板/插图/品牌色除外)', () {
      final hex = RegExp(r'Color\(0xFF[FED][0-9A-Fa-f]{5}\)');
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll(r'\', '/');
        if (allowedLightHexFiles.keys.any(path.endsWith)) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (!hex.hasMatch(lines[i])) continue;
          offenders.add('$path:${i + 1}  ${lines[i].trim()}');
        }
      }

      expect(
        offenders,
        isEmpty,
        reason: '浅色面硬编码在深色下就是一整块白卡/亮块,'
            '请改用 theme.colorScheme.surface / paper kit 令牌。'
            '确有"自带明暗双档"的调色板,把文件与理由加进 '
            'allowedLightHexFiles:\n${offenders.join('\n')}',
      );
    });
  });
}
