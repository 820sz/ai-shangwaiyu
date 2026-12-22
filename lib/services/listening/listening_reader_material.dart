/// 听力稿 →「受限影子材料」（v2.42）：
/// 把收藏/播放页的一集录音稿固化成一份不曝光的材料，交给现有 `MaterialReaderScreen`。
///
/// 纪律：
/// - 只复用现有表（`materials` / `material_content`），**不改 dbVersion**；
/// - 隔离靠 `materials.source = 'listening'`（不是 kind：真实播客材料也用 podcast）；
/// - 材料身份 `(source, source_id)`，其中 `source_id = sourceId:episodeId`；
/// - 优先当前公开文稿缓存，其次 AI 转写缓存，最后才 `resolve` 一次公开稿；
/// - **绝不**发起 AI 转写/扣费（这里只读 `ListeningAiTranscriptService.cached`）；
/// - 已有影子材料直接返回（离线可读）；只有显式 `forceUpdate` 才重写正文；
/// - 文稿文字、分段、hash/ref 都是纯函数，可脱网单测。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;

import '../../models/learner_model.dart';
import '../database.dart';
import '../learner_model_store.dart';
import '../material_cover_backfill.dart' show usableMaterialCoverUrl;
import '../material_library.dart';
import 'listening_ai_transcript.dart';
import 'listening_catalog.dart';
import 'listening_reader_format.dart';
import 'listening_store.dart';
import 'listening_transcript.dart';

export 'listening_reader_format.dart';

/// 影子材料来源标记（唯一来源判断）。
const String kListeningReaderSource = DatabaseService.listeningSource;

/// transcript_ref 版本/前缀：`listening:v1:<public|ai>:<hash>:<fetchedAt>`。
const String kListeningTranscriptRefPrefix = 'listening:v1:';

/// 已存在的影子材料指针（只查 `materials`，不查文稿缓存/网络）。
class ListeningReaderExisting {
  const ListeningReaderExisting({required this.materialId, this.transcriptRef});

  final int materialId;
  final String? transcriptRef;
}

enum ListeningReaderMaterialStatus {
  existing,
  created,
  updated,
  noTranscript,
  unreachable,
  failed,
}

class ListeningReaderMaterialResult {
  const ListeningReaderMaterialResult({
    required this.status,
    this.materialId,
    this.message,
  });

  final ListeningReaderMaterialStatus status;
  final int? materialId;
  final String? message;

  bool get ok => materialId != null && materialId! > 0;
}

/// 解析出的 transcript_ref（给阅读器标「公开文稿/AI 转写」）。
class ListeningTranscriptRefInfo {
  const ListeningTranscriptRefInfo({
    required this.source,
    required this.hash,
    this.fetchedAt,
  });

  /// `public` / `ai`
  final String source;
  final String hash;
  final DateTime? fetchedAt;

  bool get aiGenerated => source == 'ai';
}

/// 影子材料 source_id（`sourceId:episodeId`，避免不同源撞 guid）。
String listeningMaterialSourceId(ListeningEpisode episode) =>
    '${episode.sourceId.trim()}:${episode.id.trim()}';

/// 是否我们的听力稿影子材料（隔离/阅读器特判的唯一入口）。
bool isListeningMaterial(Map<String, Object?>? material) {
  if (material == null) return false;
  return '${material['source'] ?? ''}'.trim() == kListeningReaderSource;
}

/// 听力稿会话 id（用于回查材料，也用于测试）。
bool isValidListeningReaderEpisode(ListeningEpisode episode) =>
    episode.id.trim().isNotEmpty;

String listeningTranscriptContentHash(
  List<TranscriptSentence> sentences, {
  bool aiGenerated = false,
}) {
  final StringBuffer b = StringBuffer()
    ..write(aiGenerated ? 'ai' : 'public')
    ..write('\n');
  for (final TranscriptSentence s in sentences) {
    final String body = s.text.trim();
    if (body.isEmpty) continue;
    b
      ..write((s.speaker ?? '').trim())
      ..write('\x1f')
      ..write(body)
      ..write('\x1e');
  }
  return _fnv1a32(b.toString());
}

String listeningTranscriptHash(ListeningTranscript transcript) =>
    listeningTranscriptContentHash(
      transcript.sentences,
      aiGenerated: transcript.aiGenerated,
    );

String buildListeningTranscriptRef(ListeningTranscript transcript) {
  final String kind = transcript.aiGenerated ? 'ai' : 'public';
  return '$kListeningTranscriptRefPrefix$kind:'
      '${listeningTranscriptHash(transcript)}:'
      '${transcript.fetchedAt.toIso8601String()}';
}

ListeningTranscriptRefInfo? parseListeningTranscriptRef(String? raw) {
  final String s = (raw ?? '').trim();
  if (!s.startsWith(kListeningTranscriptRefPrefix)) return null;
  final List<String> parts = s.split(':');
  if (parts.length < 5) return null;
  final String kind = parts[2];
  if (kind != 'public' && kind != 'ai') return null;
  final String hash = parts[3];
  if (hash.isEmpty) return null;
  return ListeningTranscriptRefInfo(
    source: kind,
    hash: hash,
    fetchedAt: DateTime.tryParse(parts.sublist(4).join(':')),
  );
}

bool listeningTranscriptRefMatches(String? raw, ListeningTranscript transcript) {
  final ListeningTranscriptRefInfo? info = parseListeningTranscriptRef(raw);
  if (info == null) return false;
  final String kind = transcript.aiGenerated ? 'ai' : 'public';
  return info.source == kind &&
      info.hash == listeningTranscriptHash(transcript);
}

/// 阅读器是否按 AI 转写显示来源（解析不出按公开稿，不冒充 AI）。
bool isAiListeningTranscriptRef(String? raw) =>
    parseListeningTranscriptRef(raw)?.aiGenerated ?? false;

/// 阅读器顶部来源文案（纯函数，便于测试与统一口径）。
String listeningReaderSourceLabel(String? transcriptRef) =>
    isAiListeningTranscriptRef(transcriptRef) ? 'AI 转写' : '公开文稿';

/// 从「上次听到的位置」继续（已完成/无进度/负值 → 从头）。
Duration listeningReaderInitialPosition(String? materialSourceId) {
  final ListeningProgress? p =
      ListeningStore.progressForMaterialSourceId(materialSourceId);
  if (p == null || p.finished || p.position.inMilliseconds <= 0) {
    return Duration.zero;
  }
  return p.position;
}

String _fnv1a32(String s) {
  int h = 0x811c9dc5;
  for (final int u in s.codeUnits) {
    h ^= u;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// 影子材料持久化/选择入口。
class ListeningReaderMaterialService {
  ListeningReaderMaterialService._();

  static final Map<String, Future<ListeningReaderMaterialResult>> _inFlight =
      <String, Future<ListeningReaderMaterialResult>>{};

  /// 查已有影子材料（只读 DB；不碰缓存/网络/分析）。
  static Future<ListeningReaderExisting?> findExisting(
    ListeningEpisode episode,
  ) async {
    if (!isValidListeningReaderEpisode(episode)) return null;
    final String sourceId = listeningMaterialSourceId(episode);
    if (sourceId == ':') return null;
    try {
      final db = await DatabaseService.database;
      final List<Map<String, Object?>> rows = await db.query(
        'materials',
        columns: <String>['id', 'transcript_ref'],
        where: 'source = ? AND source_id = ?',
        whereArgs: <Object?>[kListeningReaderSource, sourceId],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final Object? rawId = rows.first['id'];
      final int id = rawId is int ? rawId : int.tryParse('$rawId') ?? -1;
      if (id <= 0) return null;
      return ListeningReaderExisting(
        materialId: id,
        transcriptRef: rows.first['transcript_ref']?.toString(),
      );
    } catch (e) {
      debugPrint('ReadFlow 查听力影子材料失败: $e');
      return null;
    }
  }

  /// 确保一集有影子材料；已有且未要求更新 → 直接返回旧 materialId（离线可读）。
  ///
  /// [transcript] 来自播放页当前已加载的稿；没有时按 公开缓存 → AI 缓存 → 公开
  /// `resolve`（[allowNetwork]）的顺序取。**从不调用 AI 转写 start**。
  static Future<ListeningReaderMaterialResult> ensureMaterial(
    ListeningEpisode episode, {
    String? sourceLabel,
    ListeningTranscript? transcript,
    bool forceUpdate = false,
    bool allowNetwork = true,
    ListeningTranscriptResolver? resolver,
    LearnerModel? model,
  }) {
    final String key =
        '${listeningMaterialSourceId(episode)}|${forceUpdate ? 'update' : 'read'}';
    final Future<ListeningReaderMaterialResult>? running = _inFlight[key];
    if (running != null) return running;
    final Future<ListeningReaderMaterialResult> job = _ensure(
      episode,
      sourceLabel: sourceLabel,
      transcript: transcript,
      forceUpdate: forceUpdate,
      allowNetwork: allowNetwork,
      resolver: resolver,
      model: model,
    );
    _inFlight[key] = job;
    job.whenComplete(() {
      if (identical(_inFlight[key], job)) _inFlight.remove(key);
    });
    return job;
  }

  static Future<ListeningReaderMaterialResult> _ensure(
    ListeningEpisode episode, {
    String? sourceLabel,
    ListeningTranscript? transcript,
    required bool forceUpdate,
    required bool allowNetwork,
    ListeningTranscriptResolver? resolver,
    LearnerModel? model,
  }) async {
    try {
      if (!isValidListeningReaderEpisode(episode)) {
        return const ListeningReaderMaterialResult(
          status: ListeningReaderMaterialStatus.failed,
          message: '这一集缺少身份信息，读稿准备失败',
        );
      }
      final ListeningReaderExisting? existing = await findExisting(episode);
      if (existing != null && !forceUpdate) {
        return ListeningReaderMaterialResult(
          status: ListeningReaderMaterialStatus.existing,
          materialId: existing.materialId,
        );
      }

      ListeningTranscript? chosen = transcript;
      chosen ??= ListeningTranscriptService.cached(episode.id);
      chosen ??= ListeningAiTranscriptService.cached(episode.id);
      if (chosen == null && allowNetwork) {
        final ListeningTranscriptResolver resolve =
            resolver ?? _defaultResolve;
        ListeningTranscriptResult r;
        try {
          r = await resolve(episode);
        } catch (e) {
          debugPrint('ReadFlow 读稿解析公开文稿异常: $e');
          r = const ListeningTranscriptResult.unreachable();
        }
        if (r.ok && r.transcript != null) {
          chosen = r.transcript;
        } else {
          // 公开稿确实没有时，再看一次是否恰好已有 AI 缓存（只读，不发起转写）。
          chosen ??= ListeningAiTranscriptService.cached(episode.id);
        }
        if (chosen == null && r.failure != null) {
          return ListeningReaderMaterialResult(
            status: r.isEmpty
                ? ListeningReaderMaterialStatus.noTranscript
                : ListeningReaderMaterialStatus.unreachable,
          );
        }
      }
      if (chosen == null) {
        return const ListeningReaderMaterialResult(
          status: ListeningReaderMaterialStatus.unreachable,
          message: '没有可用的录音稿缓存',
        );
      }

      final ListeningReaderDocument doc =
          buildListeningReaderDocument(chosen.sentences);
      if (doc.isEmpty) {
        return const ListeningReaderMaterialResult(
          status: ListeningReaderMaterialStatus.noTranscript,
        );
      }

      final LearnerModel learner = model ?? LearnerModelStore.load();
      final MaterialAnalysis analysis =
          await MaterialLibrary.analyze(doc.plainText, model: learner);

      final String title =
          episode.title.trim().isEmpty ? '听力稿' : episode.title.trim();
      final String label = (sourceLabel ?? '').trim();
      final String author = label.isNotEmpty
          ? label
          : (episode.author ?? '').trim();
      final String link = episode.link.trim();
      final String audio = episode.audioUrl.trim();
      final String? cover = usableMaterialCoverUrl(episode.imageUrl)
          ? episode.imageUrl!.trim()
          : null;
      final String transcriptRef = buildListeningTranscriptRef(chosen);
      final Map<String, Object?> row = <String, Object?>{
        'kind': 'podcast',
        'source': kListeningReaderSource,
        'source_id': listeningMaterialSourceId(episode),
        'title': title,
        'author': author,
        'url': link,
        'license': '来源站公开 RSS；仅限个人学习使用，不再分发',
        'language': 'en',
        'cover_url': cover,
        'audio_url': audio.isEmpty ? null : audio,
        'transcript_ref': transcriptRef,
        'word_count': analysis.wordCount,
        'unique_words': analysis.uniqueWords,
        'cefr': analysis.cefr,
        'coverage': analysis.coverage,
        'new_word_density': analysis.newWordDensity,
        'est_minutes': analysis.estMinutes,
        'chapters': doc.chunks.length,
        'difficulty_json': jsonEncode(analysis.toJson()),
        'cached_at': DateTime.now().toIso8601String(),
      };
      final List<Map<String, Object?>> chunks = <Map<String, Object?>>[
        for (final ListeningReaderChunk c in doc.chunks)
          <String, Object?>{
            'chunk_index': c.index,
            'title': c.title,
            'text': c.text,
          },
      ];
      final int id = await DatabaseService.upsertMaterial(
        row,
        chunks: chunks,
      );
      if (id <= 0) {
        return const ListeningReaderMaterialResult(
          status: ListeningReaderMaterialStatus.failed,
          message: '读稿保存失败，请稍后重试',
        );
      }
      return ListeningReaderMaterialResult(
        status: existing == null
            ? ListeningReaderMaterialStatus.created
            : ListeningReaderMaterialStatus.updated,
        materialId: id,
      );
    } catch (e) {
      debugPrint('ReadFlow 固化听力稿失败: $e');
      return const ListeningReaderMaterialResult(
        status: ListeningReaderMaterialStatus.failed,
        message: '读稿准备失败，请稍后重试',
      );
    }
  }

  static Future<ListeningTranscriptResult> _defaultResolve(
    ListeningEpisode episode, {
    bool force = false,
  }) =>
      ListeningTranscriptService.resolve(episode, force: force);
}
