import 'package:flutter/material.dart';

/// 阅读器正文开头的封面插图（v2.41）：标题 → 插图 → 正文。
///
/// 只有拿到可用封面才显示；没有/加载失败就整块收起（不留空洞、不画假图）。
/// 预留 16:9 位置，先显示干净的底色占位，图到后淡入，避免正文被顶得跳动。
class ReaderHeroCover extends StatefulWidget {
  const ReaderHeroCover({
    super.key,
    required this.url,
    required this.background,
    this.imageBuilder,
    this.aspectRatio = 16 / 9,
  });

  final String url;
  final Color background;

  /// 仅测试/渲染用：把 http 图换成内存图或本地图。
  final Widget Function(BuildContext context, String url)? imageBuilder;
  final double aspectRatio;

  @override
  State<ReaderHeroCover> createState() => _ReaderHeroCoverState();
}

class _ReaderHeroCoverState extends State<ReaderHeroCover> {
  bool _failed = false;

  void _markFailed() {
    if (_failed || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_failed) setState(() => _failed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const SizedBox.shrink();
    final Widget image;
    if (widget.imageBuilder != null) {
      image = widget.imageBuilder!(context, widget.url);
    } else {
      image = Image.network(
        widget.url,
        key: const ValueKey<String>('reader-hero-cover-image'),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        semanticLabel: '文章配图',
        loadingBuilder: (BuildContext context, Widget child,
                ImageChunkEvent? progress) =>
            progress == null ? child : const SizedBox.shrink(),
        errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
          _markFailed();
          return const SizedBox.shrink();
        },
      );
    }
    return Padding(
      key: const ValueKey<String>('reader-hero-cover'),
      padding: const EdgeInsets.only(top: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: widget.aspectRatio,
          child: ColoredBox(
            color: widget.background,
            child: image,
          ),
        ),
      ),
    );
  }
}
