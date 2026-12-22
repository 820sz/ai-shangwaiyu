import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:provider/provider.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../../providers/article_provider.dart';
import '../../providers/vocab_provider.dart';
import '../../config/big_fish_copy.dart';
import '../../config/constants.dart';
import '../../config/v4_theme.dart';
import '../../models/saved_session.dart';
import '../../services/database.dart';
import '../../services/learner_model_store.dart';
import '../../services/input_prefs.dart';
import '../../services/material_cover_backfill.dart';
import '../../services/material_library.dart';
import '../../services/material_prefs.dart';
import '../../services/material_resume.dart';
import '../../widgets/material_cover.dart';
import '../../widgets/big_fish_mascot.dart';
import '../../widgets/rf/rf.dart';
import 'find_material_screen.dart';
import 'material_center_screen.dart';
import 'material_reader_screen.dart';
import 'process_chat.dart';
import 'ai_article_screen.dart';
import 'listening/listening_home_body.dart';
import 'imported_materials_screen.dart';
import 'vocab_book_screen.dart';
import 'material_import_flow.dart';
import 'widgets/analysis_mode_picker.dart';

/// 输入首页(v2.32 · 按设计系统 §3.1 重排信息架构)。
///
/// 用户 2026-12-13 的要求:「不只一级 tab 的表面,所有点进去的子界面也要符合同
/// 一套前端设计原则」。这一页是输入 tab 的落点,所以先把它收敛成 **5 个一级入口**:
///
/// 1. Hero「继续读」:必须带**真实文章封面**(MaterialCover,不是占位图);
///    没有在读的材料时,同一个位置换成「今天读什么」的引导;
/// 2. 主行动「找材料」(唯一入口):自由搜 / 按我的情况找 / 按频道;
/// 3. 工具行「上传材料」(唯一入口):拍照 / 相册 / 粘贴 / 文件 / 链接,进来再选;
/// 4. 「AI 生词定制文章」一行(带已有篇数);
/// 5. 「我的词汇本」一行(带生词数)。
///
/// 删掉的重复件(设计系统 §3.1 明确点名):
/// - 题材 tab 与「材料中心 / 找材料」两块重复砖:材料中心改从书架/收藏进,
///   首页只留「找材料」一个入口;
/// - 模型/思考行(API 设置里本来就有);
/// - 外层 + 内层重复标题、卡中卡。
class InputHomeScreen extends StatefulWidget {
  /// **仅测试用**：注入「继续读」封面补抓的实现（生产不传 → 真的去抓网页 og:image）。
  ///
  /// 为什么要这个口子：封面补抓的验收要求"给一篇 cover_url 为空、页面里有
  /// og:image 的材料 → 进首页后封面真的换成那张图"，而真实抓取依赖网络，
  /// 测试里只能碰运气。注入假实现后走的是**生产同一条 `_backfillCovers` 路径**。
  final MaterialCoverFetcher? debugCoverFetcher;

  const InputHomeScreen({super.key, this.debugCoverFetcher});

  @override
  State<InputHomeScreen> createState() => _InputHomeScreenState();
}

class _InputHomeScreenState extends State<InputHomeScreen> {
  /// 输入 = 读 + 听（v2.33）：顶部两档切换，默认「读」。
  ///
  /// 为什么用分段而不是新加一个入口：用户 12-12 抱怨过"同一目的多个入口"；
  /// 听和读是同一个动作的两种输入方式，分段切换比多一个二级页少一次点击。
  bool _listenMode = false;

  final ImagePicker _picker = ImagePicker();
  String _sourceBook = '';
  String _sourcePage = '';
  bool _showBookInput = false;

  /// 材料架上"正在读"的材料。
  ///
  /// 为什么输入首页要加载这个:用户 11/01 的批注是"输入 = 读 + 听",而这一页
  /// 第一屏以前是"上传图片" —— 一个"工具入口"占了输入的主位。
  List<ShelfItem> _shelf = const [];
  bool _shelfLoading = true;

  /// 材料库里的材料按 id 索引（「继续读」选出来的是 id，渲染要拿到整条 ShelfItem）。
  Map<int, ShelfItem> _shelfById = const <int, ShelfItem>{};

  /// 「继续读」的候选（读过一点、还没读完；带上次进度时间，供"7 天没动就顺延"判断）。
  List<ResumeCandidate> _resumeCandidates = const <ResumeCandidate>[];

  /// 用户手动指定的那一篇（null = 自动，见 services/material_resume.dart）。
  int? _resumePin;

  /// 老数据补抓到的封面(materialId → 真实图片地址)。
  ///
  /// 为什么单独存一份而不是改 `_shelf` 里的 ShelfItem:`ShelfItem` 是 const 模型、
  /// 也没有 copyWith;补抓是"后台抓到就原地换图",用一张覆盖表最省事,
  /// 抓不到/没抓过就回落排版封面(MaterialCover 本来就这样)。
  final Map<int, String> _coverOverrides = <int, String>{};

  /// 输入偏好(难度档等)。难度要能自选,并且全 App 同步。
  MaterialPrefs _prefs = MaterialPrefs.load();

  /// 难度档辅助调整建议(suggestBand 的展示结果)。
  /// null = 还没算完 / 没有建议 —— 两种情况都不占位(不留空行)。
  BandAdvice? _bandAdvice;

  /// 多图累积
  final List<File> _pendingImages = [];
  static const _maxImages = 10;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<VocabProvider>().loadVocabularies();
      context.read<ArticleProvider>().loadArticles();
      _loadShelf();
      _loadBandAdvice();
    });
  }

  /// 读真实信号并算"要不要调档"的建议(失败静默:建议只是辅助,不能因此白屏)。
  Future<void> _loadBandAdvice() async {
    try {
      final advice = await loadBandAdvice();
      if (!mounted) return;
      setState(() => _bandAdvice = advice);
    } catch (e) {
      debugPrint('输入首页难度建议读取失败(已忽略): $e');
    }
  }

  /// 加载"在读材料"(失败静默:首页不能因为一次书架查询失败就白屏)。
  ///
  /// v2.38 起多读一份 `getRecentMaterials`:自动选材要判"这篇几天没动了",
  /// 需要每条材料的**进度更新时间**;`ShelfItem` 只是排好序的展示模型,没有这个字段。
  Future<void> _loadShelf() async {
    try {
      final items = await MaterialLibrary.shelf(limit: 30);
      var candidates = <ResumeCandidate>[];
      try {
        final rows = await DatabaseService.getRecentMaterials(limit: 30);
        candidates = <ResumeCandidate>[
          for (final r in rows)
            if (((r['material_id'] as num?)?.toInt() ??
                    (r['id'] as num?)?.toInt() ??
                    0) >
                0)
              ResumeCandidate(
                materialId: (r['material_id'] as num?)?.toInt() ??
                    (r['id'] as num?)!.toInt(),
                percent: (r['percent'] as num?)?.toDouble() ?? 0,
                finished: r['finished_at'] != null,
                updatedAt: DateTime.tryParse('${r['updated_at'] ?? ''}'),
              ),
        ];
      } catch (e) {
        // 读不到更新时间:退回"按材料库顺序"（至少还能按顺序选，不乱）
        debugPrint('输入首页读取材料进度时间失败(按顺序兜底): $e');
        candidates = <ResumeCandidate>[
          for (final i in items)
            ResumeCandidate(
              materialId: i.id,
              percent: i.percent,
              finished: i.finished,
            ),
        ];
      }
      if (!mounted) return;
      setState(() {
        _shelf = items;
        _shelfById = <int, ShelfItem>{for (final i in items) i.id: i};
        _resumeCandidates = candidates;
        _resumePin = ReadingResumePin.load();
        _shelfLoading = false;
      });
      // 老材料可能没有封面(cover_url 是后加的列,历史数据为空)——
      // 后台补抓一次,抓到就原地换图(用户 12-13/12-14 两次反馈:"继续读"没有爬图)
      unawaited(_backfillCovers(items));
    } catch (_) {
      if (!mounted) return;
      setState(() => _shelfLoading = false);
    }
  }

  /// 给"缺封面"的材料补抓 og:image(后台,失败静默、同一篇只试一次)。
  ///
  /// 只补**首屏真的会显示的那几条**(在读那份 + 前几篇),不整库扫:
  /// 每次进首页都扫 30 篇会白耗流量,也拖慢首屏。
  Future<void> _backfillCovers(List<ShelfItem> items) async {
    final targets = <ShelfItem>[...items];
    // 在读那份排最前(用户第一眼看到的就是它),其余保持材料库顺序
    final current = _continueItem;
    if (current != null) {
      targets.removeWhere((e) => e.id == current.id);
      targets.insert(0, current);
    }
    var started = 0;
    for (final item in targets) {
      if (started >= 3) break;
      final hasOverride = _coverOverrides.containsKey(item.id);
      if (hasOverride) continue;
      if (!MaterialCoverBackfill.shouldBackfill(
        materialId: item.id,
        storedCoverUrl: item.coverUrl,
        url: item.url,
      )) {
        continue;
      }
      started++;
      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: item.id,
        storedCoverUrl: item.coverUrl,
        url: item.url,
        fetch: widget.debugCoverFetcher,
      );
      if (!mounted) return;
      if (cover == null || cover.trim().isEmpty) continue;
      setState(() => _coverOverrides[item.id] = cover.trim());
    }
  }

  /// 这条材料最终用哪张封面:补抓到的优先,否则数据库里的(可能为空 → 排版封面)。
  String? _coverFor(ShelfItem item) {
    final fetched = _coverOverrides[item.id];
    if (fetched != null && fetched.trim().isNotEmpty) return fetched.trim();
    return item.coverUrl;
  }

  /// 「继续读」到底是哪一篇:手动指定优先,否则按"最近在读 + 7 天没动就顺延"。
  ///
  /// 规则全在纯函数 [pickResumeMaterialId] 里(可单测);这里只做 id → ShelfItem 的映射。
  ShelfItem? get _continueItem {
    final id = pickResumeMaterialId(
      _resumeCandidates,
      pinnedId: _resumePin,
      now: DateTime.now(),
    );
    if (id == null) return null;
    final item = _shelfById[id];
    if (item != null) return item;
    // 候选里有、材料库里没有（极端情况：库读失败）→ 按 id 在 shelf 里找一遍
    for (final s in _shelf) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// 当前这一篇的上次进度时间（卡片上那句"自动挑的 · N 天前读过"用）。
  DateTime? get _continueUpdatedAt {
    final id = _continueItem?.id;
    if (id == null) return null;
    for (final c in _resumeCandidates) {
      if (c.materialId == id) return c.updatedAt;
    }
    return null;
  }

  /// 能换的那些材料：读过一点、还没读完，排除当前这篇。
  List<ShelfItem> get _resumeAlternatives {
    final current = _continueItem?.id;
    final out = <ShelfItem>[];
    for (final c in _resumeCandidates) {
      if (!c.inProgress || c.materialId == current) continue;
      final item = _shelfById[c.materialId];
      if (item != null) out.add(item);
    }
    return out;
  }

  /// 「换一篇」:从最近读过的材料里挑一篇（用户 12-14:"也不支持用户自己编辑换"）。
  ///
  /// 选完立刻把 Hero 换成新的那篇（setState），并落 Hive 记住"手动指定"；
  /// 选「回到自动」= 清掉这条偏好，交回 [pickResumeMaterialId] 的自动规则。
  Future<void> _showResumePicker() async {
    final current = _continueItem;
    final alternatives = _resumeAlternatives;
    int? chosen;
    var backToAuto = false;
    final proceeded = await showRfSheet<bool>(
      context: context,
      title: '换一篇继续读',
      subtitle: _resumePin == null
          ? '现在是自动挑的（最近在读的那篇）。'
          : '现在是你手动选的这篇。',
      body: (ctx) {
        final s = V4Skin.of(ctx);
        final rows = <Widget>[
          for (var i = 0; i < alternatives.length; i++)
            RfListRow(
              title: alternatives[i].titleCn.isNotEmpty
                  ? alternatives[i].titleCn
                  : alternatives[i].title,
              subtitle: alternatives[i].estMinutes > 0
                  ? '${alternatives[i].progressLabel} · 约 ${alternatives[i].estMinutes} 分钟'
                  : alternatives[i].progressLabel,
              trailing: Icon(
                Icons.arrow_forward_rounded,
                size: 16,
                color: s.inkFaint,
              ),
              last: false,
              onTap: () {
                chosen = alternatives[i].id;
                Navigator.of(ctx).maybePop(true);
              },
            ),
          if (alternatives.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                '最近没有别的在读材料了 —— 去材料库挑一篇开始读，它就会出现在这里。',
                style: TextStyle(fontSize: 12, height: 1.5, color: s.inkSoft),
              ),
            ),
          if (_resumePin != null)
            RfListRow(
              title: '回到自动',
              subtitle: '按"最近在读"自动挑，7 天没动就顺延下一篇',
              showChevron: false,
              last: true,
              onTap: () {
                backToAuto = true;
                Navigator.of(ctx).maybePop(true);
              },
            )
          else if (current != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '优先最近读过的那篇；7 天没新进度就顺延下一篇。',
                style: TextStyle(fontSize: 11, height: 1.5, color: s.inkFaint),
              ),
            ),
        ];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
    if (proceeded != true || !mounted) return;
    if (backToAuto) {
      await ReadingResumePin.save(null);
      if (!mounted) return;
      setState(() => _resumePin = null);
      _snack('已回到自动:优先最近读过的那篇');
      return;
    }
    final id = chosen;
    if (id == null) return;
    await ReadingResumePin.save(id);
    if (!mounted) return;
    setState(() => _resumePin = id);
    final item = _shelfById[id];
    _snack('已换到《${item?.titleCn.isNotEmpty == true ? item!.titleCn : (item?.title ?? '这篇')}》');
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ));
  }

  /// 打开阅读器,回来刷新进度(继续读卡的百分比要立刻变)。
  Future<void> _openShelfItem(ShelfItem item) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MaterialReaderScreen(materialId: item.id),
      ),
    );
    if (!mounted) return;
    _loadShelf();
    _loadBandAdvice();
  }

  /// 「找材料」唯一入口:自由搜 / 按我的情况找 / 按频道。
  void _openMaterialCenter() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const MaterialCenterScreen()),
    ).then((_) {
      if (!mounted) return;
      _loadShelf();
    });
  }

  void _openFindMaterial() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FindMaterialScreen()),
    ).then((_) {
      if (!mounted) return;
      _loadShelf();
      _loadBandAdvice();
    });
  }

  void _openAiArticle() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AiArticleScreen()),
    ).then((_) {
      if (mounted) context.read<ArticleProvider>().loadArticles();
    });
  }

  void _openVocabBook() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const VocabBookScreen()),
    ).then((_) {
      if (mounted) context.read<VocabProvider>().loadVocabularies();
    });
  }

  void _openImportedMaterials() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ImportedMaterialsScreen()),
    ).then((_) {
      if (mounted) _loadShelf();
    });
  }

  @override
  Widget build(BuildContext context) {
    final int articleCount = context.watch<ArticleProvider>().articles.length;
    final int vocabCount = context.watch<VocabProvider>().vocabularies.length;
    final List<SavedSession> sessions = _savedSessions;
    final bool fish = V4Skin.of(context).flavor == V4Flavor.fish;
    return RfPage(
      back: false,
      eyebrow: _dateLine(),
      title: '输入',
      subHeader: Row(
        children: <Widget>[
          RfPillButton(
            label: '读',
            icon: Icons.menu_book_rounded,
            selected: !_listenMode,
            onTap: () => setState(() => _listenMode = false),
          ),
          const SizedBox(width: RfGap.xs),
          RfPillButton(
            label: '听',
            icon: Icons.headphones_rounded,
            selected: _listenMode,
            onTap: () => setState(() => _listenMode = true),
          ),
        ],
      ),
      body: _listenMode
          ? const ListeningHomeBody()
          : Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildContinueHero(),
          RfSectionTitle(
            index: '01',
            title: '今天读什么',
            // 大肥鱼主题：「顶一只」探头，趴在区块标题右沿；默认主题不占位。
            action: fish
                ? const IgnorePointer(
                    child: ExcludeSemantics(
                      child: BigFishArtImage(
                        key: ValueKey<String>('bigfish-input-peek'),
                        asset: BigFishArt.peek,
                        height: 36,
                      ),
                    ),
                  )
                : null,
          ),
          RfCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                RfListRow(
                  title: '找材料',
                  subtitle: '自由搜 / 按我的情况找 / 按频道',
                  icon: Icons.explore_outlined,
                  tintIndex: 1,
                  padding: const EdgeInsets.symmetric(
                    horizontal: RfGap.md,
                    vertical: 11,
                  ),
                  onTap: _openFindMaterial,
                ),
                // 用户 2026-12-14 反馈「材料中心功能没了」：v2.32 把它收进"找材料"里，
                // 但材料中心是**按频道/分类浏览 + 我的材料管理**的主入口，藏太深。
                // 这里单独留一行，和"找材料"并列（找 = 主动搜，材料中心 = 逛）。
                RfListRow(
                  title: '材料中心',
                  subtitle: '按频道浏览 / 分类找 / 我保存的材料',
                  icon: Icons.dashboard_customize_outlined,
                  tintIndex: 3,
                  padding: const EdgeInsets.symmetric(
                    horizontal: RfGap.md,
                    vertical: 11,
                  ),
                  onTap: _openMaterialCenter,
                  last: _bandAdvice == null,
                ),
                if (_bandAdvice == null)
                  RfListRow(
                    title: '我的需求',
                    subtitle: '$_goalText · ${_prefs.band.label}',
                    icon: Icons.tune_rounded,
                    tintIndex: 3,
                    padding: const EdgeInsets.symmetric(
                      horizontal: RfGap.md,
                      vertical: 11,
                    ),
                    onTap: _showNeedSheet,
                    last: true,
                  ),
              ],
            ),
          ),
          if (_bandAdvice != null)
            Padding(
              padding: const EdgeInsets.only(top: RfGap.xs),
              child: BandAdviceBanner(
                advice: _bandAdvice!,
                onApply: () => _applyBandAdvice(_bandAdvice!),
              ),
            ),
          const RfSectionTitle(index: '02', title: '材料工具'),
          RfCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                RfListRow(
                  title: '上传材料',
                  subtitle: '拍照 / 相册 / 粘贴 / 文件 / 链接',
                  icon: Icons.add_photo_alternate_outlined,
                  tintIndex: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: RfGap.md,
                    vertical: 11,
                  ),
                  onTap: _openUploadSheet,
                  last: sessions.isEmpty && _pendingImages.isEmpty,
                ),
                if (sessions.isNotEmpty)
                  RfListRow(
                    title: '继续上次会话',
                    subtitle: '暂存了 ${sessions.length} 条识别会话',
                    icon: Icons.history_rounded,
                    tintIndex: 2,
                    padding: const EdgeInsets.symmetric(
                      horizontal: RfGap.md,
                      vertical: 11,
                    ),
                    onTap: _showSavedSessions,
                    last: _pendingImages.isEmpty,
                  ),
              ],
            ),
          ),
          if (_pendingImages.isNotEmpty) ...<Widget>[
            const SizedBox(height: RfGap.sm),
            _buildPendingCard(),
          ],
          const RfSectionTitle(index: '03', title: '我的生词'),
          RfCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                RfListRow(
                  title: 'AI 生词定制文章',
                  subtitle: articleCount == 0
                      ? '用你收的生词现写一篇'
                      : '已有 $articleCount 篇',
                  icon: Icons.auto_stories_outlined,
                  tintIndex: 2,
                  padding: const EdgeInsets.symmetric(
                    horizontal: RfGap.md,
                    vertical: 11,
                  ),
                  onTap: _openAiArticle,
                ),
                RfListRow(
                  title: '我的词汇本',
                  subtitle: vocabCount == 0 ? '还没有生词' : '共 $vocabCount 个生词',
                  icon: Icons.folder_open_outlined,
                  tintIndex: 3,
                  padding: const EdgeInsets.symmetric(
                    horizontal: RfGap.md,
                    vertical: 11,
                  ),
                  onTap: _openVocabBook,
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: RfGap.xl),
        ],
      ),
    );
  }

  /// 日期眉标(只留日期与星期,给大标题做"眉")。
  String _dateLine() {
    final now = DateTime.now();
    const week = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
    return '${now.month} 月 ${now.day} 日 · ${week[now.weekday - 1]}';
  }

  /// 当前学习目标(未设置时给一句人话,不留空)。
  String get _goalText {
    final goal = LearnerModelStore.load().goal?.value;
    return (goal != null && goal.trim().isNotEmpty) ? goal.trim() : '未设目标';
  }

  /// Hero:有在读材料 = 「继续读」+ 真实封面;没有 = 「今天读什么」引导。
  Widget _buildContinueHero() {
    if (_shelfLoading) {
      return RfCard(child: RfLoading(label: '正在看你读到哪了…'));
    }
    final V4Skin s = V4Skin.of(context);
    final bool fish = s.flavor == V4Flavor.fish;
    final item = _continueItem;
    if (item == null) {
      return RfHeroCard(
        eyebrow: '今天读什么',
        title: '还没有在读的材料',
        meta: fish ? BigFishCopy.inputEmptyMeta : '挑一篇开始读,进度会记在这里',
        actionLabel: '去找材料',
        actionIcon: Icons.explore_outlined,
        onAction: _openFindMaterial,
        onTap: _openFindMaterial,
      );
    }
    final String title = item.titleCn.isNotEmpty ? item.titleCn : item.title;
    final List<String> meta = <String>[
      if (item.cefr.isNotEmpty) item.cefr,
      if (item.estMinutes > 0) '约 ${item.estMinutes} 分钟',
      if (item.wordCount > 0) '${item.wordCount} 词',
    ];
    final hero = RfHeroCard(
      eyebrow: '继续读',
      title: title,
      meta: meta.isEmpty ? null : meta.join(' · '),
      cover: MaterialCover(
        seed: title,
        kind: item.kind,
        imageUrl: _coverFor(item),
        width: 76,
        height: 76,
        radius: RfRadius.control,
        levelLabel: item.cefr.isEmpty ? null : item.cefr,
      ),
      trailingValue: item.percent > 0 ? '${item.percent.round()}%' : null,
      trailingLabel: item.percent > 0 ? '已读' : null,
      actionLabel: '继续读',
      actionIcon: Icons.arrow_forward_rounded,
      onAction: () => _openShelfItem(item),
      onTap: () => _openShelfItem(item),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (item.percent > 0)
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: (item.percent.clamp(0, 100)) / 100.0,
                minHeight: 5,
                backgroundColor:
                    s.hairline.withValues(alpha: s.dark ? 0.5 : 0.9),
              ),
            ),
          const SizedBox(height: RfGap.xs),
          // 「换一篇」+ 当前是"自动/手动"的说明（用户 12-14:
          // 「这个"继续读"的材料好像不会换？也不支持用户自己编辑换」）
          _resumeSwitchRow(s),
        ],
      ),
    );
    // 长按也能换（Card 上再点一下是"继续读"，所以只把长按借给"换一篇"）
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: _showResumePicker,
      child: hero,
    );
  }

  /// Hero 底部那行小动作：「换一篇」 · 自动/手动说明 ·（手动时）「回到自动」。
  Widget _resumeSwitchRow(V4Skin s) {
    final manual = _resumePin != null;
    final status = describeResumeChoice(
      manual: manual,
      staleDays: kResumeStaleDays,
      lastProgressAt: _continueUpdatedAt,
    );
    return Row(
      children: <Widget>[
        _resumePill(
          s,
          icon: Icons.swap_horiz_rounded,
          label: '换一篇',
          onTap: _showResumePicker,
        ),
        const SizedBox(width: RfGap.xs),
        Expanded(
          child: Text(
            status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              height: 1.35,
              color: manual ? s.accent : s.inkFaint,
              fontWeight: manual ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ),
        if (manual)
          _resumePill(
            s,
            icon: Icons.autorenew_rounded,
            label: '回到自动',
            onTap: () async {
              await ReadingResumePin.save(null);
              if (!mounted) return;
              setState(() => _resumePin = null);
              _snack('已回到自动:优先最近读过的那篇');
            },
          ),
      ],
    );
  }

  Widget _resumePill(
    V4Skin s, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: s.surfaceAlt,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: s.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 13, color: s.inkSoft),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: s.inkSoft,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 难度档选择弹层(v3 批 2,用户 11/01:"需要让用户自选难度并软件同步调整")。
  ///
  /// 为什么给每档写"体验描述"而不是只给 i+1/i+10/i+100:这几个符号对老用户
  /// 是黑话。用户自己说"我喜欢 i+100,因为短期能获得效果形成正反馈" ——
  /// 所以 i+100 的文案要写成"费劲但爽",而不是"硬啃/不推荐"。
  Future<void> _showNeedSheet() async {
    final V4Skin s = V4Skin.of(context);
    MaterialBand pending = _prefs.band;
    bool saved = false;
    BuildContext? sheetCtx;
    await showRfSheet<void>(
      context: context,
      title: '我想读多难？',
      subtitle: '会同步到推荐与练习。',
      body: (ctx) {
        sheetCtx = ctx;
        return StatefulBuilder(
          builder: (ctx, setSheet) => Column(
            children: <Widget>[
              for (final band in MaterialBand.values)
                RfListRow(
                  title: band.label,
                  subtitle: band.description,
                  showChevron: false,
                  trailing: Icon(
                    pending == band
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 18,
                    color: pending == band ? s.accent : s.inkFaint,
                  ),
                  last: band == MaterialBand.values.last,
                  onTap: () => setSheet(() => pending = band),
                ),
            ],
          ),
        );
      },
      primaryLabel: '保存',
      onPrimary: () {
        saved = true;
        if (sheetCtx != null) Navigator.of(sheetCtx!).maybePop();
      },
    );
    if (!mounted || !saved || pending == _prefs.band) return;
    setState(() {
      _prefs = _prefs.copyWith(band: pending);
      // 用户手动选过档后,按旧档算出的建议立刻过期 —— 收起,避免看到矛盾信息
      _bandAdvice = null;
    });
    await _prefs.save();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('难度档已切到 ${pending.label}：${pending.description}')),
    );
  }

  /// 一键应用难度建议:写偏好(与材料中心/输出共用同一份)+ 收起建议 + 可逆提示。
  ///
  /// 为什么不重新计算一遍建议:用户刚采纳了"升一档",立刻再算大概率又给出
  /// "升一档"(读完率还是高),会变成连环弹建议 —— 收起,等下次进页面再说。
  Future<void> _applyBandAdvice(BandAdvice advice) async {
    final suggestion = advice.suggestion;
    if (suggestion == null) return;
    final next = _prefs.copyWith(band: suggestion.band.materialBand);
    setState(() {
      _prefs = next;
      _bandAdvice = null;
    });
    final ok = await applyBandSuggestion(suggestion);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '已调到 ${suggestion.band.label},可随时在「我的需求」里改回'
              : '保存失败,请重试',
        ),
      ),
    );
  }

  /// 「上传材料」唯一入口:一个弹层里把五种上传方式并列出来。
  ///
  /// 为什么全部收进一个入口:用户 2026-12-10 反馈⑧"输入界面的拍照有两处入口,
  /// 需整合优化成一处";设计系统 §3.1 进一步要求"上传材料"是首页唯一工具入口。
  Future<void> _openUploadSheet() async {
    String? action;
    await showRfSheet<void>(
      context: context,
      title: '上传材料',
      body: (ctx) => Column(
        children: <Widget>[
          RfListRow(
            title: '拍一张',
            subtitle: '用手写稿 / 书页 / 屏幕直接拍',
            icon: Icons.photo_camera_outlined,
            tintIndex: 0,
            onTap: () {
              action = 'camera';
              Navigator.of(ctx).maybePop();
            },
          ),
          RfListRow(
            title: '从相册选',
            subtitle: '最多 $_maxImages 张,一次识别完',
            icon: Icons.photo_library_outlined,
            tintIndex: 1,
            onTap: () {
              action = 'gallery';
              Navigator.of(ctx).maybePop();
            },
          ),
          RfListRow(
            title: '粘贴文本',
            subtitle: '直接贴英文正文',
            icon: Icons.content_paste_go_outlined,
            tintIndex: 2,
            onTap: () {
              action = 'paste';
              Navigator.of(ctx).maybePop();
            },
          ),
          RfListRow(
            title: '从文件导入',
            subtitle: 'txt / md / srt / csv / json / html',
            icon: Icons.description_outlined,
            tintIndex: 3,
            onTap: () {
              action = 'file';
              Navigator.of(ctx).maybePop();
            },
          ),
          RfListRow(
            title: '从链接导入',
            subtitle: '论文页 / 期刊 / 新闻 / 博客',
            icon: Icons.link_rounded,
            tintIndex: 1,
            onTap: () {
              action = 'link';
              Navigator.of(ctx).maybePop();
            },
          ),
          RfListRow(
            title: '已导入的材料',
            subtitle: '自己导入的教材 / 论文 / 文章',
            icon: Icons.folder_open_outlined,
            tintIndex: 2,
            last: true,
            onTap: () {
              action = 'imported';
              Navigator.of(ctx).maybePop();
            },
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'camera':
        await _takePhoto();
      case 'gallery':
        await _pickFromGallery();
      case 'paste':
        await _importMaterial(ImportChannel.paste);
      case 'file':
        await _importMaterial(ImportChannel.file);
      case 'link':
        await _importMaterial(ImportChannel.link);
      case 'imported':
        _openImportedMaterials();
    }
  }

  /// 单通道导入:入库成功后直接进阅读器(用户导材料的目的就是读)。
  Future<void> _importMaterial(ImportChannel channel) async {
    final ingested = await MaterialImportFlow.run(
      context,
      model: LearnerModelStore.load(),
      channel: channel,
      dialogTitle: '上传材料',
    );
    if (ingested == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MaterialReaderScreen(materialId: ingested.materialId),
      ),
    );
    if (!mounted) return;
    _loadShelf();
    _loadBandAdvice();
  }

  /// 待提交图片卡:缩略图 + 开始识别 + (可选)标注出处。
  Widget _buildPendingCard() {
    final V4Skin s = V4Skin.of(context);
    return RfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.image_outlined, size: 18, color: s.accent),
              const SizedBox(width: RfGap.xs),
              Expanded(
                child: Text(
                  '待识别 ${_pendingImages.length} 张',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.rowTitle(s),
                ),
              ),
              RfTertiaryButton(
                label: '清空',
                onPressed: () => setState(() => _pendingImages.clear()),
              ),
            ],
          ),
          const SizedBox(height: RfGap.sm),
          _buildImageStrip(),
          const SizedBox(height: RfGap.sm),
          RfSecondaryButton(
            label: '开始识别(${_pendingImages.length} 张)',
            icon: Icons.auto_awesome,
            expand: true,
            onPressed: _submitImages,
          ),
          const SizedBox(height: RfGap.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: RfTertiaryButton(
              label: _sourceBook.isEmpty
                  ? '标注出处(可选)'
                  : '《$_sourceBook》p$_sourcePage',
              icon: _showBookInput
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              onPressed: () =>
                  setState(() => _showBookInput = !_showBookInput),
            ),
          ),
          if (_showBookInput) _buildBookInput(),
        ],
      ),
    );
  }

  /// 待提交图片缩略图(长按/点按预览,角上裁切/删除)。
  Widget _buildImageStrip() {
    final V4Skin s = V4Skin.of(context);
    return SizedBox(
      height: 72,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        itemCount: _pendingImages.length,
        separatorBuilder: (_, _) => const SizedBox(width: RfGap.xs),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => _showImagePreview(i),
          child: Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(RfRadius.tile),
                child: Image.file(
                  _pendingImages[i],
                  width: 64,
                  height: 72,
                  // P3:64×72 的缩略图按 128px 解码即可,原图直解是低端机 OOM 的主因
                  cacheWidth: 128,
                  fit: BoxFit.cover,
                ),
              ),
              Positioned(
                top: 2,
                right: 2,
                child: GestureDetector(
                  onTap: () => _removePendingImage(i),
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: s.ink.withValues(alpha: 0.55),
                    ),
                    child: const Icon(Icons.close, size: 12, color: Colors.white),
                  ),
                ),
              ),
              Positioned(
                bottom: 2,
                right: 2,
                child: GestureDetector(
                  onTap: () async {
                    final cropped = await _cropImage(_pendingImages[i]);
                    if (cropped != null && mounted) {
                      setState(() => _pendingImages[i] = cropped);
                    }
                  },
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: s.ink.withValues(alpha: 0.55),
                    ),
                    child:
                        const Icon(Icons.crop, size: 11, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBookInput() {
    return Padding(
      padding: const EdgeInsets.only(top: RfGap.xs),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: TextField(
              decoration: const InputDecoration(
                labelText: '书名',
                hintText: '如：哈利波特与魔法石',
                isDense: true,
              ),
              onChanged: (v) => _sourceBook = v,
            ),
          ),
          const SizedBox(width: RfGap.sm),
          Expanded(
            flex: 1,
            child: TextField(
              decoration: const InputDecoration(
                labelText: '页码',
                hintText: 'p23',
                isDense: true,
              ),
              keyboardType: TextInputType.number,
              onChanged: (v) => _sourcePage = v,
            ),
          ),
        ],
      ),
    );
  }

  /// 拍照。
  Future<void> _takePhoto() async {
    if (_pendingImages.length >= _maxImages) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('最多$_maxImages张图片')));
      return;
    }
    try {
      // B0-3(2026-11-01):从 1024/q50 提到 **1600/q85**,与结果页「追加图片」
      // 入口统一。1600 是"识别率"与"内存峰值"的中点。
      final XFile? photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (photo != null && mounted) {
        setState(() => _pendingImages.add(File(photo.path)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('相机错误：$e')));
      }
    }
  }

  /// 相册多选。
  Future<void> _pickFromGallery() async {
    if (_pendingImages.length >= _maxImages) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('最多$_maxImages张图片')));
      return;
    }
    try {
      final List<XFile> images = await _picker.pickMultiImage(
        imageQuality: 85,
        maxWidth: 1600,
        limit: _maxImages - _pendingImages.length,
      );
      if (images.isNotEmpty && mounted) {
        final files = images
            .take(_maxImages - _pendingImages.length)
            .map((x) => File(x.path))
            .toList();
        setState(() => _pendingImages.addAll(files));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('选择图片错误：$e')));
      }
    }
  }

  /// 调用系统裁剪界面。返回裁剪后的文件，用户取消则返回 null。
  Future<File?> _cropImage(File imageFile, {String? label}) async {
    try {
      final cropped = await ImageCropper().cropImage(
        sourcePath: imageFile.path,
        maxWidth: 1024,
        maxHeight: 2048,
        compressQuality: 70,
        compressFormat: ImageCompressFormat.jpg,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: label != null ? '裁剪 $label' : '裁剪图片',
            toolbarColor: const Color(0xFF1A1A2E),
            toolbarWidgetColor: Colors.white,
            initAspectRatio: CropAspectRatioPreset.original,
            lockAspectRatio: false,
          ),
        ],
      );
      if (cropped != null) return File(cropped.path);
      return null;
    } catch (e) {
      debugPrint('ReadFlow crop failed: $e');
      return imageFile;
    }
  }

  void _removePendingImage(int index) {
    setState(() => _pendingImages.removeAt(index));
  }

  // ═══════════════ 暂存会话 ═══════════════

  /// 已暂存的会话列表(最新在前)
  List<SavedSession> get _savedSessions {
    try {
      final box = Hive.box(AppConstants.hiveBoxSettings);
      final raw = box.get(AppConstants.keySavedSessions);
      if (raw is List) {
        // Hive 读回的嵌套 Map 是 _Map<dynamic, dynamic>,不能直接
        // as Map<String, dynamic> 强转(会抛)——必须 .from 重建
        return raw
            .map((e) => SavedSession.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  /// 会话列表弹窗:点选恢复,可删除
  void _showSavedSessions() {
    showRfSheet<void>(
      context: context,
      title: '暂存的会话',
      subtitle: '点一条恢复识别结果,或清空全部',
      body: (ctx) {
        final sessions = _savedSessions;
        if (sessions.isEmpty) {
          return const RfEmptyState(
            title: '暂无暂存的会话',
            hint: '识别页选「暂时离开」后会存在这里',
            icon: Icons.chat_bubble_outline_rounded,
          );
        }
        return Column(
          children: <Widget>[
            for (var i = 0; i < sessions.length; i++)
              RfListRow(
                title: sessions[i].title,
                subtitle: sessions[i].dateLabel,
                icon: Icons.chat_bubble_outline_rounded,
                tintIndex: i % 4,
                showChevron: false,
                last: i == sessions.length - 1,
                trailing: RfHeaderAction(
                  icon: Icons.delete_outline_rounded,
                  size: 17,
                  onTap: () {
                    final box = Hive.box(AppConstants.hiveBoxSettings);
                    final rest =
                        sessions.where((x) => x.id != sessions[i].id).toList();
                    box.put(
                      AppConstants.keySavedSessions,
                      rest.map((x) => x.toJson()).toList(),
                    );
                    Navigator.of(ctx).maybePop();
                    if (mounted) setState(() {});
                  },
                ),
                onTap: () {
                  Navigator.of(ctx).maybePop();
                  _resumeSession(sessions[i]);
                },
              ),
          ],
        );
      },
    );
  }

  /// 恢复会话:从结果 photoPath 重建图片文件列表(只保留仍存在的副本),
  /// 以恢复模式打开结果页 — 识别结果与追问消息一并还原。
  void _resumeSession(SavedSession s) {
    final files = <File>[];
    for (final m in s.results) {
      // Vocabulary.toMap() 序列化为 snake_case('photo_path');
      // 兼容老数据的 camelCase('photoPath')
      final p = (m['photo_path'] ?? m['photoPath']) as String?;
      if (p == null || p.isEmpty) continue;
      final f = File(p);
      if (f.existsSync() && !files.any((x) => x.path == p)) {
        files.add(f);
      }
    }
    // 暂存会话是**一次性的草稿** —— 恢复后必须从暂存列表里删掉,
    // 否则它会一直挂在那里(用户明明在退出时选了「不保存」)。
    try {
      final box = Hive.box(AppConstants.hiveBoxSettings);
      final rest = _savedSessions.where((x) => x.id != s.id).toList();
      box.put(
        AppConstants.keySavedSessions,
        rest.map((x) => x.toJson()).toList(),
      );
      setState(() {});
    } catch (e) {
      debugPrint('ReadFlow 消费暂存会话失败(不影响恢复): $e');
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProcessChatScreen(
          imageFiles: files,
          sourceBook: s.sourceBook,
          sourcePage: s.sourcePage,
          analysisMode: s.analysisMode,
          restoreSession: s,
        ),
      ),
    ).then((_) {
      if (mounted) setState(() {});
    });
  }

  /// 点击缩略图 → 大图预览弹窗，可放大查看、裁剪
  void _showImagePreview(int index) {
    final file = _pendingImages[index];
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black87,
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (ctx, anim, secAnim) => _ImagePreviewPage(
          file: file,
          index: index,
          onCrop: _onCropFromPreview,
        ),
        transitionsBuilder: (ctx, anim, secAnim, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  /// 预览页中触发的裁剪 → 等待裁剪完成 → pop 回主页 → 替换图片
  Future<void> _onCropFromPreview(int index) async {
    final cropped = await _cropImage(_pendingImages[index]);
    if (cropped != null && mounted) {
      setState(() => _pendingImages[index] = cropped);
    }
  }

  void _submitImages() async {
    if (_pendingImages.isEmpty) return;

    // 弹出分析模式选择
    final mode = await showAnalysisModePicker(context);
    if (mode == null || !mounted) return; // 用户取消

    final files = List<File>.from(_pendingImages);
    _processImages(files, analysisMode: mode);
  }

  Future<void> _processImages(
    List<File> imageFiles, {
    String analysisMode = AppConstants.analysisModeMarked,
  }) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ProcessChatScreen(
          imageFiles: imageFiles,
          sourceBook: _sourceBook.isNotEmpty ? _sourceBook : null,
          sourcePage: _sourcePage.isNotEmpty ? _sourcePage : null,
          analysisMode: analysisMode,
        ),
      ),
    );

    if (mounted) {
      // 从识图页返回后始终清空待提交图片（用户可在识图页内重试，无需保留）
      setState(() => _pendingImages.clear());
      await context.read<VocabProvider>().loadVocabularies();
      if (!mounted) return;
      if (saved == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('生词已保存'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }
}

/// 图片大图预览页 — 点击缩略图弹出，支持放大查看和裁剪入口
class _ImagePreviewPage extends StatelessWidget {
  final File file;
  final int index;
  final Future<void> Function(int index) onCrop;

  const _ImagePreviewPage({
    required this.file,
    required this.index,
    required this.onCrop,
  });

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // 全屏图片（可交互）
          Center(
            child: InteractiveViewer(
              maxScale: 5.0,
              child: Image.file(
                file,
                width: size.width,
                // P3:按屏幕宽度解码,别把 12MP 原图整张解进内存(约 48MB/张)
                cacheWidth:
                    (size.width * MediaQuery.devicePixelRatioOf(context))
                        .round()
                        .clamp(320, 2048),
                fit: BoxFit.contain,
              ),
            ),
          ),
          // 顶部关闭按钮
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 8,
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black54,
                ),
                child: const Icon(Icons.close, color: Colors.white, size: 20),
              ),
            ),
          ),
          // 底部裁剪按钮
          Positioned(
            bottom: MediaQuery.of(context).padding.bottom + 20,
            left: 0,
            right: 0,
            child: Center(
              child: ElevatedButton.icon(
                onPressed: () async {
                  Navigator.pop(context); // 先关预览
                  await onCrop(index);
                },
                icon: const Icon(Icons.crop, size: 18),
                label: const Text('裁剪图片'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black87,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
