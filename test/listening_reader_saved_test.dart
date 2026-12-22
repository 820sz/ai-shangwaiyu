/// v2.42 收藏的集弹层：每行有「读稿」入口（390 宽不溢出）。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_home_body.dart';
import 'package:readflow/screens/input/listening/listening_read_button.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_reachability.dart';
import 'package:readflow/services/listening/listening_store.dart';

ListeningEpisode _ep(String id) => ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: 'How to sleep better',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: 'https://example.com/$id',
      summary: 'Sleep tips.',
      author: 'NPR',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_listening_reader_saved');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningReachability.debugProbe = (String feedUrl) async => true;
    ListeningReachability.debugDisableWrites = true;
  });

  tearDownAll(() {
    ListeningReachability.debugProbe = null;
    ListeningReachability.debugDisableWrites = false;
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('收藏的集弹层：每行都有「读稿」入口，390 宽不溢出', (tester) async {
    await tester.runAsync(() async {
      await Hive.box(AppConstants.hiveBoxSettings).put(
        ListeningStore.keySaved,
        <Object?>[_ep('ep-saved-1').toMap(), _ep('ep-saved-2').toMap()],
      );
    });
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: const ListeningHomeBody(),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 150));
    final Finder saved = find.text('收藏的集');
    await tester.ensureVisible(saved);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(saved);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(listeningReadButtonKey('ep-saved-1')), findsOneWidget);
    expect(find.byKey(listeningReadButtonKey('ep-saved-2')), findsOneWidget);
    expect(find.text('读稿'), findsNWidgets(2));
    expect(find.text('How to sleep better'), findsNWidgets(2));
  });
}
