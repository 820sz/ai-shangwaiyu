/// 听力播放页(v2.33 起;v2.38 修「播着还转圈 / 退出还在 AI 朗读」)。
///
/// 只做"听"这一件事:
/// - 播放/暂停、快退快进 10s、倍速(0.75/1.0/1.25/1.5)、拖动进度;
/// - 进度每 5 秒落 Hive(继续听能接着播,**不重新拉 feed**);
/// - 收藏一集;听完了标 `finished`,「继续听」里就不再出现;
/// - 音频地址**原样使用**,不改写不代理:版权内容只在用户自己点播时联网播放。
///
/// v2.38 的两条硬约束(用户真机反馈):
/// 1. **`playing == true` 时中央按钮必须是暂停图标**。旧实现把"探测 + setUrl"
///    和"缓冲"混成一个 `_loading`，而且在 `await play()` 之后才复位它 ——
///    just_audio 的 `play()` 要到"播完/被暂停"才 resolve，于是音频明明在播，
///    按钮永远在转圈（截图:00:09 / 已缓冲 01:05 + 转圈）。
///    现在 `_connecting` 只覆盖"探测 + setUrl"，播起来就永不再回到连接中；
///    buffering 只在进度条旁写一行小字。
/// 2. **退出页面必须打断 AI 朗读**：`VoiceService` 是全局单例，
///    播放页自己发起的声音要自己停(dispose / 暂停 / 切集)。
///
/// v2.39 加封面：RSS 的 `imageUrl` 可用就直接用；没有就后台调
/// `ListeningCoverService.resolve`（按 `ep.link` 抓 og:image + Hive 缓存/冷却），
/// 拿到后原地换图 —— **不 await、不阻塞播放链路**，抓不到/加载失败仍回落耳机占位。
///
/// v2.40：
/// - **大图**：`ListeningArtworkService` 后台抓原文大图（og:image/JSON-LD/正文图，
///   解 brightspot CDN → S3 直链）并下载到本地缓存；即使 RSS 有图也会后台升级；
///   `Image.file` 优先 → 网络图 → 耳机占位；封面位放大到 200×200；
/// - **录音稿**：`ListeningTranscriptPanel` 放在播放器之后，`_position` 流驱动
///   当前句高亮/自动跟随/点句 seek；无文稿如实说，绝不拿 AI 编造逐字稿；
/// - 页头拆成「听力 · NPR」+「Life Kit」不再截成 `NPR · …`；日期统一格式化。
///
/// 播放器通过 [ListeningAudioPort] 注入:真实环境是全局单例 `AudioService`,
/// 测试注入假播放器才能守住上面这些**行为**(不是"代码里有这个字符串")。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/audio_service.dart';
import '../../../services/external_link.dart';
import '../../../services/listening/listening_ai_transcript.dart';
import '../../../services/listening/listening_artwork.dart';
import '../../../services/listening/listening_audio_port.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_cover.dart';
import '../../../services/listening/listening_display.dart';
import '../../../services/listening/listening_exercise.dart';
import '../../../services/listening/listening_shadowing.dart';
import '../../../services/listening/listening_store.dart';
import '../../../services/listening/listening_transcript.dart';
import '../../../services/material_cover_backfill.dart'
    show usableMaterialCoverUrl;
import '../../../services/voice/voice_service.dart';
import '../../../widgets/rf/rf.dart';
import 'listening_dictation_screen.dart';
import 'listening_exercise_screen.dart';
import 'listening_player_notes.dart';
import 'listening_shadowing_screen.dart';
import 'listening_transcript_panel.dart';

/// 封面位「真实封面」的 key(widget 测试用它断言封面出现了)。
const ValueKey<String> kListeningCoverImageKey =
    ValueKey<String>('listening-cover-image');

/// 封面位「耳机图标占位」的 key(没有可用封面 / 图片加载失败)。
const ValueKey<String> kListeningCoverFallbackKey =
    ValueKey<String>('listening-cover-fallback');

class ListeningPlayerScreen extends StatefulWidget {
  const ListeningPlayerScreen({
    super.key,
    required this.episode,
    required this.sourceLabel,
    this.playlist,
    this.initialIndex = 0,
    this.debugLoadError,
    this.debugAudio,
    this.debugVoice,
    this.debugResolveArtwork,
    this.debugCoverImage,
    this.debugResolveTranscript,
    this.debugAiConfigured,
    this.debugStartAiTranscript,
    this.debugAiCached,
  });

  final ListeningEpisode episode;
  final String sourceLabel;

  /// v2.35:同一个源里的其它集(传了才有「上一集 / 下一集」)。
  final List<ListeningEpisode>? playlist;

  /// 在 [playlist] 里的起始下标(只有传了 [playlist] 才有效)
  final int initialIndex;

  /// **仅 widget 测试用**:直接显示这个失败原因,不碰真实播放器/网络。
  final String? debugLoadError;

  /// **仅 widget 测试用**:注入假播放器(真实环境走 [AudioServicePort])
  final ListeningAudioPort? debugAudio;

  /// **仅 widget 测试用**:注入假语音门面(AI 朗读)
  final VoiceService? debugVoice;

  /// **仅 widget 测试用**:注入大图解析器(真实环境走 [ListeningArtworkService.resolve])
  final ListeningArtworkResolver? debugResolveArtwork;

  /// **仅 widget 测试用**:把封面地址换成可渲染的图片源（渲染测试兜底）
  final ImageProvider Function(String url)? debugCoverImage;

  /// **仅 widget 测试用**:注入录音稿解析器(真实环境走 [ListeningTranscriptService.resolve])
  final ListeningTranscriptResolver? debugResolveTranscript;

  /// **仅 widget 测试用**:覆盖「已配 DeepSeek Key」（AI 转写入口是否出现）
  final bool? debugAiConfigured;

  /// **仅 widget 测试用**:注入 AI 转写启动器（真实走 [ListeningAiTranscriptService.start]）
  final ListeningAiTranscriptStarter? debugStartAiTranscript;

  /// **仅 widget 测试用**:预置 AI 转写缓存
  final ListeningTranscript? debugAiCached;

  @override
  State<ListeningPlayerScreen> createState() => _ListeningPlayerScreenState();
}

class _ListeningPlayerScreenState extends State<ListeningPlayerScreen> {
  late final ListeningAudioPort _audio =
      widget.debugAudio ?? const AudioServicePort();
  late final VoiceService _voice = widget.debugVoice ?? VoiceService.instance;

  StreamSubscription<ListeningPlayback>? _playSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<Duration>? _bufferedSub;

  late final List<ListeningEpisode> _playlist;
  late int _index;

  /// 只覆盖「探测 + setUrl」这一段(首播)。播起来之后永不复位成 true。
  bool _connecting = true;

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

  /// 订阅代次:切集时 +1，旧订阅的事件一律丢弃(防上一集覆盖这一集)
  int _epoch = 0;

  /// 可显示的网络封面地址（已解 CDN 包装；RSS 图 / 原文 og:image / 旧缓存）。
  /// 切集时清空 —— 上一集迟到的结果不能盖到新集。
  String? _coverUrl;

  /// 已下载到本地的大图文件路径（`Image.file` 优先）；没有就回退网络图/耳机。
  String? _artworkFile;

  /// 大图解析代次：每次进页/切集 +1，迟到的结果一律丢弃。
  int _artworkEpoch = 0;

  /// v2.41：当前这一集的大图下载取消令牌（切集/退出 cancel，停掉在途下载）。
  ListeningArtworkCancelToken? _artworkCancel;

  /// AI 朗读正在出声(从开始一直到这里被停/被切集/退出页面)
  bool _aiReading = false;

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
      _connecting = false;
      _error = debugError;
      _errorReason = debugError;
      return;
    }
    _open();
  }

  /// 订阅播放器流。**每次打开/切集都重新订阅** —— 旧实现用 `??=` 复用订阅，
  /// 切集后上一集的回调还在跑，会把这一集的按钮状态覆盖回去。
  void _bindStreams() {
    _cancelStreams();
    final int epoch = ++_epoch;
    bool stale() => !mounted || epoch != _epoch;

    _playSub = _audio.playbackStream.listen((ListeningPlayback p) {
      if (stale()) return;
      setState(() {
        _playing = p.playing;
        _buffering = p.buffering;
      });
      if (p.completed) unawaited(_saveProgress(finished: true));
    });
    _posSub = _audio.positionStream.listen((Duration d) {
      if (stale()) return;
      setState(() => _position = d);
      final int sec = d.inSeconds;
      if ((sec - _lastSavedSec).abs() >= 5) {
        _lastSavedSec = sec;
        unawaited(_saveProgress());
      }
    });
    _durSub = _audio.durationStream.listen((Duration? d) {
      if (stale() || d == null) return;
      setState(() => _duration = d);
    });
    _bufferedSub = _audio.bufferedStream.listen((Duration d) {
      if (stale() || d == _buffered) return;
      setState(() => _buffered = d);
    });
  }

  void _cancelStreams() {
    _playSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _bufferedSub?.cancel();
    _playSub = null;
    _posSub = null;
    _durSub = null;
    _bufferedSub = null;
  }

  @override
  void dispose() {
    // 退出页面后迟到的大图结果直接作废(再加 `mounted` 判断双保险)
    _artworkEpoch++;
    _artworkCancel?.cancel();
    _artworkCancel = null;
    _cancelStreams();
    // 退出页面就暂停(不 dispose 全局播放器:回列表还能接着播同一集)
    if (widget.debugLoadError == null) {
      _pauseQuietly();
      unawaited(_saveProgress());
    }
    // v2.38 用户反馈「退出听力页面 AI 还在读」:页面自己起的声音必须自己停。
    // 这里不能 await(VoiceService 是全局单例，dispose 里再等它会让返回卡顿)
    if (_aiReading) unawaited(_voice.stop());
    _aiReading = false;
    super.dispose();
  }

  void _pauseQuietly() {
    try {
      unawaited(_audio.pause().catchError((Object _) {}));
    } catch (_) {
      // 播放器已经没了(热重启/被别处 dispose)：退出路径不能因为暂停失败而崩
    }
  }

  Future<void> _open() async {
    final String? debugError = widget.debugLoadError;
    if (debugError != null) {
      // 仅测试:永远停在失败态,用来点「重试 / 浏览器」验证回退路径不崩
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = debugError;
          _errorReason = debugError;
        });
      }
      return;
    }
    setState(() {
      _connecting = true;
      _error = null;
      _errorReason = null;
      _buffering = false;
      _buffered = Duration.zero;
    });
    // **先订阅再载入**：just_audio 的 playerStateStream 是广播流、不重放历史事件
    // （官方文档明说）。要是等 setUrl 完再订阅，"已经在播"这个事件就永远收不到 →
    // `_playing` 一直是 false（旧实现在这里把按钮画成了转圈）。
    _bindStreams();
    final ListeningEpisode ep = _episode;
    // v2.39/v2.40:大图单独解析,**不 await** —— 不阻塞探测/载入/播放这条链路;
    // 结果回来后在 [_loadArtwork] 里 setState 原地换图（RSS 图先立即可见）。
    _startArtwork(ep);
    try {
      // 先探测再载入:探测给出人话原因(403/404/不是音频/连不上)
      await _audio.load(ep.audioUrl, force: true);
      // 接着上次的位置(进度里存过 audioUrl 才走到这里)
      final ListeningProgress? p = ListeningStore.progressOf(ep.id);
      if (p != null && !p.finished && p.position > Duration.zero) {
        await _audio.seek(p.position);
      }
      if (!mounted) return;
      // v2.38:探测 + setUrl 完成 = 连接结束，按钮该恢复正常形态。
      // **不能** await play() 之后再复位:它要到"播完/被暂停"才 resolve，
      // 那样音频早就在响了、按钮还在转圈(用户截图那个 bug 的根因)。
      setState(() => _connecting = false);
      unawaited(_startPlayback());
    } catch (e) {
      if (!mounted) return;
      final String message = e is AudioOpenException ? e.message : '$e';
      final String reason = e is AudioOpenException ? e.reason : message;
      setState(() {
        _connecting = false;
        _error = message;
        _errorReason = reason;
      });
    }
  }

  Future<void> _startPlayback() async {
    try {
      // play() 的 Future 到"播完/暂停"才结束，这里只做错误兜底，不拿它当加载态
      await _audio.play();
    } catch (e) {
      if (!mounted) return;
      _showSnack('$e'.replaceFirst('Exception: ', ''));
    }
  }

  /// 解析当前这一集的大图(v2.40):只发起、不 await,结果回来再 setState。
  ///
  /// 进页面立刻可显示：本地缓存文件 / RSS 图（解 CDN 包装）/ v2.39 封面缓存；
  /// 后台再走 [ListeningArtworkService.resolve] 抓原文大图（**RSS 有图也升级**）。
  void _startArtwork(ListeningEpisode ep) {
    final int epoch = ++_artworkEpoch;
    // v2.41：切集/重进先取消上一张在途下载（取消不写失败缓存）
    _artworkCancel?.cancel();
    final ListeningArtworkCancelToken cancel = ListeningArtworkCancelToken();
    _artworkCancel = cancel;
    final ListeningArtwork? cached = ListeningArtworkService.cached(ep.id);
    final String rss = unwrapCoverUrl(ep.imageUrl) ?? '';
    final String? cachedUrl = ListeningArtworkService.cachedUrl(ep.id);
    final String legacy = ListeningCoverService.cachedUrl(ep.id) ?? '';
    _artworkFile = cached?.filePath;
    if (usableMaterialCoverUrl(rss)) {
      _coverUrl = rss;
    } else if (usableMaterialCoverUrl(cachedUrl)) {
      _coverUrl = cachedUrl!.trim();
    } else if (usableMaterialCoverUrl(legacy)) {
      _coverUrl = legacy.trim();
    } else {
      _coverUrl = null;
    }
    unawaited(_loadArtwork(ep, epoch, cancel));
  }

  Future<void> _loadArtwork(
    ListeningEpisode ep,
    int epoch,
    ListeningArtworkCancelToken cancel,
  ) async {
    ListeningArtwork? art;
    try {
      final ListeningArtworkResolver? debug = widget.debugResolveArtwork;
      art = debug != null
          ? await debug(ep)
          : await ListeningArtworkService.resolve(ep, cancel: cancel);
    } catch (_) {
      // 服务本身承诺不抛;这里再兜一层,解析失败绝不能影响播放页
      art = null;
    }
    // 页面已退出 / 已经切到另一集:迟到的结果直接丢,不能盖住新集
    if (!mounted || epoch != _artworkEpoch || art == null) return;
    final String? file = art.filePath?.trim();
    final String? url = art.url?.trim();
    setState(() {
      if (file != null && file.isNotEmpty) _artworkFile = file;
      if (usableMaterialCoverUrl(url)) _coverUrl = url;
    });
  }

  /// 点录音稿某一句 / 拖动进度：先更新 UI 位置再 seek（录音稿当前句即时跟上）。
  Future<void> _seekTo(Duration target) async {
    if (_connecting) return;
    final Duration maxDur = _duration > Duration.zero ? _duration : target;
    final Duration clamped = target < Duration.zero
        ? Duration.zero
        : (target > maxDur ? maxDur : target);
    if (mounted) setState(() => _position = clamped);
    try {
      await _audio.seek(clamped);
    } catch (e) {
      debugPrint('ReadFlow 录音稿跳句失败: $e');
    }
  }

  /// 切到列表里的另一集(切之前先把当前进度落盘 + 停掉 AI 朗读)
  Future<void> _switchTo(int next) async {
    if (next < 0 || next >= _playlist.length || next == _index) return;
    await _stopAiRead();
    if (widget.debugLoadError == null) {
      // 切集不该等写盘:把**当前这一集**的进度 fire-and-forget 落盘，
      // 免得慢盘上"点了下一集要顿一下"（进度丢了不致命）
      unawaited(_persist(_episode, _position));
      _pauseQuietly();
    }
    if (!mounted) return;
    // 切集：取消上一集的大图在途下载（新集的在 _startArtwork 里另建令牌）
    _artworkCancel?.cancel();
    setState(() {
      _index = next;
      _saved = ListeningStore.isSaved(_playlist[next].id);
      _error = null;
      _errorReason = null;
      _position = Duration.zero;
      _duration = Duration.zero;
      _buffered = Duration.zero;
      _playing = false;
      _buffering = false;
      // 切集立刻清掉上一集的封面/本地大图;[_open] 里的 [_startArtwork] 会让
      // 上一集还在路上的抓取结果作废(epoch),不会串到新集上。
      _coverUrl = null;
      _artworkFile = null;
    });
    await _open();
  }

  /// 失败态兜底:把原始音频交给系统浏览器(用户自己判断要不要换源)
  Future<void> _openInBrowser() async {
    final bool ok = await launchExternalUrl(_episode.audioUrl);
    if (!mounted) return;
    if (!ok) {
      _showSnack('没有可用的浏览器:可以复制音频地址到浏览器里打开');
    }
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  /// v2.36 兜底:**不依赖源站**也能听。
  ///
  /// 播客音频常挂在美国的 CDN / 广告中转链上，国内网络经常整条链打不开；
  /// 但只要配了 DeepSeek Key，语音合成是通的 —— 所以把这一集的文字简介交给
  /// AI 朗读，至少"听"这件事能成立。
  ///
  /// v2.38:再点一次 = 停止;和播放器**同一时刻只能有一个出声**;
  /// 退出页面/暂停/切集都会被 [_stopAiRead] 打断。
  Future<void> _aiRead() async {
    if (_aiReading) {
      await _stopAiRead();
      return;
    }
    final String text = _episode.summary.trim();
    if (text.isEmpty) {
      _showSnack('这一集没有文字简介，AI 没法朗读');
      return;
    }
    _pauseQuietly(); // 同一时刻只能有一个出声
    await _audio.pause().catchError((Object _) {});    if (!mounted) return;
    setState(() => _aiReading = true);
    final VoiceResult r = await _voice.speakSentence(text);
    if (!mounted) {
      // 页面已经退出了:立刻打断,别让声音留在后台
      unawaited(_voice.stop());
      return;
    }
    if (!r.ok) {
      setState(() => _aiReading = false);
      _showSnack('朗读失败：${r.note ?? '检查语音设置'}');
      return;
    }
    _showSnack('正在用「${r.engineLabel}」朗读这一集的简介（再点一次停止）');
  }

  /// 停 AI 朗读(幂等:没在读就什么都不做)
  Future<void> _stopAiRead() async {
    if (!_aiReading) return;
    if (mounted) setState(() => _aiReading = false);
    await _voice.stop();
  }

  Future<void> _saveProgress({bool finished = false}) async {
    await _persist(_episode, _position, finished: finished);
  }

  /// 落一集的进度(带 id/位置的显式参数:切集时要存**上一集**)
  Future<void> _persist(
    ListeningEpisode episode,
    Duration position, {
    bool finished = false,
  }) async {
    try {
      await ListeningStore.saveProgress(
        episode: episode,
        position: position,
        finished: finished,
      );
    } catch (_) {
      // 落盘失败(退出页面时写盘/库被关)不该让用户看到崩溃:进度丢了不致命
    }
  }

  Future<void> _togglePlay() async {
    if (_connecting) return;
    try {
      if (_playing) {
        await _stopAiRead(); // 暂停时 AI 朗读也得停
        await _audio.pause();
      } else {
        await _stopAiRead(); // 播放时不能和 AI 朗读一起响
        unawaited(_startPlayback());
      }
    } catch (e) {
      _showSnack('$e'.replaceFirst('Exception: ', ''));
    }
  }

  /// 从录音稿面板去阅读器前：先停 AI 朗读、把当前位置写入听力进度（阅读器顶部
  /// 音频条据此续播），再暂停当前播放，避免两个出声音源打架。
  Future<void> _prepareReaderOpen() async {
    await _stopAiRead();
    if (widget.debugLoadError == null) {
      await _persist(_episode, _position);
      _pauseQuietly();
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
    // v2.40:页头拆成「听力 · NPR」+「Life Kit」，不再把整个 sourceLabel 塞进
    // 28 号标题被截成 `NPR · …`
    final ListeningHeaderParts head =
        listeningHeaderParts(widget.sourceLabel);
    final String publishedLabel =
        listeningPublishedLabel(_episode.published);
    return RfPage(
      title: head.title,
      eyebrow: head.eyebrow,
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
                      if (publishedLabel.isNotEmpty) publishedLabel,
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
                          onChanged: _connecting
                              ? null
                              : (double v) => _seekTo(
                                    Duration(seconds: v.round()),
                                  ),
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
                        // v2.38:缓冲只写在这里，**不影响中央按钮**。
                        if (_buffered > Duration.zero || _buffering)
                          Padding(
                            padding: const EdgeInsets.only(
                                top: 2, left: 8, right: 8),
                            child: Row(
                              children: <Widget>[
                                Icon(Icons.cloud_download_outlined,
                                    size: 12, color: s.inkFaint),
                                const SizedBox(width: 4),
                                Text(
                                  '已缓冲 ${AudioService.formatDuration(_buffered)}',
                                  style: RfType.meta(s)
                                      .copyWith(color: s.inkFaint),
                                ),
                                if (_buffering) ...<Widget>[
                                  const Spacer(),
                                  Text(
                                    '缓冲中…',
                                    style: RfType.meta(s)
                                        .copyWith(color: s.inkFaint),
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
                              onTap: _connecting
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
                              onTap: _connecting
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
                        const SizedBox(height: RfGap.xs),
                        // v2.38:源站整条链打不开时的可靠出口，正常播放时也能用
                        RfPillButton(
                          label: _aiReading ? '停止 AI 朗读' : '让 AI 朗读',
                          selected: _aiReading,
                          icon: _aiReading
                              ? Icons.stop_circle_outlined
                              : Icons.record_voice_over_outlined,
                          onTap: _aiRead,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: RfGap.md),
                  if (_connecting)
                    const RfNotice(
                      text: '正在连接音频…音频要连几跳跳转链,慢网会等几秒。',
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
                    if (ReferenceSentences.from(_episode.summary).isNotEmpty)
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
                  // v2.40:录音稿放在播放器之后、笔记之前；位置流驱动当前句高亮、
                  // 自动跟随、点句 seek；key 按集重建，切集不串旧文稿。
                  ListeningTranscriptPanel(
                    key: ValueKey<String>('transcript_${_episode.id}'),
                    episode: _episode,
                    position: _position,
                    duration: _duration,
                    onSeek: _seekTo,
                    sourceLabel: widget.sourceLabel,
                    onBeforeRead: _prepareReaderOpen,
                    debugResolveTranscript: widget.debugResolveTranscript,
                    debugAiConfigured: widget.debugAiConfigured,
                    debugStartAiTranscript: widget.debugStartAiTranscript,
                    debugAiCached: widget.debugAiCached,
                  ),
                  // v2.38:先中文导读、再英文原文(可展开)、再看学习全文(流式)
                  ListeningPlayerNotes(
                    key: ValueKey<String>('notes_${_episode.id}'),
                    episode: _episode,
                  ),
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
          Text('这一集现在打不开',
              textAlign: TextAlign.center, style: RfType.cardTitle(s)),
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
            label: _aiReading ? '停止 AI 朗读' : '让 AI 朗读这一集（不用源站）',
            icon: Icons.record_voice_over_outlined,
            expand: true,
            onPressed: _aiRead,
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

  /// 中央按钮:**连接中**才转圈;其余只看 `_playing`(播着必须是暂停图标)。
  Widget _playButton(V4Skin s) => RfTapScale(
        onTap: _connecting ? null : _togglePlay,
        child: Container(
          width: 64,
          height: 64,
          decoration: RfGlass.accentDecoration(s, radius: 32),
          alignment: Alignment.center,
          child: _connecting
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

  /// 封面/大图位(v2.40：200×200 / r24)。
  ///
  /// 优先级：本地大图文件 `Image.file` → 网络图（RSS/原文图，已解 CDN 包装）
  /// → 耳机占位；文件/网络加载失败都回落占位，不留白块。`debugCoverImage`
  /// 仅给渲染测试替换图片源。
  Widget _cover(V4Skin s) {
    final Widget fallback = Container(
      key: kListeningCoverFallbackKey,
      decoration: BoxDecoration(
        gradient: RfGlass.tileGradient(s, 1),
        borderRadius: BorderRadius.circular(24),
      ),
      alignment: Alignment.center,
      child: Icon(Icons.headphones_rounded, size: 56, color: s.ink),
    );
    final String filePath = (_artworkFile ?? '').trim();
    final String url = (_coverUrl ?? '').trim();
    final Widget content;
    if (widget.debugCoverImage != null) {
      // 仅渲染测试:固定一张本地图源（v239 预览图用；v240 渲染走真实 Image.file）
      final String seed =
          usableMaterialCoverUrl(url) ? url : (filePath.isEmpty ? 'cover' : filePath);
      content = Image(
        key: kListeningCoverImageKey,
        image: widget.debugCoverImage!(seed),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (filePath.isNotEmpty) {
      content = Image.file(
        File(filePath),
        key: kListeningCoverImageKey,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _coverNetworkOrFallback(url, fallback),
      );
    } else if (usableMaterialCoverUrl(url)) {
      content = _coverNetworkOrFallback(url, fallback, withKey: true);
    } else {
      content = fallback;
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: SizedBox(
        width: 200,
        height: 200,
        child: content,
      ),
    );
  }

  /// 网络图回退（带 `errorBuilder` 回落耳机占位；加载中先显示占位，不转圈）。
  Widget _coverNetworkOrFallback(
    String url,
    Widget fallback, {
    bool withKey = false,
  }) {
    if (!usableMaterialCoverUrl(url)) return fallback;
    return Image.network(
      url,
      key: withKey ? kListeningCoverImageKey : null,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
      loadingBuilder: (BuildContext c, Widget w, ImageChunkEvent? p) =>
          p == null ? w : fallback,
    );
  }

  Future<void> _toggleSaved() async {
    final bool now = await ListeningStore.toggleSaved(_episode);
    if (mounted) setState(() => _saved = now);
  }

  void _openDictation() {
    _pauseQuietly();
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
    _pauseQuietly();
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
    _pauseQuietly();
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
