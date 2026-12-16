/// v2.40 听力录音稿服务行为测试（不联网：注入假直连 / 假官方 fetch / 假时间）。
///
/// 用户原话：「听力要支持原文全文的录音稿，并且随录音进度展示录音稿里的文字」。
/// 这里锁住 BRIEF v2.40 §1.1/§3 的抓取/缓存口径：
/// 1. NPR 单集页 `has-transcript` + `/transcripts/<id>` → 抓文稿页 → 抽句/去噪/
///    保留说话人；二次命中缓存不联网；
/// 2. 本机直连文稿页 403 → 回退官方 `DeepSeekSearchClient.fetch`（Markdown）；
/// 3. 旧重播集没有公开文稿 → 如实 noTranscript（30 天冷却），不硬凑、不编造；
/// 4. 临时失败 24h 冷却 / 内容不达标算无文稿 / 并发合并 / 30 天过期 / 脏数据容错。
/// 纯解析（HTML/Markdown 抽句、句切分、权重时间对齐）在 `listening_transcript_parse_test.dart`。
library;

import 'dart:async';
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
    hiveDir = await Directory.systemTemp.createTemp('hive_listening_tr');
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

  group('resolve：单集页 → 文稿页（直连）', () {
    test('NPR 形态：抽到句子/说话人、去掉噪声、写缓存；二次命中不联网', () async {
      int pageCalls = 0;
      int transcriptCalls = 0;
      int officialCalls = 0;
      Future<String?> direct(String url) async {
        if (url == kTranscriptEpisodeUrl) {
          pageCalls++;
          return episodeHtml(withTranscript: true);
        }
        if (url == kTranscriptStoryUrl) {
          transcriptCalls++;
          return transcriptHtml();
        }
        return null;
      }

      Future<String?> official(String url) async {
        officialCalls++;
        return null;
      }

      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(),
        directFetch: direct,
        officialFetch: official,
        now: t0,
      );
      expect(r.ok, isTrue);
      final ListeningTranscript tr = r.transcript!;
      expect(tr.sourceUrl, kTranscriptStoryUrl);
      expect(tr.estimated, isTrue);
      expect(pageCalls, 1);
      expect(transcriptCalls, 1);
      expect(officialCalls, 0);

      final List<TranscriptSentence> ss = tr.sentences;
      expect(ss.length, greaterThanOrEqualTo(8));
      expect(isValidTranscriptSentences(ss), isTrue);
      // 说话人保留：第一句属于 MARY LOUISE KELLY, HOST
      expect(ss.first.speaker, 'MARIELLE SEGARRA, HOST');
      expect(ss.first.text, startsWith('Today we are talking about sleep'));
      expect(
        ss.any((TranscriptSentence s) =>
            s.speaker == 'STEVEN LOCKLEY, SLEEP SCIENTIST'),
        isTrue,
      );
      // 噪声不进文稿
      final String all = ss.map((TranscriptSentence s) => s.text).join(' ');
      expect(all, isNot(contains('Sponsor Message')));
      expect(all, isNot(contains('Subscribe')));
      expect(all, isNot(contains('All rights reserved')));
      expect(all, isNot(contains('Read more')));
      expect(all, isNot(contains('SOUNDBITE')), reason: '音效提示不是要跟读的句子');
      // 文稿正文里不夹说话人前缀（MARIELLE SEGARRA / STEVEN LOCKLEY / 单字 SEGARRA/LOCKLEY）
      expect(all, isNot(contains('MARIELLE SEGARRA')));
      expect(all, isNot(contains('SEGARRA:')));
      expect(all, isNot(contains('LOCKLEY:')));
      // 时间比例：单调、首 0 末 1
      expect(ss.first.startFrac, 0);
      expect(ss.last.endFrac, 1);
      for (int i = 0; i < ss.length; i++) {
        expect(ss[i].endFrac, greaterThan(ss[i].startFrac));
        if (i > 0) expect(ss[i].startFrac, closeTo(ss[i - 1].endFrac, 1e-6));
      }

      // 缓存：第二次进同一集不再联网
      final ListeningTranscriptResult again =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(),
        directFetch: direct,
        officialFetch: official,
        now: t0.add(const Duration(days: 1)),
      );
      expect(again.ok, isTrue);
      expect(again.fromCache, isTrue);
      expect(pageCalls, 1);
      expect(transcriptCalls, 1);
      expect(
        ListeningTranscriptService.cached(
          'ep-tr-1',
          now: t0.add(const Duration(days: 1)),
        )!
            .sentences
            .length,
        ss.length,
      );
    });

    test('官方 fetch 回退（单集页直连失败 → 官方抓单集页；文稿页 403 → 官方 Markdown）', () async {
      int directCalls = 0;
      int officialCalls = 0;
      Future<String?> direct(String url) async {
        directCalls++;
        return null; // 模拟本机直连被 Akamai 403
      }

      Future<String?> official(String url) async {
        officialCalls++;
        if (url == kTranscriptEpisodeUrl) {
          return '# How to sleep better\n\n'
              '[Read the transcript]($kTranscriptStoryUrl)\n\nShow notes...';
        }
        if (url == kTranscriptStoryUrl) return transcriptMarkdown();
        return null;
      }

      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-official'),
        directFetch: direct,
        officialFetch: official,
        now: t0,
      );
      expect(r.ok, isTrue);
      expect(directCalls, greaterThanOrEqualTo(1));
      expect(officialCalls, greaterThanOrEqualTo(2));
      expect(r.transcript!.sourceUrl, kTranscriptStoryUrl);
      final List<TranscriptSentence> ss = r.transcript!.sentences;
      expect(isValidTranscriptSentences(ss), isTrue);
      expect(ss.first.speaker, 'MARIELLE SEGARRA, HOST');
      final String all = ss.map((TranscriptSentence s) => s.text).join(' ');
      expect(all, isNot(contains('Sponsor Message')));
      expect(all, isNot(contains('Support for NPR')));
      expect(all, isNot(contains('Skip to main content')));
      expect(all, contains('A short nap can be useful'));
    });

    test('文稿页直连 403 但单集页直连成功 → 只回退文稿页（官方 Markdown）', () async {
      int officialCalls = 0;
      Future<String?> direct(String url) async =>
          url == kTranscriptEpisodeUrl ? episodeHtml(withTranscript: true) : null;
      Future<String?> official(String url) async {
        officialCalls++;
        return url == kTranscriptStoryUrl ? transcriptMarkdown() : null;
      }

      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-fallback'),
        directFetch: direct,
        officialFetch: official,
        now: t0,
      );
      expect(r.ok, isTrue);
      expect(officialCalls, 1);
      expect(r.transcript!.sourceUrl, kTranscriptStoryUrl);
    });
  });

  group('无文稿 / 打不开 / 冷却 / 缓存', () {
    test('旧重播集没有公开文稿：noTranscript，30 天内不再抓；31 天后才再试', () async {
      int calls = 0;
      Future<String?> direct(String url) async {
        calls++;
        return episodeHtml(withTranscript: false);
      }

      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-none'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0,
      );
      expect(r.ok, isFalse);
      expect(r.failure, ListeningTranscriptFailure.noTranscript);
      expect(calls, 1);
      expect(
        ListeningTranscriptService.failureOf('ep-tr-none')?.failure,
        ListeningTranscriptFailure.noTranscript,
      );
      final Map<Object?, Object?> raw =
          (Hive.box(AppConstants.hiveBoxSettings)
                  .get(kListeningTranscriptCacheKey)! as Map)
              .cast<Object?, Object?>();
      final Map<Object?, Object?> entry =
          (raw[ListeningTranscriptService.cacheKeyOf('ep-tr-none')]! as Map)
              .cast<Object?, Object?>();
      expect(entry['reason'], 'noTranscript');

      // 10 天后仍在冷却：不抓
      final ListeningTranscriptResult again =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-none'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0.add(const Duration(days: 10)),
      );
      expect(again.failure, ListeningTranscriptFailure.noTranscript);
      expect(calls, 1);

      // 31 天后：允许再试（若来源后来补了文稿还能抓到）
      await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-none'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0.add(const Duration(days: 31)),
      );
      expect(calls, 2);
    });

    test('单集页打不开（直连+官方都失败）：unreachable，24h 冷却；25h 后重试成功', () async {
      int calls = 0;
      bool ok = false;
      Future<String?> direct(String url) async {
        calls++;
        if (!ok) return null;
        return url == kTranscriptEpisodeUrl
            ? episodeHtml(withTranscript: true)
            : transcriptHtml();
      }

      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-boom'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0,
      );
      expect(r.failure, ListeningTranscriptFailure.unreachable);
      expect(calls, 1);
      expect(
        ListeningTranscriptService.failureOf('ep-tr-boom')?.failure,
        ListeningTranscriptFailure.unreachable,
      );

      final ListeningTranscriptResult again =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-boom'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0.add(const Duration(hours: 2)),
      );
      expect(again.failure, ListeningTranscriptFailure.unreachable);
      expect(calls, 1, reason: '24h 冷却内不重试');

      ok = true;
      final ListeningTranscriptResult retry =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-boom'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0.add(const Duration(hours: 25)),
      );
      expect(retry.ok, isTrue);
      expect(calls, greaterThan(1));
      expect(ListeningTranscriptService.failureOf('ep-tr-boom'), isNull,
          reason: '成功要把失败记录清掉');
    });

    test('文稿页抓到了但内容不像文稿（太少/导航页）：不硬凑，记 noTranscript', () async {
      Future<String?> direct(String url) async {
        if (url == kTranscriptEpisodeUrl) {
          return episodeHtml(withTranscript: true);
        }
        return '<html><body><div class="transcript storytext">'
            '<p>Subscribe.</p><p>Home</p></div></body></html>';
      }

      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-junk'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0,
      );
      expect(r.ok, isFalse);
      expect(r.failure, ListeningTranscriptFailure.noTranscript);
    });

    test('文稿页直连和官方都拿不到：unreachable（不是无文稿）', () async {
      Future<String?> direct(String url) async =>
          url == kTranscriptEpisodeUrl ? episodeHtml(withTranscript: true) : null;
      Future<String?> official(String url) async => null;

      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-blocked'),
        directFetch: direct,
        officialFetch: official,
        now: t0,
      );
      expect(r.failure, ListeningTranscriptFailure.unreachable);
      expect(ListeningTranscriptService.cached('ep-tr-blocked'), isNull);
    });

    test('link 为空/非 http：直接 noTranscript、不抓、不写缓存；补上 link 能抓', () async {
      int calls = 0;
      Future<String?> direct(String url) async {
        calls++;
        return url == kTranscriptEpisodeUrl
            ? episodeHtml(withTranscript: true)
            : transcriptHtml();
      }

      expect(
        (await ListeningTranscriptService.resolve(
          transcriptEpisode(id: 'ep-tr-nolink', link: ''),
          directFetch: direct,
          officialFetch: (_) async => null,
          now: t0,
        ))
            .failure,
        ListeningTranscriptFailure.noTranscript,
      );
      expect(
        (await ListeningTranscriptService.resolve(
          transcriptEpisode(id: 'ep-tr-nolink', link: 'ftp://example.com/ep'),
          directFetch: direct,
          officialFetch: (_) async => null,
          now: t0,
        ))
            .failure,
        ListeningTranscriptFailure.noTranscript,
      );
      expect(calls, 0);
      expect(ListeningTranscriptService.failureOf('ep-tr-nolink'), isNull);

      final ListeningTranscriptResult ok =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-nolink'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0,
      );
      expect(ok.ok, isTrue);
      expect(calls, 2);
    });

    test('成功缓存 30 天过期：29 天命中，31 天重抓；脏数据当没有；封顶 120 条', () async {
      int pages = 0;
      Future<String?> direct(String url) async {
        if (url == kTranscriptEpisodeUrl) {
          pages++;
          return episodeHtml(withTranscript: true);
        }
        return transcriptHtml();
      }

      bool ok = false;
      final ListeningTranscriptResult r =
          await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-ttl'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0,
      );
      ok = r.ok;
      expect(ok, isTrue);
      expect(pages, 1);
      await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-ttl'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0.add(const Duration(days: 29)),
      );
      expect(pages, 1);
      await ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-ttl'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0.add(const Duration(days: 31)),
      );
      expect(pages, 2);

      // 脏缓存
      expect(parseListeningTranscriptCache('不是 map'), isEmpty);
      expect(
        parseListeningTranscriptCache(<String, Object?>{
          'x': 'bad',
          'y': <String, Object?>{'at': 'oops', 'sentences': <Object?>[]},
          'z': <String, Object?>{'at': 1, 'reason': '???'},
        })['z']!.failure,
        ListeningTranscriptFailure.unreachable,
        reason: '认不出的失败原因按临时失败(24h 可重试),不永久拉黑',
      );
      await Hive.box(AppConstants.hiveBoxSettings)
          .put(kListeningTranscriptCacheKey, '不是 map');
      expect(ListeningTranscriptService.cached('ep-tr-ttl'), isNull);

      // 封顶 120 条，丢最旧
      final Map<String, ListeningTranscriptEntry> all =
          <String, ListeningTranscriptEntry>{
        for (int i = 1; i <= 125; i++)
          'k$i': ListeningTranscriptEntry(
            at: t0.add(Duration(minutes: i)),
            transcript: ListeningTranscript(
              sentences: const <TranscriptSentence>[
                TranscriptSentence(text: 'Hi.', startFrac: 0, endFrac: 1),
              ],
              sourceUrl: 'https://example.com/$i',
              fetchedAt: t0,
            ),
          ),
      };
      final Map<String, ListeningTranscriptEntry> capped =
          capListeningTranscriptCache(all);
      expect(capped.length, kListeningTranscriptCacheMax);
      expect(capped.containsKey('k1'), isFalse);
      expect(capped.containsKey('k125'), isTrue);
    });

    test('同一集并发两次 resolve：只抓一次，两边拿同一份结果', () async {
      int pageCalls = 0;
      final Completer<String?> gate = Completer<String?>();
      Future<String?> direct(String url) async {
        if (url == kTranscriptEpisodeUrl) {
          pageCalls++;
          return episodeHtml(withTranscript: true);
        }
        return gate.future;
      }

      final Future<ListeningTranscriptResult> a =
          ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-same'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0,
      );
      final Future<ListeningTranscriptResult> b =
          ListeningTranscriptService.resolve(
        transcriptEpisode(id: 'ep-tr-same'),
        directFetch: direct,
        officialFetch: (_) async => null,
        now: t0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(pageCalls, 1, reason: '并发第二次必须复用第一次的请求');
      gate.complete(transcriptHtml());
      final ListeningTranscriptResult r1 = await a;
      final ListeningTranscriptResult r2 = await b;
      expect(r1.ok, isTrue);
      expect(r2.ok, isTrue);
      expect(pageCalls, 1);
      expect(r1.transcript!.sentences.length, r2.transcript!.sentences.length);
    });
  });
}
