import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../config/constants.dart';
import '../config/v4_theme.dart';
import '../services/api_endpoint.dart';
import '../services/doubao_api.dart' show primaryModelChoices;
import '../services/reader_settings.dart';
import 'reader_paper.dart';
import 'reader_progress.dart';
import 'rf/rf.dart';

/// 阅读器 v2.39 的弹层家族（全部走全局 Rf 琉璃玻璃语言）。
///
/// 历史：C 方案（2026-11-06）弹层跟着"纸色 + 砖红"走；用户 2026-12-15 否掉了
/// 那套「腻、AI 味」的皮肤 → 现在**弹层属于外壳**，统一读 `V4Skin`：
/// 玻璃面 + 26/28 圆角 + 靛青强调色；只有阅读设置里的**预览卡**才用正文面
/// 调色板（A 全玻璃 / B 纸面）展示当前皮肤。
class ReaderSheetSurface extends StatelessWidget {
  const ReaderSheetSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 14),
    this.maxHeight,
    this.handle = true,
  });

  final Widget child;
  final EdgeInsets padding;

  /// 最高高度；传 null = 由内容决定（短弹层）
  final double? maxHeight;

  /// 是否画抓手（工具箱/设置/目录画；行内小弹层可不画）
  final bool handle;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          // 弹层面必须**不透底**:玻璃感由圆角/高光边/柔影与背后的页面底给,
          // 半透明会让正文从工具箱里透出来(实测像"糊了一层")。
          color: s.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(RfRadius.sheet),
          ),
          border: Border.all(color: RfGlass.hairline(s)),
          boxShadow: s.shadow,
        ),
        constraints:
            maxHeight == null ? null : BoxConstraints(maxHeight: maxHeight!),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (handle) ...<Widget>[
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: s.inkFaint.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ] else
                const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  padding: padding,
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 弹层主标题：17 w800（工具箱 / 阅读设置 / 目录…）
class ReaderSheetTitle extends StatelessWidget {
  const ReaderSheetTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 17,
        height: 1.2,
        fontWeight: FontWeight.w800,
        color: s.ink,
      ),
    );
  }
}

/// 弹层里的小标题：12 w700 强调色（"学习" / "皮肤" / "字号(号数)"）
class ReaderSheetLabel extends StatelessWidget {
  const ReaderSheetLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          height: 1.2,
          fontWeight: FontWeight.w700,
          color: s.accent,
        ),
      ),
    );
  }
}

/// 弹层里的**紧凑行**（工具箱设置四行 / 目录行 / 材料动作行都用它）。
///
/// 左边是 30px 强调色淡底图标块（或 `leading` 序号），中间标题 + 右侧值，
/// 有回调时给 chevron —— 与全 App 的 `RfListRow` 同一套视觉语言。
class ReaderSheetRow extends StatelessWidget {
  const ReaderSheetRow({
    super.key,
    required this.title,
    this.icon,
    this.leading,
    this.trailing = '',
    this.current = false,
    this.onTap,
    this.last = false,
  });

  final String title;

  /// 图标块（工具箱设置行用）
  final IconData? icon;

  /// 序号小标（目录行用，如 `01`）；与 [icon] 二选一
  final String? leading;

  final String trailing;

  /// 正在读的那一行：靛青标题 + 靛青图标
  final bool current;
  final VoidCallback? onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Widget row = Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: RfGlass.hairline(s))),
      ),
      child: Row(
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: s.accent.withValues(alpha: s.dark ? 0.22 : 0.10),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 17, color: s.accent),
            ),
            const SizedBox(width: 12),
          ] else if (leading != null) ...<Widget>[
            SizedBox(
              width: 26,
              child: Text(
                leading!,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  color: current ? s.accent : s.inkFaint,
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.3,
                fontWeight: current ? FontWeight.w800 : FontWeight.w700,
                color: current ? s.accent : s.ink,
              ),
            ),
          ),
          if (trailing.isNotEmpty) ...<Widget>[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 168),
              child: Text(
                trailing,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.3,
                  color: current ? s.accent : s.inkSoft,
                ),
              ),
            ),
          ],
          if (onTap != null) ...<Widget>[
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 18, color: s.inkFaint),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return RfTapScale(onTap: onTap, child: row);
  }
}

/// 阅读设置面板：**皮肤 A/B** + 字号 5 档 / 行距 3 档 + 纸张三色（B 皮肤时）
/// + 实时预览卡。
///
/// 三件事是用户要的：
/// 1. 皮肤（A 全玻璃 / B 纸面正文）与纸张三色可切换，改完立刻生效、落 Hive；
/// 2. 一张**实时预览卡** —— 选完皮肤/纸/字号/行距立刻看到正文长什么样；
/// 3. 回调用 `onChanged(skin, paper, fontScale, lineHeight)`，由页面负责持久化。
class ReaderSettingsSheet extends StatefulWidget {
  const ReaderSettingsSheet({
    super.key,
    required this.initialSkin,
    required this.initialPaper,
    required this.initialFontScale,
    required this.initialLineHeight,
    required this.onChanged,
  });

  final ReaderSkin initialSkin;
  final ReaderPaper initialPaper;
  final double initialFontScale;
  final double initialLineHeight;

  /// 每次改动都回调（页面立刻 setState + ReaderSettings 落库）
  final void Function(
    ReaderSkin skin,
    ReaderPaper paper,
    double fontScale,
    double lineHeight,
  ) onChanged;

  @override
  State<ReaderSettingsSheet> createState() => _ReaderSettingsSheetState();
}

class _ReaderSettingsSheetState extends State<ReaderSettingsSheet> {
  late ReaderSkin _skin = widget.initialSkin;
  late ReaderPaper _paper = widget.initialPaper;
  late double _fontScale = widget.initialFontScale;
  late double _lineHeight = widget.initialLineHeight;

  void _apply({
    ReaderSkin? skin,
    ReaderPaper? paper,
    double? fontScale,
    double? lineHeight,
  }) {
    setState(() {
      _skin = skin ?? _skin;
      _paper = paper ?? _paper;
      _fontScale = fontScale ?? _fontScale;
      _lineHeight = lineHeight ?? _lineHeight;
    });
    widget.onChanged(_skin, _paper, _fontScale, _lineHeight);
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final palette = readerPaletteFor(_skin, _paper, s);
    final scaleIndex = ReaderSettings.scaleIndex(_fontScale);
    final lineIndex = ReaderSettings.lineHeightIndex(_lineHeight);
    final bodySize = ReaderSettings.cFontSizes[scaleIndex];
    final line = ReaderSettings.cLineHeights[lineIndex];
    return ReaderSheetSurface(
      maxHeight: MediaQuery.of(context).size.height * 0.86,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const ReaderSheetTitle('阅读设置'),
              const Spacer(),
              Text(
                '立即生效',
                style: RfType.metaFaint(s),
              ),
            ],
          ),
          const ReaderSheetLabel('皮肤'),
          Row(
            children: <Widget>[
              Expanded(
                child: _SkinCard(
                  key: const ValueKey<String>('reader-skin-glass'),
                  icon: Icons.auto_awesome_rounded,
                  title: ReaderSkin.glass.label,
                  hint: ReaderSkin.glass.hint,
                  selected: _skin == ReaderSkin.glass,
                  onTap: () => _apply(skin: ReaderSkin.glass),
                ),
              ),
              const SizedBox(width: RfGap.xs),
              Expanded(
                child: _SkinCard(
                  key: const ValueKey<String>('reader-skin-paper'),
                  icon: Icons.article_rounded,
                  title: ReaderSkin.paper.label,
                  hint: ReaderSkin.paper.hint,
                  selected: _skin == ReaderSkin.paper,
                  onTap: () => _apply(skin: ReaderSkin.paper),
                ),
              ),
            ],
          ),
          if (_skin == ReaderSkin.paper) ...<Widget>[
            const ReaderSheetLabel('纸张'),
            Row(
              children: <Widget>[
                for (var i = 0; i < ReaderPaper.values.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: RfGap.xs),
                  Expanded(
                    child: _PaperCard(
                      key: ValueKey<String>(
                        'reader-paper-${ReaderPaper.values[i].name}',
                      ),
                      paper: ReaderPaper.values[i],
                      selected: ReaderPaper.values[i] == _paper,
                      onTap: () => _apply(paper: ReaderPaper.values[i]),
                    ),
                  ),
                ],
              ],
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '全玻璃阅读的纸面颜色跟随 App 的浅色 / 深色主题；工具坞与弹层始终是玻璃。',
                style: RfType.metaFaint(s),
              ),
            ),
          const ReaderSheetLabel('字号(号数)'),
          _Segmented(
            labels: [
              for (final size in ReaderSettings.cFontSizes)
                size == size.roundToDouble()
                    ? size.toInt().toString()
                    : size.toString(),
            ],
            selected: scaleIndex,
            onTap: (i) => _apply(fontScale: ReaderSettings.fontScales[i]),
          ),
          const ReaderSheetLabel('行距'),
          _Segmented(
            labels: ReaderSettings.lineHeightLabels,
            selected: lineIndex,
            onTap: (i) => _apply(lineHeight: ReaderSettings.lineHeights[i]),
          ),
          ReaderSheetLabel(
            '预览(正文 ${ReaderSettings.cFontLabel(bodySize)} · 行距 ${line.toStringAsFixed(1)})',
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _skin == ReaderSkin.glass
                  ? s.surface.withValues(alpha: 0.72)
                  : palette.page,
              borderRadius: BorderRadius.circular(
                _skin == ReaderSkin.glass ? RfRadius.card : 14,
              ),
              border: Border.all(
                color: _skin == ReaderSkin.glass
                    ? RfGlass.edge(s)
                    : palette.hairline,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'That is why a quiet hour can feel more productive.',
                  style: TextStyle(
                    fontSize: bodySize,
                    height: line,
                    color: palette.ink,
                    letterSpacing: 0.05,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 2,
                      height: bodySize * 13.5 / 18 * 1.7,
                      color: palette.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '这就是为什么安静的一小时更有产出。',
                        style: TextStyle(
                          fontSize: bodySize * 13.5 / 18,
                          height: 1.7,
                          color: palette.inkSoft,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '皮肤、纸张与字号存进本机设置，下次打开还是这个样子。',
            style: RfType.metaFaint(s),
          ),
        ],
      ),
    );
  }
}

/// 皮肤卡（A 全玻璃 / B 纸面正文）：选中 = 靛青边框 + 强调色标题。
class _SkinCard extends StatelessWidget {
  const _SkinCard({
    super.key,
    required this.icon,
    required this.title,
    required this.hint,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfTapScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(
          color: selected
              ? s.accent.withValues(alpha: s.dark ? 0.22 : 0.09)
              : s.surfaceAlt.withValues(alpha: s.dark ? 0.7 : 0.55),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? s.accent.withValues(alpha: 0.55)
                : RfGlass.hairline(s),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 19, color: selected ? s.accent : s.inkSoft),
                const Spacer(),
                if (selected)
                  Icon(Icons.check_circle_rounded, size: 16, color: s.accent),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.25,
                fontWeight: FontWeight.w800,
                color: selected ? s.accent : s.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              hint,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                height: 1.3,
                color: s.inkSoft,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 分段控件（字号 / 行距）：选中 = 靛青实底 + 白字，与全 App 胶囊语言一致。
class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.labels,
    required this.selected,
    required this.onTap,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: s.surfaceAlt.withValues(alpha: s.dark ? 0.7 : 0.6),
        borderRadius: BorderRadius.circular(RfRadius.control),
        border: Border.all(color: RfGlass.hairline(s)),
      ),
      child: Row(
        children: <Widget>[
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: RfTapScale(
                onTap: () => onTap(i),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  alignment: Alignment.center,
                  decoration: i == selected
                      ? BoxDecoration(
                          gradient: s.accentFill,
                          borderRadius: BorderRadius.circular(RfRadius.tile),
                        )
                      : null,
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.2,
                      fontWeight:
                          i == selected ? FontWeight.w800 : FontWeight.w600,
                      color: i == selected ? s.onAccent : s.inkSoft,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 纸张色卡：52px 高的纸色块 + 名字。选中 = 靛青 2px 边框 + 靛青名字。
class _PaperCard extends StatelessWidget {
  const _PaperCard({
    super.key,
    required this.paper,
    required this.selected,
    required this.onTap,
  });

  final ReaderPaper paper;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final surface = paperSurfaceOf(paper);
    return RfTapScale(
      onTap: onTap,
      child: Column(
        children: <Widget>[
          Container(
            height: 52,
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? s.accent : s.hairline,
                width: selected ? 2 : 1,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            paper.label,
            style: TextStyle(
              fontSize: 11,
              height: 1.2,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              color: selected ? s.accent : s.inkSoft,
            ),
          ),
        ],
      ),
    );
  }
}

/// 模型 + 思考档弹层（低频设置，收在工具箱「阅读设置」里）
class ReaderModelSheet extends StatelessWidget {
  const ReaderModelSheet({
    super.key,
    required this.model,
    required this.thinking,
    required this.onPick,
  });

  /// 当前模型与思考档（面板打开时的快照）
  final String model;
  final String thinking;

  /// 当前模型（Hive 实时读；与拍照识图页 / 翻译共用一个设置）
  static String currentModel() {
    final v = Hive.box(AppConstants.hiveBoxSettings)
        .get(AppConstants.keyDoubaoModel);
    return (v is String && v.isNotEmpty) ? v : AppConstants.doubaoVisionModel;
  }

  /// 当前思考档（主槽位）
  static String currentThinking() => ApiEndpointConfig.primary.thinking;

  /// (model, thinking) —— model 为空表示只改思考档
  final void Function(String model, String thinking) onPick;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return ReaderSheetSurface(
      maxHeight: MediaQuery.of(context).size.height * 0.72,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const ReaderSheetTitle('模型与思考档'),
          const SizedBox(height: 4),
          Text(
            '翻译、点词、追问都走这里选的模型；换完立刻生效。',
            style: RfType.metaFaint(s),
          ),
          const ReaderSheetLabel('模型'),
          for (final m in primaryModelChoices())
            _PickRow(
              label: m,
              selected: m == model,
              onTap: () {
                Navigator.pop(context);
                onPick(m, thinking);
              },
            ),
          ReaderSheetLabel('思考档($model)'),
          for (final e in AppConstants.thinkingOptionsFor(model).entries)
            _PickRow(
              label: e.value,
              selected: e.key == thinking,
              onTap: () {
                Navigator.pop(context);
                onPick(model, e.key);
              },
            ),
        ],
      ),
    );
  }
}

class _PickRow extends StatelessWidget {
  const _PickRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfTapScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          color: selected
              ? s.accent.withValues(alpha: s.dark ? 0.22 : 0.09)
              : s.surfaceAlt.withValues(alpha: s.dark ? 0.65 : 0.5),
          borderRadius: BorderRadius.circular(RfRadius.control),
          border: Border.all(
            color: selected
                ? s.accent.withValues(alpha: 0.5)
                : RfGlass.hairline(s),
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 17,
              color: selected ? s.accent : s.inkFaint,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.25,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? s.accent : s.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 「导出 / 听写 / 读完 / 原文链接」等材料动作的一行式弹层
class ReaderActionItem {
  const ReaderActionItem({
    required this.icon,
    required this.label,
    this.hint = '',
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String hint;
  final VoidCallback onTap;
}

class ReaderActionSheet extends StatelessWidget {
  const ReaderActionSheet({
    super.key,
    required this.title,
    required this.actions,
    this.note = '',
  });

  final String title;
  final List<ReaderActionItem> actions;
  final String note;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return ReaderSheetSurface(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ReaderSheetTitle(title),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: s.surfaceAlt.withValues(alpha: s.dark ? 0.7 : 0.55),
              borderRadius: BorderRadius.circular(RfRadius.card),
            ),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < actions.length; i++)
                  ReaderSheetRow(
                    icon: actions[i].icon,
                    title: actions[i].label,
                    trailing: actions[i].hint,
                    last: i == actions.length - 1,
                    onTap: () {
                      Navigator.pop(context);
                      actions[i].onTap();
                    },
                  ),
              ],
            ),
          ),
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(note, style: RfType.metaFaint(s)),
            ),
        ],
      ),
    );
  }
}

/// 完整目录弹层：每行 序号 + 节名 + 本节 % + 词数，正在读的用靛青
class ReaderTocSheet extends StatelessWidget {
  const ReaderTocSheet({
    super.key,
    required this.titles,
    required this.wordCounts,
    required this.percents,
    required this.current,
    required this.onPick,
  });

  final List<String> titles;
  final List<int> wordCounts;
  final List<double> percents;
  final int current;
  final void Function(int index) onPick;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return ReaderSheetSurface(
      maxHeight: MediaQuery.of(context).size.height * 0.76,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const ReaderSheetTitle('目录'),
              const Spacer(),
              Text('共 ${titles.length} 节', style: RfType.metaFaint(s)),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: s.surfaceAlt.withValues(alpha: s.dark ? 0.7 : 0.55),
              borderRadius: BorderRadius.circular(RfRadius.card),
            ),
            child: titles.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      '这篇材料没有分节信息，先往下读吧',
                      style: RfType.meta(s),
                    ),
                  )
                : Column(
                    children: <Widget>[
                      for (var i = 0; i < titles.length; i++)
                        ReaderSheetRow(
                          leading: '${i + 1}'.padLeft(2, '0'),
                          title: titles[i],
                          trailing:
                              '${wordCounts.length > i && wordCounts[i] > 0 ? '约 ${wordCounts[i]} 词 · ' : ''}'
                              '${(percents.length > i ? percents[i] : 0).round()}%',
                          current: i == current,
                          last: i == titles.length - 1,
                          onTap: () {
                            Navigator.pop(context);
                            onPick(i);
                          },
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// 有历史进度时的「继续 / 从头」
class ReaderResumeSheet extends StatelessWidget {
  const ReaderResumeSheet({
    super.key,
    required this.finished,
    required this.percent,
    required this.position,
    required this.minutes,
    required this.onResume,
    required this.onRestart,
  });

  final bool finished;
  final int percent;

  /// 0 起的块下标（显示时 +1）
  final int position;
  final int minutes;
  final VoidCallback onResume;
  final VoidCallback onRestart;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return ReaderSheetSurface(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: s.accent.withValues(alpha: s.dark ? 0.22 : 0.10),
                  borderRadius: BorderRadius.circular(11),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.history_rounded, size: 18, color: s.accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ReaderSheetTitle(
                  finished ? '这篇你读完了' : '上次读到 $percent%',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            finished
                ? '已经标记读完，已读 $minutes 分钟。要从上次的位置再看一遍吗？'
                : '已读 $minutes 分钟。继续，还是从头开始？',
            style: RfType.meta(s),
          ),
          const SizedBox(height: 16),
          RfPrimaryButton(
            label: finished ? '回到第 ${position + 1} 段' : '继续(第 ${position + 1} 段)',
            icon: Icons.play_arrow_rounded,
            onPressed: onResume,
          ),
          const SizedBox(height: RfGap.xs),
          RfSecondaryButton(
            label: '从头开始',
            icon: Icons.restart_alt_rounded,
            expand: true,
            height: 46,
            onPressed: onRestart,
          ),
        ],
      ),
    );
  }
}

/// 本次收词确认：词条是小签，不再用 Chip 云
class ReaderPickedSheet extends StatelessWidget {
  const ReaderPickedSheet({
    super.key,
    required this.words,
    required this.saveTargetLabel,
    required this.onChangeTarget,
  });

  final List<String> words;
  final String saveTargetLabel;

  /// 改保存位置（页面负责先弹分类/材料名选择器）
  final VoidCallback onChangeTarget;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return ReaderSheetSurface(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ReaderSheetTitle(
            words.isEmpty ? '还没有收词' : '本次收了 ${words.length} 个词',
          ),
          const SizedBox(height: 6),
          if (words.isEmpty)
            Text(
              '点正文里的任意英文单词(或长按选中一段)，底部会弹出'
              '「询问 AI / 收藏进单词本」。收藏时按下面显示的保存位置入库，'
              '并立刻进入复习队列。',
              style: RfType.meta(s),
            )
          else ...<Widget>[
            Text('存到：$saveTargetLabel', style: RfType.meta(s)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final w in words)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: s.surfaceAlt.withValues(alpha: s.dark ? 0.8 : 0.7),
                      borderRadius: BorderRadius.circular(RfRadius.pill),
                      border: Border.all(color: RfGlass.hairline(s)),
                    ),
                    child: Text(w, style: RfType.label(s)),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            RfSecondaryButton(
              label: '改保存位置',
              icon: Icons.drive_file_move_outline,
              expand: true,
              height: 44,
              onPressed: () {
                Navigator.pop(context);
                onChangeTarget();
              },
            ),
            const SizedBox(height: 8),
            Text(
              '注：收词时已即时入库，这里只是让你确认收到了哪些、存到哪儿。',
              style: RfType.metaFaint(s),
            ),
          ],
        ],
      ),
    );
  }
}

/// 翻译弹层：翻译进度 / 增量操作（工具箱「学习 → 翻译」打开）。
///
/// 正文里只留译文本身，没有任何翻译进度条；进度与动作全部在这里；
/// 顶部还有一条 3px 细线做"正在翻译"的轻提示（见页面 build）。
class ReaderTranslationSheet extends StatelessWidget {
  const ReaderTranslationSheet({
    super.key,
    required this.editing,
    required this.done,
    required this.total,
    required this.failed,
    required this.status,
    required this.autoTranslate,
    required this.translateTarget,
    this.progressBar,
    this.lastError,
    required this.onContinueNext,
    required this.onWholeChapter,
    required this.onRetryFailed,
    required this.onToggleOff,
  });

  /// 译文是否显示中
  final bool editing;
  final int done;
  final int total;
  final int failed;

  /// 一行状态（如「已翻 6/8 段 · 点译文可问 AI」）
  final String status;
  final bool autoTranslate;

  /// 翻译实际走的槽位/模型（`DeepseekApiService.targetSummary`）
  final String translateTarget;

  /// 真实进度条（页面用 ProgressStageBar 传进来；不翻时为 null）
  final Widget? progressBar;
  final String? lastError;

  final VoidCallback onContinueNext;
  final VoidCallback onWholeChapter;
  final VoidCallback onRetryFailed;
  final VoidCallback onToggleOff;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final actions = <ReaderActionItem>[
      ReaderActionItem(
        icon: Icons.translate_rounded,
        label: '继续翻后文',
        hint: '当前屏优先',
        onTap: onContinueNext,
      ),
      ReaderActionItem(
        icon: Icons.menu_book_outlined,
        label: '整章(约 20 段)',
        hint: '批量',
        onTap: onWholeChapter,
      ),
      if (failed > 0)
        ReaderActionItem(
          icon: Icons.refresh_rounded,
          label: '重试没翻出来的 $failed 段',
          onTap: onRetryFailed,
        ),
      ReaderActionItem(
        icon: Icons.visibility_off_outlined,
        label: editing ? '关闭译文(已翻的保留)' : '打开译文',
        onTap: onToggleOff,
      ),
    ];
    return ReaderSheetSurface(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const ReaderSheetTitle('逐段翻译'),
              const Spacer(),
              Text(
                editing ? '译文显示中' : '已关闭译文',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: editing ? s.accent : s.inkFaint,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                '$done',
                style: TextStyle(
                  fontSize: 30,
                  height: 1.0,
                  letterSpacing: -1,
                  fontWeight: FontWeight.w900,
                  color: s.accent,
                ),
              ),
              Text(
                ' / $total 段',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                  color: s.accent,
                ),
              ),
              const Spacer(),
              Text(
                '${(total == 0 ? 0 : done / total * 100).round()}%',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: s.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ReaderProgressBar(
            ratio: total == 0 ? 0 : done / total,
          ),
          if (progressBar != null) ...<Widget>[
            const SizedBox(height: 12),
            progressBar!,
          ],
          const SizedBox(height: 12),
          Text(status, style: RfType.meta(s)),
          if (failed > 0) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              lastError == null ? '$failed 段没翻出来' : '最近一次：$lastError',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, height: 1.4, color: s.accent),
            ),
          ],
          if (!autoTranslate) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '随读随翻已暂停(点「继续翻后文」恢复)',
              style: RfType.metaFaint(s),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: s.surfaceAlt.withValues(alpha: s.dark ? 0.7 : 0.55),
              borderRadius: BorderRadius.circular(RfRadius.card),
            ),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < actions.length; i++)
                  ReaderSheetRow(
                    icon: actions[i].icon,
                    title: actions[i].label,
                    trailing: actions[i].hint,
                    last: i == actions.length - 1,
                    onTap: () {
                      Navigator.pop(context);
                      actions[i].onTap();
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '翻译使用：$translateTarget',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RfType.metaFaint(s),
          ),
        ],
      ),
    );
  }
}
