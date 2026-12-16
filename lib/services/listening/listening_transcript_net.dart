/// 听力录音稿：默认网络实现（直连抓页 / 官方 fetch / 官方搜索，v2.40）。
///
/// 从 `listening_transcript.dart` 拆出（service 只留编排与缓存，保持单文件
/// <20KB）；调用方仍只 import `listening_transcript.dart`（已 re-export）。
///
/// 实测口径（2026-12-16 本机）：
/// - 单集页直连 200（浏览器 UA + 标准导航头）；
/// - `npr.org/transcripts/<id>` 用 App 的 Dio/HttpClient 直连仍 403（Akamai；
///   curl 特定头组合能 200，但 App 不伪造/绕过）→ 必须由官方 fetch 回退；
/// - 无文稿集用官方 search 按标题找原集文稿页（仅 npr.org；需 DeepSeek Key）。
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../deepseek_search.dart';
import '../material_cover_backfill.dart' show kCoverFetchUserAgent;
import 'listening_transcript_models.dart';

Dio? _dio;

/// 测试注入直连替身（不联网）。
@visibleForTesting
void debugInjectTranscriptDio(Dio? dio) => _dio = dio;

void resetTranscriptNetForTest() => _dio = null;

Dio _client() {
  final Dio? injected = _dio;
  if (injected != null) return injected;
  _dio = Dio(
    BaseOptions(
      connectTimeout: kListeningTranscriptFetchTimeout,
      receiveTimeout: kListeningTranscriptFetchTimeout,
      followRedirects: true,
      maxRedirects: 5,
    ),
  );
  return _dio!;
}

/// 默认直连抓页：浏览器 UA + 标准浏览器导航头（Accept / Accept-Language /
/// Connection / Upgrade-Insecure-Requests / Sec-Fetch-*）、跟随重定向、
/// 12s 超时；只认 2xx 非空正文，失败返回 null（不抛）。
///
/// 2026-12-16 实测：单集页直连 200；NPR transcript 页仍 403（见顶部注释）。
Future<String?> defaultDirectFetch(String url) async {
  try {
    final Response<String> resp = await _client().get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        followRedirects: true,
        maxRedirects: 5,
        headers: <String, String>{
          'User-Agent': kCoverFetchUserAgent,
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'en,zh-CN;q=0.8',
          'Connection': 'keep-alive',
          'Upgrade-Insecure-Requests': '1',
          'Sec-Fetch-Dest': 'document',
          'Sec-Fetch-Mode': 'navigate',
          'Sec-Fetch-Site': 'none',
          'Sec-Fetch-User': '?1',
        },
        sendTimeout: kListeningTranscriptFetchTimeout,
        receiveTimeout: kListeningTranscriptFetchTimeout,
        validateStatus: (int? s) => s != null && s >= 200 && s < 300,
      ),
    );
    final String? data = resp.data;
    if (data == null || data.trim().isEmpty) return null;
    return data;
  } catch (e) {
    debugPrint('ReadFlow 直连抓文稿失败($url): ${_short(e)}');
    return null;
  }
}

/// 默认官方 fetch 回退：DeepSeek `/v1/tools/fetch`（服务端抓页，返回 Markdown）。
///
/// 只有配了 DeepSeek 官方 Key 才可用；未配置/失败/没正文 → null（不计费口径
/// 由 `DeepSeekSearchClient` 处理）；**绝不抛**。
Future<String?> defaultOfficialFetch(String url) async {
  try {
    final DeepSeekSearchClient client = DeepSeekSearchClient();
    if (!client.available) return null;
    final DeepSeekFetchResult? r = await client.fetch(url);
    if (r == null || r.content.trim().isEmpty) return null;
    return r.content;
  } catch (e) {
    debugPrint('ReadFlow 官方 fetch 抓文稿失败($url): ${_short(e)}');
    return null;
  }
}

/// 默认官方搜索找文稿：DeepSeek `/v1/tools/search`（按标题搜原集文稿页）。
///
/// 没配 Key / 调用失败 → null（**不抛**；调用方按无文稿如实处理）。
Future<List<String>?> defaultTranscriptSearch(String query) async {
  try {
    final DeepSeekSearchClient client = DeepSeekSearchClient();
    if (!client.available) return null;
    final List<DeepSeekSearchResult> hits =
        await client.search(query, count: 6);
    if (client.lastError != null) return null;
    return <String>[for (final DeepSeekSearchResult h in hits) h.url];
  } catch (e) {
    debugPrint('ReadFlow 官方搜索文稿页失败: ${_short(e)}');
    return null;
  }
}

String _short(Object? error) {
  final String flat = '$error'.replaceAll(RegExp(r'\s+'), ' ').trim();
  return flat.length > 120 ? '${flat.substring(0, 120)}…' : flat;
}
