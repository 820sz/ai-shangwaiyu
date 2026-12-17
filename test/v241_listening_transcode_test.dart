/// v2.41 音频转码 Dart 侧纯函数测试：原生返回解析 + WAV 头校验（不联网、不启通道）。
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/listening/listening_audio_transcode.dart';

/// 造一个 16k/mono/16-bit WAV 头（44 字节）。
List<int> _wavHeader(int dataBytes, {int rate = 16000, int channels = 1, int bits = 16}) {
  final ByteData b = ByteData(44);
  void tag(int off, String s) {
    for (int i = 0; i < 4; i++) {
      b.setUint8(off + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + dataBytes, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, channels, Endian.little);
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate * channels * (bits ~/ 8), Endian.little);
  b.setUint16(32, channels * (bits ~/ 8), Endian.little);
  b.setUint16(34, bits, Endian.little);
  tag(36, 'data');
  b.setUint32(40, dataBytes, Endian.little);
  return b.buffer.asUint8List();
}

void main() {
  group('wavHeaderInfo：验探针/分块的 WAV 头', () {
    test('16k mono 16-bit 标准头 + 数据长度一致 → valid，时长对', () {
      final List<int> bytes = <int>[..._wavHeader(32000), ...List<int>.filled(32000, 0)];
      final Map<String, Object?> info = wavHeaderInfo(bytes);
      expect(info['valid'], isTrue);
      expect(info['sampleRate'], 16000);
      expect(info['channels'], 1);
      expect(info['bits'], 16);
      expect(info['dataBytes'], 32000);
      expect(info['durationSec'], closeTo(1.0, 1e-9));
    });

    test('只传 44 字节头 + totalBytes（探针用法）→ 长度对上即 valid；对不上 invalid', () {
      final List<int> head = _wavHeader(32000);
      expect(wavHeaderInfo(head, totalBytes: 32044)['valid'], isTrue);
      expect(wavHeaderInfo(head, totalBytes: 32043)['valid'], isFalse);
      expect(wavHeaderInfo(head)['valid'], isFalse,
          reason: '只传头又不给总长：dataLen 对 0，不能误报 valid');
    });

    test('头不对/长度对不上/太短 → invalid', () {
      expect(wavHeaderInfo(<int>[1, 2, 3])['valid'], isFalse);
      expect(wavHeaderInfo(<int>[..._wavHeader(100), ...List<int>.filled(50, 0)])['valid'], isFalse);
      expect(
        wavHeaderInfo(<int>[..._wavHeader(32000, rate: 44100), ...List<int>.filled(32000, 0)])['valid'],
        isFalse,
        reason: '不是 16k',
      );
    });
  });

  group('parseTranscodeResult：原生返回容错', () {
    test('成功：chunks 解析、坏条目跳过、total 缺失用最后一块兜底', () {
      final ListeningAudioTranscodeResult r = parseTranscodeResult(<String, Object?>{
        'ok': true,
        'chunks': <Object?>[
          <String, Object?>{
            'path': '/cache/a.wav',
            'startSec': 0,
            'durationSec': 105.0,
            'bytes': 3360044,
          },
          'bad',
          <String, Object?>{'path': ''},
          <String, Object?>{
            'path': '/cache/b.wav',
            'startSec': '105.5',
            'durationSec': 34.5,
            'bytes': '1104000',
          },
        ],
      });
      expect(r.ok, isTrue);
      expect(r.chunks, hasLength(2));
      expect(r.chunks[0].startSec, 0);
      expect(r.chunks[1].startSec, 105.5);
      expect(r.chunks[1].bytes, 1104000);
      expect(r.totalDurationSec, 140.0);
    });

    test('失败：code/message 保留；cancelled 标记；空 chunks 当 empty_audio', () {
      final ListeningAudioTranscodeResult f = parseTranscodeResult(<String, Object?>{
        'ok': false,
        'code': 'unsupported_format',
        'message': '这台设备没有 audio/mpeg 解码器',
      });
      expect(f.ok, isFalse);
      expect(f.code, 'unsupported_format');
      expect(f.message, contains('解码器'));
      expect(f.cancelled, isFalse);

      final ListeningAudioTranscodeResult c = parseTranscodeResult(
          <String, Object?>{'ok': false, 'code': 'cancelled', 'message': '已取消'});
      expect(c.cancelled, isTrue);

      final ListeningAudioTranscodeResult empty = parseTranscodeResult(
          <String, Object?>{'ok': true, 'chunks': <Object?>[]});
      expect(empty.ok, isFalse);
      expect(empty.code, 'empty_audio');

      final ListeningAudioTranscodeResult junk = parseTranscodeResult('not a map');
      expect(junk.ok, isFalse);
    });
  });
}
