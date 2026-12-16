/// 听力录音稿服务（v2.40）：按单集找**来源公开的真实文稿** + 按集缓存/冷却/并发。
///
/// 用户原话：「听力要支持原文全文的录音稿，并且随录音进度展示录音稿里的文字」。
/// 边界（BRIEF v2.40 §0 已核实）：**只做来源公开的真实文稿**；找不到/抓不到
/// 就如实说「这一集没有公开文稿」，绝不拿 AI 扩写冒充逐字稿；也不做 AI 自动转写。
///
/// 流程（每步可注入，测试不联网）：
/// 1. 单集页 `episode.link`：直连浏览器 UA GET；403/空/失败 → 官方
///    `DeepSeekSearchClient.fetch`（服务端抓，返回 Markdown）回退；
/// 2. 从页面找文稿入口：`/transcripts/<id>`（NPR）或 href 含 transcript；
///    页面本身有 `div.transcript.storytext` / 文稿标题时直接解析；都没有 →
///    `noTranscript`；单集页根本打不开 → `unreachable`；
/// 3. 抓文稿页：先直连（NPR 本机 Akamai 403）→ 失败/内容不达标回退官方 fetch；
///    解析见 `listening_transcript_extract.dart`，不达标（<120 词/<8 句）→ 无文稿；
/// 4. 时间对齐：官方文稿无时间戳 → 按朗读权重存相对比例 `startFrac/endFrac`
///    （`listening_transcript_parse.dart`），UI 用比例 × 音频时长；
/// 5. 缓存：Hive `listening_transcript_cache`：成功 `{at, sourceUrl, sentences}`
///    30 天过期；失败 `{at, reason}`：临时失败 24h、无文稿 30 天；上限 120 集；
///    同集并发 `_inFlight` 合并；**绝不抛**；`force: true` 绕过冷却（用户点重试）。
///
/// 模型/缓存条目/纯解析分别在 `listening_transcript_models.dart` 与
/// `listening_transcript_{parse,extract}.dart`（本文件只做抓取编排 + Hive 读写，
/// 保持单文件 <20KB 的提交闸门）。全部经本文件 re-export，调用方只 import 一个。
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:hive_flutter/hive_flutter.dart';

import '../../config/constants.dart';
import '../material_cover_backfill.dart' show usableMaterialCoverUrl;
import 'listening_catalog.dart';
import 'listening_cover.dart' show ListeningCoverService;
import 'listening_transcript_extract.dart';
import 'listening_transcript_models.dart';
import 'listening_transcript_net.dart';
import 'listening_transcript_parse.dart';

export 'listening_transcript_extract.dart'
    show
        markdownHasTranscriptHeading,
        pageDeclaresTranscript,
        pageHasTranscriptBlock,
        parseTranscriptHtml,
        parseTranscriptMarkdown,
        pickTranscriptUrlFromSearch,
        sentencesFromParagraphs,
        transcriptSearchQuery,
        transcriptUrlFromPage;
export 'listening_transcript_models.dart';
export 'listening_transcript_net.dart'
    show
        debugInjectTranscriptDio,
        defaultDirectFetch,
        defaultOfficialFetch,
        defaultTranscriptSearch;
export 'listening_transcript_parse.dart'
    show
        TranscriptLine,
        TranscriptSentence,
        activeTranscriptIndex,
        buildTranscriptTimeline,
        isValidTranscriptSentences,
        kTranscriptMaxSentenceChars,
        splitLongTranscriptSentence,
        splitTranscriptSentences,
        transcriptSentenceStart,
        transcriptSentenceWeight;

class ListeningTranscriptService {
  ListeningTranscriptService._();

  static final Map<String, Future<ListeningTranscriptResult>> _inFlight =
      <String, Future<ListeningTranscriptResult>>{};

  /// 仅测试用：置 true 后不写盘（widget 测试假时钟里不碰真实写盘）。
  @visibleForTesting
  static bool debugDisableWrites = false;

  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }

  /// episode.id → 缓存 key（与封面共用长 guid 哈希口径）。
  static String cacheKeyOf(String episodeId) =>
      ListeningCoverService.cacheKeyOf(episodeId);

  static Map<String, ListeningTranscriptEntry> _readCache() {
    final Box<dynamic>? box = _box;
    if (box == null) return <String, ListeningTranscriptEntry>{};
    try {
      return parseListeningTranscriptCache(
        box.get(kListeningTranscriptCacheKey),
      );
    } catch (e) {
      debugPrint('ReadFlow 读取听力文稿缓存失败(按空处理): $e');
      return <String, ListeningTranscriptEntry>{};
    }
  }

  /// 已缓存的可用文稿（成功且未过期）；没有/脏数据 → null。
  static ListeningTranscript? cached(String episodeId, {DateTime? now}) {
    final String key = cacheKeyOf(episodeId);
    if (key.isEmpty) return null;
    final ListeningTranscriptEntry? e = _readCache()[key];
    if (e == null || !e.isSuccess) return null;
    final DateTime at = now ?? DateTime.now();
    if (!e.isFresh(at)) return null;
    return e.transcript;
  }

  /// 失败记录（测试/诊断用）。
  static TranscriptFailureEntry? failureOf(String episodeId) {
    final String key = cacheKeyOf(episodeId);
    if (key.isEmpty) return null;
    final ListeningTranscriptEntry? e = _readCache()[key];
    final ListeningTranscriptFailure? f = e?.failure;
    if (e == null || f == null) return null;
    return TranscriptFailureEntry(at: e.at, failure: f);
  }

  /// 解析一集的录音稿；**永不抛**、不阻塞播放（页面后台调用，结果回来再 setState）。
  ///
  /// [force] = 用户点「重试」时绕过失败冷却。
  static Future<ListeningTranscriptResult> resolve(
    ListeningEpisode ep, {
    TranscriptDirectFetcher? directFetch,
    TranscriptOfficialFetcher? officialFetch,
    TranscriptUrlSearcher? search,
    DateTime? now,
    Duration timeout = kListeningTranscriptFetchTimeout,
    bool force = false,
  }) async {
    try {
      final String key = cacheKeyOf(ep.id);
      final DateTime at = now ?? DateTime.now();
      if (key.isNotEmpty && !force) {
        final ListeningTranscriptEntry? entry = _readCache()[key];
        if (entry != null) {
          if (entry.isSuccess && entry.isFresh(at)) {
            return ListeningTranscriptResult.ok(
              entry.transcript!,
              fromCache: true,
            );
          }
          final ListeningTranscriptFailure? f = entry.failure;
          if (f != null && entry.inCooldown(at)) {
            return ListeningTranscriptResult.failed(f);
          }
        }
      }
      final String pageUrl = ep.link.trim();
      // 没有单集链接:没法找文稿 → 如实无文稿(不写缓存,link 以后补上还能抓)
      if (!usableMaterialCoverUrl(pageUrl)) {
        return const ListeningTranscriptResult.noTranscript();
      }
      if (key.isNotEmpty) {
        final Future<ListeningTranscriptResult>? running = _inFlight[key];
        if (running != null) return running;
      }
      final Future<ListeningTranscriptResult> job = _fetchAndStore(
        key: key,
        episode: ep,
        pageUrl: pageUrl,
        direct: directFetch,
        official: officialFetch,
        search: search,
        at: at,
        timeout: timeout,
      );
      if (key.isEmpty) return await job;
      _inFlight[key] = job;
      try {
        return await job;
      } finally {
        if (identical(_inFlight[key], job)) _inFlight.remove(key);
      }
    } catch (e) {
      debugPrint('ReadFlow 解析听力文稿失败(按打不开处理): $e');
      return const ListeningTranscriptResult.unreachable();
    }
  }

  static Future<ListeningTranscriptResult> _fetchAndStore({
    required String key,
    required ListeningEpisode episode,
    required String pageUrl,
    required TranscriptDirectFetcher? direct,
    required TranscriptOfficialFetcher? official,
    required TranscriptUrlSearcher? search,
    required DateTime at,
    required Duration timeout,
  }) async {
    final TranscriptDirectFetcher directFetch = direct ?? defaultDirectFetch;
    final TranscriptOfficialFetcher officialFetch =
        official ?? defaultOfficialFetch;

    // 1) 单集页:直连 → 失败回退官方 fetch(markdown)
    final String? pageHtml = await _tryFetch(directFetch, pageUrl, timeout);
    String? pageBody = pageHtml;
    bool pageIsMarkdown = false;
    if (pageBody == null) {
      final String? md = await _tryFetch(officialFetch, pageUrl, timeout);
      if (md != null) {
        pageBody = md;
        pageIsMarkdown = true;
      }
    }
    if (pageBody == null) {
      await _storeFailure(key, ListeningTranscriptFailure.unreachable, at);
      return const ListeningTranscriptResult.unreachable();
    }

    // 2) 找文稿入口
    String? transcriptUrl = transcriptUrlFromPage(
      pageBody,
      pageUrl: pageUrl,
      markdown: pageIsMarkdown,
    );
    final bool samePage =
        transcriptUrl != null && _sameUrl(transcriptUrl, pageUrl);
    final bool pageHasBlock = pageIsMarkdown
        ? markdownHasTranscriptHeading(pageBody)
        : pageHasTranscriptBlock(pageBody);
    // 页面本身像文稿 / 声明有文稿且没给链接 → 整页兜底(校验不达标仍算无文稿)
    final bool tryPageAsTranscript = pageHasBlock ||
        samePage ||
        (transcriptUrl == null && pageDeclaresTranscript(pageBody));

    List<TranscriptSentence> sentences = const <TranscriptSentence>[];
    String sourceUrl = pageUrl;
    if (tryPageAsTranscript) {
      sentences = pageIsMarkdown
          ? parseTranscriptMarkdown(pageBody)
          : parseTranscriptHtml(pageBody, pageUrl: pageUrl);
      if (!isValidTranscriptSentences(sentences)) {
        sentences = const <TranscriptSentence>[];
      }
    }

    // 2.5) v2.40 补：单集页**没有 transcript 链接**时，旧重播集/转播集可能在
    //      原集页面才带公开文稿（用户截图那集 Nov 27 rerun 就是：本集
    //      `no-transcript`，但 2024-10-22 原集有 /transcripts/1211483966）。
    //      → 仅 npr.org 单集，用官方搜索按标题找文稿页；找到就走下面同一条
    //      「直连 → 官方 fetch → 解析」链路。搜索失败/无结果按无文稿如实处理。
    if (sentences.isEmpty && transcriptUrl == null) {
      transcriptUrl = await _findTranscriptBySearch(
        episode: episode,
        pageUrl: pageUrl,
        searcher: search ?? defaultTranscriptSearch,
        timeout: timeout,
      );
    }

    // 3) 有独立文稿页 → 抓它:直连(可能 403) → 官方 fetch(markdown)
    if (sentences.isEmpty && transcriptUrl != null && !samePage) {
      bool gotTranscriptContent = false;
      final String? transcriptHtml =
          await _tryFetch(directFetch, transcriptUrl, timeout);
      if (transcriptHtml != null) {
        gotTranscriptContent = true;
        final List<TranscriptSentence> parsed =
            parseTranscriptHtml(transcriptHtml, pageUrl: transcriptUrl);
        if (isValidTranscriptSentences(parsed)) {
          sentences = parsed;
          sourceUrl = transcriptUrl;
        }
      }
      if (sentences.isEmpty) {
        final String? transcriptMd =
            await _tryFetch(officialFetch, transcriptUrl, timeout);
        if (transcriptMd != null) {
          gotTranscriptContent = true;
          final List<TranscriptSentence> parsed =
              parseTranscriptMarkdown(transcriptMd);
          if (isValidTranscriptSentences(parsed)) {
            sentences = parsed;
            sourceUrl = transcriptUrl;
          }
        }
      }
      if (sentences.isEmpty) {
        final ListeningTranscriptFailure failure = gotTranscriptContent
            ? ListeningTranscriptFailure.noTranscript
            : ListeningTranscriptFailure.unreachable;
        await _storeFailure(key, failure, at);
        return ListeningTranscriptResult.failed(failure);
      }
    } else if (sentences.isEmpty) {
      // 页面可达但既没文稿区块/标题，也没文稿链接/搜到原集文稿 → 来源没有公开文稿
      await _storeFailure(key, ListeningTranscriptFailure.noTranscript, at);
      return const ListeningTranscriptResult.noTranscript();
    }

    final ListeningTranscript transcript = ListeningTranscript(
      sentences: sentences,
      sourceUrl: sourceUrl,
      fetchedAt: at,
    );
    await _storeSuccess(key, transcript, at);
    return ListeningTranscriptResult.ok(transcript);
  }

  /// 单集页没有文稿入口时的兜底：仅 npr.org 单集 + 非空标题 → 官方搜索标题，
  /// 从结果里挑 `npr.org/transcripts/<id>`；搜索不可用/失败/无命中 → null。
  static Future<String?> _findTranscriptBySearch({
    required ListeningEpisode episode,
    required String pageUrl,
    required TranscriptUrlSearcher searcher,
    required Duration timeout,
  }) async {
    final Uri? uri = Uri.tryParse(pageUrl);
    final String host = (uri?.host ?? '').toLowerCase();
    if (host != 'npr.org' && !host.endsWith('.npr.org')) return null;
    final String title = episode.title.trim();
    if (title.isEmpty || title == '（无标题音频）') return null;
    try {
      final List<String>? urls =
          await searcher(transcriptSearchQuery(title)).timeout(timeout);
      if (urls == null || urls.isEmpty) return null;
      return pickTranscriptUrlFromSearch(urls);
    } catch (e) {
      debugPrint('ReadFlow 搜索原集文稿失败(按无文稿处理): ${_short(e)}');
      return null;
    }
  }

  static Future<String?> _tryFetch(
    TranscriptDirectFetcher fetcher,
    String url,
    Duration timeout,
  ) async {
    try {
      final String? r = await fetcher(url).timeout(timeout);
      if (r == null) return null;
      return r.trim().isEmpty ? null : r;
    } catch (e) {
      debugPrint('ReadFlow 抓文稿失败($url): ${_short(e)}');
      return null;
    }
  }

  static bool _sameUrl(String a, String b) {
    String n(String u) {
      var s = u.trim();
      while (s.endsWith('/')) {
        s = s.substring(0, s.length - 1);
      }
      return s;
    }

    return n(a).toLowerCase() == n(b).toLowerCase();
  }

  static Future<void> _storeSuccess(
    String key,
    ListeningTranscript transcript,
    DateTime at,
  ) async {
    await _write(
      key,
      ListeningTranscriptEntry(
        at: at,
        transcript: ListeningTranscript(
          sentences: transcript.sentences,
          sourceUrl: transcript.sourceUrl,
          fetchedAt: at,
        ),
      ),
    );
  }

  static Future<void> _storeFailure(
    String key,
    ListeningTranscriptFailure failure,
    DateTime at,
  ) =>
      _write(key, ListeningTranscriptEntry(at: at, failure: failure));

  static Future<void> _write(
    String key,
    ListeningTranscriptEntry entry,
  ) async {
    if (key.isEmpty || debugDisableWrites) return;
    final Box<dynamic>? box = _box;
    if (box == null) return;
    try {
      final Map<String, ListeningTranscriptEntry> next = _readCache()
        ..remove(key)
        ..[key] = entry;
      final Map<String, ListeningTranscriptEntry> capped =
          capListeningTranscriptCache(next);
      final Map<String, Object?> raw = <String, Object?>{};
      capped.forEach((String k, ListeningTranscriptEntry e) {
        if (e.isSuccess) {
          raw[k] = <String, Object?>{
            'at': e.at.millisecondsSinceEpoch,
            'sourceUrl': e.transcript!.sourceUrl,
            'sentences': <Map<String, Object?>>[
              for (final TranscriptSentence s in e.transcript!.sentences)
                s.toMap(),
            ],
          };
        } else if (e.failure != null) {
          raw[k] = <String, Object?>{
            'at': e.at.millisecondsSinceEpoch,
            'reason': e.failure!.name,
          };
        }
      });
      await box.put(kListeningTranscriptCacheKey, raw);
    } catch (e) {
      debugPrint('ReadFlow 写听力文稿缓存失败(当没缓存): $e');
    }
  }

  /// 测试专用：清掉文稿缓存、在途表、注入的 Dio。
  @visibleForTesting
  static Future<void> clearAllForTest() async {
    _inFlight.clear();
    resetTranscriptNetForTest();
    final Box<dynamic>? box = _box;
    if (box == null) return;
    try {
      await box.delete(kListeningTranscriptCacheKey);
    } catch (e) {
      debugPrint('ReadFlow 清理听力文稿缓存测试数据失败: $e');
    }
  }

  static String _short(Object? error) {
    final String flat = '$error'.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length > 120 ? '${flat.substring(0, 120)}…' : flat;
  }
}
