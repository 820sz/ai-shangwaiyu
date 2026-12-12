/// 录音(v2.33 跟读 / 语音输入) —— 自写原生通道,零新依赖。
///
/// 通道:`app/record_audio`(见 `android/.../MainActivity.kt`),三个动作:
/// - `start` → 返回 `{path}`;`NO_PERMISSION` = 用户没给麦克风权限,
///   调用方据此降级为"只播放不录音",**不阻塞其它功能**;
/// - `stop`  → 返回 `{path, bytes}`;录得太短(<0.2s)时原生侧当"没录到"返回 null;
/// - `cancel`→ 结束并删除半截文件。
///
/// 纪律:这里**绝不抛异常**给界面。所有失败收敛成 [RecordingOutcome.ok] + 一句人话,
/// 因为录音是"锦上添花"的能力,不能把主流程(听/写)拖崩。
library;

import 'package:flutter/services.dart';

/// 一次录音操作的结果(开始/结束共用)
class RecordingOutcome {
  const RecordingOutcome({
    required this.ok,
    this.path,
    this.bytes = 0,
    this.note,
  });

  /// 是否成功(开始成功 / 结束并拿到文件)
  final bool ok;

  /// 录音文件绝对路径(ok 时有)
  final String? path;

  /// 文件字节数(结束时)
  final int bytes;

  /// 失败原因(人话,可直接上屏)
  final String? note;

  static const RecordingOutcome cancelled =
      RecordingOutcome(ok: false, note: '已取消录音');
}

class AudioRecorder {
  AudioRecorder._();

  static const MethodChannel _channel = MethodChannel('app/record_audio');

  /// 本机是否支持录音(通道存在 → 支持)。
  ///
  /// 判断方式:调一次 [cancel](无副作用)。`MissingPluginException` = 这个通道
  /// 没注册(比如跑在非 Android 平台/旧包),直接当不支持。
  static Future<bool> get supported async {
    try {
      await _channel.invokeMethod<String>('cancel');
      return true;
    } on MissingPluginException {
      return false;
    } catch (_) {
      // 通道在、只是 cancel 报错:仍然算支持(录音本身可能能用)
      return true;
    }
  }

  static Future<RecordingOutcome> start() async {
    try {
      final Map<Object?, Object?>? res =
          await _channel.invokeMapMethod<Object?, Object?>('start');
      final String? path = res?['path']?.toString();
      if (path == null || path.isEmpty) {
        return const RecordingOutcome(ok: false, note: '录音没能启动,再试一次');
      }
      return RecordingOutcome(ok: true, path: path);
    } on MissingPluginException {
      return const RecordingOutcome(
          ok: false, note: '这台设备不支持录音(通道不可用)');
    } on PlatformException catch (e) {
      return RecordingOutcome(ok: false, note: _friendly(e));
    } catch (_) {
      return const RecordingOutcome(ok: false, note: '录音启动失败');
    }
  }

  static Future<RecordingOutcome> stop() async {
    try {
      final Map<Object?, Object?>? res =
          await _channel.invokeMapMethod<Object?, Object?>('stop');
      if (res == null) {
        return const RecordingOutcome(
            ok: false, note: '这次没录到声音(可能太短),再按住说一句');
      }
      final String? path = res['path']?.toString();
      final int bytes = (res['bytes'] is num) ? (res['bytes'] as num).toInt() : 0;
      if (path == null || bytes <= 0) {
        return const RecordingOutcome(ok: false, note: '这次没录到声音,再试一次');
      }
      return RecordingOutcome(ok: true, path: path, bytes: bytes);
    } on MissingPluginException {
      return const RecordingOutcome(ok: false, note: '这台设备不支持录音');
    } on PlatformException catch (e) {
      return RecordingOutcome(ok: false, note: _friendly(e));
    } catch (_) {
      return const RecordingOutcome(ok: false, note: '录音结束时出错');
    }
  }

  static Future<void> cancel() async {
    try {
      await _channel.invokeMethod<String>('cancel');
    } catch (_) {
      // 取消失败没有任何用户可见后果,忽略
    }
  }

  static String _friendly(PlatformException e) {
    switch (e.code) {
      case 'NO_PERMISSION':
        return '没有麦克风权限:去系统设置里允许「AI上外语」用麦克风,或只用播放';
      case 'BUSY':
        return '上一段还在录,先停下再录';
      case 'REC_START_FAILED':
        return '麦克风被别的应用占用了?关掉录音应用再试';
      default:
        final String msg = e.message ?? '';
        return msg.isEmpty ? '录音失败(${e.code})' : msg;
    }
  }
}
