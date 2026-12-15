/// v2.39 材料中心首页（全局）重设计 · 方案预览稿的**数据与主题**。
///
/// 预览稿 = 给用户/Lead 确认方案用的真实渲染（V4Skin / Rf / Noto），不是 AI 生图；
/// 确认前不改生产 UI。公共件拆分：
/// - `v239_material_home_preview_data.dart`（本文件）：假数据、日期/时间口径、字体与主题；
/// - `v239_material_home_preview_daily.dart`：今日精读区块（Hero 卡 + 长按预览弹层）；
/// - `v239_material_home_preview_sections.dart`：找材料 / 方向 / 资源 / 恢复已隐藏；
/// - `v239_material_home_preview_page.dart`：整页骨架 + 紧凑玻璃顶栏；
/// - `v239_material_home_preview_harness.dart`：出图；
/// - `v239_material_home_preview_test.dart`：预览用例。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/services/material_prefs.dart';

const String mhpFF = 'PreviewCJK';
const String mhpPlanDir = r'D:\readflow\docs\ui-preview\plan';

Future<void> mhpLoadFonts() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
    r'C:\Windows\Fonts\msyh.ttc',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader('Ahem')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(mhpFF)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> mhpLoadIcons() async {
  for (final String p in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(Future<ByteData>.value(
              ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

ThemeData mhpTheme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: mhpFF),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: mhpFF),
    // flutter_tester 没有系统 CJK 字体：TextButton 的按钮文字样式不带 fontFamily，
    // 不显式挂上预览字体就会渲染成方框（T9 同一类坑，见 material_hub_button_render_test）。
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(
            fontFamily: mhpFF,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}

// ── 预览用假数据（真实来源 / 真实时间语义）──────────────────────────────

class MhpDaily {
  final int? materialId;
  final String title;
  final String titleCn;
  final String sourceLabel;
  final String sourceId;
  final String kind;
  final String levelLabel;
  final double? knownPercent;
  final int wordCount;
  final int estMinutes;
  final String accentLabel;
  final String adviceLine;
  final String estimateNote;
  final String reason;
  final String url;
  final String? coverUrl;
  final DateTime? publishedAt;
  final DateTime? activityAt;
  final bool fromShelf;
  final bool started;

  const MhpDaily({
    this.materialId,
    required this.title,
    this.titleCn = '',
    this.sourceLabel = '',
    this.sourceId = 'npr',
    this.kind = 'article',
    this.levelLabel = '',
    this.knownPercent,
    this.wordCount = 0,
    this.estMinutes = 0,
    this.accentLabel = '',
    this.adviceLine = '',
    this.estimateNote = '',
    this.reason = '',
    this.url = '',
    this.coverUrl,
    this.publishedAt,
    this.activityAt,
    this.fromShelf = false,
    this.started = false,
  });

  String get kindLabel => switch (kind) {
        'book' => '公版书',
        'paper' => '论文',
        'news' => '外刊',
        'podcast' => '播客',
        'wiki' => '百科',
        'exam' => '真题',
        _ => '文章',
      };
}

const MaterialNeed kMhpNeed = MaterialNeed(
  band: MaterialBand.i10,
  goals: <String>['四六级'],
  kinds: <String>{'news'},
);

DateTime mhpStartOfDay(DateTime t) => DateTime(t.year, t.month, t.day);

/// 与 `materialResultFormatDay` 同口径：今天 / 昨天 / N 天前 / MM-DD / YYYY-MM-DD。
String mhpFormatDay(DateTime time, DateTime now) {
  final int diff = mhpStartOfDay(now).difference(mhpStartOfDay(time)).inDays;
  String two(int v) => v.toString().padLeft(2, '0');
  if (diff <= 0) return '今天';
  if (diff == 1) return '昨天';
  if (diff < 7) return '$diff 天前';
  if (time.year == now.year) return '${two(time.month)}-${two(time.day)}';
  return '${time.year}-${two(time.month)}-${two(time.day)}';
}

/// 卡片上的时间语义：公开源 = 发布时间；书库 = 最近活动 / 入库时间。
String mhpTimeLabel(MhpDaily d, DateTime now) {
  if (d.fromShelf || d.materialId != null) {
    final DateTime? t = d.activityAt;
    if (t == null) return '';
    return '${mhpFormatDay(t, now)}${d.started ? '读过' : '入库'}';
  }
  final DateTime? t = d.publishedAt;
  if (t == null) return '';
  return '${mhpFormatDay(t, now)}发布';
}

String mhpWeekday(DateTime t) =>
    const <String>['周一', '周二', '周三', '周四', '周五', '周六', '周日'][t.weekday - 1];

String mhpDateLine(DateTime now) =>
    '${now.month} 月 ${now.day} 日 · ${mhpWeekday(now)}';

String mhpTwo(int v) => v.toString().padLeft(2, '0');
String mhpHm(DateTime t) => '${mhpTwo(t.hour)}:${mhpTwo(t.minute)}';

/// 今日精读标题区的时间行：当日日期 + 更新于 HH:mm；过期/失败如实说"上次更新"。
String mhpUpdatedLine({
  DateTime? fetchedAt,
  required DateTime now,
  bool loading = false,
  bool stale = false,
}) {
  if (fetchedAt == null) {
    return loading ? '正在更新今日精读…' : '暂时没连上公开源 · 先看书架里的';
  }
  final bool sameDay = fetchedAt.year == now.year &&
      fetchedAt.month == now.month &&
      fetchedAt.day == now.day;
  final String base;
  if (!stale && sameDay) {
    base = '${now.month} 月 ${now.day} 日 · 更新于 ${mhpHm(fetchedAt)}';
  } else {
    final String stamp = sameDay
        ? mhpHm(fetchedAt)
        : '${mhpTwo(fetchedAt.month)}-${mhpTwo(fetchedAt.day)} ${mhpHm(fetchedAt)}';
    base = '上次更新 · $stamp';
  }
  return loading ? '$base · 正在更新…' : base;
}

List<MhpDaily> mhpDaily(DateTime now) {
  final DateTime today = mhpStartOfDay(now);
  return <MhpDaily>[
    MhpDaily(
      title: "For Ukraine's Kherson region, a short ceasefire",
      titleCn: '对乌克兰赫尔松地区而言，短暂停火',
      sourceLabel: 'NPR News',
      sourceId: 'npr',
      kind: 'news',
      levelLabel: 'Lv8',
      knownPercent: 74,
      wordCount: 1010,
      estMinutes: 6,
      accentLabel: '美音',
      adviceLine: '预计 B1~B2 · 中等',
      estimateNote: '根据来源/类型估算，非精确覆盖率 · 开始阅读后按你的词频算真实认知率',
      reason: '公开源最新发布的一篇；符合你的目标：四六级',
      url: 'https://www.npr.org/2026/12/15/kherson-ceasefire',
      publishedAt: today.add(const Duration(minutes: 5)),
    ),
    MhpDaily(
      title: "NASA's Artemis II crew completes a final rehearsal",
      titleCn: 'NASA「阿耳忒弥斯 2 号」乘组完成最后一次演练',
      sourceLabel: 'NASA 新闻',
      sourceId: 'nasa',
      kind: 'news',
      levelLabel: 'Lv7',
      knownPercent: 71,
      wordCount: 860,
      estMinutes: 5,
      accentLabel: '美音',
      adviceLine: '预计 B1~B2 · 中等',
      estimateNote: '根据来源/类型估算，非精确覆盖率 · 开始阅读后按你的词频算真实认知率',
      reason: '公开源最新发布的一篇；符合你的目标：四六级',
      url: 'https://www.nasa.gov/2026/12/15/artemis-rehearsal',
      publishedAt:
          today.subtract(const Duration(days: 1)).add(const Duration(hours: 15)),
    ),
    MhpDaily(
      title: 'Why deep sleep clears the brain better than a nap',
      titleCn: '为什么深睡比小睡更能清理大脑',
      sourceLabel: 'ScienceDaily（科学新闻）',
      sourceId: 'sciencedaily',
      kind: 'news',
      levelLabel: 'Lv8',
      knownPercent: 63,
      wordCount: 1200,
      estMinutes: 7,
      accentLabel: '美音',
      adviceLine: '预计 B2~C1 · 进阶',
      estimateNote: '根据来源/长度/类型估算，非精确覆盖率 · 开始阅读后按你的词频算真实认知率',
      reason: '公开源最新发布的一篇；符合你的目标：四六级',
      url: 'https://www.sciencedaily.com/releases/2026/12/deep-sleep.htm',
      publishedAt:
          today.subtract(const Duration(days: 3)).add(const Duration(hours: 9)),
    ),
    MhpDaily(
      title: 'Pride and Prejudice',
      titleCn: '傲慢与偏见',
      sourceLabel: 'Project Gutenberg（公版书）',
      sourceId: 'gutenberg',
      kind: 'book',
      levelLabel: 'Lv9',
      wordCount: 120000,
      estMinutes: 420,
      accentLabel: '英音',
      adviceLine: '预计 B2~C1 · 进阶',
      estimateNote: '根据来源/类型估算，非精确覆盖率 · 开始阅读后按你的词频算真实认知率',
      reason: '公版书最新入库；适合长篇泛读',
      url: 'https://www.gutenberg.org/ebooks/1342',
      publishedAt:
          today.subtract(const Duration(days: 5)).add(const Duration(hours: 11)),
    ),
    MhpDaily(
      materialId: 42,
      title: 'The Quiet Hour',
      titleCn: '安静的一小时',
      sourceLabel: 'NPR News',
      kind: 'news',
      levelLabel: 'Lv7',
      knownPercent: 86,
      wordCount: 930,
      estMinutes: 6,
      accentLabel: '美音',
      adviceLine: 'C1 · 舒适区，适合长期积累',
      reason: '认知率 86%，正好落在你选的 i+10 档；符合你的目标：四六级',
      url: 'https://www.npr.org/2026/12/10/the-quiet-hour',
      fromShelf: true,
      started: true,
      activityAt:
          today.subtract(const Duration(days: 3)).add(const Duration(hours: 21)),
    ),
    MhpDaily(
      materialId: 57,
      title: 'How cities are redesigning the morning commute',
      titleCn: '城市正在重新设计早高峰',
      sourceLabel: '材料库',
      kind: 'article',
      levelLabel: 'Lv6',
      knownPercent: 91,
      wordCount: 640,
      estMinutes: 4,
      accentLabel: '英音',
      adviceLine: 'B2 · 舒适区，适合长期积累',
      reason: '认知率 91%，正好落在你选的 i+10 档',
      url: 'https://www.npr.org/2026/12/08/morning-commute',
      fromShelf: true,
      started: false,
      activityAt:
          today.subtract(const Duration(days: 8)).add(const Duration(hours: 10)),
    ),
  ];
}
