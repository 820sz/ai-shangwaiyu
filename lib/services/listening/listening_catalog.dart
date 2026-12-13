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

import 'dart:convert';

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

/// 一次拉取的结果(v2.35):除了单集,还告诉界面"是不是被字节上限截断"。
///
/// 为什么要暴露 [truncated]:大源(NPR 510338 = 3.48MB / 1208 条)在弱网下
/// 不可能整体下完;截断后只要前缀还能解析出足够单集就是**正常结果**,
/// 不该报错,但界面可以据此提示"只读了最近的部分"。
class ListeningFeedResult {
  const ListeningFeedResult({
    required this.episodes,
    required this.truncated,
    required this.bytes,
    required this.xml,
  });

  final List<ListeningEpisode> episodes;

  /// 是否因为 [ListeningCatalog.defaultMaxFeedBytes] 截断
  final bool truncated;

  /// 实际下载字节数
  final int bytes;

  /// 实际参与解析的 XML(截断后的前缀)
  final String xml;
}

/// 一次「打开/刷新某个源」要给界面的东西(v2.38)。
///
/// 为什么要带上 [note]：用户点刷新却还是那批材料时，必须**如实说明**
/// "这一源暂时没有新的一集"，而不是假装刷新成功（BRIEF 第 2 条）。
class ListeningFeedPage {
  const ListeningFeedPage({
    required this.episodes,
    this.note,
    this.fresh = false,
  });

  /// 这次要显示的集
  final List<ListeningEpisode> episodes;

  /// 给用户看的一句话(刷新换不到新的一集 / 刷新失败保留了旧列表)
  final String? note;

  /// 这次是不是**真的**换出了一批没看过的集
  final bool fresh;
}

class ListeningCatalog {
  ListeningCatalog._();
  /// 默认字节上限 1.5MB(v2.35):NPR 510338 实测 3.48MB / 1208 条,
  /// 弱网整包下载必超时;1.5MB 足够拿到最近几十集(limit 默认 30)。
  static const int defaultMaxFeedBytes = 1500 * 1024;

  static Dio? _dio;

  /// 测试注入替身(与 `MaterialSourceService.debugInjectDio` 同一手法)
  static void debugInjectDio(Dio? d) => _dio = d;

  static Dio _client() {
    final Dio? injected = _dio;
    if (injected != null) return injected;
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        // v2.35:receiveTimeout 20s → 60s。3.48MB 的源在 ~117KB/s 下要 30s+,
        // 20s 必然被掐断,表现就是"列表都出不来"。
        receiveTimeout: const Duration(seconds: 60),
        headers: <String, String>{
          'User-Agent': 'ReadFlow/2.35 (personal study; contact: local)',
          'Accept': 'application/rss+xml, application/atom+xml, application/xml, text/xml, */*',
        },
        responseType: ResponseType.plain,
      ),
    );
    return _dio!;
  }

  /// **纯函数**:按字节上限截断 XML,只保留最后一个完整 `</item>`。
  ///
  /// 为什么按字节而不是按字符:上限是网络/内存口径(字节),而中文标题是多字节,
  /// 按字符数截会低估流量。截断点可能落在标签中间,所以最后统一回退到
  /// 最后一个完整 `</item>` 之后 —— 半截 item 解析出来是脏数据。
  ///
  /// 一个完整条目都没有时返回空串(调用方按"内容太大读不出"处理,不硬解析)。
  static String truncateFeedXml(
    String xml, {
    int maxBytes = defaultMaxFeedBytes,
  }) {
    if (xml.isEmpty) return xml;
    if (maxBytes <= 0) return '';
    final List<int> raw = utf8.encode(xml);
    if (raw.length <= maxBytes) return xml;
    final String head = utf8.decode(
      raw.sublist(0, maxBytes),
      allowMalformed: true,
    );
    return completeItemsOnly(head);
  }

  /// **纯函数**:丢掉尾部不完整的条目(保留最后一个完整 `</item>`)。
  ///
  /// 流式下载已按字节截好时用它;也用于兜底(log 里偶尔会出现半个 item)。
  static String completeItemsOnly(String xml) {
    if (xml.isEmpty) return '';
    final String lower = xml.toLowerCase();
    final int end = lower.lastIndexOf('</item>');
    if (end < 0) return '';
    return xml.substring(0, end + '</item>'.length);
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

  /// **纯函数**(v2.38)：刷新时「换一批」—— 只留本次会话还没展示过的集。
  ///
  /// 为什么需要它：RSS 每次返回的还是同一批条目，旧实现"刷新"只是把同一批
  /// 重新排一遍，用户看到的就是"刷新没用"。有了 [shownIds]（本会话已展示过的
  /// 集）才能真的换一批；换不到时由调用方如实说明，而不是假装成功。
  static List<ListeningEpisode> unseen(
    List<ListeningEpisode> all,
    Set<String> shownIds,
  ) =>
      <ListeningEpisode>[
        for (final ListeningEpisode e in all)
          if (!shownIds.contains(e.id)) e,
      ];

  /// 拉一集的列表(唯一联网入口)。
  ///
  /// v2.35:改成**流式下载 + 字节上限**,不再整包读。大源在弱网下的真实行为:
  /// 下到上限就停 → 截到最后一个完整 `</item>` → 前缀能解析就正常返回。
  /// [forceRefresh] = 让服务器别用缓存(用户点「刷新」时传 true)。
  static Future<ListeningFeedResult> fetchResult(
    ListeningSource source, {
    int limit = 30,
    int maxBytes = defaultMaxFeedBytes,
    bool forceRefresh = false,
  }) async {
    final int cap = maxBytes <= 0 ? defaultMaxFeedBytes : maxBytes;
    String xml = '';
    int bytes = 0;
    bool truncated = false;
    try {
      final Response<ResponseBody> resp = await _client().get<ResponseBody>(
        source.feedUrl,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(seconds: 60),
          followRedirects: true,
          maxRedirects: 5,
          headers: forceRefresh
              ? <String, String>{
                  'Cache-Control': 'no-cache',
                  'Pragma': 'no-cache',
                }
              : null,
        ),
      );
      final int code = resp.statusCode ?? 0;
      if (code < 200 || code >= 300) {
        throw ListeningFetchException(
          code == 404 ? '这个订阅源地址不存在(404)' : '订阅源返回 HTTP $code',
          statusCode: code,
        );
      }
      final ResponseBody? body = resp.data;
      if (body == null) {
        throw const ListeningFetchException('订阅源返回了空内容,稍后再试');
      }
      final List<int> buf = <int>[];
      await for (final List<int> chunk in body.stream) {
        bytes += chunk.length;
        final int remain = cap - buf.length;
        if (remain <= 0) {
          truncated = true;
          break;
        }
        if (chunk.length <= remain) {
          buf.addAll(chunk);
        } else {
          buf.addAll(chunk.sublist(0, remain));
          truncated = true;
          break;
        }
      }
      xml = utf8.decode(buf, allowMalformed: true);
    } on ListeningFetchException {
      rethrow;
    } on DioException catch (e) {
      throw ListeningFetchException(
        _networkMessage(e),
        statusCode: e.response?.statusCode,
      );
    } catch (_) {
      throw const ListeningFetchException('这个订阅源打不开,换个源试试');
    }
    if (xml.trim().isEmpty) {
      throw const ListeningFetchException('订阅源返回了空内容,稍后再试');
    }
    // 超上限:回退到最后一个完整 </item>;一个完整条目都没有就如实报错,
    // 不把半个 item 塞给解析器。
    String usable = xml;
    if (truncated) {
      usable = truncateFeedXml(xml, maxBytes: cap);
      if (usable.trim().isEmpty) {
        throw const ListeningFetchException(
          '这个订阅源内容太大,没读到完整条目:稍后再试,或换一个源',
        );
      }
    }
    final List<ListeningEpisode> eps =
        episodesFrom(usable, sourceId: source.id, limit: limit);
    if (eps.isEmpty) {
      throw ListeningFetchException(
        truncated
            ? '这个订阅源内容太大,没读到带音频的条目:换一个源试试'
            : '这个源里没有带音频的条目,换个源试试',
      );
    }
    return ListeningFeedResult(
      episodes: eps,
      truncated: truncated,
      bytes: bytes,
      xml: usable,
    );
  }

  /// 只要单集的便捷入口(列表页用)
  static Future<List<ListeningEpisode>> fetch(
    ListeningSource source, {
    int limit = 30,
    int maxBytes = defaultMaxFeedBytes,
    bool forceRefresh = false,
  }) async {
    final ListeningFeedResult r = await fetchResult(
      source,
      limit: limit,
      maxBytes: maxBytes,
      forceRefresh: forceRefresh,
    );
    return r.episodes;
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
