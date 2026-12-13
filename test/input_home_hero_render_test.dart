import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_resume.dart';

import 'input_home_harness.dart';

/// v2.38 · 「继续读」Hero（含新加的「换一篇 / 自动·手动 / 回到自动」一行）的
/// 真实渲染，供人工 `read_image` 确认：新加那一行不撑破 Hero、不压住进度条、
/// 手动状态下"回到自动"能看见（DESIGN-PITFALLS T5）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpInputHomeTestEnv();
    await loadInputHomeTestFonts();
  });

  tearDownAll(() async {
    await tearDownInputHomeTestEnv(tmp);
  });

  Future<void> capture(WidgetTester tester, GlobalKey key, String file) async {
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('build/ui_real').createSync(recursive: true);
      Directory('docs/ui-preview/real').createSync(recursive: true);
      for (final dir in <String>['build/ui_real', 'docs/ui-preview/real']) {
        File('$dir/$file').writeAsBytesSync(bytes!.buffer.asUint8List());
      }
      image.dispose();
    });
  }

  testWidgets('继续读 Hero：自动态 + 手动态 各出一张真图', (tester) async {
    late int firstId;
    await tester.runAsync(() async {
      await resetInputHomeData();
      firstId = await seedReadingMaterial(
        title: 'Reading in progress',
        percent: 42,
        ago: const Duration(hours: 3),
      );
      await seedReadingMaterial(
        title: 'Another essay',
        percent: 68,
        ago: const Duration(days: 2),
      );
    });

    // ① 自动态
    final autoKey = GlobalKey();
    await pumpInputHome(tester, boundaryKey: autoKey);
    expect(find.text('继续读'), findsWidgets);
    expect(find.text('换一篇'), findsOneWidget);
    expect(find.textContaining('自动挑的'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await capture(tester, autoKey, 'v238-continue-hero-auto.png');

    // ② 手动态：指定其中一篇 → 状态行要变成"手动"，并出现「回到自动」
    await tester.runAsync(() => ReadingResumePin.save(firstId));
    final manualKey = GlobalKey();
    await pumpInputHome(tester, boundaryKey: manualKey, key: const ValueKey('manual'));
    expect(find.textContaining('手动'), findsWidgets);
    expect(find.text('回到自动'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await capture(tester, manualKey, 'v238-continue-hero-manual.png');

    await tester.runAsync(() => ReadingResumePin.save(null));
    await finishInputHome(tester);
  });
}
