/// 听力单集 + 目录拉取(v2.33)。
///
/// 分工:
/// - **[FeedParser]** 负责把 XML 变成 `FeedItem`(已经有,RSS 2.0 / Atom / iTunes 都支持);
/// - **[ListeningCatalog]** 负责"听"特有的三件事:
///   1. **只要带音频的条目**(文字稿条目在听力频道里是噪音);
///   2. **去重**(同一个 guid / 同一个音频地址在不同源里重复出现);
///   3. **难度与时长的人话**(`level` 来自源注册表;时长先留空,等接上 itunes:duration)。
///
/// 纪律:解析全部是纯函数(可单测),网络只发生在 [fetch];失败抛
/// [ListeningFetchException](人话原因),不抛原始 DioException。
library;

import 'package:dio/dio.dart';

import '../feed_parser.dart';
import 'listening_source.dart';

/// 一集听力(列表页信息,不含字幕/题目)。
class ListeningEpisode {
  const ListeningEpisode({
    required this.id,
    required this.sourceId,
    required this.title,
    required this.audioUrl,
    this.link = '',
    this.summary = '',
    this.published,
    this.author,
    this.imageUrl,
  });

  /// 稳定 id(`guid` 优先,退化为音频地址 hash)——进度/收藏都靠它
  final String id;

  final String sourceId;
  final String title;

  /// 音频地址(enclosure / media:content),**原样使用**,不改写不代理
  final String audioUrl;

  /// 原页面链接(界面上"看原文/出处"用)
  final String link;

  final String summary;
  final String? published;
  final String? author;
  final String? imageUrl;

  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'sourceId': sourceId,
        'title': title,
        'audioUrl': audioUrl,
        'link': link,
        'summary': summary,
        'published': published,
        'imageUrl': imageUrl,
      };

  static ListeningEpisode? fromMap(Map<Object?, Object?> raw) {
    final String id = (raw['id'] ?? '').toString();
    final String url = (raw['audioUrl'] ?? '').toString();
    if (id.isEmpty || url.isEmpty) return null;
    return ListeningEpisode(
      id: id,
      sourceId: (raw['sourceId'] ?? '').toString(),
      title: (raw['title'] ?? '').toString(),
      audioUrl: url,
      link: (raw['link'] ?? '').toString(),
      summary: (raw['summary'] ?? '').toString(),
      published: raw['published']?.toString(),
      imageUrl: raw['imageUrl']?.toString(),
    );
  }
}

/// 拉取失败的人话原因(界面直接展示,不翻译 DioException)
class ListeningFetchException implements Exception {
  const ListeningFetchException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ListeningCatalog {
  ListeningCatalog._();

  static Dio? _dio;

  /// 测试注入替身(与 `MaterialSourceService.debugInjectDio` 同一手法)
  static void debugInjectDio(Dio? d) => _dio = d;

  static Dio _client() {
    final Dio? injected = _dio;
    if (injected != null) return injected;
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 20),
        headers: <String, String>{
          'User-Agent': 'ReadFlow/2.33 (personal study; contact: local)',
          'Accept': 'application/rss+xml, application/atom+xml, application/xml, text/xml, */*',
        },
        responseType: ResponseType.plain,
      ),
    );
    return _dio!;
  }

  /// XML → 单集列表(**纯函数**,不联网)。
  ///
  /// [limit] 上限按"最新在前"截断;同一个 `guid`/`audioUrl` 只留第一条。
  static List<ListeningEpisode> episodesFrom(
    String xml, {
    required String sourceId,
    int limit = 30,
  }) {
    final List<FeedItem> items = FeedParser.parse(xml);
    final List<ListeningEpisode> out = <ListeningEpisode>[];
    final Set<String> seen = <String>{};
    for (final FeedItem item in items) {
      final ListeningEpisode? ep = fromFeedItem(item, sourceId: sourceId);
      if (ep == null) continue;
      if (!seen.add(ep.id)) continue;
      out.add(ep);
      if (out.length >= limit) break;
    }
    return out;
  }

  /// 单条转换:没有音频地址就返回 null(文字稿条目不属于听力频道)。
  static ListeningEpisode? fromFeedItem(
    FeedItem item, {
    required String sourceId,
  }) {
    final String audio = (item.audioUrl ?? '').trim();
    if (audio.isEmpty) return null;
    final String id = (item.guid ?? '').trim().isNotEmpty
        ? item.guid!.trim()
        : 'audio_${audio.hashCode.toRadixString(16)}';
    final String title = item.title.trim().isEmpty ? '（无标题音频）' : item.title.trim();
    return ListeningEpisode(
      id: id,
      sourceId: sourceId,
      title: title,
      audioUrl: audio,
      link: item.link,
      summary: item.summary,
      published: item.published,
      author: item.author,
      imageUrl: item.imageUrl,
    );
  }

  /// 去重(收藏/多源合并列表用)
  static List<ListeningEpisode> dedupe(List<ListeningEpisode> items) {
    final Set<String> seen = <String>{};
    final List<ListeningEpisode> out = <ListeningEpisode>[];
    for (final ListeningEpisode e in items) {
      if (seen.add(e.id)) out.add(e);
    }
    return out;
  }

  /// 拉一集的列表(唯一联网入口)。
  static Future<List<ListeningEpisode>> fetch(
    ListeningSource source, {
    int limit = 30,
  }) async {
    final Response<dynamic> resp;
    try {
      resp = await _client().get<dynamic>(source.feedUrl);
    } on DioException catch (e) {
      throw ListeningFetchException(_networkMessage(e), statusCode: e.response?.statusCode);
    } catch (_) {
      throw const ListeningFetchException('这个订阅源打不开,换个源试试');
    }
    final int code = resp.statusCode ?? 0;
    if (code < 200 || code >= 300) {
      throw ListeningFetchException(
        code == 404 ? '这个订阅源地址不存在(404)' : '订阅源返回 HTTP $code',
        statusCode: code,
      );
    }
    final String xml = resp.data is String
        ? resp.data as String
        : resp.data?.toString() ?? '';
    if (xml.trim().isEmpty) {
      throw const ListeningFetchException('订阅源返回了空内容,稍后再试');
    }
    final List<ListeningEpisode> eps =
        episodesFrom(xml, sourceId: source.id, limit: limit);
    if (eps.isEmpty) {
      throw const ListeningFetchException('这个源里没有带音频的条目,换个源试试');
    }
    return eps;
  }

  /// 网络失败 → 人话(区分"连不上"和"这个地址不对")
  static String _networkMessage(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.transformTimeout:
        return '连接超时:当前网络可能打不开这个源(可在设置里换一个源)';
      case DioExceptionType.badCertificate:
        return '证书校验失败,这个源不安全,已停止';
      case DioExceptionType.connectionError:
        return '连不上这个源:检查网络,或换一个源';
      case DioExceptionType.badResponse:
        return '订阅源返回异常状态(HTTP ${e.response?.statusCode ?? '?'})';
      case DioExceptionType.cancel:
        return '已取消';
      case DioExceptionType.unknown:
        return '这个订阅源打不开(网络错误),换个源试试';
    }
  }

  /// 难度档的人话
  ///
  /// 只给 2 个字：列表行的右侧要放难度 + "可能打不开"图标，字一多就把标题挤掉
  /// （用户投诉过"挤"）。i+n 的口径放在源的详情弹层里说，不占行内空间。
  static String levelLabel(int level) {
    if (level <= 1) return '入门';
    if (level == 2) return '较易';
    if (level == 3) return '适中';
    if (level == 4) return '偏难';
    return '挑战';
  }

  /// 难度档的完整口径（详情弹层用）：i+n = 比你当前水平高 n 档
  static String levelDetail(int level) {
    if (level <= 1) return '入门 (i+0)：句子短、语速慢';
    if (level == 2) return '较易 (i+0~1)：日常话题，少量生词';
    if (level == 3) return '适中 (i+1)：正常语速，需要抓大意';
    if (level == 4) return '偏难 (i+1~2)：信息密度高或语速快';
    return '挑战 (i+2+)：专业话题或强口音';
  }
}
