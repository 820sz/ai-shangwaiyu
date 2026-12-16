/// 「按方向找」的**默认源抓取**（v2.40）：feed/Atom GET + arXiv API + Gutenberg 检索。
///
/// 单独拆文件：material_direction_pool.dart 管聚合/选池，这里只管网络与解析
/// （守住新文件 ≤20KB）；测试一律注入假 fetcher，不连真网。
library;

import 'package:dio/dio.dart';

import 'feed_parser.dart';
import 'material_direction_catalog.dart';
import 'original_search.dart';

// ═══════════════════════════════════════════════════════════════════════
// 抓取：默认 Dio（浏览器 UA、单源 7s/arXiv 12s）；测试注入 fetcher
// ═══════════════════════════════════════════════════════════════════════

const String kDirectionFeedUserAgent =
    'Mozilla/5.0 (Linux; Android 13; ReadFlow) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36';

Dio? _directionDio;

Dio get directionFeedDio => _directionDio ??= Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 7),
        receiveTimeout: const Duration(seconds: 7),
        responseType: ResponseType.plain,
        followRedirects: true,
        maxRedirects: 5,
        headers: const <String, Object?>{
          'User-Agent': kDirectionFeedUserAgent,
          'Accept': 'application/rss+xml, application/atom+xml, application/xml;'
              'q=0.9, text/xml;q=0.8, text/html;q=0.7, */*;q=0.6',
          'Accept-Language': 'en-US,en;q=0.9,zh-CN;q=0.5',
        },
      ),
    );

/// 默认抓取实现：feed = Dio GET + [FeedParser.parse]；arxiv = arXiv API；
/// gutenberg = [OriginalSearch.searchGutenberg]（站内检索，复用已验证解析）。
Future<List<FeedItem>> fetchDirectionFeed(
  DirectionSource source, {
  Dio? dio,
}) async {
  final Dio client = dio ?? directionFeedDio;
  if (source.fetcher == 'gutenberg') {
    final hits = await OriginalSearch.searchGutenberg(
      source.query,
      client,
      allowPopular: source.popular,
    );
    return <FeedItem>[
      for (final h in hits)
        FeedItem(
          title: h.title,
          link: h.url,
          summary: h.note,
          imageUrl: h.imageUrl,
        ),
    ];
  }
  if (source.fetcher == 'arxiv') {
    final resp = await client.get<String>(
      source.feedUrl,
      queryParameters: <String, Object?>{
        'search_query': source.query,
        'sortBy': 'submittedDate',
        'sortOrder': 'descending',
        'max_results': '$kDirectionRawPerSource',
      },
      options: Options(
        responseType: ResponseType.plain,
        receiveTimeout: Duration(seconds: source.timeoutSeconds),
        sendTimeout: Duration(seconds: source.timeoutSeconds),
      ),
    );
    // arXiv API 的 Atom 条目 → 统一 FeedItem（title/link/发布时间/摘要/图）
    final hits = OriginalSearch.parseArxivFeed(resp.data ?? '');
    return <FeedItem>[
      for (final h in hits)
        FeedItem(
          title: h.title,
          link: h.url,
          summary: h.note,
          published: h.date?.toIso8601String(),
          imageUrl: h.imageUrl,
        ),
    ];
  }
  final resp = await client.get<String>(
    source.feedUrl,
    options: Options(
      responseType: ResponseType.plain,
      receiveTimeout: Duration(seconds: source.timeoutSeconds),
      sendTimeout: Duration(seconds: source.timeoutSeconds),
    ),
  );
  return FeedParser.parse(resp.data ?? '');
}
