import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/article_provider.dart';
import '../../widgets/rf/rf.dart';
import 'widgets/ai_article_section.dart';

/// 「AI 生词定制文章」二级页(v2.32 前端统一)。
///
/// 输入首页只留一行入口(带"已有 N 篇"),生成/查看/删除都在这一页,
/// 与其它二级页同一套 `RfPage` 页头(以前是首页里一个 ExpansionTile 卡)。
class AiArticleScreen extends StatefulWidget {
  const AiArticleScreen({super.key});

  @override
  State<AiArticleScreen> createState() => _AiArticleScreenState();
}

class _AiArticleScreenState extends State<AiArticleScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<ArticleProvider>().loadArticles();
    });
  }

  @override
  Widget build(BuildContext context) {
    final int count = context.watch<ArticleProvider>().articles.length;
    return RfPage(
      title: 'AI 生词定制文章',
      eyebrow: count == 0 ? '用你收的生词现写一篇' : '已有 $count 篇 · 用生词现写一篇',
      body: const AiArticleSection(),
    );
  }
}
