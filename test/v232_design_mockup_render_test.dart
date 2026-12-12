import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rf_mockup_kit.dart';
import 'rf_mockup_screens_a.dart';
import 'rf_mockup_screens_b.dart';

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final data = bytes!.buffer.asUint8List();
    for (final dir in <String>["build/ui_real", "docs/ui-preview/real"]) {
      Directory(dir).createSync(recursive: true);
      File("$dir/$name.png").writeAsBytesSync(data);
    }
    image.dispose();
  });
}

Future<void> _render(
  WidgetTester tester,
  String screen,
  Widget Function(bool dark) builder,
) async {
  for (final dark in <bool>[false, true]) {
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: rfFF,
        brightness: dark ? Brightness.dark : Brightness.light,
      ),
      home: RepaintBoundary(
        key: key,
        child: SizedBox(
          width: 390,
          height: 844,
          child: builder(dark),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await tester.pump();
    await _capture(tester, key, "v232-shell-$screen-${dark ? "dark" : "light"}");
  }
}

void main() {
  testWidgets("v232 shell mockups (4 screens x light/dark)", (tester) async {
    await loadRfPreviewFont();
    await loadRfPreviewIcons();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await _render(tester, "input", (dark) => RfMockInputScreen(dark: dark));
    await _render(tester, "output", (dark) => RfMockOutputScreen(dark: dark));
    await _render(tester, "words", (dark) => RfMockWordsScreen(dark: dark));
    await _render(tester, "task", (dark) => RfMockTaskScreen(dark: dark));
  });
}
