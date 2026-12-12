/// ReadFlow 统一设计系统「Rf」· 按钮与页头动作
///
/// 按钮只允许 3 层（设计系统 §2.4），每屏主按钮 ≤1：
/// - [RfPrimaryButton]  主行动：渐变底、48 高、圆角 14，整宽（"继续读"/"开始做"/"生成"）
/// - [RfSecondaryButton] 次要动作：柔面描边、40 高，可并排 2 个（"标记完成"/"今天跳过"）
/// - [RfTertiaryButton]  低频文字链：32 高（"编辑标题"）
///
/// 禁止：3 个以上整宽同等按钮竖排、动作写进标题、同一动作两个入口。
library;

import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import 'rf_tokens.dart';

/// 主行动按钮：渐变底 + 高光，每屏只放 1 个。
class RfPrimaryButton extends StatelessWidget {
  const RfPrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expand = true,
    this.height = 48,
    this.loading = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// 是否整宽（默认整宽：主行动就该占满）
  final bool expand;

  final double height;
  final bool loading;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final bool active = enabled && !loading && onPressed != null;
    final Widget content = loading
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(s.onAccent),
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 18, color: s.onAccent),
                const SizedBox(width: RfGap.xs),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.label(s).copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: s.onAccent,
                  ),
                ),
              ),
            ],
          );
    return Opacity(
      opacity: active ? 1 : 0.45,
      child: RfTapScale(
        onTap: active ? onPressed : null,
        child: Container(
          height: height,
          width: expand ? double.infinity : null,
          padding: expand ? null : const EdgeInsets.symmetric(horizontal: 20),
          alignment: Alignment.center,
          decoration: RfGlass.accentDecoration(s),
          child: content,
        ),
      ),
    );
  }
}

/// 次要动作按钮：柔面 + 细边，高 40，可与另一个并排。
class RfSecondaryButton extends StatelessWidget {
  const RfSecondaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.expand = false,
    this.height = 40,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool expand;
  final double height;

  /// 危险操作（删除/清空）——低饱和红，不用大面积
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Color text = danger ? rfDanger(context) : s.ink;
    final bool active = onPressed != null;
    return Opacity(
      opacity: active ? 1 : 0.45,
      child: RfTapScale(
        onTap: active ? onPressed : null,
        child: Container(
          height: height,
          width: expand ? double.infinity : null,
          padding: expand ? null : const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: s.surfaceAlt.withValues(alpha: s.dark ? 0.9 : 0.75),
            borderRadius: BorderRadius.circular(RfRadius.control),
            border: Border.all(color: RfGlass.hairline(s)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 16, color: text),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.label(s).copyWith(
                    color: text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 低频文字链（"编辑标题"/"换一个"）：32 高，不占视觉重量。
class RfTertiaryButton extends StatelessWidget {
  const RfTertiaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.color,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Color c = color ?? s.accent;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        foregroundColor: c,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 15, color: c),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: RfType.label(s).copyWith(color: c, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}

/// 页头右侧的圆形玻璃动作按钮（最多 2 个）。
///
/// [glass] 为 true 时自带玻璃底盘（页头里用），false 时是裸图标（卡片角上用）。
class RfHeaderAction extends StatelessWidget {
  const RfHeaderAction({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.size = 20,
    this.dimension = 34,
    this.glass = false,
    this.color,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final double dimension;
  final bool glass;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Widget inner = glass
        ? Container(
            width: dimension + 6,
            height: dimension + 6,
            decoration: BoxDecoration(
              color: s.glass,
              shape: BoxShape.circle,
              border: Border.all(color: RfGlass.edge(s)),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: size, color: color ?? s.ink),
          )
        : SizedBox(
            width: dimension,
            height: dimension,
            child: Icon(icon, size: size, color: color ?? s.ink),
          );
    final Widget tappable = RfTapScale(onTap: onTap, child: inner);
    return tooltip == null ? tappable : Tooltip(message: tooltip!, child: tappable);
  }
}

/// 胶囊标签按钮（筛选/切换用）：选中 = 强调色实底。
class RfPillButton extends StatelessWidget {
  const RfPillButton({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Color fg = selected ? s.onAccent : s.ink;
    return RfTapScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          gradient: selected ? s.accentFill : null,
          color: selected ? null : s.surfaceAlt.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(RfRadius.pill),
          border: Border.all(
            color: selected ? Colors.transparent : RfGlass.hairline(s),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: RfType.label(s).copyWith(
                color: fg,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
