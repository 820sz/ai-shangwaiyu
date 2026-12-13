import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/providers/article_provider.dart';
import 'package:readflow/providers/vocab_provider.dart';
import 'package:readflow/screens/input/input_home.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/material_cover_backfill.dart';
import 'package:readflow/widgets/material_cover.dart';

/// B4-2 · 输入首页「继续读」卡片的封面行为。
///
/// 用户 12-13 原话：「首页的'继续读'没有了原来的材料爬图功能」。
/// 这条测试按用户看到的顺序验收：
/// 1. 材料有真实封面（`cover_url`）→ 继续读卡片就把这张图交给封面组件（显示真图）；
/// 2. 材料没有封面 → 继续读卡片照常显示**排版封面**（imageUrl 为空，不空白、不破图）；
/// 3. 没封面的老材料后台补抓失败 → 不抛异常、记进失败表（下次不再反复抓）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tmp = await Directory.systemTemp.createTemp('rf_input_home_cover');
    await databaseFactory.setDatabasesPath(tmp.path);
    await DatabaseService.resetForTest();
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    await DatabaseService.resetForTest();
    // 项目纪律：不在这里 await Hive.close()
    if (tmp.existsSync()) {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  /// 插一份"读到一半"的材料（继续读卡片只认 percent > 0 且未读完）。
  Future<int> seedReadingMaterial({
    required String title,
    String? coverUrl,
    String url = '',
  }) async {
    final db = await DatabaseService.database;
    final id = await db.insert('materials', <String, Object?>{
      'kind': 'news',
      'source': 'npr',
      'source_id': 'seed-$title',
      'title': title,
      'url': url,
      'cover_url': coverUrl,
      'cefr': 'B2',
      'word_count': 900,
      'est_minutes': 6,
      'coverage': 0.95,
      'origin': 'feed',
      'created_at': DateTime.now().toIso8601String(),
    });
    await db.insert('material_progress', <String, Object?>{
      'material_id': id,
      'percent': 42.0,
      'minutes': 3,
      'updated_at': DateTime.now().toIso8601String(),
    });
    return id;
  }

  /// 进输入首页并等首帧后的异步读（书架/词库/难度建议）跑完。
  Future<void> pumpInputHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<VocabProvider>(create: (_) => VocabProvider()),
          ChangeNotifierProvider<ArticleProvider>(
            create: (_) => ArticleProvider(),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          // 关掉入场动画的 Future.delayed，避免用例结束时残留 pending timer
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const InputHomeScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1200)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// 「继续读」Hero 上那个封面组件
  MaterialCover continueCover(WidgetTester tester) {
    final finder = find.byType(MaterialCover);
    expect(finder, findsWidgets, reason: '继续读卡片必须有封面位（有图显示图，没图显示排版封面）');
    // Hero 是页面上第一个封面（其余是下方列表里的缩略图）
    return tester.widget<MaterialCover>(finder.first);
  }

  /// 用例收尾：把页面的异步尾巴（封面补抓的超时计时器、词库/文章加载）放干净，
  /// 再卸掉页面。不收尾的话 flutter_test 会报 "A Timer is still pending"。
  Future<void> finishInputHome(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 3)),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    // 假时钟往前推，让后台补抓那 12 秒超时计时器走完（不等真实 12 秒）
    await tester.pump(const Duration(seconds: 15));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
  }

  testWidgets('材料有真实封面 → 继续读卡片把这张图交给封面组件', (tester) async {
    await tester.runAsync(() async {
      await seedReadingMaterial(
        title: 'Seeded NPR feature',
        coverUrl: 'https://cdn.example.com/seeded-cover.jpg',
      );
    });

    await pumpInputHome(tester);

    expect(find.text('继续读'), findsWidgets);
    final cover = continueCover(tester);
    expect(cover.imageUrl, 'https://cdn.example.com/seeded-cover.jpg');
    expect(tester.takeException(), isNull);

    await finishInputHome(tester);
  });

  testWidgets('材料没有封面 → 照常显示排版封面（不空白、不抛异常）', (tester) async {
    late int materialId;
    await tester.runAsync(() async {
      materialId = await seedReadingMaterial(
        title: 'Seed without cover',
        // 有原文地址、没有封面 = 老数据的典型样子（补抓要么在后面补上，要么留排版封面）
        url: 'https://example.com/seed-without-cover',
      );
    });

    await pumpInputHome(tester);

    expect(find.text('继续读'), findsWidgets);
    // 首帧：还没抓到图 → 封面组件的 imageUrl 为空 → 画的是程序化排版封面
    final cover = continueCover(tester);
    expect(cover.imageUrl, isNull);
    expect(tester.takeException(), isNull);

    // 后台补抓在测试环境里必然失败（flutter_test 把所有 HTTP 变成 400）——
    // 要求：不抛异常，并把这条记进失败表（下次进首页不再反复抓）
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1500)),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      MaterialCoverBackfill.coverFetchFailed(materialId),
      isTrue,
      reason: '抓不到要记下来，否则每次进首页都会重新等一遍超时',
    );

    await finishInputHome(tester);
  });
}
