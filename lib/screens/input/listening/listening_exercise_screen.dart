/// 听力理解题页(v2.33)。
///
/// 三个诚实点，都写在界面上：
/// 1. 题目**按节目简介出**（拿不到逐字稿，也不转写版权音频）—— 页面顶部明写；
/// 2. 没配 API / 简介太短时**不出题**，直接说原因，不留假按钮；
/// 3. 判分纯本地；错题自动进错误档案并给回执（"已记入错误档案"）。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_exercise.dart';
import '../../../widgets/rf/rf.dart';

class ListeningExerciseScreen extends StatefulWidget {
  const ListeningExerciseScreen({
    super.key,
    required this.episode,
    required this.sourceLabel,
  });

  final ListeningEpisode episode;
  final String sourceLabel;

  @override
  State<ListeningExerciseScreen> createState() =>
      _ListeningExerciseScreenState();
}

/// 页面状态机：加载 → 出题失败/没配 API/没题 → 答题 → 结果
enum _Phase { loading, noApi, tooShort, failed, answering, graded }

class _ListeningExerciseScreenState extends State<ListeningExerciseScreen> {
  _Phase _phase = _Phase.loading;
  ListeningQuiz? _quiz;
  List<int?> _answers = const <int?>[];
  ListeningGrade? _grade;
  String? _receipt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!ListeningExercise.canMakeQuiz(widget.episode)) {
      setState(() => _phase = _Phase.tooShort);
      return;
    }
    final ListeningQuiz? cached =
        ListeningExercise.cached(widget.episode.id);
    if (cached != null) {
      _useQuiz(cached);
      return;
    }
    setState(() => _phase = _Phase.loading);
    final ListeningQuiz? quiz =
        await ListeningExercise.generate(widget.episode);
    if (!mounted) return;
    if (quiz == null) {
      setState(() => _phase = _Phase.failed);
      return;
    }
    _useQuiz(quiz);
  }

  void _useQuiz(ListeningQuiz quiz) {
    setState(() {
      _quiz = quiz;
      _answers = List<int?>.filled(quiz.questions.length, null);
      _grade = null;
      _receipt = null;
      _phase = _Phase.answering;
    });
  }

  Future<void> _submit() async {
    final ListeningQuiz? quiz = _quiz;
    if (quiz == null) return;
    final ListeningGrade grade =
        ListeningExercise.grade(quiz, _answers);
    final int written = await ListeningExercise.pushErrors(grade);
    if (!mounted) return;
    setState(() {
      _grade = grade;
      _phase = _Phase.graded;
      _receipt = grade.wrongIndexes.isEmpty
          ? '全部答对，不用记错误档案。'
          : (written > 0
              ? '已记入错误档案（听力理解）· 这一集错了 ${grade.wrongIndexes.length} 题'
              : '错题没记进去（数据库暂时不可用），不影响你接着做。');
    });
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfPage(
      title: '听力理解',
      eyebrow: widget.sourceLabel,
      scroll: false,
      bottomBar: _bottomBar(s),
      body: ListView(
        padding: RfGap.page,
        children: <Widget>[
          Text(
            widget.episode.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: RfType.cardTitle(s),
          ),
          const SizedBox(height: RfGap.xs),
          RfNotice(
            icon: Icons.info_outline_rounded,
            text: _quiz?.basis == null
                ? '题目按节目简介出（拿不到逐字稿，也不转写版权音频）'
                : '题目按${_quiz!.basis}出，不是逐字稿',
          ),
          const SizedBox(height: RfGap.sm),
          ..._buildBody(s),
        ],
      ),
    );
  }

  List<Widget> _buildBody(V4Skin s) {
    switch (_phase) {
      case _Phase.loading:
        return <Widget>[const RfLoading(label: '正在按节目简介出题…')];
      case _Phase.tooShort:
        return <Widget>[
          RfEmptyState(
            icon: Icons.text_snippet_outlined,
            title: '这一集简介太短，出不了像样的题',
            hint: '换一集简介完整的（NPR 的 Life Kit / Planet Money 一般都有）',
            action: RfSecondaryButton(
              label: '换一集',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ];
      case _Phase.noApi:
      case _Phase.failed:
        return <Widget>[
          RfEmptyState(
            icon: Icons.wifi_tethering_error_rounded,
            title: _phase == _Phase.noApi ? '还没配 AI 服务' : '这次没出成题',
            hint: _phase == _Phase.noApi
                ? '在「我的 → 设置 → API 设置」里配好 DeepSeek Key 再来'
                : '可能是网络或模型返回不合法；可以重试一次',
            action: RfSecondaryButton(label: '重试', onPressed: _load),
          ),
        ];
      case _Phase.answering:
        return _questionList(s);
      case _Phase.graded:
        return _resultList(s);
    }
  }

  // ── 答题 ────────────────────────────────────────────────────────────

  List<Widget> _questionList(V4Skin s) {
    final ListeningQuiz quiz = _quiz!;
    return <Widget>[
      for (int i = 0; i < quiz.questions.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: RfGap.sm),
          child: RfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('第 ${i + 1} 题', style: RfType.meta(s)),
                const SizedBox(height: 2),
                Text(quiz.questions[i].stem, style: RfType.rowTitle(s)),
                const SizedBox(height: RfGap.xs),
                for (int k = 0; k < quiz.questions[i].options.length; k++)
                  _optionRow(
                    s,
                    label: String.fromCharCode(65 + k),
                    text: quiz.questions[i].options[k],
                    selected: _answers[i] == k,
                    onTap: () => setState(() {
                      _answers = List<int?>.from(_answers)..[i] = k;
                    }),
                  ),
              ],
            ),
          ),
        ),
    ];
  }

  Widget _optionRow(
    V4Skin s, {
    required String label,
    required String text,
    required bool selected,
    required VoidCallback onTap,
  }) =>
      RfTapScale(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: selected
                ? Color.alphaBlend(
                    s.accent.withValues(alpha: 0.14), s.surface)
                : s.surfaceAlt.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(RfRadius.control),
            border: Border.all(
              color: selected ? s.accent : RfGlass.hairline(s),
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: <Widget>[
              Text(
                label,
                style: RfType.badge(s).copyWith(
                  color: selected ? s.accent : s.inkFaint,
                ),
              ),
              const SizedBox(width: RfGap.xs),
              Expanded(
                child: Text(
                  text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.body(s).copyWith(fontSize: 13.5),
                ),
              ),
            ],
          ),
        ),
      );

  // ── 结果 ────────────────────────────────────────────────────────────

  List<Widget> _resultList(V4Skin s) {
    final ListeningQuiz quiz = _quiz!;
    final ListeningGrade grade = _grade!;
    return <Widget>[
      RfCard(
        child: Row(
          children: <Widget>[
            Text(
              '${grade.correct}/${grade.total}',
              style: RfType.heroNumber(s).copyWith(fontSize: 28),
            ),
            const SizedBox(width: RfGap.sm),
            Expanded(
              child: Text(
                grade.passedHalf ? '听得进去，继续' : '先抓大意，再抠细节',
                style: RfType.meta(s),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: RfGap.sm),
      if (_receipt != null)
        Padding(
          padding: const EdgeInsets.only(bottom: RfGap.sm),
          child: RfNotice(icon: Icons.fact_check_outlined, text: _receipt!),
        ),
      const RfSectionTitle(index: '01', title: '逐题看'),
      for (int i = 0; i < quiz.questions.length; i++)
        RfCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    grade.perQuestion[i]
                        ? Icons.check_circle_rounded
                        : Icons.cancel_rounded,
                    size: 18,
                    color: grade.perQuestion[i] ? s.accent : s.inkSoft,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      quiz.questions[i].stem,
                      style: RfType.rowTitle(s),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '正确：${quiz.questions[i].options[quiz.questions[i].answerIndex]}',
                style: RfType.meta(s),
              ),
              if (_answers[i] != null && !grade.perQuestion[i])
                Text(
                  '你选了：${quiz.questions[i].options[_answers[i]!]}',
                  style: RfType.metaFaint(s),
                ),
              if (quiz.questions[i].why.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  quiz.questions[i].why,
                  style: RfType.body(s).copyWith(fontSize: 13),
                ),
              ],
            ],
          ),
        ),
    ];
  }

  // ── 底部按钮 ────────────────────────────────────────────────────────

  Widget? _bottomBar(V4Skin s) {
    switch (_phase) {
      case _Phase.answering:
        final bool allAnswered =
            _answers.isNotEmpty && _answers.every((int? a) => a != null);
        return RfPrimaryButton(
          label: allAnswered ? '提交答案' : '还有题没选',
          enabled: allAnswered,
          onPressed: allAnswered ? _submit : null,
        );
      case _Phase.graded:
        return Row(
          children: <Widget>[
            Expanded(
              child: RfSecondaryButton(
                label: '再做一遍',
                expand: true,
                onPressed: () => setState(() {
                  _answers = List<int?>.filled(_quiz!.questions.length, null);
                  _grade = null;
                  _receipt = null;
                  _phase = _Phase.answering;
                }),
              ),
            ),
            const SizedBox(width: RfGap.xs),
            Expanded(
              child: RfPrimaryButton(
                label: '听下一集',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ],
        );
      case _Phase.loading:
      case _Phase.noApi:
      case _Phase.tooShort:
      case _Phase.failed:
        return null;
    }
  }
}
