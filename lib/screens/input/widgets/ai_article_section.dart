import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/article.dart';
import '../../../providers/article_provider.dart';
import '../../../providers/vocab_provider.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/waiting.dart';
import '../../output/article_reader.dart';

/// 特色功能 · AI 生词定制文章(v1.8.0:从「输出」页迁到「输入」页)。
///
/// 用生词本里的词现写一篇文章,读它 = 在语境里复习自己的生词。
class AiArticleSection extends StatefulWidget {
  const AiArticleSection({super.key});

  @override
  State<AiArticleSection> createState() => _AiArticleSectionState();
}

class _AiArticleSectionState extends State<AiArticleSection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // P2-10:进页立刻返回时 element 已 deactivate,这里直接用 context 会抛错,
      // 被 CrashLogger 记成"崩溃"污染诊断日志
      if (!mounted) return;
      context.read<ArticleProvider>().loadArticles();
    });
  }

  Future<void> _generate() async {
    final vocab = context.read<VocabProvider>();
    final articleProv = context.read<ArticleProvider>();

    await vocab.loadVocabularies();
    final candidates = vocab.vocabularies
        .where((v) => v.masteryLevel != 2)
        .take(20)
        .toList();

    if (candidates.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('还没有足够的生词，先去拍几张照片取词吧')),
        );
      }
      return;
    }

    final article = await articleProv.generateArticle(
      candidates
          .map(
            (v) => {
              'id': v.id?.toString() ?? '',
              'word': v.word,
              'translation': v.translation ?? '',
            },
          )
          .toList(),
    );

    if (!mounted) return;
    if (article != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已生成《${article.title}》')),
      );
    } else if (articleProv.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(articleProv.error!)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final articleProv = context.watch<ArticleProvider>();
    final articles = articleProv.articles;

    // v2.7(第 1 条):改用统一的 AppCard —— 与「材料中心」「上传分析材料」同一套
    // 圆角/内边距/外边距。旧写法是 `Card(margin: h16, radius 12)` + `tilePadding 16`,
    // 与同页其他卡片的左边缘差 16px、圆角差 4px,用户看到的就是"大小不统一"。
    return AppCard(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        initiallyExpanded: false,
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        leading: Icon(Icons.auto_stories, color: theme.colorScheme.primary),
        // v2.31.1：外层已有区块标题「AI 生词定制文章」，卡内不再重复长标题，
        // 只保留一句状态（避免标题换行/与图标挤在一起）。
        title: Text(
          articles.isEmpty ? '用生词写一篇' : '生成或查看',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          articles.isEmpty ? '用你收的生词现写一篇' : '已有 ${articles.length} 篇',
          style: const TextStyle(fontSize: 12),
        ),
        children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: articleProv.generating ? null : _generate,
              icon: articleProv.generating
                  // 按钮内联位 16×16,骨架屏放这里只会是一条脏灰线;
                  // 用三点跳动,文案同时已变成"AI 正在写…",状态不会被误解。
                  ? const ThinkingDots(label: '', compact: true)
                  : const Icon(Icons.auto_awesome, size: 18),
              label: Text(articleProv.generating ? 'AI 正在写…' : '生成文章'),
            ),
          ),
          if (articles.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '生成的文章会出现在这里，点开可精读',
                style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
              ),
            )
          else
            ...articles.take(10).map((a) => _articleTile(theme, a)),
        ],
      ),
    );
  }

  Widget _articleTile(ThemeData theme, Article a) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        Icons.article_outlined,
        size: 20,
        color: theme.colorScheme.primary,
      ),
      title: Text(
        a.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        '${a.vocabCount} 生词 · ${a.createdAt.month}/${a.createdAt.day}',
        style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
      ),
      trailing: IconButton(
        tooltip: '删除',
        icon: const Icon(Icons.delete_outline, size: 16),
        onPressed: () => _confirmDelete(a),
      ),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ArticleReaderScreen(article: a)),
        ).then((_) => context.read<ArticleProvider>().loadArticles());
      },
    );
  }

  void _confirmDelete(Article a) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除文章'),
        content: Text('确定删除《${a.title}》吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () {
              context.read<ArticleProvider>().deleteArticle(a.id!);
              Navigator.pop(ctx);
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }
}
