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
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_exercise.dart';
import '../../../services/listening/listening_shadowing.dart';
import '../../../services/listening/listening_store.dart';
import '../../../widgets/rf/rf.dart';
import 'listening_dictation_screen.dart';
import 'listening_exercise_screen.dart';
import 'listening_shadowing_screen.dart';

class ListeningPlayerScreen extends StatefulWidget {
  const ListeningPlayerScreen({
    super.key,
    required this.episode,
    required this.sourceLabel,
  });

  final ListeningEpisode episode;
  final String sourceLabel;

  @override
  State<ListeningPlayerScreen> createState() => _ListeningPlayerScreenState();
}

class _ListeningPlayerScreenState extends State<ListeningPlayerScreen> {
  final AudioService _audio = AudioService.instance;

  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;

  bool _loading = true;
  bool _playing = false;
  String? _error;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  int _lastSavedSec = -100;
  double _speed = 1.0;
  late bool _saved;

  @override
  void initState() {
    super.initState();
    _saved = ListeningStore.isSaved(widget.episode.id);
    _open();
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    // 退出页面就暂停(不 dispose 全局播放器:回列表还能接着播同一集)
    _audio.pause().catchError((_) {});
    unawaited(_saveProgress());
    super.dispose();
  }

  Future<void> _open() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _audio.load(widget.episode.audioUrl);
      // 接着上次的位置(进度里存过 audioUrl 才走到这里)
      final ListeningProgress? p = ListeningStore.progressOf(widget.episode.id);
      if (p != null && !p.finished && p.position > Duration.zero) {
        await _audio.seek(p.position);
      }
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
      await _audio.play();
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _saveProgress({bool finished = false}) async {
    await ListeningStore.saveProgress(
      episode: widget.episode,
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
      body: _error != null
          ? Center(
              child: RfErrorState(message: _error!, onRetry: _open),
            )
          : SingleChildScrollView(
              padding: RfGap.page,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(child: _cover(s)),
                  const SizedBox(height: RfGap.md),
                  Text(
                    widget.episode.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.cardTitle(s),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    <String>[
                      if ((widget.episode.author ?? '').isNotEmpty)
                        widget.episode.author!,
                      if ((widget.episode.published ?? '').isNotEmpty)
                        widget.episode.published!,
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
                  if (_loading)
                    const RfNotice(
                      text: '正在缓冲音频…网络不好时多等几秒,或换一个源。',
                      icon: Icons.info_outline_rounded,
                    )
                  else ...<Widget>[
                    if (ListeningExercise.canMakeQuiz(widget.episode))
                      Padding(
                        padding: const EdgeInsets.only(bottom: RfGap.xs),
                        child: RfPrimaryButton(
                          label: '做理解题',
                          icon: Icons.quiz_outlined,
                          onPressed: _openExercise,
                        ),
                      ),
                    if (ReferenceSentences.from(widget.episode.summary)
                        .isNotEmpty)
                      RfSecondaryButton(
                        label: '跟读这几句',
                        icon: Icons.record_voice_over_outlined,
                        expand: true,
                        onPressed: _openShadowing,
                      ),
                    if (widget.episode.link.trim().isNotEmpty) ...<Widget>[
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
                  if ((widget.episode.summary).isNotEmpty) ...<Widget>[
                    const RfSectionTitle(index: '01', title: '这一集讲什么'),
                    RfCard(
                      child: Text(
                        widget.episode.summary,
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
    final String url = widget.episode.imageUrl ?? '';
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
    final bool now = await ListeningStore.toggleSaved(widget.episode);
    if (mounted) setState(() => _saved = now);
  }

  void _openDictation() {
    _audio.pause().catchError((_) {});
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ListeningDictationScreen(
          episode: widget.episode,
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
          summary: widget.episode.summary,
          sourceLabel: widget.sourceLabel,
          episodeTitle: widget.episode.title,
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
          episode: widget.episode,
          sourceLabel: widget.sourceLabel,
        ),
      ),
    );
  }
}
