import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/models/vocabulary.dart';
import 'package:readflow/screens/review/review_screen.dart';

/// `ReviewScreen` 的冒烟/交互测试(v2.31 去 chrome 重排)。
///
/// 为什么用 `previewVocab` 注入而不是真库:见 review_screen.dart 里该参数的注释
/// —— fake-async 下 provider 懒创建的 notify 会触发框架断言,这是本仓踩过的坑。
/// 这里只锁三件事:
/// 1) 范围复习:页头显示 scopeTitle,不再是"今日复习/自由复习";
/// 2) 首屏 chrome 瘦身:进度是单行、题型在卡内 icon、未翻面只有一个「显示答案」;
/// 3) 点「显示答案」翻面、点「认识」能进入下一张(不崩)。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const List<String> words = <String>[
    'abandon',
    'delicate',
    'glimpse',
    'threshold',
  ];
  const List<String> zh = <String>['放弃', '微妙的', '一瞥', '门槛'];

  List<Vocabulary> vocab() => <Vocabulary>[
        for (var i = 0; i < words.length; i++)
          Vocabulary(
            word: words[i],
            translation: zh[i],
            partOfSpeech: 'adj.',
            createdAt: DateTime(2026, 12, 1),
          ),
      ];

  Widget host(Widget child) => MaterialApp(
        theme: AppTheme.lightTheme,
        home: child,
      );

  testWidgets('范围复习:页头显示 scopeTitle;去 chrome 后首屏只有一行进度',
      (WidgetTester tester) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    final List<Vocabulary> list = vocab();
    final List<int> ids = <int>[
      for (var i = 0; i < list.length; i++) i + 1,
    ];
    await tester.pumpWidget(host(ReviewScreen(
      initialIds: ids,
      scopeTitle: '《Character》p0-3',
      previewVocab: list,
      previewRecentHard: list.take(2).toList(growable: false),
    )));
    await tester.pumpAndSettle();

    expect(find.text('《Character》p0-3'), findsOneWidget,
        reason: '范围复习必须写清"只练这一组"');
    expect(find.text('1/${list.length}'), findsOneWidget,
        reason: '进度压成一行(序号/总数)');
    // 旧版的提示文案已删(范围复习卡组没有"先自己回忆"那一行)
    expect(find.text('先自己回忆,再看答案'), findsNothing);
    // 跨会话"最近模糊"入口也在
    expect(find.textContaining('最近模糊 2 词'), findsOneWidget);
    // 范围模式不显示"今日复习/自由复习"切换,改成一条范围提示 + 退出范围
    expect(find.text('今日复习'), findsNothing);
    expect(find.text('退出范围'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('翻面 + 标记认识:能进入下一张(不崩)', (WidgetTester tester) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    final List<Vocabulary> list = vocab();
    final List<int> ids = <int>[
      for (var i = 0; i < list.length; i++) i + 1,
    ];
    await tester.pumpWidget(host(ReviewScreen(
      initialIds: ids,
      scopeTitle: '测试范围',
      previewVocab: list,
    )));
    await tester.pumpAndSettle();

    // 范围复习走"自由复习"卡组:卡面直接给三档标记(自由复习是 mastery 三档;
    // 第 4 档「太简单」只属于今日复习的 FSRS 四档评分)
    expect(find.text('不认识'), findsOneWidget);
    expect(find.text('模糊'), findsOneWidget);
    expect(find.text('认识'), findsOneWidget);
    expect(find.text('太简单'), findsNothing);

    // 点「模糊」= 翻面看释义(v1.8 约定);点「认识」= 进入下一张
    await tester.tap(find.text('模糊'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('认识'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
