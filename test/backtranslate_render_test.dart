/// v2.37 · 回译对照**真实渲染**(浅色 / 深色各一张),给出图给用户看。
///
/// 出图:
/// - `docs/ui-preview/real/backtranslate-compare-{light,dark}.png`(对照结果视图)
/// - `docs/ui-preview/real/backtranslate-screen-light.png`(页面 + 结果整体)
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/output/backtranslate_screen.dart';
import 'package:readflow/screens/output/widgets/backtranslate_compare_view.dart';
import 'package:readflow/services/output_backtranslate.dart';
import 'package:readflow/widgets/rf/rf.dart';

const String _ff = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';

const String _reference = 'It took her the whole afternoon to finish reading '
    'the paper. She had been putting it off for weeks.';
const String _mine = 'She spent the whole afternoon reading the paper. '
    'She delayed it for many weeks.';

const String _modelJson = '''
{
  "feedback": {
    "content": {"passed": true, "verdict": "意思基本对上了，但第二句的时间关系没说清",
      "evidence": "She delayed it for many weeks",
      "praise": "",
      "omissions": [{"span": "She delayed it for many weeks",
        "why": "原文是过去完成时，强调「在这之前一直拖」，你写成了先后顺序",
        "fix": "补一句 She had been putting it off for weeks."}],
      "structure": [{"span": "整篇", "why": "两句之间没有连接，读起来像两件事",
        "fix": "第二句开头加 But 或 However，把转折说清楚"}]},
    "language": [
      {"layer": "word", "span": "She spent the whole afternoon reading",
       "kind": "搭配", "why": "spend time doing 与原文 took her...to do 的视角不同",
       "fix": "It took her the whole afternoon to finish reading the paper.", "word": "put off"},
      {"layer": "grammar", "span": "She delayed it for many weeks",
       "kind": "时态", "why": "原文用过去完成时交代「更早发生」，你用了一般过去时",
       "fix": "She had been putting it off for weeks."}],
    "better": [{"original": "She delayed it for many weeks.",
      "suggestion": "She had been putting it off for weeks.",
      "why": "时态一改，两段的先后关系就清楚了"}]
  },
  "intents": [
    {"source": "It took her the whole afternoon to finish reading the paper.",
     "intent": "信息顺序", "why": "先说花了多久、再说是做什么，读者先拿到结果再拿到细节。"},
    {"source": "She had been putting it off for weeks.",
     "intent": "连接词", "why": "过去完成时把「拖了几周」和「终于读完」的先后关系放在一句里说清。"}
  ],
  "pairs": [
    {"source": "It took her the whole afternoon to finish reading the paper.",
     "mine": "She spent the whole afternoon reading the paper.",
     "type": "词选得更准",
     "why": "原文的 finish reading 强调「读完了」，你的 reading 读起来像「读了很久」但不一定读完",
     "fix": "She finished reading the paper in the afternoon."},
    {"source": "She had been putting it off for weeks.",
     "mine": "She delayed it for many weeks.",
     "type": "信息顺序",
     "why": "原文用过去完成时交代「在这之前」，你的写法读起来像接着发生的第二件事",
     "fix": "She had been putting it off for weeks."}
  ],
  "nextSteps": [
    {"span": "She delayed it for many weeks.",
     "why": "原文的时间关系靠时态表达，不靠副词",
     "fix": "She had been putting it off for weeks."}
  ]
}
''';

BackTranslateResult _result() => composeBackTranslateResult(
      reference: _reference,
      mine: _mine,
      parsed: parseBackTranslateResult(_modelJson),
    );

class _FakeService extends BackTranslateService {
  @override
  bool get isConfigured => true;

  @override
  Future<BackTranslateResult?> analyze({
    required String reference,
    required String mine,
    bool save = true,
  }) async =>
      composeBackTranslateResult(
        reference: reference,
        mine: mine,
        parsed: parseBackTranslateResult(_modelJson),
      );
}

Future<void> _font() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(_ff)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> _icons() async {
  for (final String p in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(
              Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

ThemeData _theme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _ff),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _ff),
  );
}

Future<void> _shoot(
  WidgetTester tester,
  String name,
  Widget child, {
  bool dark = false,
  Future<void> Function()? afterPump,
}) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey<String>(name),
      debugShowCheckedModeBanner: false,
      theme: _theme(dark),
      home: RepaintBoundary(key: key, child: child),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  if (afterPump != null) {
    await afterPump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }
  expect(tester.takeException(), isNull, reason: '布局不能溢出');
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File f = File('$_outDir/$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
    img.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_backtranslate_ui');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('对照结果视图:浅 + 深各一张;四块对照 + 两块反馈都在,无分数', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    final BackTranslateResult result = _result();

    Widget shell() => RfPage(
          back: false,
          eyebrow: '刚刚 · 原文 vs 我的',
          title: '回译对照',
          subtitle: '这次的对照',
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              BackTranslateCompareView(result: result),
              const SizedBox(height: RfGap.xl),
            ],
          ),
        );

    await _shoot(tester, 'backtranslate-compare-light', shell());
    // 四块对照 + 两块改错
    expect(find.text('并排对照'), findsOneWidget);
    expect(find.text('原文为什么这么写'), findsOneWidget);
    expect(find.text('我和原文差在哪'), findsOneWidget);
    expect(find.text('下一版可以这样写'), findsOneWidget);
    expect(find.text('内容：说了什么'), findsOneWidget);
    expect(find.text('语言：怎么说'), findsOneWidget);
    // 差异类型与引用都在
    expect(find.text('词选得更准'), findsOneWidget);
    expect(find.text('信息顺序'), findsWidgets);
    expect(find.textContaining('finish reading 强调读完了'), findsOneWidget);
    // 零分数
    expect(find.textContaining('总分'), findsNothing);
    expect(find.textContaining('维度'), findsNothing);

    await _shoot(tester, 'backtranslate-compare-dark', shell(), dark: true);
  });

  testWidgets('回译页整体(填好两份 + 结果)', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _theme(false),
        home: RepaintBoundary(
          key: key,
          child: BackTranslateScreen(service: _FakeService()),
        ),
      ),
    );
    await tester.pump();
    final Finder fields = find.byType(TextField);
    await tester.enterText(fields.at(0), _reference);
    await tester.enterText(fields.at(1), _mine);
    await tester.pump();
    await tester.tap(find.text('开始对照'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    // 两份输入都还在页面上(用户可以改完再对照)
    expect(find.text('参考原文'), findsOneWidget);
    expect(find.text('我的译文'), findsOneWidget);

    await tester.runAsync(() async {
      final ui.Image img = await (key.currentContext!.findRenderObject()!
              as RenderRepaintBoundary)
          .toImage(pixelRatio: 2);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      final File f = File('$_outDir/backtranslate-screen-light.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(data!.buffer.asUint8List());
      img.dispose();
    });
  });
}
