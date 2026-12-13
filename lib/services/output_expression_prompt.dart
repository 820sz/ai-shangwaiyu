/// 输出反馈 · **提示词纯函数**（v2.37 从 output_expression.dart 拆出）。
///
/// 只加字段、不加请求：三段/两块反馈与维度分共用同一次 AI 调用的 JSON。
library;

// ═══════════════════════════════════════════════════════════════════════
// 提示词(纯函数)
// ═══════════════════════════════════════════════════════════════════════

/// 追加到 [buildScoringPrompt] 尾部的「三段反馈」段落。
///
/// 为什么追加在评分提示词里:**只加字段、不加请求**。用户每提交一次仍然只有
/// 一次 AI 调用;三段反馈与维度分共用同一份 JSON。
String expressionPromptSection() => '''
【表达反馈(两块,和分数放在同一个 JSON 里)】
除了维度分,你还要用**人话**把意见分成**两块**给全。这是默认主反馈,分数只是可选的考试口径。

① content(内容:说了什么)——**必给**:
   - passed 给 true/false;verdict 一句话判断(必须提到作答里的具体内容);
   - evidence 写判断依据;
   - praise:这块没问题时给一句**具体**肯定(不要"不错/继续努力")；
   - omissions 列出漏掉/跑偏的信息,每条 {span:原句片段, why:为什么算漏, fix:补什么};
   - structure 列结构/顺序问题(开头结尾、段落顺序、该展开没展开),每条同上。
② 语言(怎么说)——**必给**,分三类,一律 0~3 条:
   - 词:kind 用「用词/搭配」,span 必须照抄原句片段,why 一句中文,fix 给可直接替换的英文;
   - 语法:kind 用「语法/时态/单复数/冠词/介词/主谓一致/句法」之一,其余同上;
   - 表达:kind 用「中式表达/冗余/语气/其他」,其余同上;
   - natural 数组装这三类(用 kind 区分),better 再给 1~3 条「更好的说法」:
     original 照抄原句,suggestion 保留原意的地道说法,why 一句为什么更好。

【表达反馈纪律】
- **两块钱都要给**:语言没问题就给空数组 + 在 content.praise 里具体说明好在哪;
- 每条意见都必须有 span(或整篇说明)+ why + fix;只给评价不给改法 = 不合格;
- 中文解释、英文示例;**禁止**"整体不错/继续努力/有待提高"这类空话;
- 考试 rubric 与日常表达冲突时:先服从"地道自然",维度分仍按 rubric 给。''';

/// 「改一版」再提交时的补充说明(让模型知道这是第二版,不需要额外调用)。
///
/// 只做**评这一版**:上一版原文已经由用户对照,不要求模型逐句 diff
/// (diff 由本地纯函数算,见 [diffTokens],零成本且不会因模型幻觉跑偏)。
String revisionNote({required String previousAnswer}) {
  final prev = previousAnswer.trim();
  if (prev.isEmpty) return '';
  final short = prev.length > 600 ? '${prev.substring(0, 600)}…' : prev;
  return '【这是修改后的第二版】用户在看过上一版反馈后改了一版。'
      '请只评这一版:先说这一版哪里变好了(写进 meaning.comment 的一句话里),'
      '再指出仍然不自然的点。上一版原文(仅供对照,不要逐句 diff):\n$short';
}

/// [revisionNote] 的别名：v2.37 的反馈视图按这个语义名调用（同一实现）。
String revisionNoteForRevision({required String previousAnswer}) =>
    revisionNote(previousAnswer: previousAnswer);

/// 「表达反馈」JSON 的字段规格（给别的提示词复用它，不要各写一份）。
///
/// 只有两块钱：content（内容：说了什么）+ natural/better（语言：词/语法/表达）。
/// 任何要模型给"表达反馈"的提示词都拼这一段，避免两份口径漂移。
String expressionBlockSpec() => '''
"expression": {
  "content": {
    "passed": true/false,
    "verdict": "一句话判断，必须提到作答里的具体内容",
    "evidence": "判断依据",
    "praise": "这块没问题时给一句具体的肯定（禁止"不错/继续努力"）",
    "omissions": [{"span":"原句片段","why":"为什么算漏","fix":"补什么"}],
    "structure": [{"span":"原句片段","why":"结构问题","fix":"怎么调"}]
  },
  "natural": [
    {"span":"照抄原句片段","kind":"用词|搭配|语法|时态|单复数|冠词|介词|主谓一致|中式表达|其他",
     "why":"一句中文说明为什么不自然","fix":"可直接替换的英文片段"}
  ],
  "better": [
    {"original":"照抄原句","suggestion":"保留原意的地道说法","why":"为什么更好"}
  ]
}''';
