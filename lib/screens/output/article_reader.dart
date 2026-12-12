import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../models/article.dart';
import '../../providers/article_provider.dart';
import '../../services/reader_settings.dart';
import '../../widgets/reader_text.dart';
import '../../widgets/rf/rf.dart';
import '../../widgets/word_action_sheet.dart';
import '../../widgets/waiting.dart';
import 'exercise_screen.dart';

class ArticleReaderScreen extends StatefulWidget {
  final Article article;

  const ArticleReaderScreen({super.key, required this.article});

  @override
  State<ArticleReaderScreen> createState() => _ArticleReaderScreenState();
}

class _ArticleReaderScreenState extends State<ArticleReaderScreen> {
  bool _showTranslation = false;

  /// 收词保存位置(v2.7,用户第 3 条):默认落在「碎片文章 / 文章标题」下 ——
  /// 从文章里收的词不再掉进「未归类」(用户第 6(2) 条抱怨的现象)
  WordSaveTarget get _saveTarget => WordSaveTarget(
        category: '碎片文章',
        materialName: widget.article.title.trim(),
      );

  /// 点词 / 长按选词 → 询问 AI 与收藏(v2.7,用户第 2(2) 条:
  /// "这点在 AI 改写的材料和特色功能生词成文中也要有")
  Future<void> _onWordTap(String rawWord, {bool askAi = false}) async {
    final word = rawWord.trim();
    if (word.isEmpty) return;
    await showWordActionSheet(
      context,
      word: word,
      sentence: _sentenceAround(word),
      target: _saveTarget,
      autoAsk: askAi,
      sourceTitle: widget.article.title,
    );
  }

  void _onSelectionAction(String selection, ReaderTextAction action) {
    _onWordTap(selection, askAi: action == ReaderTextAction.askAi);
  }

  /// 取包含该词的句子(给 AI 更准的释义;找不到就给空)
  String _sentenceAround(String word) {
    for (final p in widget.article.paragraphs) {
      final idx = p.toLowerCase().indexOf(word.toLowerCase());
      if (idx < 0) continue;
      final start = p.lastIndexOf(RegExp(r'[.!?\n]'), idx);
      final end = p.indexOf(RegExp(r'[.!?\n]'), idx + word.length);
      final s = p.substring(start < 0 ? 0 : start + 1,
              end < 0 ? p.length : end + 1)
          .trim();
      return s.length > 240 ? s.substring(0, 240) : s;
    }
    return '';
  }

  /// 分享通道:与 MainActivity.kt 的 app/share_text 对应
  static const MethodChannel _shareChannel = MethodChannel('app/share_text');

  /// 复制全文翻译到剪贴板(内置 API,零依赖)
  Future<void> _copyTranslation(Article article) async {
    final text = article.translation ?? '';
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('全文翻译已复制(${text.length} 字),可到微信/备忘录粘贴'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// 保存出口:调系统分享面板,可存到微信/备忘录/文件管理器
  Future<void> _shareTranslation(Article article) async {
    try {
      await _shareChannel.invokeMethod('shareText', {
        'text': article.translation ?? '',
        'title': article.title,
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('打开分享面板失败:${e.message}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final article = widget.article;
    final provider = context.watch<ArticleProvider>();

    final exercises = article.id != null
        ? provider.exercisesByArticle[article.id] ?? []
        : <dynamic>[];

    // 全文翻译存在时才显示"复制/保存"菜单(旧文章无翻译数据)
    final hasTranslation =
        article.translation != null && article.translation!.isNotEmpty;

    return Scaffold(
      appBar: rfAppBar(context, 
        title: Text(article.title),
        actions: [
          TextButton(
            onPressed: () {
              if (!hasTranslation) {
                // 旧文章无翻译数据(DB v5 之前的文章)——提示而不是无反应
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('该文章暂无中文翻译，可删除后重新生成'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
                return;
              }
              setState(() => _showTranslation = !_showTranslation);
            },
            child: Text(_showTranslation ? '隐藏翻译' : '显示翻译'),
          ),
          if (hasTranslation)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              tooltip: '翻译操作',
              onSelected: (value) {
                switch (value) {
                  case 'copy':
                    _copyTranslation(article);
                  case 'share':
                    _shareTranslation(article);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'copy',
                  child: Row(
                    children: [
                      Icon(Icons.copy_all,
                          size: 18, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      const Text('复制全文翻译'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'share',
                  child: Row(
                    children: [
                      Icon(Icons.save_alt,
                          size: 18, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      const Text('保存/分享翻译'),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // 元信息
          Row(
            children: [
              Icon(Icons.bookmark_outline,
                  size: 16, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text('包含 ${article.vocabCount} 个生词',
                  // P2-31:正文灰阶对比度不够,这里用主题的次要文字色(深浅色都达 AA)
                  style: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 13)),
              const SizedBox(width: 16),
              Icon(Icons.calendar_today,
                  size: 14, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text(
                  '${article.createdAt.month}月${article.createdAt.day}日',
                  style: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: 13)),
            ],
          ),
          const SizedBox(height: 20),

          // 文章内容(显示翻译时英文段下方对照渲染对应中文段,段落索引对齐)
          // 正文字号/行距跟随**阅读设置**(v2.5,U2:与材料阅读器共用同一份偏好)
          ...article.paragraphs.asMap().entries.map((e) => Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // v2.7:正文从"死文本"改成**可点词 / 可长按选词**的段落
                    // (用户第 2(2) 条:生词成文也要能点词问 AI、收藏)
                    TappablePassage(
                      text: e.value,
                      style: (theme.textTheme.bodyLarge ?? const TextStyle())
                          .copyWith(
                        height: ReaderSettings.lineHeight(),
                        fontSize:
                            ReaderSettings.baseFontSize * ReaderSettings.fontScale(),
                      ),
                      onWordTap: _onWordTap,
                      onSelectionAction: _onSelectionAction,
                    ),
                    if (_showTranslation &&
                        e.key < article.translationParagraphs.length)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          article.translationParagraphs[e.key],
                          style: TextStyle(
                            height: ReaderSettings.lineHeight(),
                            fontSize: 14 * ReaderSettings.fontScale(),
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              )),

          const SizedBox(height: 24),

          // 练习区
          if (exercises.isNotEmpty) ...[
            const Divider(),
            const SizedBox(height: 12),
            Text('回译练习',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            ...exercises.map((ex) => Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      // 成绩徽章的底色也用半透明色相:浅色下≈green[100]/orange[100],
                      // 深色下不会变成一圈亮白(v2.5,U2:色相改随明暗切换)
                      backgroundColor: ex.score != null
                          ? (ex.score! >= 60
                              ? AppTheme.successColor(context).withAlpha(60)
                              : AppTheme.warningColor(context).withAlpha(60))
                          : theme.colorScheme.surfaceContainerHighest,
                      child: Text(
                        ex.score != null ? '${ex.score!.toInt()}%' : '—',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: ex.score != null
                              ? (ex.score! >= 60
                                  ? AppTheme.successColor(context)
                                  : AppTheme.warningColor(context))
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    title: Text('练习 ${exercises.indexOf(ex) + 1}',
                        style: const TextStyle(fontSize: 14)),
                    subtitle: Text(
                      '${ex.createdAt.month}月${ex.createdAt.day}日 · ${ex.sourceSentences.length} 个句子',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ExerciseScreen(exercise: ex),
                        ),
                      );
                    },
                  ),
                )),
          ],

          const SizedBox(height: 16),

          // 生成失败/提示信息(此前失败完全无反馈,用户以为一直在生成)
          if (provider.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                provider.error!,
                style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
              ),
            ),

          // 生成新练习
          if (provider.generating)
            // 整块"练习"在生成:骨架屏先占住题目将要出现的位置,
            // 生成完原地换成练习卡(原来这里是屏幕中央一个转圈)。
            const Padding(
              padding: EdgeInsets.all(16),
              child: SkeletonLines(lines: 5, seed: 1),
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () async {
                  final ex = await provider.generateExercise(article);
                  if (ex != null && mounted) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ExerciseScreen(exercise: ex),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.fitness_center),
                label: const Text('生成回译练习'),
              ),
            ),

          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
