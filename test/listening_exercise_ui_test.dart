/// v2.33 听力理解题页的真实渲染 + 交互自检：**不联网**（题目从 Hive 缓存读）。
///
/// 守三件事：
/// 1. 页面明写"题目按节目简介出，不是逐字稿"（不假装有逐字稿）；
/// 2. 选完四题（这里 2 题）才能提交；提交后给分数与逐题点评；
/// 3. 全对时回执是"全部答对，不用记错误档案"（不写假记录）。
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
import 'package:readflow/screens/input/listening/listening_exercise_screen.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_exercise.dart';

const String _ff = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';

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
          ..addFont(Future<ByteData>.value(
              ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

const ListeningEpisode _ep = ListeningEpisode(
  id: 'ep-ui-test',
  sourceId: 'npr_life_kit',
  title: 'How to sleep better in five minutes',
  audioUrl: 'https://cdn.example.com/ep.mp3',
  summary:
      'A doctor explains a five-minute bedtime routine: no screens, cool room, '
      'and the same time every night. Aimed at people who already know the basics '
      'but still wake up tired.',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_listen_ex_ui');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    // 预置一套题（等价于"之前已经出过题、这次从缓存读"）
    await ListeningExercise.saveCache(ListeningQuiz(
      episodeId: 'ep-ui-test',
      createdAt: DateTime(2026, 12, 13),
      questions: const <ListeningQuestion>[
        ListeningQuestion(
          stem: 'What is the episode mainly about?',
          options: <String>['A bedtime routine', 'Stock markets', 'Space travel'],
          answerIndex: 0,
          why: '简介讲的是睡前五分钟的习惯。',
        ),
        ListeningQuestion(
          stem: 'Who is it for?',
          options: <String>['Kids', 'People who know the basics', 'Doctors'],
          answerIndex: 1,
          why: '简介写明受众是"已经懂基本常识的人"。',
        ),
      ],
    ));
  });

  tearDownAll(() async {
    await Hive.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('理解题：从缓存出题 → 全对 → 回执，并渲染一张答题态', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    final GlobalKey key = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme.copyWith(
          textTheme: AppTheme.lightTheme.textTheme.apply(fontFamily: _ff),
          primaryTextTheme:
              AppTheme.lightTheme.primaryTextTheme.apply(fontFamily: _ff),
        ),
        home: RepaintBoundary(
          key: key,
          child: const ListeningExerciseScreen(
            episode: _ep,
            sourceLabel: 'NPR · Life Kit',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 16));

    // 缓存命中 → 直接进答题态，且明写"按节目简介出"
    expect(find.textContaining('按'), findsWidgets);
    expect(find.textContaining('节目简介'), findsWidgets);
    expect(find.textContaining('mainly about'), findsOneWidget);
    expect(find.textContaining('还有题没选'), findsOneWidget,
        reason: '没选完不能提交');

    // 选对两题 → 提交
    await tester.tap(find.text('A bedtime routine'));
    await tester.pump();
    await tester.tap(find.text('People who know the basics'));
    await tester.pump();

    // 渲染答题态（选完但未提交）
    final RenderRepaintBoundary b =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final ui.Image img = await b.toImage(pixelRatio: 2);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      final File f = File('$_outDir/v233-listening-quiz-light.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(data!.buffer.asUint8List());
    });

    await tester.tap(find.text('提交答案'));
    await tester.pumpAndSettle(const Duration(milliseconds: 16));

    expect(find.textContaining('全部答对'), findsOneWidget);
    expect(find.textContaining('正确：'), findsWidgets);
  });
}
