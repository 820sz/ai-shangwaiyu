import 'dart:math';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';
import '../../config/constants.dart';
import '../../config/design_tokens.dart';
import '../../config/theme.dart';
import '../../config/v4_theme.dart';
import '../../models/vocabulary.dart';
import '../../providers/vocab_provider.dart';
import '../../services/database.dart';
import '../../services/error_evidence.dart';
import '../../services/fsrs.dart';
import '../../services/learner_model_store.dart';
import '../../services/output_bank.dart' show WordBankEntry;
import '../../services/review_queue.dart';
import '../../services/tts_service.dart';
import '../../services/tutor_engine.dart' show TutorEngine;
import '../../utils/review_deck.dart';
import '../../widgets/app_ui.dart';
import '../../widgets/graphics/graphics.dart';
import '../../widgets/v4/v4_kit.dart';
import '../output/word_bank_drill_screen.dart';

/// 复习题型(v2.1 扩展):
/// - [recognize] 认词:看词回想释义(原来的卡片方式)
/// - [spell] 拼写:看中文释义拼出英文 —— 检验"能产出"而不只是"能认得"
/// - [dictate] 听写:听发音写单词 —— 音频输入先落到单词层(v2.2 再扩展到句子)
enum ReviewCardMode {
  recognize('认词'),
  spell('拼写'),
  dictate('听写');

  final String label;
  const ReviewCardMode(this.label);
}

/// 复习模式(v1.5.0 初版 / v1.7.0 重做 / **v2.1 接入 FSRS**)。
///
/// v2.1 的变化(这是间隔重复真正开始工作的版本):
/// - **默认进入「今日复习」**:队列由 [ReviewQueue] 从 `word_review` 的 FSRS 状态
///   算出 —— 到期的词按"过期最久 + 记忆最脆弱"排前,再按"复习优先"的配额补新词;
/// - **四档评分**(不认识 / 模糊 / 认识 / 太简单)替代原来的三档标记:
///   每次评分都会更新稳定度、难度与下次到期时间(FSRS-4.5);
/// - 顶部显示预计用时与**未来 7 天负荷**(防止某天突然堆几百个);
/// - 原来的「自由复习」(按掌握度/日期筛选整库浏览)保留,作为补充入口。
///
/// v1.7.0 修复用户实测 5 个问题:
/// 1. 标记后不再直接跳过——自动翻面显示释义,看完点「下一张」
/// 2. 支持左右滑动 + ⬅➡ 按钮前后翻卡(可回看上一张)
/// 3. 顶部筛选/进度对比度提高(深色文字 + 主题色进度条)
/// 4. 分类增加日期筛选(今天/近3天/近一周/近一月),卡片显示保存时间
/// 5. 复习进度持久化(Hive):退出再进可「继续上次」
class ReviewScreen extends StatefulWidget {
  /// v2.31(用户 12/10 第 4 条):从词汇本某本书/某一页直接进复习时,
  /// 只练这一组词;`scopeTitle` 显示在页头("《Character》p0-3")。
  /// 为空 = 原有入口(今日复习 / 自由复习),行为完全不变。
  final List<int>? initialIds;
  final String? scopeTitle;

  /// 仅测试/渲染注入:绕开 Provider 与 DB。
  /// 原因:`testWidgets` 是 fake-async,provider 在 build 期懒创建时
  /// `loadVocabularies` 的 notify 会触发框架断言("notify during build");
  /// 生产环境这两个参数永远是 null。
  final List<Vocabulary>? previewVocab;
  final List<Vocabulary>? previewRecentHard;

  const ReviewScreen({
    super.key,
    this.initialIds,
    this.scopeTitle,
    this.previewVocab,
    this.previewRecentHard,
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  static const _progressKey = 'review_progress';

  /// v2.31:词汇本传进来的"只练这一组"范围(null = 不限制)
  List<int>? _scopeIds;

  /// 掌握度筛选:-1=全部
  int _filterLevel = -1;

  /// 日期筛选天数:0=全部
  int _filterDays = 0;

  List<Vocabulary> _deck = [];
  int _index = 0;
  bool _flipped = false;
  bool _loading = true;
  String? _error;

  int _countMastered = 0;
  int _countLearning = 0;
  int _countNew = 0;
  bool _finished = false;

  /// 本轮每张卡的标记结果(word id → mastery),回看上一张时高亮
  final Map<int, int> _marks = {};

  /// 可续的进度(用于顶部提示条)
  ReviewProgress? _resumable;

  // ─── v2.1:FSRS 今日队列 ───

  /// true = 今日复习(FSRS 四档评分);false = 自由复习(原筛选浏览模式)
  bool _fsrsMode = true;
  bool _queueLoading = false;
  ReviewQueuePlan? _plan;

  /// 本次会话的卡片序列(到期 + 配额内新词)
  List<ReviewQueueItem> _queue = [];
  int _qIndex = 0;
  bool _qFlipped = false;

  /// 本次会话的评分统计(评分值 → 次数)
  final Map<int, int> _ratingCounts = {};

  /// v2.31(用户 12/10 第 2 条):本轮选了「模糊 / 不认识」的词 ——
  /// 完成后可以"只练这些",这是"事后强化入口"的第一层(会话内,0 迁移)。
  final Map<int, Vocabulary> _hardThisRound = <int, Vocabulary>{};
  final Map<int, Vocabulary> _weakThisRound = <int, Vocabulary>{};

  /// 最近一次评分是「模糊」的词(来自 `word_review.last_rating == 2`)。
  /// 第二层(跨会话):不建 review_logs 表也能把"上次模糊"找回来重练;
  /// 真历史(每次评分一行)排 v2.32 迁移。
  List<Vocabulary> _recentHard = const [];

  /// 复习题型(v2.1 扩展):认词 / 拼写 / 听写
  ReviewCardMode _cardMode = ReviewCardMode.recognize;

  /// 拼写/听写模式的输入框与提交结果(null = 未提交)
  final _spellCtrl = TextEditingController();
  String? _spellAnswer;

  @override
  void initState() {
    super.initState();
    _scopeIds = widget.initialIds;
    // 带范围进来 = 自由复习模式(不排 FSRS 队列,只刷这一组)
    if (_scopeIds != null) _fsrsMode = false;
    if (widget.previewVocab != null) {
      // 测试/渲染注入:不读 Provider/DB,直接把卡组建出来
      _loading = false;
      _recentHard = widget.previewRecentHard ?? const <Vocabulary>[];
      _buildDeck();
      return;
    }
    _load();
    if (_scopeIds == null) _loadQueue();
  }

  @override
  void dispose() {
    _spellCtrl.dispose();
    super.dispose();
  }

  // ─── v2.1:队列加载与评分 ───

  /// 组装今日队列:生词本 + word_review 卡片 + 每日时间预算
  Future<void> _loadQueue() async {
    setState(() {
      _queueLoading = true;
      _error = null;
    });
    try {
      final vocab = context.read<VocabProvider>().vocabularies;
      final rows = await DatabaseService.getWordReviews();
      final now = DateTime.now();
      final cards = ReviewQueue.cardsFromRows(rows, now: now);
      final model = LearnerModelStore.load();
      final plan = ReviewQueue.build(
        vocab: vocab,
        cards: cards,
        now: now,
        dailyMinutes:
            model.dailyMinutes?.value ?? TutorEngine.defaultDailyMinutes,
        // 配额来自「学习偏好」页(v2.1):默认 20,复习吃满预算时自动降到 0
        maxNewWords: model.maxNewWords?.value ?? 20,
      );
      // v2.31:「最近一次评为模糊」的词(0 迁移;真历史等 v2.32 review_logs)。
      final Set<int> hardIds = <int>{};
      for (final Map<String, Object?> row in rows) {
        final int? vid = (row['vocab_id'] as num?)?.toInt();
        final int? last = (row['last_rating'] as num?)?.toInt();
        if (vid != null && last == FsrsRating.hard.value) hardIds.add(vid);
      }
      final List<Vocabulary> recentHard = <Vocabulary>[
        for (final Vocabulary v in vocab)
          if (v.id != null && hardIds.contains(v.id)) v,
      ];
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _queue = [...plan.dueWords, ...plan.newWords];
        _qIndex = 0;
        _qFlipped = false;
        _queueLoading = false;
        _recentHard = recentHard;
        // 新一批 = 新会话:本轮评分与"再练"清单一起清空
        _ratingCounts.clear();
        _hardThisRound.clear();
        _weakThisRound.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _queueLoading = false;
        _error = '读取复习队列失败:$e';
      });
    }
  }

  /// 拼写/听写模式:提交后对比答案(忽略大小写与首尾空白)
  void _checkSpelling() {
    final typed = _spellCtrl.text.trim();
    setState(() {
      _spellAnswer = typed;
      _qFlipped = true; // 提交即翻面:显示正确拼写与释义
    });
  }

  /// 拼写是否正确(提交前为 null)
  bool? get _spellCorrect {
    if (_spellAnswer == null) return null;
    final item = _queue[_qIndex];
    // 判分逻辑在 ReviewGrading(纯函数,可单测):忽略大小写/空白/连字符
    return ReviewGrading.isCorrect(_spellAnswer!, item.vocab.word);
  }

  /// 评分:更新 FSRS 卡片(稳定度/难度/到期)+ 同步旧 mastery 档位
  Future<void> _rate(FsrsRating rating) async {
    if (_qIndex >= _queue.length) return;
    final item = _queue[_qIndex];
    final id = item.vocab.id;
    final now = DateTime.now();
    final next = ReviewQueue.applyRating(item.card, rating, now: now);

    setState(() {
      _ratingCounts[rating.value] = (_ratingCounts[rating.value] ?? 0) + 1;
      // v2.31:记下本轮"模糊 / 不认识"的词(id 为空的老数据跳过)
      if (id != null) {
        if (rating == FsrsRating.hard) _hardThisRound[id] = item.vocab;
        if (rating == FsrsRating.again) _weakThisRound[id] = item.vocab;
      }
      // 本地也更新卡片,便于同一会话里回看/重复评分
      _queue[_qIndex] = ReviewQueueItem(
        vocab: item.vocab,
        card: next,
        isNew: false,
      );
      _qFlipped = false;
      // 清掉拼写/听写的作答状态,否则下一张卡会带着上一张的答案
      _spellAnswer = null;
      _spellCtrl.clear();
      _qIndex++;
    });

    if (id == null) return;
    // 提前取好 Provider 与 Messenger:await 之后再用 context 会被 analyzer 判为
    // "跨异步间隙使用 BuildContext"(而且页面被 pop 时确实会炸)
    final vocabProvider = context.read<VocabProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await DatabaseService.upsertWordReview(
        id,
        stability: next.stability,
        difficulty: next.difficulty,
        dueAt: next.due,
        lastReviewAt: now,
        lastRating: rating.value,
        lapse: rating == FsrsRating.again,
      );
      // 旧的三档 mastery 仍被统计页/词库页使用,保持一致(避免两套数据打架)
      final mastery = ReviewQueue.isLongTermKnown(next)
          ? 2
          : (rating == FsrsRating.again ? 0 : 1);
      await vocabProvider.updateMastery(id, mastery);
      // "不认识"记进错误档案:复习漏掉的词就是最真实的薄弱点
      if (rating == FsrsRating.again) {
        await DatabaseService.bumpErrorTag(
          source: 'review',
          tag: '词汇',
          // v2.37：不再只塞一个词——带上"能跳回那个词"的引用，
          // 错误档案详情里才有「去复习这个词」可点（以前点进去什么都干不了）。
          evidence: ErrorEvidence(
            kind: 'word',
            id: item.vocab.word,
            text: item.vocab.word,
          ).encode(),
        );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('复习结果保存失败:$e')),
      );
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // 提前取 Provider:await 之后再用 context 会被判为跨异步间隙使用
      final provider = context.read<VocabProvider>();
      await provider.loadVocabularies();
      final all = provider.vocabularies;
      // 读上次进度:卡组与当前词库一致 + 已翻过页,才提示续看
      final saved = _readProgress();
      if (saved != null && !saved.isEmpty) {
        final candidate = filterReviewItems(
          all,
          level: saved.filterLevel,
          days: saved.filterDays,
        );
        final sameFilter =
            saved.filterLevel == _filterLevel && saved.filterDays == _filterDays;
        if (sameFilter && saved.matchesDeck(candidate) && saved.index > 0) {
          _resumable = saved;
        }
      }
      _buildDeck(keepResumable: true, save: _resumable == null);
    } catch (e) {
      _error = '加载生词失败：$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  ReviewProgress? _readProgress() {
    try {
      final raw = Hive.box(AppConstants.hiveBoxSettings).get(_progressKey);
      if (raw is Map) {
        return ReviewProgress.fromJson(Map<String, dynamic>.from(raw));
      }
    } catch (_) {}
    return null;
  }

  void _saveProgress() {
    if (_deck.isEmpty) return;
    try {
      final progress = ReviewProgress(
        deckIds: _deck.map((v) => v.id ?? -1).where((i) => i >= 0).toList(),
        index: _index,
        countMastered: _countMastered,
        countLearning: _countLearning,
        countNew: _countNew,
        filterLevel: _filterLevel,
        filterDays: _filterDays,
        flipped: _flipped,
        updatedAt: DateTime.now(),
        // v1.9.0(P1-5):已标记表与断点词 id 一起存 —— 续看后
        // 卡片标记不丢、也不会重复计数
        marks: Map<int, int>.from(_marks),
        lastId: _deck.isEmpty
            ? null
            : (_index < _deck.length ? _deck[_index].id : _deck.last.id),
      );
      Hive.box(
        AppConstants.hiveBoxSettings,
      ).put(_progressKey, progress.toJson());
    } catch (_) {
      // 进度保存失败不影响复习
    }
  }

  void _clearProgress() {
    try {
      Hive.box(AppConstants.hiveBoxSettings).delete(_progressKey);
    } catch (_) {}
  }

  /// 构建卡组;[resume] true 时尝试续上次进度(否则重新打乱)。
  /// [save] false 时不写进度——首次进页若已有可续进度,必须先让用户
  /// 选择「继续/重新开始」,不能先用新打的乱序覆盖掉旧进度。
  void _buildDeck({
    bool resume = false,
    bool keepResumable = false,
    bool save = true,
  }) {
    final all = widget.previewVocab ?? context.read<VocabProvider>().vocabularies;
    var items = filterReviewItems(
      all,
      level: _filterLevel,
      days: _filterDays,
    );
    // v2.31:词汇本"这一本书/这一页"的复习范围。
    // preview 注入的假词没有 id(不落库),范围由注入列表本身表达,跳过 id 过滤。
    final List<int>? scope = widget.previewVocab != null ? null : _scopeIds;
    if (scope != null) {
      items = items
          .where((Vocabulary v) => v.id != null && scope.contains(v.id))
          .toList(growable: false);
    }
    items = List<Vocabulary>.of(items);
    List<Vocabulary> deck;
    int index = 0;
    int mastered = 0, learning = 0, fresh = 0;
    bool flipped = false;
    Map<int, int> restoredMarks = {};

    final saved = resume ? _readProgress() : null;
    if (saved != null && !saved.isEmpty && saved.matchesDeck(items)) {
      final restored = restoreDeck(items, saved);
      deck = restored.deck;
      index = restored.index;
      mastered = saved.countMastered;
      learning = saved.countLearning;
      fresh = saved.countNew;
      flipped = saved.flipped;
      restoredMarks = Map<int, int>.from(saved.marks); // v1.9.0(P1-5)
    } else {
      items.shuffle(Random());
      deck = items;
    }

    if (!mounted) return;
    setState(() {
      _deck = deck;
      _index = index;
      _countMastered = mastered;
      _countLearning = learning;
      _countNew = fresh;
      _flipped = flipped;
      _finished = false;
      _marks
        ..clear()
        ..addAll(restoredMarks);
      if (!keepResumable) _resumable = null;
    });
    if (save && widget.previewVocab == null) _saveProgress();
  }

  /// 标记掌握度(v1.8.0 按用户反馈重做):
  /// - 「认识」:记完**直接进下一张**(不需要再翻面看释义)
  /// - 「不认识 / 模糊」:翻面显示释义,看完点「下一张」
  /// - 同一张卡重复点同一档位不再计次(修复"一个词反复点认识刷进度"的 bug);
  ///   回看时改标记会先撤销旧档位计数再计新档位 —— 统计始终等于已标记卡片数
  ///
  /// v2.8(用户第 4(1) 条):**重复点「认识」也必须翻到下一张**。
  /// 旧实现在 `previous == level` 时直接 return —— 用户从下一张退回来看完再点
  /// 「认识」,卡片就"卡住"不动了(他的原话:"点击认识,词汇板块不会继续跳转")。
  /// "不重复计数"与"该往下走"是两件事,不能混在一个 return 里。
  Future<void> _mark(int level) async {
    if (_deck.isEmpty || _index >= _deck.length) return;
    final v = _deck[_index];
    final id = v.id;
    if (id == null) return;
    final previous = _marks[id];
    if (previous == level) {
      if (level == 2) _next(); // 认识:照样往下走
      return; // 计数不动(避免刷进度)
    }
    try {
      await context.read<VocabProvider>().updateMastery(id, level);
    } catch (_) {
      // 记录失败不阻断复习
    }
    if (!mounted) return;
    _marks[id] = level;
    setState(() {
      if (previous != null) _applyCount(previous, -1);
      _applyCount(level, 1);
      _flipped = level != 2; // 认识不翻面;不认识/模糊先看释义
    });
    _saveProgress();
    if (level == 2) _next();
  }

  /// 统计加减(带回夹:计数不会变成负数)
  void _applyCount(int level, int delta) {
    switch (level) {
      case 2:
        _countMastered = (_countMastered + delta).clamp(0, 1 << 30);
      case 1:
        _countLearning = (_countLearning + delta).clamp(0, 1 << 30);
      default:
        _countNew = (_countNew + delta).clamp(0, 1 << 30);
    }
  }

  void _next() {
    if (_index + 1 >= _deck.length) {
      setState(() => _finished = true);
      _clearProgress();
      return;
    }
    setState(() {
      _index++;
      _flipped = false;
    });
    _saveProgress();
  }

  void _prev() {
    if (_index == 0) return;
    setState(() {
      _index--;
      _flipped = false;
    });
    _saveProgress();
  }

  Future<void> _speak(Vocabulary v) async {
    // v2.0:按设置的音色朗读(英/美/跟随系统)
    final ok = await TtsService.instance.speakPreferred(v.displayWordText);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('设备未找到可用语音引擎，暂时无法朗读'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skin = V4Skin.of(context);
    return Scaffold(
      backgroundColor: skin.pageBg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            // v4(2026-11-03):复习页换成内页果冻头;"打乱/重算"收成玻璃圆键。
            V4DetailHeader(
              domain: GraphicDomain.exam,
              title: _fsrsMode
                  ? '今日复习'
                  : (widget.scopeTitle ?? '自由复习'),
              subtitle: _fsrsMode
                  ? '按记忆强度排的到期队列,先过该忘的'
                  : (_scopeIds != null
                      ? '只复习这一组 · ${_deck.length} 个词'
                      : '按书籍/类型自由刷词,不计入记忆曲线'),
              actions: <Widget>[
                if (!_fsrsMode && _deck.isNotEmpty && !_finished)
                  V4IconAction(
                    icon: Icons.shuffle,
                    tooltip: '打乱重来',
                    onTap: () {
                      _clearProgress();
                      _buildDeck();
                    },
                  ),
                if (_fsrsMode)
                  V4IconAction(
                    icon: Icons.refresh,
                    tooltip: '重新计算队列',
                    onTap: _loadQueue,
                  ),
              ],
            ),
            Expanded(
              child: Column(
                children: <Widget>[
                  _buildModeBar(theme),
                  Expanded(
                    child: _fsrsMode
                        ? _buildQueueBody(theme)
                        : _buildFreeBody(theme),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 模式切换(v2.1):今日复习(FSRS)/ 自由复习(原筛选浏览)
  Widget _buildModeBar(ThemeData theme) {
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // v2.31:带范围进来(词汇本某本书/某一页)时不显示模式切换,
          // 改成一条"范围 + 退出范围",避免用户以为这是全库复习。
          if (_scopeIds != null)
            Row(
              children: <Widget>[
                const Icon(Icons.filter_alt_outlined, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    // 页头已经显示 scopeTitle,这里只写"范围"两个字,避免重复
                    '只复习这一组',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _scopeIds = null;
                      _fsrsMode = true;
                    });
                    _loadQueue();
                  },
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    // 用主题字样式(带 fontFamily/fallback),不要裸 TextStyle ——
                    // 测试环境里裸样式会落到 Ahem,渲染成方块
                    textStyle: theme.textTheme.labelSmall?.copyWith(fontSize: 12),
                  ),
                  child: const Text('退出范围'),
                ),
              ],
            )
          else
            Row(
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('今日复习')),
                    ButtonSegment(value: false, label: Text('自由复习')),
                  ],
                  selected: {_fsrsMode},
                  onSelectionChanged: (s) {
                    setState(() => _fsrsMode = s.first);
                    if (s.first) _loadQueue();
                  },
                  showSelectedIcon: false,
                ),
                const Spacer(),
                if (_fsrsMode && _plan != null)
                  Text(
                    '预计 ${_plan!.estimatedMinutes} 分钟',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
              ],
            ),
          // v2.31(用户 12/10 第 2 条):"模糊/记不清"事后想单独强化 ——
          // 跨会话入口:最近一次评为模糊的词(0 迁移,只认最后一次)。
          if (_recentHard.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _openDrill(_recentHard, '最近模糊的词'),
                icon: const Icon(Icons.bolt, size: 16),
                label: Text('最近模糊 ${_recentHard.length} 词 · 去强化'),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: theme.textTheme.labelSmall?.copyWith(fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── 今日复习(FSRS) ──

  Widget _buildQueueBody(ThemeData theme) {
    if (_queueLoading) {
      return const AppLoading(label: '正在算今天的复习队列…');
    }
    final plan = _plan;
    if (plan == null) {
      return AppEmpty(
        icon: Icons.error_outline,
        title: '队列还没算出来',
        hint: '复习队列是按记忆强度本地算的,重试一次通常就好',
        action: FilledButton(onPressed: _loadQueue, child: const Text('重试')),
      );
    }
    if (_queue.isEmpty) return _buildQueueEmpty(theme, plan);
    if (_qIndex >= _queue.length) return _buildQueueSummary(theme, plan);
    return _buildQueueCard(theme, plan);
  }

  Widget _buildQueueEmpty(ThemeData theme, ReviewQueuePlan plan) {
    final forecast = plan.forecast.map((e) => '$e').join(' / ');
    return AppEmpty(
      icon: Icons.task_alt,
      title: '今天没有到期的词',
      hint: plan.buckets.total > 0
          ? '后面还有 ${plan.buckets.total} 个在排队(未来 7 天:$forecast)'
          : '复习队列是空的 —— 去材料里收几个新词,或做一次自由复习',
      action: OutlinedButton(
        onPressed: () => setState(() => _fsrsMode = false),
        child: const Text('去自由复习'),
      ),
    );
  }

  Widget _buildQueueCard(ThemeData theme, ReviewQueuePlan plan) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final skin = V4Skin.of(context);
    final item = _queue[_qIndex];
    final v = item.vocab;
    final total = _queue.length;
    final progress = _qIndex / total;
    final isTyping =
        _cardMode == ReviewCardMode.spell || _cardMode == ReviewCardMode.dictate;
    return Column(
      children: [
        // ── 进度:压成一行(序号 + 细条 + 剩余时间)──
        // v2.31(用户 12/10 第 1 条"又烂又满"):旧版 = 大字序号 + 8px 粗条 +
        // 题型 chips 一整行,三块吃掉卡片约 1/5 高度;现在只留这一行。
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.md, Gap.xs, Gap.md, 0),
          child: Row(
            children: [
              Text(
                '${_qIndex + 1}/$total',
                style: AppFont.metaStyle.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: Gap.xs),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 3,
                    backgroundColor: skin.surfaceAlt,
                    color: skin.accent,
                  ),
                ),
              ),
              const SizedBox(width: Gap.xs),
              Text(
                '约 ${_remainingMinutes(plan)} 分钟',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.md, Gap.xs, Gap.md, Gap.xs),
            child: Container(
              decoration: BoxDecoration(
                color: skin.surface,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: skin.hairline),
                boxShadow: skin.shadow,
              ),
              child: Column(
                children: [
                  // 题型切换收进卡内(v2.31):三个小图标,不再占一整行文字 chip
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Gap.sm, 6, Gap.sm, 0),
                    child: Row(
                      children: [
                        for (final ReviewCardMode m in ReviewCardMode.values)
                          _modeIcon(theme, m),
                        const Spacer(),
                        if (item.isNew)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: Gap.xs, vertical: 2),
                            decoration: BoxDecoration(
                              color: skin.accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text('新词',
                                style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: skin.accent)),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SizedBox(
                      width: double.infinity,
                      // 卡片:内容在卡内垂直居中,内容超高时照旧可滚
                      child: LayoutBuilder(
                        builder: (ctx, box) => SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(
                              Gap.md, Gap.xs, Gap.md, Gap.md),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: (box.maxHeight - Gap.md * 2)
                                  .clamp(0.0, double.infinity),
                            ),
                            child: Center(
                              child: isTyping
                                  ? _buildTypingCard(theme, v)
                                  : GestureDetector(
                                      onTap: () => setState(
                                          () => _qFlipped = !_qFlipped),
                                      child: _qFlipped
                                          ? _cardBack(theme, v, null)
                                          : _cardFront(theme, v),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // ── 底部操作区:按题型给不同动作 ──
        if (isTyping && _spellAnswer == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, Gap.md),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed:
                    _spellCtrl.text.trim().isEmpty ? null : _checkSpelling,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: Gap.md),
                ),
                child: const Text('检查', style: TextStyle(fontSize: 16)),
              ),
            ),
          )
        else if (!isTyping && !_qFlipped)
          // v2.31:未翻面只留「显示答案」一个动作(旧版上面还有一行
          // "先自己回忆,再看答案"—— 按钮本身已经把这件事说完了)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, Gap.md),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => setState(() => _qFlipped = true),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: Gap.md),
                ),
                child: const Text('显示答案', style: TextStyle(fontSize: 16)),
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, Gap.md),
            child: Column(
              children: [
                // 拼写模式才保留一行对错反馈(普通认词不需要"难度?"提示)
                if (isTyping) ...[
                  Text(
                    _spellCorrect == true ? '拼对了' : '拼错了 —— 建议选「不认识」',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _spellCorrect == true
                          ? AppTheme.successColor(context)
                          : AppTheme.dangerColor(context),
                    ),
                  ),
                  const SizedBox(height: Gap.xxs),
                ],
                Row(
                  children: [
                    Expanded(
                      child: _ratingButton(
                        label: '不认识',
                        color: AppTheme.dangerColor(context),
                        rating: FsrsRating.again,
                        emphasized: _spellCorrect == false,
                      ),
                    ),
                    const SizedBox(width: Gap.xxs + 2),
                    Expanded(
                      child: _ratingButton(
                        label: '模糊',
                        color: AppTheme.warningColor(context),
                        rating: FsrsRating.hard,
                      ),
                    ),
                    const SizedBox(width: Gap.xxs + 2),
                    Expanded(
                      child: _ratingButton(
                        label: '认识',
                        color: theme.colorScheme.primary,
                        rating: FsrsRating.good,
                        emphasized: _spellCorrect == true,
                      ),
                    ),
                    const SizedBox(width: Gap.xxs + 2),
                    Expanded(
                      child: _ratingButton(
                        label: '太简单',
                        color: AppTheme.successColor(context),
                        rating: FsrsRating.easy,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// 卡内题型切换的小图标(v2.31 去 chrome:原来是一整行文字 chip)
  Widget _modeIcon(ThemeData theme, ReviewCardMode mode) {
    final bool selected = _cardMode == mode;
    final Color c = selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    final IconData icon = switch (mode) {
      ReviewCardMode.recognize => Icons.style_outlined,
      ReviewCardMode.spell => Icons.keyboard_outlined,
      ReviewCardMode.dictate => Icons.headphones_outlined,
    };
    return Tooltip(
      message: '题型:${mode.label}',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => setState(() {
          _cardMode = mode;
          _spellCtrl.clear();
          _spellAnswer = null;
          _qFlipped = false;
        }),
        child: Container(
          width: 30,
          height: 30,
          margin: const EdgeInsets.only(right: 2),
          decoration: BoxDecoration(
            color: selected
                ? theme.colorScheme.primary.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Icon(icon, size: 17, color: c),
        ),
      ),
    );
  }

  /// 剩余预计分钟(按队列比例折算,至少 1 分钟)
  int _remainingMinutes(ReviewQueuePlan plan) {
    final total = _queue.length;
    if (total == 0) return 0;
    final left = total - _qIndex;
    final m = (plan.estimatedMinutes * left / total).ceil();
    return m < 1 ? 1 : m;
  }

  /// 拼写/听写模式的卡面:给提示 + 输入框(听写自动朗读一次)
  Widget _buildTypingCard(ThemeData theme, Vocabulary v) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final isDictate = _cardMode == ReviewCardMode.dictate;
    if (isDictate) {
      // 听写进入时念一遍(用户可点喇叭重听)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) TtsService.instance.speakPreferred(v.displayWordText);
      });
    }
    if (_spellAnswer != null) {
      // 已提交 → 直接展示答案卡(正确/错误对比)
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_spellCorrect == true ? Icons.check_circle : Icons.cancel,
                  color: _spellCorrect == true
                      ? AppTheme.successColor(context)
                      : AppTheme.dangerColor(context)),
              const SizedBox(width: Gap.xxs + 2),
              Text(
                _spellCorrect == true ? '拼写正确' : '拼写错误',
                style: theme.textTheme.titleSmall,
              ),
            ],
          ),
          const SizedBox(height: Gap.sm),
          Text('你的答案:${_spellAnswer!.isEmpty ? '(空)' : _spellAnswer}',
              style: theme.textTheme.bodyMedium),
          const SizedBox(height: Gap.xxs),
          Text(v.word,
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: Gap.sm),
          _cardBack(theme, v, null),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isDictate) ...[
          Text('听发音,写出这个单词', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 12),
          Center(
            child: IconButton.filledTonal(
              tooltip: '再听一遍',
              onPressed: () => TtsService.instance.speakPreferred(v.displayWordText),
              icon: const Icon(Icons.volume_up),
              iconSize: 32,
            ),
          ),
        ] else ...[
          Text('看中文,拼出英文单词',
              style: theme.textTheme.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 12),
          Text(
            (v.translation ?? '').trim().isEmpty
                ? '(这个词没有中文释义,可以直接跳过)'
                : v.translation!,
            style: theme.textTheme.titleLarge,
          ),
        ],
        const SizedBox(height: 20),
        TextField(
          controller: _spellCtrl,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            hintText: '输入英文',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            if (_spellCtrl.text.trim().isNotEmpty) _checkSpelling();
          },
        ),
      ],
    );
  }

  /// 评分按钮(v2.5,U3:大按钮)。
  ///
  /// 复习时是单手盲点,按钮要够大够分明;颜色用**随明暗切换的语义色**
  /// (以前写死 Colors.red/orange/blue/green,深色下对比度不对)。
  Widget _ratingButton({
    required String label,
    required Color color,
    required FsrsRating rating,
    bool emphasized = false,
  }) {
    return FilledButton.tonal(
      onPressed: () => _rate(rating),
      style: FilledButton.styleFrom(
        foregroundColor: color,
        backgroundColor: color.withAlpha(emphasized ? 30 : 16),
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(vertical: Gap.sm, horizontal: Gap.xxs),
        shape: RoundedRectangleBorder(borderRadius: Radii.controlRadius),
      ),
      child: FittedBox(
        // 系统字号放大时"不认识"这类三字标签会宽过按钮 → 缩小填进去,不溢出
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  /// 今日队列完成:小结 + 未来负荷 + 下一步
  Widget _buildQueueSummary(ThemeData theme, ReviewQueuePlan plan) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final again = _ratingCounts[FsrsRating.again.value] ?? 0;
    final hard = _ratingCounts[FsrsRating.hard.value] ?? 0;
    final good = _ratingCounts[FsrsRating.good.value] ?? 0;
    final easy = _ratingCounts[FsrsRating.easy.value] ?? 0;
    final learned = _queue.length;
    final forecast = plan.forecast.map((e) => '$e').join(' / ');
    return ListView(
      padding: Insets.page,
      children: [
        AppCard(
          padding: const EdgeInsets.all(Gap.lg),
          child: Column(
            children: [
              Icon(Icons.task_alt, size: 44, color: theme.colorScheme.primary),
              const SizedBox(height: Gap.sm),
              Text('今天的复习做完了', style: theme.textTheme.titleMedium),
              const SizedBox(height: Gap.xs),
              Text('本轮 $learned 个词:认识 $good · 太简单 $easy · '
                  '模糊 $hard · 不认识 $again',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium),
              if (again > 0) ...[
                const SizedBox(height: Gap.sm),
                Text('$again 个"不认识"已经回到队列(更早再见),并记进错误档案。',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted)),
              ],
              // v2.31(用户 12/10 第 2 条):模糊/记不清没有事后记录与单独强化。
              // 这里直接"只练本轮没记住的词"(会话内,0 迁移)。
              if (_hardThisRound.isNotEmpty ||
                  _weakThisRound.isNotEmpty) ...[
                const SizedBox(height: Gap.sm),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: () => _openDrill(
                      _hardThisRound.isNotEmpty
                          ? _hardThisRound.values.toList(growable: false)
                          : _weakThisRound.values.toList(growable: false),
                      _hardThisRound.isNotEmpty ? '本轮模糊词' : '本轮没记住的词',
                    ),
                    icon: const Icon(Icons.fitness_center, size: 18),
                    label: Text(
                      _hardThisRound.isNotEmpty
                          ? '再练这 ${_hardThisRound.length} 个模糊词 →'
                          : '再练这 ${_weakThisRound.length} 个不认识的词 →',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: Gap.sm),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('未来 7 天负荷(每天要复习的词数)',
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: Gap.xs),
              Text(forecast,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: Gap.xxs + 2),
              Text(
                _loadAdvice(plan),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.md),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _loadQueue,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('清下一批'),
              ),
            ),
            const SizedBox(width: Gap.xs),
            Expanded(
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('完成'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 负荷建议:某天明显堆积就提醒"别加新词"
  String _loadAdvice(ReviewQueuePlan plan) {
    final peak = plan.forecast.isEmpty
        ? 0
        : plan.forecast.reduce((a, b) => a > b ? a : b);
    if (peak == 0) return '后面几天都很轻松 —— 可以多收点新词。';
    if (peak > 60) {
      return '某天会到 $peak 个 —— 这两天别再堆新词了,先还账。';
    }
    if (peak > 30) return '峰值 $peak 个/天 —— 节奏正常,新词按配额加就行。';
    return '峰值 $peak 个/天 —— 很轻松。';
  }

  /// v2.31:把一批词转成"强化拼写"练习(WordBankDrillScreen,现成页面、零新组件)。
  /// 数据来源都是 Vocabulary,不额外查库;空列表直接不跳(避免进空白页)。
  void _openDrill(List<Vocabulary> words, String title) {
    if (words.isEmpty) return;
    final List<WordBankEntry> entries = <WordBankEntry>[
      for (final Vocabulary v in words)
        WordBankEntry(v.word, v.translation ?? '', v.partOfSpeech ?? ''),
    ];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WordBankDrillScreen(
          words: entries,
          sourceTitle: title,
        ),
      ),
    );
  }

  /// 自由复习(原有逻辑):筛选 + 整库浏览
  Widget _buildFreeBody(ThemeData theme) {
    return _loading
        ? const AppLoading(label: '正在读取生词本…')
        : _error != null
        ? Padding(
            padding: Insets.page,
            child: AppErrorCard(
              message: _error!,
              onRetry: () {
                setState(() {
                  _loading = true;
                  _error = null;
                });
                _load();
              },
            ),
          )
        : _deck.isEmpty
        ? _buildEmpty(theme)
        : _buildBody(theme);
  }

  Widget _buildEmpty(ThemeData theme) {
    final filtered = _filterLevel >= 0 || _filterDays > 0;
    return AppEmpty(
      icon: Icons.style_outlined,
      title: filtered ? '该筛选条件下暂无带释义的词汇' : '生词本里还没有带释义的词汇',
      hint: filtered ? '换个筛选条件,或看全部' : '先去材料里收几个词,它们会自动进复习队列',
      action: filtered
          ? OutlinedButton(
              onPressed: () {
                setState(() {
                  _filterLevel = -1;
                  _filterDays = 0;
                });
                _buildDeck();
              },
              child: const Text('查看全部'),
            )
          : null,
    );
  }

  // ── 主体 ──

  Widget _buildBody(ThemeData theme) {
    return Column(
      children: [
        _buildFilterBar(theme),
        _buildProgressBar(theme),
        if (_resumable != null && !_finished) _buildResumeBanner(theme),
        Expanded(
          child: _finished ? _buildSummary(theme) : _buildCardArea(theme),
        ),
      ],
    );
  }

  /// 筛选栏(v2.6:两行并一行)。
  ///
  /// 用户实测:"自由板块里的词汇板块被挤压,其他 UI 喧宾夺主,页面又密又挤"。
  /// 根因就是筛选栏占了两行(掌握度一行 + 日期一行),加上进度条与续看提示,
  /// 真正放卡片的垂直空间被吃掉一大截。现在两组合并成**一行横向滚动**
  /// (中间加一条细分割线),省下约 34px 全部留给卡片。
  Widget _buildFilterBar(ThemeData theme) {    return Container(
      color: theme.colorScheme.surface,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _filterChip(
              theme,
              label: '全部',
              selected: _filterLevel == -1,
              onTap: () {
                setState(() => _filterLevel = -1);
                _buildDeck();
              },
            ),
            for (final e in const {'新词': 0, '学习中': 1, '已掌握': 2}.entries)
              _filterChip(
                theme,
                label: e.key,
                selected: _filterLevel == e.value,
                onTap: () {
                  setState(() => _filterLevel = e.value);
                  _buildDeck();
                },
              ),
            // 掌握度 / 时间两组之间的细分割
            Container(
              width: 1,
              height: 18,
              margin: const EdgeInsets.only(left: 2, right: 8),
              color: theme.colorScheme.outlineVariant,
            ),
            Icon(
              Icons.event_outlined,
              size: 15,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            for (final f in ReviewDateFilter.options)
              _filterChip(
                theme,
                label: f.label,
                selected: _filterDays == f.days,
                onTap: () {
                  setState(() => _filterDays = f.days);
                  _buildDeck();
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(
    ThemeData theme, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? theme.colorScheme.primary.withAlpha(28)
                : theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outlineVariant,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  /// 进度条(v2.5 → v2.31 去 chrome)。
  /// 旧版:大字张数 + 8px 粗条 + 右侧三状态长文案(两行块)。
  /// 新版:一行 = `3/20` + 3px 细条 + 三状态计数,和今日队列同一种"轻"。
  Widget _buildProgressBar(ThemeData theme) {
    final int total = _deck.length;
    final int current = _finished ? total : _index + 1;
    final Color muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.md, Gap.xs, Gap.md, Gap.xs),
      child: Row(
        children: <Widget>[
          Text(
            _finished ? '完成' : '$current/$total',
            style: AppFont.metaStyle.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: Gap.xs),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: total == 0 ? 0 : current / total,
                minHeight: 3,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation<Color>(
                  theme.colorScheme.primary,
                ),
              ),
            ),
          ),
          const SizedBox(width: Gap.xs),
          Flexible(
            child: Text(
              '认识 $_countMastered · 模糊 $_countLearning · 新词 $_countNew',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: AppFont.metaStyle.copyWith(
                fontSize: 11,
                color: muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 续看提示条
  Widget _buildResumeBanner(ThemeData theme) {
    final p = _resumable!;
    return Container(
      margin: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, Gap.xs),
      padding: const EdgeInsets.symmetric(
          horizontal: Gap.sm, vertical: Gap.xs),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withAlpha(18),
        borderRadius: Radii.controlRadius,
        border: Border.all(color: theme.colorScheme.primary.withAlpha(80)),
      ),
      child: Row(
        children: [
          Icon(Icons.history, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: Gap.xs),
          Expanded(
            child: Text(
              '上次复习到第 ${p.index + 1} 张',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: () {
              setState(() => _resumable = null);
              _clearProgress();
              _buildDeck();
            },
            child: const Text('重新开始', style: TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: Gap.xxs),
          FilledButton(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: Gap.sm),
              minimumSize: const Size(0, 36),
            ),
            onPressed: () {
              setState(() => _resumable = null);
              _buildDeck(resume: true);
            },
            child: const Text('继续', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  // ── 卡片区(支持左右滑动翻卡) ──

  Widget _buildCardArea(ThemeData theme) {
    final v = _deck[_index];
    final markedLevel = v.id != null ? _marks[v.id!] : null;
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            // 右滑 = 上一张;左滑 = 翻面/下一张
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity > 200) {
                _prev();
              } else if (velocity < -200) {
                _flipped ? _next() : setState(() => _flipped = true);
              }
            },
            onTap: () => setState(() => _flipped = !_flipped),
            child: AnimatedSwitcher(
              // A1(v1.9.0):翻面与换卡给不同方向语意 —— 纯淡入淡出时用户
              // 分不清"我翻面了"还是"换词了";系统开"移除动画"时直接瞬时切换
              duration: Duration(
                milliseconds: MediaQuery.of(context).disableAnimations
                    ? 0
                    : (_flipped ? 180 : 240),
              ),
              transitionBuilder: (child, anim) {
                final incoming = child.key == ValueKey('${_index}_$_flipped');
                final slide = _flipped
                    ? const Offset(0, 0.04)
                    : Offset(incoming ? 0.12 : -0.12, 0);
                return FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: slide,
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                );
              },
              child: Card(
                key: ValueKey('${_index}_$_flipped'),
                elevation: 3,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.sheet),
                ),
                child: SizedBox(
                  width: double.infinity,
                  // v2.31:内容可滚 —— 800×600 小窗/横屏时旧版会 overflow 44px;
                  // 短内容仍然居中(和今日队列卡片同一套结构)。
                  child: LayoutBuilder(
                    builder: (ctx, box) => SingleChildScrollView(
                      padding: const EdgeInsets.all(Gap.lg),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (box.maxHeight - Gap.lg * 2)
                              .clamp(0.0, double.infinity),
                        ),
                        child: Center(
                          child: _flipped
                              ? _cardBack(theme, v, markedLevel)
                              : _cardFront(theme, v),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: Gap.xs),
        // 前后翻卡
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.outlined(
              onPressed: _index == 0 ? null : _prev,
              tooltip: '上一张',
              icon: const Icon(Icons.chevron_left),
            ),
            const SizedBox(width: Gap.sm),
            Text(
              '${_index + 1} / ${_deck.length}',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: Gap.sm),
            IconButton.outlined(
              onPressed: _flipped
                  ? _next
                  : () => setState(() => _flipped = true),
              tooltip: '下一张',
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: Gap.xs),
        // 标记按钮(点完自动翻面显示释义,看完点「下一张」)
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, Gap.xs),
          child: Row(
            children: [
              Expanded(
                child: _markButton(
                  label: '不认识',
                  statusLabel: '新词',
                  icon: Icons.sentiment_very_dissatisfied,
                  color: AppTheme.dangerColor(context),
                  level: 0,
                ),
              ),
              const SizedBox(width: Gap.xs),
              Expanded(
                child: _markButton(
                  label: '模糊',
                  statusLabel: '学习中',
                  icon: Icons.sentiment_neutral,
                  color: theme.colorScheme.primary,
                  level: 1,
                ),
              ),
              const SizedBox(width: Gap.xs),
              Expanded(
                child: _markButton(
                  label: '认识',
                  statusLabel: '已掌握',
                  icon: Icons.sentiment_very_satisfied,
                  color: AppTheme.successColor(context),
                  level: 2,
                ),
              ),
            ],
          ),
        ),
        if (_flipped)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.sm),
            child: FilledButton.icon(
              onPressed: _next,
              icon: const Icon(Icons.arrow_forward, size: 18),
              label: Text(_index + 1 >= _deck.length ? '完成本轮' : '下一张'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: Gap.lg,
                  vertical: Gap.sm + 2,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 词条主词 / 主句的显示(v2.8,用户第 4(2) 条:"经常一个单词拆成几行,ui 利用率低")。
  ///
  /// 规则:
  /// - **单个长单词**(如 primordial)用 `FittedBox` 压到一行 —— 绝不拦腰拆行;
  /// - **短语/句子**正常换行,但字号随长度收缩,别把卡片撑成两屏;
  /// - 一律不省略号:复习看的就是完整词形。
  Widget _wordHeadline(
    BuildContext context,
    String text, {
    double maxFontSize = 32,
    double minFontSize = 17,
    TextAlign align = TextAlign.center,
    Color? color,
  }) {
    final theme = Theme.of(context);
    final base = (theme.textTheme.headlineMedium ?? const TextStyle()).copyWith(
      fontWeight: FontWeight.bold,
      height: 1.25,
      color: color,
    );
    final singleWord = !text.contains(' ') && text.length <= 24;
    if (singleWord) {
      return LayoutBuilder(
        builder: (ctx, c) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: align == TextAlign.center
              ? Alignment.center
              : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: c.maxWidth),
            child: Text(
              text,
              maxLines: 1,
              textAlign: align,
              style: base.copyWith(fontSize: maxFontSize),
            ),
          ),
        ),
      );
    }
    // 短语/句子:每多 3 个字符降一点字号(40 字符落到 min 档)
    final shrink = ((text.length - 12).clamp(0, 40) / 3) * 1.0;
    final size = (maxFontSize - shrink).clamp(minFontSize, maxFontSize);
    return Text(text, textAlign: align, style: base.copyWith(fontSize: size));
  }

  Widget _cardFront(ThemeData theme, Vocabulary v) {
    return Column(
      // 父层(卡区)已提供滚动;这里只排内容、不抢高度(v2.31 修小窗 overflow)
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '看词想义',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurfaceVariant,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 20),
        // v2.8:主词自适应,长词不拆行;卡片正面也把「出处」摊出来(以前只有保存日期)
        _wordHeadline(context, v.displayLabel, maxFontSize: 40),
        if (v.displayPhonetic != null) ...[
          const SizedBox(height: 10),
          Text(
            v.displayPhonetic!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontStyle: FontStyle.italic,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 8),
        IconButton(
          onPressed: () => _speak(v),
          tooltip: '朗读',
          icon: Icon(
            Icons.volume_up_outlined,
            size: 28,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          [
            if ((v.sourceBook ?? '').trim().isNotEmpty) '《${v.sourceBook!.trim()}》',
            if ((v.sourcePage ?? '').trim().isNotEmpty) v.sourcePage!.trim(),
            '保存于 ${v.createdLabel}',
          ].join(' · '),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '点卡片看释义 · 左右滑动换词',
          style: TextStyle(
            fontSize: 11,
            color: theme.colorScheme.outline,
          ),
        ),
      ],
    );
  }

  Widget _cardBack(ThemeData theme, Vocabulary v, int? markedLevel) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // v2.8:徽标从"与词抢宽度"改成"跟在词后面另起一行" ——
        // 「已标记:不认识 · 新词」这类长徽标会把 titleLarge 的词挤成两行
        _wordHeadline(context, v.displayLabel,
            maxFontSize: 30, align: TextAlign.left),
        if (markedLevel != null) ...[
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerLeft, child: _markBadge(markedLevel)),
        ],
        if (v.displayPhonetic != null) ...[
          const SizedBox(height: 6),
          Text(
            v.displayPhonetic!,
            style: TextStyle(
              fontSize: 14,
              fontStyle: FontStyle.italic,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Divider(height: 1, color: theme.colorScheme.outlineVariant),
        const SizedBox(height: 10),
        // 父层(自由复习卡区/今日队列卡区)已提供滚动,这里不再套
        // Expanded + SingleChildScrollView —— 那会在"无限高约束"下抛
        // "RenderFlex children have non-zero flex but height unbounded"。
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              v.translation ?? '',
              style: (theme.textTheme.titleMedium ?? const TextStyle())
                  .copyWith(height: 1.4),
            ),
            if (v.originalSentence != null &&
                v.originalSentence!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                v.originalSentence!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontStyle: FontStyle.italic,
                  color: theme.colorScheme.onSurface,
                  height: 1.5,
                ),
              ),
            ],
            if (v.grammarNote != null && v.grammarNote!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                v.grammarNote!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              '保存于 ${v.createdLabel}',
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _markBadge(int level) {
    // 与词库/词条详情同一套掌握度色(0 新词=琥珀 / 1 学习中=主色 / 2 已掌握=成功)
    final label = switch (level) {
      2 => '已标记:认识 · 已掌握',
      1 => '已标记:模糊 · 学习中',
      _ => '已标记:不认识 · 新词',
    };
    final color = AppTheme.masteryColor(context, level);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Gap.xs, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(22),
        borderRadius: BorderRadius.circular(Radii.control - 4),
        border: Border.all(color: color.withAlpha(120)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _buildSummary(ThemeData theme) {
    return Center(
      child: Padding(
        padding: Insets.page,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.celebration,
                size: 56, color: Colors.amber),
            const SizedBox(height: Gap.md),
            Text(
              '本轮复习完成!',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: Gap.sm),
            Text(
              '共 $_countMastered 张认识 · $_countLearning 张模糊 · $_countNew 张不认识',
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: Gap.lg),
            FilledButton.icon(
              onPressed: () {
                _clearProgress();
                _buildDeck();
              },
              icon: const Icon(Icons.replay, size: 18),
              label: const Text('再来一轮'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(180, 48),
              ),
            ),
            const SizedBox(height: Gap.xs),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('返回'),
            ),
          ],
        ),
      ),
    );
  }

  /// 标记按钮(v2.5,U3:大按钮)。
  /// 复习是单手盲点场景:高度 64、图标 24、动作词 13 —— 手指不用瞄准。
  Widget _markButton({
    required String label,
    required IconData icon,
    required Color color,
    required int level,
    required String statusLabel,
  }) {
    return GestureDetector(
      onTap: () => _mark(level),
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(
            vertical: Gap.sm, horizontal: Gap.xxs),
        decoration: BoxDecoration(
          color: color.withAlpha(14),
          borderRadius: Radii.controlRadius,
          border: Border.all(color: color.withAlpha(130), width: 1.4),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: Gap.xxs),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            // P2-29:动作词 + 结果状态词一起显示 —— 用户标完「不认识」回词库
            // 看到的是「新词」,这里先把对应关系讲清楚
            Text(
              statusLabel,
              style: TextStyle(fontSize: 10, color: color.withAlpha(200)),
            ),
          ],
        ),
      ),
    );
  }
}
