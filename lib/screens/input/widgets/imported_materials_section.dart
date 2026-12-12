import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/database.dart';
import '../../../services/learner_model_store.dart';
import '../../../services/material_library.dart';
import '../../../services/material_source.dart';
import '../../../widgets/material_cover.dart';
import '../../../widgets/rf/rf.dart';

import '../material_import_flow.dart';
import '../material_reader_screen.dart';

/// 「已导入的材料」(v2.9,用户 10/2 第 5 条)。
///
/// 用户原话:"'我的学习材料'现在本质是个**词汇本**,需改为
/// **'材料导入'**(支持用户外部导入材料,并保存,软件内阅读,比如我导入一本新视野的
/// 电子版教材——所以你要做好**分类、前端、数据库**等问题)
/// **'我的词汇本'**(然后子功能就是现有的教程、等等这些逻辑)"
///
/// 于是原来的「我的学习材料」一分为二:
/// - **本组件 = 已导入的材料**:外部导入的材料本体(教材 / 论文 / 文章),
///   可以分组(如「新视野教材」)、重命名分组、删除分组,点开就是阅读器;
/// - `MyMaterialsSection` = 我的词汇本:原有按分类/教材的**生词**逻辑,原样保留。
///
/// v2.32:输入首页只留「上传材料」一个入口,这份列表成为
/// [ImportedMaterialsScreen] 的正文;卡片/行/弹层统一到 Rf 层。
class ImportedMaterialsSection extends StatefulWidget {
  const ImportedMaterialsSection({super.key});

  @override
  State<ImportedMaterialsSection> createState() =>
      _ImportedMaterialsSectionState();
}

class _ImportedMaterialsSectionState extends State<ImportedMaterialsSection> {
  List<ShelfItem> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      // v2.10 修(用户 10/4 第 3 条):这里**只放用户自己导入的材料**。
      // 旧实现用 shelf() 拉全库,材料中心点过的公版书/论文/外刊全跑进来了。
      final items = await MaterialLibrary.importedShelf(limit: 200);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      debugPrint('读取已导入材料失败: $e');
    }
  }

  /// 分组:先按用户自定义分组名,其余按来源归一类
  Map<String, List<ShelfItem>> get _groups {
    final out = <String, List<ShelfItem>>{};
    for (final m in _items) {
      final key =
          (m.group ?? '').trim().isEmpty ? _originLabel(m) : m.group!.trim();
      out.putIfAbsent(key, () => []).add(m);
    }
    // 组名按材料数倒序,"其它"垫底
    final keys = out.keys.toList()
      ..sort((a, b) {
        if (a == '其它材料') return 1;
        if (b == '其它材料') return -1;
        return out[b]!.length.compareTo(out[a]!.length);
      });
    return {for (final k in keys) k: out[k]!};
  }

  String _originLabel(ShelfItem m) {
    if (m.kind == 'book') return '公版书';
    if (m.kind == 'paper') return '论文';
    if (m.kind == 'news' || m.kind == 'podcast') return '外刊';
    return '其它材料';
  }

  Future<void> _import() async {
    // v2.31:收窄导入通道 —— 不再提供「从图片提取」(image)。
    // 拍照/相册的唯一入口是输入首页「上传材料」弹层。
    final ingested = await MaterialImportFlow.run(
      context,
      model: LearnerModelStore.load(),
      channels: const <ImportChannel>[
        ImportChannel.paste,
        ImportChannel.file,
        ImportChannel.link,
      ],
      dialogTitle: '导入材料',
    );
    if (ingested == null || !mounted) return;
    await _load();
    if (!mounted) return;
    // 导完立刻打开阅读器:用户导材料的目的就是读,不该再点一次
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MaterialReaderScreen(materialId: ingested.materialId),
      ),
    );
    if (!mounted) return;
    await _load();
  }

  Future<void> _openReader(int id) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MaterialReaderScreen(materialId: id)),
    );
    if (!mounted) return;
    await _load();
  }

  /// 读一个分类名(改单份分类 / 重命名整组共用)。
  Future<String?> _askGroupName({required String title, String initial = ''}) async {
    final ctrl = TextEditingController(text: initial);
    BuildContext? sheetCtx;
    final name = await showRfSheet<String>(
      context: context,
      title: title,
      subtitle: '分类名由你自己定,如「新视野教材」「考研阅读」',
      body: (ctx) {
        sheetCtx = ctx;
        return TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '分类名',
            hintText: '如:新视野教材 / 考研阅读 / 论文',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        );
      },
      primaryLabel: '保存',
      onPrimary: () {
        final ctx = sheetCtx;
        if (ctx != null) Navigator.of(ctx).pop(ctrl.text.trim());
      },
    );
    // 弹层退出动画还没走完时 controller 仍被 TextField 引用,帧后再释放
    WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.dispose());
    return name;
  }

  /// 给材料分组/改名(用户 5 条说的"分类")
  Future<void> _setGroup(ShelfItem m) async {
    final name = await _askGroupName(title: '归到哪个分类?', initial: m.group ?? '');
    if (name == null || !mounted) return;
    await DatabaseService.setMaterialGroup(m.id, name);
    if (!mounted) return;
    await _load();
  }

  /// 整组操作:重命名(改名所有同组材料)/ 删除分组(只解组,不删材料)
  Future<void> _groupActions(String group, List<ShelfItem> items) async {
    String? action;
    await showRfSheet<void>(
      context: context,
      title: '「$group」',
      subtitle: '${items.length} 份材料 · 只动分组,不删材料',
      body: (ctx) => Column(
        children: <Widget>[
          RfListRow(
            title: '重命名分组',
            subtitle: '组里 ${items.length} 份材料一起改名',
            icon: Icons.drive_file_rename_outline_rounded,
            onTap: () {
              action = 'rename';
              Navigator.of(ctx).maybePop();
            },
          ),
          RfListRow(
            title: '解散这个分组',
            subtitle: '材料都留着,回到按来源自动分的组里',
            icon: Icons.folder_off_outlined,
            tintIndex: 3,
            last: true,
            onTap: () {
              action = 'detach';
              Navigator.of(ctx).maybePop();
            },
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'rename') {
      final name = await _askGroupName(title: '重命名分组', initial: group);
      if (name == null || !mounted) return;
      for (final m in items) {
        await DatabaseService.setMaterialGroup(m.id, name);
      }
    } else {
      for (final m in items) {
        await DatabaseService.setMaterialGroup(m.id, null);
      }
    }
    if (!mounted) return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final groups = _groups;
    if (_loading) {
      return const RfLoading(label: '正在读取已导入的材料…');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RfCard(
          padding: EdgeInsets.zero,
          child: RfListRow(
            title: '导入新材料',
            subtitle: '粘贴文本 / 文件 / 网页链接,导完直接进阅读器',
            icon: Icons.upload_file_outlined,
            tintIndex: 1,
            last: true,
            onTap: _import,
          ),
        ),
        if (groups.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: RfGap.sm),
            child: RfEmptyState(
              title: '还没有导入的材料',
              hint: '可以导入:TXT / MD 文件、粘贴文本、网页链接。导入时填个分类名,以后按分类找。',
              icon: Icons.folder_open_outlined,
            ),
          )
        else
          for (final entry in groups.entries) ...<Widget>[
            RfSectionTitle(
              title: entry.key,
              action: entry.value.any((m) => (m.group ?? '').trim().isNotEmpty)
                  ? RfTertiaryButton(
                      label: '管理',
                      onPressed: () => _groupActions(entry.key, entry.value),
                    )
                  : Text(
                      '${entry.value.length} 份',
                      style: RfType.meta(s),
                    ),
            ),
            RfCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < entry.value.length; i++)
                    _buildRow(
                      entry.value[i],
                      last: i == entry.value.length - 1,
                    ),
                ],
              ),
            ),
          ],
        const SizedBox(height: RfGap.xl),
      ],
    );
  }

  Widget _buildRow(ShelfItem m, {required bool last}) {
    final int lv = MaterialLevel.of(m.cefr, kind: m.kind);
    return RfListRow(
      title: m.title,
      subtitle:
          'Lv$lv · ${m.wordCount} 词 · 约 ${m.estMinutes} 分钟 · ${m.progressLabel}',
      showChevron: false,
      last: last,
      trailing: RfHeaderAction(
        icon: Icons.folder_outlined,
        size: 17,
        tooltip: '改分类',
        onTap: () => _setGroup(m),
      ),
      titleWidget: Row(
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(RfRadius.tile),
            child: MaterialCover(
              seed: m.title,
              kind: m.kind,
              imageUrl: MaterialSourceService.coverFor(
                storedCoverUrl: m.coverUrl,
                sourceUrl: m.url,
              ),
              width: 34,
              height: 34,
              radius: RfRadius.tile,
            ),
          ),
          const SizedBox(width: RfGap.sm),
          Expanded(
            child: Text(
              m.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RfType.rowTitle(V4Skin.of(context)),
            ),
          ),
        ],
      ),
      onTap: () => _openReader(m.id),
    );
  }
}
