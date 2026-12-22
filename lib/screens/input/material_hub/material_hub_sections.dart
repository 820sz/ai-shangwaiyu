/// 材料中心首页（全局）的**找材料 / 方向 / 资源 / 恢复已隐藏**区块（v2.39 重设计）。
///
/// 层级（Lead 已确认预览）：
/// - 「找材料」= 一条整行玻璃入口（RfListRow 语言，不再是一张信息密度过高的卡）；
/// - 三个方向 = 2 列玻璃 tile（按题材 / 按形式）+ 1 张宽卡（按场景，说明更长）；
/// - 资源 = 书架 / 材料库两张并列卡（数量一眼可见，标题不挤成竖排）；
/// - 「恢复已隐藏」= 低调一行，只在真的隐藏过东西时出现。
library;

import 'package:flutter/material.dart';

import '../../../config/big_fish_copy.dart';
import '../../../config/v4_theme.dart';
import '../../../services/material_taxonomy.dart';
import '../../../widgets/big_fish_mascot.dart';
import '../../../widgets/rf/rf.dart';

/// 「找材料」整行入口：自由搜 / 描述需求 / 按学习情况找。
class MaterialFindRow extends StatelessWidget {
  final VoidCallback onTap;

  const MaterialFindRow({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final bool fish = s.flavor == V4Flavor.fish;
    final Widget card = RfCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: RfGlass.tileGradient(s, 3),
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.travel_explore_rounded, size: 22, color: s.ink),
          ),
          const SizedBox(width: RfGap.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('找材料', style: RfType.cardTitle(s)),
                const SizedBox(height: 2),
                Text(
                  '自由搜索 · 描述你的需求 · 按学习情况找',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.meta(s),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 18, color: s.inkFaint),
        ],
      ),
    );
    if (!fish) return card;

    // 大肥鱼主题：找材料卡的上沿坐一只「监工鱼」，配一句短气泡。
    // 只在主题里多留 86px 呼吸位，不遮住标题/副标/箭头，也不拦截点击。
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Padding(padding: const EdgeInsets.only(top: 86), child: card),
        Positioned(
          right: 34,
          top: 2,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: BigFishArtImage(
                key: const ValueKey<String>('bigfish-material-find-sit'),
                asset: BigFishArt.sit,
                height: 116,
              ),
            ),
          ),
        ),
        Positioned(
          right: 116,
          top: 16,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: BigFishSpeech(text: BigFishCopy.materialCenterBubble),
            ),
          ),
        ),
      ],
    );
  }
}

/// 三个方向：按题材 / 按形式（2 列 tile）+ 按场景（宽卡）。
class MaterialDirectionGrid extends StatelessWidget {
  final void Function(MaterialDirectionDef def) onOpenDirection;

  const MaterialDirectionGrid({super.key, required this.onOpenDirection});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _DirectionTile(
                def: MaterialTaxonomy.topic,
                title: '按题材',
                subtitle: '科技 · 商业 · 文化',
                onTap: () => onOpenDirection(MaterialTaxonomy.topic),
              ),
            ),
            const SizedBox(width: RfGap.sm),
            Expanded(
              child: _DirectionTile(
                def: MaterialTaxonomy.form,
                title: '按形式',
                subtitle: '教材 · 书 · 外刊 · 论文',
                onTap: () => onOpenDirection(MaterialTaxonomy.form),
              ),
            ),
          ],
        ),
        const SizedBox(height: RfGap.sm),
        _DirectionWide(
          def: MaterialTaxonomy.scene,
          title: '按场景',
          subtitle: '应试 · 出国旅游 · 生活聊天 · 生产力英语',
          onTap: () => onOpenDirection(MaterialTaxonomy.scene),
        ),
      ],
    );
  }
}

BoxShadow _softShadow(V4Skin s) => BoxShadow(
      color: s.accent.withValues(alpha: s.dark ? 0.20 : 0.10),
      blurRadius: 16,
      offset: const Offset(0, 6),
    );

BoxDecoration _tileDeco(V4Skin s, double radius) => RfGlass.decoration(
      s,
      radius: radius,
      shadow: <BoxShadow>[_softShadow(s)],
    );

Widget _iconTile(V4Skin s, MaterialDirectionDef def) {
  return Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(
      gradient: RfGlass.tileGradient(s, def.id.index),
      borderRadius: BorderRadius.circular(RfRadius.tile + 2),
    ),
    alignment: Alignment.center,
    child: Icon(def.icon, size: 19, color: s.ink),
  );
}

class _DirectionTile extends StatelessWidget {
  final MaterialDirectionDef def;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _DirectionTile({
    required this.def,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfTapScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(RfGap.sm),
        decoration: _tileDeco(s, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                _iconTile(s, def),
                const Spacer(),
                Icon(Icons.chevron_right_rounded, size: 18, color: s.inkFaint),
              ],
            ),
            const SizedBox(height: RfGap.xs),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RfType.cardTitle(s).copyWith(fontSize: 15),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RfType.meta(s),
            ),
          ],
        ),
      ),
    );
  }
}

class _DirectionWide extends StatelessWidget {
  final MaterialDirectionDef def;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _DirectionWide({
    required this.def,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfTapScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(RfGap.sm),
        decoration: _tileDeco(s, 22),
        child: Row(
          children: <Widget>[
            _iconTile(s, def),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.cardTitle(s).copyWith(fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: s.inkFaint),
          ],
        ),
      ),
    );
  }
}

/// 书架 / 材料库两个资源入口（并列两张卡，数量一眼可见）。
class MaterialResourceRow extends StatelessWidget {
  final int bookshelfCount;
  final int libraryCount;
  final VoidCallback onOpenBookshelf;
  final VoidCallback onOpenLibrary;

  const MaterialResourceRow({
    super.key,
    required this.bookshelfCount,
    required this.libraryCount,
    required this.onOpenBookshelf,
    required this.onOpenLibrary,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _ResourceCard(
            icon: Icons.collections_bookmark_outlined,
            title: '我的书架',
            meta: '$bookshelfCount 本',
            tint: 3,
            onTap: onOpenBookshelf,
          ),
        ),
        const SizedBox(width: RfGap.sm),
        Expanded(
          child: _ResourceCard(
            icon: Icons.folder_copy_outlined,
            title: '我的材料库',
            meta: '$libraryCount 篇',
            tint: 0,
            onTap: onOpenLibrary,
          ),
        ),
      ],
    );
  }
}

class _ResourceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String meta;
  final int tint;
  final VoidCallback onTap;

  const _ResourceCard({
    required this.icon,
    required this.title,
    required this.meta,
    required this.tint,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfTapScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(RfGap.sm, RfGap.sm, 10, RfGap.sm),
        decoration: _tileDeco(s, 20),
        child: Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                gradient: RfGlass.tileGradient(s, tint),
                borderRadius: BorderRadius.circular(RfRadius.tile),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 18, color: s.ink),
            ),
            const SizedBox(width: RfGap.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.label(s).copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: s.inkFaint),
          ],
        ),
      ),
    );
  }
}

/// 「恢复已隐藏的材料（N 条）」低调一行：可逆出口，不占常驻高度。
class MaterialRestoreRow extends StatelessWidget {
  final int count;
  final VoidCallback onRestore;

  const MaterialRestoreRow({
    super.key,
    required this.count,
    required this.onRestore,
  });

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfTapScale(
      onTap: onRestore,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: RfGap.xxs, vertical: 10),
        child: Row(
          children: <Widget>[
            Icon(Icons.visibility_outlined, size: 15, color: s.inkFaint),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '恢复已隐藏的材料（$count 条）',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfType.meta(s).copyWith(
                  color: s.inkSoft,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 16, color: s.inkFaint),
          ],
        ),
      ),
    );
  }
}
