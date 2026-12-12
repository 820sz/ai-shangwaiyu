import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import '../../services/widget_payload.dart';
import '../../services/widget_service.dart';
import '../../widgets/rf/rf.dart';
import '../../widgets/waiting.dart';

/// 桌面小组件设置页(v2.2 · v2.32 统一骨架)。
///
/// 为什么要有这一页 —— 小组件的一切问题都发生在"App 之外",用户没法在 App 里
/// 排查:不知道有没有添加上、不知道桌面上的数字是什么时候的。所以这页给三件事:
/// 1. **状态**:系统里已添加几个(问启动器要);
/// 2. **一键添加**:支持的话直接请求钉到桌面,不支持就给长按桌面的图文步骤;
/// 3. **手动同步 + 预览**:点一下立刻按当前数据推送,并把"桌面上会显示什么"
///    原样贴出来 —— 不用切回桌面就能核对数字对不对。
///
/// v2.32 只动骨架与按钮层级：主行动「一键添加到桌面」进底部行动条，
/// 「同步并预览」降为次要按钮；卡片/标题/字阶全部走 Rf。
class WidgetSettingsScreen extends StatefulWidget {
  const WidgetSettingsScreen({super.key});

  @override
  State<WidgetSettingsScreen> createState() => _WidgetSettingsScreenState();
}

class _WidgetSettingsScreenState extends State<WidgetSettingsScreen> {
  int _installed = 0;
  bool _loading = true;
  bool _busy = false;
  String? _message;
  WidgetPayload? _preview;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final count = await WidgetService.installedCount();
    if (!mounted) return;
    setState(() {
      _installed = count;
      _loading = false;
    });
  }

  Future<void> _sync() async {
    setState(() => _busy = true);
    final ok = await WidgetService.sync();
    final payload = await WidgetService.buildPayload();
    final count = await WidgetService.installedCount();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _installed = count;
      _preview = payload;
      _message = ok
          ? null
          : (count == 0
              // 桌面上还没有这个小组件时,推送本来就没对象 —— 这不是失败,
              // 要引导用户先添加,而不是吓唬他说"设备不支持"
              ? '你还没把小组件放到桌面 —— 先点下面的「一键添加到桌面」'
              : '数据已保存,但通知桌面刷新失败 —— 桌面上的数字可能还是旧的');
    });
  }

  Future<void> _pin() async {
    setState(() => _busy = true);
    final ok = await WidgetService.requestPin();
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      setState(() => _message = '已把小组件交给系统 —— 在弹窗里确认「添加」即可');
      await _load();
    } else {
      setState(() => _message = '这个启动器不支持一键添加,请按下面的步骤手动加');
    }
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfPage(
      back: true,
      eyebrow: _loading ? '桌面小组件' : '已添加 $_installed 个',
      title: '桌面小组件',
      bottomBar: RfPrimaryButton(
        label: '一键添加到桌面',
        icon: Icons.add_to_home_screen_rounded,
        onPressed: _busy ? null : _pin,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // ── 01 状态 ──
          const RfSectionTitle(index: '01', title: '状态'),
          RfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _loading
                      ? '正在查询…'
                      : (_installed > 0
                          ? '你已经在桌面上放了 $_installed 个小组件'
                          : '桌面上还没有小组件'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.body(s).copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: RfGap.sm),
                RfSecondaryButton(
                  label: '同步并预览',
                  icon: Icons.refresh_rounded,
                  expand: true,
                  onPressed: _busy ? null : _sync,
                ),
                if (_busy) ...<Widget>[
                  const SizedBox(height: RfGap.sm),
                  // 这里等的是"点按钮后的短操作"(请求钉到桌面 / 推送一次),
                  // 不是内容加载 —— 铺骨架屏会让人误以为下面马上要出现卡片。
                  const Center(
                    child: ThinkingDots(label: '正在处理…', compact: true),
                  ),
                ],
                if (_message != null) ...<Widget>[
                  const SizedBox(height: RfGap.sm),
                  RfNotice(text: _message!, icon: Icons.info_outline_rounded),
                ],
              ],
            ),
          ),

          // ── 02 预览(只有同步过一次才有内容)──
          if (_preview != null) ...<Widget>[
            const RfSectionTitle(index: '02', title: '预览'),
            _WidgetPreviewCard(payload: _preview!),
          ],

          // ── 03 添加方式 ──
          RfSectionTitle(
            index: _preview != null ? '03' : '02',
            title: '手动添加(所有启动器都行)',
          ),
          RfCard(
            child: Text(
              '1. 长按桌面空白处;\n'
              '2. 选「小组件 / 挂件」;\n'
              '3. 在列表里找「AI上外语 · 今天」,拖到桌面上。',
              style: RfType.body(s).copyWith(height: 1.6),
            ),
          ),

          // ── 04 说明 ──
          RfSectionTitle(index: _preview != null ? '04' : '03', title: '它显示什么 / 不显示什么'),
          RfCard(
            color: s.surfaceAlt.withValues(alpha: s.dark ? 0.9 : 0.6),
            child: Text(
              '· 只显示今日任务与数字,内容不摊在桌面;打开 App 时刷新。',
              style: RfType.meta(s).copyWith(height: 1.5),
            ),
          ),
          const SizedBox(height: RfGap.xl),
        ],
      ),
    );
  }
}

/// 预览卡:把小组件在桌面上的样子(文字部分)按同一配色画出来
class _WidgetPreviewCard extends StatelessWidget {
  final WidgetPayload payload;

  const _WidgetPreviewCard({required this.payload});

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final lines = payload.previewLines();
    return RfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '桌面上的样子(文字预览)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RfType.label(s),
          ),
          const SizedBox(height: RfGap.sm),
          // 这块**故意用桌面小组件的固有色**(不是主题色):它模拟的是原生
          // AppWidget 在桌面上的样子,桌面配色不随 App 深浅色主题变化。
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(RfGap.sm),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A2E),
              borderRadius: BorderRadius.circular(RfRadius.control),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text(
                        'AI上外语 · 今天',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF8FC0F0),
                        ),
                      ),
                    ),
                    if (payload.badge.isNotEmpty)
                      Text(
                        payload.badge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF8FC0F0),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: RfGap.xxs),
                Text(
                  lines.isNotEmpty ? lines[0] : '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: RfGap.xxs),
                if (lines.length > 1)
                  Text(
                    lines[1],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFC9D1E0),
                    ),
                  ),
                if (lines.length > 2)
                  Text(
                    lines[2],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF8B93A5),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
