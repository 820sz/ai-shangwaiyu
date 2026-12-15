/// 材料中心 · 频道页的「框架件」（v2.39 重设计）。
///
/// 为什么单独拆出来：`material_channel_screen.dart` 原本 118KB，再把新 UI
/// 全写回去只会更臃肿（也违反"新文件 ≤ 20KB / 大函数按功能拆"）。
/// 这里只放**纯展示件**：不分页、不联网、不读快照，全部状态由页面传入，
/// 预览渲染测试（`test/v239_material_channel_preview_*.dart`）与生产页共用。
///
/// 视觉口径（Lead 已定基调）：
/// - 选中态/强调只用靛青 [V4Skin.accent]（全 App 唯一强调色）；
/// - 分段切换 = 玻璃胶囊 + 靛青实底选中；子分类 = [RfPillButton] 胶囊；
/// - 大标题随内容滚走（[RfPageHeader] 放进滚动区），滚过阈值后由
///   [MaterialChannelCollapsedBar]（真 BackdropFilter 玻璃条）接住标题与动作。
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/material_taxonomy.dart';
import '../../../widgets/rf/rf.dart';

/// 「发现 / 我的」分段切换（玻璃胶囊 + 靛青选中态）。
///
/// 为什么不用 Material `TabBar`：旧页的 TabBar 把下划线塞在固定头里，
/// 和 Rf 的玻璃胶囊语言不是一套；且它无法随滚动收起（L1）。
class MaterialChannelTabs extends StatelessWidget {
  const MaterialChannelTabs({
    super.key,
    required this.index,
    required this.onChanged,
  });

  /// 0 = 发现，1 = 我的
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: RfGlass.decoration(
        s,
        radius: RfRadius.pill,
        shadow: const <BoxShadow>[],
      ),
      child: Row(
        children: <Widget>[
          _segment(s, 0, '发现', Icons.explore_outlined),
          _segment(s, 1, '我的', Icons.bookmark_border_rounded),
        ],
      ),
    );
  }

  Widget _segment(V4Skin s, int i, String label, IconData icon) {
    final bool on = i == index;
    final Color fg = on ? s.onAccent : s.inkSoft;
    return Expanded(
      child: RfTapScale(
        onTap: () => onChanged(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          height: 40,
          alignment: Alignment.center,
          decoration:
              on ? RfGlass.accentDecoration(s, radius: RfRadius.pill) : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: RfType.label(s).copyWith(
                  color: fg,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 子分类筛选：玻璃胶囊（多选；不选 = 整个方向）。
///
/// 放在滚动内容里（L2：筛选条必须和结果在同一个滚动区，不钉死在顶部）。
class MaterialChannelScopeBar extends StatelessWidget {
  const MaterialChannelScopeBar({
    super.key,
    required this.subtopics,
    required this.selected,
    required this.onToggle,
    required this.onClear,
    required this.helper,
    this.locked = false,
  });

  final List<MaterialSubtopic> subtopics;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final VoidCallback onClear;

  /// 一行说明：正常时是"可多选 · 不选 = 整个方向"；检索中提示先别改。
  final String helper;

  /// 检索进行中：胶囊不可点（避免结果串频道）。
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          helper,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: RfType.metaFaint(s),
        ),
        const SizedBox(height: RfGap.xs),
        Opacity(
          opacity: locked ? 0.55 : 1,
          child: Wrap(
            spacing: RfGap.xs,
            runSpacing: RfGap.xs,
            children: <Widget>[
              RfPillButton(
                label: '全部',
                selected: selected.isEmpty,
                onTap: locked ? null : onClear,
              ),
              for (final MaterialSubtopic sub in subtopics)
                RfPillButton(
                  label: sub.label,
                  selected: selected.contains(sub.id),
                  onTap: locked ? null : () => onToggle(sub.id),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 「按需求」方向的范围条：只读需求摘要 + 去设置入口。
///
/// 需求是全局事实源，不在频道页现场编辑（避免两处都能改、说法不一致）。
class MaterialChannelNeedBar extends StatelessWidget {
  const MaterialChannelNeedBar({
    super.key,
    required this.summary,
    required this.isEmpty,
    required this.onSettings,
    this.locked = false,
  });

  final String summary;
  final bool isEmpty;
  final VoidCallback onSettings;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String text = isEmpty
        ? '还没设置需求:默认按「普遍适合中级学习者」去找'
        : '我的需求:$summary';
    return RfCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      radius: 20,
      child: Row(
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              gradient: RfGlass.tileGradient(s, 1),
              borderRadius: BorderRadius.circular(RfRadius.tile),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.tune_rounded, size: 17, color: s.ink),
          ),
          const SizedBox(width: RfGap.sm),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: RfType.meta(s).copyWith(color: s.inkSoft, height: 1.45),
            ),
          ),
          RfTertiaryButton(
            label: '去设置需求',
            icon: Icons.settings_outlined,
            onPressed: locked ? null : onSettings,
          ),
        ],
      ),
    );
  }
}

/// 滚过阈值后接住标题的**迷你玻璃条**（L1）。
///
/// 结构与 `RfPage` 的收起条一致：真 `BackdropFilter` 模糊 + 半透明底 + 1px
/// 细边；不同点是这里的标题显示**当前范围**（`按题材 · 科技`），
/// 右侧保留「改范围」（滚回顶部改子分类）与刷新动作，滚下去也不会迷失。
class MaterialChannelCollapsedBar extends StatelessWidget {
  const MaterialChannelCollapsedBar({
    super.key,
    required this.visible,
    required this.title,
    this.showBack = false,
    this.onBack,
    this.onExpand,
    this.onRefresh,
    this.refreshTooltip,
  });

  final bool visible;

  /// 当前范围摘要（如 `按题材 · 科技` / `按题材 · 整个方向`）
  final String title;
  final bool showBack;
  final VoidCallback? onBack;

  /// 点「改范围」→ 滚回顶部露出子分类胶囊
  final VoidCallback? onExpand;
  final VoidCallback? onRefresh;
  final String? refreshTooltip;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 170),
        curve: Curves.easeOut,
        opacity: visible ? 1 : 0,
        child: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              decoration: BoxDecoration(
                color: s.dark
                    ? s.pageBg.withValues(alpha: 0.74)
                    : Colors.white.withValues(alpha: 0.74),
                border: Border(
                  bottom: BorderSide(color: RfGlass.hairline(s)),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
              child: SafeArea(
                bottom: false,
                child: Row(
                  children: <Widget>[
                    if (showBack) ...<Widget>[
                      RfHeaderAction(
                        icon: Icons.arrow_back_ios_new_rounded,
                        onTap: onBack ?? () => Navigator.of(context).maybePop(),
                        size: 15,
                        dimension: 28,
                        glass: true,
                      ),
                      const SizedBox(width: RfGap.xs),
                    ] else ...<Widget>[
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          gradient: RfGlass.tileGradient(s, 1),
                          borderRadius: BorderRadius.circular(RfRadius.tile),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.filter_alt_outlined,
                          size: 15,
                          color: s.ink,
                        ),
                      ),
                      const SizedBox(width: RfGap.xs),
                    ],
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RfType.sectionTitle(s),
                      ),
                    ),
                    if (onExpand != null)
                      RfTertiaryButton(
                        label: '改范围',
                        icon: Icons.expand_more_rounded,
                        onPressed: onExpand,
                      ),
                    if (onRefresh != null)
                      RfHeaderAction(
                        icon: Icons.refresh_rounded,
                        onTap: onRefresh,
                        tooltip: refreshTooltip,
                        size: 19,
                        dimension: 30,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
