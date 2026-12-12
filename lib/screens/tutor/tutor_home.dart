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

      // 今日任务:没有就按五维建议落库一次(每天一份,不覆盖已有)
      List<Map<String, Object?>> rows = dash.todayTasks;
      if (rows.isEmpty && dash.suggestions.isNotEmpty) {
        for (final TaskSuggestion s in dash.suggestions) {
          await DatabaseService.insertTutorTask(
            planDate: snap.now,
            kind: s.action,
            title: s.title,
            targetMinutes: s.minutes,
            origin: 'auto',
            goalTag: s.goalTag,
            payload: <String, Object?>{
              'reason': s.reason,
              'jump': s.action,
              'jumpArg': null,
            },
          );
        }
        rows = await DatabaseService.listTutorTasks(
          planDate: _dateKey(snap.now),
          limit: 30,
        );
      }

      final List<Map<String, Object?>> msgs =
          await DatabaseService.getTutorMessages(limit: 20);
      if (!mounted) return;
      setState(() {
        _dash = dash;
        _snapshot = snap;
        _taskRows = rows;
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

  static String _dateKey(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)}';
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

  /// 自定义任务(用户说了算)
  Future<void> _addCustomTask() async {
    final TextEditingController titleCtrl = TextEditingController();
    final TextEditingController minCtrl = TextEditingController(text: '15');
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('加一条自己的任务'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: titleCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '做什么',
                hintText: '例如:把昨天的作文重写一遍',
              ),
            ),
            const SizedBox(height: RfGap.xs),
            TextField(
              controller: minCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '预计分钟'),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('加入今天'),
          ),
        ],
      ),
    );
    final String title = titleCtrl.text.trim();
    final int minutes = int.tryParse(minCtrl.text.trim()) ?? 15;
    titleCtrl.dispose();
    minCtrl.dispose();
    if (ok != true || title.isEmpty) return;
    try {
      await DatabaseService.insertTutorTask(
        planDate: DateTime.now(),
        kind: 'custom',
        title: title,
        targetMinutes: minutes.clamp(1, 600),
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
    final List<BriefToday> today = _todayList(b);
    final int totalMinutes = _totalMinutes(today);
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
                  ? '今天还没有排任务'
                  : '今天有 ${today.length} 件事 · 约 $totalMinutes 分钟',
              meta: today.isEmpty
                  ? (b.dueWords > 0
                      ? '有 ${b.dueWords} 个到期词，先清一件。'
                      : '在「更多」里加一条自己的任务，或先做一次速测。')
                  : b.lead,
              trailingValue: b.dueWords > 0 ? '${b.dueWords}' : null,
              trailingLabel: b.dueWords > 0 ? '个到期词' : null,
            ),
            if (b.reminder != null) ...<Widget>[
              const SizedBox(height: RfGap.xs),
              RfNotice(text: b.reminder!),
            ],

            // ── 01 今天做什么:3~5 条（标题 / 时长 / 开始）──
            const RfSectionTitle(index: '01', title: '今天做什么'),
            RfCard(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: today.isEmpty
                  ? RfEmptyState(
                      compact: true,
                      icon: Icons.event_available_outlined,
                      title: '今天还没有任务',
                      hint: '助理还没排建议；也可以自己加一条。',
                      action: RfSecondaryButton(
                        label: '自己加一条',
                        onPressed: _addCustomTask,
                      ),
                    )
                  : Column(
                      children: <Widget>[
                        for (var i = 0; i < today.length; i++)
                          _taskRow(today[i], i, today.length),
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

  /// 今天任务的一行:标题 / 副标(依据) / 时长 / 开始。
  Widget _taskRow(BriefToday item, int index, int total) {
    return RfListRow(
      title: item.title,
      subtitle: item.detail.isEmpty ? _statusText(item.status) : item.detail,
      icon: _iconOf(item.status),
      tintIndex: index % 4,
      trailingText: _minutesOfItem(item) > 0 ? '${_minutesOfItem(item)} 分钟' : null,
      trailing: RfPillButton(
        label: item.status == 'active' ? '继续' : (item.rawId == null ? '加进今天' : '开始'),
        icon: item.rawId == null ? Icons.add_rounded : Icons.play_arrow_rounded,
        onTap: () => _startToday(item),
      ),
      showChevron: false,
      last: index == total - 1,
      onTap: () => _openTaskDetail(item),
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

  /// 今天任务:优先取落库任务(最多 5 条),一条都没有时退回简报里的建议。
  ///
  /// 简报侧 `Briefing.today` 只保留 3 条(它服务"一句话标题"),首页列表要
  /// 3~5 条,所以这里按同一份 `todayTasks` 重新取、不查库。
  List<BriefToday> _todayList(Briefing b) {
    final List<BriefToday> out = <BriefToday>[];
    for (final Map<String, Object?> row in _taskRows) {
      final String status = _statusOf(row);
      if (status == 'done' || status == 'skipped') continue;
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
    return out.isEmpty ? b.today : out;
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

  static IconData _iconOf(String status) => switch (status) {
        'active' => Icons.play_circle_outline_rounded,
        'suggestion' => Icons.lightbulb_outline_rounded,
        _ => Icons.radio_button_unchecked_rounded,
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
      if (!mounted) return;
      setState(() {
        _dash = dash;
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
