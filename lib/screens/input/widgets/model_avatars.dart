import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../config/v4_theme.dart';
import '../../../widgets/big_fish_mascot.dart';

/// 用户头像:主色圆 + 人形图标
Widget userAvatar({required BuildContext context, double radius = 16}) {
  return CircleAvatar(
    radius: radius,
    backgroundColor: Theme.of(context).colorScheme.primary,
    child: Icon(Icons.person, size: radius * 1.1, color: Colors.white),
  );
}

/// AI 头像：品牌Logo（ClipOval + errorBuilder 兜底）。
/// [modelName] 必传 —— 追问抽屉必须显式传当前追问槽位的模型名，
/// 否则头像永远按主模型显示（2026-08-04 追问头像 bug 修复的约定）。
Widget aiAvatar({
  bool error = false,
  double radius = 16,
  required String modelName,
  required BuildContext context,
}) {
  final name = modelName;
  final asset = _iconAssetFor(name);
  // 品牌色是身份标识(不能换成主题色),但深色下有些品牌色太暗
  // (百度蓝对深卡片只有 2.07:1)→ 交给 AppTheme.readableOn 只提亮度
  final color = error
      ? AppTheme.dangerColor(context)
      : AppTheme.readableOn(context, _colorFor(name));
  final double size = radius * 2;

  // 大肥鱼主题：AI 对话/追问的助手头像换成软萌版大肥鱼小脸（v2.43）。
  // 模型名仍显示在气泡/选择器里；设置里选模型仍用厂商 logo，不混淆型号。
  if (!error && V4Skin.of(context).flavor == V4Flavor.fish) {
    final V4Skin skin = V4Skin.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: skin.surface,
        shape: BoxShape.circle,
        border: Border.all(
          color: skin.accent.withValues(alpha: 0.35),
          width: 0.8,
        ),
      ),
      child: ClipOval(
        child: Image.asset(
          BigFishArt.avatar.assetPath,
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
          errorBuilder: (context, err, stack) =>
              _avatarFallback(radius, color, name),
        ),
      ),
    );
  }

  // 错误状态：红底 + 错误图标
  if (error) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: color,
      child: Icon(
        Icons.error_outline,
        size: radius * 1.0,
        color: Colors.white,
      ),
    );
  }

  // 有品牌 Logo 路径 → 白底托 + ClipOval(v4:糖果色/深色卡片上都能认出来)
  if (asset != null) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(radius * 0.10),
      decoration: BoxDecoration(
        color: cs.surface,
        shape: BoxShape.circle,
        // 极淡描边:让"白底 logo"在浅色卡片上也有边界,但不抢品牌色
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.7),
          width: 0.8,
        ),
      ),
      child: ClipOval(
        child: Image.asset(
          asset,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, err, stack) =>
              _avatarFallback(radius, color, name),
        ),
      ),
    );
  }

  // 无品牌 Logo → 纯色 + 首字母
  return _avatarFallback(radius, color, name);
}

/// 品牌 Logo 加载失败或无品牌时的兜底：纯色圆 + 首字母
Widget _avatarFallback(double radius, Color color, String modelName) {
  return CircleAvatar(
    radius: radius,
    backgroundColor: color,
    child: _avatarText(radius, modelName),
  );
}

Widget _avatarText(double radius, String modelName) {
  final label = modelName.isNotEmpty ? modelName[0].toUpperCase() : 'AI';
  return Text(
    label,
    style: TextStyle(
      fontSize: radius * 0.85,
      fontWeight: FontWeight.bold,
      color: Colors.white,
    ),
  );
}

String? _iconAssetFor(String modelName) {
  final m = modelName.toLowerCase();
  if (m.contains('doubao') || m.contains('seed') || m.contains('ark')) {
    return 'assets/icons/doubao-color.png';
  }
  if (m.contains('deepseek')) {
    return 'assets/icons/deepseek-color.png';
  }
  if (m.contains('gpt') || m.contains('openai')) {
    return 'assets/icons/openai.png';
  }
  if (m.contains('claude') || m.contains('anthropic')) {
    return 'assets/icons/claude-color.png';
  }
  if (m.contains('gemini')) {
    return 'assets/icons/gemini-color.png';
  }
  if (m.contains('qwen') || m.contains('tongyi')) {
    return 'assets/icons/qwen-color.png';
  }
  if (m.contains('glm') || m.contains('chatglm') || m.contains('zhipu')) {
    return 'assets/icons/zhipu-color.png';
  }
  if (m.contains('moonshot') || m.contains('kimi')) {
    return 'assets/icons/kimi-color.png';
  }
  if (m.contains('google')) {
    return 'assets/icons/google-color.png';
  }
  if (m.contains('iflytek') || m.contains('spark')) {
    return 'assets/icons/iflytekcloud-color.png';
  }
  return null;
}

Color _colorFor(String modelName) {
  final m = modelName.toLowerCase();
  if (m.contains('doubao') || m.contains('seed') || m.contains('ark')) {
    return const Color(0xFF3D7A5C);
  }
  if (m.contains('deepseek')) {
    return const Color(0xFF4A6CF7);
  }
  if (m.contains('gpt') || m.contains('openai')) {
    return const Color(0xFF10A37F);
  }
  if (m.contains('claude') || m.contains('anthropic')) {
    return const Color(0xFFD97757);
  }
  if (m.contains('gemini')) {
    return const Color(0xFF4285F4);
  }
  if (m.contains('qwen') || m.contains('tongyi')) {
    return const Color(0xFF6B4CE6);
  }
  if (m.contains('glm') || m.contains('zhipu')) {
    return const Color(0xFF5B8DEF);
  }
  if (m.contains('moonshot') || m.contains('kimi')) {
    return const Color(0xFF8B5CF6);
  }
  if (m.contains('baidu') || m.contains('ernie')) {
    return const Color(0xFF2932E1);
  }
  if (m.contains('google')) {
    return const Color(0xFF4285F4);
  }
  if (m.contains('iflytek') || m.contains('spark')) {
    return const Color(0xFF1677FF);
  }
  // 稳定兜底色
  final colors = const [
    Color(0xFFE53935),
    Color(0xFF43A047),
    Color(0xFF1E88E5),
    Color(0xFFFB8C00),
    Color(0xFF8E24AA),
    Color(0xFF00ACC1),
  ];
  var hash = 0;
  for (var i = 0; i < modelName.length; i++) {
    hash = modelName.codeUnitAt(i) + ((hash << 5) - hash);
  }
  return colors[hash.abs() % colors.length];
}
