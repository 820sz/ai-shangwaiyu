/// 材料中心首页的**纯展示层**（v2.39 重设计；不碰 Provider/数据库/网络）。
///
/// 为什么单独拆:这样"真实屏幕渲染"测试可以直接给这个 widget 喂假数据出图，
/// 数据加载/导航都在 `MaterialCenterScreen`(material_center_screen.dart)。
///
/// 2026-12-16 重设计（用户原话：「材料中心全局 UI …重新设计（按 Rf 设计系统，
/// 先出真实渲染图再实施）」「每日精读不更新、没有发布时间」）：
/// - 大头部由页面层传入（`header`，`MaterialHubHeader`，是滚动内容的一部分，L1）；
/// - 今日精读是唯一 Hero 级视觉（`MaterialHubDailySection` 的一张玻璃大卡）：
///   当日日期 + 更新于 HH:mm、来源 · 发布时间 / 最近活动、开始阅读 + 换一篇 + 原文 +
///   不感兴趣；左右箭头/页码/长按预览都保留；
/// - 找材料一行入口 → 三个方向（2 列 tile + 1 宽卡）→ 书架/材料库资源卡 →
///   恢复已隐藏低调一行；
/// - 所有交互回调/参数语义与旧版保持一致（页面层仍负责数据、记账与导航）。
///
/// 拆出去的件：`material_hub_header.dart`（页头/紧凑条）、`material_hub_daily.dart`
/// （今日精读 + 长按预览）、`material_hub_sections.dart`（方向/资源/恢复）。
library;

import 'package:flutter/material.dart';

import '../../../services/material_daily.dart';
import '../../../services/material_need.dart';
import '../../../services/material_taxonomy.dart';
import '../../../widgets/big_fish_mascot.dart';
import '../../../widgets/rf/rf.dart';
import 'material_hub_daily.dart';
import 'material_hub_sections.dart';

// 旧调用点（测试/其它页面）一直从本文件 import `MaterialHubDaily`；类已挪到数据层
// `services/material_daily.dart`，这里再导出，保持 import 路径不变。
export '../../../services/material_daily.dart' show MaterialHubDaily;

class MaterialHubHomeView extends StatelessWidget {
  final List<MaterialHubDaily> daily;
  final MaterialNeed need;
  final int libraryCount;
  final int bookshelfCount;
  final bool loadingDaily;

  /// 上次成功拉取公开源的时间（显示"更新于 HH:mm" / "上次更新 · HH:mm"）。
  final DateTime? updatedAt;

  /// 当前内容是否已过期/来自失败后的旧缓存（如实显示"上次更新"）。
  final bool dailyStale;

  /// 测试/预览注入"现在"；null = `DateTime.now()`。
  final DateTime? now;

  /// 由材料中心传入的"大头部" —— 放进滚动列表里,下滑时自然滚走。
  final Widget? header;

  final ValueChanged<MaterialHubDaily> onOpenDaily;
  final ValueChanged<MaterialHubDaily>? onOpenOriginal;
  final VoidCallback onShuffleDaily;

  /// 点「不感兴趣」:由页面层记账并让这张卡立刻消失(setState)。
  ///
  /// 为 null 时**不显示**这个入口 —— 渲染测试/纯展示用法不该出现点不动的按钮。
  final ValueChanged<MaterialHubDaily>? onHideDaily;

  /// 「不感兴趣」账本里已有多少条(为 0 不显示恢复入口)。
  final int hiddenCount;

  /// 「恢复已隐藏的材料(N 条)」:页面层清空账本后重排首屏。
  final VoidCallback? onRestoreHidden;

  final VoidCallback onOpenNeed;
  final void Function(MaterialDirectionDef) onOpenDirection;
  final VoidCallback onOpenLibrary;
  final VoidCallback? onOpenBookshelf;
  final ValueChanged<double>? onScrollOffset;

  const MaterialHubHomeView({
    super.key,
    required this.daily,
    required this.need,
    required this.libraryCount,
    this.bookshelfCount = 0,
    required this.onOpenDaily,
    required this.onShuffleDaily,
    required this.onOpenNeed,
    required this.onOpenDirection,
    required this.onOpenLibrary,
    this.header,
    this.onHideDaily,
    this.hiddenCount = 0,
    this.onRestoreHidden,
    this.onOpenBookshelf,
    this.onOpenOriginal,
    this.onScrollOffset,
    this.loadingDaily = false,
    this.updatedAt,
    this.dailyStale = false,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final DateTime current = now ?? DateTime.now();
    return NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification n) {
        // v2.40 修：只认**外层纵向列表**的滚动。今日精读轮播是 PageView（横向，
        // depth=1），横滑它会冒泡出 ScrollUpdateNotification —— 不滤掉的话
        // 翻一张轮播就会把顶部大页头收走（紧凑条误出现，实测于 v240 page2 实图）。
        if (n.depth != 0) return false;
        if (n is ScrollUpdateNotification || n is ScrollEndNotification) {
          onScrollOffset?.call(n.metrics.pixels);
        }
        return false;
      },
      child: ListView(
        padding: EdgeInsets.zero,
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          ?header,
          Padding(
            padding: const EdgeInsets.fromLTRB(
                RfGap.md, RfGap.xxs, RfGap.md, RfGap.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                MaterialHubDailySection(
                  daily: daily,
                  now: current,
                  updatedAt: updatedAt,
                  loading: loadingDaily,
                  stale: dailyStale,
                  onOpenDaily: onOpenDaily,
                  onOpenOriginal: onOpenOriginal,
                  onHideDaily: onHideDaily,
                  onShuffleDaily: onShuffleDaily,
                  onOpenNeed: onOpenNeed,
                ),
                const SizedBox(height: RfGap.lg),
                MaterialFindRow(onTap: onOpenNeed),
                RfSectionTitle(
                  index: '02',
                  title: '按方向找',
                  action: const BigFishSectionPeek(height: 34),
                  padding: const EdgeInsets.only(top: RfGap.lg, bottom: RfGap.xs),
                ),
                MaterialDirectionGrid(onOpenDirection: onOpenDirection),
                RfSectionTitle(
                  index: '03',
                  title: '我的材料',
                  padding: const EdgeInsets.only(top: RfGap.lg, bottom: RfGap.xs),
                ),
                MaterialResourceRow(
                  bookshelfCount: bookshelfCount,
                  libraryCount: libraryCount,
                  onOpenBookshelf: onOpenBookshelf ?? () {},
                  onOpenLibrary: onOpenLibrary,
                ),
                // 「恢复已隐藏」:可逆的出口。只有在真的隐藏过东西时才出现,
                // 不占常驻高度,也不会让用户以为"删掉的永远回不来"。
                if (hiddenCount > 0 && onRestoreHidden != null) ...<Widget>[
                  const SizedBox(height: RfGap.sm),
                  MaterialRestoreRow(count: hiddenCount, onRestore: onRestoreHidden!),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
