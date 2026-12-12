/// ReadFlow 统一设计系统「Rf」· 页面骨架
///
/// 全 App **只允许一种页头**（用户投诉："输入和输出顶部玻璃 ui 也不一样"）。
/// 所有一级 tab 和所有二级页（点进去的子界面）都必须走 [RfPage]：
///
/// ```
/// ┌─────────────────────────────┐
/// │ [←] eyebrow(12)        [◯][◯]│  ← 柔光玻璃页头（白 75%→透明渐变）
/// │     title 28 w800            │
/// │     subtitle 12（可选）       │
/// ├─────────────────────────────┤
/// │ 内容（玻璃卡 / 列表行 / …）    │
/// └─────────────────────────────┘
/// ```
///
/// 页面自己**不再画顶栏/渐变**：`Scaffold(appBar: …)`、裸 `Container` 头、
/// `DashPageHead`/`BriefDateHead`/`PaperScaffold` 的头部全部收敛到这里。
library;

import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import 'rf_buttons.dart';
import 'rf_tokens.dart';

/// 统一页面骨架：琉璃玻璃底 + 统一页头 + 内容区。
///
/// ```dart
/// RfPage(
///   eyebrow: '12 月 13 日 · 周六',
///   title: '输入',
///   actions: <Widget>[
///     RfHeaderAction(icon: Icons.search, onTap: _search),
///   ],
///   body: Column(children: <Widget>[ ... ]),
/// )
/// ```
class RfPage extends StatelessWidget {
  const RfPage({
    super.key,
    required this.title,
    this.eyebrow,
    this.subtitle,
    this.actions,
    this.back,
    this.onBack,
    this.body,
    this.bottomBar,
    this.padding = RfGap.page,
    this.scroll = true,
    this.subHeader,
    this.resizeToAvoidBottomInset,
    this.autofocusSearch = false,
    this.backdropOpacity = 1,
    this.bottomNavigationBar,
  });

  /// 页面标题（28 w800，每屏仅此一处）
  final String title;

  /// 标题上方的上下文（日期 / 层级 / 来源），11 强调色
  final String? eyebrow;

  /// 标题下方一句说明（12，最多 1 行）
  final String? subtitle;

  /// 页头右侧动作（最多 2 个 [RfHeaderAction]）
  final List<Widget>? actions;

  /// 是否显示返回按钮；null = 有上级路由时自动显示
  final bool? back;

  /// 自定义返回行为（默认 pop）
  final VoidCallback? onBack;

  /// 内容区（[scroll] 为 true 时自动包滚动 + [padding]）
  final Widget? body;

  /// 底部固定行动条（主按钮放这里，不塞进滚动内容）
  final Widget? bottomBar;

  /// 与 `Scaffold.bottomNavigationBar` 同义：贴在安全区里的常驻底栏
  /// （收藏页的范围切换、阅读器的进度条这类"占位"元素）。
  /// 与 [bottomBar] 的区别：[bottomBar] 是浮在内容上的行动条，
  /// 这里是真的占掉高度、内容区让位的底栏。
  final Widget? bottomNavigationBar;

  /// 内容区边距
  final EdgeInsets padding;

  /// 内容是否可滚动（false 时自己给 ListView/CustomScrollView）
  final bool scroll;

  /// 页头下方的固定条（分段控件/筛选 chips），不随内容滚动
  final Widget? subHeader;

  final bool? resizeToAvoidBottomInset;

  final bool autofocusSearch;

  /// 背景光斑强度（1 = 正常；子页可用 0.7 更安静）
  final double backdropOpacity;

  @override
  Widget build(BuildContext context) {
    final bool showBack = back ?? Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          RfBackdrop(opacity: backdropOpacity),
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                RfPageHeader(
                  title: title,
                  eyebrow: eyebrow,
                  subtitle: subtitle,
                  actions: actions,
                  showBack: showBack,
                  onBack: onBack,
                ),
                if (subHeader != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: subHeader,
                  ),
                Expanded(
                  child: scroll
                      ? SingleChildScrollView(
                          padding: padding,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          child: body ?? const SizedBox.shrink(),
                        )
                      : (body ?? const SizedBox.shrink()),
                ),
                if (bottomNavigationBar != null) bottomNavigationBar!,
              ],
            ),
          ),
          if (bottomBar != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: RfBottomBar(child: bottomBar!),
            ),
        ],
      ),
    );
  }
}

/// 统一页头：柔光玻璃渐变带 + eyebrow + 大标题 + 右侧动作。
///
/// 单独暴露是为了极少数"页头必须钉在可滚动内容里"的场景（阅读器），
/// 其余页面一律用 [RfPage] 组合，不要直接用它拼页面。
class RfPageHeader extends StatelessWidget {
  const RfPageHeader({
    super.key,
    required this.title,
    this.eyebrow,
    this.subtitle,
    this.actions,
    this.showBack = false,
    this.onBack,
    this.leading,
  });

  final String title;
  final String? eyebrow;
  final String? subtitle;
  final List<Widget>? actions;
  final bool showBack;
  final VoidCallback? onBack;

  /// 自定义左侧控件（多选模式的关闭键等）；给了就不再画默认返回键
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Color bandTop = s.dark
        ? const Color(0xFF171A24)
        : Colors.white.withValues(alpha: 0.75);
    final Color bandBottom = s.dark
        ? const Color(0x00171A24)
        : Colors.white.withValues(alpha: 0);
    return Container(
      width: double.infinity,
      padding: RfGap.header,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[bandTop, bandBottom],
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (leading != null) ...<Widget>[
            leading!,
            const SizedBox(width: RfGap.sm),
          ] else if (showBack) ...<Widget>[
            RfHeaderAction(
              icon: Icons.arrow_back_ios_new_rounded,
              onTap: onBack ?? () => Navigator.of(context).maybePop(),
              size: 18,
              glass: true,
            ),
            const SizedBox(width: RfGap.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (eyebrow != null && eyebrow!.isNotEmpty)
                  Text(
                    eyebrow!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s).copyWith(height: 1.2),
                  ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.pageTitle(s),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: RfType.meta(s),
                    ),
                  ),
              ],
            ),
          ),
          if (actions != null && actions!.isNotEmpty) ...<Widget>[
            const SizedBox(width: RfGap.xs),
            for (final Widget a in actions!)
              Padding(
                padding: const EdgeInsets.only(left: RfGap.xs),
                child: a,
              ),
          ],
        ],
      ),
    );
  }
}

/// 底部固定行动条：玻璃底 + 安全区 + 主按钮。
///
/// 为什么单独一层：主按钮如果放在滚动内容末尾，用户永远滚不到；
/// 如果每页自己写 Positioned，间距和圆角就会各不相同。
class RfBottomBar extends StatelessWidget {
  const RfBottomBar({
    super.key,
    required this.child,
    this.note,
    this.topBorder = true,
  });

  final Widget child;

  /// 按钮上方一句说明（12，可选）
  final String? note;

  final bool topBorder;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: s.dark
            ? s.pageBg.withValues(alpha: 0.92)
            : Colors.white.withValues(alpha: 0.90),
        border: topBorder
            ? Border(top: BorderSide(color: RfGlass.hairline(s)))
            : null,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  note!,
                  textAlign: TextAlign.center,
                  style: RfType.meta(s),
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}
