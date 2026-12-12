import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/v4_theme.dart';
import '../../models/vocabulary.dart';
import '../../providers/vocab_provider.dart';
import '../../services/word_frequency.dart';
import '../../widgets/rf/rf.dart';
import '../../widgets/vocab_card.dart';
import '../input/widgets/category_picker.dart';
import '../input/widgets/sub_category_input.dart';
import 'vocab_detail.dart';

/// 生词本（v2.32 统一骨架）。
///
/// 结构只做两件事：
/// 1. 页面壳换成 [RfPage]（返回钮/标题/两个页头动作），筛选条进 `subHeader`；
/// 2. 列表仍用 [VocabCard]（语音线负责，v2.31.1 修过"竖排"），本页只负责
///    "标题 1 行 + 副标 1 行 + 右侧值/箭头"的列表节奏与空态。
///
/// 业务不动：多选、批量移动（分类 + 子分类两步，取消 = 整件事取消）、
/// 批量删除（二次确认）、搜索、按书/类型筛选、词频校验，全部保留原有逻辑。
class VocabListScreen extends StatefulWidget {
  final String? sourceBook;

  const VocabListScreen({super.key, this.sourceBook});

  @override
  State<VocabListScreen> createState() => _VocabListScreenState();
}

class _VocabListScreenState extends State<VocabListScreen> {
  String _selectedBook = '全部';
  String _selectedType = '全部';
  String _searchQuery = '';
  bool _showSearch = false;
  final _searchCtrl = TextEditingController();

  // ── 多选模式 ──
  bool _selectionMode = false;
  final Set<int> _selectedIds = {};

  // ── 防竞态：每次换筛选条件 generation+1，结果只认最新一代 ──
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    if (widget.sourceBook != null) {
      _selectedBook = widget.sourceBook!;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // P2-10:进页立刻返回时 element 已 deactivate,
      // 不加这道判断会抛错并被 CrashLogger 记成"崩溃",污染诊断日志
      if (!mounted) return;
      context.read<VocabProvider>().loadVocabularies(
            sourceBook: _selectedBook == '全部' ? null : _selectedBook,
          );
      // v2.4(B2):原型备注要用内嵌词频表校验候选词是否真词 ——
      // 先把它加载好再重绘一次,否则列表里"有时有括号有时没有"
      if (!WordFrequency.isLoaded) {
        await WordFrequency.ensureLoaded();
        if (mounted) setState(() {});
      }
    });
  }

  @override
  void dispose() {
    // P2-13:此前没有 dispose → 反复进出"生词本"会累积泄漏控制器
    _searchCtrl.dispose();
    super.dispose();
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  void _toggleSelect(int id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) _selectionMode = false;
      } else {
        _selectedIds.add(id);
        if (!_selectionMode) _selectionMode = true;
      }
    });
  }

  Future<void> _batchDelete() async {
    if (_selectedIds.isEmpty) return;
    final bool ok = await showRfConfirm(
      context,
      title: '删除 ${_selectedIds.length} 个生词?',
      message: '删除后无法恢复；已生成的复习记录不会保留。',
      confirmLabel: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    final provider = context.read<VocabProvider>();
    await Future.wait(
        _selectedIds.toList().map((id) => provider.deleteVocabulary(id)));
    if (mounted) _exitSelectionMode();
  }

  Future<void> _batchMove() async {
    if (_selectedIds.isEmpty) return;
    // 1. 选目标分类
    final category = await showCategoryPicker(context);
    if (category == null || !mounted) return;
    // 2. 选子分类信息。
    //    v2.4(A6)修复:原来**取消这一步也会照常移动**,结果是"分类改了、
    //    material_path 没改" —— 词在「我的学习材料」里仍然挂在「未归类」,
    //    用户以为归类没生效。现在取消 = 整件事取消。
    final provider = context.read<VocabProvider>();
    final prefillSource = _commonSourceBook(provider);
    final subInfo = await showSubCategoryInput(
      context,
      category: category,
      prefill: prefillSource,
    );
    if (!mounted) return;
    if (subInfo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已取消:没有填材料名/页码,生词不会被移动'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    await Future.wait(_selectedIds.toList().map((id) => provider.updateVocabulary(
        id,
        category: category,
        materialPath: subInfo.materialPath,
        sourceBook: subInfo.materialName,
        sourcePage: subInfo.sourcePage)));
    if (mounted) {
      final count = _selectedIds.length; // 先存计数，再清选择
      final hasSourceBookOverwrite = subInfo.materialName.isNotEmpty;
      _exitSelectionMode();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(hasSourceBookOverwrite
              ? '已将 $count 个生词移至「$category / ${subInfo.materialName}」'
              : '已将 $count 个生词移至「$category」'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// 选中词条的共同出处(用于预填子分类对话框,省得重新手打书名)
  String _commonSourceBook(VocabProvider provider) {
    final books = <String>{};
    for (final v in provider.vocabularies) {
      if (v.id == null || !_selectedIds.contains(v.id)) continue;
      final b = (v.sourceBook ?? '').trim();
      if (b.isNotEmpty) books.add(b);
    }
    return books.length == 1 ? books.first : '';
  }

  void _toggleSelectAll(List<dynamic> items) {
    setState(() {
      if (_selectedIds.length == items.length) {
        _selectedIds.clear();
        _selectionMode = false;
      } else {
        _selectedIds.addAll(items.map((v) => v.id as int).toList());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final vocab = context.watch<VocabProvider>();

    // 筛选
    var items =
        _searchQuery.isEmpty ? vocab.vocabularies : vocab.search(_searchQuery);
    if (_selectedType != '全部') {
      final typeMap = {'单词': 'word', '短语': 'phrase', '句子': 'sentence'};
      items = items.where((v) => v.wordType == typeMap[_selectedType]).toList();
    }

    final V4Skin s = V4Skin.of(context);
    return RfPage(
      back: true,
      // 多选时返回 = 退出多选（保留原有"返回不误退出页面"的手感）
      onBack: _selectionMode ? _exitSelectionMode : null,
      eyebrow: _selectionMode
          ? '选中的词可以批量移动或删除'
          : '共 ${vocab.vocabularies.length} 个生词',
      title: _selectionMode ? '已选 ${_selectedIds.length} 项' : '生词本',
      actions: _selectionMode
          ? <Widget>[
              RfHeaderAction(
                icon: Icons.drive_file_move_outlined,
                tooltip: '移动到其他分类',
                glass: true,
                onTap: _batchMove,
              ),
              RfHeaderAction(
                icon: Icons.delete_outline_rounded,
                tooltip: '批量删除',
                glass: true,
                onTap: _batchDelete,
              ),
            ]
          : <Widget>[
              RfHeaderAction(
                icon: _showSearch ? Icons.close_rounded : Icons.search_rounded,
                tooltip: '搜索生词',
                glass: true,
                onTap: () {
                  setState(() {
                    _showSearch = !_showSearch;
                    if (!_showSearch) {
                      _searchQuery = '';
                      _searchCtrl.clear();
                    }
                  });
                },
              ),
            ],
      subHeader: _buildSubHeader(vocab, s, items),
      scroll: false,
      body: Column(
        children: <Widget>[
          // 统计行：真实数量 + 当前书（不是装饰）
          if (!_selectionMode &&
              _searchQuery.isEmpty &&
              _selectedType == '全部')
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '共 ${items.length} 个生词',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: RfType.meta(s),
                    ),
                  ),
                  if (_selectedBook != '全部')
                    Flexible(
                      child: Text(
                        '《$_selectedBook》',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: RfType.meta(s).copyWith(color: s.ink),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: items.isEmpty
                ? RfEmptyState(
                    icon: Icons.inbox_outlined,
                    title: _searchQuery.isEmpty ? '还没有生词' : '没有匹配结果',
                    hint: _searchQuery.isEmpty
                        ? '在输入页拍照取词或粘贴单词，收词后会出现在这里。'
                        : '换个关键词，或清掉下面的筛选。',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 28),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final v = items[index];
                      final isSelected = _selectedIds.contains(v.id);
                      return VocabCard(
                        vocab: v,
                        selected: _selectionMode ? isSelected : null,
                        onTap: () {
                          if (_selectionMode) {
                            _toggleSelect(v.id!);
                          } else {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => VocabDetailScreen(vocab: v),
                              ),
                            );
                          }
                        },
                        onLongPress: () => _toggleSelect(v.id!),
                        onDelete: () {
                          context
                              .read<VocabProvider>()
                              .deleteVocabulary(v.id!);
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  /// 页头下的固定条：搜索框 / 筛选胶囊 / 多选工具条（三者互斥）。
  Widget _buildSubHeader(VocabProvider vocab, V4Skin s, List<dynamic> items) {
    if (_selectionMode) {
      return SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: <Widget>[
            RfPillButton(
              label: _selectedIds.length == items.length ? '取消全选' : '全选',
              icon: Icons.select_all_rounded,
              onTap: () => _toggleSelectAll(items),
            ),
          ],
        ),
      );
    }
    if (_showSearch) {
      return TextField(
        controller: _searchCtrl,
        autofocus: true,
        style: RfType.label(s).copyWith(fontSize: 14),
        decoration: const InputDecoration(
          hintText: '搜索生词…',
          prefixIcon: Icon(Icons.search_rounded, size: 18),
          isDense: true,
        ),
        onChanged: (v) => setState(() => _searchQuery = v),
        onSubmitted: (_) => setState(() {}),
      );
    }
    // 筛选条：书 + 类型两组，横向滚动（一屏放不下时也不换行/不挤压）
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          for (final String book in <String>['全部', ...vocab.bookList]) ...<Widget>[
            RfPillButton(
              label: book == '全部' ? '全部书' : book,
              selected: _selectedBook == book,
              onTap: () {
                setState(() => _selectedBook = book);
                final gen = ++_loadGeneration;
                context.read<VocabProvider>().loadVocabularies(
                      sourceBook: book == '全部' ? null : book,
                    ).then((_) {
                  if (!mounted || gen != _loadGeneration) return;
                  setState(() {});
                });
              },
            ),
            const SizedBox(width: RfGap.xs),
          ],
          Container(
            width: 1,
            height: 24,
            margin: const EdgeInsets.symmetric(horizontal: RfGap.xs),
            color: s.hairline,
          ),
          for (final String type in <String>['全部', '单词', '短语', '句子']) ...<Widget>[
            RfPillButton(
              label: type,
              selected: _selectedType == type,
              onTap: () => setState(() => _selectedType = type),
            ),
            const SizedBox(width: RfGap.xs),
          ],
        ],
      ),
    );
  }
}
