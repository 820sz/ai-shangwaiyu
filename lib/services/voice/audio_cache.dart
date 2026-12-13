import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// TTS 音频本地缓存(v2.32)。
///
/// 目录:`<应用支持目录>/voice_cache/<sha1(model|voice|speed|text)>.mp3`
/// - **命中直接播放,0 网络请求**(路线图验收:同词二次播放 0 请求);
/// - **LRU 清理**:默认上限 200 条 / 50MB(可配),按文件最后访问时间淘汰;
/// - 所有 I/O 失败都吞掉并返回 null:缓存只是加速,不能成为发音失败的原因。
class AudioCache {
  AudioCache({
    required this.directory,
    this.maxEntries = defaultMaxEntries,
    this.maxBytes = defaultMaxBytes,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const int defaultMaxEntries = 200;
  static const int defaultMaxBytes = 50 * 1024 * 1024;

  /// 缓存扩展名(DeepSeek 语音按 mp3 请求)
  // DeepSeek TTS 返回 wav（format=wav），缓存后缀跟着改，播放器靠内容识别格式
  static const String extension = '.wav';

  final Directory directory;

  /// 上限(条):超过就淘汰最久没被用的
  int maxEntries;

  /// 上限(字节)
  int maxBytes;

  /// 可注入时钟:单测里用假时间做确定性的 LRU 断言
  final DateTime Function() _clock;

  /// 缓存键(纯函数,**只含影响音频内容的字段**,不含 API Key ——
  /// 换 Key 但模型/音色/文本没变时,旧音频仍然有效)。
  static String keyFor({
    required String model,
    required String voice,
    required double speed,
    required String text,
  }) {
    final raw = '$model|$voice|${speed.toStringAsFixed(2)}|${text.trim()}';
    return sha1.convert(utf8.encode(raw)).toString();
  }

  File fileFor(String key) =>
      File(p.join(directory.path, '$key$extension'));

  /// 读缓存:命中就刷新访问时间(实现 LRU)并返回文件;未命中返回 null。
  Future<File?> get(String key) async {
    try {
      final f = fileFor(key);
      if (!await f.exists()) return null;
      await f.setLastModified(_clock());
      return f;
    } catch (_) {
      return null;
    }
  }

  /// 写入缓存并顺手做一次 LRU 清理。返回落盘文件;失败返回 null(调用方降级)。
  Future<File?> put(String key, List<int> bytes) async {
    if (bytes.isEmpty) return null;
    try {
      await directory.create(recursive: true);
      final target = fileFor(key);
      final tmp = File('${target.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      if (await target.exists()) {
        try {
          await target.delete();
        } catch (_) {}
      }
      await tmp.rename(target.path);
      await target.setLastModified(_clock());
      await trim();
      return target;
    } catch (_) {
      return null;
    }
  }

  /// 删掉一条缓存(音频损坏 / 解码失败时用,下次会重新请求)
  Future<void> remove(String key) async {
    try {
      final f = fileFor(key);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// 当前缓存条数
  Future<int> count() async {
    final files = await _list();
    return files.length;
  }

  /// 当前缓存总字节
  Future<int> totalBytes() async {
    final files = await _list();
    return files.fold<int>(0, (sum, f) => sum + f.size);
  }

  /// LRU 清理:按"最后访问时间"从旧到新删,直到条数与字节都在上限内。
  Future<void> trim() async {
    try {
      final files = await _list();
      if (files.isEmpty) return;
      files.sort((a, b) => a.modified.compareTo(b.modified));
      final limitEntries = maxEntries < 1 ? 1 : maxEntries;
      final limitBytes = maxBytes < 1 ? 1 : maxBytes;
      var bytes = files.fold<int>(0, (sum, f) => sum + f.size);
      var i = 0;
      while (i < files.length &&
          (files.length - i > limitEntries || bytes > limitBytes)) {
        final victim = files[i++];
        try {
          await victim.file.delete();
        } catch (_) {
          // 删不掉(被播放器占着/权限)—— 继续处理下一条,不让清理卡死
        }
        bytes -= victim.size;
        if (bytes < 0) bytes = 0;
      }
    } catch (_) {
      // 清理是尽力而为
    }
  }

  /// 清空整个缓存目录(Settings 里的"清空语音缓存"用;失败不抛)
  Future<void> clear() async {
    try {
      if (!await directory.exists()) return;
      await for (final e in directory.list()) {
        if (e is File) {
          try {
            await e.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<List<_CacheFile>> _list() async {
    final out = <_CacheFile>[];
    try {
      if (!await directory.exists()) return out;
      await for (final e in directory.list()) {
        if (e is! File) continue;
        if (!e.path.endsWith(extension)) continue;
        try {
          final st = await e.stat();
          out.add(_CacheFile(e, st.modified, st.size));
        } catch (_) {}
      }
    } catch (_) {}
    return out;
  }
}

class _CacheFile {
  const _CacheFile(this.file, this.modified, this.size);

  final File file;
  final DateTime modified;
  final int size;
}
