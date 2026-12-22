/// 大肥鱼主题的「常驻小监工」：坐/趴在主界面底栏上沿的探头小肥鱼。
///
/// 四个主 tab 共用这一只（挂在 [ReadFlowBottomNav] 的顶边，底栏在鱼主题下会多留
/// 一点上边距，所以不会遮住页面内容或底栏按钮）。点一下会冒一句短话，2 秒后
/// 自己消失；不点不打扰。只在 `V4Flavor.fish` 显示，其他主题不创建、不占位。
library;

import 'package:flutter/material.dart';

import 'big_fish_mascot.dart';

class BigFishCompanion extends StatefulWidget {
  const BigFishCompanion({super.key});

  /// 点一下轮换的短句（软萌监督/陪伴口吻；不写功能说明、不卖惨）。
  static const List<String> lines = <String>[
    '本鱼在呢~',
    '认真看书哦~',
    '累了就歇会儿~',
  ];

  @override
  State<BigFishCompanion> createState() => _BigFishCompanionState();
}

class _BigFishCompanionState extends State<BigFishCompanion> {
  int _index = 0;

  void _tap() {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(BigFishCompanion.lines[_index]),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 2000),
      ),
    );
    setState(() {
      _index = (_index + 1) % BigFishCompanion.lines.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '大肥鱼陪伴：点一下听她说一句话',
      child: GestureDetector(
        key: const ValueKey<String>('bigfish-companion'),
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        child: ExcludeSemantics(
          child: BigFishArtImage(
            asset: BigFishArt.peek,
            height: 42,
            // 固定宽高：素材解码前也有可点击面积，不会缩成一个点。
            width: 47,
          ),
        ),
      ),
    );
  }
}
