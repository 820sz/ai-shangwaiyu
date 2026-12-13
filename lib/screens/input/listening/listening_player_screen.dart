/// 听力播放页(v2.33)。
///
/// 只做"听"这一件事:
/// - 播放/暂停、快退快进 15s、倍速(0.75/1.0/1.25/1.5)、拖动进度;
/// - 进度每 5 秒落 Hive(继续听能接着播,**不重新拉 feed**);
/// - 收藏一集;听完了标 `finished`,「继续听」里就不再出现;
/// - 音频地址**原样使用**,不改写不代理:版权内容只在用户自己点播时联网播放。
///
/// 理解题/听写/跟读是下一步(本页底部如实写明"还没接上",不做假按钮)。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart' show PlayerState, ProcessingState;

import '../../../config/v4_theme.dart';
import '../../../services/audio_service.dart';
import '../../../services/external_link.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_exercise.dart';
import '../../../services/listening/listening_shadowing.dart';
import '../../../services/listening/listening_store.dart';
import '../../../services/voice/voice_service.dart';
import '../../../widgets/rf/rf.dart';
import 'listening_dictation_screen.dart';
import 'listening_exercise_screen.dart';
import 'listening_shadowing_screen.dart';

class ListeningPlayerScreen extends StatefulWidget {
  const ListeningPlayerScreen({
    super.key,
    required this.episode,
    required this.sourceLabel,
    this.playlist,
    this.initialIndex = 0,
    this.debugLoadError,
  });

  final ListeningEpisode episode;
  final String sourceLabel;

  /// v2.35:同一个源里的其它集(传了才有「上一集 / 下一集」)。
  /// 用户反馈"没法切换" —— 以前只能退回列表再点一集。
  final List<ListeningEpisode>? playlist;

  /// 在 [playlist] 里的起始下标(只有传了 [playlist] 才有效)
  final int initialIndex;

  /// **仅 widget 测试用**:直接显示这个失败原因,不碰真实播放器/网络。
  /// 生产永远不传(用户失败态走 [AudioOpenException] 的人话原因)。
  final String? debugLoadError;

  @override
  State<ListeningPlayerScreen> createState() => _ListeningPlayerScreenState();
}

class _ListeningPlayerScreenState extends State<ListeningPlayerScreen> {
  final AudioService _audio = AudioService.instance;

  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<bool>? _bufferingSub;
  StreamSubscription<Duration>? _bufferedSub;

  late final List<ListeningEpisode> _playlist;
  late int _index;

  bool _loading = true;
  bool _playing = false;
  bool _buffering = false;
  String? _error;
  String? _errorReason;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffered = Duration.zero;
  int _lastSavedSec = -100;
  double _speed = 1.0;
  late bool _saved;

  /// AI 朗读简介（不依赖源站）正在出声
  bool _busyAiRead = false;

  ListeningEpisode get _episode => _playlist[_index];

  bool get _hasPrev => _index > 0;

  bool get _hasNext => _index < _playlist.length - 1;

  @override
  void initState() {
    super.initState();
    final List<ListeningEpisode>? list = widget.playlist;
    _playlist = (list == null || list.isEmpty)
        ? <ListeningEpisode>[widget.episode]
        : List<ListeningEpisode>.of(list);
    _index = _playlist.length <= 1
        ? 0
        : widget.initialIndex.clamp(0, _playlist.length - 1);
    _saved = ListeningStore.isSaved(_episode.id);
    final String? debugError = widget.debugLoadError;
    if (debugError != null) {
      _loading = false;
      _error = debugError;
      _errorReason = debugError;
      return;
    }
    _open();
  }

  /// 订阅播放器流(位置/时长/状态/缓冲)。切集时复用同一批订阅。
  void _bindStreams() {
    _posSub ??= _audio.positionStream.listen((Duration d) {
      if (!mounted) return;
      setState(() => _position = d);
      final int sec = d.inSeconds;
      if ((sec - _lastSavedSec).abs() >= 5) {
        _lastSavedSec = sec;
        unawaited(_saveProgress());
      }
    });
    _durSub ??= _audio.durationStream.listen((Duration? d) {
      if (!mounted || d == null) return;
      setState(() => _duration = d);
    });
    _stateSub ??= _audio.stateStream.listen((PlayerState st) {
      if (!mounted) return;
      setState(() => _playing = st.playing);
      if (st.processingState == ProcessingState.completed) {
        unawaited(_saveProgress(finished: true));
      }
    });
    _bufferingSub ??= _audio.bufferingStream.listen((bool b) {
      if (mounted) setState(() => _buffering = b);
    });
    _bufferedSub ??= _audio.bufferedPositionStream.listen((Duration d) {
      if (mounted && d != _buffered) setState(() => _buffered = d);
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _bufferingSub?.cancel();
    _bufferedSub?.cancel();
    // 退出页面就暂停(不 dispose 全局播放器:回列表还能接着播同一集)
    if (widget.debugLoadError == null) {
      _audio.pause().catchError((_) {});
      unawaited(_saveProgress());
    }
    super.dispose();
  }

  Future<void> _open() async {
    final String? debugError = widget.debugLoadError;
    if (debugError != null) {
      // 仅测试:永远停在失败态,用来点「重试 / 浏览器」验证回退路径不崩
      if (mounted) {
        setState(() {
          _loading = false;
          _error = debugError;
          _errorReason = debugError;
        });
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _errorReason = null;
      _buffering = false;
      _buffered = Duration.zero;
    });
    final ListeningEpisode ep = _episode;
    try {
      // 先探测再载入:探测给出人话原因(403/404/不是音频/连不上)
      await _audio.load(ep.audioUrl, force: true);
      // 接着上次的位置(进度里存过 audioUrl 才走到这里)
      final ListeningProgress? p = ListeningStore.progressOf(ep.id);
      if (p != null && !p.finished && p.position > Duration.zero) {
        await _audio.seek(p.position);
      }
      _bindStreams();
      await _audio.play();
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      final String message = e is AudioOpenException ? e.message : '$e';
      final String reason = e is AudioOpenException ? e.reason : message;
      setState(() {
        _loading = false;
        _error = message;
        _errorReason = reason;
      });
    }
  }

  /// 切到列表里的另一集(切之前先把当前进度落盘)
  Future<void> _switchTo(int next) async {
    if (next < 0 || next >= _playlist.length || next == _index) return;
    if (widget.debugLoadError == null) {
      // 仅在真实播放时落进度/暂停;测试注入失败态时不碰真实 IO/播放器
      await _saveProgress();
      await _audio.pause().catchError((_) {});
    }
    if (!mounted) return;
    setState(() {
      _index = next;
      _saved = ListeningStore.isSaved(_playlist[next].id);
      _error = null;
      _errorReason = null;
      _position = Duration.zero;
      _duration = Duration.zero;
      _buffered = Duration.zero;
    });
    await _open();
  }

  /// 失败态兜底:把原始音频交给系统浏览器(用户自己判断要不要换源)
  Future<void> _openInBrowser() async {
    final bool ok = await launchExternalUrl(_episode.audioUrl);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没有可用的浏览器:可以复制音频地址到浏览器里打开')),
      );
    }
  }

  /// v2.36 兜底:**不依赖源站**也能听。
  ///
  /// 播客音频常挂在美国的 CDN / 广告中转链上，国内网络经常整条链打不开；
  /// 但只要配了 DeepSeek Key，语音合成（api.deepseek.com）是通的 ——
  /// 所以把这一集的文字简介交给 AI 朗读，至少"听"这件事能成立，
  /// 也能接着用已有的「跟读」「听写」。
  Future<void> _aiRead() async {
    final String text = widget.episode.summary.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('这一集没有文字简介，AI 没法朗读')),
      );
      return;
    }
    setState(() => _busyAiRead = true);
    await _audio.pause().catchError((_) {});
    final VoiceResult r = await VoiceService.instance.speakSentence(text);
    if (!mounted) return;
    setState(() => _busyAiRead = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r.ok
              ? '正在用「${r.engineLabel}」朗读这一集的简介'
              : '朗读失败：${r.note ?? '检查语音设置'}',
        ),
      ),
    );
  }

  Future<void> _saveProgress({bool finished = false}) async {
    await ListeningStore.saveProgress(
      episode: _episode,
      position: _position,
      finished: finished,
    );
  }

  Future<void> _togglePlay() async {
    try {
      if (_playing) {
        await _audio.pause();
      } else {
        await _audio.play();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'.replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _cycleSpeed() async {
    final double next = AudioService.nextSpeed(_speed);
    await _audio.setSpeed(next);
    if (mounted) setState(() => _speed = next);
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfPage(
      title: widget.sourceLabel,
      eyebrow: '听力 · 播放',
      scroll: false,
      // v2.35:上一集/下一集放在页头 —— 用户反馈"没法切换",而它是听播客的
      // 高频动作,不该退回列表再点。
      actions: <Widget>[
        RfHeaderAction(
          icon: Icons.skip_previous_rounded,
          tooltip: '上一集',
          onTap: _hasPrev ? () => _switchTo(_index - 1) : null,
        ),
        RfHeaderAction(
          icon: Icons.skip_next_rounded,
          tooltip: '下一集',
          onTap: _hasNext ? () => _switchTo(_index + 1) : null,
        ),
      ],
      body: _error != null
          ? _buildErrorView(s)
          : SingleChildScrollView(
              padding: RfGap.page,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(child: _cover(s)),
                  const SizedBox(height: RfGap.md),
                  Text(
                    _episode.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.cardTitle(s),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    <String>[
                      if (_playlist.length > 1)
                        '第 ${_index + 1} / ${_playlist.length} 集',
                      if ((_episode.author ?? '').isNotEmpty)
                        _episode.author!,
                      if ((_episode.published ?? '').isNotEmpty)
                        _episode.published!,
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s),
                  ),
                  const SizedBox(height: RfGap.md),
                  RfCard(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Column(
                      children: <Widget>[
                        Slider(
                          value: _sliderValue,
                          max: _sliderMax,
                          activeColor: s.accent,
                          onChanged: _loading
                              ? null
                              : (double v) async {
                                  final Duration target =
                                      Duration(seconds: v.round());
                                  setState(() => _position = target);
                                  await _audio.seek(target);
                                },
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: <Widget>[
                              Text(
                                AudioService.formatDuration(_position),
                                style: RfType.meta(s),
                              ),
                              const Spacer(),
                              Text(
                                AudioService.formatDuration(_duration),
                                style: RfType.meta(s),
                              ),
                            ],
                          ),
                        ),
                        // v2.35:慢网时"已缓冲多少"就是"它在动"的证据。
                        if (_buffered > Duration.zero || _buffering)
                          Padding(
                            padding: const EdgeInsets.only(top: 2, left: 8, right: 8),
                            child: Row(
                              children: <Widget>[
                                Icon(Icons.cloud_download_outlined,
                                    size: 12, color: s.inkFaint),
                                const SizedBox(width: 4),
                                Text(
                                  '已缓冲 ${AudioService.formatDuration(_buffered)}',
                                  style: RfType.meta(s).copyWith(color: s.inkFaint),
                                ),
                                if (_buffering) ...<Widget>[
                                  const Spacer(),
                                  Text(
                                    '缓冲中…',
                                    style: RfType.meta(s).copyWith(color: s.inkFaint),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        const SizedBox(height: RfGap.xs),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            RfHeaderAction(
                              icon: Icons.replay_10_rounded,
                              size: 24,
                              dimension: 44,
                              onTap: _loading
                                  ? null
                                  : () => _audio.skip(seconds: -10),
                            ),
                            const SizedBox(width: RfGap.lg),
                            _playButton(s),
                            const SizedBox(width: RfGap.lg),
                            RfHeaderAction(
                              icon: Icons.forward_10_rounded,
                              size: 24,
                              dimension: 44,
                              onTap: _loading
                                  ? null
                                  : () => _audio.skip(seconds: 10),
                            ),
                          ],
                        ),
                        const SizedBox(height: RfGap.sm),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            RfPillButton(
                              label: '${_speed}x',
                              selected: _speed != 1.0,
                              onTap: _cycleSpeed,
                              icon: Icons.speed_rounded,
                            ),
                            const SizedBox(width: RfGap.xs),
                            RfPillButton(
                              label: _saved ? '已收藏' : '收藏',
                              selected: _saved,
                              icon: _saved
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              onTap: _toggleSaved,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: RfGap.md),
                  if (_loading || _buffering)
                    RfNotice(
                      text: _loading
                          ? '正在连接音频…音频要连几跳跳转链,慢网会等几秒。'
                          : '缓冲中…已缓冲 ${AudioService.formatDuration(_buffered)},先听到这里。',
                      icon: Icons.info_outline_rounded,
                    )
                  else ...<Widget>[
                    if (ListeningExercise.canMakeQuiz(_episode))
                      Padding(
                        padding: const EdgeInsets.only(bottom: RfGap.xs),
                        child: RfPrimaryButton(
                          label: '做理解题',
                          icon: Icons.quiz_outlined,
                          onPressed: _openExercise,
                        ),
                      ),
                    if (ReferenceSentences.from(_episode.summary)
                        .isNotEmpty)
                      RfSecondaryButton(
                        label: '跟读这几句',
                        icon: Icons.record_voice_over_outlined,
                        expand: true,
                        onPressed: _openShadowing,
                      ),
                    if (_episode.link.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: RfGap.xs),
                      RfSecondaryButton(
                        label: '听写几句',
                        icon: Icons.keyboard_alt_outlined,
                        expand: true,
                        onPressed: _openDictation,
                      ),
                    ],
                    const SizedBox(height: RfGap.xs),
                    const RfNotice(
                      icon: Icons.info_outline_rounded,
                      text: '理解题按节目简介出；跟读/听写的示范音是系统/DeepSeek 发音，'
                          '不是主播原声；听写文字来自节目页，不是逐字稿。',
                    ),
                  ],
                  if ((_episode.summary).isNotEmpty) ...<Widget>[
                    const RfSectionTitle(index: '01', title: '这一集讲什么'),
                    RfCard(
                      child: Text(
                        _episode.summary,
                        maxLines: 6,
                        overflow: TextOverflow.ellipsis,
                        style: RfType.body(s),
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  double get _sliderMax =>
      _duration.inSeconds <= 0 ? 1 : _duration.inSeconds.toDouble();

  double get _sliderValue =>
      _position.inSeconds.clamp(0, _sliderMax.toInt()).toDouble();

  /// 失败态(v2.35):不显示 raw exception,显示 probe 分类出来的人话原因,
  /// 并给两个可行动出口:重试 / 用系统浏览器打开原始音频。
  Widget _buildErrorView(V4Skin s) {
    final String reason = _errorReason ?? _error ?? '这一集现在打不开';
    return SingleChildScrollView(
      padding: RfGap.page,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: RfGap.lg),
          Icon(Icons.headset_off_rounded, size: 44, color: s.inkFaint),
          const SizedBox(height: RfGap.sm),
          Text('这一集现在打不开', textAlign: TextAlign.center, style: RfType.cardTitle(s)),
          const SizedBox(height: 6),
          Text(
            reason,
            textAlign: TextAlign.center,
            style: RfType.meta(s),
          ),
          const SizedBox(height: RfGap.md),
          RfPrimaryButton(
            label: '重试',
            icon: Icons.refresh_rounded,
            onPressed: _open,
          ),
          const SizedBox(height: RfGap.xs),
          RfSecondaryButton(
            label: '用浏览器打开原始音频',
            icon: Icons.open_in_browser_rounded,
            expand: true,
            onPressed: _openInBrowser,
          ),
          const SizedBox(height: RfGap.xs),
          // 源站整条链打不开时的可靠出口：AI 朗读（走 DeepSeek，国内可达）
          RfSecondaryButton(
            label: _busyAiRead ? '正在朗读…' : '让 AI 朗读这一集（不用源站）',
            icon: Icons.record_voice_over_outlined,
            expand: true,
            onPressed: _busyAiRead ? null : _aiRead,
          ),
          if (_playlist.length > 1) ...<Widget>[
            const SizedBox(height: RfGap.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                RfPillButton(
                  label: '上一集',
                  icon: Icons.skip_previous_rounded,
                  onTap: _hasPrev ? () => _switchTo(_index - 1) : null,
                ),
                const SizedBox(width: RfGap.xs),
                RfPillButton(
                  label: '下一集',
                  icon: Icons.skip_next_rounded,
                  onTap: _hasNext ? () => _switchTo(_index + 1) : null,
                ),
              ],
            ),
          ],
          const SizedBox(height: RfGap.md),
          RfNotice(
            icon: Icons.info_outline_rounded,
            text: '音频由播客源站提供:403 多半是防盗链(可先开浏览器听,再回来点重试);'
                '404 表示这一集已下架;返回网页说明源站换了地址。',
          ),
        ],
      ),
    );
  }

  Widget _playButton(V4Skin s) => RfTapScale(
        onTap: _loading ? null : _togglePlay,
        child: Container(
          width: 64,
          height: 64,
          decoration: RfGlass.accentDecoration(s, radius: 32),
          alignment: Alignment.center,
          child: _loading
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(s.onAccent),
                  ),
                )
              : Icon(
                  _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 34,
                  color: s.onAccent,
                ),
        ),
      );

  Widget _cover(V4Skin s) {
    final Widget fallback = Container(
      decoration: BoxDecoration(
        gradient: RfGlass.tileGradient(s, 1),
        borderRadius: BorderRadius.circular(20),
      ),
      alignment: Alignment.center,
      child: Icon(Icons.headphones_rounded, size: 48, color: s.ink),
    );
    final String url = _episode.imageUrl ?? '';
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        width: 148,
        height: 148,
        child: url.startsWith('http')
            ? Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => fallback,
                loadingBuilder: (BuildContext c, Widget w, ImageChunkEvent? p) =>
                    p == null ? w : fallback,
              )
            : fallback,
      ),
    );
  }

  Future<void> _toggleSaved() async {
    final bool now = await ListeningStore.toggleSaved(_episode);
    if (mounted) setState(() => _saved = now);
  }

  void _openDictation() {
    _audio.pause().catchError((_) {});
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ListeningDictationScreen(
          episode: _episode,
          sourceLabel: widget.sourceLabel,
        ),
      ),
    );
  }

  void _openShadowing() {
    _audio.pause().catchError((_) {});
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ListeningShadowingScreen(
          summary: _episode.summary,
          sourceLabel: widget.sourceLabel,
          episodeTitle: _episode.title,
        ),
      ),
    );
  }

  void _openExercise() {
    // 做题时先暂停，免得"边听边答"变成听写（那是下一步的功能）
    _audio.pause().catchError((_) {});
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ListeningExerciseScreen(
          episode: _episode,
          sourceLabel: widget.sourceLabel,
        ),
      ),
    );
  }
}
