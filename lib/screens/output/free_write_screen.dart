/// 输出 · **自由写**页(v2.35 · brief B2)。
///
/// 产品口径:输出的本质是 **写 → 得到人话反馈 → 改一版**,不是打分。
///
/// 验收硬标准(改这个文件前先读):
/// - 从输出首页 **2 次点击**能进这里(`output_home.dart` 的首屏 Hero 直达);
/// - 本页**没有任何分数 / 维度分 / rubric / 字数要求**:只有三段反馈;
/// - 「改一版」把上一版原文**预填回编辑区**,提交后用 [RevisionDiff] 出前后逐句对比,
///   并且可以**换回原稿**(可回退);
/// - 底部栏**只有 1 个主按钮**:写的时候是「写完了，看看反馈」,出过反馈后是「改一版」。
///
/// 数据与调用全在 [FreeWriteService](一次 AI 调用出三段、记录落 Hive);
/// 本页只做编辑、状态和排版。反馈渲染拆在
/// `widgets/freewrite_feedback_view.dart`(两边各自守 20,000 字节闸门)。
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import '../../services/doubao_api.dart';
import '../../services/output_freewrite.dart';
import '../../widgets/answer_image_input.dart';
import '../../widgets/rf/rf.dart';
import '../../widgets/voice_input_button.dart';
import 'widgets/freewrite_feedback_view.dart';

/// 自由写:一个输入框 + 话题起头 + 三段反馈,没有分数。
class FreeWriteScreen extends StatefulWidget {
  const FreeWriteScreen({super.key, this.service});

  /// 反馈服务（生产默认 [FreeWriteService]）。
  ///
  /// 只给测试注入假服务用，**不是界面开关**：页面上没有任何"选模型/换服务"的
  /// 假按钮；真实用户走的永远是同一条 `FreeWriteService` 链路。
  final FreeWriteService? service;

  @override
  State<FreeWriteScreen> createState() => _FreeWriteScreenState();
}

class _FreeWriteScreenState extends State<FreeWriteScreen> {
  late final FreeWriteService _service = widget.service ?? FreeWriteService();
  final TextEditingController _ctrl = TextEditingController();
  final List<File> _images = <File>[];

  /// 选中话题(null = 跳过,随便写)
  FreeWriteTopic? _topic;

  /// 正在等 AI(含图片转写)
  bool _busy = false;

  /// 这一版的三段反馈
  FreeWriteFeedback? _feedback;

  /// 上一次成功提交的原文 + 它的不自然处数（「改一版」的对照基线）
  String _lastSubmitted = '';
  int _lastIssueCount = 0;

  /// 现在写的是上一版的修改(底部主按钮语义会变)
  bool _revising = false;

  String? _error;

  /// 首次提交后把用户**送到反馈那一段**（否则他停在上方，会以为"点了没反应"）
  final GlobalKey _feedbackKey = GlobalKey();

  /// 「改一版」时把视线带回编辑区
  final GlobalKey _editorKey = GlobalKey();

  /// 上次写过的那篇(Hive 记录;只用来给「接上上次那篇」)
  FreeWriteRecord? _lastRecord;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onTextChanged);
    // Hive 读盘是同步的且失败静默,放在首帧前也没有副作用
    _lastRecord = FreeWriteStore.latest();
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onTextChanged);
    _ctrl.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (!mounted) return;
    // 只管"能不能提交/字数小字",没有别的副作用
    setState(() {});
  }

  // ── 动作 ─────────────────────────────────────────────────────────────

  /// 提交:先转写图片(可选) → 一次调用拿三段反馈 → 落 Hive
  Future<void> _submit() async {
    if (_busy) return;
    var text = _ctrl.text.trim();
    final List<File> images = List<File>.of(_images);
    if (text.isEmpty && images.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // 图片只是"另一种输入方式":先转写成文字,再走同一套反馈
      if (images.isNotEmpty) {
        final String transcript =
            await DoubaoApiService().transcribeAnswer(images);
        text = mergeAnswerWithTranscript(text, transcript);
        if (!mounted) return;
        _images.clear();
        _ctrl.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
      final FreeWriteService service = _service;
      if (!service.isConfigured) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = '还没配文本模型：去「我的 → API 设置」填一个 DeepSeek key，再回来写。';
        });
        return;
      }
      final FreeWriteFeedback? result = await service.review(
        text: text,
        topic: _topic,
        previousText: _revising ? _lastSubmitted : null,
        previousIssueCount: _lastIssueCount,
      );
      if (!mounted) return;
      if (result == null) {
        setState(() {
          _busy = false;
          _error = '反馈没回来：可能是网络或 key 的问题，再点一次试试。';
        });
        return;
      }
      setState(() {
        _busy = false;
        _feedback = result;
        _lastSubmitted = text;
        _lastIssueCount = result.issueCount;
        _revising = false;
      });
      // 反馈在编辑区下方：不把用户带过去，他只会看到"什么都没发生"
      _revealAfterFrame(_feedbackKey);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '这次没提交成功：$e';
      });
    }
  }

  /// 「改一版」:把上一版原文预填回编辑区(反馈留着对照改)
  void _startRevise() {
    final String prev = _lastSubmitted.trim();
    if (prev.isEmpty) return;
    setState(() {
      _revising = true;
      _error = null;
    });
    _ctrl.value = TextEditingValue(
      text: prev,
      selection: TextSelection.collapsed(offset: prev.length),
    );
    // 反馈在下方、按钮在底部：不回编辑区的话用户只觉得"这按钮没用"
    _revealAfterFrame(_editorKey);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('上一版已填回编辑区，改完再点一次底部按钮')),
    );
  }

  /// 下一帧把某个区域滚进视野（找不到就静默跳过，不打断流程）
  void _revealAfterFrame(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? c = key.currentContext;
      if (c == null) return;
      Scrollable.ensureVisible(
        c,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: 0.04,
      );
    });
  }

  /// 可回退:改乱了就换回提交时的那一版
  void _restoreOriginal() {
    final String prev = _lastSubmitted;
    if (prev.isEmpty) return;
    _ctrl.value = TextEditingValue(
      text: prev,
      selection: TextSelection.collapsed(offset: prev.length),
    );
  }

  /// 接着上次那篇写(Hive 里的最近一条记录)
  void _resumeLastRecord() {
    final FreeWriteRecord? record = _lastRecord;
    if (record == null) return;
    setState(() {
      _topic = FreeWriteTopic.byId(record.topicId) ?? _topic;
      _revising = false;
      _error = null;
    });
    _ctrl.value = TextEditingValue(
      text: record.text,
      selection: TextSelection.collapsed(offset: record.text.length),
    );
  }

  /// 重新开始:清编辑器/反馈/图片(有内容先确认,免得手滑丢稿)
  Future<void> _restart() async {
    if (_ctrl.text.trim().isNotEmpty || _feedback != null) {
      final bool ok = await showRfConfirm(
        context,
        title: '重新开始写？',
        message: '这一版还没提交的文字会清空；已经提交过的反馈在「接上上次那篇」里还能找回。',
        confirmLabel: '清空',
        danger: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _feedback = null;
      _revising = false;
      _error = null;
      _lastSubmitted = '';
      _lastIssueCount = 0;
    });
    _images.clear();
    _ctrl.clear();
    _lastRecord = FreeWriteStore.latest();
  }

  /// 语音转写:追加到光标处(已有文字就换行接上)
  void _appendVoice(String text) {
    final String t = text.trim();
    if (t.isEmpty) return;
    final String current = _ctrl.text;
    final String joined =
        current.trim().isEmpty ? t : '${current.trimRight()}\n$t';
    _ctrl.value = TextEditingValue(
      text: joined,
      selection: TextSelection.collapsed(offset: joined.length),
    );
  }

  // ── 小数据 ───────────────────────────────────────────────────────────

  bool get _canSubmit =>
      !_busy && (_ctrl.text.trim().isNotEmpty || _images.isNotEmpty);

  /// 编辑区底下那行小字:不是字数要求,只是让人知道写了多少
  String get _countLabel {
    final int n = freeWriteWordCount(_ctrl.text);
    if (n == 0) return '没有字数要求，写一句也行';
    return '已写 $n 字词';
  }

  String _ago(DateTime time) {
    final Duration d = DateTime.now().difference(time);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inHours < 1) return '${d.inMinutes} 分钟前';
    if (d.inDays < 1) return '${d.inHours} 小时前';
    return '${d.inDays} 天前';
  }

  // ── 骨架 ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return RfPage(
      back: true,
      eyebrow: '不用题目 · 不打分',
      title: '自由写',
      subtitle: '随便写，写完我给你人话反馈',
      actions: <Widget>[
        RfHeaderAction(
          icon: Icons.refresh_rounded,
          tooltip: '重新开始',
          onTap: _busy ? null : _restart,
        ),
      ],
      // 底部浮动行动条要占高度:内容多留 100,最后一块不会被主按钮盖住
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      bottomBar: _bottomBar(),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final FreeWriteTopic? topic = _topic;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfNotice(
          icon: Icons.chat_bubble_outline_rounded,
          text: '反馈只有三件事：意思到没到、哪里不自然、更好的说法。写多写少、中英混写都行。',
        ),

        // ── 01 话题起头(可跳过)────────────────────────────────────
        RfSectionTitle(
          index: '01',
          title: '想写点什么',
          action: const RfTag(label: '可以跳过'),
        ),
        Wrap(
          spacing: RfGap.xs,
          runSpacing: RfGap.xs,
          children: <Widget>[
            for (final FreeWriteTopic t in FreeWriteTopic.values)
              RfPillButton(
                label: t.label,
                selected: _topic == t,
                onTap: () => setState(() => _topic = _topic == t ? null : t),
              ),
          ],
        ),
        if (topic != null)
          Padding(
            padding: const EdgeInsets.only(top: RfGap.xs),
            child: Text(
              '${topic.starter} —— ${topic.example}',
              style: RfType.meta(s).copyWith(height: 1.5),
            ),
          ),

        // ── 02 编辑区 ───────────────────────────────────────────────
        RfSectionTitle(
          index: '02',
          title: _revising ? '改一版：上一版已填回来' : '写在这里',
        ),
        RfCard(key: _editorKey, child: _editor(context)),

        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: RfGap.xs),
            child: RfNotice(
              icon: Icons.error_outline_rounded,
              text: _error!,
            ),
          ),

        // ── 03 三段反馈(提交后才有)────────────────────────────────
        if (_feedback != null)
          Column(
            key: _feedbackKey,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              RfSectionTitle(
                index: '03',
                title: _revising ? '上一版的反馈（照着改）' : '这一版的人话反馈',
                action: _revising
                    ? RfTertiaryButton(
                        label: '换回原稿',
                        icon: Icons.undo_rounded,
                        onPressed: _restoreOriginal,
                      )
                    : null,
              ),
              FreeWriteFeedbackView(feedback: _feedback!),
            ],
          ),
        const SizedBox(height: RfGap.xl),
      ],
    );
  }

  /// 编辑区：**固定高度、内部自己滚**。
  ///
  /// 为什么不让它随文字长高（v2.36 真机反馈"上传材料后卡住不能滑动"）：
  /// 之前 `maxLines: 16` 会让编辑框在长文时铺满整屏，而 TextField 自己会吃掉
  /// 手指拖动 —— 用户在框里滑，页面不动，看起来就是"卡死"。
  /// 现在框高固定，框内滚动、页面照常滚。
  Widget _editor(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final FreeWriteRecord? record = _lastRecord;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          height: _feedback == null ? 236 : 150,
          child: TextField(
            controller: _ctrl,
            // expands 必须配 maxLines/minLines 都为 null + 父级给定高度
            maxLines: null,
            minLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            textInputAction: TextInputAction.newline,
            keyboardType: TextInputType.multiline,
            style: RfType.body(s).copyWith(height: 1.7),
            decoration: InputDecoration(
              hintText: _topic?.example ?? '今天发生的一件小事、一句吐槽、一段读后感 —— 写多写少都行。',
              // 编辑区是"纸面":卡里再套一层描边框会让留白变成格子。
              // AppTheme 默认给了 OutlineInputBorder,这里逐个 border 关掉(只关 border 关不住)。
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              isDense: true,
              contentPadding: EdgeInsets.zero,
              hintStyle: RfType.body(s).copyWith(color: s.inkFaint),
            ),
          ),
        ),
        const SizedBox(height: RfGap.xs),
        Container(height: 1, color: RfGlass.hairline(s)),
        const SizedBox(height: RfGap.sm),
        Row(
          children: <Widget>[
            // v2.33 语音输入:说一句 → 转成文字填进来(不自动提交)
            VoiceInputButton(
              onText: _appendVoice,
              language: 'en',
              tooltip: '说一段，转成文字',
            ),
            const SizedBox(width: RfGap.xs),
            Expanded(
              child: Text(
                _busy ? '正在看这一版…' : _countLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfType.metaFaint(s),
              ),
            ),
          ],
        ),
        const SizedBox(height: RfGap.xs),
        // v2.24 图片输入:手写的、截图里的稿子先转写再反馈
        AnswerImageInput(
          images: _images,
          enabled: !_busy,
          hint: '手写稿/截图也行 —— 先转成文字，再按同一套给反馈',
          onChanged: (List<File> next) => setState(() {
            _images
              ..clear()
              ..addAll(next);
          }),
        ),
        if (record != null &&
            _ctrl.text.trim().isEmpty &&
            _feedback == null) ...<Widget>[
          const SizedBox(height: RfGap.xs),
          RfTertiaryButton(
            label: '接上上次那篇（${_ago(record.createdAt)}）',
            icon: Icons.history_rounded,
            onPressed: _resumeLastRecord,
          ),
        ],
      ],
    );
  }

  /// 底部栏:**只有 1 个主按钮**(写 / 改一版 两个语义互斥)
  Widget _bottomBar() {
    if (_feedback != null && !_revising) {
      return RfPrimaryButton(
        label: '改一版',
        icon: Icons.edit_rounded,
        onPressed: _busy ? null : _startRevise,
      );
    }
    return RfPrimaryButton(
      label: _revising ? '看看改得怎么样' : '写完了，看看反馈',
      icon: _revising ? Icons.check_rounded : Icons.auto_awesome_rounded,
      loading: _busy,
      enabled: _canSubmit,
      onPressed: _canSubmit ? _submit : null,
    );
  }
}
