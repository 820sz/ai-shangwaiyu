/// Rf 设计系统自检渲染（v2.32）
///
/// 目的：证明 **组件库本身** 长成用户 2026-12-13 认可的「原味琉璃」样子
/// （对照 `v232_origlass_render_test.dart` 的定稿 mockup），再让各 agent 照着它改页面。
///
/// 产物：`docs/ui-preview/real/rf-kit-<screen>-<light|dark>.png`
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/widgets/rf/rf.dart';

const String _ff = 'PreviewCJK';
const String _cover = r'D:\readflow\docs\ui-preview\real\_cover-nvidia.png';
const String _outDir = r'D:\readflow\docs\ui-preview\real';
ui.Image? _coverImage;

Future<void> _loadFont() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(_ff)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> _loadIcons() async {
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

ThemeData _theme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _ff),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _ff),
  );
}

Widget _cover96() => _coverImage == null
    ? const ColoredBox(color: Color(0xFF8899AA))
    : RawImage(image: _coverImage, width: 76, height: 76, fit: BoxFit.cover);

/// 一级 tab 首页（输入）：Hero 带文章封面 + 两个区块 + 玻璃行
Widget _tabHome() => RfPage(
      title: '输入',
      eyebrow: '12 月 13 日 · 周六',
      actions: const <Widget>[
        RfHeaderAction(icon: Icons.search_rounded, glass: true),
        RfHeaderAction(icon: Icons.more_horiz_rounded, glass: true),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          RfHeroCard(
            eyebrow: '继续读',
            title: '英伟达黄仁勋在众议院被质询时说了 138 次“我…”',
            meta: '上次读到 62% · 约 9 分钟读完',
            cover: _cover96(),
            trailingValue: '62%',
            trailingLabel: '已读',
            actionLabel: '继续读',
          ),
          const RfSectionTitle(index: '01', title: '今天读什么'),
          RfCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Column(
              children: <Widget>[
                const RfListRow(
                  icon: Icons.travel_explore_rounded,
                  title: '找材料',
                  subtitle: '频道 / 自由搜 / 按我的情况',
                  tintIndex: 3,
                  showChevron: true,
                ),
                RfListRow(
                  icon: Icons.add_circle_outline_rounded,
                  title: '上传材料',
                  subtitle: '拍照 / 相册 / 链接 / 文件',
                  tintIndex: 1,
                  last: true,
                  onTap: () {},
                ),
              ],
            ),
          ),
          const RfSectionTitle(index: '02', title: '我的内容'),
          RfCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Column(
              children: <Widget>[
                const RfListRow(
                  icon: Icons.auto_awesome_rounded,
                  title: 'AI 生词定制文章',
                  subtitle: '用生词写一篇 · 已有 3 篇',
                  tintIndex: 1,
                ),
                const RfListRow(
                  icon: Icons.menu_book_rounded,
                  title: '我的词汇本',
                  subtitle: '共 486 词 · 12 个待复习',
                  tintIndex: 2,
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );

/// 二级页（词汇本）：返回头 + 指标行 + 按钮三层 + 提示条
Widget _subPage() => RfPage(
      title: '我的词汇本',
      eyebrow: '共 486 词 · 12 个待复习',
      actions: const <Widget>[
        RfHeaderAction(icon: Icons.sort_rounded, glass: true),
      ],
      back: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const RfSectionTitle(index: '01', title: '现状'),
          RfCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: const <Widget>[
                RfMetricRow(
                  label: '已掌握',
                  value: '312 词',
                  evidence: '近 30 天新增 48',
                ),
                RfMetricRow(
                  label: '模糊',
                  value: '108 词',
                  evidence: '连续两次都答错会转模糊',
                  accent: Color(0xFFB58A2E),
                ),
                RfMetricRow(
                  label: '待复习',
                  value: '66 词',
                  last: true,
                ),
              ],
            ),
          ),
          const RfSectionTitle(index: '02', title: '操作'),
          RfCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Column(
              children: const <Widget>[
                RfListRow(
                  icon: Icons.fact_check_outlined,
                  title: '复习这一组',
                  subtitle: '12 个到期词 · 约 4 分钟',
                  tintIndex: 2,
                ),
                RfListRow(
                  icon: Icons.download_outlined,
                  title: '导出为 Word',
                  subtitle: '.docx · 含释义与例句',
                  tintIndex: 0,
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const RfNotice(text: '模糊词会多出现一次；连续答对两次才算掌握。'),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              const Expanded(
                child: RfSecondaryButton(label: '标记完成', expand: true),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: RfSecondaryButton(
                  label: '今天跳过',
                  expand: true,
                  onPressed: () {},
                ),
              ),
            ],
          ),
        ],
      ),
      bottomBar: RfPrimaryButton(label: '开始复习', onPressed: () {}),
    );

/// 输出首页：四阶难度阶梯 + 行式入口
Widget _outputHome() => RfPage(
      title: '输出',
      eyebrow: '继续上次练习',
      actions: const <Widget>[
        RfHeaderAction(icon: Icons.history_rounded, glass: true),
      ],
      back: false,
      subHeader: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: const <Widget>[
            RfPillButton(label: '日常表达', selected: true),
            SizedBox(width: 8),
            RfPillButton(label: '写作工坊'),
            SizedBox(width: 8),
            RfPillButton(label: '考试冲刺'),
          ],
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          RfCard(
            padding: const EdgeInsets.all(14),
            child: Builder(
              builder: (BuildContext c) {
                final TextStyle eyebrowStyle = RfType.badgeAccent(V4Skin.of(c));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('继续练习', style: eyebrowStyle),
                    const SizedBox(height: 4),
                    Text(
                      '上次写到第 2 篇 · 差 1 处升级',
                      style: RfType.cardTitle(V4Skin.of(c)),
                    ),
                    const SizedBox(height: 10),
                    RfPrimaryButton(
                      label: '继续练',
                      height: 44,
                      onPressed: () {},
                    ),
                  ],
                );
              },
            ),
          ),
          const RfSectionTitle(index: '01', title: '四阶（难度阶梯）'),
          SizedBox(
            height: 132,
            child: Row(
              children: <Widget>[
                Expanded(
                  child: RfGridTile(
                    title: '写词',
                    subtitle: '认词 / 拼写',
                    icon: Icons.edit_note_rounded,
                    tintIndex: 0,
                    onTap: () {},
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: RfGridTile(
                    title: '写句',
                    subtitle: '中译英回译',
                    icon: Icons.notes_rounded,
                    tintIndex: 1,
                    onTap: () {},
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 132,
            child: Row(
              children: <Widget>[
                Expanded(
                  child: RfGridTile(
                    title: '写段',
                    subtitle: '摘要 / 续写',
                    icon: Icons.article_outlined,
                    tintIndex: 2,
                    onTap: () {},
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: RfGridTile(
                    title: '写篇',
                    subtitle: '批改 / 复盘',
                    icon: Icons.rate_review_outlined,
                    tintIndex: 3,
                    onTap: () {},
                  ),
                ),
              ],
            ),
          ),
          const RfSectionTitle(index: '02', title: '写译与复盘'),
          RfCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Column(
              children: const <Widget>[
                RfListRow(
                  icon: Icons.fact_check_outlined,
                  title: '写译批改',
                  subtitle: '三段反馈：意思 / 自然度 / 更好的说法',
                  tintIndex: 1,
                ),
                RfListRow(
                  icon: Icons.history_rounded,
                  title: '写译记录',
                  subtitle: '回看历史批改与改一版对照',
                  tintIndex: 3,
                ),
                RfListRow(
                  icon: Icons.inventory_2_outlined,
                  title: '题库',
                  subtitle: '做过的题组可重练',
                  tintIndex: 0,
                  last: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );

Future<void> _shoot(WidgetTester tester, Widget page, String name) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey<String>(name),
      debugShowCheckedModeBanner: false,
      theme: _theme(name.endsWith('dark')),
      home: RepaintBoundary(key: key, child: page),
    ),
  );
  // MaterialApp 用 AnimatedTheme 过渡主题：只 pump 一帧会停在"浅色"那一侧
  // （浅/深两张图一模一样就是这么来的），必须等动画跑完再抓帧。
  await tester.pumpAndSettle(const Duration(milliseconds: 16));
  expect(
    Theme.of(key.currentContext!).brightness,
    name.endsWith('dark') ? Brightness.dark : Brightness.light,
    reason: '主题没生效会导致浅/深两张图一模一样',
  );
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File f = File('$_outDir/rf-kit-$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await _loadFont();
    await _loadIcons();
    final File f = File(_cover);
    if (f.existsSync()) {
      // 同步解成 ui.Image：测试里 Image.memory 的解码是异步的，
      // 抓帧时经常还没画上去（这正是之前"封面不显示"的坑）。
      final ui.Codec codec =
          await ui.instantiateImageCodec(f.readAsBytesSync());
      final ui.FrameInfo frame = await codec.getNextFrame();
      _coverImage = frame.image;
    }
  });

  testWidgets('Rf 组件库 · 一级 tab / 二级页 / 输出首页（浅+深）', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    await _shoot(tester, _tabHome(), 'tab-light');
    await _shoot(tester, _tabHome(), 'tab-dark');
    await _shoot(tester, _subPage(), 'sub-light');
    await _shoot(tester, _subPage(), 'sub-dark');
    await _shoot(tester, _outputHome(), 'output-light');
    await _shoot(tester, _outputHome(), 'output-dark');
  });
}
