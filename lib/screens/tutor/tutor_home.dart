import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app.dart';
import '../../config/v4_theme.dart';
import '../../models/learner_model.dart';
import '../../models/material_recommendation.dart' show LearnerProfile;
import '../../providers/stats_provider.dart';
import '../../providers/vocab_provider.dart';
import '../../services/database.dart';
import '../../services/learner_model_store.dart';
import '../../services/tutor_briefing.dart';
import '../../services/tutor_daily_plan_store.dart';
import '../../services/tutor_engine.dart';
import '../../services/tutor_insights.dart';
import '../../services/tutor_snapshot.dart';
import '../../services/widget_service.dart';
import '../../widgets/bottom_nav.dart';
import '../../widgets/rf/rf.dart';
import '../input/learner_preferences_screen.dart';
import 'placement_test_screen.dart';
import 'tutor_chat_screen.dart';
import 'tutor_interview_screen.dart';
import 'tutor_review_screen.dart';
import 'tutor_task_detail_screen.dart';

/// 助理首页 ·「今天做什么」（v2.32 统一 IA）。
///
/// 信息架构（设计系统 §3.4，与「我的」的数据定位明确区分）：
/// 1. Hero 一张：今天有 N 件事 · 约 M 分钟（每屏最多 1 张主角卡）；
/// 2. 今天任务 3~5 条：标题 / 时长 / 开始，点一行进任务详情；
/// 3. 复盘入口 1 行：近 7 天完成 X/Y；
/// 4. 快捷（访谈 / 聊天 / 偏好 / 速测 / 自定义任务）全部收进「更多」，
///    不再和主任务平级并列。
///
/// 页面骨架一律走 [RfPage]：页头 = 日期 eyebrow + 「助理」标题，不再自造
/// 刊头/渐变头；旧 `BriefDateHead`/`BriefCard`/`BriefTimelineRow` 的语义
/// 收敛到 Rf 层（Hero / 列表行 / 区块标题）。
///
/// 数据仍由 [TutorSnapshotService] 一次组装，文案仍由 [TutorBriefing] 纯函数
/// 生成 —— 页面只负责排版与跳转，不在这里补数字/编文案。
class TutorHomeScreen extends StatefulWidget {
  const TutorHomeScreen({super.key, this.previewDashboard, this.previewTasks});

  /// **仅用于逐屏渲染/测试**:直接注入已组装好的数据,跳过异步装配
  /// (与服务层同一份 `TutorDashboard`,页面渲染路径完全不变)。
  final TutorDashboard? previewDashboard;
  final List<Map<String, Object?>>? previewTasks;

  @override
  State<TutorHomeScreen> createState() => _TutorHomeScreenState();
}

class _TutorHomeScreenState extends State<TutorHomeScreen> {
  LearnerModel _model = LearnerModel();
  LearnerSnapshot? _snapshot;

  /// 助理工作台数据:五维现状 + 任务建议 + 复盘一次组装
  TutorDashboard? _dash;
  List<Map<String, Object?>> _taskRows = const <Map<String, Object?>>[];

  /// 最近一条对话摘要(对话在独立窗口,这里只做入口行副标题)
  String _lastChatLine = '';
  bool _loading = true;

  /// 「换一批 / 清空」进行中（按钮置灰 + 服务层还有进程级并发保护）
  bool _planBusy = false;

  @override
  void initState() {
    super.initState();
    final TutorDashboard? injected = widget.previewDashboard;
    if (injected != null) {
      // 渲染/测试注入:不查库、不调服务,直接用给定数据出首帧
      _model = LearnerModelStore.load();
      _dash = injected;
      _snapshot = injected.snapshot;
      _taskRows = widget.previewTasks ?? injected.todayTasks;
      _loading = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _model = LearnerModelStore.load();
      _refresh();
    });
  }

  Future<void> _refresh() async {
    try {
      final List<dynamic> vocab = context.read<VocabProvider>().vocabularies;
      final List<dynamic> logs = context.read<StatsProvider>().dailyLogs;
      final TutorDashboard dash = await TutorSnapshotService.load(
        vocab: vocab,
        dailyLogs: logs.cast(),
      );
      final LearnerSnapshot snap = dash.snapshot;

      // v2.40 每日计划：首次进今天最多自动排一次（已有今天任务/已清空不回填；
      // 跨天旧 pending/active 在 ensure 里结算为 expired，旧实现会永久堆积）。
      final TutorPlanOutcome plan = await TutorDailyPlan.ensureTodayPlan(
        now: snap.now,
        source: dash.source,
      );
      final TutorDashboard withToday =
          TutorDailyPlan.withTodayTasks(dash, plan.todayTasks);

      final List<Map<String, Object?>> msgs =
          await DatabaseService.getTutorMessages(limit: 20);
      if (!mounted) return;
      setState(() {
        _dash = withToday;
        _snapshot = snap;
        _taskRows = plan.todayTasks;
        _planBusy = false;
        _lastChatLine =
            msgs.isEmpty ? '' : '${msgs.last['content'] ?? ''}'.replaceAll('\n', ' ');
        _loading = false;
      });
      // 桌面小组件显示的就是这里刚算出来的"今天该做什么",顺手推一次
      WidgetService.sync();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('诊断数据读取失败:$e')),
      );
    }
  }

  // ── 跳转 ──────────────────────────────────────────────────────────

  /// 语义跳转 id → 实际页面(值与 `TutorActionJumps` 一致)
  void _jumpByActionId(String? id) {
    if (id == null || id.isEmpty) return;
    switch (id) {
      case TutorActionJumps.placement:
        _openPlacement();
      case TutorActionJumps.review:
        Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const _ReviewEntryPoint()),
        ).then((_) {
          if (mounted) _refresh();
        });
      case TutorActionJumps.output:
        AppTabs.maybeOf(context)?.switchTo(ReadFlowTab.output);
      case TutorActionJumps.reading:
        AppTabs.maybeOf(context)?.switchTo(ReadFlowTab.input);
      case TutorActionJumps.prefs:
        _openPreferences();
    }
  }

  Future<void> _openPlacement() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const PlacementTestScreen(full: false)),
    );
    if (!mounted) return;
    _model = LearnerModelStore.load();
    await _refresh();
  }

  Future<void> _openPreferences() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const LearnerPreferencesScreen()),
    );
    if (!mounted) return;
    _model = LearnerModelStore.load();
    setState(() {});
    await _refresh();
  }

  Future<void> _openChat({String? question}) async {
    final LearnerSnapshot? snap = _snapshot;
    if (snap == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TutorChatScreen(snapshot: snap, initialQuestion: question),
      ),
    );
    if (!mounted) return;
    await _refresh();
  }

  Future<void> _openInterview() async {
    final bool? changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(builder: (_) => const TutorInterviewScreen()),
    );
    if (!mounted) return;
    if (changed == true) {
      _model = LearnerModelStore.load();
      await _refresh();
    }
  }

  Future<void> _openReview() async {
    final TutorDashboard? dash = _dash;
    if (dash == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TutorReviewScreen(
          dashboard: dash,
          onChanged: _refresh,
        ),
      ),
    );
    if (!mounted) return;
    await _refresh();
  }

  Future<void> _openTaskDetail(BriefToday item) async {
    if (item.rawId == null) {
      await _addSuggestedTaskByTitle(item.title);
      return;
    }
    Map<String, Object?>? row;
    for (final Map<String, Object?> r in _taskRows) {
      if (r['id'] == item.rawId) {
        row = r;
        break;
      }
    }
    if (row == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TutorTaskDetailScreen(row: row!, onChanged: _refresh),
      ),
    );
    if (!mounted) return;
    await _refresh();
  }

  // ── 任务操作 ──────────────────────────────────────────────────────

  Future<void> _startTask(Map<String, Object?> row) async {
    final Object? id = row['id'];
    if (id is! int) return;
    try {
      await DatabaseService.updateTutorTaskStatus(id, 'active');
    } catch (_) {
      // 状态写失败不影响"开始去做"这件事本身
    }
  }

  /// 任务行右侧的「开始 / 继续」:标记 active + 按 payload.jump 跳到对应板块;
  /// 没有跳转目标就进任务详情(与旧版主页主按钮同一套语义)。
  Future<void> _startToday(BriefToday item) async {
    final int? id = item.rawId;
    if (id == null) {
      await _addSuggestedTaskByTitle(item.title);
      return;
    }
    Map<String, Object?>? row;
    for (final Map<String, Object?> r in _taskRows) {
      if (r['id'] == id) {
        row = r;
        break;
      }
    }
    if (row == null) {
      await _openTaskDetail(item);
      return;
    }
    await _startTask(row);
    if (!mounted) return;
    final Object? payload = row['payload'];
    final String jump = payload is Map ? '${payload['jump'] ?? ''}'.trim() : '';
    if (jump.isNotEmpty) {
      _jumpByActionId(jump);
    } else {
      await _openTaskDetail(item);
    }
  }

  Future<void> _addSuggestedTaskByTitle(String title) async {
    final List<TaskSuggestion> pool = _dash?.suggestions ?? const <TaskSuggestion>[];
    TaskSuggestion? hit;
    for (final TaskSuggestion s in pool) {
      if (s.title == title) {
        hit = s;
        break;
      }
    }
    if (hit == null) return;
    try {
      await DatabaseService.insertTutorTask(
        planDate: DateTime.now(),
        kind: hit.action,
        title: hit.title,
        targetMinutes: hit.minutes,
        origin: 'auto',
        goalTag: hit.goalTag,
        payload: <String, Object?>{
          'reason': hit.reason,
          'jump': hit.action,
          'jumpArg': null,
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已加进今天')),
      );
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('加入失败:$e')),
      );
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 「换一批」：按当前真实数据重排今天（删旧未完成 auto；保留自建/已完成；
  /// 跨天旧任务照常结算；同一时间只跑一次由服务层并发保护兜底）。
  Future<void> _refreshPlan() async {
    final TutorDashboard? dash = _dash;
    final LearnerSnapshot? snap = _snapshot;
    if (dash == null || snap == null || _planBusy) return;
    final List<String> beforeOpen =
        _todayList().map((BriefToday t) => t.title).toList();
    setState(() => _planBusy = true);
    try {
      final TutorPlanOutcome out = await TutorDailyPlan.refreshTodayPlan(
        now: snap.now,
        source: dash.source,
      );
      if (!mounted) return;
      setState(() {
        _planBusy = false;
        _taskRows = out.todayTasks;
        _dash = TutorDailyPlan.withTodayTasks(dash, out.todayTasks);
      });
      final List<String> afterOpen =
          _todayList().map((BriefToday t) => t.title).toList();
      final bool same = beforeOpen.join('\u0000') == afterOpen.join('\u0000');
      if (out.inserted == 0 && out.deleted > 0) {
        _snack('已移除旧未完成 ${out.deleted} 条；当前数据下没有可排的新建议');
      } else if (same) {
        _snack('已按最新数据刷新：数据没变，今天的建议还是这批');
      } else {
        _snack('已换一批：新排 ${out.inserted} 条'
            '${out.deleted > 0 ? '（旧未完成 ${out.deleted} 条已移除）' : ''}');
      }
      WidgetService.sync();
    } catch (e) {
      if (!mounted) return;
      setState(() => _planBusy = false);
      _snack('换一批失败：$e');
    }
  }

  /// 「清空」：未完成（auto/custom）记为跳过（复盘可见），已完成保留；
  /// 今天不再自动回填；只有换一批 / 自己加一条才会重新有任务。
  Future<void> _clearPlan() async {
    final TutorDashboard? dash = _dash;
    final LearnerSnapshot? snap = _snapshot;
    if (dash == null || snap == null || _planBusy) return;
    final int openCount = _todayList().length;
    if (openCount == 0) return;
    final bool ok = await showRfConfirm(
      context,
      title: '清空今天的任务？',
      message: '未完成的 $openCount 条会记为「跳过」（复盘里看得到），已完成的保留；'
          '今天不会再自动排任务，想重排就点「换一批」或自己加一条。',
      confirmLabel: '清空',
      cancelLabel: '取消',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _planBusy = true);
    try {
      final TutorPlanOutcome out =
          await TutorDailyPlan.clearTodayPlan(now: snap.now);
      if (!mounted) return;
      setState(() {
        _planBusy = false;
        _taskRows = out.todayTasks;
        _dash = TutorDailyPlan.withTodayTasks(dash, out.todayTasks);
      });
      _snack(out.skipped > 0
          ? '已清空今天：${out.skipped} 条记为跳过（可在复盘里看）'
          : '今天没有未完成的任务');
      WidgetService.sync();
    } catch (e) {
      if (!mounted) return;
      setState(() => _planBusy = false);
      _snack('清空失败：$e');
    }
  }

  /// 自定义任务(用户说了算)
  Future<void> _addCustomTask() async {
    // v2.40 修：输入框 controller 归 `_AddCustomTaskDialog` 自己持有/释放 —— 旧实现
    // 在 `showDialog` 返回后立刻 dispose，退场动画还在 build TextField 就抛
    // "A TextEditingController was used after being disposed"，打断后面的刷新。
    final ({String title, int minutes})? result =
        await showDialog<({String title, int minutes})>(
      context: context,
      builder: (BuildContext ctx) => const _AddCustomTaskDialog(),
    );
    if (result == null || result.title.isEmpty || !mounted) return;
    try {
      await DatabaseService.insertTutorTask(
        planDate: DateTime.now(),
        kind: 'custom',
        title: result.title,
        targetMinutes: result.minutes.clamp(1, 600),
        origin: 'custom',
        status: 'pending',
      );
      if (!mounted) return;
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('添加失败:$e')),
      );
    }
  }

  Future<void> _saveSelf({
    String? goal,
    int? dailyMinutes,
    List<String>? interests,
  }) async {
    _model = await LearnerModelStore.saveSelfReported(
      base: _model,
      goal: goal,
      dailyMinutes: dailyMinutes,
      interests: interests,
    );
    if (!mounted) return;
    setState(() {});
    await _refresh();
  }

  // ── 渲染 ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const RfPage(
        title: '助理',
        back: false,
        scroll: false,
        body: RfLoading(label: '正在整理今天的事…'),
      );
    }
    final TutorDashboard? dash = _dash;
    final LearnerSnapshot? snap = _snapshot;
    if (dash == null || snap == null) {
      return RfPage(
        title: '助理',
        back: false,
        scroll: false,
        body: Center(
          child: RfErrorState(
            message: '诊断数据暂时读不到',
            onRetry: _refresh,
          ),
        ),
      );
    }

    final List<dynamic> logs = context.watch<StatsProvider>().dailyLogs;
    final Briefing b = TutorBriefing.build(
      dash,
      dailyLogs: logs.cast(),
      now: snap.now,
    );
    final List<BriefToday> today = _todayList();
    final int totalMinutes = _totalMinutes(today);
    final _EmptyToday empty = _emptyToday(today);
    final Map<String, num> metrics = dash.review.metrics;
    final int planned = (metrics['planned'] ?? 0).toInt();
    final int done = (metrics['done'] ?? 0).toInt();
    final List<String> pending = b.pendingDimensions;

    return RfPage(
      title: '助理',
      eyebrow: _dateEyebrow(snap.now, b.weekday),
      subtitle: snap.streakDays > 0 ? '连续 ${snap.streakDays} 天' : null,
      back: false,
      scroll: false,
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: V4Skin.of(context).accent,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: RfGap.page,
          children: <Widget>[
            // ── Hero:今天有 N 件事 · 约 M 分钟（每屏唯一主角卡）──
            RfHeroCard(
              eyebrow: '今天',
              title: today.isEmpty
                  ? empty.heroTitle
                  : '今天有 ${today.length} 件事 · 约 $totalMinutes 分钟',
              meta: today.isEmpty ? empty.heroMeta : b.lead,
              // v2.40：Hero 的建议句是给人看的完整一句（旧默认 maxLines:1 在 390dp 上
              // 被截成「…从下面任意一件小事开始，做…」，和任务标题被截同一类问题）。
              metaMaxLines: 2,
              trailingValue: b.dueWords > 0 ? '${b.dueWords}' : null,
              trailingLabel: b.dueWords > 0 ? '个到期词' : null,
            ),
            if (b.reminder != null) ...<Widget>[
              const SizedBox(height: RfGap.xs),
              RfNotice(text: b.reminder!),
            ],

            // ── 01 今天做什么:至多 5 条（自定义行：标题完整换行 / 理由 2 行）──
            // v2.40：段头右侧显眼「换一批」「清空」（清空有确认，未完成记跳过；
            // 今日计划走 TutorDailyPlan 同一服务，不在页面里自己插建议）。
            RfSectionTitle(
              index: '01',
              title: '今天做什么',
              action: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  RfSecondaryButton(
                    label: '换一批',
                    icon: Icons.refresh_rounded,
                    height: 34,
                    onPressed: _planBusy ? null : _refreshPlan,
                  ),
                  const SizedBox(width: 6),
                  RfSecondaryButton(
                    label: '清空',
                    icon: Icons.delete_sweep_outlined,
                    height: 34,
                    onPressed: _planBusy || today.isEmpty ? null : _clearPlan,
                  ),
                ],
              ),
            ),
            RfCard(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: today.isEmpty
                  ? RfEmptyState(
                      compact: true,
                      icon: empty.icon,
                      title: empty.stateTitle,
                      hint: empty.stateHint,
                      action: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          RfSecondaryButton(
                            label: '换一批',
                            icon: Icons.refresh_rounded,
                            height: 38,
                            onPressed: _planBusy ? null : _refreshPlan,
                          ),
                          const SizedBox(width: 8),
                          RfSecondaryButton(
                            label: '自己加一条',
                            icon: Icons.add_rounded,
                            height: 38,
                            onPressed: _addCustomTask,
                          ),
                        ],
                      ),
                    )
                  : Column(
                      children: <Widget>[
                        for (var i = 0; i < today.length; i++) ...<Widget>[
                          if (i > 0)
                            Divider(
                              height: 1,
                              thickness: 0.8,
                              color: RfGlass.hairline(V4Skin.of(context)),
                            ),
                          _taskRow(context, today[i], i),
                        ],
                      ],
                    ),
            ),

            // ── 02 复盘:1 行入口（近 7 天完成 X/Y）──
            const RfSectionTitle(index: '02', title: '复盘'),
            RfCard(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: RfListRow(
                title: '现状与复盘',
                subtitle: planned > 0
                    ? '近 7 天完成 $done/$planned 条 · 五维现状'
                    : '近 7 天还没有结算过的任务',
                icon: Icons.insights_rounded,
                tintIndex: 1,
                trailingText: '${dash.insights.length} 维',
                last: true,
                onTap: _openReview,
              ),
            ),

            // ── 画像缺口:缺什么问什么（有缺口才出现，选项点一下就存）──
            if (_model.missingFields.isNotEmpty) ...<Widget>[
              const RfSectionTitle(title: '补全画像'),
              RfCard(child: _buildGapBody()),
            ],

            // ── 03 更多:快捷全部收进来（不再与主任务平级并列）──
            const RfSectionTitle(index: '03', title: '更多'),
            RfCard(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Column(
                children: <Widget>[
                  RfListRow(
                    title: '词汇量速测',
                    subtitle: pending.isEmpty
                        ? '校准基线 · 约 5 分钟'
                        : '待测:${pending.join('、')}',
                    icon: Icons.speed_rounded,
                    tintIndex: 0,
                    trailingText: '约 5 分钟',
                    onTap: _openPlacement,
                  ),
                  RfListRow(
                    title: '学习访谈',
                    subtitle: (snap.model.extras['interview_at'] as String?) == null
                        ? '还没聊过 · 6 个问题 1 分钟'
                        : '目标 / 时长 / 题材，随时可改',
                    icon: Icons.record_voice_over_outlined,
                    tintIndex: 2,
                    onTap: _openInterview,
                  ),
                  RfListRow(
                    title: _lastChatLine.isEmpty ? '与 AI 聊聊' : '继续上次的对话',
                    subtitle: _lastChatLine.isEmpty
                        ? '聊卡点与计划，会记进长期记忆'
                        : _clip(_lastChatLine, 40),
                    icon: Icons.chat_bubble_outline_rounded,
                    tintIndex: 3,
                    onTap: () => _openChat(),
                  ),
                  RfListRow(
                    title: '学习偏好',
                    subtitle: _preferencesSubtitle(),
                    icon: Icons.tune_rounded,
                    tintIndex: 1,
                    onTap: _openPreferences,
                  ),
                  RfListRow(
                    title: '加一条自己的任务',
                    subtitle: '自己定标题与预计时长',
                    icon: Icons.add_task_rounded,
                    tintIndex: 0,
                    last: true,
                    onTap: _addCustomTask,
                  ),
                ],
              ),
            ),
            const SizedBox(height: RfGap.xs),
          ],
        ),
      ),
    );
  }

  /// 今天任务的一行（v2.40 自定义行，不再用单行截断的 `RfListRow`）。
  ///
  /// 用户 2026-12-16 下午：「『今天做什么』的显示也很烂，字体显示了一点点后面就
  /// 省略了，ui 利用率很低。」旧 `RfListRow` 标题/副标都 `maxLines: 1`，右侧还要
  /// 塞分钟 + 开始按钮 → 390dp 宽下标题只剩几个字。
  /// 现在：图标底座 + 标题**完整换行**（最多 3 行，长自定义标题才省略）+ 右侧
  /// 「开始/继续」；理由整行 2 行（不挤标题）；分钟/进行中另起一行贴在标题下。
  Widget _taskRow(BuildContext context, BriefToday item, int index) {
    final V4Skin s = V4Skin.of(context);
    final bool active = item.status == 'active';
    final int minutes = _minutesOfItem(item);
    final String reason = item.detail.trim();
    return RfTapScale(
      onTap: () => _openTaskDetail(item),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    gradient: RfGlass.tileGradient(s, index % 4),
                    borderRadius: BorderRadius.circular(RfRadius.tile),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    active
                        ? Icons.play_circle_outline_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 18,
                    color: s.ink,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.rowTitle(s).copyWith(
                      fontSize: 15.5,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                RfPillButton(
                  label: active ? '继续' : '开始',
                  icon: Icons.play_arrow_rounded,
                  onTap: () => _startToday(item),
                ),
              ],
            ),
            if (reason.isNotEmpty) ...[
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 44),
                child: Text(
                  reason,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.meta(s).copyWith(height: 1.5),
                ),
              ),
            ],
            if (minutes > 0 || active) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 44),
                child: Row(
                  children: <Widget>[
                    if (minutes > 0) ...<Widget>[
                      Icon(Icons.schedule_rounded, size: 13, color: s.inkFaint),
                      const SizedBox(width: 4),
                      Text('约 $minutes 分钟', style: RfType.meta(s)),
                    ],
                    if (minutes > 0 && active) const SizedBox(width: 10),
                    if (active)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: s.accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(RfRadius.pill),
                        ),
                        child: Text(
                          '进行中',
                          style: RfType.badge(s).copyWith(color: s.accent),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 画像缺口(缺什么问什么):选项点一下就存,不跳页。
  Widget _buildGapBody() {
    final List<String> missing = _model.missingFields;
    final bool needGoal = (_model.goal?.value ?? '').isEmpty;
    final bool needMinutes = (_model.dailyMinutes?.value ?? 0) <= 0;
    final bool needInterests =
        (_model.interests?.value ?? const <String>[]).isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '助理还缺 ${missing.length} 项：${missing.join(' · ')}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: RfType.meta(V4Skin.of(context)),
        ),
        if (needGoal) ...<Widget>[
          const SizedBox(height: RfGap.sm),
          Text('你想把英语用在哪', style: RfType.label(V4Skin.of(context))),
          const SizedBox(height: RfGap.xs),
          Wrap(
            spacing: RfGap.xs,
            runSpacing: RfGap.xs,
            children: <Widget>[
              for (final String g in LearnerProfile.goalOptions)
                RfPillButton(label: g, onTap: () => _saveSelf(goal: g)),
            ],
          ),
        ],
        if (needMinutes) ...<Widget>[
          const SizedBox(height: RfGap.sm),
          Text('每天能拿出多少时间', style: RfType.label(V4Skin.of(context))),
          const SizedBox(height: RfGap.xs),
          Wrap(
            spacing: RfGap.xs,
            runSpacing: RfGap.xs,
            children: <Widget>[
              for (final int m in const <int>[15, 30, 45, 60])
                RfPillButton(
                  label: '每天 $m 分钟',
                  onTap: () => _saveSelf(dailyMinutes: m),
                ),
            ],
          ),
        ],
        if (needInterests) ...<Widget>[
          const SizedBox(height: RfGap.sm),
          Text('想读什么题材', style: RfType.label(V4Skin.of(context))),
          const SizedBox(height: RfGap.xs),
          Wrap(
            spacing: RfGap.xs,
            runSpacing: RfGap.xs,
            children: <Widget>[
              for (final String i in LearnerProfile.interestOptions)
                RfPillButton(
                  label: i,
                  onTap: () {
                    final List<String> cur =
                        List<String>.from(_model.interests?.value ?? const <String>[]);
                    if (!cur.contains(i)) cur.add(i);
                    _saveSelf(interests: cur);
                  },
                ),
            ],
          ),
        ],
        if (!_model.hasVocabBaseline) ...<Widget>[
          const SizedBox(height: RfGap.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: RfTertiaryButton(
              label: '去做词汇量速测(约 5 分钟)',
              onPressed: _openPlacement,
            ),
          ),
        ],
      ],
    );
  }

  // ── 简报 → 展示模型 ────────────────────────────────────────────────

  /// 今天任务：只从**落库的今天任务**里取未完成（pending/active），最多 5 条。
  ///
  /// v2.40：不再在为空时退回 `b.today`（简报里的建议行）—— 清空后必须真的是空态，
  /// 不能一边写着"今天已清空"一边又把建议当任务摆出来；只有换一批/自己加一条才会
  /// 重新出现任务。已完成/已跳过/已过期不在今日列表显示（复盘里仍能看）。
  List<BriefToday> _todayList() {
    final List<BriefToday> out = <BriefToday>[];
    for (final Map<String, Object?> row in _taskRows) {
      final String status = _statusOf(row);
      if (status != 'pending' && status != 'active') continue;
      if (out.length >= 5) break;
      final Object? payload = row['payload'];
      final String reason = payload is Map ? '${payload['reason'] ?? ''}'.trim() : '';
      final int? minutes = row['target_minutes'] is num
          ? (row['target_minutes'] as num).toInt()
          : null;
      out.add(
        BriefToday(
          when: minutes == null ? _statusText(status) : '$minutes 分钟',
          title: '${row['title'] ?? ''}'.trim().isEmpty
              ? '（未命名任务）'
              : '${row['title']}',
          detail: reason,
          rawId: row['id'] is int ? row['id'] as int : null,
          status: status,
        ),
      );
    }
    return out;
  }

  /// 空列表时的口径（hero / 空态文案）：区分「清空过」「今天的都做完了」「还没排」。
  _EmptyToday _emptyToday(List<BriefToday> today) {
    if (today.isNotEmpty) return const _EmptyToday('', '', '', '', Icons.event_available_outlined);
    final bool hasSkipped =
        _taskRows.any((Map<String, Object?> r) => _statusOf(r) == 'skipped');
    final bool hasDone =
        _taskRows.any((Map<String, Object?> r) => _statusOf(r) == 'done');
    if (hasSkipped) {
      return const _EmptyToday(
        '今天已清空',
        '未完成的记为跳过（复盘里看得到）；点「换一批」重新排，或自己加一条。',
        '今天已清空',
        '不想做的已记为跳过，复盘里能看到；换一批或自己加一条才会重新有任务。',
        Icons.clear_all_rounded,
      );
    }
    if (hasDone) {
      return const _EmptyToday(
        '今天的任务已完成',
        '想加练就点「换一批」，或自己加一条。',
        '今天的任务已完成',
        '换一批会按当前数据重排；也可以自己加一条。',
        Icons.task_alt_rounded,
      );
    }
    return const _EmptyToday(
      '今天还没有排任务',
      '点「换一批」按当前数据排今天的任务，或自己加一条。',
      '今天还没有任务',
      '点「换一批」按当前数据排今天的任务，或自己加一条。',
      Icons.event_available_outlined,
    );
  }

  static String _statusOf(Map<String, Object?> row) =>
      '${row['status'] ?? (row['done_at'] != null ? 'done' : 'pending')}';

  static String _statusText(String status) => switch (status) {
        'done' => '已完成',
        'skipped' => '已跳过',
        'active' => '进行中',
        'suggestion' => '助理建议',
        _ => '待做',
      };

  static int _minutesOfItem(BriefToday item) {
    final RegExpMatch? m = RegExp(r'(\d+)\s*分钟').firstMatch(item.when);
    if (m == null) return 0;
    return int.tryParse(m.group(1) ?? '') ?? 0;
  }

  static int _totalMinutes(List<BriefToday> items) {
    var total = 0;
    for (final BriefToday t in items) {
      total += _minutesOfItem(t);
    }
    return total;
  }

  /// 页头 eyebrow:「12 月 13 日 · 周六」
  static String _dateEyebrow(DateTime at, String weekday) =>
      '${at.month} 月 ${at.day} 日 · $weekday';

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';

  String _preferencesSubtitle() {
    final List<String> topics = _model.blockedTopics;
    final List<String> keywords = _model.blockedKeywords;
    final int total = topics.length + keywords.length;
    if (total == 0) return '朗读音色 · 屏蔽题材与关键词';
    final String shown = <String>[...topics, ...keywords].take(3).join('、');
    return '已屏蔽:$shown${total > 3 ? ' 等 $total 项' : ''}';
  }
}

/// 「加一条自己的任务」弹窗：两个 `TextEditingController` 归弹窗自己持有，
/// 在它自己的 `dispose` 里释放（退场动画期间 TextField 还会再 build 一次）。
/// 关闭时回 `(title, minutes)`（取消回 null），由调用方落库后刷新。
class _AddCustomTaskDialog extends StatefulWidget {
  const _AddCustomTaskDialog();

  @override
  State<_AddCustomTaskDialog> createState() => _AddCustomTaskDialogState();
}

class _AddCustomTaskDialogState extends State<_AddCustomTaskDialog> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _minCtrl = TextEditingController(text: '15');

  @override
  void dispose() {
    _titleCtrl.dispose();
    _minCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final String title = _titleCtrl.text.trim();
    final int minutes = int.tryParse(_minCtrl.text.trim()) ?? 15;
    Navigator.of(context).pop((title: title, minutes: minutes));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('加一条自己的任务'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _titleCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '做什么',
              hintText: '例如:把昨天的作文重写一遍',
            ),
          ),
          const SizedBox(height: RfGap.xs),
          TextField(
            controller: _minCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '预计分钟'),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('加入今天'),
        ),
      ],
    );
  }
}

/// 今天没有未完成任务时的口径（hero 标题/说明 + 空态卡片文案/图标）。
class _EmptyToday {
  final String heroTitle;
  final String heroMeta;
  final String stateTitle;
  final String stateHint;
  final IconData icon;

  const _EmptyToday(
    this.heroTitle,
    this.heroMeta,
    this.stateTitle,
    this.stateHint,
    this.icon,
  );
}

/// 复盘跳转的中间壳:首页已经持有 dashboard,但跳转是从语义 id 触发的,
/// 这里用 StatefulWidget 包一层保证能拿到最新 dashboard —— 传 null 时自己加载。
class _ReviewEntryPoint extends StatefulWidget {
  const _ReviewEntryPoint();

  @override
  State<_ReviewEntryPoint> createState() => _ReviewEntryPointState();
}

class _ReviewEntryPointState extends State<_ReviewEntryPoint> {
  TutorDashboard? _dash;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final TutorDashboard dash = await TutorSnapshotService.load();
      // 复盘入口也走同一套每日计划（首进今天自动排一次 / 跨天旧任务结算）
      final TutorPlanOutcome plan = await TutorDailyPlan.ensureTodayPlan(
        now: dash.snapshot.now,
        source: dash.source,
      );
      final TutorDashboard merged =
          TutorDailyPlan.withTodayTasks(dash, plan.todayTasks);
      if (!mounted) return;
      setState(() {
        _dash = merged;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final TutorDashboard? dash = _dash;
    if (_loading) {
      return const RfPage(
        title: '复盘',
        scroll: false,
        body: RfLoading(label: '正在汇总复盘数据…'),
      );
    }
    if (dash == null) {
      return RfPage(
        title: '复盘',
        scroll: false,
        body: Center(
          child: RfErrorState(message: _error ?? '复盘数据读不到', onRetry: _load),
        ),
      );
    }
    return TutorReviewScreen(dashboard: dash, onChanged: _load);
  }
}
