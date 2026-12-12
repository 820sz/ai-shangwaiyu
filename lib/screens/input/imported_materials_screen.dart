import 'package:flutter/material.dart';

import '../../widgets/rf/rf.dart';
import 'widgets/imported_materials_section.dart';

/// 「已导入的材料」二级页(v2.32 前端统一)。
///
/// 为什么单独一页:输入首页 v2.32 的 IA 只留 5 个一级入口
/// (继续读 / 找材料 / 上传材料 / AI 生词定制文章 / 我的词汇本),
/// "已导入材料"不是一级入口,收进「上传材料」弹层里点进来
/// —— 同一份列表、同一套分组/改名/删除功能,只是入口从首页砖块换成一行。
class ImportedMaterialsScreen extends StatelessWidget {
  const ImportedMaterialsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const RfPage(
      title: '已导入的材料',
      eyebrow: '自己导入的教材 / 论文 / 文章',
      body: ImportedMaterialsSection(),
    );
  }
}
