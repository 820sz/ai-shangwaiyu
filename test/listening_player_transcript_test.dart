/// v2.40 播放页录音稿行为测试：**随播放进度高亮当前句 / 点句 seek / 自动跟随可关**。
///
/// 用户原话：「听力要支持原文全文的录音稿，并且随录音进度展示录音稿里的文字——
/// 比如读到了『i love you』时，录音稿里的字体也做一些颜色呀或者其他方式的变动」。
///
/// 不联网、不出声：播放器用假件（可手动推进位置流），文稿用注入的假解析器。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/screens/input/listening/listening_player_screen.dart';
import 'package:readflow/screens/input/listening/listening_transcript_panel.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_store.dart';
import 'package:readflow/services/listening/listening_transcript.dart';

import 'listening_player_fakes.dart';
import 'listening_transcript_fixture.dart';

ListeningEpisode _ep(String id) => ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: 'How to sleep better',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: 'https://example.com/$id',
      summary: '',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_player_transcript_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    // 假时钟坑：widget 测试里不碰真实写盘（笔记/封面/文稿服务兜底）
    ListeningStudyCache.debugDisableWrites = true;
    ListeningTranscriptService.debugDisableWrites = true;
  });

  tearDownAll(() {
    ListeningStudyCache.debugDisableWrites = false;
    ListeningTranscriptService.debugDisableWrites = false;
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> pumpPlayer(
    WidgetTester tester, {
    required FakeAudioPort port,
    required ListeningEpisode episode,
    ListeningTranscriptResolver? transcript,
    List<ListeningEpisode>? playlist,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: ListeningPlayerScreen(
          episode: episode,
          sourceLabel: 'NPR · Life Kit',
          playlist: playlist,
          debugAudio: port,
          debugResolveArtwork: (_) async => null,
          debugResolveTranscript: transcript ??
              (ListeningEpisode e, {bool force = false}) async =>
                  const ListeningTranscriptResult.noTranscript(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// 把页面滚到「录音稿」区块（区块标题 + 卡片完整可见）
  Future<void> scrollToTranscript(WidgetTester tester) async {
    await tester.ensureVisible(find.text('录音稿'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// 等自动跟随滚动动画跑完（animateTo 240ms；ticker 首帧起步 + 一帧到位）
  Future<void> settleScroll(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 50));
  }

  Text styledText(WidgetTester tester, String text, {Finder? scope}) {
    final Finder f = scope == null
        ? find.text(text)
        : find.descendant(of: scope, matching: find.text(text));
    return tester.widget<Text>(f);
  }

  testWidgets('有文稿：初始第 0 句高亮；位置推进后当前句跟着变（颜色/粗细/底色）', (tester) async {
    final ListeningTranscript tr = sampleTranscript(count: 16);
    const Duration total = Duration(minutes: 4);
    final FakeAudioPort port =
        FakeAudioPort(playing: true, duration: total);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-tr-w1'),
      transcript: (ListeningEpisode e, {bool force = false}) async =>
          ListeningTranscriptResult.ok(tr),
    );
    await scrollToTranscript(tester);
    final V4Skin s = V4Skin.of(tester.element(find.byType(ListeningPlayerScreen)));
    expect(tester.takeException(), isNull);

    // 初始位置 0 → 第 0 句是当前句，强调色 + 粗体；已读/未读分层
    final String first = tr.sentences[0].text;
    final Finder active = find.byKey(kTranscriptActiveKey);
    expect(active, findsOneWidget);
    expect(
      find.descendant(of: active, matching: find.text(first)),
      findsOneWidget,
      reason: '初始应高亮第 0 句',
    );
    final TextStyle firstStyle = styledText(tester, first, scope: active).style!;
    expect(firstStyle.color, s.accent);
    expect(firstStyle.fontWeight, FontWeight.w700);
    final String futureText = tr.sentences[4].text;
    final TextStyle futureStyle = styledText(tester, futureText).style!;
    expect(futureStyle.color, s.inkSoft, reason: '未读句正常色，不抢当前句');

    // 推进到第 5 句中段 → 当前句变成第 5 句，第 0 句弱化为"已读"
    final int k = 5;
    port.emitPosition(transcriptPositionIn(tr, k, total));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.descendant(
        of: find.byKey(kTranscriptActiveKey),
        matching: find.text(tr.sentences[k].text),
      ),
      findsOneWidget,
      reason: '位置推进后高亮句必须跟着变',
    );
    final TextStyle activeStyle =
        styledText(tester, tr.sentences[k].text, scope: active).style!;
    expect(activeStyle.color, s.accent);
    expect(activeStyle.fontWeight, FontWeight.w700);
    final TextStyle readStyle = styledText(tester, first).style!;
    expect(readStyle.color, s.inkFaint, reason: '已读句弱化');
    expect(readStyle.fontWeight, FontWeight.w400);

    // 暂停：当前句保持（不因 playing=false 清掉高亮）
    port.emit(playing: false);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(kTranscriptActiveKey),
        matching: find.text(tr.sentences[k].text),
      ),
      findsOneWidget,
      reason: '暂停时保持当前句高亮',
    );
    expect(tester.takeException(), isNull);
    await port.close();
  });

  testWidgets('点句子 → seek 到该句估算起点，高亮立即跟上', (tester) async {
    final ListeningTranscript tr = sampleTranscript(count: 12);
    const Duration total = Duration(minutes: 3);
    final FakeAudioPort port = FakeAudioPort(playing: true, duration: total);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-tr-w2'),
      transcript: (ListeningEpisode e, {bool force = false}) async =>
          ListeningTranscriptResult.ok(tr),
    );
    await scrollToTranscript(tester);

    const int targetIndex = 7;
    final String targetText = tr.sentences[targetIndex].text;
    await tester.ensureVisible(find.text(targetText));
    await tester.pump();
    await tester.tap(find.text(targetText));
    await tester.pump();
    await tester.pump();

    final Duration expected =
        transcriptSentenceStart(tr.sentences[targetIndex], total);
    expect(port.lastSeek, expected,
        reason: '点句要 seek 到估算起点（startFrac × 音频总时长）');
    expect(port.seekCalls, contains(expected));
    expect(
      find.descendant(
        of: find.byKey(kTranscriptActiveKey),
        matching: find.text(targetText),
      ),
      findsOneWidget,
      reason: '点完句子，当前句高亮立刻跳到该句',
    );
    // seek 后播放页位置也同步（进度文字应变成该句起点附近，不再是 00:00）
    expect(find.text('00:00'), findsNothing);
    expect(tester.takeException(), isNull);
    await port.close();
  });

  testWidgets('自动跟随：默认滚到当前句；关掉「跟随播放」后不再自动滚，再开又跟上', (tester) async {
    final ListeningTranscript tr = sampleTranscript(count: 36);
    const Duration total = Duration(minutes: 6);
    final FakeAudioPort port = FakeAudioPort(playing: true, duration: total);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-tr-w3'),
      transcript: (ListeningEpisode e, {bool force = false}) async =>
          ListeningTranscriptResult.ok(tr),
    );
    await scrollToTranscript(tester);

    final Finder innerScrollable = find.descendant(
      of: find.byKey(kTranscriptScrollKey),
      matching: find.byType(Scrollable),
    );
    final ScrollableState st = tester.state<ScrollableState>(innerScrollable);
    double offset() => st.position.pixels;

    // 跟随默认开：推进到靠后的句子 → 自动滚下去
    final int far = 30;
    port.emitPosition(transcriptPositionIn(tr, far, total));
    await settleScroll(tester);
    expect(offset(), greaterThan(40),
        reason: '跟随播放开启时，应自动滚到当前句附近');
    expect(
      find.descendant(
        of: find.byKey(kTranscriptActiveKey),
        matching: find.text(tr.sentences[far].text),
      ),
      findsOneWidget,
    );

    // 关掉跟随
    await tester.tap(find.byKey(kTranscriptFollowKey));
    await tester.pump();
    final double before = offset();

    // 位置回到靠前的句子：高亮变了，但滚动位置不动（不抢用户）
    final int near = 1;
    port.emitPosition(transcriptPositionIn(tr, near, total));
    await settleScroll(tester);
    expect(
      find.descendant(
        of: find.byKey(kTranscriptActiveKey),
        matching: find.text(tr.sentences[near].text),
      ),
      findsOneWidget,
    );
    expect(offset(), closeTo(before, 1.0),
        reason: '跟随关闭后不能再自动滚动');

    // 再打开跟随 → 自动滚回当前句附近
    await tester.tap(find.byKey(kTranscriptFollowKey));
    await settleScroll(tester);
    expect(offset(), lessThan(before - 20),
        reason: '重新打开跟随后应滚到当前句');
    expect(tester.takeException(), isNull);
    await port.close();
  });
}
