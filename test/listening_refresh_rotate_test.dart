/// v2.38 bug 2 行为测试：**刷新要真的换一批，不能还是那批材料**。
///
/// 用户原话：「刷新没用，还是那批材料」。
/// 旧实现的"刷新"只是把同一份 feed 重新排一遍，当然看不出变化。
///
/// 这里用假 feed（可换内容）走完用户路径：
/// 1. 打开源 → 看到 3 集；
/// 2. 点刷新、源站还是那 3 集 → **如实说**"这一源暂时没有新的一集"，并保留旧列表；
/// 3. 源站多出 3 集后再刷新 → 换出一批新的（旧的收起来），并说明换了一批。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_home_body.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_reachability.dart';
import 'package:readflow/widgets/rf/rf.dart';

/// 可换内容的假 HTTP：`body` 改了，下一次 fetch 就返回新 feed。
class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.body);

  String body;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    return ResponseBody.fromString(
      body,
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/xml; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// 造一份 RSS：`count` 集，标题可辨识（第 N 集 标题）
String _rss(int count) {
  final StringBuffer b = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel>'
    '<title>Test Feed</title>',
  );
  for (int i = 0; i < count; i++) {
    b.write('<item>'
        '<title>第 $i 集 标题</title>'
        '<link>https://example.com/ep$i</link>'
        '<guid>ep-$i</guid>'
        '<description>简介 $i</description>'
        '<pubDate>Wed, 10 Dec 2026 07:00:00 -0400</pubDate>'
        '<enclosure url="https://cdn.example.com/ep$i.mp3" '
        'type="audio/mpeg" length="1234"/>'
        '</item>');
  }
  b.write('</channel></rss>');
  return b.toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late _FakeHttpAdapter adapter;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_listening_rotate_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  // 假时钟坑（AGENTS.md）：tearDownAll 不 await Hive.close()
  tearDownAll(() {
    ListeningCatalog.debugInjectDio(null);
    ListeningReachability.debugProbe = null;
    ListeningReachability.debugDisableWrites = false;
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() {
    adapter = _FakeHttpAdapter(_rss(3));
    final Dio dio = Dio();
    dio.httpClientAdapter = adapter;
    ListeningCatalog.debugInjectDio(dio);
    // 这个用例只关心"换一批"，不关心可达性：全部当作能打开
    ListeningReachability.debugProbe = (String feedUrl) async => true;
    ListeningReachability.debugDisableWrites = true;
  });

  Future<void> pumpHome(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: RfGap.page,
            child: const ListeningHomeBody(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// 打开某个源的单集弹层（弹层自带滚动/刷新）
  Future<void> openSource(WidgetTester tester, String label) async {
    final Finder row = find.text(label);
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();
  }

  test('换一批的纯函数：只留没展示过的集', () {
    final List<ListeningEpisode> all = ListeningCatalog.episodesFrom(
      _rss(4),
      sourceId: 'npr_life_kit',
    );
    expect(all.length, 4);
    final List<ListeningEpisode> fresh =
        ListeningCatalog.unseen(all, <String>{'ep-0', 'ep-1'});
    expect(fresh.map((ListeningEpisode e) => e.id), <String>['ep-2', 'ep-3']);
    expect(ListeningCatalog.unseen(all, all.map((e) => e.id).toSet()), isEmpty);
  });

  testWidgets('刷新：源站没新内容时如实说明，保留旧列表', (tester) async {
    await pumpHome(tester);
    await openSource(tester, 'NPR · Life Kit');

    expect(find.text('第 0 集 标题'), findsOneWidget);
    expect(find.text('第 2 集 标题'), findsOneWidget);
    expect(adapter.calls, 1);

    await tester.tap(find.byTooltip('刷新这一源（换一批）'));
    // 请求走 Dio 的真实异步链：假时钟里要 pump 一小段真实时长才会落地
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(adapter.calls, 2, reason: '刷新必须真的重新请求（不能只重排本地缓存）');
    expect(find.textContaining('这一源暂时没有新的一集'), findsOneWidget,
        reason: '换不到就要如实说，不能假装刷新成功');
    expect(find.text('第 0 集 标题'), findsOneWidget,
        reason: '刷新换不到时要保留旧列表');
  });

  testWidgets('刷新：源站有新内容时换一批（旧的不再挤在列表里）', (tester) async {
    await pumpHome(tester);
    await openSource(tester, 'NPR · Life Kit');
    expect(find.text('第 0 集 标题'), findsOneWidget);

    adapter.body = _rss(6);
    await tester.tap(find.byTooltip('刷新这一源（换一批）'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(adapter.calls, 2);
    expect(find.textContaining('换了一批'), findsOneWidget);
    expect(find.text('第 3 集 标题'), findsOneWidget,
        reason: '要换出没看过的集');
    expect(find.text('第 5 集 标题'), findsOneWidget);
    expect(find.text('第 0 集 标题'), findsNothing,
        reason: '换一批 = 旧的那批收起来，不是继续占着列表');
  });
}
