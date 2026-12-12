import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import '../../services/about_content.dart';
import '../../widgets/rf/rf.dart';
import 'about_doc_screen.dart';
import 'about_notice_screen.dart';

/// 「关于与更新」页（v2.32 统一骨架）。
///
/// v5.1(2026-11-07,用户第 8 条):在原有「数据与隐私 / 更新与诊断 / 关于软件」
/// 之上新增**关于三入口**(软件声明 / 软件特色 / 软件思想)、**开屏公告重看**
/// 与**开源许可**(软件声明里承诺过的入口 → `showLicensePage` 汇总依赖许可证)。
///
/// v2.32 只换骨架：`Scaffold(appBar:)`→[RfPage]，`DashCard/DashListRow/
/// DashSectionTitle`→[RfCard]/[RfListRow]/[RfSectionTitle]，字阶改 [RfType]。
/// 功能与文案不动。
class AboutScreen extends StatelessWidget {
  const AboutScreen({
    super.key,
    required this.onCheckUpdate,
    required this.onShowDiagnostics,
  });

  /// 复用「我的」页的检查更新逻辑(含"网络全断必须明说"的处理)
  final Future<void> Function() onCheckUpdate;

  /// 诊断信息弹层(API 配置摘要 + 崩溃日志)
  final Future<void> Function() onShowDiagnostics;

  Future<void> _openDoc(BuildContext context, AboutDoc doc) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => AboutDocScreen(doc: doc)),
    );
  }

  void _openNotice(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const AboutNoticeScreen(firstRun: false),
      ),
    );
  }

  void _openLicenses(BuildContext context) {
    // Flutter 自带:把 pubspec 所有依赖的 LICENSE 汇总成一页(无需自己维护列表)
    showLicensePage(
      context: context,
      applicationName: 'ReadFlow · 语流',
      applicationVersion: AboutContent.versionLabel,
      applicationLegalese: '个人非商业项目 · 作者 xi283',
      applicationIcon: Padding(
        padding: const EdgeInsets.all(12),
        child: Icon(
          Icons.auto_stories_outlined,
          size: 40,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfPage(
      back: true,
      eyebrow: '版本 ${AboutContent.versionLabel}',
      title: '关于与更新',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // ── 软件身份（一句定位，不抢页头）──
          RfCard(
            child: Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: s.accentFill,
                    borderRadius: BorderRadius.circular(RfRadius.tile),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.auto_stories_outlined,
                    color: s.onAccent,
                    size: 22,
                  ),
                ),
                const SizedBox(width: RfGap.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'ReadFlow · 语流',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RfType.cardTitle(s),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'AI 外语学习:读进去,写出来',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RfType.meta(s),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ── 01 关于软件(三入口 + 开屏公告)──
          const RfSectionTitle(index: '01', title: '关于软件'),
          _group(<Widget>[
            for (int i = 0; i < AboutDoc.values.length; i++)
              RfListRow(
                icon: switch (AboutDoc.values[i]) {
                  AboutDoc.declaration => Icons.gavel_outlined,
                  AboutDoc.features => Icons.auto_awesome_outlined,
                  AboutDoc.philosophy => Icons.psychology_alt_outlined,
                },
                tintIndex: i,
                title: AboutDoc.values[i].title,
                subtitle: AboutDoc.values[i].subtitle,
                onTap: () => _openDoc(context, AboutDoc.values[i]),
              ),
            RfListRow(
              icon: Icons.campaign_outlined,
              tintIndex: 3,
              title: '开屏公告',
              subtitle: '首次启动的三份说明',
              last: true,
              onTap: () => _openNotice(context),
            ),
          ]),

          // ── 02 数据与隐私 ──
          const RfSectionTitle(index: '02', title: '数据与隐私'),
          RfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _line(s, Icons.phone_iphone_rounded, '学习数据只存在这台手机上',
                    '生词、材料、统计都在本机,不上传。'),
                const SizedBox(height: RfGap.sm),
                _line(s, Icons.cloud_off_outlined, '统计与周报都是本地计算',
                    '不联网,只有你用 AI 时才发请求。'),
                const SizedBox(height: RfGap.sm),
                _line(s, Icons.key_outlined, 'API Key 只保存在本机设置里',
                    '诊断里只显示厂商与长度。'),
              ],
            ),
          ),

          // ── 03 更新与诊断 ──
          const RfSectionTitle(index: '03', title: '更新与诊断'),
          _group(<Widget>[
            RfListRow(
              icon: Icons.system_update_alt_rounded,
              tintIndex: 1,
              title: '检查更新',
              subtitle: 'GitHub 最新 Release',
              onTap: () async => onCheckUpdate(),
            ),
            RfListRow(
              icon: Icons.medical_information_outlined,
              tintIndex: 2,
              title: '诊断信息',
              subtitle: '配置摘要(打码)+ 崩溃日志',
              onTap: () async => onShowDiagnostics(),
            ),
            RfListRow(
              icon: Icons.workspace_premium_outlined,
              tintIndex: 3,
              title: '开源许可',
              subtitle: '第三方开源库许可证',
              last: true,
              onTap: () => _openLicenses(context),
            ),
          ]),
          const SizedBox(height: RfGap.xl),
        ],
      ),
    );
  }

  Widget _group(List<Widget> rows) => RfCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        child: Column(children: rows),
      );

  Widget _line(V4Skin s, IconData icon, String title, String body) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 18, color: s.accent),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfType.label(s),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: RfType.meta(s),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
