/// 源可达性探测 + 24 小时记忆(v2.38)。
///
/// 用户原话:「部分板块一直打不开」「打不开就要优先提高能打开的」。
/// 预置源里有几个是长期打不开的(BBC / VOA / TED 的部分 CDN 在国内网络下超时)。
///
/// 这里只做三件事，**不删任何源**（用户网络会变）：
/// 1. [probeAll]：进频道页时对每个源发一次**轻量探测**（1 字节 Range GET，
///    读完首块就断，不下载整份 feed），并发、各 6s 超时；
/// 2. 结果按源 id 记到 Hive `listening_source_reachable`，**24 小时内**复用；
/// 3. [split]（纯函数）：能打开的排前面，打不开的交给界面折叠成一节。
///
/// 纪律：探测**不能阻塞首屏** —— 界面先按注册表里的静态结论渲染，
/// 探测结果回来了再重排（见 `listening_home_body`）。
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;import 'package:hive_flutter/hive_flutter.dart';

import '../../config/constants.dart';
import 'listening_source.dart';

class ListeningReachability {
  ListeningReachability._();

  static const String hiveKey = 'listening_source_reachable';

  /// 结论有效期：网络会变（换 Wi-Fi / 挂代理），过一天重新探
  static const Duration ttl = Duration(hours: 24);

  /// 单个源的探测上限：用户等不起，6s 还没响应就当打不开
  static const Duration probeTimeout = Duration(seconds: 6);

  /// 只读 1 字节：够证明"连得上、能回数据"，又不把整份 feed 拖下来
  static const String rangeHeader = 'bytes=0-0';

  /// 测试注入：不联网也能跑排序/折叠
  @visibleForTesting
  static Future<bool> Function(String feedUrl)? debugProbe;

  /// 测试注入：置 true 后不写盘(假时钟里的真实写盘会留尾)
  @visibleForTesting
  static bool debugDisableWrites = false;

  static Dio? _dio;

  /// 测试注入替身(与 `ListeningCatalog.debugInjectDio` 同一手法)
  static void debugInjectDio(Dio? dio) => _dio = dio;

  static Dio _client() {
    final Dio? injected = _dio;
    if (injected != null) return injected;
    _dio = Dio(
      BaseOptions(
        connectTimeout: probeTimeout,
        receiveTimeout: probeTimeout,
        sendTimeout: probeTimeout,
        followRedirects: true,
        maxRedirects: 5,
        // 403/404 也想知道状态码，不抛异常
        validateStatus: (_) => true,
        headers: <String, String>{
          'User-Agent': 'ReadFlow/2.38 (personal study; contact: local)',
          'Range': rangeHeader,
          'Accept': 'application/rss+xml, application/atom+xml, '
              'application/xml, text/xml, */*',
        },
      ),
    );
    return _dio!;
  }

  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      // Hive 还没打开(冷启动早期/测试没初始化)：当"没有记录"，不崩
      return null;
    }
  }

  // ── 记忆 ──────────────────────────────────────────────────────────

  /// 有效(未过期)的探测结论：`sourceId → 能不能打开`
  static Map<String, bool> cached({DateTime? now}) {
    final Object? raw = _box?.get(hiveKey);
    if (raw is! Map) return <String, bool>{};
    final DateTime at = now ?? DateTime.now();
    final Map<String, bool> out = <String, bool>{};
    for (final MapEntry<Object?, Object?> e in raw.entries) {
      if (e.key is! String || e.value is! Map) continue;
      final Map<Object?, Object?> v = e.value as Map<Object?, Object?>;
      final Object? ok = v['ok'];
      final Object? ms = v['at'];
      if (ok is! bool || ms is! int) continue;
      final DateTime savedAt = DateTime.fromMillisecondsSinceEpoch(ms);
      if (at.difference(savedAt) > ttl) continue; // 过期：重新探
      out[e.key.toString()] = ok;
    }
    return out;
  }

  /// 单个源的结论(null = 不知道/已过期)
  static bool? of(String sourceId) => cached()[sourceId];

  /// 记下结论(界面刷新时 force 探测也会走这里)
  static Future<void> rememberAll(Map<String, bool> results) async {
    if (debugDisableWrites || results.isEmpty) return;
    final Box<dynamic>? box = _box;
    if (box == null) return;
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final Map<String, Object?> raw = <String, Object?>{};
    final Object? old = box.get(hiveKey);
    if (old is Map) {
      for (final MapEntry<Object?, Object?> e in old.entries) {
        if (e.key is String) raw[e.key.toString()] = e.value;
      }
    }
    for (final MapEntry<String, bool> e in results.entries) {
      raw[e.key] = <String, Object?>{'ok': e.value, 'at': nowMs};
    }
    await box.put(hiveKey, raw);
  }

  static Future<void> clear() async {
    final Box<dynamic>? box = _box;
    if (box == null) return;
    await box.delete(hiveKey);
  }

  // ── 探测 ──────────────────────────────────────────────────────────

  /// 并发探测一批源，返回 `sourceId → 能不能打开`。
  ///
  /// [force] = true 时忽略 24h 缓存重新探（用户点「刷新」）。
  /// 写盘是 fire-and-forget：**不能**让界面为了记一笔而多等一次磁盘。
  static Future<Map<String, bool>> probeAll(
    List<ListeningSource> sources, {
    bool force = false,
  }) async {
    if (sources.isEmpty) return <String, bool>{};
    final Map<String, bool> known = force ? <String, bool>{} : cached();
    final Map<String, bool> out = <String, bool>{};
    final List<Future<void>> jobs = <Future<void>>[];
    for (final ListeningSource source in sources) {
      final bool? hit = known[source.id];
      if (hit != null) {
        out[source.id] = hit;
        continue;
      }
      jobs.add(() async {
        final bool ok = await probeOne(source.feedUrl);
        out[source.id] = ok;
      }());
    }
    if (jobs.isNotEmpty) await Future.wait(jobs);
    final Map<String, bool> fresh = <String, bool>{
      for (final MapEntry<String, bool> e in out.entries)
        if (known[e.key] == null) e.key: e.value,
    };
    // 这里 await：写的是几十字节，且界面本来就在等探测结果；
    // 测试里 debugDisableWrites=true 时 rememberAll 立刻返回，不会碰真实磁盘。
    if (fresh.isNotEmpty) await rememberAll(fresh);
    return out;
  }

  /// 单个源：一次 1 字节 Range GET，读到首块就算能打开。
  ///
  /// 不用 HEAD：不少 CDN/网关对 HEAD 回 403/405，但 GET 明明是通的；
  /// 用 GET + Range 只多花几十字节，结论却准得多。
  static Future<bool> probeOne(String feedUrl) async {
    final String url = feedUrl.trim();
    if (url.isEmpty) return false;
    final Future<bool> Function(String feedUrl)? override = debugProbe;
    if (override != null) {
      try {
        return await override(url);
      } catch (_) {
        return false;
      }
    }
    try {
      final Response<ResponseBody> res = await _client().get<ResponseBody>(
        url,
        options: Options(responseType: ResponseType.stream),
      );
      final int code = res.statusCode ?? 0;
      if (code < 200 || code >= 400) return false;
      final ResponseBody? body = res.data;
      if (body == null) return false;
      await for (final List<int> chunk in body.stream) {
        if (chunk.isNotEmpty) return true;
        break; // 空块就断，别拖着读
      }
      return false;
    } on DioException catch (e) {
      debugPrint('ReadFlow 源探测失败($url): ${e.type}');
      return false;
    } catch (e) {
      debugPrint('ReadFlow 源探测异常($url): $e');
      return false;
    }
  }

  // ── 纯函数：排序 / 折叠 ────────────────────────────────────────────

  /// 把源分成「能打开」与「可能打不开」两组（能打开的排前面）。
  ///
  /// 判定顺序：**探测结论优先**（真实网络证据）→ 没有结论时回落到注册表里的
  /// 静态结论（`ListeningReach.verified/maybeBlocked`，开发环境实测得来）。
  /// 两条都不丢：打不开的只是折叠，点开照样能试 —— 用户网络可能已经变了。
  static ({List<ListeningSource> open, List<ListeningSource> blocked}) split({
    required List<ListeningSource> sources,
    required Map<String, bool> reach,
  }) {
    final List<ListeningSource> open = <ListeningSource>[];
    final List<ListeningSource> blocked = <ListeningSource>[];
    for (final ListeningSource source in sources) {
      final bool? probed = reach[source.id];
      final bool ok = probed ?? (source.reach == ListeningReach.verified);
      if (ok) {
        open.add(source);
      } else {
        blocked.add(source);
      }
    }
    return (open: open, blocked: blocked);
  }
}
