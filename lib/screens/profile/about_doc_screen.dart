import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../config/v4_theme.dart';
import '../../services/about_content.dart';
import '../../services/external_link.dart';
import '../../widgets/rf/rf.dart';

/// 「关于」三份文档的内容页:软件声明 / 软件特色 / 软件思想。
///
/// v2.32：页面骨架收进 [RfPage]（二级页 → 返回按钮 + 标题），正文排版改用
/// [RfType] 字阶与 [V4Skin] 令牌——与全 App 同一套字号/颜色，不再自成"纸面语言"。
///
/// 外链（文末真实文献）用现成的 [launchExternalUrl] 打开系统浏览器；
/// 打不开时给 SnackBar 明说，不静默失败。
class AboutDocScreen extends StatefulWidget {
  const AboutDocScreen({
    super.key,
    required this.doc,
    this.overrideMarkdown,
  });

  final AboutDoc doc;

  /// **仅用于测试/渲染**:直接给 Markdown 文本，跳过 rootBundle
  /// （测试环境没打包 assets 时也能验证排版不崩）。
  final String? overrideMarkdown;

  @override
  State<AboutDocScreen> createState() => _AboutDocScreenState();
}

class _AboutDocScreenState extends State<AboutDocScreen> {
  String? _markdown;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final String text = widget.overrideMarkdown ??
        await AboutContent.markdown(widget.doc);
    if (!mounted) return;
    setState(() {
      _markdown = text;
      _loading = false;
    });
  }

  Future<void> _openLink(String? href) async {
    final String url = (href ?? '').trim();
    if (url.isEmpty) return;
    final bool ok = await launchExternalUrl(url);
    if (ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('打不开链接:$url')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfPage(
      back: true,
      eyebrow: '关于 · ${widget.doc.noticeLabel}',
      title: widget.doc.title,
      body: _loading
          ? const RfLoading(label: '正在打开文档…')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // 页头已经显示文档名，这里只留一句定位 + 分隔线，
                // 让 Markdown 自己的 H1（原文标题）当正文标题，避免三层重复。
                Text(
                  widget.doc.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.meta(s),
                ),
                const SizedBox(height: RfGap.xs),
                Container(height: 1, color: RfGlass.hairline(s)),
                if (AboutContent.isMissing(widget.doc)) ...<Widget>[
                  const SizedBox(height: RfGap.sm),
                  RfNotice(
                    text: '内容暂未就绪 —— 这份文档还没有随包发布,补齐后自动显示。',
                    icon: Icons.warning_amber_rounded,
                    tintIndex: 0,
                  ),
                ],
                const SizedBox(height: RfGap.sm),
                SelectionArea(
                  child: MarkdownBody(
                    data: _markdown ?? '',
                    selectable: true,
                    onTapLink: (String text, String? href, String title) {
                      _openLink(href);
                    },
                    styleSheet: aboutMarkdownSheet(s),
                  ),
                ),
                const SizedBox(height: RfGap.xl),
                Container(height: 1, color: RfGlass.hairline(s)),
                const SizedBox(height: RfGap.sm),
                Text(
                  '内容随安装包发布 · ${AboutContent.versionLabel} · 不联网读取',
                  style: RfType.metaFaint(s),
                ),
              ],
            ),
    );
  }
}

/// 关于页/公告页共用的 Markdown 样式。
///
/// 单独抽出来是为了「声明/特色/思想」三页 + 以后公告里的段落排版只有一份口径：
/// 正文 14/1.85、标题按 [RfType] 字阶、引用走强调色竖线、行内码走柔面底、
/// 链接用强调色 + 下划线（可点，点击交给外部浏览器）。
MarkdownStyleSheet aboutMarkdownSheet(V4Skin s) {
  final TextStyle body = RfType.body(s).copyWith(height: 1.85);
  final TextStyle meta = RfType.meta(s).copyWith(height: 1.7);
  return MarkdownStyleSheet(
    p: body,
    h1: RfType.pageTitle(s).copyWith(fontSize: 22),
    h2: RfType.cardTitle(s).copyWith(fontSize: 18),
    h3: RfType.sectionTitle(s),
    h4: RfType.label(s),
    h5: RfType.meta(s).copyWith(color: s.inkSoft),
    h6: RfType.meta(s),
    em: RfType.body(s).copyWith(
      fontStyle: FontStyle.italic,
      color: s.inkSoft,
      backgroundColor: Colors.transparent,
    ),
    strong: body.copyWith(fontWeight: FontWeight.w800),
    a: meta.copyWith(
      color: s.accent,
      decoration: TextDecoration.underline,
      decorationColor: s.accent,
    ),
    blockquote: meta.copyWith(fontSize: 13, height: 1.8),
    blockquoteDecoration: BoxDecoration(
      color: Color.alphaBlend(
        s.pastelAt(1).first.withValues(alpha: 0.35),
        s.surface,
      ),
      border: Border(left: BorderSide(color: s.accent, width: 3)),
    ),
    blockquotePadding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
    code: RfType.meta(s).copyWith(
      fontFamily: 'monospace',
      color: s.ink,
      backgroundColor: s.surfaceAlt,
    ),
    codeblockDecoration: BoxDecoration(
      color: s.surfaceAlt,
      borderRadius: BorderRadius.circular(RfRadius.control),
    ),
    codeblockPadding: const EdgeInsets.all(12),
    listBullet: body.copyWith(color: s.accent),
    listIndent: 22,
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: RfGlass.hairline(s))),
    ),
  );
}
