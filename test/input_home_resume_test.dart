import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_resume.dart';

import 'input_home_harness.dart';

/// v2.38 · 「继续读」能自己换一篇 + 换完立刻生效 + 重进保持 + 能回到自动。
///
/// 用户原话：「这个"继续读"的材料好像不会换？也不支持用户自己编辑换」。
/// 完全照用户操作顺序走：进首页 → 看到自动挑的那篇 → 点「换一篇」→ 选另一篇 →
/// Hero 立刻变 → 重进首页还是它 → 点「回到自动」→ 回到自动那篇。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpInputHomeTestEnv();
  });

  tearDownAll(() async {
    await tearDownInputHomeTestEnv(tmp);
  });

  testWidgets('点「换一篇」→ 选另一篇 → 立刻生效 → 重进保持 → 能回到自动', (tester) async {
    late int aId;
    late int bId;
    await tester.runAsync(() async {
      await resetInputHomeData();
      // A：2 小时前读过 → 自动应该挑它
      aId = await seedReadingMaterial(
        title: 'Alpha report',
        percent: 30,
        ago: const Duration(hours: 2),
      );
      // B：3 天前读过 → 手动换过去的那篇
      bId = await seedReadingMaterial(
        title: 'Beta essay',
        percent: 55,
        ago: const Duration(days: 3),
      );
      // 读完的那篇不该出现在候选里
      await seedReadingMaterial(
        title: 'Zeta finished',
        percent: 100,
        ago: const Duration(hours: 1),
        finished: true,
      );
    });

    // 1. 进首页：自动挑的最近那篇（A）
    await pumpInputHome(tester);
    expect(find.text('继续读'), findsWidgets);
    expect(find.text('Alpha report'), findsWidgets);
    expect(find.textContaining('自动挑的'), findsOneWidget);
    expect(find.text('换一篇'), findsOneWidget);

    // 2. 点「换一篇」→ 弹层出现另一篇（B），读完的那篇不在列表里
    await tester.tap(find.text('换一篇'));
    await tester.pumpAndSettle();
    expect(find.text('换一篇继续读'), findsOneWidget);
    expect(find.text('Beta essay'), findsWidgets);
    expect(find.text('Zeta finished'), findsNothing, reason: '读完的不该再拿来继续读');

    // 3. 选 B → Hero 立刻变成 B（不用重进页面）
    await tester.tap(find.text('Beta essay').last);
    await settleAfterTap(tester);
    expect(find.text('继续读'), findsWidgets);
    expect(find.text('Beta essay'), findsWidgets);
    expect(find.text('Alpha report'), findsNothing);
    expect(find.textContaining('手动'), findsWidgets);
    expect(ReadingResumePin.load(), bId, reason: '手动选择要落 Hive，重进才记得');
    expect(aId, isNot(bId));

    // 4. 重进首页：还是 B（手动指定优先于自动规则）
    await pumpInputHome(tester, key: const ValueKey('reenter'));
    expect(find.text('Beta essay'), findsWidgets);
    expect(find.text('Alpha report'), findsNothing);

    // 5. 点「回到自动」→ 回到自动规则（最近的 A）
    await tester.tap(find.text('回到自动'));
    await settleAfterTap(tester);
    expect(ReadingResumePin.load(), isNull);
    expect(find.text('Alpha report'), findsWidgets);
    expect(find.text('Beta essay'), findsNothing);

    await finishInputHome(tester);
  });

  testWidgets('最近那篇 7 天没进度 → 首页自动顺延到下一篇有进度的', (tester) async {
    await tester.runAsync(() async {
      await resetInputHomeData();
      // 最近更新但已经 20 天没动
      await seedReadingMaterial(
        title: 'Stale read',
        percent: 20,
        ago: const Duration(days: 20),
      );
      // 9 天前 → 也过了 7 天阈值
      await seedReadingMaterial(
        title: 'Older stale',
        percent: 70,
        ago: const Duration(days: 9),
      );
      // 2 天前 → 唯一"还新鲜"的一篇
      await seedReadingMaterial(
        title: 'Fresh read',
        percent: 45,
        ago: const Duration(days: 2),
      );
    });

    await pumpInputHome(tester);
    expect(find.text('继续读'), findsWidgets);
    expect(
      find.text('Fresh read'),
      findsWidgets,
      reason: '7 天没动的那篇不该一直占着「继续读」',
    );
    expect(find.text('Stale read'), findsNothing);

    await finishInputHome(tester);
  });
}
