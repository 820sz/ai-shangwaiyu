/// 输出 · **自由写**(v2.35 · brief B2):把「输出」从应试练习变回
/// **写 → 人话反馈 → 改一版**。
///
/// 产品口径(Lead 2026-12-13 定,`docs/05-2026-12_整理/BRIEF-B2-freewrite.md`):
/// - **自由写 = 默认主入口**:没有任何分数 / 维度分 / rubric / 字数要求;
/// - 反馈只有三段:① 意思到没到 ② 哪里不自然 ③ 更好的说法,各 1~3 条,
///   引用用户原句;
/// - 四阶练习保留,降级成「系统练习」里的第二入口(本文件不碰练习链路);
/// - 考试冲刺不动。
///
/// 复用纪律(**不另造一套**):
/// - 反馈结构 = [ExpressionFeedback] / [ExpressionMeaning] / [ExpressionIssue] /
///   [ExpressionBetter](`output_expression.dart`,**只读不改**);
/// - 「改一版」对照 = [RevisionDiff] / [revisionDigest](`output_expression_diff.dart`,
///   由主文件 export);diff 是本地纯函数,不额外调模型。
///
/// 记录落 Hive:现有 settings box 里的**单行 JSON 列表**(稳定 key
/// [FreeWriteStore.key]),不动数据库 schema —— 自由写是日常表达的流水,
/// 不是考核档案。
library;

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../config/constants.dart';
import 'deepseek_api.dart';
import 'output_expression.dart';

// ═══════════════════════════════════════════════════════════════════════
// 话题 chips:只是「给你一个起头」,不是命题作文
// ═══════════════════════════════════════════════════════════════════════

/// 一个起头话题。选中 ≠ 命题:**跑题不算错**(反馈里明确要求模型别按命题判)。
enum FreeWriteTopic {
  daily('daily', '日常', '今天发生的一件小事', '今早地铁上……'),
  work('work', '工作', '工作里想说的那句话', '这周和同事对齐之后……'),
  opinion('opinion', '观点', '你对一件事的看法', '我不同意「……」这个说法'),
  free('free', '自由写', '想到什么写什么，没有题目', '中文、英文、中英混写都行');

  const FreeWriteTopic(this.id, this.label, this.starter, this.example);

  /// 落 Hive 用（不要用 index：以后插话题不会把历史记录读错）
  final String id;

  /// chip 上的两个字
  final String label;

  /// 选中后编辑区上方那句"起头"(告诉用户可以写什么,不是要求)
  final String starter;

  /// 输入框 placeholder(短,不规定写多长)
  final String example;

  /// 按 id 还原(坏数据 → null,不抛)
  static FreeWriteTopic? byId(String id) {
    for (final topic in values) {
      if (topic.id == id) return topic;
    }
    return null;
  }
}

// ═══════════════════════════════════════════════════════════════════════
// 一次自由写的反馈(三段 + 可选的「改一版」对照)
// ═══════════════════════════════════════════════════════════════════════

/// 一次提交拿到的反馈。
///
/// **结构里没有任何分数字段** —— 不是"分数隐藏了",是这一层根本不接收分数,
/// 所以界面不可能漏出分数(验收硬标准:0 个分数 / 0 个维度分 / 0 个 rubric)。
class FreeWriteFeedback {
  /// 三段反馈(结构完全沿用表达式反馈,不新造)
  final ExpressionFeedback expression;

  /// 这一版原文(含图片转写后的合并文本)
  final String answer;

  /// 上一版原文(第一次提交为 null)
  final String? before;

  /// 前后对照(改一版才有;本地算,不调模型)
  final RevisionDiff? revision;

  const FreeWriteFeedback({
    required this.expression,
    required this.answer,
    this.before,
    this.revision,
  });

  /// 模型没按三段返回时,原文当纯文本展示(不白屏、不丢反馈)
  bool get isDegraded => expression.isDegraded;

  bool get isEmpty => expression.isEmpty;

  /// 这是第几版(第一次提交 = 1)
  bool get isRevision => revision != null;

  /// 这一版还剩几处不自然(给 [revisionDigest] 的对照口径)
  int get issueCount => expression.natural.length;

  /// 三段是否都有内容(渲染时用来决定"这次没额外要说的"提示)
  bool get hasThreeSections =>
      expression.meaning.hasContent ||
      expression.natural.isNotEmpty ||
      expression.better.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'answer': answer,
        'before': before ?? '',
        'expression': expression.toJson(),
        if (revision != null) 'revision_digest': revision!.digest,
      };
}

/// 把「模型解析结果 + 上一版原文」拼成一次自由写反馈(**纯函数**,可单测)。
///
/// 为什么 diff 放在这里而不是界面里:对照必须用**真实原文**算,界面的
/// 编辑框在提交后可能被清空;放在服务层一次算好,界面只负责画。
FreeWriteFeedback composeFreeWriteFeedback({
  required String answer,
  required ExpressionFeedback expression,
  String? previousText,
  int previousIssueCount = 0,
}) {
  final String current = answer.trim();
  final String prev = (previousText ?? '').trim();
  RevisionDiff? revision;
  if (prev.isNotEmpty) {
    // 一字未改也给对照:digest 会直说"这一版和上一版没有变化"(诚实,不假装改好了)
    revision = RevisionDiff(
      before: prev,
      after: current,
      digest: revisionDigest(
        before: prev,
        after: current,
        prevIssueCount: previousIssueCount,
        nextIssueCount: expression.natural.length,
      ),
    );
  }
  return FreeWriteFeedback(
    expression: expression,
    answer: current,
    before: prev.isEmpty ? null : prev,
    revision: revision,
  );
}

// ═══════════════════════════════════════════════════════════════════════
// 提示词(纯函数)
// ═══════════════════════════════════════════════════════════════════════

/// 自由写的系统提示词:只回答三件事,**禁止出现任何分数口径**。
///
/// 为什么不直接复用 `expressionPromptSection()`:那一段是**追加在评分提示词后面**的
/// ("除了维度分,你还要……"),在自由写里没有评分前提,直接拼会把"分数"重新引进来。
/// 但返回的 JSON 结构(meaning/natural/better)与解析器完全一致 ——
/// 解析仍走 [parseExpressionFeedback],**没有第二套解析**。
String buildFreeWriteSystemPrompt() => '''
你是一个陪写陪改的表达反馈者,不是评分器。用户随手写了一段(英文为主,也可能中英混写、
也可能是中文),你只回答三件事,全部用中文说人话:

1. meaning(意思到没到):passed 给 true/false;comment 一句判断,**必须提到用户写到的具体内容**;
   omitted 列出没交代清楚/跑偏的点(中文短句,没有就给 [])。
2. natural(哪里不自然):1~3 条。span 必须**照抄用户原句里的片段**(能在原文里一字不差找到);
   kind 从 语法|搭配|用词|时态|冠词|介词|主谓一致|中式表达|拼写|其他 里选一个;
   why 用中文一句话说清"为什么不自然";fix 给可以直接替换的写法(没有就空串);
   word 填这里最值得记住的一个英文词/搭配(没有就空串)。
3. better(更好的说法):1~3 条。original 照抄用户原句(片段或整句);suggestion 是
   **保留他原意**的更地道说法(不是标准答案背诵);why 一句为什么更好。

返回 JSON,结构固定(只输出 JSON,不要任何解释):
{"expression":{"meaning":{"passed":true,"comment":"...","omitted":[]},
 "natural":[{"span":"...","kind":"搭配","why":"...","fix":"...","word":"..."}],
 "better":[{"original":"...","suggestion":"...","why":"..."}]}}

纪律:
- **不许出现任何分数、维度分、档位、百分比、评分标准、rubric、字数要求** ——
  用户要的是"能不能用 / 哪里别扭 / 怎么改";
- 每条反馈都要引用用户原句,不要只讲抽象规则;
- 不要"整体不错/继续努力"这类套话;不要替他重写成一篇作文;
- 只有 1 处问题就给 1 条;没有问题 natural 给空数组,别硬找;
- 用户写的是中文就按中文反馈,不要把他的中文翻成英文;
- 话题只是"起头",不是命题作文:**跑题不算错**,只要还是他在说话。''';

/// 自由写的用户提示词(纯函数,可单测)。
///
/// 改一版时复用 [revisionNote] —— 和四阶练习的「改一版」是**同一份说明**,
/// 不复制一份措辞(两处口径漂移过,见 output_expression.dart 顶部说明)。
String buildFreeWriteUserPrompt({
  required String text,
  FreeWriteTopic? topic,
  String? previousText,
}) {
  final buffer = StringBuffer();
  if (topic != null) {
    buffer.writeln('【他选的话题】${topic.label}:${topic.starter}(只是起头,不是命题)');
  }
  final String prev = (previousText ?? '').trim();
  if (prev.isNotEmpty) {
    buffer
      ..writeln(revisionNote(previousAnswer: prev))
      ..writeln();
  }
  buffer
    ..writeln('【他写的原文】')
    ..writeln(text.trim())
    ..writeln()
    ..writeln('请按三段反馈回答(只给 JSON)。');
  return buffer.toString();
}

// ═══════════════════════════════════════════════════════════════════════
// 记录(Hive settings box 单行 JSON 列表)
// ═══════════════════════════════════════════════════════════════════════

/// 一次自由写的记录(攒着给"接着上次那篇"和以后复盘用)。
class FreeWriteRecord {
  /// epoch 毫秒(同毫秒两条也不会覆盖:列表是 append)
  final int id;

  /// [FreeWriteTopic.id];没选话题 = 空串
  final String topicId;

  /// 这一版原文
  final String text;

  final DateTime createdAt;

  /// 三段反馈(存 JSON;界面暂时只读原文,留它是为了复盘时不用再调一次模型)
  final Map<String, dynamic> feedback;

  const FreeWriteRecord({
    required this.id,
    required this.topicId,
    required this.text,
    required this.createdAt,
    this.feedback = const <String, dynamic>{},
  });

  factory FreeWriteRecord.fromFeedback(
    FreeWriteFeedback result, {
    FreeWriteTopic? topic,
  }) =>
      FreeWriteRecord(
        id: DateTime.now().millisecondsSinceEpoch,
        topicId: topic?.id ?? '',
        text: result.answer,
        createdAt: DateTime.now(),
        feedback: result.expression.toJson(),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'topic': topicId,
        'text': text,
        'created_at': createdAt.toIso8601String(),
        'feedback': feedback,
      };

  /// 容错:坏记录返回 null(跳过),不让一条脏数据毁掉整段历史
  static FreeWriteRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final text = '${raw['text'] ?? ''}'.trim();
    if (text.isEmpty) return null;
    final created = DateTime.tryParse('${raw['created_at']}') ?? DateTime.now();
    final feedback = raw['feedback'];
    return FreeWriteRecord(
      id: (raw['id'] as num?)?.toInt() ?? created.millisecondsSinceEpoch,
      topicId: '${raw['topic'] ?? ''}',
      text: text,
      createdAt: created,
      feedback: feedback is Map
          ? Map<String, dynamic>.from(feedback)
          : const <String, dynamic>{},
    );
  }
}

/// 自由写记录的存取(Hive settings box;box 没打开/读写失败一律静默降级)。
///
/// key 是**稳定**的:`output_freewrite_v1`。以后换结构升 v2,老 key 留着当历史,
/// 不做"读到一半猜结构"的兼容。
class FreeWriteStore {
  FreeWriteStore._();

  static const String key = 'output_freewrite_v1';

  /// 只留最近 30 条:自由写是流水,不是档案馆(别让 Hive 里堆几千条 JSON)
  static const int maxRecords = 30;

  static Box? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null; // 未初始化(测试/极早期启动):静默降级,不抛
    }
  }

  /// 全部记录(新→旧);坏数据跳过
  static List<FreeWriteRecord> loadAll() {
    try {
      final raw = _box?.get(key);
      if (raw is! List) return const <FreeWriteRecord>[];
      final out = <FreeWriteRecord>[];
      for (final item in raw) {
        final record = FreeWriteRecord.fromJson(item);
        if (record != null) out.add(record);
      }
      out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return out;
    } catch (e) {
      debugPrint('ReadFlow 自由写记录读取失败(当没有记录): $e');
      return const <FreeWriteRecord>[];
    }
  }

  /// 最近一条(首页/编辑区"接着上次那篇"用)
  static FreeWriteRecord? latest() {
    final all = loadAll();
    return all.isEmpty ? null : all.first;
  }

  /// 追加一条(新的在最前;超过 [maxRecords] 从尾部裁掉) —— 失败静默
  static Future<void> append(FreeWriteRecord record) async {
    try {
      final box = _box;
      if (box == null) return;
      final all = <FreeWriteRecord>[record, ...loadAll()];
      final capped = all.length > maxRecords
          ? all.sublist(0, maxRecords)
          : all;
      await box.put(key, <Map<String, dynamic>>[
        for (final r in capped) r.toJson(),
      ]);
    } catch (e) {
      debugPrint('ReadFlow 自由写记录保存失败(不影响这次反馈): $e');
    }
  }

  /// 清空(用户「重写」清到空时用;测试也用它兜底)
  static Future<void> clear() async {
    try {
      await _box?.delete(key);
    } catch (e) {
      debugPrint('ReadFlow 自由写记录清理失败(忽略): $e');
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════
// 服务
// ═══════════════════════════════════════════════════════════════════════

/// 自由写反馈服务:**一次 AI 调用出三段反馈**(不判分)。
class FreeWriteService {
  FreeWriteService({DeepseekApiService? api})
      : _api = api ?? DeepseekApiService();

  final DeepseekApiService _api;

  /// 是否配了文本模型(没配时界面直接说"去设置里填 key",不假装能点)
  bool get isConfigured => _api.isConfigured;

  /// 提交一段,拿三段反馈。
  ///
  /// 返回 null = 没拿到可用内容(未配置/网络失败);**模型返回了文字但不是结构化
  /// JSON** 时降级成 [ExpressionFeedback.degraded],原文照样给用户看(不白屏)。
  ///
  /// [previousText] 只给「改一版」用:同一次调用里让模型知道这是第二版,
  /// 前后对照由 [composeFreeWriteFeedback] 本地算,不额外增加请求。
  Future<FreeWriteFeedback?> review({
    required String text,
    FreeWriteTopic? topic,
    String? previousText,
    int previousIssueCount = 0,
    bool save = true,
  }) async {
    final String answer = text.trim();
    if (answer.isEmpty) return null;
    String? content;
    try {
      content = await _api.completeJson(
        system: buildFreeWriteSystemPrompt(),
        user: buildFreeWriteUserPrompt(
          text: answer,
          topic: topic,
          previousText: previousText,
        ),
        maxTokens: 1536,
        // 短段反馈:温度略高一点,免得每条都写得像模板
        temperature: 0.4,
        // 自由写要"写完就能看到":轻思考足够,重思考只会让用户干等
        thinkingLevel: 'low',
      );
    } catch (e) {
      debugPrint('ReadFlow 自由写反馈失败: $e');
      return null;
    }
    if (content == null || content.trim().isEmpty) return null;
    // 解析器与四阶练习共用:优先结构化三段,解析不出来就把原文当纯文本反馈
    final expression =
        parseExpressionFeedback(content) ?? ExpressionFeedback.degraded(content);
    final result = composeFreeWriteFeedback(
      answer: answer,
      expression: expression,
      previousText: previousText,
      previousIssueCount: previousIssueCount,
    );
    if (save) {
      await FreeWriteStore.append(
        FreeWriteRecord.fromFeedback(result, topic: topic),
      );
    }
    return result;
  }
}

// ═══════════════════════════════════════════════════════════════════════
// 小工具(纯函数)
// ═══════════════════════════════════════════════════════════════════════

/// 已写的"字词"数(英文按词、中文按字)。
///
/// 只用于编辑区底下那行小字,不是字数要求 —— 自由写没有任何字数门槛。
int freeWriteWordCount(String text) {
  final String flat = text.trim();
  if (flat.isEmpty) return 0;
  final latin =
      RegExp(r"[A-Za-z0-9]+(?:['’][A-Za-z]+)*").allMatches(flat).length;
  final cjk = RegExp(r'[\u4e00-\u9fff]').allMatches(flat).length;
  return latin + cjk;
}

/// 把一条记录压成一行摘要(日志/测试断言用,不进 UI)
@visibleForTesting
String describeFreeWrite(FreeWriteFeedback result) {
  if (result.isDegraded) {
    return 'degraded(${result.expression.rawText.length} chars)';
  }
  return 'meaning(${result.expression.meaning.passed ? 'passed' : 'missed'}) · '
      'natural(${result.issueCount}) · better(${result.expression.better.length})'
      '${result.isRevision ? ' · revision' : ''}';
}

