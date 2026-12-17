/// v2.41 听力 AI 转写服务测试（不联网、不碰真实 ASR/转码：全注入假件）。
///
/// 锁住：无 Key 不请求；下载→转码→逐块 ASR→按块起点+权重映射句级时间；
/// 成功缓存（二次不重复计费）；失败冷却 1h；取消不写冷却；转码失败人话；
/// 过大音频人话；「AI 转写」标记 aiGenerated=true。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/listening/listening_ai_transcript.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_transcript.dart';
import 'package:readflow/services/voice/asr_service.dart';
import 'package:readflow/services/voice/voice_config.dart';

ListeningEpisode _ep({String id = 'ep-ai-1'}) => ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: 'AI test episode',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: 'https://example.com/$id',
    );

AsrService _asr({
  required Future<AsrHttpResponse> Function(String filePath) respond,
  String? apiKey = 'sk-test',
  List<String>? calls,
}) =>
    AsrService(
      config: () => VoiceConfig(
        apiKey: apiKey,
        baseUrl: 'https://api.deepseek.com',
      ),
      http: ({
        required Uri uri,
        required String apiKey,
        required String filePath,
        required String model,
        required String language,
      }) async {
        calls?.add(filePath);
        return respond(filePath);
      },
    );

Future<String?> _downloadOk(
  String url,
  String destPath,
  ListeningAiTranscriptCancelToken cancel,
  void Function(int received, int? total) onProgress, {
  List<String>? calls,
}) async {
  calls?.add(url);
  final File f = File(destPath)..writeAsStringSync('fake-mp3-bytes');
  onProgress(14, 14);
  return f.path;
}

ListeningAiTranscoder _transcode({
  int chunks = 2,
  bool fail = false,
  List<String>? calls,
}) =>
    (String inputPath, String outDir,
        {required String jobId,
        int chunkSeconds = 105,
        ListeningAiTranscriptCancelToken? cancel}) async {
      calls?.add(inputPath);
      if (fail) {
        return const ListeningAudioTranscodeResult.failed(
          code: 'unsupported_format',
          message: '这台设备没有 audio/mpeg 解码器',
        );
      }
      final Directory dir = Directory(outDir)..createSync(recursive: true);
      final List<ListeningAudioChunk> list = <ListeningAudioChunk>[];
      for (int i = 0; i < chunks; i++) {
        final File f = File('${dir.path}/c$i.wav')
          ..writeAsBytesSync(List<int>.filled(128, 0));
        list.add(ListeningAudioChunk(
          path: f.path,
          startSec: i * 105.0,
          durationSec: 105.0,
          bytes: 128,
        ));
      }
      return ListeningAudioTranscodeResult.success(
        chunks: list,
        totalDurationSec: chunks * 105.0,
      );
    };

void main() {
  late Directory tmp;
  late Directory work;
  final DateTime t0 = DateTime(2026, 12, 17, 1);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('hive_listening_ai');
    work = Directory('${tmp.path}${Platform.pathSeparator}work')..createSync();
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningAiTranscriptService.debugDisableWrites = false;
    await ListeningAiTranscriptService.clearAllForTest();
  });

  tearDown(() async {
    ListeningAiTranscriptService.debugDisableWrites = false;
    await Hive.deleteFromDisk();
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('纯函数：块文本 → 句级时间比例 / 费用文案', () {
    test('每块按「块起点 + 块内权重 × 块时长」映射；首 0 末 1、单调、可高亮', () {
      final List<TranscriptSentence> ss = buildAiTranscriptSentences(
        const <AiTranscriptChunkText>[
          AiTranscriptChunkText(
              text: 'One two. Three four.', startSec: 0, durationSec: 100),
          AiTranscriptChunkText(
              text: 'Five six.', startSec: 100, durationSec: 100),
        ],
        200,
      );
      expect(ss, hasLength(3));
      expect(ss.first.startFrac, 0);
      expect(ss.last.endFrac, 1);
      // 块 1 的两句平分前 50%（权重相同）；块 2 从 50% 开始
      expect(ss[0].endFrac, closeTo(0.25, 1e-6));
      expect(ss[1].startFrac, closeTo(0.25, 1e-6));
      expect(ss[1].endFrac, closeTo(0.5, 1e-6));
      expect(ss[2].startFrac, closeTo(0.5, 1e-6));
      // 与现有高亮/点句 seek 同一套比例
      const Duration total = Duration(seconds: 200);
      expect(activeTranscriptIndex(ss, Duration.zero, total), 0);
      expect(activeTranscriptIndex(ss, const Duration(seconds: 50), total), 1);
      expect(activeTranscriptIndex(ss, const Duration(seconds: 120), total), 2);
      expect(activeTranscriptIndex(ss, const Duration(seconds: 200), total), 2);
      expect(transcriptSentenceStart(ss[2], total),
          const Duration(seconds: 100));
    });

    test('空块/无标点也能切；总时长为 0 → 空列表', () {
      expect(buildAiTranscriptSentences(const <AiTranscriptChunkText>[], 100),
          isEmpty);
      final List<TranscriptSentence> ss = buildAiTranscriptSentences(
        const <AiTranscriptChunkText>[
          AiTranscriptChunkText(text: '   ', startSec: 0, durationSec: 10),
          AiTranscriptChunkText(
              text: 'hello world', startSec: 0, durationSec: 10),
        ],
        10,
      );
      expect(ss, hasLength(1));
      expect(ss.first.text, 'hello world');
      expect(ss.first.startFrac, 0);
      expect(ss.first.endFrac, 1);
    });

    test('费用文案：17:49 ≈ ¥0.12–0.23，注明按用量；时长未知给小时单价', () {
      final String a = aiTranscriptFeeEstimate(
          const Duration(minutes: 17, seconds: 49));
      expect(a, contains('按用量计费'));
      expect(a, contains('¥0.12–0.23'));
      final String b = aiTranscriptFeeEstimate(Duration.zero);
      expect(b, contains('0.39–0.78 元/小时'));
      expect(b, contains('按用量计费'));
    });
  });

  group('start：无 Key / 下载 / 转码 / 逐块 ASR', () {
    test('无 DeepSeek Key：notConfigured，不下载/不转码/不请求 ASR、不写缓存', () async {
      int calls = 0;
      final ListeningAiTranscriptResult r =
          await ListeningAiTranscriptService.start(
        _ep(),
        duration: const Duration(minutes: 4),
        cancel: ListeningAiTranscriptCancelToken(),
        downloadAudio: (u, d, c, p) async {
          calls++;
          return null;
        },
        transcode: (a, b,
            {required jobId, int chunkSeconds = 105, cancel}) async {
          calls++;
          return const ListeningAudioTranscodeResult.failed(
              code: 'x', message: 'x');
        },
        asr: _asr(
          apiKey: '',
          respond: (_) async =>
              const AsrHttpResponse(statusCode: 200, body: '{"text":"x"}'),
        ),
        tempDir: work,
        now: t0,
      );
      expect(r.ok, isFalse);
      expect(r.failure, ListeningAiTranscriptFailure.notConfigured);
      expect(r.message, contains('DeepSeek API Key'));
      expect(calls, 0);
      expect(ListeningAiTranscriptService.cached('ep-ai-1'), isNull);
      expect(
        ListeningAiTranscriptService.inFailureCooldown('ep-ai-1', now: t0),
        isFalse,
        reason: '没配 Key 不写失败冷却',
      );
    });

    test('成功链路：下载→转码→逐块 ASR→句级时间→AI 标记→缓存；二次命中不重复请求', () async {
      final List<String> asrCalls = <String>[];
      final List<String> dlCalls = <String>[];
      final List<String> trCalls = <String>[];
      int asrSeq = 0;
      final AsrService asr = _asr(
        calls: asrCalls,
        respond: (String filePath) async {
          asrSeq++;
          final String text = asrSeq == 1
              ? 'Chunk one has two sentences. It is short.'
              : 'Chunk two continues here. Final sentence.';
          return AsrHttpResponse(
              statusCode: 200, body: jsonEncode(<String, String>{'text': text}));
        },
      );
      final ListeningAiTranscriptCancelToken cancel =
          ListeningAiTranscriptCancelToken();
      final List<ListeningAiTranscriptProgress> progress =
          <ListeningAiTranscriptProgress>[];
      final ListeningAiTranscriptResult r =
          await ListeningAiTranscriptService.start(
        _ep(),
        duration: const Duration(seconds: 210),
        cancel: cancel,
        onProgress: progress.add,
        downloadAudio: (u, d, c, p) =>
            _downloadOk(u, d, c, p, calls: dlCalls),
        transcode: _transcode(chunks: 2, calls: trCalls),
        asr: asr,
        tempDir: work,
        now: t0,
      );
      expect(r.ok, isTrue);
      final ListeningTranscript tr = r.transcript!;
      expect(tr.aiGenerated, isTrue, reason: '必须标 AI 转写');
      expect(tr.sourceUrl, 'https://cdn.example.com/ep-ai-1.mp3');
      expect(tr.sentences, hasLength(4));
      expect(tr.sentences.first.startFrac, 0);
      expect(tr.sentences.last.endFrac, 1);
      // 前两句在第一块（0–105s/210s = 0–0.5），后两句在第二块（0.5–1）
      expect(tr.sentences[1].endFrac, closeTo(0.5, 1e-6));
      expect(tr.sentences[2].startFrac, closeTo(0.5, 1e-6));
      expect(tr.sentences[0].text, 'Chunk one has two sentences.');
      expect(tr.sentences[3].text, 'Final sentence.');
      // 210s 的 0/中/末 → 高亮句正确
      expect(activeTranscriptIndex(tr.sentences, Duration.zero,
          const Duration(seconds: 210)), 0);
      expect(activeTranscriptIndex(tr.sentences, const Duration(seconds: 160),
          const Duration(seconds: 210)), 2);
      expect(activeTranscriptIndex(tr.sentences, const Duration(seconds: 210),
          const Duration(seconds: 210)), 3);

      expect(dlCalls, hasLength(1));
      expect(trCalls, hasLength(1));
      expect(asrCalls, hasLength(2), reason: '两块各调一次 ASR');
      expect(progress.any((p) => p.stage == ListeningAiTranscriptStage.downloading), isTrue);
      expect(progress.any((p) => p.stage == ListeningAiTranscriptStage.transcoding), isTrue);
      expect(progress.any((p) => p.stage == ListeningAiTranscriptStage.transcribing), isTrue);
      // 临时文件（音频+分块）清理
      final Directory aiDir = Directory('${work.path}/ai_ep-ai-1');
      expect(aiDir.existsSync(), isFalse, reason: '转写完临时音频/分块要删');

      // 缓存命中：不再下载/转码/ASR（不重复计费）
      final ListeningAiTranscriptResult again =
          await ListeningAiTranscriptService.start(
        _ep(),
        duration: const Duration(seconds: 210),
        cancel: ListeningAiTranscriptCancelToken(),
        downloadAudio: (u, d, c, p) async {
          dlCalls.add('again');
          return null;
        },
        transcode: (a, b,
            {required jobId, int chunkSeconds = 105, cancel}) async {
          trCalls.add('again');
          return const ListeningAudioTranscodeResult.failed(
              code: 'x', message: 'x');
        },
        asr: _asr(respond: (_) async {
          asrCalls.add('again');
          return const AsrHttpResponse(statusCode: 200, body: '{"text":"x"}');
        }),
        tempDir: work,
        now: t0.add(const Duration(days: 3)),
      );
      expect(again.ok, isTrue);
      expect(again.fromCache, isTrue);
      expect(again.transcript!.aiGenerated, isTrue);
      expect(dlCalls, hasLength(1));
      expect(trCalls, hasLength(1));
      expect(asrCalls, hasLength(2));
      expect(
        ListeningAiTranscriptService.cached('ep-ai-1')!.aiGenerated,
        isTrue,
      );
    });

    test('下载失败 → downloadFailed；1h 冷却内不重复请求，过期后可重试成功', () async {
      int downloads = 0;
      Future<String?> badDl(String u, String d,
              ListeningAiTranscriptCancelToken c,
              void Function(int, int?) p) async {
        downloads++;
        return null;
      }

      final ListeningAiTranscriptResult r =
          await ListeningAiTranscriptService.start(
        _ep(id: 'ep-ai-dl'),
        duration: const Duration(minutes: 3),
        cancel: ListeningAiTranscriptCancelToken(),
        downloadAudio: badDl,
        transcode: _transcode(),
        asr: _asr(
            respond: (_) async =>
                const AsrHttpResponse(statusCode: 200, body: '{"text":"x"}')),
        tempDir: work,
        now: t0,
      );
      expect(r.failure, ListeningAiTranscriptFailure.downloadFailed);
      expect(r.message, contains('下载失败'));
      expect(downloads, 1);
      expect(
        ListeningAiTranscriptService.inFailureCooldown('ep-ai-dl',
            now: t0.add(const Duration(minutes: 30))),
        isTrue,
      );

      // 30min 内再点：冷却，不再下载
      final ListeningAiTranscriptResult blocked =
          await ListeningAiTranscriptService.start(
        _ep(id: 'ep-ai-dl'),
        duration: const Duration(minutes: 3),
        cancel: ListeningAiTranscriptCancelToken(),
        downloadAudio: badDl,
        transcode: _transcode(),
        asr: _asr(
            respond: (_) async =>
                const AsrHttpResponse(statusCode: 200, body: '{"text":"x"}')),
        tempDir: work,
        now: t0.add(const Duration(minutes: 30)),
      );
      expect(blocked.ok, isFalse);
      expect(downloads, 1, reason: '1h 冷却内不重复下载/请求');

      // 61min 后：重试成功
      final ListeningAiTranscriptResult ok =
          await ListeningAiTranscriptService.start(
        _ep(id: 'ep-ai-dl'),
        duration: const Duration(minutes: 3),
        cancel: ListeningAiTranscriptCancelToken(),
        downloadAudio: (u, d, c, p) => _downloadOk(u, d, c, p),
        transcode: _transcode(chunks: 1),
        asr: _asr(
            respond: (_) async =>
                const AsrHttpResponse(statusCode: 200, body: '{"text":"hello there."}')),
        tempDir: work,
        now: t0.add(const Duration(minutes: 61)),
      );
      expect(ok.ok, isTrue);
      expect(ok.transcript!.aiGenerated, isTrue);
    });

    test('转码失败：保留人话原因（AVD 没解码器/格式不支持），不调 ASR', () async {
      int asrCalls = 0;
      final ListeningAiTranscriptResult r =
          await ListeningAiTranscriptService.start(
        _ep(id: 'ep-ai-tr'),
        duration: const Duration(minutes: 3),
        cancel: ListeningAiTranscriptCancelToken(),
        downloadAudio: (u, d, c, p) => _downloadOk(u, d, c, p),
        transcode: _transcode(fail: true),
        asr: _asr(respond: (_) async {
          asrCalls++;
          return const AsrHttpResponse(statusCode: 200, body: '{"text":"x"}');
        }),
        tempDir: work,
        now: t0,
      );
      expect(r.failure, ListeningAiTranscriptFailure.transcodeFailed);
      expect(r.message, contains('这台设备没有 audio/mpeg 解码器'));
      expect(asrCalls, 0);
    });

    test('ASR 返回错误：asrFailed + 人话；不写成功缓存', () async {
      final ListeningAiTranscriptResult r =
          await ListeningAiTranscriptService.start(
        _ep(id: 'ep-ai-asr'),
        duration: const Duration(minutes: 3),
        cancel: ListeningAiTranscriptCancelToken(),
        downloadAudio: (u, d, c, p) => _downloadOk(u, d, c, p),
        transcode: _transcode(chunks: 1),
        asr: _asr(
            respond: (_) async =>
                const AsrHttpResponse(statusCode: 401, body: 'unauthorized')),
        tempDir: work,
        now: t0,
      );
      expect(r.failure, ListeningAiTranscriptFailure.asrFailed);
      expect(r.message, isNotEmpty);
      expect(ListeningAiTranscriptService.cached('ep-ai-asr'), isNull);
    });

    test('音频超过 100MB：audioTooLarge 人话，不转码/不调 ASR', () async {
      int tr = 0;
      final ListeningAiTranscriptResult r =
          await ListeningAiTranscriptService.start(
        _ep(id: 'ep-ai-big'),
        duration: const Duration(hours: 2),
        cancel: ListeningAiTranscriptCancelToken(),
        downloadAudio: (u, d, c, p) async {
          throw const ListeningAiAudioTooLargeException();
        },
        transcode: (a, b,
            {required jobId, int chunkSeconds = 105, cancel}) async {
          tr++;
          return const ListeningAudioTranscodeResult.failed(
              code: 'x', message: 'x');
        },
        asr: _asr(
            respond: (_) async =>
                const AsrHttpResponse(statusCode: 200, body: '{"text":"x"}')),
        tempDir: work,
        now: t0,
      );
      expect(r.failure, ListeningAiTranscriptFailure.audioTooLarge);
      expect(r.message, contains('太大'));
      expect(tr, 0);
    });

    test('取消（第 1 块转写中取消）：不再转第 2 块、不写缓存/不写失败冷却、清临时文件', () async {
      final ListeningAiTranscriptCancelToken cancel =
          ListeningAiTranscriptCancelToken();
      int asrCalls = 0;
      final AsrService asr = AsrService(
        config: () => const VoiceConfig(
            apiKey: 'sk-test', baseUrl: 'https://api.deepseek.com'),
        http: ({
          required Uri uri,
          required String apiKey,
          required String filePath,
          required String model,
          required String language,
        }) async {
          asrCalls++;
          cancel.cancel();
          return const AsrHttpResponse(
              statusCode: 200, body: '{"text":"first chunk text."}');
        },
      );
      final ListeningAiTranscriptResult r =
          await ListeningAiTranscriptService.start(
        _ep(id: 'ep-ai-cancel'),
        duration: const Duration(minutes: 4),
        cancel: cancel,
        downloadAudio: (u, d, c, p) => _downloadOk(u, d, c, p),
        transcode: _transcode(chunks: 2),
        asr: asr,
        tempDir: work,
        now: t0,
      );
      expect(r.failure, ListeningAiTranscriptFailure.cancelled);
      expect(asrCalls, 1, reason: '取消后不再转下一块');
      expect(ListeningAiTranscriptService.cached('ep-ai-cancel'), isNull);
      expect(
        ListeningAiTranscriptService.inFailureCooldown('ep-ai-cancel', now: t0),
        isFalse,
        reason: '取消不算失败，不能写冷却',
      );
      expect(Directory('${work.path}/ai_ep-ai-cancel').existsSync(), isFalse);
    });
  });
}
