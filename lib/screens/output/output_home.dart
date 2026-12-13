import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import '../../models/learner_model.dart';
import '../../services/database.dart';
import '../../services/drill_catalog.dart';
import '../../services/drill_planner.dart';
import '../../services/learner_model_store.dart';
import '../../services/output_composer.dart';
import '../../services/output_draft.dart';
import '../../widgets/app_page_route.dart';
import '../../widgets/rf/rf.dart';
import '../review/review_screen.dart';
import '../writing/write_review_screen.dart';
import '../writing/writing_logs_screen.dart';
import 'drill_plan_screen.dart';
import 'drill_screen.dart' show DrillMode;
import 'backtranslate_screen.dart';
import 'free_write_screen.dart';
import 'practice_flow_screen.dart';
import 'practice_history_screen.dart';
import 'practice_setup_screen.dart';
import 'widgets/output_tier_card.dart';

/// 输出 tab 的三种"意图"（v2.32 IA v2，v2.35 重排）。
///
/// 用户 2026-12-13：
/// > "输出界面现在是纯为应试而生了……怎么把功能、分类、交互做好"
/// 所以首页不再按"题型清单"铺 13 个入口，而是先回答一句**你现在想做什么**：
/// - [daily] 日常表达（默认）：**自由写**（首屏 Hero 直达，v2.35 起是主入口）
///   + 系统练习（四阶，降级为第二入口）+ 待办（复习到期词）；
/// - [workshop] 写作工坊：写译批改 / 写译记录 / 题库（自由表达 → 反馈 → 复盘）；
/// - [exam] 考试冲刺：可选模式，真题 / 考纲词 / rubric 维度分都在这里，
///   用户主动切过来才看到，日常首页不让应试占 C 位。
enum OutputMode { daily, workshop, exam }

/// 输出首页（v2.35 · 自由写主入口 + 系统练习降级 + Rf 统一骨架）。
///
/// 结构（从上到下）：
/// ```
/// 输出                       ← RfPage 页头（一级 tab，back:false）
/// eyebrow：自由写 · 日常表达
/// [日常表达][写作工坊][考试冲刺]  ← RfPage.subHeader 三个 RfPillButton
/// ─────────────────────────────
/// Hero：自由写（写完给三段人话反馈，不打分）→ free_write_screen（1 次点击直达）
/// 01 系统练习：继续上次练习（有草稿才有）+ 四阶 i+0 写词 → i+3 写篇
/// 02 待办：复习到期词（真实到期数）
/// ```
///
/// v2.35 口径（`docs/05-2026-12_整理/BRIEF-B2-freewrite.md`）：输出的本质是
/// **写 → 人话反馈 → 改一版**，不是打分。所以自由写占首屏 Hero，
/// 四阶练习**不删**、降级成「系统练习」里的第二入口；考试冲刺原样不动。
///
/// 纪律：只两种触发形态（卡 / 行）；同一动作只留 1 个入口；数据来源全部沿用
/// 现有服务（drill_logs / writing_logs / 复习队列 / 输出草稿），本页不新增查询。
class OutputHomeScreen extends StatefulWidget {
  const OutputHomeScreen({super.key});

  @override
  State<OutputHomeScreen> createState() => _OutputHomeScreenState();
}

class _OutputHomeScreenState extends State<OutputHomeScreen> {
  LearnerModel _model = LearnerModel();

  /// 两个练习模式各自的进度摘要（阶梯下方汇总用真实数据）
  final Map<DrillMode, DrillSummary> _summaries = {};
  bool _loading = true;

  /// 今日建议用过的真实数据：到期复习词数 + 最近 7 天写译篇数。
  /// 只读现有表（不新增查询口径），读不到就当 0 —— 行里少一个数字，不编。
  int _dueWords = 0;
  int _writes7d = 0;

  /// 上次没做完的练习（系统练习里的「继续上次练习」；没有就只显示四阶）
  ResumablePractice? _resumable;

  /// 当前意图（默认日常表达，考试冲刺不占首页）
  OutputMode _mode = OutputMode.daily;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _load();
    });
  }

  Future<void> _load() async {
    if (mounted && !_loading) setState(() => _loading = true);
    final model = LearnerModelStore.load();
    if (mounted) setState(() => _model = model);
    for (final mode in DrillMode.values) {
      final summary = await loadDrillSummary(mode);
      if (!mounted) return;
      setState(() => _summaries[mode] = summary);
    }
    var due = 0;
    try {
      due = await DatabaseService.getDueReviewCount();
    } catch (_) {
      // 复习队列读失败不影响输出页打开
    }
    var writes = 0;
    try {
      final logs = await DatabaseService.getWritingLogs(limit: 50);
      final cutoff = DateTime.now().subtract(const Duration(days: 7));
      writes = logs.where((l) => l.createdAt.isAfter(cutoff)).length;
    } catch (_) {
      // 写译记录读失败同理：行里少一个数字，页面照常
    }
    if (!mounted) return;
    setState(() {
      _dueWords = due;
      _writes7d = writes;
      _loading = false;
    });
    // 「继续上次练习」：草稿存在且题组还能从库里还原才显示（失败静默隐藏）
    try {
      final resumable = await loadResumablePractice();
      if (mounted) setState(() => _resumable = resumable);
    } catch (_) {
      // 草稿读取失败不影响输出首页其它内容
    }
  }

  // ── 页面文案 ─────────────────────────────────────────────────────────

  /// 页头 eyebrow：一句当前状态（不是日期眉标——用户要的是"我现在该干什么"）
  String get _eyebrow => switch (_mode) {
        // 首屏 Hero 自己写着「自由写 · 日常表达」，页眉不重复同一句
        OutputMode.daily => _loading ? '正在准备…' : '日常表达',
        OutputMode.workshop => '自由表达 · 批改与复盘',
        OutputMode.exam => '可选模式 · 默认收起',
      };

  /// 页头副标题：目标 + 水平（v2.31 方向卡里的信息并入这里，**不可点**；
  /// 改目标走「我的 → 学习偏好」，首页不再多一个入口）
  String get _directionLine {
    final level = DrillPlanner.levelOf(_model);
    if (_goals.isEmpty) return '${level.label}档 · 没设考试目标，按通用难度出题';
    return '${_goals.join(' + ')} · ${level.label}档';
  }

  List<String> get _goals => DrillCatalog.normalizeAll(<String>[
        ..._model.goals,
        if ((_model.goal?.value ?? '').isNotEmpty) _model.goal!.value,
      ]);

  /// 四阶已练题数（读到才有；没有就不显示这一行）
  String? get _progressLine {
    final parts = <String>[];
    final word = _summaries[DrillMode.spelling];
    final sentence = _summaries[DrillMode.translation];
    if (word != null && word.stats.hasData) {
      parts.add('写词 ${word.stats.total} 题');
    }
    if (sentence != null && sentence.stats.hasData) {
      parts.add('写句 ${sentence.stats.total} 题');
    }
    if (parts.isEmpty) return null;
    return '已练 · ${parts.join(' · ')}';
  }

  // ── 动作 ─────────────────────────────────────────────────────────────

  /// 首屏 Hero 的唯一动作：**1 次点击直达自由写**（验收：首页 ≤2 次点击能写）
  Future<void> _openFreeWrite() async {
    await appPush(context, (_) => const FreeWriteScreen());
    // 返回首页时刷新一次（自由写不影响四阶进度，但"接上上次那篇"要看记录）
    if (mounted) _load();
  }

  /// 继续上次没做完的练习：题组已落库，直接带 set 进练习器（不重新生成）
  Future<void> _continuePractice(ResumablePractice resumable) async {
    await appPush(
      context,
      (_) => PracticeFlowScreen(
        set: resumable.set,
        savedSetId: resumable.draft.setId,
      ),
    );
    if (mounted) _load();
  }

  /// 进四阶练习器（练习中心 = 出题/自定义）
  Future<void> _openPractice(OutputTier tier) async {
    await appPush(context, (_) => PracticeSetupScreen(tier: tier));
    if (mounted) _load();
  }

  Future<void> _openReview() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ReviewScreen()),
    );
    if (mounted) _load();
  }

  Future<void> _openWriteReview() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const WriteReviewScreen()),
    );
    if (mounted) _load();
  }

  Future<void> _openWritingLogs() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const WritingLogsScreen()),
    );
  }

  Future<void> _openBank() async {
    await appPush(context, (_) => const PracticeHistoryScreen());
    if (mounted) _load();
  }

  // ── 骨架 ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return RfPage(
      // 一级 tab：没有上一级路由，不画返回
      back: false,
      eyebrow: _eyebrow,
      title: '输出',
      subtitle: _directionLine,
      actions: <Widget>[
        RfHeaderAction(
          icon: Icons.refresh_rounded,
          tooltip: '刷新进度',
          onTap: _loading ? null : _load,
        ),
      ],
      subHeader: Row(
        children: <Widget>[
          for (final mode in OutputMode.values)
            Padding(
              padding: const EdgeInsets.only(right: RfGap.xs),
              child: RfPillButton(
                label: switch (mode) {
                  OutputMode.daily => '日常表达',
                  OutputMode.workshop => '写作工坊',
                  OutputMode.exam => '考试冲刺',
                },
                selected: _mode == mode,
                onTap: () {
                  if (_mode == mode) return;
                  setState(() => _mode = mode);
                },
              ),
            ),
        ],
      ),
      body: switch (_mode) {
        OutputMode.daily => _dailyBody(),
        OutputMode.workshop => _workshopBody(),
        OutputMode.exam => _examBody(),
      },
    );
  }

  // ── 日常表达（默认）────────────────────────────────────────────────

  Widget _dailyBody() {
    final ResumablePractice? r = _resumable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Hero（每屏唯一）：**自由写**——v2.35 起这是输出的默认主入口，
        // 一次点击直接进写页（不滚、不选档、不先看应试口径）。
        RfHeroCard(
          eyebrow: '自由写 · 日常表达',
          title: '随便写点什么，我给你人话反馈',
          meta: '不用题目 · 不打分 · 写完能改一版',
          actionLabel: '开始写',
          actionIcon: Icons.edit_rounded,
          onAction: _openFreeWrite,
        ),
        const SizedBox(height: RfGap.xs),

        // 01 系统练习：四阶（保留不删，降级为第二入口）+ 上次没做完的练习
        RfSectionTitle(
          index: '01',
          title: '系统练习',
          action: const RfTag(label: 'i+0 → i+3'),
        ),
        if (_loading)
          const RfCard(child: RfLoading(label: '正在读取练习进度…'))
        else ...<Widget>[
          if (r != null) ...<Widget>[
            RfCard(
              padding: const EdgeInsets.symmetric(
                horizontal: RfGap.md,
                vertical: 2,
              ),
              child: RfListRow(
                icon: Icons.play_arrow_rounded,
                tintIndex: 1,
                title: '继续上次练习',
                subtitle: '${draftTitleOf(r.set)} · ${r.progressLabel}',
                trailingText: r.answeredLabel,
                onTap: () => _continuePractice(r),
                last: true,
              ),
            ),
            const SizedBox(height: RfGap.xs),
          ],
          _ladderGrid(),
          _ladderCaption(context),
        ],

        // 02 待办：复习到期词（次入口，真实到期数）
        const RfSectionTitle(index: '02', title: '待办'),
        RfCard(
          padding: const EdgeInsets.symmetric(horizontal: RfGap.md, vertical: 2),
          child: RfListRow(
            icon: Icons.sync_rounded,
            tintIndex: 1,
            title: '复习到期词',
            subtitle: _dueWords > 0
                ? '今天到期 $_dueWords 个，先过一遍再写'
                : '今天没有到期的词，去写一句新的',
            trailingText: '$_dueWords',
            onTap: _openReview,
            last: true,
          ),
        ),
        // 03 口语（v2.38：用户要求先把灰色板块区建好，功能待定）
        // 纪律：**不放能点的假按钮** —— 整块置灰、标明「待建」，
        // 并给一句"现在想练表达去哪儿"，不让用户点了个寂寞。
        const RfSectionTitle(index: '03', title: '口语'),
        Opacity(
          opacity: 0.6,
          child: RfCard(
            padding: const EdgeInsets.fromLTRB(
                RfGap.md, RfGap.sm, RfGap.md, RfGap.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.record_voice_over_outlined,
                        size: 18, color: V4Skin.of(context).inkFaint),
                    const SizedBox(width: 6),
                    Text('口语练习',
                        style: RfType.rowTitle(V4Skin.of(context))),
                    const Spacer(),
                    const RfTag(label: '待建'),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '跟读 · 看图描述 · 即兴回答 —— 位置留好了，功能还在做；'
                  '现在想练表达，先用上面「自由写」+ 语音输入。',
                  style: RfType.meta(V4Skin.of(context)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: RfGap.xl),
      ],
    );
  }

  /// 2×2 四阶阶梯：每格 = 一阶 + 难度标签
  Widget _ladderGrid() {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: RfGap.xs,
      crossAxisSpacing: RfGap.xs,
      childAspectRatio: 1.68,
      children: <Widget>[
        for (var i = 0; i < outputTierCatalog.length; i++)
          OutputTierCard(
            tier: outputTierCatalog[i].tier,
            title: outputTierCatalog[i].title,
            subtitle: outputTierCatalog[i].subtitle,
            levelLabel: outputTierCatalog[i].level,
            onTap: () => _openPractice(_tierAt(i)),
          ),
      ],
    );
  }

  /// 阶梯说明：升级路径 + 已练题数（一行，不再四格各写一遍）
  Widget _ladderCaption(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String? progress = _progressLine;
    return Padding(
      padding: const EdgeInsets.only(top: RfGap.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '升级路径：i+0 写词 → i+1 写句 → i+2 写段 → i+3 写篇',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RfType.meta(s),
          ),
          if (progress != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                progress,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfType.metaFaint(s),
              ),
            ),
        ],
      ),
    );
  }

  // ── 写作工坊（自由表达 → 反馈 → 复盘）───────────────────────────────

  void _openBackTranslate() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const BackTranslateScreen()),
    );
  }

  Widget _workshopBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfNotice(text: '写一段，拿到按维度的反馈，再回来复盘。不按考试也可以练。'),
        const RfSectionTitle(index: '01', title: '写译与复盘'),
        RfCard(
          padding: const EdgeInsets.symmetric(horizontal: RfGap.md, vertical: 2),
          child: Column(
            children: <Widget>[
              RfListRow(
                icon: Icons.edit_note_rounded,
                title: '写译批改',
                subtitle: '提交写译，按维度给反馈',
                trailingText: _writes7d > 0 ? '近 7 天 $_writes7d 篇' : null,
                onTap: _openWriteReview,
              ),
              // v2.37 回译对照：原文 vs 我的，逐句看差在哪（用户明确要的"差异化分析"）
              RfListRow(
                icon: Icons.compare_arrows_rounded,
                title: '回译对照',
                subtitle: '贴原文 + 自己的译文，逐句看你差在哪',
                tintIndex: 3,
                onTap: _openBackTranslate,
              ),
              RfListRow(
                icon: Icons.history_edu_outlined,
                title: '写译记录',
                subtitle: '按日期查阅与复盘',
                tintIndex: 1,
                onTap: _openWritingLogs,
              ),
              RfListRow(
                icon: Icons.inventory_2_outlined,
                title: '题库',
                subtitle: '做完的题组可原样重练',
                tintIndex: 2,
                onTap: _openBank,
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: RfGap.xl),
      ],
    );
  }

  // ── 考试冲刺（可选，用户主动切过来才看到）────────────────────────────

  Widget _examBody() {
    final bool hasGoal = _goals.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfNotice(
          icon: Icons.flag_outlined,
          tintIndex: 2,
          text: '考试冲刺是可选模式：真题、考纲词、rubric 维度分都收在这里，日常首页不再让应试占 C 位。',
        ),
        const RfSectionTitle(index: '01', title: '考试冲刺'),
        RfCard(
          padding: const EdgeInsets.symmetric(horizontal: RfGap.md, vertical: 2),
          child: Column(
            children: <Widget>[
              RfListRow(
                icon: Icons.workspace_premium_outlined,
                title: '真题作文',
                subtitle: '抓目标考试公开真题，按卷面出题',
                trailingText: hasGoal ? _goals.join('+') : null,
                onTap: () => _openPractice(OutputTier.essay),
              ),
              RfListRow(
                icon: Icons.school_outlined,
                title: '考纲词',
                subtitle: '按目标考试词表练拼写与中译英',
                tintIndex: 1,
                onTap: () => _openPractice(OutputTier.word),
              ),
              RfListRow(
                icon: Icons.grading_outlined,
                title: 'rubric 维度分',
                subtitle: '按目标评分标准给维度分',
                tintIndex: 2,
                onTap: _openWriteReview,
                last: true,
              ),
            ],
          ),
        ),
        if (!hasGoal)
          const Padding(
            padding: EdgeInsets.only(top: RfGap.sm),
            child: RfNotice(
              icon: Icons.info_outline_rounded,
              text: '还没设考试目标：去「我的 → 学习偏好」选一个，真题与考纲词才会按目标出。',
            ),
          ),
        const SizedBox(height: RfGap.xl),
      ],
    );
  }
}

/// 第 i 阶对应的练习中心档位（与 [outputTierCatalog] 顺序一一对应）
OutputTier _tierAt(int i) => switch (i) {
      0 => OutputTier.word,
      1 => OutputTier.sentence,
      2 => OutputTier.paragraph,
      _ => OutputTier.essay,
    };
