import 'package:flutter/material.dart';

import '../config/constants.dart';
import '../config/design_tokens.dart';
import '../config/theme.dart';
import '../config/v4_theme.dart';
import 'app_ui.dart';
import 'big_fish_motifs.dart';

/// 主题风格选择（v2.42「大肥鱼」骨架）。
///
/// 与「主题模式」（跟随系统 / 浅色 / 深色）正交：这里只选皮肤，深浅仍由
/// ThemeController.mode 决定。每个选项用一枚「浅 + 深」双色样展示自己的
/// 两套 token（海盐奶油 / 深海夜航），不依赖角色插图。
///
/// 组件本身无状态：选中值由调用方传入，点击后立刻回调；外观页负责写
/// ThemeController.flavor，MaterialApp 收到通知后整树切换。
class ThemeFlavorPicker extends StatelessWidget {
  const ThemeFlavorPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  /// 当前生效的主题风格。
  final V4Flavor value;

  /// 选中另一个风格时回调（调用方负责持久化）。
  final ValueChanged<V4Flavor> onChanged;

  /// 外观页只开放已落地的两套皮肤；mono 是保留项，不展示。
  static const List<V4Flavor> options = <V4Flavor>[
    V4Flavor.jelly,
    V4Flavor.fish,
  ];

  /// 稳定 key，供 widget 测试与可访问性定位（如 `theme_flavor_fish`）。
  static Key optionKey(V4Flavor flavor) =>
      ValueKey<String>('theme_flavor_${flavor.name}');

  /// 一句话的调色板说明（不是角色台词）。
  static String hintOf(V4Flavor flavor) => switch (flavor) {
    V4Flavor.fish => '海盐奶油 · 深海夜航',
    _ => '冷白果冻 · 糖果色',
  };

  /// 每套风格自己的浅 / 深 token，用于画双色样（与当前主题无关）。
  static (V4Skin, V4Skin) _skinsOf(V4Flavor flavor) => switch (flavor) {
    V4Flavor.fish => (V4Skin.fishLight, V4Skin.fishDark),
    _ => (V4Skin.jellyLight, V4Skin.jellyDark),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skin = V4Skin.of(context);
    final Color labelColor = theme.colorScheme.onSurface;
    final Color hintColor = theme.colorScheme.onSurfaceVariant;
    return AppCard(
      padding: EdgeInsets.zero,
      child: RadioGroup<V4Flavor>(
        groupValue: value,
        onChanged: (V4Flavor? next) {
          if (next != null && next != value) onChanged(next);
        },
        child: Column(
          children: <Widget>[
            for (var i = 0; i < options.length; i++) ...<Widget>[
              if (i > 0) Divider(height: 1, thickness: 1, color: skin.hairline),
              _buildOption(
                flavor: options[i],
                labelColor: labelColor,
                hintColor: hintColor,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildOption({
    required V4Flavor flavor,
    required Color labelColor,
    required Color hintColor,
  }) {
    final (V4Skin light, V4Skin dark) = _skinsOf(flavor);
    return RadioListTile<V4Flavor>(
      key: optionKey(flavor),
      value: flavor,
      contentPadding: const EdgeInsets.symmetric(horizontal: Gap.md),
      title: Row(
        children: <Widget>[
          if (flavor == V4Flavor.fish) ...<Widget>[
            const BigFishWhaleMark(height: 16),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              AppConstants.themeFlavorOptions[AppTheme.flavorId(flavor)] ??
                  AppTheme.flavorId(flavor),
              style: AppFont.bodyStyle.copyWith(color: labelColor),
            ),
          ),
        ],
      ),
      subtitle: Text(
        hintOf(flavor),
        style: TextStyle(fontSize: 12, height: 1.4, color: hintColor),
      ),
      secondary: _FlavorSwatch(light: light, dark: dark),
    );
  }
}

/// 一枚「浅 / 深」双拼色样：左半是海盐奶油/果冻浅色，右半是深海夜航/果冻深色。
///
/// 全部颜色来自对应 skin；这里不放文字，也不承载点击，纯视觉预览。
class _FlavorSwatch extends StatelessWidget {
  const _FlavorSwatch({required this.light, required this.dark});

  final V4Skin light;
  final V4Skin dark;

  @override
  Widget build(BuildContext context) {
    final V4Skin current = V4Skin.of(context);
    return ExcludeSemantics(
      child: Container(
        width: 78,
        height: 32,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: current.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: current.hairline),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Row(
            children: <Widget>[
              Expanded(child: _half(light)),
              Container(width: 2, color: current.surface),
              Expanded(child: _half(dark)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _half(V4Skin skin) {
    return ColoredBox(
      color: skin.pageBg,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _dot(skin.accent),
            const SizedBox(width: 3),
            _dot(skin.accentAlt),
            const SizedBox(width: 3),
            _dot(skin.ink),
          ],
        ),
      ),
    );
  }

  Widget _dot(Color color) => Container(
    width: 5,
    height: 5,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
