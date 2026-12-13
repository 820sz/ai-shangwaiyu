/// 播放器边界(v2.38)：把全 App 单例 [AudioService] 收敛成一个**可注入的接口**。
///
/// 为什么需要它(而不是页面里直接 `AudioService.instance`)：
/// 用户真机反馈「音频已经在播(00:09 / 已缓冲 01:05)，中央按钮还是转圈」。
/// 这是**状态机**的 bug，而状态机只在「已 playing + 仍在 buffering」这种组合
/// 下暴露；真实播放器在 flutter_tester 里没有音频输出，只能注入一个假播放器
/// 才能把这条行为**测住**（BRIEF v2.38 第 1 条要求的就是这种测试）。
///
/// 为什么是**一个**流：旧实现分别订阅 `stateStream` 与 `bufferingStream`，
/// 切集时旧订阅还活着，上一集的事件会把这一集的按钮状态覆盖掉。
/// 这里把 playing / buffering / completed 合成一份快照，页面只认最新一份，
/// 并在切集时整体退订（见播放页 `_bindStreams`）。
library;

import 'package:just_audio/just_audio.dart' show PlayerState, ProcessingState;

import '../audio_service.dart';

/// 一次播放状态的快照(纯数据，可直接断言)。
class ListeningPlayback {
  const ListeningPlayback({
    required this.playing,
    this.buffering = false,
    this.completed = false,
  });

  /// 播放中(just_audio 的 `playing`：**暂停/切集后才为 false**)
  final bool playing;

  /// 正在下载/解码(慢网起播会持续好几秒)
  final bool buffering;

  /// 这一集播完了
  final bool completed;

  /// 中央按钮画暂停还是播放。
  ///
  /// **只看 [playing]**：buffering 只影响进度条旁那行小字「缓冲中」，
  /// 绝不能把按钮变回转圈 —— 那正是用户截图里那个 bug。
  bool get showsPause => playing;

  @override
  String toString() =>
      'ListeningPlayback(playing: $playing, buffering: $buffering, '
      'completed: $completed)';
}

/// 播放页需要的播放器能力(只有这些；测试用假实现即可)。
abstract class ListeningAudioPort {
  /// 播放状态快照流(playing + buffering + completed 合一份)
  Stream<ListeningPlayback> get playbackStream;

  /// 播放进度(秒级更新)
  Stream<Duration> get positionStream;

  /// 总时长(null = 还不知道)
  Stream<Duration?> get durationStream;

  /// 已缓冲到的位置
  Stream<Duration> get bufferedStream;

  /// 载入音频(内部先做一次 Range 探测，失败抛 `AudioOpenException`)
  Future<void> load(String url, {bool force = false});

  /// 开始播放。
  ///
  /// ⚠️ 这个 Future 要到「播完 / 被暂停」才完成(just_audio 的语义)，
  /// 所以调用方**必须**用 `unawaited(...)`，绝不能 await 它之后再复位加载态。
  Future<void> play();

  Future<void> pause();

  Future<void> seek(Duration position);

  /// 前进/后退(负数)若干秒
  Future<void> skip({required int seconds});

  Future<void> setSpeed(double speed);
}

/// 生产实现：原样转发到全 App 单例 [AudioService]。
///
/// 只做类型转换，不加任何业务判断 —— 业务规则在播放页的状态机里，
/// 这样测试注入的假实现与生产走的是**同一条**逻辑。
class AudioServicePort implements ListeningAudioPort {
  const AudioServicePort();

  AudioService get _service => AudioService.instance;

  @override
  Stream<ListeningPlayback> get playbackStream =>
      _service.stateStream.map(_toPlayback);

  static ListeningPlayback _toPlayback(PlayerState s) => ListeningPlayback(
        playing: s.playing,
        buffering: s.processingState == ProcessingState.loading ||
            s.processingState == ProcessingState.buffering,
        completed: s.processingState == ProcessingState.completed,
      );

  @override
  Stream<Duration> get positionStream => _service.positionStream;

  @override
  Stream<Duration?> get durationStream => _service.durationStream;

  @override
  Stream<Duration> get bufferedStream => _service.bufferedPositionStream;

  @override
  Future<void> load(String url, {bool force = false}) =>
      _service.load(url, force: force);

  @override
  Future<void> play() => _service.play();

  @override
  Future<void> pause() => _service.pause();

  @override
  Future<void> seek(Duration position) => _service.seek(position);

  @override
  Future<void> skip({required int seconds}) =>
      _service.skip(seconds: seconds);

  @override
  Future<void> setSpeed(double speed) => _service.setSpeed(speed);
}
