/// 阅读器 · 方案 C「工具箱（阅读控制台）」渲染（v2.40 方案稿，**不是生产页**）。
///
/// 用户 2026-12-15：「工具箱是必须要保留的，只是说优化每个阅读器工具的定位、
/// 使用方式、交互」。这里把阅读控制台重排成四组（进度 / 学习 / 阅读设置 / 目录），
/// 全部用 App 自己的 Rf 玻璃令牌渲染。
///
/// 公共渲染件在 `reader_style_preview_harness.dart`；出图
/// `docs/ui-preview/plan/reader-style-C-toolbox-*.png`
library;

import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

import "package:readflow/config/v4_theme.dart";
import "package:readflow/widgets/rf/rf.dart";

import "reader_style_preview_harness.dart";

// ── 方案 C：工具箱（阅读控制台）─────────────────────────────────────

Widget _toolboxRow(
  V4Skin s, {
  required IconData icon,
  required String title,
  String? trailing,
  bool last = false,
}) {
  return Container(
    padding: const EdgeInsets.symmetric(vertical: 11),
    decoration: BoxDecoration(
      border: last
          ? null
          : Border(bottom: BorderSide(color: RfGlass.hairline(s))),
    ),
    child: Row(
      children: <Widget>[
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: s.accent.withValues(alpha: s.dark ? 0.22 : 0.10),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 17, color: s.accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontFamily: rspFF,
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w700,
              color: s.ink,
            ),
          ),
        ),
        if (trailing != null) ...<Widget>[
          Text(
            trailing,
            style: TextStyle(
              fontFamily: rspFF,
              fontSize: 12,
              color: s.inkSoft,
            ),
          ),
          const SizedBox(width: 4),
        ],
        Icon(Icons.chevron_right_rounded, size: 18, color: s.inkFaint),
      ],
    ),
  );
}

Widget toolboxSheet({required bool dark}) {
  return Scaffold(
    backgroundColor: Colors.transparent,
    body: Stack(
      children: <Widget>[
        const RfBackdrop(),
        SafeArea(
          child: Builder(
            builder: (BuildContext context) {
              final V4Skin s = V4Skin.of(context);
              return Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  decoration: BoxDecoration(
                    color: s.dark ? s.surface : Colors.white.withValues(alpha: 0.96),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(RfRadius.sheet),
                    ),
                    border: Border.all(color: RfGlass.hairline(s)),
                    boxShadow: s.shadow,
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: s.inkFaint.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: <Widget>[
                          Text(
                            '工具箱',
                            style: TextStyle(
                              fontFamily: rspFF,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: s.ink,
                            ),
                          ),
                          const Spacer(),
                          RfTag(label: '已收 3 词', tintIndex: 1),
                          const SizedBox(width: 8),
                          RfHeaderAction(
                            icon: Icons.keyboard_arrow_down_rounded,
                            size: 22,
                            dimension: 30,
                            onTap: () {},
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      // 进度条
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        decoration: BoxDecoration(
                          color: s.surfaceAlt.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          children: <Widget>[
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: <Widget>[
                                    Text(
                                      '37',
                                      style: TextStyle(
                                        fontFamily: rspFF,
                                        fontSize: 26,
                                        height: 1,
                                        fontWeight: FontWeight.w900,
                                        color: s.accent,
                                      ),
                                    ),
                                    Text(
                                      '%',
                                      style: TextStyle(
                                        fontFamily: rspFF,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: s.accent,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '第 6 段 / 共 14 段',
                                  style: TextStyle(
                                    fontFamily: rspFF,
                                    fontSize: 11,
                                    color: s.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                            const Spacer(),
                            SizedBox(
                              width: 108,
                              height: 38,
                              child: RfPrimaryButton(
                                label: '继续阅读',
                                height: 38,
                                onPressed: () {},
                              ),
                            ),
                          ],
                        ),
                      ),
                      // 学习三件套
                      Padding(
                        padding: const EdgeInsets.only(top: 14, bottom: 8),
                        child: Text(
                          '学习',
                          style: RfType.badgeAccent(s).copyWith(fontSize: 12),
                        ),
                      ),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: RfGridTile(
                              title: '翻译',
                              subtitle: '已翻 2/5 段',
                              icon: Icons.translate_rounded,
                              tintIndex: 1,
                              selected: true,
                              onTap: () {},
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: RfGridTile(
                              title: '追问',
                              subtitle: '带原文追问',
                              icon: Icons.chat_bubble_outline_rounded,
                              tintIndex: 3,
                              onTap: () {},
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: RfGridTile(
                              title: '收词',
                              subtitle: '点词即收',
                              icon: Icons.bookmark_add_outlined,
                              tintIndex: 0,
                              onTap: () {},
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: s.surfaceAlt.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          children: <Widget>[
                            _toolboxRow(s,
                                icon: Icons.text_fields_rounded,
                                title: '字号与行距',
                                trailing: '18 号 · 标准'),
                            _toolboxRow(s,
                                icon: Icons.auto_awesome_rounded,
                                title: '模型与思考档',
                                trailing: 'deepseek · 标准'),
                            _toolboxRow(s,
                                icon: Icons.widgets_outlined,
                                title: '丰富形式',
                                trailing: '表格 / 导图 / 时间线'),
                            _toolboxRow(s,
                                icon: Icons.ios_share_rounded,
                                title: '导出 / 听写 / 读完',
                                trailing: 'Markdown',
                                last: true),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Icon(Icons.menu_book_rounded, size: 15, color: s.inkSoft),
                          const SizedBox(width: 6),
                          Text(
                            '目录 · 共 6 节',
                            style: TextStyle(
                              fontFamily: rspFF,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: s.inkSoft,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '全部 6 节',
                            style: TextStyle(
                              fontFamily: rspFF,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: s.accent,
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 16, color: s.accent),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}


void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await rspLoadFonts();
    await rspLoadIcons();
  });

  testWidgets("工具箱方案（浅 + 深）", (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    await rspShoot(tester, toolboxSheet(dark: false), "C-toolbox-light");
    await rspShoot(tester, toolboxSheet(dark: true), "C-toolbox-dark", dark: true);
  });
}
