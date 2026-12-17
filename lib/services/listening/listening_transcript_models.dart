/// 听力录音稿：模型 / 结果 / 缓存条目（v2.40）。
///
/// 从 `listening_transcript.dart` 按功能拆出（模型与缓存纯逻辑，不依赖 Dio /
/// Hive / DeepSeek；只依赖句子模型），保持单文件 <20KB 的提交闸门。
library;

import 'package:flutter/foundation.dart' show immutable;

import 'listening_catalog.dart';
import 'listening_transcript_parse.dart';

/// 直连抓页（生产默认 service 里的 `defaultDirectFetch`；测试注入假件）。
typedef TranscriptDirectFetcher = Future<String?> Function(String url);

/// 官方 fetch 回退（生产默认 service 里的 `defaultOfficialFetch`；测试注入假件）。
typedef TranscriptOfficialFetcher = Future<String?> Function(String url);

/// 官方搜索找文稿页（生产默认 service 里的 `defaultTranscriptSearch`；
/// 测试注入假件）：参数是 query，返回候选 URL 列表；null = 搜索不可用/失败。
typedef TranscriptUrlSearcher = Future<List<String>?> Function(String query);

/// 页面侧可注入的文稿解析器（真实环境走 `ListeningTranscriptService.resolve`）。
typedef ListeningTranscriptResolver = Future<ListeningTranscriptResult> Function(
  ListeningEpisode episode, {
  bool force,
});

/// 拿不到文稿的原因（决定冷却多久、界面说什么）。
enum ListeningTranscriptFailure {
  /// 单集页/文稿页打不开（403/超时/断网）→ 24h 后可重试
  unreachable,

  /// 来源没有公开文稿（旧重播集等）→ 30 天后才再试
  noTranscript;

  Duration get retryAfter => this == noTranscript
      ? kListeningTranscriptNoTranscriptRetry
      : kListeningTranscriptTransientRetry;
}

/// 一份真实的录音稿（句子带估算时间比例）。
@immutable
class ListeningTranscript {
  const ListeningTranscript({
    required this.sentences,
    required this.sourceUrl,
    required this.fetchedAt,
    this.estimated = true,
    this.aiGenerated = false,
  });

  final List<TranscriptSentence> sentences;

  /// 文稿来源页（公开 URL；界面/报告保留出处）
  final String sourceUrl;

  final DateTime fetchedAt;

  /// 时间轴是不是按朗读权重估算（来源无官方时间戳时为 true）
  final bool estimated;

  /// v2.41：是不是 AI 对**本集音频**的转写（true → UI 必须标「AI 转写」，
  /// 不能冒充公开文稿；false = 来源公开文稿）。
  final bool aiGenerated;
}

/// 一次解析的结果：有文稿 / 无文稿 / 临时打不开（**不抛异常**）。
@immutable
class ListeningTranscriptResult {
  const ListeningTranscriptResult._({
    this.transcript,
    this.failure,
    this.fromCache = false,
  });

  const ListeningTranscriptResult.ok(
    ListeningTranscript transcript, {
    bool fromCache = false,
  }) : this._(transcript: transcript, fromCache: fromCache);

  const ListeningTranscriptResult.failed(ListeningTranscriptFailure failure)
      : this._(failure: failure);

  const ListeningTranscriptResult.noTranscript()
      : this._(failure: ListeningTranscriptFailure.noTranscript);

  const ListeningTranscriptResult.unreachable()
      : this._(failure: ListeningTranscriptFailure.unreachable);

  final ListeningTranscript? transcript;
  final ListeningTranscriptFailure? failure;
  final bool fromCache;

  bool get ok => transcript != null;
  bool get isEmpty => failure == ListeningTranscriptFailure.noTranscript;
}

/// 失败记录（测试/诊断用）。
@immutable
class TranscriptFailureEntry {
  const TranscriptFailureEntry({required this.at, required this.failure});

  final DateTime at;
  final ListeningTranscriptFailure failure;

  bool inCooldown(DateTime now) => now.difference(at) < failure.retryAfter;
}

const String kListeningTranscriptCacheKey = 'listening_transcript_cache';
const int kListeningTranscriptCacheMax = 120;
const Duration kListeningTranscriptTtl = Duration(days: 30);
const Duration kListeningTranscriptTransientRetry = Duration(hours: 24);
const Duration kListeningTranscriptNoTranscriptRetry = Duration(days: 30);
const Duration kListeningTranscriptFetchTimeout = Duration(seconds: 12);

/// 缓存里的一条记录：成功带 `url + sentences`，失败带 `reason`，都带 `at`。
@immutable
class ListeningTranscriptEntry {
  const ListeningTranscriptEntry({
    this.transcript,
    this.failure,
    required this.at,
  });

  final ListeningTranscript? transcript;
  final ListeningTranscriptFailure? failure;
  final DateTime at;

  bool get isSuccess => transcript != null && transcript!.sentences.isNotEmpty;
  bool isFresh(DateTime now) => now.difference(at) < kListeningTranscriptTtl;
  bool inCooldown(DateTime now) {
    final ListeningTranscriptFailure? f = failure;
    if (f == null) return false;
    return now.difference(at) < f.retryAfter;
  }
}

ListeningTranscriptFailure transcriptFailureByName(String name) =>
    name == ListeningTranscriptFailure.noTranscript.name
        ? ListeningTranscriptFailure.noTranscript
        : ListeningTranscriptFailure.unreachable;

/// 容错解析缓存（纯函数）：坏条目跳过、不抛、脏数据当没有。
Map<String, ListeningTranscriptEntry> parseListeningTranscriptCache(
  Object? raw,
) {
  final Map<String, ListeningTranscriptEntry> out =
      <String, ListeningTranscriptEntry>{};
  if (raw is! Map) return out;
  raw.forEach((Object? key, Object? value) {
    final String k = (key ?? '').toString().trim();
    if (k.isEmpty || value is! Map) return;
    final int? ms = _intOf(value['at']);
    if (ms == null || ms <= 0) return;
    final DateTime at = DateTime.fromMillisecondsSinceEpoch(ms);
    final Object? rawSentences = value['sentences'];
    if (rawSentences is List) {
      final List<TranscriptSentence> sentences = <TranscriptSentence>[];
      for (final Object? s in rawSentences) {
        final TranscriptSentence? parsed = TranscriptSentence.fromMap(s);
        if (parsed != null) sentences.add(parsed);
      }
      if (sentences.isNotEmpty) {
        out[k] = ListeningTranscriptEntry(
          at: at,
          transcript: ListeningTranscript(
            sentences: sentences,
            sourceUrl: (value['sourceUrl'] ?? '').toString().trim(),
            fetchedAt: at,
          ),
        );
        return;
      }
    }
    final Object? reasonRaw = value['reason'];
    if (reasonRaw == null) return;
    final String reason = reasonRaw.toString().trim();
    if (reason.isEmpty) return;
    out[k] = ListeningTranscriptEntry(
      at: at,
      failure: transcriptFailureByName(reason),
    );
  });
  return out;
}

int? _intOf(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

/// 封顶（纯函数）：按写入顺序丢最旧。
Map<String, ListeningTranscriptEntry> capListeningTranscriptCache(
  Map<String, ListeningTranscriptEntry> entries, {
  int max = kListeningTranscriptCacheMax,
}) {
  if (max <= 0) return <String, ListeningTranscriptEntry>{};
  if (entries.length <= max) {
    return Map<String, ListeningTranscriptEntry>.of(entries);
  }
  final List<MapEntry<String, ListeningTranscriptEntry>> all =
      entries.entries.toList();
  return <String, ListeningTranscriptEntry>{
    for (final MapEntry<String, ListeningTranscriptEntry> e
        in all.sublist(all.length - max))
      e.key: e.value,
  };
}
