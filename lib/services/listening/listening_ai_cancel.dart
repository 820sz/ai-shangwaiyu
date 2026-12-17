/// 听力 AI 转写的取消令牌（v2.41）。
///
/// 一个轻量 token，服务层/转码通道/Dio 下载共用：`cancel()` 后所有监听者被通知
/// （取消在途下载、native 转码 job），服务在分段间隙检查 `isCancelled` 停止。
/// 取消**不算失败**：不写失败冷却、不留半截文件。
library;

class ListeningAiTranscriptCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  /// 注册取消回调；若已取消立即回调一次（回调异常吞掉，不影响其它监听者）。
  void addListener(void Function() listener) {
    if (_cancelled) {
      try {
        listener();
      } catch (_) {}
      return;
    }
    _listeners.add(listener);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final List<void Function()> copy = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final void Function() l in copy) {
      try {
        l();
      } catch (_) {}
    }
  }
}
