/// 输出反馈 v2「表达反馈」门面（v2.37）。
///
/// 三块分工，**不要绕过门面直接依赖分片**：
/// - `output_expression_content.dart`：模型（ExpressionMeaning/Issue/Better/Feedback）
///   + 容错解析 `parseExpressionFeedback`；
/// - `output_expression_prompt.dart`：提示词（`expressionPromptSection` / `revisionNote`）；
/// - `output_expression_diff.dart`：「改一版」的本地对照（纯函数，不调模型）。
///
/// 产品口径（用户 2026-12-13 再次明确）：去掉的是**分数/档位/rubric**，
/// 不是去掉全面性 —— 反馈必须给「① 内容（说了什么）」「② 语言（词/语法/表达）」两块。
library;

export 'output_expression_content.dart';
export 'output_expression_diff.dart';
export 'output_expression_prompt.dart';
