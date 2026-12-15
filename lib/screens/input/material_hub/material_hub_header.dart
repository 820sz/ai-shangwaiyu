/// 材料中心首页（全局）的**统一页头 + 紧凑玻璃条**（v2.39 重设计）。
///
/// 为什么单独拆：
/// - 大头部是滚动内容的一部分（DESIGN-PITFALLS L1），下滑会滚走；滚过阈值后顶部
///   浮出迷你玻璃条接住「材料中心」标题 + 两个动作 —— 和 `RfPage` 的收起行为同一套；
/// - 页头用全 App 统一的 [RfPageHeader]（日期 eyebrow + 28 标题 + 需求摘要 + 玻璃动作），
///   不再自己画果冻渐变圆角头；
/// - 单独成文件后首页 UI 代码能压进 20KB、真实渲染测试也能直接拼出"滚动后"状态。
library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/material_daily.dart' show materialDailyDateLine;
import '../../../services/material_need.dart';
import '../../../widgets/rf/rf.dart';

/// 材料中心大头部：日期 eyebrow + 「材料中心」+ 需求摘要 + 编辑需求 / 导入两个动作。
class MaterialHubHeader extends StatelessWidget {
  final MaterialNeed need;
  final DateTime now;
  final VoidCallback onBack;

  /// 编辑需求 / 找材料（进「找材料」页，需求在那一页里改）。
  final VoidCallback onOpenNeed;

  /// 导入材料（相机/相册/粘贴/文件/链接）。
  final VoidCallback onImport;

  const MaterialHubHeader({
    super.key,
    required this.need,
    required this.now,
    required this.onBack,
    required this.onOpenNeed,
    required this.onImport,
  });

  @override
  Widget build(BuildContext context) {
    return RfPageHeader(
      eyebrow: materialDailyDateLine(now),
      title: '材料中心',
      subtitle: need.isEmpty ? '选一篇，今天就读它' : need.summary,
      showBack: true,
      onBack: onBack,
      actions: <Widget>[
        RfHeaderAction(
          icon: Icons.tune_rounded,
          glass: true,
          tooltip: '编辑需求',
          onTap: onOpenNeed,
        ),
        RfHeaderAction(
          icon: Icons.add_rounded,
          glass: true,
          tooltip: '导入材料',
          onTap: onImport,
        ),
      ],
    );
  }
}

/// 滚过阈值后浮在顶部的迷你玻璃条：真模糊 + 半透明底 + 1px 细线（V1），
/// 接住「材料中心」标题 + 返回 / 编辑需求 / 导入。
class MaterialHubCompactBar extends StatelessWidget {
  final bool visible;
  final VoidCallback onBack;
  final VoidCallback onOpenNeed;
  final VoidCallback onImport;

  const MaterialHubCompactBar({
    super.key,
    required this.visible,
    required this.onBack,
    required this.onOpenNeed,
    required this.onImport,
  });

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: ClipRect(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              decoration: BoxDecoration(
                color: s.dark
                    ? s.pageBg.withValues(alpha: 0.72)
                    : Colors.white.withValues(alpha: 0.72),
                border: Border(bottom: BorderSide(color: RfGlass.hairline(s))),
              ),
              child: SafeArea(
                bottom: false,
                child: Row(
                  children: <Widget>[
                    RfHeaderAction(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: onBack,
                      size: 16,
                      dimension: 30,
                      glass: true,
                    ),
                    const SizedBox(width: RfGap.xs),
                    Expanded(
                      child: Text(
                        '材料中心',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RfType.rowTitle(s).copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    RfHeaderAction(
                      icon: Icons.tune_rounded,
                      onTap: onOpenNeed,
                      size: 17,
                      dimension: 30,
                      glass: true,
                      tooltip: '编辑需求',
                    ),
                    const SizedBox(width: RfGap.xs),
                    RfHeaderAction(
                      icon: Icons.add_rounded,
                      onTap: onImport,
                      size: 18,
                      dimension: 30,
                      glass: true,
                      tooltip: '导入材料',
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
