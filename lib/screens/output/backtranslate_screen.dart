/// 输出 · **回译对照**页(v2.37 · B4-4):原文 vs 我的,逐句看差在哪。
///
/// 用户原话:
/// > 「需要增加回译功能——即,用户可上传原英文或者译文,然后再上传自己写的答案,
/// >  ai 进行原来的作文改错的基础上增加一个原文对比环节即——原文为什么好,
/// >  原文和我写的表达有什么区别?——这种差异化分析。」
///
/// 页面口径(测试守着的):
/// - 两个输入:**参考原文** + **我的译文**,都支持 粘贴 / 拍照转文字 / 语音转文字;
/// - **两份都有内容才能提交**:缺哪份就说缺哪份(在按钮上方如实写,不假装能点);
/// - 提交后:并排对照 + 原文为什么 + 差在哪 + 下一版 + 内容/语言两块,**零分数**;
/// - 记录落 Hive([BackTranslateStore]),不改 DB schema。
///
/// 入口:自由写页的「回译对照」行(输出首页再加一行的话由 Lead 决定,
/// 见本批回报里给的 3 行片段)。
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import '../../services/doubao_api.dart';
import '../../services/output_backtranslate.dart';
import '../../widgets/answer_image_input.dart';
import '../../widgets/rf/rf.dart';
import '../../widgets/voice_input_button.dart';
import 'widgets/backtranslate_compare_view.dart';

/// 回译对照页。
class BackTranslateScreen extends StatefulWidget {
  const BackTranslateScreen({super.key, this.service});

  /// 对照服务(生产默认 [BackTranslateService])。
  ///
  /// 只给测试注入假服务用,**不是界面开关** —— 页面没有任何"换服务"的假按钮。
  final BackTranslateService? service;

  @override
  State<BackTranslateScreen> createState() => _BackTranslateScreenState();
}

class _BackTranslateScreenState extends State<BackTranslateScreen> {
  late final BackTranslateService _service =
      widget.service ?? BackTranslateService();

  final TextEditingController _refCtrl = TextEditingController();
  final TextEditingController _mineCtrl = TextEditingController();
  final List<File> _refImages = <File>[];
  final List<File> _mineImages = <File>[];

  bool _busy = false;
  String? _error;
  BackTranslateResult? _result;

  /// 结果出现后滚到可见处（否则用户停在上方会以为"点了没反应"）
  final GlobalKey _resultKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _refCtrl.addListener(_onChanged);
    _mineCtrl.addListener(_onChanged);
  }

  @override
  void dispose() {
    _refCtrl.removeListener(_onChanged);
    _mineCtrl.removeListener(_onChanged);
    _refCtrl.dispose();
    _mineCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {});
  }

  // ── 动作 ─────────────────────────────────────────────────────────────

  /// 提交:两份都先转写(可选) → 校验 → 一次调用出对照 + 两块反馈
  Future<void> _submit() async {
    if (_busy) return;
    var reference = _refCtrl.text.trim();
    var mine = _mineCtrl.text.trim();
    final List<File> refImages = List<File>.of(_refImages);
    final List<File> mineImages = List<File>.of(_mineImages);
    if (backTranslateMissingHint(reference, mine) != null &&
        refImages.isEmpty &&
        mineImages.isEmpty) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (refImages.isNotEmpty) {
        final String transcript =
            await DoubaoApiService().transcribeAnswer(refImages);
        reference = mergeAnswerWithTranscript(reference, transcript);
        if (!mounted) return;
        _refImages.clear();
        _refCtrl.value = TextEditingValue(
          text: reference,
          selection: TextSelection.collapsed(offset: reference.length),
        );
      }
      if (mineImages.isNotEmpty) {
        final String transcript =
            await DoubaoApiService().transcribeAnswer(mineImages);
        mine = mergeAnswerWithTranscript(mine, transcript);
        if (!mounted) return;
        _mineImages.clear();
        _mineCtrl.value = TextEditingValue(
          text: mine,
          selection: TextSelection.collapsed(offset: mine.length),
        );
      }
      // 转写完再校验一次(拍照可能是空的/没识别出来)
      final String? missing = backTranslateMissingHint(reference, mine);
      if (missing != null) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = missing;
        });
        return;
      }
      if (!_service.isConfigured) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = '还没配文本模型：去「我的 → API 设置」填一个 DeepSeek key，再回来对照。';
        });
        return;
      }
      final BackTranslateResult? result = await _service.analyze(
        reference: reference,
        mine: mine,
      );
      if (!mounted) return;
      if (result == null) {
        setState(() {
          _busy = false;
          _error = '对照没回来：可能是网络或 key 的问题，再点一次试试。';
        });
        return;
      }
      setState(() {
        _busy = false;
        _result = result;
      });
      _revealResult();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '这次没对照成功：$e';
      });
    }
  }

  void _revealResult() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? c = _resultKey.currentContext;
      if (c == null) return;
      Scrollable.ensureVisible(
        c,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: 0.04,
      );
    });
  }

  /// 重新开始:清两份输入与结果(有内容先确认,免得手滑丢稿)
  Future<void> _restart() async {
    if (_refCtrl.text.trim().isNotEmpty ||
        _mineCtrl.text.trim().isNotEmpty ||
        _result != null) {
      final bool ok = await showRfConfirm(
        context,
        title: '重新开始对照？',
        message: '两份输入和这次的对照结果都会清空。',
        confirmLabel: '清空',
        danger: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _result = null;
      _error = null;
    });
    _refImages.clear();
    _mineImages.clear();
    _refCtrl.clear();
    _mineCtrl.clear();
  }

  void _appendVoice(TextEditingController controller, String text) {
    final String t = text.trim();
    if (t.isEmpty) return;
    final String current = controller.text;
    final String joined =
        current.trim().isEmpty ? t : '${current.trimRight()}\n$t';
    controller.value = TextEditingValue(
      text: joined,
      selection: TextSelection.collapsed(offset: joined.length),
    );
  }

  // ── 小数据 ───────────────────────────────────────────────────────────

  bool get _canSubmit =>
      !_busy &&
      (_result == null) &&
      backTranslateMissingHint(_refCtrl.text, _mineCtrl.text) == null;

  /// 缺哪份就写哪份(按钮上方,如实说明为什么点不了)
  String? get _missingHint =>
      backTranslateMissingHint(_refCtrl.text, _mineCtrl.text);

  // ── 骨架 ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return RfPage(
      back: true,
      eyebrow: '原文 vs 我的 · 不打分',
      title: '回译对照',
      subtitle: '贴上原文，再贴上你的译文，我给你逐句对照',
      actions: <Widget>[
        RfHeaderAction(
          icon: Icons.refresh_rounded,
          tooltip: '重新开始',
          onTap: _busy ? null : _restart,
        ),
      ],
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      bottomBar: _bottomBar(),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfNotice(
          icon: Icons.compare_arrows_rounded,
          text: '两份都要有内容才能对照：参考原文 + 我的译文。可以粘贴、拍照或语音转文字。',
        ),

        RfSectionTitle(
          index: '01',
          title: '参考原文',
          action: const RfTag(label: '英文原文或中文译文'),
        ),
        RfCard(
          child: _editor(
            controller: _refCtrl,
            images: _refImages,
            hint: '贴一段英文原文（或别人给定的中文译文）……',
            imageHint: '手写/截图也行 —— 先转成文字，再参与对照',
            onImages: (next) => setState(() {
              _refImages
                ..clear()
                ..addAll(next);
            }),
          ),
        ),

        RfSectionTitle(
          index: '02',
          title: '我的译文',
          action: Text('${freeBackTranslateWordCount(_mineCtrl.text)} 字词',
              style: RfType.meta(s)),
        ),
        RfCard(
          child: _editor(
            controller: _mineCtrl,
            images: _mineImages,
            hint: '写下你的译文 / 你的写法……',
            imageHint: '手写的稿子拍照也行 —— 先转成文字',
            onImages: (next) => setState(() {
              _mineImages
                ..clear()
                ..addAll(next);
            }),
          ),
        ),

        if (_missingHint != null)
          Padding(
            padding: const EdgeInsets.only(top: RfGap.xs),
            child: RfNotice(
              icon: Icons.info_outline_rounded,
              text: _missingHint!,
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: RfGap.xs),
            child: RfNotice(
              icon: Icons.error_outline_rounded,
              text: _error!,
            ),
          ),

        if (_result != null)
          Column(
            key: _resultKey,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 对照区自己的小节从 01 开始(并排对照/原文为什么/差在哪/下一版),
              // 这里不再给序号,免得两个「03」打架
              const RfSectionTitle(title: '这次的对照'),
              BackTranslateCompareView(result: _result!),
            ],
          ),
        const SizedBox(height: RfGap.xl),
      ],
    );
  }

  /// 一个输入区:固定高度编辑框(框内自己滚,页面照常滚) + 语音 + 拍照
  Widget _editor({
    required TextEditingController controller,
    required List<File> images,
    required String hint,
    required String imageHint,
    required ValueChanged<List<File>> onImages,
  }) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          height: 150,
          child: TextField(
            controller: controller,
            maxLines: null,
            minLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            textInputAction: TextInputAction.newline,
            keyboardType: TextInputType.multiline,
            style: RfType.body(s).copyWith(height: 1.6),
            decoration: InputDecoration(
              hintText: hint,
              // 纸面留白:AppTheme 默认给 OutlineInputBorder,逐个关掉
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
            VoiceInputButton(
              onText: (t) => _appendVoice(controller, t),
              language: 'en',
              tooltip: '说一段，转成文字',
            ),
            const SizedBox(width: RfGap.xs),
            Expanded(
              child: Text(
                _busy ? '正在对照…' : '不用写满，一句也行',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfType.metaFaint(s),
              ),
            ),
          ],
        ),
        const SizedBox(height: RfGap.xs),
        AnswerImageInput(
          images: images,
          enabled: !_busy,
          hint: imageHint,
          onChanged: onImages,
        ),
      ],
    );
  }

  /// 底部栏:**只有 1 个主按钮**
  Widget _bottomBar() {
    if (_result != null) {
      return RfPrimaryButton(
        label: '再对照一次',
        icon: Icons.refresh_rounded,
        onPressed: _busy
            ? null
            : () {
                setState(() => _result = null);
                _submit();
              },
      );
    }
    return RfPrimaryButton(
      label: '开始对照',
      icon: Icons.compare_arrows_rounded,
      loading: _busy,
      enabled: _canSubmit,
      onPressed: _canSubmit ? _submit : null,
    );
  }
}

/// 已写"字词"数(英文按词、中文按字):只做提示,不是字数要求
int freeBackTranslateWordCount(String text) {
  final String flat = text.trim();
  if (flat.isEmpty) return 0;
  final int latin =
      RegExp(r"[A-Za-z0-9]+(?:['’][A-Za-z]+)*").allMatches(flat).length;
  final int cjk = RegExp(r'[\u4e00-\u9fff]').allMatches(flat).length;
  return latin + cjk;
}
