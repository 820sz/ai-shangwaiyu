/// 听力播放页测试用的**假件**（v2.38）：不联网、不出声、不碰真实播放器。
///
/// 为什么需要假件：用户反馈的 bug（"播着还转圈"、"退出还在 AI 朗读"）
/// 都是**状态机/生命周期**问题，只有注入"已 playing + 仍 buffering"的播放器、
/// 以及一个能统计 stop 次数的语音门面，才能照用户操作顺序把行为测住。
/// 真实播放器/语音引擎在 flutter_tester 里没有音频输出。
library;

import 'dart:async';

import 'package:readflow/services/listening/listening_audio_port.dart';
import 'package:readflow/services/voice/tts_provider.dart';

/// 假播放器：load 之后**异步**吐一份状态（模拟 real 播放器的流事件，
/// 且保证晚于页面订阅，否则广播流会把事件丢掉）。
class FakeAudioPort implements ListeningAudioPort {
  FakeAudioPort({
    this.playing = true,
    this.buffering = false,
    this.duration = const Duration(minutes: 17, seconds: 49),
    this.buffered = const Duration(minutes: 1, seconds: 5),
  }) {
    // 订阅计数：切集后必须回到 1（旧实现不取消旧订阅时会叠成 2）
    _state.onListen = () => stateListeners++;
    _state.onCancel = () => stateListeners--;
  }

  /// 载入完成时是不是"已经在播"（默认 = 用户截图那个组合：在播 + 仍在缓冲）
  bool playing;
  bool buffering;
  Duration duration;
  Duration buffered;

  int loadCalls = 0;
  int playCalls = 0;
  int pauseCalls = 0;
  int speedCalls = 0;

  /// v2.40：录音稿点句跳转断言用（记录每次 seek 的目标）
  final List<Duration> seekCalls = <Duration>[];
  Duration? lastSeek;

  /// 当前有几个 state 订阅者（切集后必须回到 1，不能叠成 2）
  int stateListeners = 0;

  final StreamController<ListeningPlayback> _state =
      StreamController<ListeningPlayback>.broadcast();
  final StreamController<Duration> _pos =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _dur =
      StreamController<Duration?>.broadcast();
  final StreamController<Duration> _buffer =
      StreamController<Duration>.broadcast();

  @override
  Stream<ListeningPlayback> get playbackStream => _state.stream;

  @override
  Stream<Duration> get positionStream => _pos.stream;

  @override
  Stream<Duration?> get durationStream => _dur.stream;

  @override
  Stream<Duration> get bufferedStream => _buffer.stream;

  @override
  Future<void> load(String url, {bool force = false}) async {
    loadCalls++;
    scheduleMicrotask(_emitInitial);
  }

  void _emitInitial() {
    if (_state.isClosed) return;
    _dur.add(duration);
    _buffer.add(buffered);
    _state.add(ListeningPlayback(playing: playing, buffering: buffering));
  }

  /// 测试里手动改状态（模拟"缓冲结束 / 被暂停 / 播完"）
  void emit({bool? playing, bool? buffering, bool completed = false}) {
    this.playing = playing ?? this.playing;
    this.buffering = buffering ?? this.buffering;
    if (_state.isClosed) return;
    _state.add(ListeningPlayback(
      playing: this.playing,
      buffering: this.buffering,
      completed: completed,
    ));
  }

  @override
  Future<void> play() async {
    playCalls++;
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
  }

  /// 测试手动推进播放位置（模拟 `positionStream` 约每 80ms 的更新）
  void emitPosition(Duration position) {
    if (_pos.isClosed) return;
    _pos.add(position);
  }

  /// 测试手动改总时长（如刚探测到时）
  void emitDuration(Duration d) {
    duration = d;
    if (_dur.isClosed) return;
    _dur.add(d);
  }

  @override
  Future<void> seek(Duration position) async {
    seekCalls.add(position);
    lastSeek = position;
  }

  @override
  Future<void> skip({required int seconds}) async {}

  @override
  Future<void> setSpeed(double speed) async {
    speedCalls++;
  }

  Future<void> close() async {
    await _state.close();
    await _pos.close();
    await _dur.close();
    await _buffer.close();
  }
}

/// 假语音播放器（只统计 stop/dispose 次数）
class FakeVoicePlayer implements VoiceAudioPlayer {
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> playFile(String path) async {}

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

/// 假系统发音后端（只统计 stop/speak 次数）
class FakeSystemTts implements SystemTtsBackend {
  int speakCalls = 0;
  int stopCalls = 0;

  @override
  Future<bool> speak(String text, {String? language, double rate = 0.5}) async {
    speakCalls++;
    return true;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> dispose() async {}
}
