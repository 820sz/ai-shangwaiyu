import 'package:flutter/material.dart';

import '../../../widgets/graphics/graphics.dart';
import '../../../widgets/rf/rf.dart';

/// 输出四阶里的一阶（v2.32 统一成 Rf 的一格）。
///
/// 用户 2026-11-01：
/// > "四阶写作阶梯这个不错,不过不要搞成'只有写词过了才写句'这种死人逻辑,
/// >  而是并行逻辑,因为每个人的需求基础想法不一样。"
/// 用户 2026-12-13 投诉"输出纯为应试而生"，所以 v2.32 把四阶从"四个平级功能卡"
/// 改成**一条难度阶梯**：
/// - 每格标出自己处在第几级（[levelLabel]：i+0 → i+3），四格并排就能看出"段位在涨"；
/// - 每格的副标写"练什么"，不是题型清单；
/// - 卡片本体走 [RfGridTile]（全 App 同一套宫格），不再自己画渐变/阴影。
///
/// [progress]/[indexLabel] 是 v2.31 及更早的调用参数，保留只为不打断旧调用点；
/// v2.32 起"练了多少题"由首页在网格下方汇总一行（同一行数字只出现一次，不在四格
/// 里各写一遍，那会变成四块小广告）。
class OutputTierCard extends StatelessWidget {
  final OutputTierArt tier;

  /// 阶名(写词 / 写句 / 写段 / 写篇)
  final String title;

  /// 一句话说明练什么
  final String subtitle;

  /// 旧版：单阶进度摘要（v2.32 已改由首页汇总，保留参数兼容旧调用）
  final String? progress;

  /// 旧版：阶位编号（01~04）
  final String indexLabel;

  /// 难度级别标签（i+0 / i+1 / i+2 / i+3）
  final String levelLabel;

  /// false = 该阶题源还在做（整体压暗，不装作能用）
  final bool available;

  final VoidCallback? onTap;

  const OutputTierCard({
    super.key,
    required this.tier,
    required this.title,
    required this.subtitle,
    this.progress,
    this.indexLabel = '',
    this.levelLabel = '',
    this.available = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final String tag = levelLabel.isNotEmpty ? levelLabel : indexLabel;
    return Opacity(
      opacity: available ? 1 : 0.72,
      child: RfGridTile(
        icon: outputTierIcon(tier),
        tintIndex: tier.index,
        title: title,
        subtitle: subtitle,
        trailing: tag.isEmpty
            ? null
            : RfTag(label: tag, tintIndex: tier.index),
        onTap: onTap,
      ),
    );
  }
}

/// 四阶的图标（同一套线性图标，不用四个彩色海报）。
IconData outputTierIcon(OutputTierArt tier) => switch (tier) {
      OutputTierArt.word => Icons.spellcheck_rounded,
      OutputTierArt.sentence => Icons.translate_rounded,
      OutputTierArt.paragraph => Icons.format_align_left_rounded,
      OutputTierArt.essay => Icons.article_outlined,
    };

/// 四阶的固定顺序(界面/文案唯一事实源)。
///
/// 顺序只决定"阶梯怎么排"，不决定"用户先做哪个"——四阶并行，没有解锁锁链。
/// [level] 就是用户能看见的升级路径：i+0 写词 → i+1 写句 → i+2 写段 → i+3 写篇。
const List<
    ({
      OutputTierArt tier,
      String title,
      String subtitle,
      String level,
    })> outputTierCatalog = [
  (
    tier: OutputTierArt.word,
    title: '写词',
    subtitle: '认词 / 拼写 / 听写',
    level: 'i+0',
  ),
  (
    tier: OutputTierArt.sentence,
    title: '写句',
    subtitle: '中译英回译，把句子写对',
    level: 'i+1',
  ),
  (
    tier: OutputTierArt.paragraph,
    title: '写段',
    subtitle: '摘要 / 续写 / 观点段',
    level: 'i+2',
  ),
  (
    tier: OutputTierArt.essay,
    title: '写篇',
    subtitle: '按材料写一篇，按 rubric 批改',
    level: 'i+3',
  ),
];
