/// AI 文本生成(流式) · 听力频道 v2.38。
///
/// 用户原话:「听力内容简介要支持中文呈现再呈现英文，且支持流式输出听力原文全文」。
///
/// 播客没有字幕文件，所以这里只做两件**诚实**的事：
/// 1. [summaryCn]：让 AI 用中文写 3~5 句「这一集讲什么」，读者先判断值不值得听；
/// 2. [fullText]：让 AI 根据**公开简介**扩写一篇英语学习文本，边出边读。
///    **它不是逐字稿、也不是字幕** —— 提示词与界面文案都必须写明这一点
///    （BRIEF 明令：不许声称是逐字稿）。
///
/// 为什么流式：一次要吐几百词，非流式要用户干等十几秒且整块空白；
/// SSE 逐段追加能让人立刻开始读，返回上一页时能真的停（[ListeningAiJob.cancel]）。
///
/// 为什么不用 `DeepseekApiService` 现有方法：它只有一次性 `completeJson`
/// （没有流式）。这里复用同一套装配（槽位选择 / `buildChatBody` /
/// 思考参数降级重试 / SSE 解析器），不新开第二套 HTTP 规则。
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../api_endpoint.dart';
import '../base_api.dart';
import '../deepseek_api.dart';
import '../doubao_api.dart' show DoubaoApiService, SseChunk;
import 'listening_catalog.dart';
import 'listening_source.dart';

/// AI 文本生成失败(人话，界面直接展示)
class ListeningAiException implements Exception {
  const ListeningAiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一次可取消的 AI 文本任务。
class ListeningAiJob {
  const ListeningAiJob({required this.text, required this.cancel});

  /// 逐段产出(SSE delta 累积)；出错时流的 onError 给 [ListeningAiException]
  final Stream<String> text;

  /// 打断这次生成(HTTP 请求被取消，不会再产生新文字)
  final void Function() cancel;

  void cancelQuietly() {
    try {
      cancel();
    } catch (_) {
      // 取消失败(已经结束/已经取消)不影响界面
    }
  }
}

/// 听力频道的 AI 文本入口(静态门面：页面不需要持有实例)。
class ListeningAiText {
  ListeningAiText._();

  /// 测试注入：不联网也能验证「逐段追加 / 可取消 / 出错」的行为。
  ///
  /// 生产永远为 null(不写死任何"假文字")。
  @visibleForTesting
  static Stream<String> Function(String system, String user)? debugStream;

  /// 当前槽位是否配好了(没配就别在界面上假装能生成)
  static bool get configured => DeepseekApiService.activeConfig.isConfigured;

  /// 当前用哪个槽位/模型(界面如实标注，用户截图反馈过"以为在偷偷用别的模型")
  static String get engineLabel => DeepseekApiService.targetSummary;

  /// 中文导读:这一集讲什么(3~5 句中文)
  static ListeningAiJob summaryCn(ListeningEpisode episode) {
    final (String system, String user) = summaryPrompt(episode);
    return _job(system: system, user: user, maxTokens: 700);
  }

  /// 学习全文:AI 根据公开简介扩写的英语原文(**不是逐字稿**)
  static ListeningAiJob fullText(ListeningEpisode episode) {
    final (String system, String user) = fullTextPrompt(episode);
    return _job(system: system, user: user, maxTokens: 1800);
  }

  /// 两种文本的诚实说明(界面必须挂在文字旁边，不能只写在提示词里)
  static const String summaryDisclaimer =
      '中文导读由 AI 生成，帮你先知道这集讲什么；不是主播原话，也不是逐字稿。';
  static const String fullTextDisclaimer =
      'AI 根据节目公开简介扩写的英语学习文本：**不是逐字稿，也不是字幕**，'
      '人名/数字/结论可能与录音有出入，准确内容以音频为准。';

  // ═══════════════ 提示词（纯函数，可单测） ═══════════════

  /// 中文导读提示词 → (system, user)
  static (String, String) summaryPrompt(ListeningEpisode episode) {
    const String system = '你是播客听力频道的导读助手。读者是中国英语学习者，'
        '他想先知道这一集值不值得花时间听。\n'
        '用中文写 3~5 句，说清：这一集谈什么话题、想解决什么问题、大致怎么展开。\n'
        '纪律：\n'
        '1. 只根据下面给出的标题与节目简介来写，**不编造**人名、机构、精确数字或结论；\n'
        '2. 不逐字翻译标题/简介，也不要假装你听过录音；\n'
        '3. 不写主播口吻（不要"本期我们"），统一用"这一集"；\n'
        '4. 只输出正文，不加标题、序号、Markdown 或英文。';
    return (system, _factsOf(episode));
  }

  /// 学习全文提示词 → (system, user)
  static (String, String) fullTextPrompt(ListeningEpisode episode) {
    const String system = '你是英语听力学习材料作者。读者刚点开一集英文播客，但拿不到字幕，'
        '需要一段能边听边对照的英语文字。\n'
        '根据下面给出的标题与公开简介，写一篇**英语学习用的原文扩写**。\n'
        '纪律（必须遵守）：\n'
        '1. 这是 AI 扩写的学习文本，**不是逐字稿**：不假装引用主播原话，'
        '不编造嘉宾姓名、机构名或精确数字；\n'
        '2. 结构 3~5 段：先交代话题背景，再展开要点，最后一句给听众提示（听的时候注意什么）；\n'
        '3. 语言自然、口语化，适合中级学习者（B1~B2）；总长 250~400 词；\n'
        '4. 只用英文，不用 Markdown、不加小标题、不夹中文；段与段之间空一行。';
    return (system, _factsOf(episode));
  }

  /// 给模型的"已知事实"(只放源站公开信息，绝不补充臆测内容)
  static String _factsOf(ListeningEpisode episode) {
    final String label =
        ListeningSources.byId(episode.sourceId)?.label ?? episode.sourceId;
    final String summary = episode.summary.trim();
    return <String>[
      '节目：$label',
      '标题：${episode.title}',
      if ((episode.published ?? '').trim().isNotEmpty)
        '发布：${episode.published!.trim()}',
      if ((episode.author ?? '').trim().isNotEmpty)
        '作者/主播：${episode.author!.trim()}',
      '节目简介（源站原文，可能是英文）：',
      summary.isEmpty ? '（源站没给简介，只能依据标题）' : summary,
    ].join('\n');
  }

  // ═══════════════ 流式请求 ═══════════════

  static ListeningAiJob _job({
    required String system,
    required String user,
    required int maxTokens,
  }) {
    final Stream<String> Function(String system, String user)? override =
        debugStream;
    if (override != null) {
      return ListeningAiJob(text: override(system, user), cancel: () {});
    }
    final CancelToken token = CancelToken();
    return ListeningAiJob(
      text: _client.stream(
        system: system,
        user: user,
        maxTokens: maxTokens,
        cancelToken: token,
      ),
      cancel: () {
        if (!token.isCancelled) token.cancel('用户离开听力页面');
      },
    );
  }

  static final _DeepseekStreamClient _client = _DeepseekStreamClient();
}

/// 走 DeepSeek 槽位的流式补全(复用 BaseApiService 的槽位/降级规则)。
class _DeepseekStreamClient extends BaseApiService {
  @override
  ApiEndpointConfig get config => DeepseekApiService.activeConfig;

  Stream<String> stream({
    required String system,
    required String user,
    required int maxTokens,
    CancelToken? cancelToken,
  }) async* {
    final ApiEndpointConfig cfg = config;
    if (!cfg.isConfigured) {
      throw const ListeningAiException('先在「API 设置」里配好 DeepSeek 的 Key，'
          '才能生成中文导读和学习全文');
    }
    final String path =
        cfg.isDeepSeekOfficial ? '/v1/chat/completions' : '/chat/completions';
    final Map<String, dynamic> body = BaseApiService.buildChatBody(
      cfg: cfg,
      stream: true,
      temperature: 0.4,
      maxTokens: maxTokens,
      messages: <Map<String, dynamic>>[
        <String, dynamic>{'role': 'system', 'content': system},
        <String, dynamic>{'role': 'user', 'content': user},
      ],
    );
    Response<dynamic> response;
    try {
      response = await postWithReasoningFallback(
        path,
        body,
        cfg: cfg,
        responseType: ResponseType.stream,
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      throw ListeningAiException(BaseApiService.friendlyError(e));
    }
    final Object? data = response.data;
    if (data is! ResponseBody) {
      throw const ListeningAiException('端点没返回流式内容，换成支持流式的模型再试');
    }
    try {
      await for (final SseChunk chunk
          in DoubaoApiService.parseSseStream(data.stream)) {
        if (chunk.isReasoning) continue; // 思考过程不进正文
        if (chunk.text.isEmpty) continue;
        yield chunk.text;
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return; // 用户取消：安静结束
      throw ListeningAiException(BaseApiService.friendlyError(e));
    } catch (e) {
      if (e is ListeningAiException) rethrow;
      throw ListeningAiException('生成中断了：${'$e'.replaceFirst('Exception: ', '')}');
    }
  }
}
