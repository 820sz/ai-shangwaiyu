import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/v4_theme.dart';
import '../../../models/article.dart';
import '../../../providers/article_provider.dart';
import '../../../providers/vocab_provider.dart';
import '../../../widgets/rf/rf.dart';
import '../../output/article_reader.dart';

/// 特色功能 · AI 生词定制文章(v1.8.0:从「输出」页迁到「输入」页)。
///
/// 用生词本里的词现写一篇文章,读它 = 在语境里复习自己的生词。
///
/// v2.32:输入首页只留一行入口,这里改成独立二级页里的内容块(
/// AppCard/ExpansionTile → RfCard + RfListRow + RfPrimaryButton,
/// 删除确认走 showRfConfirm),与全 App 同一套卡片/按钮/弹层。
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
    final V4Skin s = V4Skin.of(context);
    final articleProv = context.watch<ArticleProvider>();
    final articles = articleProv.articles;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      gradient: RfGlass.tileGradient(s, 2),
                      borderRadius: BorderRadius.circular(RfRadius.tile),
                    ),
                    alignment: Alignment.center,
                    child: Icon(Icons.auto_stories_outlined,
                        size: 18, color: s.ink),
                  ),
                  const SizedBox(width: RfGap.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '用生词写一篇',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: RfType.rowTitle(s),
                        ),
                        Text(
                          articles.isEmpty
                              ? '用你收的生词现写一篇'
                              : '已有 ${articles.length} 篇',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: RfType.meta(s),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: RfGap.sm),
              RfPrimaryButton(
                label: articleProv.generating ? 'AI 正在写…' : '生成文章',
                icon: articleProv.generating
                    ? Icons.hourglass_top_rounded
                    : Icons.auto_awesome,
                loading: articleProv.generating,
                onPressed: articleProv.generating ? null : _generate,
              ),
            ],
          ),
        ),
        if (articles.isNotEmpty) ...<Widget>[
          const RfSectionTitle(title: '生成过的文章'),
          RfCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                for (var i = 0; i < articles.take(10).length; i++)
                  _articleRow(articles[i], last: i == articles.take(10).length - 1),
              ],
            ),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: RfGap.sm),
            child: RfEmptyState(
              title: '还没有生成过文章',
              hint: '生成的文章会出现在这里,点开可精读',
              icon: Icons.article_outlined,
              compact: true,
            ),
          ),
      ],
    );
  }

  Widget _articleRow(Article a, {required bool last}) {
    return RfListRow(
      title: a.title,
      subtitle: '${a.vocabCount} 生词 · ${a.createdAt.month}/${a.createdAt.day}',
      icon: Icons.article_outlined,
      tintIndex: 1,
      showChevron: false,
      last: last,
      trailing: RfHeaderAction(
        icon: Icons.delete_outline_rounded,
        size: 17,
        onTap: () => _confirmDelete(a),
      ),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ArticleReaderScreen(article: a)),
        ).then((_) => context.read<ArticleProvider>().loadArticles());
      },
    );
  }

  Future<void> _confirmDelete(Article a) async {
    final ok = await showRfConfirm(
      context,
      title: '删除这篇文章？',
      message: '《${a.title}》删掉后不能再读。',
      confirmLabel: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    context.read<ArticleProvider>().deleteArticle(a.id!);
  }
}
