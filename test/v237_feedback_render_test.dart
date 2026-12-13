/// 输出 v2.37 真实渲染：①「内容/语言」两块反馈 ②回译对照页（浅+深）。
///
/// 只看"用户真正会看到的画面"。字体与 theme 的坑按 AGENTS.md：
/// 必须 FontLoader 显式加载 ttf + `textTheme.apply(fontFamily:)`，
/// 且深浅两套都要 pumpAndSettle 之后才截（AnimatedTheme 会 lerp）。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/output/widgets/expression_feedback_sections.dart';
import 'package:readflow/services/output_expression.dart';

const List<String> _fontCandidates = <String>[
  r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
  r'C:\Windows\Fonts\Deng.ttf',
  r'C:\Windows\Fonts\msyh.ttc',
];

/// flutter_tester 没有中文字体：必须显式加载 ttf，并且同时挂到 'Roboto'
/// （默认族名）和 'NotoSansSC'（theme 里 apply 的族名）上，否则渲染成方块。
Future<void> _loadFonts() async {
  String? path;
  for (final String p in _fontCandidates) {
    if (File(p).existsSync()) {
      path = p;
      break;
    }
  }
  if (path == null) return;
  final ByteData data = ByteData.view(File(path).readAsBytesSync().buffer);
  await (FontLoader('Roboto')..addFont(Future<ByteData>.value(data))).load();
  await (FontLoader('NotoSansSC')..addFont(Future<ByteData>.value(data))).load();
}


Map<String, Object?> _fullFeedback() => <String, Object?>{
      'content': <String, Object?>{
        'passed': true,
        'verdict': '你想说"通勤太累、想吃点热的"，意思到了',
        'evidence': '开头交代了下班，结尾提到想吃热的',
        'omissions': <Object?>[
          <String, Object?>{
            'span': 'I want to eat something hot',
            'why': '没说为什么想吃热的（冷、饿、还是想放松）',
            'fix': '加一句 I was freezing after the long ride home',
          },
        ],
        'structure': <Object?>[
          <String, Object?>{
            'span': '（整篇）',
            'why': '三句话之间没有连接词，读起来是一堆碎片',
            'fix': '用 After that / By the time 串起来',
          },
        ],
      },
      'natural': <Object?>[
        <String, Object?>{
          'span': 'I am very tired',
          'kind': '搭配',
          'why': 'very tired 偏书面，下班口语更常说 exhausted',
          'fix': 'I was completely exhausted',
        },
        <String, Object?>{
          'span': 'I want to eat',
          'kind': '时态',
          'why': '叙述已经发生的一天，用过去时更一致',
          'fix': 'I wanted to eat',
        },
        <String, Object?>{
          'span': 'the train is crowded',
          'kind': '中式表达',
          'why': '中文式的"车很挤"，英文更常说 packed',
          'fix': 'the train was packed',
        },
      ],
      'better': <Object?>[
        <String, Object?>{
          'original': 'I want to eat something hot',
          'suggestion': 'I was dying for something hot',
          'why': '更口语，也更贴合"累到极致"的语气',
        },
      ],
    };


ThemeData _theme({required bool dark}) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: 'NotoSansSC'),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'NotoSansSC'),
  );
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  final RenderRepaintBoundary boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage(pixelRatio: 2);
    final ByteData? bytes =
        await image.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/ui_real').createSync(recursive: true);
    File('build/ui_real/$name').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _renderSection(WidgetTester tester, String name,
    {required bool dark}) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _theme(dark: dark),
      home: RepaintBoundary(
        key: key,
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ExpressionFeedbackSections(
              feedback: ExpressionFeedback.fromJson(_fullFeedback()),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _capture(tester, key, name);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(_loadFonts);

  testWidgets('反馈两块：浅色 + 深色', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await _renderSection(tester, 'v237-feedback-sections-light.png', dark: false);
    await _renderSection(tester, 'v237-feedback-sections-dark.png', dark: true);
  });
}
