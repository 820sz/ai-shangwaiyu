import 'package:flutter/material.dart';
import '../../widgets/rf/rf.dart';
import 'package:provider/provider.dart';

import '../../config/design_tokens.dart';
import '../../models/learner_model.dart';
import '../../providers/vocab_provider.dart';
import '../../services/deepseek_api.dart';
import '../../services/external_link.dart';
import '../../services/input_prefs.dart';
import '../../services/learner_model_store.dart';
import '../../services/material_discovery.dart';
import '../../services/material_hide_ledger.dart';
import '../../services/material_library.dart';
import '../../services/original_search.dart';
import '../../widgets/app_ui.dart';
import '../../widgets/art_cover.dart';
import '../../widgets/design_kit.dart';
import '../../widgets/search_timeline.dart';
import '../../widgets/waiting.dart';
import 'material_reader_screen.dart';

/// ═══════════════════════════════════════════════════════════════════════
/// **AI 按需求找材料**(v3 · 批 2 · C1-3/C1-5/C1-7 的界面)
/// ═══════════════════════════════════════════════════════════════════════
///
/// 用户 2026-11-01 的要求:"AI 找资源、爬材料的能力 …… 做好在 AI 学习软件
/// 这一场景下的个性化、可选择化、具有指导性的运用"。
///
/// 这一页把顺序做成:
/// 1. 先看你现在的需求(目标 / 难度档,可当场改) → 2. 用中文说想要什么 →
/// 3. AI 出检索计划 → 4. 公开源 + DeepSeek 官方搜索一起找 →
/// 5. **抓回正文本地算真实难度** → 6. 每张卡告诉你"为什么推荐它"。
///
/// 与旧"AI 推荐"的区别(旧链路已删除,tidy 2026-12):
/// - 旧链路让模型**编**推荐清单,难度靠模型嘴上说;这里每条结果都有真实 URL,
///   难度是本地用词频算出来的覆盖率;
/// - 支持 DeepSeek 官方 `/v1/tools/search` + `/v1/tools/fetch`(用户已配 DS
///   官方 Key 时自动启用),能抓到公开源覆盖不到的长尾材料;
/// - 花费可见(官方搜索 5 元/千次成功请求,页面上显示本次约 X 元)。
class MaterialDiscoverScreen extends StatefulWidget {
  /// 进来时预填的需求(例如从某个分类页带过来的题材)
  final String? initialNeed;

  const MaterialDiscoverScreen({super.key, this.initialNeed});

  @override
  State<MaterialDiscoverScreen> createState() => _MaterialDiscoverScreenState();
}

class _MaterialDiscoverScreenState extends State<MaterialDiscoverScreen> {
  final TextEditingController _needCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  LearnerModel _model = LearnerModel();
  InputPreferences _prefs = InputPreferences.load();

  final List<SearchEvent> _events = [];
  bool _running = false;
  bool _opening = false;

  /// 搜索过程默认折叠:跑完只剩一行"搜索过程 · N 步",点开才看时间线
  bool _showProcess = false;
  String? _error;
  DiscoveryRun? _run;

  /// 用户点过「不感兴趣」的链接账本键(跨会话;见 services/material_hide_ledger.dart)。
  Set<String> _hiddenKeys = <String>{};

  /// 本次结果里**没被隐藏**的那些(渲染、计数、空态都按它算)。
  List<DiscoveredCandidate> get _visibleItems {
    final run = _run;
    if (run == null) return const <DiscoveredCandidate>[];
    // 账本(Hive)+ 本页内存里的新隐藏取并集:Hive 没打开时(纯 widget test)
    // 仍然按内存里的算,不会因为读不到箱就把已隐藏的又画出来。
    final hidden = <String>{
      ..._hiddenKeys,
      ...MaterialHideLedger.hiddenKeys(),
    };
    return filterHiddenMaterialItems<DiscoveredCandidate>(
      run.items,
      hidden,
      (c) => materialHideKey(url: c.url),
    );
  }

  /// 「不感兴趣」:记账 + 当前结果立刻少一张卡(不用重找、不花钱)。
  Future<void> _hideCandidate(DiscoveredCandidate c) async {
    final key = materialHideKey(url: c.url);
    if (key.isEmpty) return;
    final saved = await MaterialHideLedger.hide(key);
    if (!mounted) return;
    setState(() => _hiddenKeys = <String>{..._hiddenKeys, key});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(saved ? '已记下:这篇不会再推给你' : '没能把这条记下来,下次它可能还会出现'),
        behavior: SnackBarBehavior.floating,
      ));
  }

  /// 账本里已隐藏的条数(「恢复已隐藏（N 条）」的 N)。
  int get _hiddenCount =>
      <String>{..._hiddenKeys, ...MaterialHideLedger.hiddenKeys()}.length;

  /// 「恢复已隐藏」:清空账本,这一屏的结果重新全部出现。
  Future<void> _restoreHidden() async {
    final cleared = await MaterialHideLedger.clearAll();
    if (!mounted) return;
    setState(() => _hiddenKeys = <String>{});
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(cleared > 0 ? '已恢复 $cleared 条被隐藏的推荐' : '没有需要恢复的推荐'),
        behavior: SnackBarBehavior.floating,
      ));
  }

  @override
  void initState() {
    super.initState();
    _model = LearnerModelStore.load();
    _prefs = InputPreferences.load();
    if (widget.initialNeed != null && widget.initialNeed!.trim().isNotEmpty) {
      _needCtrl.text = widget.initialNeed!.trim();
    }
  }

  @override
  void dispose() {
    _needCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _stage(String label) {
    if (!mounted) return;
    setState(() {
      _events.add(SearchEvent(stage: SearchStage.searching, label: label));
    });
    // 新事件进来时自动滚到底(时间线是"正在发生什么"的直播)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  /// 检索计划:先用 AI 把中文需求翻成英文检索词(失败/未配置时用本地兜底)。
  Future<List<String>> _planQueries() async {
    final need = _needCtrl.text.trim();
    final fallback = _fallbackQueries(need);
    if (need.isEmpty) return fallback;
    try {
      final api = DeepseekApiService();
      if (!api.isConfigured) return fallback;
      _stage('让 AI 把需求变成检索计划…');
      final plan = await api.planMaterialSearch(
        need,
        category: '其他',
        prefsHint: _prefs.promptHint,
        bandHint: _prefs.band.hintForAi,
      );
      final raw = plan['queries'];
      final queries = <String>[
        if (raw is List)
          for (final q in raw)
            if (q is String && q.trim().isNotEmpty) q.trim(),
      ];
      notesFromPlan = (plan['note'] as String?)?.trim() ?? '';
      if (queries.isNotEmpty) return queries;
      return fallback;
    } catch (e) {
      // AI 规划失败不阻断:直接用用户输入/偏好当检索词,并把原因写进过程说明
      _stage('AI 规划失败($e),改用本地检索词继续找…');
      return fallback;
    }
  }

  /// AI 规划返回的一句中文提示(显示在结果上方)
  String notesFromPlan = '';

  /// 没配置 AI / 规划失败时的本地检索词:用户输入(英文)优先,其次兴趣,最后通用词。
  List<String> _fallbackQueries(String need) {
    final out = <String>[];
    if (need.isNotEmpty && RegExp(r'^[\x20-\x7E]+$').hasMatch(need)) {
      out.add(need);
    }
    for (final interest in _prefs.interests) {
      if (interest.trim().isEmpty) continue;
      if (RegExp(r'^[\x20-\x7E]+$').hasMatch(interest)) out.add(interest.trim());
    }
    for (final goal in _prefs.examGoals) {
      // 考试目标本身搜不到材料,但能当"题材词"用(cet reading 之类在公开源无效,
      // 所以这里只取其中的英文关键词,没有就跳过)
      final m = RegExp(r'[A-Za-z]{3,}').allMatches(goal).map((e) => e.group(0));
      out.addAll(m.whereType<String>());
    }
    if (out.isEmpty) out.add('english reading');
    return out.take(3).toList();
  }

  Future<void> _find() async {
    if (_running) return;
    setState(() {
      _running = true;
      _error = null;
      _run = null;
      _events.clear();
    });
    try {
      // 词库在第一个 await 之前取好:之后 context 可能已失效(页面被 pop)
      final vocab = context.read<VocabProvider>().vocabularies;
      final queries = await _planQueries();
      _stage('检索计划:${queries.join(' / ')}');
      final run = await MaterialDiscovery().discover(
        queries: queries,
        // 用户点过「不感兴趣」的链接不再回来(账本的键就是归一 URL,与
        // discover 的 dedupeKeyOf 同一套归一,所以可以直接当 excludeUrls 传)
        excludeUrls: MaterialHideLedger.hiddenKeys(),
        maxFetch: 8,
        prefs: _prefs,
        model: _model,
        vocab: vocab,
        onEvent: _stage,
      );
      if (!mounted) return;
      setState(() {
        _running = false;
        _run = run;
        _showProcess = false;
      });
      // 结果出来后回到顶部看"本次找到的内容"
      if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _error = '$e';
      });
    }
  }

  /// PDF/反爬站点抓不到正文时,至少要把原文链接打开(用户 11/05 反馈:
  /// 找到真题 PDF 但点进去没有任何反应)。
  static bool _looksLikePdf(String url) {
    final u = url.toLowerCase();
    return u.endsWith('.pdf') || u.contains('.pdf?') || u.contains('/pdf/');
  }

  Future<void> _openOriginal(String url) async {
    if (url.trim().isEmpty) return;
    final ok = await launchExternalUrl(url);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('这个链接打不开,长按复制到浏览器试试'),
          behavior: SnackBarBehavior.floating,
        ));
    }
  }

  /// 打开一篇发现结果:把已抓到的正文直接入库(不重新抓一遍),然后进阅读器。
  Future<void> _open(DiscoveredCandidate c) async {
    final content = c.content;
    if (content == null || content.trim().isEmpty) return;
    setState(() => _opening = true);
    try {
      final vocab = context.read<VocabProvider>().vocabularies;
      final ingested = await MaterialLibrary.ingestText(
        title: c.title.trim().isEmpty ? c.url : c.title.trim(),
        text: content,
        model: _model,
        vocab: vocab,
        kind: c.kind,
        url: c.url,
        // v2.37:发现流水线已经拿到的真封面(og:image / markdown 首图)一起入库。
        // 不传的话这篇材料以后在书架/「继续读」里只剩排版封面 ——
        // 与频道页 `_ingestToLibrary` 同一条口径。
        coverUrl: c.imageUrl,
      );
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MaterialReaderScreen(materialId: ingested.materialId),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('打开失败:$e')),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return RfPage(
      title: '按我的需求找材料',
      scroll: false,
      body: ListView(
        controller: _scrollCtrl,
        padding: Insets.page,
        children: [
          _buildNeedCard(theme),
          const SizedBox(height: Gap.md),
          _buildSearchCard(theme),
          if (_events.isNotEmpty) ...[
            const SizedBox(height: Gap.md),
            _buildProcessCard(theme),
          ],
          if (_error != null) ...[
            const SizedBox(height: Gap.md),
            AppErrorCard(message: _error!, onRetry: _find),
          ],
          if (_run != null) ...[
            const SizedBox(height: Gap.md),
            _buildRunSummary(theme, _run!),
            if (_run!.items.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _running ? null : _find,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('没找到想要的?换一批再找'),
                ),
              ),
            const SizedBox(height: Gap.sm),
            // 空态按**没被隐藏的**那批算:全部点了「不感兴趣」也要如实说
            if (_visibleItems.isEmpty)
              AppEmptyState(
                icon: Icons.travel_explore_outlined,
                title: _run!.items.isEmpty
                    ? '这次没找到合适的材料'
                    : '这批都被你标成「不感兴趣」了',
                hint: _visibleItems.isEmpty && _run!.items.isNotEmpty
                    ? '换一批再找,或在下方「恢复已隐藏」里找回'
                    : (_run!.notes.isEmpty
                        ? '换个说法,或把难度档放宽一点再试'
                        : _run!.notes.join('\n')),
                action: FilledButton(
                  onPressed: _running ? null : _find,
                  child: const Text('再找一次'),
                ),
              )
            else
              for (var i = 0; i < _visibleItems.length; i++)
                AppStagger(
                  index: i,
                  child: _buildResultCard(theme, cs, _visibleItems[i]),
                ),
            if (_hiddenCount > 0) ...[
              const SizedBox(height: Gap.sm),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _running ? null : _restoreHidden,
                  icon: const Icon(Icons.visibility_outlined, size: 16),
                  label: Text('恢复已隐藏（$_hiddenCount 条）'),
                ),
              ),
            ],
          ],
          if (_opening) ...[
            const SizedBox(height: Gap.md),
            const SkeletonLines(lines: 3),
          ],
          const SizedBox(height: Gap.lg),
        ],
      ),
    );
  }

  /// 搜索过程(默认折叠):跑完后只留一行,点开才展开时间线。
  /// 用户 11/05 反馈:过程一直铺在页面上,结果被顶到很远的地方。
  Widget _buildProcessCard(ThemeData theme) {
    final cs = theme.colorScheme;
    return AppCard(
      variant: AppCardVariant.compact,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _showProcess = !_showProcess),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    _running
                        ? Icons.autorenew_rounded
                        : Icons.timeline_rounded,
                    size: 17,
                    color: cs.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _running
                          ? '正在找材料(点开看过程)'
                          : '搜索过程 · ${_events.length} 步',
                      style: AppFont.subheadStyle.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    _showProcess ? '收起' : '展开',
                    style: AppFont.tagStyle.copyWith(color: cs.primary),
                  ),
                  Icon(
                    _showProcess
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (_showProcess) ...[
            const SizedBox(height: 6),
            SearchTimeline(events: _events, loading: _running),
          ],
        ],
      ),
    );
  }

  /// 需求卡:目标 + 难度档(可直接改,改完立即影响下一次检索)
  Widget _buildNeedCard(ThemeData theme) {
    final cs = theme.colorScheme;
    final goals = _prefs.examGoals;
    return AppCard(
      variant: AppCardVariant.compact,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tune, size: 18, color: cs.primary),
              const SizedBox(width: Gap.xs),
              Text(
                '我的需求',
                style: AppFont.subheadStyle.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (goals.isNotEmpty)
                Text(
                  goals.take(2).join(' / '),
                  style: AppFont.tagStyle.copyWith(color: cs.onSurfaceVariant),
                ),
            ],
          ),
          const SizedBox(height: Gap.xs),
          Wrap(
            spacing: Gap.xs,
            runSpacing: Gap.xs,
            children: [
              for (final band in DifficultyBand.values)
                ChoiceChip(
                  label: Text(band.label, style: const TextStyle(fontSize: 12)),
                  selected: _prefs.band == band,
                  onSelected: (v) async {
                    if (!v) return;
                    setState(() => _prefs = _prefs.withBand(band));
                    await _prefs.saveBand(band);
                  },
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _prefs.band.description,
            style: AppFont.tagStyle.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// 输入卡:用中文说想要什么 + 开始找
  Widget _buildSearchCard(ThemeData theme) {
    final cs = theme.colorScheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _needCtrl,
            minLines: 2,
            maxLines: 4,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _find(),
            decoration: const InputDecoration(
              hintText: '用中文说你想要什么，例如：\n'
                  '· 新概念英语第三册的课文\n'
                  '· 四六级历年真题(阅读/写作)\n'
                  '· 剑桥雅思 18 的学术阅读,难度 C1',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: Gap.sm),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              onPressed: _running ? null : _find,
              icon: const Icon(Icons.auto_awesome, size: 18),
              label: Text(_running ? '正在找…' : '让 AI 按需求找'),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '会先用公开源(公版书/外刊/论文)找,再按你的 DeepSeek 官方 Key 用官方搜索补长尾;'
            '教材、真题、教辅、书籍、论文都可以找(个人学习用途)。每条结果都会抓回正文、'
            '算出真实难度。',
            style: AppFont.tagStyle.copyWith(color: cs.onSurfaceVariant, height: 1.35),
          ),
        ],
      ),
    );
  }

  /// 本次结果摘要:找到几篇、官方搜索花费、过程说明
  Widget _buildRunSummary(ThemeData theme, DiscoveryRun run) {
    final cs = theme.colorScheme;
    final costText = run.searchApiRequests > 0
        ? '官方搜索 ${run.searchApiRequests} 次 · 约 ${run.estimatedCostCny.toStringAsFixed(3)} 元'
        : (run.searchApiAvailable ? '未使用官方搜索' : '官方搜索未配置(只用公开源)');
    return AppCard(
      variant: AppCardVariant.compact,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            run.items.isEmpty
                ? '这次没找到可读原文'
                : (run.items.length < 3
                    ? '找到 ${run.items.length} 篇可读材料(偏少,建议换关键词再找)'
                    : '找到 ${run.items.length} 篇可读材料'),
            style: AppFont.subheadStyle.copyWith(
              color: cs.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            costText,
            style: AppFont.tagStyle.copyWith(color: cs.onSurfaceVariant),
          ),
          if (notesFromPlan.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              notesFromPlan,
              style: AppFont.tagStyle.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
          if (run.notes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              run.notes.take(4).join(' · '),
              style: AppFont.tagStyle.copyWith(
                color: cs.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 结果卡:封面(类型身份图) + 标题 + **为什么推荐** + 打开
  Widget _buildResultCard(
    ThemeData theme,
    ColorScheme cs,
    DiscoveredCandidate c,
  ) {
    final reason = reasonOf(c, _prefs);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.xs),
      child: AppCard(
        variant: AppCardVariant.compact,
        padding: const EdgeInsets.all(Gap.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ArtCover(
              title: c.title,
              kind: c.kind,
              imageUrl: c.imageUrl,
              width: 72,
              height: 96,
              levelLabel: c.analysis?.cefr.isNotEmpty == true
                  ? c.analysis!.cefr
                  : null,
            ),
            const SizedBox(width: Gap.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppFont.subheadStyle.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    reason,
                    style: AppFont.tagStyle.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                  if (c.snippet.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      c.snippet,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppFont.tagStyle.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton(
                        onPressed: _opening || c.content == null
                            ? null
                            : () => _open(c),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: Gap.md,
                          ),
                        ),
                        child: const Text('开始读'),
                      ),
                      // 抓正文失败(常见于 PDF/反爬站点)也必须能打开原文,
                      // 否则用户看到结果却点不动(用户 11/05 反馈)
                      if (c.url.trim().isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: () => _openOriginal(c.url),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: Icon(
                            _looksLikePdf(c.url)
                                ? Icons.picture_as_pdf_outlined
                                : Icons.open_in_new,
                            size: 15,
                          ),
                          label: Text(
                            _looksLikePdf(c.url) ? '打开 PDF' : '打开原文',
                          ),
                        ),
                      Text(
                        c.fromSearchApi ? '官方搜索' : '公开源',
                        style: AppFont.tagStyle.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      // 「不感兴趣」:一次点击就从这一批里消失,并记进账本,
                      // 下次再找也不会回来(用户 12-13:"也没法删去或者点不感兴趣")
                      TextButton.icon(
                        onPressed: () => _hideCandidate(c),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(
                            horizontal: Gap.xs,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.thumb_down_alt_outlined,
                            size: 15),
                        label: const Text('不感兴趣'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
