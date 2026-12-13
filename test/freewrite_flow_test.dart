/// 自由写 · **真机操作顺序**回归测试（v2.36）。
///
/// 为什么单独一个文件：v2.35 真机反馈"自由写点进去上传材料后会卡在界面无法滑动，
/// 点批改也没反应"。上一批的测试全是"静态守门"（数一数字段、翻字符串），
/// **没有一条模拟用户真的在写、真的滑、真的点** —— 所以漏了。
///
/// 这里守的是三件用户真会做的事：
/// 1. 写了很长的文字之后，**页面还能滑**（编辑框不能吃掉整屏手势）；
/// 2. 提交拿到反馈后，**反馈自动出现在视野里**（不能让人以为"点了没反应"）；
/// 3. 点「改一版」有**看得见的变化**（标题变 + 上一版填回 + 提示条）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/output/free_write_screen.dart';
import 'package:readflow/services/output_expression.dart';
import 'package:readflow/services/output_freewrite.dart';

const String _modelJson = '''
{
  "expression": {
    "meaning": {
      "passed": true,
      "comment": "你说到了「累」和「想吃点热的」，意思到了",
      "omitted": ["没交代是几点到家"]
    },
    "natural": [
      {
        "span": "I am very tired",
        "kind": "搭配",
        "why": "very tired 偏书面，下班口语更常说 exhausted",
        "fix": "I was completely exhausted",
        "word": "exhausted"
      }
    ],
    "better": [
      {
        "original": "I am very tired",
        "suggestion": "I'm completely worn out.",
        "why": "worn out 更像下班后的口语"
      }
    ]
  }
}
''';

/// 一句不联网的反馈（结构沿用表达式反馈的真实解析路径）
FreeWriteFeedback _fakeFeedback(String answer, {String? before}) {
  final ExpressionFeedback? expr = parseExpressionFeedback(_modelJson);
  return FreeWriteFeedback(
    expression: expr!,
    answer: answer,
    before: before,
  );
}

/// 假服务：只把 `review` 换掉，其它一概不动（生产链路不变）
class _FakeService extends FreeWriteService {
  _FakeService();

  final List<String> texts = <String>[];

  @override
  bool get isConfigured => true;

  @override
  Future<FreeWriteFeedback?> review({
    required String text,
    FreeWriteTopic? topic,
    String? previousText,
    int previousIssueCount = 0,
    bool save = false,
  }) async {
    texts.add(text);
    // 真实链路会把记录写 Hive；测试里不写盘（假时钟下写盘会挂）
    return _fakeFeedback(text, before: previousText);
  }
}

const String _longAnswer =
    'Today I am very tired after work. I want to eat something hot. '
    'The train was crowded and I stood for forty minutes. '
    'When I finally got home I just sat down and did nothing for a while. '
    'Tomorrow I will try to leave earlier so I can walk home instead. '
    'That is all I want to say about today.';

Future<void> _pump(WidgetTester tester, _FakeService service) async {
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: FreeWriteScreen(service: service),
    ),
  );
  await tester.pump();
}

/// 页面当前滚动位置（拿不到就 0）
double _offset(WidgetTester tester) {
  final ScrollableState? st = tester.stateList<ScrollableState>(
    find.byType(Scrollable),
  ).firstOrNull;
  return st?.position.pixels ?? 0;
}void main() {
  testWidgets('写长文后页面仍能上滑（编辑框不许吃掉整屏手势）', (tester) async {
    final _FakeService service = _FakeService();
    await _pump(tester, service);

    await tester.enterText(find.byType(TextField), _longAnswer);
    await tester.pump();

    // 长文之后编辑框高度必须是有界的（v2.35 的毛病：铺满整屏 → 滑不动）
    final Size editorSize = tester.getSize(find.byType(TextField));
    expect(editorSize.height, lessThan(320),
        reason: '编辑框不能长到吃满整屏，否则页面滑不动（真机反馈"卡住"）');
    expect(editorSize.height, greaterThan(80));

    // 从"反馈说明"那块（不在编辑框上）往上拖：页面必须真的动
    final Finder notice = find.textContaining('反馈只有三件事');
    final double noticeTopBefore = tester.getRect(notice).top;
    await tester.drag(notice, const Offset(0, -260));
    await tester.pump();
    final double noticeTopAfter = tester.getRect(notice).top;
    expect(noticeTopAfter, lessThan(noticeTopBefore),
        reason: '在编辑框之外拖动必须能滚动页面（真机反馈"卡在界面无法滑动"）');
    expect(_offset(tester), greaterThan(0), reason: '页面滚动位置应确实发生变化');
  });

  testWidgets('提交后反馈自动出现在视野里（点批改不能"像没反应"）', (tester) async {
    final _FakeService service = _FakeService();
    await _pump(tester, service);

    await tester.enterText(find.byType(TextField), _longAnswer);
    await tester.pump();

    await tester.tap(find.text('写完了，看看反馈'));
    await tester.pump(); // 进入 loading
    await tester.pump(const Duration(milliseconds: 400)); // 等 setState + ensureVisible
    await tester.pump(const Duration(milliseconds: 400));

    expect(service.texts, hasLength(1), reason: '点一次只提交一次');
    expect(find.text('这一版的人话反馈'), findsOneWidget);
    // 三段都要真的在页面上
    expect(find.textContaining('意思到没到'), findsWidgets);
    expect(find.textContaining('哪里不自然'), findsWidgets);
    expect(find.textContaining('更好的说法'), findsWidgets);
    // 反馈区块已经在视野内（保证 ensureVisible 真的生效）
    final Rect feedback = tester.getRect(find.text('这一版的人话反馈'));
    final Size screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(feedback.top, lessThan(screen.height),
        reason: '反馈标题应该在屏幕可见范围内，而不是被推到屏幕下方');
  });

  testWidgets('点「改一版」有可见变化：标题变 + 上一版填回 + 提示条', (tester) async {
    final _FakeService service = _FakeService();
    await _pump(tester, service);

    await tester.enterText(find.byType(TextField), _longAnswer);
    await tester.pump();
    await tester.tap(find.text('写完了，看看反馈'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // 反馈出完后底部按钮变成「改一版」
    expect(find.text('改一版'), findsOneWidget);
    await tester.tap(find.text('改一版'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // ① 标题变了（说明真的进了改稿态）
    expect(find.textContaining('改一版：上一版已填回来'), findsOneWidget);
    // ② 编辑区里填的是上一版原文
    final TextField field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text.trim(), _longAnswer);
    // ③ 给了一句提示（不然用户还是以为没反应）
    expect(find.textContaining('上一版已填回编辑区'), findsOneWidget);
    // ④ 底部按钮语义变成"再看一次"
    expect(find.text('看看改得怎么样'), findsOneWidget);
  });
}
