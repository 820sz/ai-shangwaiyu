import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import '../../services/about_content.dart';
import '../../widgets/rf/rf.dart';
import 'about_doc_screen.dart';

/// 首次启动的开屏公告（v2.32 统一骨架）。
///
/// 三层目的，按优先级：
/// 1. **一次讲清"这软件是什么、怎么想、承诺什么"** —— 声明/特色/思想三块，
///    每块一句话 + 可展开看全文（用户第 8 条要求"三者作为开屏公告"）；
/// 2. **只出现一次**：点「我已阅读并继续」写 Hive 标记（[AboutNotice.markSeen]），
///    以后启动不再打扰；想重看走「我的 → 关于」；
/// 3. **不喧宾夺主**：统一 [RfPage] 骨架 + 玻璃卡 + 一个底部主按钮，
///    不做全屏渐变海报、不放动画。
class AboutNoticeScreen extends StatelessWidget {
  const AboutNoticeScreen({super.key, this.firstRun = true, this.summaryOverrides});

  /// true = 首次启动（按钮为「我已阅读并继续」）；
  /// false = 从关于页重看（按钮为「关闭」）。两种都 pop(true)，是否写标记由调用方决定。
  final bool firstRun;

  /// **仅用于逐屏渲染/测试**:直接给三块摘要，跳过 rootBundle 读取
  /// （渲染 harness 里 rootBundle 的异步完成时机不稳定，会让截图等到骨架态）。
  final Map<AboutDoc, String>? summaryOverrides;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfPage(
      back: !firstRun,
      eyebrow: firstRun
          ? 'WELCOME · ${AboutContent.versionLabel}'
          : 'ABOUT · ${AboutContent.versionLabel}',
      title: firstRun ? '花一分钟，认识这个软件' : '这个软件是什么、怎么想',
      subtitle: '读真实材料、收词复习、写译批改,助理把数据变成下一步。',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final AboutDoc doc in AboutDoc.values) ...<Widget>[
            _DocCard(
              doc: doc,
              summaryOverride: summaryOverrides?[doc],
            ),
            const SizedBox(height: RfGap.sm),
          ],
          const SizedBox(height: RfGap.xs),
          Text(
            '点继续后不再自动弹出,可在「我的 → 关于」重看。',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: RfType.metaFaint(s),
          ),
        ],
      ),
      bottomBar: RfPrimaryButton(
        label: firstRun ? '我已阅读并继续' : '关闭',
        icon: firstRun ? Icons.check_rounded : null,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    );
  }
}

/// 公告里的一份文档卡:标题 + 一句话摘要（异步从正文取第一段，不手写摘要）
class _DocCard extends StatelessWidget {
  const _DocCard({required this.doc, this.summaryOverride});

  final AboutDoc doc;
  final String? summaryOverride;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => AboutDocScreen(doc: doc)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  doc.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.sectionTitle(s),
                ),
              ),
              const SizedBox(width: RfGap.xs),
              Text(
                doc.noticeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfType.badgeAccent(s),
              ),
            ],
          ),
          const SizedBox(height: RfGap.xxs),
          if (summaryOverride != null)
            _summary(s, summaryOverride!)
          else
            FutureBuilder<String>(
              future: AboutContent.summaryOf(doc),
              builder: (BuildContext context, AsyncSnapshot<String> snap) {
                final String text = snap.data ??
                    (snap.hasError ? doc.subtitle : '…');
                return _summary(s, text);
              },
            ),
          const SizedBox(height: RfGap.xs),
          Align(
            alignment: Alignment.centerLeft,
            child: RfTertiaryButton(
              label: '查看全文',
              icon: Icons.arrow_forward_rounded,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => AboutDocScreen(doc: doc)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summary(V4Skin s, String text) => Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: RfType.meta(s),
      );
}
