/// v2.38 bug 4 行为测试：**简介先中文再英文，原文全文流式输出**。
///
/// 用户原话：「听力内容简介要支持中文呈现再呈现英文，且支持流式输出听力原文全文」。
///
/// 这里把 AI 文本换成可控的假流（不联网、不烧 token），照用户看的顺序断言：
/// 1. 进页面先看到「中文导读」骨架（不是整块空白），逐块出字；
/// 2. 中文导读在**上面**，英文原文简介默认折叠，点开才看得到；
/// 3. 「看学习全文」是流式的：边出边读，能中途停；并如实写明**不是逐字稿**；
/// 4. 返回上一页（页面被换掉）时，流真的被取消。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_player_screen.dart';
import 'package:readflow/services/listening/listening_ai_text.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_store.dart';

import 'listening_player_fakes.dart';

const String _englishSummary =
    'Better sleep in five minutes. NPR explains the science of rest, '
    'and why a short nap beats a long one.';

ListeningEpisode _episode() => const ListeningEpisode(
      id: 'ep-notes-1',
      sourceId: 'npr_life_kit',
      title: 'How to sleep better',
      audioUrl: 'https://cdn.example.com/ep1.mp3',
      summary: _englishSummary,
      published: 'Wed, 10 Dec 2026',
      author: 'NPR',
    );

/// 可控的假 AI 流：分别给"中文导读"和"学习全文"各开一个 controller，
/// 并记录订阅是否被取消（验证"返回上一页真的停"）。
class _FakeAiStreams {
  StreamController<String>? summary;
  StreamController<String>? full;
  int summaryCalls = 0;
  int fullCalls = 0;
  bool summaryCancelled = false;
  bool fullCancelled = false;

  Stream<String> call(String system, String user) {
    if (system.contains('导读助手')) {
      summaryCalls++;
      final StreamController<String> c = StreamController<String>();
      c.onCancel = () => summaryCancelled = true;
      summary = c;
      return c.stream;
    }
    fullCalls++;
    final StreamController<String> c = StreamController<String>();
    c.onCancel = () => fullCancelled = true;
    full = c;
    return c.stream;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late _FakeAiStreams streams;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_player_notes_test');
    Hive.init(tmp.path);
    final Box<dynamic> box = await Hive.openBox(AppConstants.hiveBoxSettings);
    // 只填一个假 Key：让页面认为"AI 可用"（真正的模型往返被下面的假流拦住）。
    // 产品逻辑本来就该这样决定要不要自动生成导读。
    await box.put(AppConstants.keyDeepseekApiKey, 'sk-test');
  });

  // 假时钟坑（AGENTS.md）：tearDownAll 不 await Hive.close()
  tearDownAll(() {
    ListeningAiText.debugStream = null;
    ListeningStudyCache.debugDisableWrites = false;
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() {
    streams = _FakeAiStreams();
    ListeningAiText.debugStream = streams.call;
    // 生成完会写 Hive 缓存：widget 测试的假时钟里不碰真实写盘
    ListeningStudyCache.debugDisableWrites = true;
  });

  Future<void> pumpPlayer(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: ListeningPlayerScreen(
          episode: _episode(),
          sourceLabel: 'NPR · Life Kit',
          debugAudio: FakeAudioPort(playing: true),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('中文导读先出：骨架 → 逐块出字；英文简介默认折叠在后面', (tester) async {
    await pumpPlayer(tester);
    expect(tester.takeException(), isNull);

    // 1. 中文导读在最上面，且生成中不是整块空白
    expect(find.text('中文导读'), findsOneWidget);
    expect(find.text('AI 正在写中文导读…'), findsOneWidget);
    expect(find.textContaining('这一集讲什么'), findsOneWidget);

    // 2. 逐块追加（不是一次给完）
    streams.summary!.add('这一集讲');
    await tester.pump();
    expect(find.textContaining('这一集讲'), findsWidgets);

    streams.summary!.add('的是怎么睡得更好。');
    await tester.pump();
    expect(find.textContaining('这一集讲的是怎么睡得更好。'), findsWidgets,
        reason: '流式文本要一段段拼起来，而不是每段覆盖上一段');

    await streams.summary!.close();
    await tester.pump();
    expect(find.text('AI 生成 · 已缓存'), findsOneWidget);
    expect(find.textContaining('不是主播原话'), findsOneWidget,
        reason: '必须说清中文导读是 AI 写的');

    // 3. 先中文、再英文：中文导读在英文简介上面
    final double cnY = tester.getTopLeft(find.text('中文导读')).dy;
    final double enY = tester.getTopLeft(find.text('英文原文简介')).dy;
    expect(cnY, lessThan(enY), reason: '用户要的是"先中文再英文"');

    // 4. 英文原文简介默认折叠：点开才看得到原文
    expect(find.text(_englishSummary), findsNothing);
    final Finder enRow = find.text('英文原文简介');
    await tester.ensureVisible(enRow);
    await tester.pump();
    await tester.tap(enRow);
    await tester.pump();
    expect(find.text(_englishSummary), findsOneWidget);
  });

  testWidgets('看学习全文：流式追加 + 能中途停 + 写明不是逐字稿', (tester) async {
    await pumpPlayer(tester);

    final Finder start = find.text('生成学习全文');
    await tester.ensureVisible(start);
    await tester.pump();
    await tester.tap(start);
    await tester.pump();

    expect(find.text('正在生成学习全文…'), findsOneWidget);
    expect(find.textContaining('不是逐字稿'), findsWidgets,
        reason: '播客没有字幕，必须写明这是 AI 学习文本而不是逐字稿');

    streams.full!.add('Listening to a podcast');
    await tester.pump();
    expect(find.textContaining('Listening to a podcast'), findsWidgets);

    streams.full!.add(' is like a conversation with a friend.');
    await tester.pump();
    expect(
      find.textContaining(
          'Listening to a podcast is like a conversation with a friend.'),
      findsWidgets,
    );

    // 中途停：流被取消，已出的字留在屏幕上
    await tester.tap(find.text('停止'));
    await tester.pump();
    await tester.pump();
    expect(streams.fullCancelled, isTrue, reason: '点「停止」要真的取消生成');
    expect(find.text('重新生成学习全文'), findsOneWidget);
    expect(find.textContaining('Listening to a podcast'), findsWidgets);
  });

  testWidgets('返回上一页（页面被换掉）：正在生成的流被取消', (tester) async {
    await pumpPlayer(tester);
    final Finder start = find.text('生成学习全文');
    await tester.ensureVisible(start);
    await tester.pump();
    await tester.tap(start);
    await tester.pump();
    streams.full!.add('Half a paragraph');
    await tester.pump();

    // 模拟用户返回：路由/页面被换掉
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(streams.fullCancelled, isTrue, reason: '离开页面必须停掉流式生成');
    expect(streams.summaryCancelled, isTrue,
        reason: '中文导读的流也要一起取消');
  });
}
