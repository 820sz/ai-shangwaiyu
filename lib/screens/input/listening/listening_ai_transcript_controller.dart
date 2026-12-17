/// 播放页录音稿区 · AI 转写状态机（v2.41）。
///
/// 从 `listening_transcript_panel.dart` 拆出（面板保持 <20KB）：
/// - `prepare()`：公开文稿确认没有后调用 → 返回已缓存的 AI 转写（有则直接显示），
///   否则按「有没有配 DeepSeek Key」决定要不要出轻确认入口；
/// - `start()`：用户点了才真正下载/转码/逐块 ASR（不静默扣费；`force` 绕过 1h
///   失败冷却）；成功 → `onResolved(transcript)`；失败 → `error` 人话；
/// - `cancel()`：取消在途（Dart 下载/原生转码/分段间隙），回未开始，不写失败；
/// - `dispose()` / `update(episode)`：切集/退出取消并作废旧回调（epoch 保护）。
library;

import 'package:flutter/foundation.dart';

import '../../../services/listening/listening_ai_transcript.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_transcript.dart';

typedef ListeningAiResolved = void Function(ListeningTranscript transcript);

class ListeningAiTranscriptController extends ChangeNotifier {
  ListeningAiTranscriptController({
    required ListeningEpisode episode,
    required this.onResolved,
    this.debugConfigured,
    this.debugStarter,
    this.debugCached,
  }) : _episode = episode;

  ListeningEpisode _episode;
  final ListeningAiResolved onResolved;
  final bool? debugConfigured;
  final ListeningAiTranscriptStarter? debugStarter;
  final ListeningTranscript? debugCached;

  /// 是否已配 DeepSeek Key（只有 true 才显示确认入口）。
  bool configured = false;

  /// 正在执行一次 AI 转写。
  bool running = false;

  /// 当前阶段进度（下载/转码/转写 k/N 段）。
  ListeningAiTranscriptProgress? progress;

  /// 失败人话原因（null = 没失败）。
  String? error;

  ListeningAiTranscriptCancelToken? _cancel;
  int _epoch = 0;
  bool _disposed = false;
  bool _busy = false;

  /// 公开文稿确实没有时调用：有缓存 → 返回缓存（直接显示，不再扣费）；
  /// 没缓存 → 按配置状态准备轻确认入口；返回 null。
  ListeningTranscript? prepare() {
    _epoch++;
    _cancel?.cancel();
    _cancel = null;
    running = false;
    progress = null;
    error = null;
    configured = false;
    final ListeningTranscript? cached =
        debugCached ?? ListeningAiTranscriptService.cached(_episode.id);
    if (cached != null && cached.sentences.isNotEmpty) {
      return cached.aiGenerated
          ? cached
          : ListeningTranscript(
              sentences: cached.sentences,
              sourceUrl: cached.sourceUrl,
              fetchedAt: cached.fetchedAt,
              estimated: cached.estimated,
              aiGenerated: true,
            );
    }
    configured = debugConfigured ?? ListeningAiTranscriptService.configured;
    _notify();
    return null;
  }

  /// 公开文稿拿到/失败（不是 noTranscript）→ 收起 AI 入口并取消在途。
  void clear() {
    _epoch++;
    _cancel?.cancel();
    _cancel = null;
    _busy = false;
    if (running || progress != null || error != null || configured) {
      running = false;
      progress = null;
      error = null;
      configured = false;
      _notify();
    } else {
      running = false;
      progress = null;
      error = null;
      configured = false;
    }
  }

  /// 切集：取消旧集在途、作废旧结果，换新集。
  void update(ListeningEpisode episode) {
    _episode = episode;
    _epoch++;
    _cancel?.cancel();
    _cancel = null;
    _busy = false;
    running = false;
    progress = null;
    error = null;
    configured = false;
    _notify();
  }

  /// 用户点了确认/重试：真正开始（`force` = 重试绕过 1h 失败冷却）。
  /// [duration] = 本集当前总时长（用于句级比例映射/费用估算）。
  Future<void> start({
    bool force = false,
    Duration duration = Duration.zero,
  }) async {
    if (_busy || _disposed) return;
    _busy = true;
    final int epoch = ++_epoch;
    _cancel?.cancel();
    final ListeningAiTranscriptCancelToken token =
        ListeningAiTranscriptCancelToken();
    _cancel = token;
    running = true;
    error = null;
    progress = const ListeningAiTranscriptProgress(
      stage: ListeningAiTranscriptStage.downloading,
    );
    _notify();

    ListeningAiTranscriptResult r;
    try {
      final ListeningAiTranscriptStarter starter =
          debugStarter ?? _productionStarter;
      r = await starter(
        _episode,
        duration: duration,
        cancel: token,
        force: force,
        onProgress: (ListeningAiTranscriptProgress p) {
          if (_disposed || epoch != _epoch) return;
          progress = p;
          _notify();
        },
      );
    } catch (_) {
      r = const ListeningAiTranscriptResult.failed(
        ListeningAiTranscriptFailure.asrFailed,
        'AI 转写失败，稍后重试',
      );
    }
    _busy = false;
    if (_disposed || epoch != _epoch) return;
    if (r.ok && r.transcript != null && r.transcript!.sentences.isNotEmpty) {
      final ListeningTranscript raw = r.transcript!;
      final ListeningTranscript t = raw.aiGenerated
          ? raw
          : ListeningTranscript(
              sentences: raw.sentences,
              sourceUrl: raw.sourceUrl,
              fetchedAt: raw.fetchedAt,
              estimated: raw.estimated,
              aiGenerated: true,
            );
      running = false;
      progress = null;
      error = null;
      onResolved(t);
      _notify();
      return;
    }
    running = false;
    progress = null;
    if (r.failure == ListeningAiTranscriptFailure.cancelled) {
      error = null;
    } else {
      error = (r.message ?? '').trim().isEmpty
          ? 'AI 转写失败，稍后重试'
          : r.message!.trim();
    }
    _notify();
  }

  /// 取消：停下载/原生转码，作废当前 epoch；回未开始（可再点），不写失败冷却。
  void cancel() {
    _epoch++;
    _cancel?.cancel();
    _cancel = null;
    _busy = false;
    if (_disposed) return;
    running = false;
    progress = null;
    error = null;
    _notify();
  }

  static Future<ListeningAiTranscriptResult> _productionStarter(
    ListeningEpisode episode, {
    required Duration duration,
    required ListeningAiTranscriptCancelToken cancel,
    void Function(ListeningAiTranscriptProgress progress)? onProgress,
    bool force = false,
  }) =>
      ListeningAiTranscriptService.start(
        episode,
        duration: duration,
        cancel: cancel,
        onProgress: onProgress,
        force: force,
      );

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _cancel?.cancel();
    _cancel = null;
    super.dispose();
  }
}
