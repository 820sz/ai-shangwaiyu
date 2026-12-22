/// ReadFlow 统一设计系统「Rf」· 弹层 / 空态 / 加载 / 确认
///
/// 交互统一（设计系统 §2.5）：
/// - 选择/筛选 → 底部 sheet（[showRfSheet]：标题 17 w700、右上关闭、底部主按钮）
/// - 确认/危险 → Dialog（[showRfConfirm]：一句问句 + 取消/确认）
/// - 空态 → [RfEmptyState]；加载 → [RfLoading]；出错 → [RfErrorState]
///
/// 不允许页面各自 `showModalBottomSheet` 拼一套——那样圆角/内边距/关闭按钮
/// 每页都不一样，这正是用户说"交互一团乱"的来源。
library;

import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import '../big_fish_mascot.dart';
import 'rf_buttons.dart';
import 'rf_tokens.dart';

/// 统一底部 sheet。
///
/// ```dart
/// await showRfSheet<void>(
///   context: context,
///   title: '选择口音',
///   body: (ctx) => Column(children: [...]),
///   primaryLabel: '保存',
///   onPrimary: () => Navigator.pop(context),
/// );
/// ```
Future<T?> showRfSheet<T>({
  required BuildContext context,
  required String title,
  required WidgetBuilder body,
  String? subtitle,
  String? primaryLabel,
  VoidCallback? onPrimary,
  bool showClose = true,
  bool scrollable = true,
  bool expand = false,
  EdgeInsets padding = const EdgeInsets.fromLTRB(16, 0, 16, 16),
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (BuildContext ctx) {
      final V4Skin s = V4Skin.of(ctx);
      final double maxH = MediaQuery.of(ctx).size.height * 0.82;
      final Widget content = body(ctx);
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Container(
          decoration: BoxDecoration(
            color: s.surface,
            borderRadius: RfRadius.sheetR,
            border: Border.all(color: RfGlass.hairline(s)),
          ),
          child: Column(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            children: <Widget>[
              // 抓手
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 6),
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: s.inkFaint.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 12, 8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: RfType.sectionTitle(s).copyWith(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (subtitle != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: RfType.meta(s),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (showClose)
                      RfHeaderAction(
                        icon: Icons.close_rounded,
                        size: 18,
                        onTap: () => Navigator.of(ctx).maybePop(),
                      ),
                  ],
                ),
              ),
              Flexible(
                child: scrollable
                    ? SingleChildScrollView(
                        padding: padding,
                        child: content,
                      )
                    : Padding(padding: padding, child: content),
              ),
              if (primaryLabel != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: RfPrimaryButton(
                    label: primaryLabel,
                    onPressed: onPrimary ?? () => Navigator.of(ctx).maybePop(),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// 统一确认框：一句问句 + 取消/确认；危险操作用 [danger]。
Future<bool> showRfConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = '确认',
  String cancelLabel = '取消',
  bool danger = false,
}) async {
  final bool? ok = await showDialog<bool>(
    context: context,
    builder: (BuildContext ctx) {
      final V4Skin s = V4Skin.of(ctx);
      return AlertDialog(
        backgroundColor: s.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RfRadius.sheet),
        ),
        title: Text(title, style: RfType.sectionTitle(s)),
        content: message == null
            ? null
            : Text(message, style: RfType.body(s).copyWith(fontSize: 13.5)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(cancelLabel, style: RfType.label(s)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              confirmLabel,
              style: RfType.label(s).copyWith(
                color: danger ? rfDanger(ctx) : s.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      );
    },
  );
  return ok ?? false;
}

/// 统一空态：一个图标 + 一句主文案 + 一句提示 + 可选动作。
class RfEmptyState extends StatelessWidget {
  const RfEmptyState({
    super.key,
    required this.title,
    this.hint,
    this.icon = Icons.inbox_outlined,
    this.action,
    this.compact = false,
  });

  final String title;
  final String? hint;
  final IconData icon;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final bool fish = s.flavor == V4Flavor.fish;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 24,
          vertical: compact ? 20 : 40,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // 大肥鱼主题：空态换成探头小肥鱼（compact 换鲸鱼小标志），
            // 别的主题保留原来的图标块。空态本来就是留白，不放更大图不挤内容。
            if (fish)
              ExcludeSemantics(
                child: BigFishArtImage(
                  asset: compact ? BigFishArt.whaleMark : BigFishArt.peek,
                  height: compact ? 24 : 62,
                ),
              )
            else
              Container(
                width: compact ? 44 : 56,
                height: compact ? 44 : 56,
                decoration: BoxDecoration(
                  gradient: RfGlass.tileGradient(s, 3),
                  borderRadius: BorderRadius.circular(RfRadius.tile + 4),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: compact ? 20 : 24, color: s.inkSoft),
              ),
            const SizedBox(height: RfGap.sm),
            Text(
              title,
              textAlign: TextAlign.center,
              style: RfType.rowTitle(s),
            ),
            if (hint != null) ...<Widget>[
              const SizedBox(height: RfGap.xxs),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: RfType.meta(s),
              ),
            ],
            if (action != null) ...<Widget>[
              const SizedBox(height: RfGap.sm),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// 统一加载态（骨架屏太贵，先用一处克制的转圈 + 文案）。
class RfLoading extends StatelessWidget {
  const RfLoading({super.key, this.label = '正在准备…'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final bool fish = s.flavor == V4Flavor.fish;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (fish)
              ExcludeSemantics(
                child: BigFishArtImage(
                  asset: BigFishArt.think,
                  height: 46,
                ),
              )
            else
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  valueColor: AlwaysStoppedAnimation<Color>(s.accent),
                ),
              ),
            const SizedBox(height: RfGap.sm),
            Text(label, style: RfType.meta(s)),
          ],
        ),
      ),
    );
  }
}

/// 统一错误态：一句人话 + 重试。
class RfErrorState extends StatelessWidget {
  const RfErrorState({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = '重试',
  });

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return RfEmptyState(
      icon: Icons.error_outline_rounded,
      title: message,
      hint: '不是你的问题，可以再试一次',
      action: onRetry == null
          ? null
          : RfSecondaryButton(label: retryLabel, onPressed: onRetry),
    );
  }
}

/// 信息条（页面顶部/卡片内的一句提示）：左细条 + 文案，不抢主行动。
class RfNotice extends StatelessWidget {
  const RfNotice({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.tintIndex = 3,
  });

  final String text;
  final IconData icon;
  final int tintIndex;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          s.pastelAt(tintIndex).first.withValues(alpha: 0.45),
          s.surface,
        ),
        borderRadius: BorderRadius.circular(RfRadius.control),
        border: Border.all(color: RfGlass.hairline(s)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 15, color: s.inkSoft),
          const SizedBox(width: RfGap.xs),
          Expanded(
            child: Text(text, style: RfType.meta(s).copyWith(height: 1.5)),
          ),
        ],
      ),
    );
  }
}
