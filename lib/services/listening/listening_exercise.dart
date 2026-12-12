/// 听力理解题(v2.33)：围绕**这一集播客的标题与简介**出题。
///
/// ## 为什么只能基于简介，而不是逐字稿
/// 本项目**不下载、不转写版权音频**（路线图 §4.1 的合法边界）。RSS 的 `<description>`
/// 是节目方公开发布的那段介绍，已经是能拿到的全部文字了。所以：
/// - 出题与做题都**不声称"听懂了整集"**，界面明写"按节目简介出题"；
/// - 提示词里要求模型**不许编造简介里没有的具体数字/事实**；
/// - 等 v2.33 后段接上"节目页文字/官方 transcript"再升级题型（那一步会同步改口径）。
///
/// ## 纪律
/// - 解析**全程容错**：带 ```围栏、中文键名、答案是字母、选项不足都能降级，
///   实在解析不出就返回空列表（界面说"这一集出不了题"），绝不抛异常；
/// - 题目**缓存到 Hive**（settings box，不新建 box）：同一集反复进不重复调模型；
/// - 判分是纯本地计算，没有额外 AI 调用；错题通过 [pushErrors] 进错误档案。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../config/constants.dart';
import '../database.dart';
import '../deepseek_api.dart';
import 'listening_catalog.dart';

/// 一道听力理解题
class ListeningQuestion {
  const ListeningQuestion({
    required this.stem,
    required this.options,
    required this.answerIndex,
    this.why = '',
  });

  /// 题干（英文，练听力理解）
  final String stem;

  /// 选项（英文，3~4 个）
  final List<String> options;

  /// 正确选项下标
  final int answerIndex;

  /// 中文解析（"为什么是它"）
  final String why;
}

/// 一集的一套题
class ListeningQuiz {
  const ListeningQuiz({
    required this.episodeId,
    required this.questions,
    required this.createdAt,
    this.basis = '节目简介',
  });

  final String episodeId;
  final List<ListeningQuestion> questions;
  final DateTime createdAt;

  /// 出题依据（界面上显示"按节目简介出题"，不假装是逐字稿）
  final String basis;

  Map<String, Object?> toMap() => <String, Object?>{
        'episodeId': episodeId,
        'basis': basis,
        'createdAt': createdAt.toIso8601String(),
        'questions': <Map<String, Object?>>[
          for (final ListeningQuestion q in questions)
            <String, Object?>{
              'stem': q.stem,
              'options': q.options,
              'answer': q.answerIndex,
              'why': q.why,
            },
        ],
      };

  static ListeningQuiz? fromMap(Map<Object?, Object?> raw) {
    final String id = (raw['episodeId'] ?? '').toString();
    if (id.isEmpty) return null;
    final Object? qs = raw['questions'];
    if (qs is! List) return null;
    final List<ListeningQuestion> out = <ListeningQuestion>[];
    for (final Object? e in qs) {
      if (e is! Map) continue;
      final Object? opts = e['options'];
      if (opts is! List) continue;
      final List<String> options = <String>[
        for (final Object? o in opts)
          if (o != null) o.toString(),
      ];
      if (options.length < 2) continue;
      final int answer = (e['answer'] is num)
          ? (e['answer'] as num).toInt()
          : int.tryParse('${e['answer']}') ?? 0;
      out.add(ListeningQuestion(
        stem: (e['stem'] ?? '').toString(),
        options: options,
        answerIndex: answer.clamp(0, options.length - 1),
        why: (e['why'] ?? '').toString(),
      ));
    }
    if (out.isEmpty) return null;
    return ListeningQuiz(
      episodeId: id,
      questions: out,
      basis: (raw['basis'] ?? '节目简介').toString(),
      createdAt: DateTime.tryParse((raw['createdAt'] ?? '').toString()) ??
          DateTime(2026),
    );
  }
}

/// 判分结果（纯本地）
class ListeningGrade {
  const ListeningGrade({
    required this.total,
    required this.perQuestion,
  });

  final int total;

  /// 每题对错（长度 = total）
  final List<bool> perQuestion;

  int get correct => perQuestion.where((bool ok) => ok).length;

  List<int> get wrongIndexes => <int>[
        for (int i = 0; i < perQuestion.length; i++)
          if (!perQuestion[i]) i,
      ];

  bool get passedHalf => correct * 2 >= total;
}

class ListeningExercise {
  ListeningExercise._();

  static const String keyQuizzes = 'listening_quizzes';

  /// 缓存上限：题目不大，但 settings box 是同步读的，封顶避免拖慢启动
  static const int maxCachedQuizzes = 30;

  /// 简介至少要这么长才值得出题（太短出不了像样的题，也是"不编题"的底线）
  static const int minBasisChars = 40;

  static bool canMakeQuiz(ListeningEpisode ep) =>
      ep.summary.trim().length >= minBasisChars;

  // ── 提示词 ──────────────────────────────────────────────────────────

  static const String systemPrompt = '''
你是英语听力老师。你**只能看到一集播客的标题和节目简介**，拿不到音频，也拿不到逐字稿。

请出 3 道听力理解题：1 道主旨、1 道细节、1 道推断。要求：
1. 题干和选项用**英文**，每题 4 个选项，只有一个正确答案；
2. 选项要短（每题总字数尽量 ≤ 40 词），不要出现 "All of the above"；
3. **不许编造简介里没有的具体数字、人名、结论**；简介信息不够时，改出"这一集最可能讲什么/最不可能讲什么"这类题；
4. 解析（why）用**中文**，一句话说清依据。

只输出 JSON，不要任何解释：
{"questions":[{"stem":"...","options":["...","...","...","..."],"answer":0,"why":"..."}]}''';

  static String userPrompt(ListeningEpisode ep) => '''
标题：${ep.title}
节目简介：${ep.summary.trim()}
''';

  // ── 解析（容错） ────────────────────────────────────────────────────

  /// 模型返回 → 题目列表。解析不出返回空列表（界面据此说"出不了题"）。
  static List<ListeningQuestion> parse(String raw) {
    final Object? decoded = _decode(raw);
    if (decoded == null) return const <ListeningQuestion>[];
    final Object? list = decoded is Map
        ? (decoded['questions'] ?? decoded['题目'] ?? decoded['items'])
        : decoded;
    if (list is! List) return const <ListeningQuestion>[];
    final List<ListeningQuestion> out = <ListeningQuestion>[];
    for (final Object? e in list) {
      if (e is! Map) continue;
      final Object? optRaw =
          e['options'] ?? e['choices'] ?? e['选项'] ?? e['answers'];
      if (optRaw is! List) continue;
      final List<String> options = <String>[
        for (final Object? o in optRaw)
          if (o != null && o.toString().trim().isNotEmpty) o.toString().trim(),
      ];
      if (options.length < 2) continue;
      final String stem =
          (e['stem'] ?? e['question'] ?? e['题干'] ?? '').toString().trim();
      if (stem.isEmpty) continue;
      out.add(ListeningQuestion(
        stem: stem,
        options: options,
        answerIndex: _answerIndexOf(
          e['answer'] ?? e['answer_index'] ?? e['correct'] ?? e['答案'],
          options.length,
        ),
        why: (e['why'] ?? e['explanation'] ?? e['解析'] ?? '').toString().trim(),
      ));
      if (out.length >= 5) break;
    }
    return out;
  }

  /// 答案可能是 0/1..、也可能是 "A"/"B"/"a"；**越界一律落 0**（不猜、不抛）：
  /// 模型给的下标对不上选项时，这一题本身不可信，落 0 至少不会把它当"答对"。
  static int _answerIndexOf(Object? raw, int optionCount) {
    if (raw is num) {
      final int i = raw.toInt();
      return (i >= 0 && i < optionCount) ? i : 0;
    }
    final String s = (raw ?? '').toString().trim();
    if (s.isEmpty) return 0;
    final int? asInt = int.tryParse(s);
    if (asInt != null) {
      return (asInt >= 0 && asInt < optionCount) ? asInt : 0;
    }
    final String letter = s.substring(0, 1).toUpperCase();
    final int code = letter.codeUnitAt(0) - 65; // A→0
    if (code >= 0 && code < optionCount) return code;
    return 0;
  }

  static Object? _decode(String raw) {
    String s = raw.trim();
    if (s.isEmpty) return null;
    // 去 ```json 围栏
    s = s.replaceAll(RegExp(r'^```[a-zA-Z]*'), '').replaceAll('```', '').trim();
    // 抠第一个 { 或 [ 到最后一个 } 或 ]
    final int objStart = s.indexOf('{');
    final int arrStart = s.indexOf('[');
    int start = -1;
    if (objStart >= 0 && (arrStart < 0 || objStart < arrStart)) {
      start = objStart;
    } else if (arrStart >= 0) {
      start = arrStart;
    }
    if (start < 0) return null;
    final int end = s.lastIndexOf(s[start] == '{' ? '}' : ']');
    if (end <= start) return null;
    try {
      return jsonDecode(s.substring(start, end + 1));
    } catch (_) {
      return null;
    }
  }

  // ── 生成（唯一联网入口） ────────────────────────────────────────────

  /// 出一套题；返回 null 表示"没配 API 或生成失败"，界面据此给重试/说明。
  static Future<ListeningQuiz?> generate(
    ListeningEpisode ep, {
    DeepseekApiService? api,
  }) async {
    final (String system, String user) = (systemPrompt, userPrompt(ep));
    String? raw;
    try {
      raw = await (api ?? DeepseekApiService()).completeJson(
        system: system,
        user: user,
        maxTokens: 1200,
        temperature: 0.3,
        thinkingLevel: 'off',
        receiveTimeout: const Duration(seconds: 60),
      );
    } catch (e) {
      debugPrint('ReadFlow 听力出题失败(已降级): $e');
      return null;
    }
    if (raw == null || raw.trim().isEmpty) return null;
    final List<ListeningQuestion> qs = parse(raw);
    if (qs.isEmpty) return null;
    final ListeningQuiz quiz = ListeningQuiz(
      episodeId: ep.id,
      questions: qs,
      createdAt: DateTime.now(),
    );
    await saveCache(quiz);
    return quiz;
  }

  // ── 缓存（Hive settings box） ───────────────────────────────────────

  static Map<String, Object?> _allCached() {
    final Object? raw = _box?.get(keyQuizzes);
    if (raw is! Map) return <String, Object?>{};
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<Object?, Object?> e in raw.entries) {
      if (e.key is String && e.value is Map) {
        out[e.key.toString()] = e.value;
      }
    }
    return out;
  }

  static ListeningQuiz? cached(String episodeId) {
    final Object? raw = _allCached()[episodeId];
    if (raw is! Map) return null;
    return ListeningQuiz.fromMap(raw.cast<Object?, Object?>());
  }

  static Future<void> saveCache(ListeningQuiz quiz) async {
    final Box<dynamic>? box = _box;
    if (box == null) return;
    final Map<String, Object?> all = _allCached();
    all[quiz.episodeId] = quiz.toMap();
    if (all.length > maxCachedQuizzes) {
      // 丢最早的一批（按 createdAt）
      final List<String> ids = all.keys.toList()
        ..sort((String a, String b) {
          final String ta =
              ((all[a] as Map?)?['createdAt'] ?? '').toString();
          final String tb =
              ((all[b] as Map?)?['createdAt'] ?? '').toString();
          return ta.compareTo(tb);
        });
      for (final String id in ids.take(all.length - maxCachedQuizzes)) {
        all.remove(id);
      }
    }
    await box.put(keyQuizzes, all);
  }

  // ── 判分 + 错题回流 ─────────────────────────────────────────────────

  /// [answers] 长度不足/为 null 的题按"没答对"处理（不惩罚用户，只是不算分）
  static ListeningGrade grade(ListeningQuiz quiz, List<int?> answers) {
    final List<bool> per = <bool>[];
    for (int i = 0; i < quiz.questions.length; i++) {
      final int? picked = i < answers.length ? answers[i] : null;
      per.add(picked != null && picked == quiz.questions[i].answerIndex);
    }
    return ListeningGrade(total: quiz.questions.length, perQuestion: per);
  }

  /// 错题进错误档案（source = listening）。返回写入的考点条数。
  ///
  /// 为什么记"听力理解"而不是逐题：错误档案是用来回答"我哪类老是错"的，
  /// 逐题记录会把它变成流水账。
  static Future<int> pushErrors(ListeningGrade grade) async {
    if (grade.wrongIndexes.isEmpty) return 0;
    try {
      await DatabaseService.bumpErrorTag(
        source: 'listening',
        tag: '听力理解',
        evidence: '一集播客 ${grade.total} 题里错 ${grade.wrongIndexes.length} 题',
      );
      return 1;
    } catch (e) {
      debugPrint('ReadFlow 听力错题回流失败(已降级): $e');
      return 0;
    }
  }

  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }
}
