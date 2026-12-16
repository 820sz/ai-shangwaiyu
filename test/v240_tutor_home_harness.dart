/// v2.40 助理「今天做什么」每日任务（W4）测试公共脚手架：
/// 字体/主题（预览渲染用）、真实 Hive + FFI SQLite 环境、种子任务、
/// 带 Provider 的真实 `TutorHomeScreen` 挂载与"有界等待"助手。
///
/// 测试不连网；DB/Hive 用真实实现（在 `tester.runAsync` 里推进），与
/// `tutor_pages_test.dart` 同一套环境习惯。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/providers/bookmark_provider.dart';
import 'package:readflow/providers/stats_provider.dart';
import 'package:readflow/providers/vocab_provider.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/tutor_daily_plan_store.dart';
import 'package:readflow/services/tutor_snapshot.dart';

const String kTutorFF = 'PreviewCJK';

Future<void> tutorLoadFonts() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
    r'C:\Windows\Fonts\msyh.ttc',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader('Ahem')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(kTutorFF)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> tutorLoadIcons() async {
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

ThemeData tutorTheme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: kTutorFF),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: kTutorFF),
    // flutter_tester 无系统 CJK 字体：Material 按钮/确认框的文字样式不带
    // fontFamily 会渲染成方框（同 material_hub_button_render_test 的 T9 坑）。
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(
            fontFamily: kTutorFF,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(
            fontFamily: kTutorFF,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

/// 打开真实 Hive + FFI SQLite 环境（每个测试一份临时目录）。
Future<Directory> setUpTutorEnv() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final Directory tmp = await Directory.systemTemp.createTemp('rf_tutor_w4');
  await databaseFactory.setDatabasesPath(tmp.path);
  await DatabaseService.resetForTest();
  Hive.init(tmp.path);
  await Hive.openBox(AppConstants.hiveBoxSettings);
  TutorDailyPlan.resetInFlightForTest();
  await TutorDailyPlan.clearMarkersForTest();
  return tmp;
}

/// 收尾（不 await Hive.close()，项目纪律）。
/// 收尾：关库、删库文件、删临时目录。
///
/// Hive 关闭必须带上限：widget 用例里生产代码的 Hive 写入（如计划标记
/// `tutor_plan_day`）发生在 fake-async zone，用例体跑完后 `Hive.close()` /
/// `Hive.deleteFromDisk()` 可能一直等写队列 flush（实测 body 全部跑完仍卡在
/// `Hive.close()` 直到用例超时）。给 3 秒上限即放行；单用例文件随后进程退出，
/// 多用例的渲染文件 Hive 写入在 `runAsync`（真实 zone），close 正常完成。
Future<void> tearDownTutorEnv(Directory tmp) async {
  TutorDailyPlan.resetInFlightForTest();
  await DatabaseService.resetForTest();
  try {
    await Hive.close().timeout(const Duration(seconds: 3));
  } catch (_) {}
  try {
    await databaseFactory.deleteDatabase(
      '${tmp.path}${Platform.pathSeparator}${AppConstants.dbName}',
    );
  } catch (_) {}
  if (tmp.existsSync()) {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  }
}

/// 真实加载 dashboard（复盘/建议/今日任务都走生产组装）。
Future<TutorDashboard> loadTutorDash({DateTime? now}) =>
    TutorSnapshotService.load(now: now ?? DateTime.now());

/// 真实读今天的任务行（created_at 时间线顺序）。
Future<List<Map<String, Object?>>> loadTutorRows({DateTime? now}) =>
    DatabaseService.getTutorTasks(now ?? DateTime.now());

/// 种一条任务（默认 auto；custom 传 origin:'custom'）。
Future<int> seedTask(
  DateTime now, {
  required String kind,
  required String title,
  required int minutes,
  String reason = '',
  String goalTag = '',
  String origin = 'auto',
  String status = 'pending',
}) =>
    DatabaseService.insertTutorTask(
      planDate: now,
      kind: kind,
      title: title,
      targetMinutes: minutes,
      origin: origin,
      status: status,
      goalTag: goalTag,
      payload: reason.isEmpty
          ? null
          : <String, Object?>{'reason': reason, 'jump': kind, 'jumpArg': null},
    );

/// 真实页面宿主：Provider（页面 `context.watch<StatsProvider>()` 需要）+ 主题 +
/// 禁用动画。`home` 通常是 `TutorHomeScreen(previewDashboard:…, previewTasks:…)`
/// 或 `TutorReviewScreen(dashboard:…)`。
Widget tutorApp({required Widget home, bool dark = false}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<StatsProvider>(create: (_) => StatsProvider()),
      ChangeNotifierProvider<VocabProvider>(create: (_) => VocabProvider()),
      ChangeNotifierProvider<BookmarkProvider>(create: (_) => BookmarkProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: tutorTheme(dark),
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: home,
    ),
  );
}

/// 等真实 I/O 落地：交替"推帧 + 给真实事件循环时间"，直到条件成立或轮数用完。
///
/// 为什么轮数给得大（160）：页面一次 `_refresh` / 复盘 `_reload` 是"读 Hive →
/// 读 SQLite 若干表 → 写快照"的**串行长链**；在 fake-async 里每个真实 await 都要
/// 靠一轮 runAsync 窗口推进。轮数小（40）会在条件成立前提前放弃，看起来像"没反应"。
/// 条件一旦成立立刻返回，不白等。
Future<bool> settleTutor(
  WidgetTester tester,
  bool Function() done, {
  int maxRounds = 160,
  int ms = 40,
}) async {
  for (int r = 0; r < maxRounds; r++) {
    await tester.pump(const Duration(milliseconds: 40));
    await tester.runAsync(
      () => Future<void>.delayed(Duration(milliseconds: ms)),
    );
    await tester.pump(const Duration(milliseconds: 40));
    if (done()) {
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      return true;
    }
  }
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return false;
}

/// 在**测试 zone** 里发起真实异步（查库 / `TutorDailyPlan.ensure...` 等），交替
/// pump + runAsync 等它完成 —— 不要写成 `tester.runAsync(() async => 直接查库)`：
/// 若上一笔在 fake zone 发起的 DB 查询或 `TutorDailyPlan` in-flight future 还占着
/// 串行队列（它的续体要靠 pump 才推进），runAsync 里会死等它 → 整个用例挂住。
Future<T> awaitTutor<T>(
  WidgetTester tester,
  Future<T> future, {
  int maxRounds = 200,
}) async {
  bool done = false;
  T? value;
  Object? error;
  StackTrace? stack;
  future.then(
    (T v) {
      value = v;
      done = true;
    },
    onError: (Object e, StackTrace st) {
      error = e;
      stack = st;
      done = true;
    },
  );
  final bool ok = await settleTutor(tester, () => done, maxRounds: maxRounds);
  if (!ok) {
    throw StateError('awaitTutor: future 未在 $maxRounds 轮内完成');
  }
  if (error != null) {
    Error.throwWithStackTrace(error!, stack ?? StackTrace.current);
  }
  return value as T;
}

/// 等页面发起的计划操作（ensure/refresh/clear）全部落地：in-flight 清空。
Future<bool> settleTutorIdle(WidgetTester tester, {int maxRounds = 200}) =>
    settleTutor(tester, () => !TutorDailyPlan.hasInFlightForTest,
        maxRounds: maxRounds);

/// 排空后台任务（如 `WidgetService.sync()` 未 await 的 DB 串行链）：
/// 仅用于收尾/在 `runAsync` 直接读库前的保险；优先用 [awaitTutor]。
Future<void> drainTutor(WidgetTester tester, {int rounds = 16, int ms = 40}) async {
  for (int r = 0; r < rounds; r++) {
    await tester.pump(const Duration(milliseconds: 40));
    await tester.runAsync(
      () => Future<void>.delayed(Duration(milliseconds: ms)),
    );
  }
  await tester.pump(const Duration(milliseconds: 60));
}

/// 用例收尾：等 in-flight/后台链落定 → 拆树 → 把 SnackBar/路由等短计时器跑完
/// （顺序照 `tutor_pages_test._render`：先卸树再 pump 计时器，避免残留 timer）。
Future<void> finishTutor(WidgetTester tester) async {
  await settleTutorIdle(tester, maxRounds: 60);
  await drainTutor(tester);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 6));
  await tester.pump();
}
