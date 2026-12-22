import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../config/constants.dart';
import '../config/theme.dart';
import '../config/v4_theme.dart';

/// 外观设置:深浅色(v2.2)+ 主题风格(v2.42 大肥鱼)。
///
/// 为什么做成 ValueNotifier 而不是 Provider:主题是 `MaterialApp` 的**入参**,
/// 切换时必须重建整棵树;ValueNotifier 在这里最直接(少一层依赖),
/// 而且**纯解析逻辑**(parse/id)能单独测 —— 存错档位会导致"选了深色却还是白底"
/// 这种一眼可见但难查的问题。
///
/// 「主题风格」与深浅模式**正交**:浅色/深色/跟随系统照旧由 [mode] 决定,
/// 风格(jelly=明亮果冻 / fish=大肥鱼)由 [flavor] 决定。大肥鱼也分浅/深
/// 两套 token,所以选大肥鱼 + 跟随系统时,系统夜间会自动走深海夜航。
class ThemeController {
  ThemeController._();

  /// 当前生效的档位(默认跟随系统)
  static final ValueNotifier<ThemeMode> mode =
      ValueNotifier<ThemeMode>(ThemeMode.system);

  /// 当前主题风格(默认明亮果冻;mono 尚未落地,不进入选择/持久化)
  static final ValueNotifier<V4Flavor> flavor =
      ValueNotifier<V4Flavor>(V4Flavor.jelly);

  /// 从 Hive 读回(启动时调用一次;读不到就保持"跟随系统")
  /// 同时读回主题风格,保证 runApp 首帧就拿到用户上次的选择(不闪回果冻)。
  static ThemeMode load() {
    try {
      final box = Hive.box(AppConstants.hiveBoxSettings);
      final raw = box.get(AppConstants.keyThemeMode);
      final parsed = AppTheme.themeModeOf(raw is String ? raw : null);
      mode.value = parsed;
    } catch (e) {
      // Hive 还没打开/读失败:跟随系统是安全的默认值,不该让启动崩掉
      debugPrint('ReadFlow 读取主题设置失败(用跟随系统): $e');
    }
    loadFlavor();
    return mode.value;
  }

  /// 切换并落盘。写盘失败不影响本次生效(下次启动会退回默认值),
  /// 所以这里只记日志。
  static Future<void> set(ThemeMode next) async {
    mode.value = next;
    try {
      await Hive.box(AppConstants.hiveBoxSettings)
          .put(AppConstants.keyThemeMode, AppTheme.themeModeId(next));
    } catch (e) {
      debugPrint('ReadFlow 保存主题设置失败: $e');
    }
  }

  /// 从 Hive 读回主题风格;缺失、坏值、读失败一律回退默认「明亮果冻」。
  ///
  /// 单独公开是为了测试,也方便以后别处需要在首帧前只预读风格的场景。
  static V4Flavor loadFlavor() {
    try {
      final box = Hive.box(AppConstants.hiveBoxSettings);
      final raw = box.get(AppConstants.keyThemeFlavor);
      final parsed = AppTheme.flavorOf(raw is String ? raw : null);
      flavor.value = parsed;
      return parsed;
    } catch (e) {
      debugPrint('ReadFlow 读取主题风格失败(用明亮果冻): $e');
      flavor.value = V4Flavor.jelly;
      return V4Flavor.jelly;
    }
  }

  /// 切换主题风格并落盘。写盘失败不影响本次生效(下次启动退回果冻)。
  ///
  /// 只接受已经落地的风格:mono 等保留项会归一成 jelly,避免界面进入无 token 状态。
  static Future<void> setFlavor(V4Flavor next) async {
    final V4Flavor effective = AppTheme.flavorOf(AppTheme.flavorId(next));
    flavor.value = effective;
    try {
      await Hive.box(AppConstants.hiveBoxSettings)
          .put(AppConstants.keyThemeFlavor, AppTheme.flavorId(effective));
    } catch (e) {
      debugPrint('ReadFlow 保存主题风格失败: $e');
    }
  }
}
