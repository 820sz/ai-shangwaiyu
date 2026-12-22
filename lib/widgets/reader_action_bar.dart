import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../config/v4_theme.dart';
import 'big_fish_mascot.dart';
import 'reader_progress.dart';
import 'rf/rf.dart';

/// 阅读器 v2.39 的**悬浮玻璃工具坞**（方案稿 `reader-style-A/B-*.png`）。
///
/// 用户 2026-12-15：「工具箱是必须要保留的，只是说优化每个阅读器工具的定位、
/// 使用方式、交互」→ 高频工具从二级控制台提到常驻工具坞，低频工具留在工具箱：
///
/// ```
/// ─────────── 3px 进度线(靛青) ───────────
///  翻译   追问   收词   目录 │ 工具箱
/// ```
///
/// - 5 格全部 1 次点击可达；选中态（翻译开着）= 靛青淡底 + 靛青字；
/// - 上滑工具坞仍是打开工具箱的快捷方式（隐式手势保留，但不再是唯一入口）；
/// - 高度约 68px + 底部安全区，正文可视高度 ≥ 屏高 65%；
/// - 全部颜色/圆角/玻璃来自 `V4Skin` / `RfGlass`，换主题不改布局。
class ReaderToolDock extends StatefulWidget {
  const ReaderToolDock({
    super.key,
    required this.progress,
    required this.showTranslation,
    required this.onToggleTranslation,
    required this.onFollowUp,
    required this.onPicked,
    required this.onOpenToc,
    required this.onOpenToolbox,
    this.onSwipeUp,
    this.bottomInset = 0,
  });

  /// 阅读进度(0~1)，只重建工具坞顶边的 3px 线
  final ValueListenable<double> progress;

  /// 译文是否显示中（翻译格高亮）
  final bool showTranslation;

  final VoidCallback onToggleTranslation;
  final VoidCallback onFollowUp;
  final VoidCallback onPicked;
  final VoidCallback onOpenToc;
  final VoidCallback onOpenToolbox;

  /// 上滑快捷打开工具箱（默认同 [onOpenToolbox]）
  final VoidCallback? onSwipeUp;

  /// 设备底部安全区（手势条/导航栏），由页面用 `MediaQuery.viewPadding` 传进来
  final double bottomInset;

  /// 上滑打开工具箱所需的拖动距离
  static const double swipeThreshold = 16;

  @override
  State<ReaderToolDock> createState() => _ReaderToolDockState();
}

class _ReaderToolDockState extends State<ReaderToolDock> {
  double _dragDy = 0;

  void _onDragUpdate(DragUpdateDetails d) {
    _dragDy += d.delta.dy;
  }

  void _onDragEnd(DragEndDetails d) {
    final velocity = d.primaryVelocity ?? 0;
    // 慢拖过阈值、或者快速上滑(fling)都算"要开工具箱"
    if (_dragDy <= -ReaderToolDock.swipeThreshold || velocity < -220) {
      (widget.onSwipeUp ?? widget.onOpenToolbox)();
    }
    _dragDy = 0;
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Widget dock = Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 10 + widget.bottomInset),
      child: GestureDetector(
        key: const ValueKey<String>('reader-tool-dock'),
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: _onDragUpdate,
        onVerticalDragEnd: _onDragEnd,
        child: Container(
          decoration: RfGlass.decoration(s, radius: 28),
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                child: ReaderProgressLine(
                  progress: widget.progress,
                  height: 3,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  _item(
                    s,
                    key: const ValueKey<String>('reader-dock-translate'),
                    icon: Icons.translate_rounded,
                    label: '翻译',
                    active: widget.showTranslation,
                    onTap: widget.onToggleTranslation,
                  ),
                  _item(
                    s,
                    key: const ValueKey<String>('reader-dock-followup'),
                    icon: Icons.chat_bubble_outline_rounded,
                    label: '追问',
                    onTap: widget.onFollowUp,
                  ),
                  _item(
                    s,
                    key: const ValueKey<String>('reader-dock-picked'),
                    icon: Icons.bookmark_add_outlined,
                    label: '收词',
                    onTap: widget.onPicked,
                  ),
                  _item(
                    s,
                    key: const ValueKey<String>('reader-dock-toc'),
                    icon: Icons.list_alt_rounded,
                    label: '目录',
                    onTap: widget.onOpenToc,
                  ),
                  Container(width: 1, height: 30, color: s.hairline),
                  const SizedBox(width: 4),
                  _item(
                    s,
                    key: const ValueKey<String>('reader-dock-toolbox'),
                    icon: Icons.apps_rounded,
                    label: '工具箱',
                    onTap: widget.onOpenToolbox,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!isBigFishTheme(context)) return dock;
    // 鱼主题：阅读时也在工具坞上沿趴一只探头小肥鱼，像在旁边一起看/监督。
    // 只趴在坞的顶边上（不挡工具按钮），装饰、不接点击。
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        dock,
        Positioned(
          right: 22,
          top: -34,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: BigFishArtImage(
                key: const ValueKey<String>('bigfish-reader-dock-peek'),
                asset: BigFishArt.peek,
                height: 46,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _item(
    V4Skin s, {
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Expanded(
      child: RfTapScale(
        key: key,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 34,
                height: 30,
                decoration: active
                    ? BoxDecoration(
                        color: s.accent.withValues(alpha: s.dark ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(10),
                      )
                    : null,
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: 20,
                  color: active ? s.accent : s.inkSoft,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.2,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: active ? s.accent : s.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
