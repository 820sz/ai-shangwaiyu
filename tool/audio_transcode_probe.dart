/// 听力 AI 转写 · 原生转码探针（v2.41，Lead 模拟机实测用）。
///
/// 用法（模拟机，无需 Key）：
/// ```
/// flutter run -d emulator-5554 -t tool/audio_transcode_probe.dart \
///   --dart-define=AUDIO_URL=https://.../episode.mp3
/// # 或设备上已有文件:
/// flutter run -d emulator-5554 -t tool/audio_transcode_probe.dart \
///   --dart-define=AUDIO_PATH=/data/user/0/com.readflow.readflow/cache/a.mp3
/// # 可选: --dart-define=CHUNK_SECONDS=105
/// ```
/// 探针下载/使用音频 → 调 `ListeningAudioTranscodeService.transcode`（同生产通道
/// `app/listening_transcode`）→ 把 `result.json`（每块 path/bytes/startSec/
/// durationSec + WAV 头校验 sampleRate/channels/bits/valid）写到 app 临时目录
/// `transcode_probe/`，日志打印 `TRANSCODE_PROBE_DIR=<绝对路径>`；
/// Lead 用 `adb pull <路径>` 拿 WAV 分块与 result.json 验头/时长/大小。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'package:readflow/services/listening/listening_audio_transcode.dart';

const String _audioUrl = String.fromEnvironment('AUDIO_URL');
const String _audioPath = String.fromEnvironment('AUDIO_PATH');
const int _chunkSeconds = int.fromEnvironment('CHUNK_SECONDS', defaultValue: 105);

final ValueNotifier<String> _status = ValueNotifier<String>('准备中…');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ValueListenableBuilder<String>(
              valueListenable: _status,
              builder: (BuildContext _, String v, Widget? _) =>
                  SingleChildScrollView(child: SelectableText(v)),
            ),
          ),
        ),
      ),
    ),
  );
  unawaited(_run());
}

Future<void> _run() async {
  final StringBuffer log = StringBuffer();
  void say(String s) {
    log.writeln(s);
    _status.value = log.toString();
    debugPrint('TRANSCODE_PROBE $s');
  }

  try {
    final Directory tmp = await getTemporaryDirectory();
    final Directory outDir = Directory('${tmp.path}/transcode_probe');
    await outDir.create(recursive: true);

    String input = '';
    if (_audioUrl.isNotEmpty) {
      say('下载音频: $_audioUrl');
      input = '${outDir.path}${Platform.pathSeparator}input.mp3';
      final Dio dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 60),
        followRedirects: true,
      ));
      await dio.download(
        _audioUrl,
        input,
        onReceiveProgress: (int r, int total) {
          _status.value = '下载音频 $r / ${total > 0 ? total : '?'} 字节…';
        },
      );
    } else if (_audioPath.isNotEmpty) {
      input = _audioPath;
    } else {
      say('缺少 --dart-define=AUDIO_URL=... 或 AUDIO_PATH=...');
      return;
    }

    final File inFile = File(input);
    if (!inFile.existsSync()) {
      say('输入文件不存在: $input');
      return;
    }
    say('输入: ${inFile.path} bytes=${inFile.lengthSync()}');
    final String jobId = 'probe_${DateTime.now().millisecondsSinceEpoch}';
    final Stopwatch sw = Stopwatch()..start();
    final ListeningAudioTranscodeResult r =
        await ListeningAudioTranscodeService.transcode(
      input,
      outDir.path,
      jobId: jobId,
      chunkSeconds: _chunkSeconds,
    );
    sw.stop();

    final Map<String, Object?> result = <String, Object?>{
      'ok': r.ok,
      'jobId': jobId,
      'inputBytes': inFile.lengthSync(),
      'elapsedMs': sw.elapsedMilliseconds,
      'chunkSeconds': _chunkSeconds,
      'code': r.code,
      'message': r.message,
      'codec': r.codec,
      'totalDurationSec': r.totalDurationSec,
      'chunks': <Map<String, Object?>>[],
    };
    final List<Map<String, Object?>> chunkRows = <Map<String, Object?>>[];
    for (final ListeningAudioChunk c in r.chunks) {
      final File f = File(c.path);
      List<int> head = <int>[];
      if (f.existsSync()) {
        final RandomAccessFile raf = f.openSync();
        try {
          head = raf.readSync(44);
        } finally {
          raf.closeSync();
        }
      }
      Map<String, Object?> wav = <String, Object?>{'valid': false};
      if (head.length >= 44) {
        wav = wavHeaderInfo(head, totalBytes: f.lengthSync());
      }
      final Map<String, Object?> row = <String, Object?>{
        ...c.toMap(),
        'exists': f.existsSync(),
        'wav': wav,
      };
      chunkRows.add(row);
    }
    result['chunks'] = chunkRows;
    final File rf = File('${outDir.path}${Platform.pathSeparator}result.json');
    rf.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(result));

    say('ok=${r.ok} code=${r.code} msg=${r.message}');
    say('codec=${r.codec} totalDurationSec=${r.totalDurationSec.toStringAsFixed(2)} '
        'chunks=${r.chunks.length} elapsedMs=${sw.elapsedMilliseconds}');
    for (final Map<String, Object?> row in chunkRows) {
      say('chunk ${row['path']} bytes=${row['bytes']} start=${row['startSec']} '
          'dur=${row['durationSec']} wav=${jsonEncode(row['wav'])}');
    }
    say('result.json=${rf.path}');
    say('TRANSCODE_PROBE_DIR=${outDir.path}');
  } catch (e) {
    say('异常: $e');
  }
}
