import 'package:flutter/material.dart';
import '../config/design_tokens.dart';
import '../config/theme.dart';
import '../config/v4_theme.dart';
import '../models/vocabulary.dart';
import '../services/voice/voice_service.dart';

class VocabCard extends StatelessWidget {
  final Vocabulary vocab;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDelete;
  final bool? selected; // null = 正常模式，true/false = 多选模式

  const VocabCard({
    super.key,
    required this.vocab,
    this.onTap,
    this.onLongPress,
    this.onDelete,
    this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skin = V4Skin.of(context);
    final inSelection = selected != null;

    // v4(2026-11-04):从 M3 Card 改成"白卡果冻"(与词条详情/识图结果同语言):
    // 白底 + 18 圆角 + 柔影;多选选中才出现主色描边。
    return Container(
      margin: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, Gap.xs),
      decoration: BoxDecoration(
        color: inSelection && selected!
            ? Color.alphaBlend(
                skin.accent.withValues(alpha: 0.06), skin.surface)
            : skin.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: inSelection && selected! ? theme.colorScheme.primary : skin.hairline,
        ),
        boxShadow: skin.shadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 多选模式 → 复选框；正常模式 → 掌握度标记
              if (inSelection)
                Padding(
                  padding: const EdgeInsets.only(right: 8, top: 12),
                  child: Icon(
                    selected! ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 22,
                    color: selected!
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outline,
                  ),
                )
              else
                Container(
                  width: 4,
                  height: 48,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    color: _masteryColor(context, vocab.masteryLevel),
                  ),
                ),
              // 内容
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            vocab.displayLabel,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        // 朗读(v1.5.0):单词点一下朗读;v2.32 起统一走
                        // VoiceService(DeepSeek 音色 → 失败/离线回退系统发音)
                        IconButton(
                          onPressed: () async {
                            final result = await VoiceService.instance
                                .speakPreferredWord(vocab.displayWordText);
                            if (!result.ok && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('设备未找到可用语音引擎，暂时无法朗读'),
                                  behavior: SnackBarBehavior.floating,
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                          icon: Icon(
                            Icons.volume_up_outlined,
                            size: 16,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          visualDensity: VisualDensity.compact,
                        ),
                        _typeChip(vocab.wordType, theme),
                      ],
                    ),
                    // 音标(v1.5.0 AI 补全生成;v2.0 起英/美双音标)
                    if (vocab.displayPhonetic != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        // 卡片放得下:两套音标一行(如 "英 /a/ · 美 /b/"),
                        // 超长由 maxLines 收尾,不撑破卡片
                        vocab.displayPhonetic!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontStyle: FontStyle.italic,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (vocab.translation != null &&
                        vocab.translation!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        vocab.translation!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          // 释义是词条的主角,用满不透明正文色(曾经的 70% 透明
                          // 在浅色下只有 ~3.5:1,用户看着"发灰")
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            vocab.sourceSummary,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        // 保存时间(v1.7.0):保存时自动记录,便于按日期复习
                        Text(
                          vocab.createdLabel,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // 操作（多选模式下隐藏删除按钮，使用批量操作）
              if (onDelete != null && !inSelection)
                IconButton(
                  onPressed: onDelete,
                  icon: const Icon(Icons.close, size: 18),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 掌握度三色(v2.5,U2):收敛到 [AppTheme.masteryColor] ——
  /// 以前这里写死 orange/blue/green,浅色下对白底只有 2.2~2.8:1
  Color _masteryColor(BuildContext context, int level) =>
      AppTheme.masteryColor(context, level);

  Widget _typeChip(String type, ThemeData theme) {
    String label;
    switch (type) {
      case 'phrase':
        label = '短语';
      case 'sentence':
        label = '句子';
      default:
        label = '单词';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w500),
      ),
    );
  }
}
