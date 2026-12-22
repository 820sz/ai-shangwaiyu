import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/services/theme_controller.dart';

/// v2.42 大肥鱼主题骨架：主题风格（flavor）的持久化、坏值与读失败回退。
///
/// 外观是「可选项」而不是改默认：任何脏数据/读失败都必须回退明亮果冻，
/// 否则用户会看到缺 token 的主题或启动异常。
void main() {
  late Directory tmp;
  late Box<dynamic> box;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('rf_theme_flavor');
    Hive.init(tmp.path);
    box = await Hive.openBox(AppConstants.hiveBoxSettings);
    ThemeController.mode.value = ThemeMode.system;
    ThemeController.flavor.value = V4Flavor.jelly;
  });

  tearDown(() async {
    try {
      await Hive.deleteFromDisk();
    } catch (_) {}
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    ThemeController.mode.value = ThemeMode.system;
    ThemeController.flavor.value = V4Flavor.jelly;
  });

  group('主题风格默认与读取', () {
    test('默认值是明亮果冻；key 缺失时 loadFlavor 也回退果冻', () {
      expect(ThemeController.flavor.value, V4Flavor.jelly);
      ThemeController.flavor.value = V4Flavor.fish;
      expect(ThemeController.loadFlavor(), V4Flavor.jelly);
      expect(ThemeController.flavor.value, V4Flavor.jelly);
      expect(box.get(AppConstants.keyThemeFlavor), isNull);
    });

    test('写入后立刻生效并落盘；新一次读取能拿回 fish', () async {
      await ThemeController.setFlavor(V4Flavor.fish);
      expect(ThemeController.flavor.value, V4Flavor.fish);
      expect(box.get(AppConstants.keyThemeFlavor), 'fish');

      // 模拟重启：内存先回到默认，再从 Hive 读回。
      ThemeController.flavor.value = V4Flavor.jelly;
      expect(ThemeController.loadFlavor(), V4Flavor.fish);
      expect(ThemeController.flavor.value, V4Flavor.fish);

      await ThemeController.setFlavor(V4Flavor.jelly);
      expect(ThemeController.flavor.value, V4Flavor.jelly);
      expect(box.get(AppConstants.keyThemeFlavor), 'jelly');
    });

    test('坏值（含 mono / 非字符串）一律回退果冻；mono 不落盘', () async {
      for (final Object? raw in <Object?>[
        'mono',
        '',
        'DARK',
        '大肥鱼',
        'fish ',
        'bigfish',
        42,
        true,
      ]) {
        await box.put(AppConstants.keyThemeFlavor, raw);
        ThemeController.flavor.value = V4Flavor.fish;
        expect(
          ThemeController.loadFlavor(),
          V4Flavor.jelly,
          reason: 'raw=$raw 必须回退默认明亮果冻',
        );
        expect(ThemeController.flavor.value, V4Flavor.jelly);
      }

      await ThemeController.setFlavor(V4Flavor.mono);
      expect(ThemeController.flavor.value, V4Flavor.jelly);
      expect(box.get(AppConstants.keyThemeFlavor), 'jelly');
    });

    test('load() 同时读回深浅模式与主题风格（runApp 首帧不闪回）', () async {
      await box.put(AppConstants.keyThemeMode, 'dark');
      await box.put(AppConstants.keyThemeFlavor, 'fish');
      ThemeController.mode.value = ThemeMode.system;
      ThemeController.flavor.value = V4Flavor.jelly;

      expect(ThemeController.load(), ThemeMode.dark);
      expect(ThemeController.mode.value, ThemeMode.dark);
      expect(ThemeController.flavor.value, V4Flavor.fish);
    });

    test('Hive 未开/读失败：回退果冻，不抛出', () async {
      ThemeController.flavor.value = V4Flavor.fish;
      await Hive.close();
      expect(ThemeController.loadFlavor(), V4Flavor.jelly);
      expect(ThemeController.flavor.value, V4Flavor.jelly);
      // 重新打开，让 tearDown 的清理路径与正常测试一致。
      box = await Hive.openBox(AppConstants.hiveBoxSettings);
    });
  });
}
