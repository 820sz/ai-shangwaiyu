/// v2.40 无文稿页回退：官方搜索按标题找原集文稿（可注入假搜索，不联网）。
///
/// 用户截图那集（Nov 27 Life Kit counterfeit rerun）本集 `no-transcript`，
/// 但 2024-10-22 原集有公开文稿 `/transcripts/1211483966`；这里锁住：
/// 本集无文稿 → 搜索找到原集文稿页 → 走现有「直连→官方 fetch→解析」→ 缓存；
/// 搜索失败/无结果 → 如实 noTranscript（30 天冷却）；找到但抓取失败 → unreachable
/// （24h 可重试）；非 npr.org 单集不调用搜索。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_transcript.dart';

import 'listening_transcript_fixtures.dart';

void main() {
  late Directory hiveDir;
  final DateTime t0 = DateTime(2026, 12, 16, 9);

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('hive_listening_tr_search');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningTranscriptService.debugDisableWrites = false;
    await ListeningTranscriptService.clearAllForTest();
  });

  tearDown(() async {
    ListeningTranscriptService.debugDisableWrites = false;
    await Hive.deleteFromDisk();
    hiveDir.deleteSync(recursive: true);
  });
  group('无文稿页回退：官方搜索按标题找原集文稿（v2.40 补）', () {
    test('Nov 27 rerun 本集 no-transcript → 搜索找到 2024 原集文稿页 → 解析成功并缓存', () async {
      final List<String> queries = <String>[];
      int transcriptFetches = 0;
      Future<String?> direct(String url) async {
        if (url == kNov27EpisodeUrl) return nov27EpisodeHtml();
        if (url == kNov27OriginalTranscriptUrl) {
          transcriptFetches++;
          return transcriptHtml();
        }
        return null;
      }

      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        nov27Episode(),
        directFetch: direct,
        officialFetch: (_) async => null,
        search: (String q) async {
          queries.add(q);
          return <String>[
            'https://www.npr.org/2026/10/22/nx-s1-1211483/'
                'how-to-avoid-counterfeit-and-unsafe-products-online',
            kNov27OriginalTranscriptUrl,
          ];
        },
        now: t0,
      );
      expect(r.ok, isTrue);
      expect(r.transcript!.sourceUrl, kNov27OriginalTranscriptUrl);
      expect(queries, hasLength(1));
      expect(queries.single,
          contains('How to avoid counterfeit and unsafe products online'));
      expect(queries.single.toLowerCase(), contains('transcript'));
      expect(transcriptFetches, 1);
      final List<TranscriptSentence> ss = r.transcript!.sentences;
      expect(isValidTranscriptSentences(ss), isTrue);
      expect(ss.first.text, startsWith('Today we are talking about sleep'));

      // 成功缓存：第二次进同一集不抓页、不搜索
      final ListeningTranscriptResult again =
          await ListeningTranscriptService.resolve(
        nov27Episode(),
        directFetch: direct,
        officialFetch: (_) async => null,
        search: (String q) async {
          queries.add(q);
          return null;
        },
        now: t0.add(const Duration(days: 1)),
      );
      expect(again.ok, isTrue);
      expect(again.fromCache, isTrue);
      expect(queries, hasLength(1));
      expect(transcriptFetches, 1);
    });

    test('搜索不可用/无结果/结果里没有文稿页 → 如实 noTranscript，30 天冷却', () async {
      for (final String mode in <String>['null', 'empty', 'junk']) {
        final String id = 'ep-tr-search-$mode';
        int searches = 0;
        Future<List<String>?> searcher(String q) async {
          searches++;
          if (mode == 'null') return null;
          if (mode == 'empty') return <String>[];
          return <String>[
            'https://www.npr.org/2026/10/22/nx-s1-other-episode',
            'https://example.com/transcripts/123',
          ];
        }

        final ListeningTranscriptResult r =
            await ListeningTranscriptService.resolve(
          nov27Episode(id: id),
          directFetch: (String u) async =>
              u == kNov27EpisodeUrl ? nov27EpisodeHtml() : null,
          officialFetch: (_) async => null,
          search: searcher,
          now: t0,
        );
        expect(r.ok, isFalse, reason: mode);
        expect(r.failure, ListeningTranscriptFailure.noTranscript, reason: mode);
        expect(searches, 1, reason: mode);
        expect(ListeningTranscriptService.failureOf(id)?.failure,
            ListeningTranscriptFailure.noTranscript,
            reason: mode);

        // 10 天内冷却：不再抓页/搜索
        await ListeningTranscriptService.resolve(
          nov27Episode(id: id),
          directFetch: (_) async {
            searches += 100;
            return null;
          },
          officialFetch: (_) async => null,
          search: searcher,
          now: t0.add(const Duration(days: 10)),
        );
        expect(searches, 1, reason: '$mode: 冷却期内不该再搜');
      }
    });

    test('搜索到文稿页但抓取失败 → unreachable（24h，可重试；不是无文稿）', () async {
      int searches = 0;
      bool failTranscript = true;
      Future<String?> direct(String url) async {
        if (url == kNov27EpisodeUrl) return nov27EpisodeHtml();
        if (url == kNov27OriginalTranscriptUrl) {
          return failTranscript ? null : transcriptHtml();
        }
        return null;
      }

      Future<List<String>?> searcher(String q) async {
        searches++;
        return <String>[kNov27OriginalTranscriptUrl];
      }

      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        nov27Episode(id: 'ep-tr-search-fail'),
        directFetch: direct,
        officialFetch: (_) async => null,
        search: searcher,
        now: t0,
      );
      expect(r.failure, ListeningTranscriptFailure.unreachable);
      expect(searches, 1);

      await ListeningTranscriptService.resolve(
        nov27Episode(id: 'ep-tr-search-fail'),
        directFetch: direct,
        officialFetch: (_) async => null,
        search: searcher,
        now: t0.add(const Duration(hours: 2)),
      );
      expect(searches, 1, reason: '24h 冷却内不再搜索');

      failTranscript = false;
      final ListeningTranscriptResult retry =
          await ListeningTranscriptService.resolve(
        nov27Episode(id: 'ep-tr-search-fail'),
        directFetch: direct,
        officialFetch: (_) async => null,
        search: searcher,
        now: t0.add(const Duration(hours: 25)),
      );
      expect(retry.ok, isTrue);
      expect(searches, 2);
    });

    test('非 npr.org 单集没有文稿：不调用搜索（搜索只救 NPR 旧集）', () async {
      int searches = 0;
      final ListeningEpisode ep = transcriptEpisode(
        id: 'ep-tr-other',
        link: 'https://example.com/podcast/ep-1',
        title: 'Some other show',
      );
      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        ep,
        directFetch: (_) async => '<html><body><p>No transcript here.</p></body></html>',
        officialFetch: (_) async => null,
        search: (String q) async {
          searches++;
          return <String>[kNov27OriginalTranscriptUrl];
        },
        now: t0,
      );
      expect(r.failure, ListeningTranscriptFailure.noTranscript);
      expect(searches, 0);
    });
  });
}
