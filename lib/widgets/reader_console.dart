import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../config/v4_theme.dart';
import 'reader_progress.dart';
import 'reader_sheets.dart';
import 'rf/rf.dart';

/// 阅读器 v2.39「工具箱」——方案稿 `reader-style-C-toolbox-*.png`。
///
/// 用户 2026-12-15：「工具箱是必须要保留的，只是说优化每个阅读器工具的定位、
/// 使用方式、交互」。旧 C 方案把它藏在"上滑"里、叫「阅读控制台」；现在：
///
/// - 工具坞最右 **工具箱** 一格直接打开（上滑仍是快捷方式）；
/// - 内容是**四组**，从上到下按使用频率：
///   1. 进度：大数字 + 第 N 段 / 共 M 段 + 「继续阅读」主按钮 + 进度条；
///   2. 学习（三宫格）：翻译 / 追问 / 收词 —— 与工具坞重复是为了"从工具箱里也能一步到"；
///   3. 阅读设置（列表行 + 当前值）：字号与行距 / 模型与思考档 / 丰富形式 / 导出·听写·读完；
///   4. 目录：当前第 X / 共 N 节 + 「全部 N 节」（点开完整目录）。
/// - 顶部：标题「工具箱」+ 已收词数角标 + 书架开关 + 收起。
///
/// 为什么所有字段都由外面传一个 [ReaderConsoleData] 进来：这段 UI 是纯展示，
/// 页面里 3000 行的业务状态不需要知道工具箱长什么样；渲染测试也就能用假数据
/// 把生产组件真跑一遍（见 `test/reader_c_render_test.dart`）。
class ReaderConsoleData {
  const ReaderConsoleData({
    required this.progress,
    required this.currentUnit,
    required this.totalUnits,
    required this.currentChunk,
    required this.chunkTitles,
    required this.chunkPercents,
    required this.translationDone,
    required this.translationTotal,
    required this.showTranslation,
    required this.pickedCount,
    required this.finished,
    required this.onShelf,
    this.showShelf = true,
    required this.fontLabel,
    required this.modelLabel,
    required this.hasRichForms,
    required this.onToggleTranslation,
    required this.onFollowUp,
    required this.onSavePicked,
    required this.onToggleShelf,
    required this.onJumpChunk,
    required this.onOpenFullToc,
    required this.onOpenSettings,
    required this.onOpenModel,
    required this.onOpenRichForms,
    required this.onOpenMaterialActions,
  });

  /// 阅读进度 0~1（只重建进度卡里的数字与线）
  final ValueListenable<double> progress;

  /// 当前第几段（0 起 → 显示时 +1）
  final int currentUnit;
  final int totalUnits;

  /// 当前第几节（0 起）
  final int currentChunk;
  final List<String> chunkTitles;
  final List<double> chunkPercents;

  final int translationDone;
  final int translationTotal;
  final bool showTranslation;
  final int pickedCount;
  final bool finished;
  final bool onShelf;

  /// 书架入口（v2.42）：听力稿影子材料不进材料库/书架 → 传 false 隐藏星标。
  final bool showShelf;

  /// 「18 号 · 标准」
  final String fontLabel;

  /// 「deepseek-chat · 标准」
  final String modelLabel;
  final bool hasRichForms;

  final VoidCallback onToggleTranslation;
  final VoidCallback onFollowUp;
  final VoidCallback onSavePicked;
  final VoidCallback onToggleShelf;
  final void Function(int index) onJumpChunk;
  final VoidCallback onOpenFullToc;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenModel;
  final VoidCallback onOpenRichForms;
  final VoidCallback onOpenMaterialActions;
}

class ReaderConsoleSheet extends StatelessWidget {
  const ReaderConsoleSheet({super.key, required this.data});

  final ReaderConsoleData data;

  /// 工具箱最高高度（设计稿 560~640px）
  static const double maxHeight = 640;

  void _closeThen(BuildContext context, VoidCallback action) {
    Navigator.pop(context);
    action();
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final h = MediaQuery.of(context).size.height;
    final titles = data.chunkTitles;
    final count = titles.length;
    final currentSection =
        count == 0 ? 0 : data.currentChunk.clamp(0, count - 1) + 1;
    return ReaderSheetSurface(
      maxHeight: math.min(maxHeight, h * 0.9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // ── 头部：标题 + 已收词数角标 + 书架开关 + 收起 ──
          Row(
            children: <Widget>[
              const ReaderSheetTitle('工具箱'),
              const Spacer(),
              if (data.pickedCount > 0) ...<Widget>[
                RfTag(label: '已收 ${data.pickedCount} 词', tintIndex: 1),
                const SizedBox(width: 6),
              ],
              if (data.showShelf)
                RfHeaderAction(
                  key: const ValueKey<String>('reader-console-shelf'),
                  icon: data.onShelf
                      ? Icons.collections_bookmark_rounded
                      : Icons.collections_bookmark_outlined,
                  tooltip: data.onShelf ? '已在书架上(点一下移出)' : '加入书架',
                  size: 20,
                  dimension: 32,
                  color: data.onShelf ? s.accent : s.inkSoft,
                  onTap: () => _closeThen(context, data.onToggleShelf),
                ),
              RfHeaderAction(
                key: const ValueKey<String>('reader-console-close'),
                icon: Icons.keyboard_arrow_down_rounded,
                tooltip: '收起',
                size: 23,
                dimension: 32,
                color: s.inkFaint,
                onTap: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _progressCard(context, s),
          // ── 学习三宫格 ──
          const ReaderSheetLabel('学习'),
          Row(
            children: <Widget>[
              Expanded(
                child: RfGridTile(
                  key: const ValueKey<String>('reader-console-translate'),
                  title: '翻译',
                  subtitle: data.showTranslation
                      ? '已翻 ${data.translationDone}/${data.translationTotal} 段'
                      : '逐段中英对照',
                  icon: Icons.translate_rounded,
                  tintIndex: 1,
                  selected: data.showTranslation,
                  onTap: () =>
                      _closeThen(context, data.onToggleTranslation),
                ),
              ),
              const SizedBox(width: RfGap.xs),
              Expanded(
                child: RfGridTile(
                  key: const ValueKey<String>('reader-console-followup'),
                  title: '追问',
                  subtitle: '带原文追问',
                  icon: Icons.chat_bubble_outline_rounded,
                  tintIndex: 3,
                  onTap: () => _closeThen(context, data.onFollowUp),
                ),
              ),
              const SizedBox(width: RfGap.xs),
              Expanded(
                child: RfGridTile(
                  key: const ValueKey<String>('reader-console-picked'),
                  title: '收词',
                  subtitle: data.pickedCount > 0
                      ? '本次 ${data.pickedCount} 个'
                      : '点词即收',
                  icon: Icons.bookmark_add_outlined,
                  tintIndex: 0,
                  onTap: () => _closeThen(context, data.onSavePicked),
                ),
              ),
            ],
          ),
          // ── 阅读设置（列表行 + 当前值）──
          const ReaderSheetLabel('阅读设置'),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: s.surfaceAlt.withValues(alpha: s.dark ? 0.7 : 0.55),
              borderRadius: BorderRadius.circular(RfRadius.card),
            ),
            child: Column(
              children: <Widget>[
                ReaderSheetRow(
                  key: const ValueKey<String>('reader-console-settings'),
                  icon: Icons.text_fields_rounded,
                  title: '字号与行距',
                  trailing: data.fontLabel,
                  onTap: () => _closeThen(context, data.onOpenSettings),
                ),
                ReaderSheetRow(
                  key: const ValueKey<String>('reader-console-model'),
                  icon: Icons.auto_awesome_rounded,
                  title: '模型与思考档',
                  trailing: data.modelLabel,
                  onTap: () => _closeThen(context, data.onOpenModel),
                ),
                if (data.hasRichForms)
                  ReaderSheetRow(
                    key: const ValueKey<String>('reader-console-rich'),
                    icon: Icons.widgets_outlined,
                    title: '丰富形式',
                    trailing: '表格 / 导图 / 时间线',
                    onTap: () => _closeThen(context, data.onOpenRichForms),
                  ),
                ReaderSheetRow(
                  key: const ValueKey<String>('reader-console-material'),
                  icon: Icons.ios_share_rounded,
                  title: data.finished ? '导出 / 听写（已读完）' : '导出 / 听写 / 读完',
                  trailing: 'Markdown',
                  last: true,
                  onTap: () =>
                      _closeThen(context, data.onOpenMaterialActions),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // ── 目录：当前节 + 全部 N 节 ──
          RfTapScale(
            key: const ValueKey<String>('reader-console-toc'),
            onTap: () => _closeThen(context, data.onOpenFullToc),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Row(
                children: <Widget>[
                  Icon(Icons.menu_book_rounded, size: 16, color: s.inkSoft),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      count == 0
                          ? '目录 · 暂无分节'
                          : '目录 · 当前第 $currentSection 节 / 共 $count 节',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: s.inkSoft,
                      ),
                    ),
                  ),
                  if (count > 0) ...<Widget>[
                    Text(
                      '全部 $count 节',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: s.accent,
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        size: 16, color: s.accent),
                  ] else
                    Icon(Icons.chevron_right_rounded,
                        size: 16, color: s.inkFaint),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 组 1 · 进度卡：大数字 + 第 N 段 / 共 M 段 + 继续阅读 + 进度条
  Widget _progressCard(BuildContext context, V4Skin s) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: s.surfaceAlt.withValues(alpha: s.dark ? 0.75 : 0.8),
        borderRadius: BorderRadius.circular(18),
      ),
      child: ValueListenableBuilder<double>(
        valueListenable: data.progress,
        builder: (_, raw, _) {
          final ratio = raw.clamp(0.0, 1.0);
          final pct = (ratio * 100).round();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Text(
                            '$pct',
                            key: const ValueKey<String>(
                              'reader-console-percent',
                            ),
                            style: TextStyle(
                              fontSize: 26,
                              height: 1.0,
                              letterSpacing: -0.8,
                              fontWeight: FontWeight.w900,
                              color: s.accent,
                            ),
                          ),
                          Text(
                            '%',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.5,
                              fontWeight: FontWeight.w800,
                              color: s.accent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '第 ${(data.currentUnit + 1).clamp(1, math.max(1, data.totalUnits))} 段'
                        ' / 共 ${data.totalUnits} 段',
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.3,
                          color: s.inkSoft,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  SizedBox(
                    width: 108,
                    height: 38,
                    child: RfPrimaryButton(
                      key: const ValueKey<String>('reader-console-continue'),
                      label: '继续阅读',
                      height: 38,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ReaderProgressBar(ratio: ratio, height: 4),
            ],
          );
        },
      ),
    );
  }
}
