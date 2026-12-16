import 'package:flutter/material.dart';

import '../../config/design_tokens.dart';
import '../../models/learning_record.dart';
import '../../services/tutor_daily_plan_store.dart';
import '../../services/tutor_insights.dart';
import '../../services/tutor_snapshot.dart';
import '../../widgets/dash_kit.dart';
import '../../widgets/graphics/graphics.dart';
import '../../widgets/rf/rf.dart';
import '../review/review_screen.dart';
import 'placement_test_screen.dart';
import 'tutor_task_detail_screen.dart';

/// 助理 ·「现状分析与复盘」页(A 诊断台语言)。
///
/// 为什么要独立成页:以前五维现状是首页 5 张卡、复盘是首页一张卡 ——
/// 用户"点不进去",也没法看明细。这一页把三件事放在一起:
/// 1. 五维现状(每个维度:值 + 依据 + 一条状态细条,没测到就写「待测」);
/// 2. 近 7 天计划 vs 实际(KPI 带 + 7 天柱 + 完成率环);
/// 3. 复盘结论(数据层 `TutorReview.lines` 原样呈现,页面不自己造句);
/// 4. 今天任务明细(点进 [TutorTaskDetailScreen] 做开始/完成/跳过/编辑)。
class TutorReviewScreen extends StatefulWidget {
  const TutorReviewScreen({
    super.key,
    required this.dashboard,
    this.dailyLogs,
    this.onChanged,
  });

  /// 首页已经组装好的数据(避免二次查库)
  final TutorDashboard dashboard;

  /// 近 7 天日志(可选;来自 StatsProvider,用于画柱状)
  final List<LearningRecord>? dailyLogs;

  /// 任何任务状态变化后通知外层刷新
  final Future<void> Function()? onChanged;

  @override
  State<TutorReviewScreen> createState() => _TutorReviewScreenState();
}

class _TutorReviewScreenState extends State<TutorReviewScreen> {
  late TutorDashboard _dash = widget.dashboard;
  late List<Map<String, Object?>> _tasks =
      _sortedTasks(widget.dashboard.todayTasks);

  /// 「换一批 / 清空」进行中（按钮置灰 + 服务层并发保护）
  bool _planBusy = false;

  /// 今天的任务按落库时间线排（与首页一致；snapshot 的 listTutorTasks 按
  /// plan_date DESC，会把后加的自建任务排到最前，同一批数据两种顺序会打架）。
  static List<Map<String, Object?>> _sortedTasks(
    Iterable<Map<String, Object?>> rows,
  ) {
    final List<Map<String, Object?>> out = List<Map<String, Object?>>.of(rows);
    out.sort((Map<String, Object?> a, Map<String, Object?> b) {
      final int byAt = '${a['created_at'] ?? ''}'.compareTo('${b['created_at'] ?? ''}');
      if (byAt != 0) return byAt;
      final int ia = a['id'] is int ? a['id']! as int : 0;
      final int ib = b['id'] is int ? b['id']! as int : 0;
      return ia.compareTo(ib);
    });
    return out;
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// 静默重载：先走每日计划（跨天结算 / 首进今天排一次），再读 dashboard，
  /// 这样 KPI/复盘结论/今天的任务都是结算后的同一份事实。
  Future<void> _reload() async {
    try {
      final DateTime at = DateTime.now();
      await TutorDailyPlan.ensureTodayPlan(now: at, source: _dash.source);
      final TutorDashboard next = await TutorSnapshotService.load(now: at);
      if (!mounted) return;
      setState(() {
        _dash = next;
        _tasks = _sortedTasks(next.todayTasks);
        _planBusy = false;
      });
    } catch (_) {
      // 刷新失败保留旧数据(页面不至于变空)
      if (mounted) setState(() => _planBusy = false);
    }
    await widget.onChanged?.call();
  }

  /// 「换一批」：删今天未完成 auto、保留自建/已完成；按当前数据重排（≤5 条）。
  Future<void> _refreshPlan() async {
    if (_planBusy) return;
    setState(() => _planBusy = true);
    try {
      final TutorPlanOutcome out = await TutorDailyPlan.refreshTodayPlan(
        now: DateTime.now(),
        source: _dash.source,
      );
      if (!mounted) return;
      await _reload();
      if (!mounted) return;
      if (out.inserted == 0 && out.deleted > 0) {
        _snack('已移除旧未完成 ${out.deleted} 条；当前数据下没有可排的新建议');
      } else if (out.inserted > 0) {
        _snack('已换一批：新排 ${out.inserted} 条'
            '${out.deleted > 0 ? '（旧未完成 ${out.deleted} 条已移除）' : ''}');
      } else {
        _snack('已按最新数据刷新：数据没变，今天的建议还是这批');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _planBusy = false);
      _snack('换一批失败：$e');
    }
  }

  /// 「清空」：今天未完成（auto/custom）记为跳过（复盘可见），已完成保留；
  /// 今天不再自动回填（与首页同一服务、同一确认口径）。
  Future<void> _clearPlan() async {
    if (_planBusy) return;
    final int openCount =
        _tasks.where((Map<String, Object?> r) => isOpenTutorTaskRow(r)).length;
    if (openCount == 0) return;
    final bool ok = await showRfConfirm(
      context,
      title: '清空今天的任务？',
      message: '未完成的 $openCount 条会记为「跳过」（复盘里看得到），已完成的保留；'
          '今天不会再自动排任务，想重排就点「换一批」或回首页自己加一条。',
      confirmLabel: '清空',
      cancelLabel: '取消',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _planBusy = true);
    try {
      final TutorPlanOutcome out =
          await TutorDailyPlan.clearTodayPlan(now: DateTime.now());
      if (!mounted) return;
      await _reload();
      if (!mounted) return;
      _snack(out.skipped > 0
          ? '已清空今天：${out.skipped} 条记为跳过（复盘可查）'
          : '今天没有未完成的任务');
    } catch (e) {
      if (!mounted) return;
      setState(() => _planBusy = false);
      _snack('清空失败：$e');
    }
  }

  Future<void> _openTask(Map<String, Object?> row) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TutorTaskDetailScreen(row: row, onChanged: _reload),
      ),
    );
    if (!mounted) return;
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final DashTheme d = DashTheme.of(context);
    final TutorReview review = _dash.review;
    final Map<String, num> m = review.metrics;
    final int planned = (m['planned'] ?? 0).toInt();
    final int done = (m['done'] ?? 0).toInt();
    final int settled = (m['settled'] ?? 0).toInt();
    final double? rate = m['completionRate']?.toDouble();
    final List<LearningRecord> logs = widget.dailyLogs ?? const <LearningRecord>[];
    final List<double> weekBars = _last7(logs, _dash.snapshot.now);

    return RfPage(
      title: '现状与复盘',
      scroll: false,
      body: RefreshIndicator(
        onRefresh: _reload,
        color: d.accent,
        child: ListView(
          padding: Insets.page,
          children: <Widget>[
            DashKpiBand(
              items: <DashKpi>[
                DashKpi(label: '本周计划', value: '$planned', unit: '条'),
                DashKpi(label: '已完成', value: '$done', unit: '条', color: d.good),
                DashKpi(
                  label: '完成率',
                  value: rate == null ? '待测' : '${(rate * 100).round()}',
                  unit: rate == null ? '' : '%',
                  color: rate == null
                      ? d.inkFaint
                      : (rate >= 0.8 ? d.good : (rate < 0.5 ? d.warn : d.accent)),
                  size: rate == null ? 16 : 22,
                ),
              ],
            ),
            const SizedBox(height: Gap.sm),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '近 7 天 · 已完成 $done / 已结算 $settled',
                    style: AppFont.metaStyle.copyWith(
                      fontSize: 12.5,
                      color: d.inkFaint,
                    ),
                  ),
                ),
                if (settled > 0)
                  Text(
                    '跳过 ${(m['skipped'] ?? 0).toInt()} 条',
                    style: AppFont.metaStyle.copyWith(
                      fontSize: 12.5,
                      color: d.inkFaint,
                    ),
                  ),
              ],
            ),

            // ── 01 五维现状 ──
            const DashSectionTitle(index: '01', title: '五维现状'),
            DashCard(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Column(
                children: <Widget>[
                  if (_dash.insights.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        '先做一次速测,或收几个词。',
                        style: AppFont.bodyStyle.copyWith(
                          fontSize: 12,
                          height: 1.6,
                          color: d.inkSoft,
                        ),
                      ),
                    )
                  else
                    for (var i = 0; i < _dash.insights.length; i++) ...<Widget>[
                      if (i > 0)
                        Divider(height: 1, thickness: 0.8, color: d.line),
                      _insightRow(context, d, _dash.insights[i]),
                    ],
                ],
              ),
            ),

            // ── 02 近 7 天 ──
            const DashSectionTitle(index: '02', title: '近 7 天学习节奏'),
            DashCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        '每日活动量',
                        style: AppFont.headingStyle.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: d.ink,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        weekBars.fold<double>(0, (double a, double b) => a + b) > 0
                            ? '合计 ${weekBars.fold<double>(0, (double a, double b) => a + b).round()}'
                            : '暂无记录',
                        style: AppFont.metaStyle.copyWith(
                          fontSize: 12.5,
                          color: d.inkFaint,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Gap.sm),
                  if (weekBars.fold<double>(0, (double a, double b) => a + b) <= 0)
                    Text(
                      '这 7 天没有记录。',
                      style: AppFont.bodyStyle.copyWith(
                        fontSize: 12,
                        height: 1.6,
                        color: d.inkSoft,
                      ),
                    )
                  else
                    SparkBars(
                      values: weekBars,
                      height: 56,
                      semanticLabel: '近 7 天每日活动量',
                    ),
                  const SizedBox(height: Gap.sm),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _kv(d, '计划投入', review.metrics['plannedMinutes'] == null
                            ? '未记录'
                            : '${review.metrics['plannedMinutes']!.round()} 分钟'),
                      ),
                      Expanded(
                        child: _kv(d, '实际投入', review.metrics['actualMinutes'] == null
                            ? '未记录'
                            : '${review.metrics['actualMinutes']!.round()} 分钟'),
                      ),
                      Expanded(
                        child: _kv(d, '输出练习', review.metrics['outputCount'] == null
                            ? '未记录'
                            : '${review.metrics['outputCount']!.round()} 次'),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // ── 03 复盘结论 ──
            const DashSectionTitle(index: '03', title: '复盘结论'),
            DashCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (review.lines.isEmpty)
                    Text(
                      '还没有完成记录。',
                      style: AppFont.bodyStyle.copyWith(
                        fontSize: 12,
                        height: 1.6,
                        color: d.inkSoft,
                      ),
                    )
                  else
                    for (var i = 0; i < review.lines.length; i++)
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '${i + 1}'.padLeft(2, '0'),
                              style: AppFont.tagStyle.copyWith(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: d.accent,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                review.lines[i],
                                style: AppFont.bodyStyle.copyWith(
                                  fontSize: 12.5,
                                  height: 1.7,
                                  color: d.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),

            // ── 04 今天任务（同一批数据；与首页同一服务：换一批 / 清空）──
            _todaySectionHead(d),
            DashCard(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Column(
                children: <Widget>[
                  if (_tasks.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        _emptyTodayText(),
                        style: AppFont.bodyStyle.copyWith(
                          fontSize: 12,
                          height: 1.6,
                          color: d.inkSoft,
                        ),
                      ),
                    )
                  else
                    for (var i = 0; i < _tasks.length; i++) ...<Widget>[
                      if (i > 0) Divider(height: 1, thickness: 0.8, color: d.line),
                      _taskRow(context, d, _tasks[i]),
                    ],
                ],
              ),
            ),
            const SizedBox(height: Gap.xl),
          ],
        ),
      ),
    );
  }

  /// 04 今天的任务 · 段头（带显眼的「换一批 / 清空」，与首页同一服务同一口径）。
  Widget _todaySectionHead(DashTheme d) {
    final bool hasOpen =
        _tasks.any((Map<String, Object?> r) => isOpenTutorTaskRow(r));
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Row(
        children: <Widget>[
          Text(
            '04',
            style: AppFont.tagStyle.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: d.accent,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '今天的任务',
            style: AppFont.headingStyle.copyWith(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: d.ink,
            ),
          ),
          const Spacer(),
          RfSecondaryButton(
            label: '换一批',
            icon: Icons.refresh_rounded,
            height: 32,
            onPressed: _planBusy ? null : _refreshPlan,
          ),
          const SizedBox(width: 6),
          RfSecondaryButton(
            label: '清空',
            icon: Icons.delete_sweep_outlined,
            height: 32,
            onPressed: _planBusy || !hasOpen ? null : _clearPlan,
          ),
        ],
      ),
    );
  }

  /// 复盘页空态文案：区分清空过 / 都做完了 / 还没排（与首页口径一致）。
  String _emptyTodayText() {
    final bool hasSkipped =
        _tasks.any((Map<String, Object?> r) => '${r['status'] ?? ''}' == 'skipped');
    final bool hasDone =
        _tasks.any((Map<String, Object?> r) => '${r['status'] ?? ''}' == 'done');
    if (hasSkipped) {
      return '今天已清空（未完成的记为跳过）；点「换一批」重新排，或回首页自己加一条。';
    }
    if (hasDone) {
      return '今天的任务都完成了；想加练点「换一批」，或回首页自己加一条。';
    }
    return '今天还没有任务；点「换一批」按当前数据排今天的任务，或回首页自己加一条。';
  }

  Widget _insightRow(BuildContext context, DashTheme d, TutorInsight insight) {
    final String label = TutorDimensions.labelOf(insight.dimension);
    final Color c = dashSeverityColor(context, insight.severity);
    // 条长只是 severity 的视觉编码(不是编出来的指标):越满越稳
    final double ratio = switch (insight.severity) {
      0 => 0.92,
      1 => 0.55,
      _ => 0.28,
    };
    if (!insight.measured) {
      return DashMetricRow(
        label: label,
        value: '待测',
        measured: false,
        evidence: insight.evidence.isEmpty
            ? '先做速测或相关练习。'
            : insight.evidence,
        onTap: insight.actionJump == null
            ? null
            : () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const PlacementTestScreen(full: false),
                  ),
                ),
      );
    }
    return DashMetricRow(
      label: label,
      value: insight.valueText.isEmpty ? '—' : insight.valueText,
      evidence: insight.title,
      ratio: ratio,
      color: c,
      onTap: insight.actionLabel == null || insight.actionJump == null
          ? null
          : () => _onInsightAction(insight),
    );
  }

  void _onInsightAction(TutorInsight insight) {
    final String? jump = insight.actionJump;
    if (jump == null) return;
    switch (jump) {
      case TutorActionJumps.placement:
        Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const PlacementTestScreen(full: false)),
        );
      case TutorActionJumps.review:
        Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const ReviewScreen()),
        );
      default:
        break;
    }
  }

  Widget _taskRow(BuildContext context, DashTheme d, Map<String, Object?> row) {
    final Object? payload = row['payload'];
    final String reason = payload is Map ? '${payload['reason'] ?? ''}'.trim() : '';
    final Object? min = row['target_minutes'];
    final String status = '${row['status'] ?? (row['done_at'] != null ? 'done' : 'pending')}';
    final String statusLabel = switch (status) {
      'done' => '已完成',
      'skipped' => '已跳过',
      'active' => '进行中',
      _ => '待做',
    };
    final String subtitle = <String>[
      if (min != null) '$min 分钟',
      if (reason.isNotEmpty) reason,
    ].join(' · ');
    return DashListRow(
      title: '${row['title'] ?? '（未命名任务）'}',
      subtitle: subtitle.isEmpty ? '点击看详情与操作' : subtitle,
      trailingText: statusLabel,
      onTap: () => _openTask(row),
    );
  }

  Widget _kv(DashTheme d, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          value,
          style: AppFont.bodyStyle.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: d.ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: AppFont.metaStyle.copyWith(fontSize: 12, color: d.inkFaint),
        ),
      ],
    );
  }

  static List<double> _last7(List<LearningRecord> logs, DateTime at) {
    final Map<String, double> byDay = <String, double>{};
    for (final LearningRecord r in logs) {
      final String key = '${r.date.year}-${r.date.month}-${r.date.day}';
      byDay[key] = (byDay[key] ?? 0) + r.totalActivity.toDouble();
    }
    final List<double> out = <double>[];
    for (var i = 6; i >= 0; i--) {
      final DateTime day = at.subtract(Duration(days: i));
      out.add(byDay['${day.year}-${day.month}-${day.day}'] ?? 0);
    }
    return out;
  }
}
