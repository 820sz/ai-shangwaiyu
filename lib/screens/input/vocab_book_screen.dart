import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/vocab_provider.dart';
import '../../widgets/rf/rf.dart';
import 'widgets/my_materials_section.dart';

/// 「我的词汇本」二级页(v2.32 前端统一)。
///
/// 输入首页只留一行入口(带"共 N 个生词"),分类浏览、批量操作、导出都在这一页。
/// 从首页砖块改成独立二级页的原因:§3.1 要求一级入口 ≤5,
/// 而词汇本本身有分类 + 批量删除 + 导出,塞在首页会稀释"今天读什么"。
class VocabBookScreen extends StatelessWidget {
  const VocabBookScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final int count = context.watch<VocabProvider>().vocabularies.length;
    return RfPage(
      title: '我的词汇本',
      eyebrow: count == 0 ? '还没有生词' : '共 $count 个生词 · 按分类浏览',
      body: const MyMaterialsSection(),
    );
  }
}
