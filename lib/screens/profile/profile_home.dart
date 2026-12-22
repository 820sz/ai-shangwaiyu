import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';

import '../../config/constants.dart';
import '../../config/v4_theme.dart';
import '../../models/learner_model.dart';
import '../../providers/bookmark_provider.dart';
import '../../providers/stats_provider.dart';
import '../../providers/vocab_provider.dart';
import '../../services/api_endpoint.dart';
import '../../services/database.dart';
import '../../services/doubao_api.dart';
import '../../services/learner_context.dart';
import '../../services/learner_model_store.dart';
import '../../services/material_source.dart';
import '../../services/material_source_status.dart';
import '../../services/tutor_briefing.dart';
import '../../services/translation_diagnostics.dart';
import '../../services/update_service.dart';
import '../../services/widget_service.dart';
import '../../utils/crash_logger.dart';
import '../../widgets/big_fish_mascot.dart';
import '../../widgets/profile_name_card.dart';
import '../../widgets/rf/rf.dart';
import '../../widgets/update_dialog.dart';
import '../input/learner_preferences_screen.dart';
import '../review/review_screen.dart';
import '../tutor/placement_test_screen.dart';
import '../writing/writing_logs_screen.dart';
import 'about_screen.dart';
import 'api_settings.dart';
import 'appearance_screen.dart';
import 'backup_screen.dart';
import 'bookmarks_screen.dart';
import 'error_archive_screen.dart';
import 'stats_page.dart';
import 'vocab_list.dart';
import 'weekly_report_screen.dart';
import 'widget_settings_screen.dart';

/// 「我的」首页（v2.32 IA 收敛版）。
///
/// 定位：**数据页**，与「助理」的今日简报明确区分——
/// 助理回答"今天做什么"，我的回答"我积累了多少、数据在哪看"。
/// 所以页头不用 `BriefDateHead`（那是助理的刊头），改成 [RfPage] 数据型页头：
/// 日期做 eyebrow、状态数字做 subtitle。
///
/// 入口从旧版「9 个并列入口 + 3 张关于卡」收敛成 3 组（设计系统 §3.3）：
/// 1. Hero 学习概览（本周 X 点 / 连续 N 天 / 词汇量 + 近 7 天柱）
/// 2. 名片（1 张卡，点开编辑）
/// 3. 数据（统计 / 周报 / 错误档案 / 写译记录）+ 内容（生词本 / 收藏 / 复习 / 词汇量测试）
///    + 设置（API / 学习偏好 / 外观 / 备份 / 小组件 / 关于与更新）
///
/// 数据全部来自现有 Provider 与 Hive：`StatsProvider` / `BookmarkProvider` /
/// `LearnerModelStore` / 错误档案条数 / 写译记录条数；没有的数据不假装有。
class ProfileHomeScreen extends StatefulWidget {
  const ProfileHomeScreen({super.key});

  @override
  State<ProfileHomeScreen> createState() => _ProfileHomeScreenState();
}

class _ProfileHomeScreenState extends State<ProfileHomeScreen> {
  /// 学习者模型:词汇量基线/屏蔽偏好(同步读 Hive,不阻塞首帧)
  LearnerModel _learnerModel = LearnerModel();

  /// 待处理的错误类数(错误档案入口副标题)
  int _activeErrorKinds = 0;

  /// 写译记录篇数(这个入口以前在「我的」里根本没有)
  int _writingLogCount = 0;

  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadAll();
    });
  }

  Future<void> _loadAll() async {
    _learnerModel = LearnerModelStore.load();
    try {
      final List<Map<String, Object?>> errors =
          await DatabaseService.getErrorTags(status: 'active');
      if (!mounted) return;
      setState(() => _activeErrorKinds = errors.length);
    } catch (_) {
      // 读不到就退回中性副标题,不影响首页
    }
    try {
      final List<dynamic> logs = await DatabaseService.getWritingLogs(limit: 200);
      if (!mounted) return;
      setState(() => _writingLogCount = logs.length);
    } catch (_) {
      // 同上:写译记录读失败只是少一个数字
    }
    if (!mounted) return;
    await Future.wait(<Future<void>>[
      context.read<StatsProvider>().loadStats(),
      context.read<VocabProvider>().loadVocabularies(),
      context.read<BookmarkProvider>().load(),
    ]);
    if (!mounted) return;
    setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final StatsProvider stats = context.watch<StatsProvider>();
    final BookmarkProvider bookmarks = context.watch<BookmarkProvider>();
    final V4Skin s = V4Skin.of(context);

    if (_loading) {
      return const RfPage(
        back: false,
        eyebrow: '我的 · PROFILE',
        title: '我的',
        body: RfLoading(label: '正在准备你的数据…'),
      );
    }

    final MineBriefing b = MineBriefing.build(
      totalVocab: stats.totalVocab,
      streakDays: stats.streakDays,
      totalExercises: stats.totalExercises,
      dailyLogs: stats.dailyLogs,
      activeErrorKinds: _activeErrorKinds,
      writingLogCount: _writingLogCount,
      cefr: _learnerModel.cefr?.value,
      vocabEstimate: _learnerModel.vocabEstimate?.value,
      vocabLow: _learnerModel.vocabLow,
      vocabHigh: _learnerModel.vocabHigh,
    );
    final int bookmarkCount = bookmarks.items.length;

    return RfPage(
      back: false,
      eyebrow: '${b.dateBig} · ${b.weekday}',
      title: '我的',
      subtitle: _headerSubtitle(stats),
      scroll: false,
      body: RefreshIndicator(
        onRefresh: _loadAll,
        color: s.accent,
        child: ListView(
          padding: RfGap.page,
          physics: const AlwaysScrollableScrollPhysics(),
          children: <Widget>[
            // ── Hero：学习概览（全屏唯一一张渐变主角卡）──
            RfHeroCard(
              eyebrow: '学习概览 · 本周',
              title: b.headline,
              meta: b.gaps.isEmpty ? null : '还缺：${b.gaps.join('、')}',
              bottom: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      _HeroStat(
                        value: '${b.weekBarsTotal}',
                        label: '本周点',
                      ),
                      _HeroStat(
                        value: '${b.streakDays}',
                        label: '连续天',
                      ),
                      _HeroStat(
                        value: _vocabMetric(),
                        label: '词汇量',
                      ),
                    ],
                  ),
                  const SizedBox(height: RfGap.sm),
                  _WeekBars(values: b.weekBars, total: b.weekBarsTotal),
                ],
              ),
            ),

            // ── 名片：1 张卡，点开编辑（原有头像/背景/签名能力不变）──
            const SizedBox(height: RfGap.md),
            ProfileNameCard(vocabCount: stats.totalVocab),

            // ── 01 数据 ──
            const RfSectionTitle(
              index: '01',
              title: '数据',
              action: BigFishSectionPeek(height: 34),
            ),
            _group(<Widget>[
              RfListRow(
                icon: Icons.insights_rounded,
                tintIndex: 0,
                title: '学习统计',
                subtitle: '趋势 / 热力图 / 月度',
                trailingText: stats.totalExercises > 0
                    ? '累计 ${stats.totalExercises} 次'
                    : null,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const StatsPageScreen()),
                ),
              ),
              RfListRow(
                icon: Icons.calendar_view_week_rounded,
                tintIndex: 1,
                title: '本周报告',
                subtitle: '本周做了什么 · 下周改什么',
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const WeeklyReportScreen(),
                    ),
                  );
                  if (mounted) await _loadAll();
                },
              ),
              RfListRow(
                icon: Icons.fact_check_outlined,
                tintIndex: 2,
                title: '错误档案',
                subtitle: _activeErrorKinds > 0
                    ? '待处理 $_activeErrorKinds 类'
                    : '写译 / 测验 / 复习错题',
                trailingText:
                    _activeErrorKinds > 0 ? '$_activeErrorKinds 类' : null,
                onTap: _openErrorArchive,
              ),
              RfListRow(
                icon: Icons.edit_note_rounded,
                tintIndex: 3,
                title: '写译记录',
                subtitle: _writingLogCount > 0
                    ? '$_writingLogCount 篇 · 按日期归档'
                    : '按日期归档的写译记录',
                trailingText: _writingLogCount > 0 ? '$_writingLogCount 篇' : null,
                last: true,
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const WritingLogsScreen(),
                    ),
                  );
                  if (mounted) await _loadAll();
                },
              ),
            ]),

            // ── 02 内容 ──
            const RfSectionTitle(index: '02', title: '内容'),
            _group(<Widget>[
              RfListRow(
                icon: Icons.menu_book_rounded,
                tintIndex: 1,
                title: '我的生词本',
                subtitle: '生词 / 短语 / 句子',
                trailingText: '${stats.totalVocab} 词',
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const VocabListScreen()),
                  );
                  if (mounted) await _loadAll();
                },
              ),
              RfListRow(
                icon: Icons.bookmark_rounded,
                tintIndex: 2,
                title: '收藏夹',
                subtitle: '洞见与好句',
                trailingText: '$bookmarkCount 条',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const BookmarksScreen()),
                ),
              ),
              RfListRow(
                icon: Icons.style_rounded,
                tintIndex: 0,
                title: '复习模式',
                subtitle: '按记忆强度排期抽认',
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const ReviewScreen()),
                  );
                  if (mounted) await _loadAll();
                },
              ),
              RfListRow(
                icon: Icons.speed_rounded,
                tintIndex: 3,
                title: '词汇量测试',
                subtitle: '区间估计 · 约 5 分钟 · 可重测',
                last: true,
                onTap: _pickPlacement,
              ),
            ]),

            // ── 03 设置 ──
            const RfSectionTitle(index: '03', title: '设置'),
            _group(<Widget>[
              RfListRow(
                icon: Icons.key_rounded,
                tintIndex: 3,
                title: 'API 设置',
                subtitle: 'Key / 模型 / 翻译槽位',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const ApiSettingsScreen()),
                ),
              ),
              RfListRow(
                icon: Icons.tune_rounded,
                tintIndex: 0,
                title: '学习偏好',
                subtitle: _preferencesSubtitle(),
                onTap: _openPreferences,
              ),
              RfListRow(
                icon: Icons.palette_outlined,
                tintIndex: 1,
                title: '外观',
                subtitle: '主题 · 开屏文案',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const AppearanceScreen(),
                  ),
                ),
              ),
              RfListRow(
                icon: Icons.cloud_upload_outlined,
                tintIndex: 2,
                title: '备份与导出',
                subtitle: '备份 / CSV / Anki 包',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const BackupScreen()),
                ),
              ),
              RfListRow(
                icon: Icons.widgets_outlined,
                tintIndex: 0,
                title: '桌面小组件',
                subtitle: '任务与待复习数',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const WidgetSettingsScreen(),
                  ),
                ),
              ),
              RfListRow(
                icon: Icons.info_outline_rounded,
                tintIndex: 1,
                title: '关于与更新',
                subtitle: '版本 / 更新 / 开源许可',
                last: true,
                onTap: _openAbout,
              ),
            ]),
            const SizedBox(height: RfGap.xl),
          ],
        ),
      ),
    );
  }

  /// 一组列表行 = 一张玻璃卡（卡中卡 0 层）。
  Widget _group(List<Widget> rows) => RfCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        child: Column(children: rows),
      );

  /// 页头 subtitle：一行真实状态数字（不是"欢迎回来"这类废话）。
  String _headerSubtitle(StatsProvider stats) {
    final List<String> parts = <String>['词库 ${stats.totalVocab} 词'];
    if (stats.totalExercises > 0) parts.add('练习 ${stats.totalExercises} 次');
    if (_writingLogCount > 0) parts.add('写译 $_writingLogCount 篇');
    return parts.join(' · ');
  }

  /// Hero 的词汇量：只认真实基线；没测就写「未测」，不拿词库数冒充。
  String _vocabMetric() {
    final int estimate = _learnerModel.vocabEstimate?.value ?? 0;
    return estimate > 0 ? '$estimate' : '未测';
  }

  Future<void> _openErrorArchive() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const ErrorArchiveScreen()),
    );
    if (!mounted) return;
    await _loadAll();
  }

  Future<void> _openPreferences() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const LearnerPreferencesScreen()),
    );
    if (!mounted) return;
    setState(() => _learnerModel = LearnerModelStore.load());
  }

  void _openAbout() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AboutScreen(
          onCheckUpdate: _checkUpdate,
          onShowDiagnostics: _showDiagnostics,
        ),
      ),
    );
  }

  /// 词汇量测试:基线有/没有都给同一入口,弹层选速测或完整版
  Future<void> _pickPlacement() async {
    final bool hasBaseline = (_learnerModel.vocabEstimate?.value ?? 0) > 0;
    final String? choice = await showRfSheet<String>(
      context: context,
      title: '词汇量测试',
      subtitle: hasBaseline
          ? '当前基线：${_baselineDetail()}'
          : '区间估计，可随时重测。',
      body: (BuildContext ctx) => Column(
        children: <Widget>[
          RfListRow(
            icon: Icons.bolt_rounded,
            tintIndex: 1,
            title: '速测',
            subtitle: '约 5 分钟 · 快速给出区间',
            onTap: () => Navigator.of(ctx).pop('quick'),
          ),
          RfListRow(
            icon: Icons.straighten_rounded,
            tintIndex: 3,
            title: '完整版',
            subtitle: '约 10 分钟 · 估计更稳',
            last: true,
            onTap: () => Navigator.of(ctx).pop('full'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    await _startPlacement(full: choice == 'full');
  }

  Future<void> _startPlacement({required bool full}) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PlacementTestScreen(full: full),
      ),
    );
    if (!mounted) return;
    setState(() => _learnerModel = LearnerModelStore.load());
    await _loadAll();
  }

  String _baselineDetail() => LearnerContext.describeBaseline(_learnerModel);

  String _preferencesSubtitle() {
    final List<String> topics = _learnerModel.blockedTopics;
    final List<String> keywords = _learnerModel.blockedKeywords;
    final int total = topics.length + keywords.length;
    if (total == 0) return '朗读音色 · 屏蔽题材与关键词';
    final String shown = <String>[...topics, ...keywords].take(3).join('、');
    return '已屏蔽:$shown${total > 3 ? ' 等 $total 项' : ''}';
  }

  /// 检查更新:F3 —— 检查失败(网络全断)必须明说,不能伪装成"已是最新"
  Future<void> _checkUpdate() async {
    try {
      final dynamic info = await UpdateService.checkLatestRelease();
      if (!mounted) return;
      if (info == null || info.hasUpdate != true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('当前已是最新版本')),
        );
      } else {
        showUpdateDialog(context, info);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('检查更新失败:$e')),
      );
    }
  }

  /// 诊断信息:崩溃日志 + 当前 API 配置摘要(key 打码)。
  /// 真机闪退/识别失败时,打开这里截图即可定位,无需 adb(v1.3.2)。
  Future<void> _showDiagnostics() async {
    final String log = await CrashLogger.readCrashLog();
    final box = Hive.box(AppConstants.hiveBoxSettings);
    String maskKey(String? k) {
      if (k == null || k.isEmpty) return '(未配置)';
      final String kind;
      final String lower = k.toLowerCase();
      if (lower.startsWith('sk-')) {
        kind = 'DeepSeek Key';
      } else if (lower.startsWith('ark-')) {
        kind = '火山方舟 Key';
      } else {
        kind = '未知厂商 Key';
      }
      return '$kind(${k.length} 字符)';
    }

    String briefUrl(String? u) {
      if (u == null || u.isEmpty) return '(默认)';
      return u;
    }

    final String summary = <String>[
      '⚠️ 此页含本机日志与配置,公开前请自行检查(Key 只显示厂商与长度)',
      '',
      '── 主 API(多模态) ──',
      'Key: ${maskKey(ApiEndpointConfig.primary.apiKey)}',
      'Base URL: ${briefUrl(box.get(AppConstants.keyDoubaoBaseUrl) as String?)}',
      '模型: ${ApiEndpointConfig.primary.model}',
      '思考: ${ApiEndpointConfig.primary.thinking}',
      '',
      '── 副 API(文本) ──',
      'Key: ${maskKey(ApiEndpointConfig.secondary.apiKey)}',
      'Base URL: ${briefUrl(box.get(AppConstants.keyDeepseekBaseUrl) as String?)}',
      '模型: ${ApiEndpointConfig.secondary.model}',
      '',
      '── 翻译(阅读器) ──',
      '槽位/模型: ${TranslationDiagnostics.targetSummary}',
      'Base URL: ${TranslationDiagnostics.baseHost}',
      '最近失败:',
      ...TranslationDiagnostics.failureLines(),
      '',
      '── 模型列表加载 ──',
      DoubaoApiService.lastFetchNote,
      ...MaterialSourceStatus.summaryLines(
        sources: MaterialSourceService.sources,
        state: MaterialSourceStatus.loadAll(),
        now: DateTime.now(),
      ),
      '',
      '── 桌面小组件 ──',
      await WidgetService.statusLine(),
      '',
      '── 崩溃日志 ──',
      log.isEmpty ? '(无崩溃记录)' : log,
    ].join('\n');

    if (!mounted) return;
    await showRfSheet<void>(
      context: context,
      title: '诊断信息',
      subtitle: '截图给开发者即可定位；Key 只显示厂商与长度。',
      body: (BuildContext ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SelectableText(
            summary,
            style: RfType.meta(V4Skin.of(ctx)).copyWith(fontFamily: 'monospace'),
          ),
          const SizedBox(height: RfGap.sm),
          RfSecondaryButton(
            label: '清空崩溃日志',
            danger: true,
            onPressed: () async {
              final bool ok = await showRfConfirm(
                ctx,
                title: '清空崩溃日志?',
                message: '只会删除本机保存的崩溃诊断记录,不影响生词、材料、'
                    '学习统计与 API Key。清空后无法恢复。',
                confirmLabel: '清空',
                danger: true,
              );
              if (!ok) return;
              await CrashLogger.clearCrashLog();
              if (ctx.mounted) Navigator.of(ctx).maybePop();
            },
          ),
        ],
      ),
      primaryLabel: '关闭',
    );
  }
}

/// Hero 卡里的一个指标：20 w800 数字 + 12 标签。
class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RfType.heroNumber(s),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RfType.meta(s),
          ),
        ],
      ),
    );
  }
}

/// 近 7 天活动柱（Hero 卡内的迷你图，不占一张卡）。
class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.values, required this.total});

  final List<double> values;
  final int total;

  static const List<String> _labels = <String>['一', '二', '三', '四', '五', '六', '日'];

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    double maxV = 0;
    for (final double v in values) {
      if (v > maxV) maxV = v;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: Text('近 7 天', style: RfType.meta(s))),
            Text('合计 $total', style: RfType.metaFaint(s)),
          ],
        ),
        const SizedBox(height: RfGap.xs),
        SizedBox(
          // 40 会 overflow（柱 24 + 间距 2 + 星期字 17 ≈ 43）——
          // 改成 48 留出行高余量，系统字号放大到 1.2× 也不炸。
          height: 48,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              for (int i = 0; i < values.length; i++)
                _bar(
                  s,
                  height: maxV <= 0 ? 3 : 4 + 20 * (values[i] / maxV),
                  label: _labels[i % _labels.length],
                  muted: values[i] <= 0,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bar(
    V4Skin s, {
    required double height,
    required String label,
    required bool muted,
  }) =>
      SizedBox(
        width: 24,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 10,
              height: height,
              decoration: BoxDecoration(
                color: muted
                    ? s.inkFaint.withValues(alpha: 0.25)
                    : s.accent.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: RfGap.xxs),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RfType.metaFaint(s),
            ),
          ],
        ),
      );
}
