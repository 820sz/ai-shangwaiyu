import 'package:flutter/material.dart';

import '../../config/constants.dart';
import '../../config/design_tokens.dart';
import '../../config/theme.dart';
import '../../config/v4_theme.dart';
import '../../services/splash_settings.dart';
import '../../services/theme_controller.dart';
import '../../widgets/app_ui.dart';
import '../../widgets/design_kit.dart';
import '../../widgets/rf/rf.dart';
import '../../widgets/theme_flavor_picker.dart';
import '../../widgets/voice_settings_section.dart';

/// 外观设置(v2.2 深色模式)。
///
/// 为什么单独一个页面而不是塞进「学习偏好」:那个页面是**学习策略**
/// (每天多少分钟、屏蔽哪些题材),外观是**设备/环境**层面的选择,
/// 混在一起两个都找不着。
///
/// 页面自己带预览:用户不用退出设置页再判断"深色到底长什么样"。
class AppearanceScreen extends StatefulWidget {
  const AppearanceScreen({super.key});

  @override
  State<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends State<AppearanceScreen> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return RfPage(
      title: '外观',
      scroll: false,
      body: ValueListenableBuilder<ThemeMode>(
        valueListenable: ThemeController.mode,
        builder: (context, mode, _) => ListView(
          padding: Insets.page,
          children: [
            // ── 01 主题模式 ──
            const AppSectionHeader(indexLabel: '01', title: '主题模式'),
            AppCard(
              padding: EdgeInsets.zero,
              child: RadioGroup<ThemeMode>(
                groupValue: mode,
                onChanged: (v) {
                  if (v != null) ThemeController.set(v);
                },
                child: Column(
                  children: [
                    for (final entry in AppConstants.themeModeOptions.entries)
                      RadioListTile<ThemeMode>(
                        value: AppTheme.themeModeOf(entry.key),
                        title: Text(
                          entry.value,
                          style: AppFont.bodyStyle.copyWith(
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: Gap.md,
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // ── 02 主题风格（与 01 的深浅模式正交）──
            const AppSectionHeader(indexLabel: '02', title: '主题风格'),
            ValueListenableBuilder<V4Flavor>(
              valueListenable: ThemeController.flavor,
              builder: (context, flavor, _) => ThemeFlavorPicker(
                value: flavor,
                onChanged: (V4Flavor next) {
                  ThemeController.setFlavor(next);
                },
              ),
            ),

            // ── 03 预览：卡片/按钮/文字都从 Theme + V4Skin 取色，
            // 选完主题风格后这里会立刻用新皮肤重画（无需退出页面）──
            const AppSectionHeader(indexLabel: '03', title: '预览'),
            const _ThemePreview(),

            // ── 04 开屏文案 ──
            const AppSectionHeader(indexLabel: '04', title: '开屏文案'),
            const _SplashTaglineCard(),

            // ── 05 语音与发音（v2.33：朗读引擎 / 口音 / 慢速 / 语音识别）──
            const AppSectionHeader(indexLabel: '05', title: '语音与发音'),
            const VoiceSettingsSection(),

          ],
        ),
      ),
    );
  }
}

/// 开屏文案设置(v2.5,M3 用户要求:开屏那行文案要能自己改)
class _SplashTaglineCard extends StatefulWidget {
  const _SplashTaglineCard();

  @override
  State<_SplashTaglineCard> createState() => _SplashTaglineCardState();
}

class _SplashTaglineCardState extends State<_SplashTaglineCard> {
  String _tagline = SplashSettings.defaultTagline;

  @override
  void initState() {
    super.initState();
    _tagline = SplashSettings.tagline();
  }

  Future<void> _edit() async {
    final ctrl = TextEditingController(text: _tagline);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('开屏文案'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLength: 24,
              decoration: InputDecoration(
                hintText: SplashSettings.defaultTagline,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            Text(
              '留空 = 用默认文案「${SplashSettings.defaultTagline}」',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    await SplashSettings.setTagline(saved);
    if (!mounted) return;
    setState(() => _tagline = SplashSettings.tagline());
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已保存 —— 下次启动时生效'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppActionTile(
      icon: Icons.auto_awesome_motion_outlined,
      title: '开屏文案',
      subtitle: '启动时显示在 logo 下方:$_tagline',
      trailing: const Icon(Icons.edit_outlined, size: 18),
      onTap: _edit,
    );
  }
}

/// 静态预览:用**当前主题**画一张小卡片,让用户在页面里直接看到效果
class _ThemePreview extends StatelessWidget {
  const _ThemePreview();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '预览:Prefrontal cortex',
                  style: AppFont.subheadStyle.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(
                Icons.volume_up_outlined,
                size: 18,
                color: theme.colorScheme.primary,
              ),
            ],
          ),
          const SizedBox(height: Gap.xxs),
          Text(
            '/ˌpriːˈfrʌntəl ˈkɔːteks/ n. 前额叶皮层',
            style: AppFont.tagStyle.copyWith(color: muted, height: 1.4),
          ),
          const SizedBox(height: Gap.sm),
          Text(
            'The prefrontal cortex handles planning and self-control.',
            style: AppFont.bodyStyle.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: Gap.sm),
          // 一排按钮用 Wrap:窄屏/大字号下自动换行,不会把第二个按钮挤出屏幕
          Wrap(
            spacing: Gap.xs,
            runSpacing: Gap.xs,
            children: [
              FilledButton(onPressed: () {}, child: const Text('认识')),
              OutlinedButton(onPressed: () {}, child: const Text('模糊')),
            ],
          ),
        ],
      ),
    );
  }
}
