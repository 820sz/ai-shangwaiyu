/// v2.42 听力进度：存整集字段修「继续听」丢 link；旧进度从收藏补全；音频续播位置。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_reader_material.dart';
import 'package:readflow/services/listening/listening_store.dart';

ListeningEpisode _ep({String id = 'ep-progress'}) => ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: 'How to sleep better',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: 'https://example.com/$id',
      summary: 'Sleep tips.',
      published: 'Tue, 22 Dec 2026',
      author: 'NPR',
      imageUrl: 'https://img.example.com/$id.jpg',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_listening_reader_store');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  setUp(() async {
    await Hive.box(AppConstants.hiveBoxSettings).clear();
  });

  tearDownAll(() {
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('saveProgress 存整集字段，继续听能还原 link；完成不续播', () async {
    final ListeningEpisode ep = _ep();
    await ListeningStore.saveProgress(
      episode: ep,
      position: const Duration(seconds: 75),
    );
    final ListeningProgress? p = ListeningStore.latestUnfinished();
    expect(p, isNotNull);
    expect(p!.link, ep.link);
    final ListeningEpisode? restored = p.toEpisode();
    expect(restored, isNotNull);
    expect(restored!.link, ep.link);
    expect(restored.summary, ep.summary);
    expect(restored.imageUrl, ep.imageUrl);
    expect(restored.author, ep.author);
    expect(
      listeningReaderInitialPosition('npr_life_kit:ep-progress'),
      const Duration(seconds: 75),
    );
    expect(listeningReaderInitialPosition('npr_life_kit:none'), Duration.zero);
    expect(
      ListeningStore.progressForMaterialSourceId('npr_life_kit:ep-progress')
          ?.episodeId,
      'ep-progress',
    );

    await ListeningStore.saveProgress(
      episode: ep,
      position: const Duration(seconds: 75),
      finished: true,
    );
    expect(
      listeningReaderInitialPosition('npr_life_kit:ep-progress'),
      Duration.zero,
    );
    expect(ListeningStore.progressForMaterialSourceId('npr_life_kit:ep-progress')
        ?.finished, isTrue);
  });

  test('老进度（无 link）且该集在收藏里 → 自动补全 link，继续听仍能找公开稿', () async {
    final ListeningEpisode ep = _ep();
    final box = Hive.box(AppConstants.hiveBoxSettings);
    await box.put(ListeningStore.keySaved, <Object?>[ep.toMap()]);
    await box.put(ListeningStore.keyProgress, <String, Object?>{
      'ep-progress': <String, Object?>{
        'title': ep.title,
        'sourceId': ep.sourceId,
        'audioUrl': ep.audioUrl,
        'positionSec': 44,
        'finished': false,
        'updatedAt': '2026-12-22T10:00:00.000',
      },
    });
    final ListeningEpisode? oldRestored =
        ListeningStore.latestUnfinished()?.toEpisode();
    expect(oldRestored, isNotNull);
    expect(oldRestored!.link, ep.link);
    expect(ListeningStore.progressOf('ep-progress')?.link, ep.link);
    // 未知 / 非未完成不进「继续听」。
    expect(
      ListeningStore.latestUnfinished()?.position,
      const Duration(seconds: 44),
    );
  });
}
