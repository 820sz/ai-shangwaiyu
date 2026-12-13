/// 音频地址可用性探针(v2.35 B1)。
///
/// 用户反馈:"大部分音频都没法听" —— 失败时界面只有一句 raw exception,
/// 用户不知道该换源、等一等,还是去浏览器打开。这里把"一次 Range 探测"翻译成
/// **可行动的人话**,并把反复打不开的域名记下来,让列表先标"可能打不开"。
///
/// 分工:
/// - [ListeningProbe.probe]:真的发一次 `Range: bytes=0-1023`(跟跳转,最多 6 跳),
///   只读到首块就断开 —— 不下载整段音频;
/// - [ListeningProbe.classify]:**纯函数**,把 statusCode / contentType / 网络失败
///   分类成人话;单测直接测它;
/// - [ListeningBadDomains]:失败域名的 Hive 小账本(`listening_bad_domains`,上限 20)。
///
/// 纪律:只探测用户主动点播的公开音频地址;不代理、不下载、不缓存音频内容。
library;

import 'package:dio/dio.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../config/constants.dart';

/// 探测失败的分类(界面按它给建议,测试按它断言)
enum ListeningProbeFailure {
  /// 正常:拿到了音频数据的开头
  none,

  /// 连不上(DNS / 连接被拒绝 / 网络不可达)
  unreachable,

  /// 连得上但迟迟没响应
  timeout,

  /// 401/403:需要登录 / 防盗链
  forbidden,

  /// 404/410:这一集已经下架
  notFound,

  /// 200 但返回的是网页 / JSON,不是音频
  notAudio,

  /// 其它 4xx/5xx
  httpError,
}

/// 一次探测的结果(纯数据,可直接断言)
class ListeningProbeResult {
  const ListeningProbeResult({
    required this.failure,
    this.statusCode,
    this.contentType = '',
    this.bytes = 0,
    this.ms = 0,
    this.reason = '',
    this.finalUrl,
  });

  final ListeningProbeFailure failure;
  final int? statusCode;
  final String contentType;

  /// 实际读到的字节数(探测只读首块,通常 ≤ 1024)
  final int bytes;

  /// 探测耗时(毫秒)
  final int ms;

  /// 给用户看的人话
  final String reason;

  /// **跳转链走完后的真实地址**(v2.36)。
  ///
  /// 为什么需要它:播客的 enclosure 常是 `tracking.xxx → 广告中转 → CDN`
  /// 这种 4 跳地址。我们能在这里跟着跳完并拿到最终 URL,
  /// 就把它直接交给播放器,省得播放器自己再去啃跳转链（在手机上那一步最容易挂)。
  final String? finalUrl;

  bool get ok => failure == ListeningProbeFailure.none;

  /// 这个失败该不该记账到域名:单集下架(404)不算域名问题,不记。
  bool get shouldRememberHost =>
      failure != ListeningProbeFailure.none &&
      failure != ListeningProbeFailure.notFound;

  Map<String, Object?> toMap() => <String, Object?>{
        'failure': failure.name,
        'statusCode': statusCode,
        'contentType': contentType,
        'bytes': bytes,
        'ms': ms,
        'reason': reason,
        if (finalUrl != null) 'finalUrl': finalUrl,
      };
}

/// 网络层的最小替身:测试注入它,不必真的联网。
class ProbeHttpResponse {
  const ProbeHttpResponse({
    required this.statusCode,
    this.contentType = '',
    this.bytes = 0,
  });

  final int statusCode;
  final String contentType;
  final int bytes;
}

/// 注入式探测函数(默认实现走 Dio;测试可换成固定响应)
typedef ProbeFetcher = Future<ProbeHttpResponse> Function(
  String url,
  Map<String, String> headers,
);

class ListeningProbe {
  ListeningProbe._();

  /// Range 只读 1KB:够判断 content-type 与首块是否真的有数据
  static const String rangeHeader = 'bytes=0-1023';

  /// 探测自己的超时(音频跳转链 TTFB 实测 3.9~7.2s,给 8s 上限)
  static const Duration timeout = Duration(seconds: 8);

  static Dio? _dio;

  /// 测试注入替身(与 MaterialSourceService.debugInjectDio 同一手法)
  static void debugInjectDio(Dio? d) => _dio = d;

  /// 测试注入"假的网络",返回固定响应
  static ProbeFetcher? debugFetchOverride;

  static Dio _client() {
    final Dio? injected = _dio;
    if (injected != null) return injected;
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: timeout,
        headers: <String, String>{
          'User-Agent': 'ReadFlow/2.35 (personal study; contact: local)',
          'Range': rangeHeader,
          'Accept': 'audio/*, application/octet-stream, */*',
        },
      ),
    );
    return _dio!;
  }

  /// 探测一个音频地址。**不会抛异常**:所有失败都变成 [ListeningProbeResult]。
  static Future<ListeningProbeResult> probe(String url) async {
    final String target = url.trim();
    final Stopwatch watch = Stopwatch()..start();
    if (target.isEmpty) {
      return const ListeningProbeResult(
        failure: ListeningProbeFailure.notAudio,
        reason: '音频地址为空',
      );
    }
    final ProbeFetcher? override = debugFetchOverride;
    if (override != null) {
      try {
        final ProbeHttpResponse r = await override(
          target,
          <String, String>{'Range': rangeHeader},
        );
        watch.stop();
        final ListeningProbeResult classified = classify(
          statusCode: r.statusCode,
          contentType: r.contentType,
          bytes: r.bytes,
        );
        return ListeningProbeResult(
          failure: classified.failure,
          statusCode: r.statusCode,
          contentType: r.contentType,
          bytes: r.bytes,
          ms: watch.elapsedMilliseconds,
          reason: classified.reason,
        );
      } catch (e) {
        watch.stop();
        return _fromNetworkError(e, target: target, ms: watch.elapsedMilliseconds);
      }
    }
    try {
      final Response<ResponseBody> res = await _client().get<ResponseBody>(
        target,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: true,
          maxRedirects: 6,
          receiveTimeout: timeout,
          // 403/404 也要读 content-type,不能直接抛
          validateStatus: (_) => true,
        ),
      );
      final String contentType =
          res.headers.value(Headers.contentTypeHeader) ?? '';
      int bytes = 0;
      final ResponseBody? body = res.data;
      if (body != null) {
        // 只读首块就断开:Range 命中时 server 只回 1KB;少数 server 忽略 Range,
        // 这里也不会把整段音频拖下来。
        await for (final List<int> chunk in body.stream) {
          bytes += chunk.length;
          break;
        }
      }
      watch.stop();
      final ListeningProbeResult classified = classify(
        statusCode: res.statusCode,
        contentType: contentType,
        bytes: bytes,
      );
      // realUri = 跳转链走完后的真实地址（跟着 followRedirects 拿到的）
      final String finalUrl = res.realUri.toString();
      return ListeningProbeResult(
        failure: classified.failure,
        statusCode: res.statusCode,
        contentType: contentType,
        bytes: bytes,
        ms: watch.elapsedMilliseconds,
        reason: classified.reason,
        finalUrl: classified.ok && finalUrl != target ? finalUrl : null,
      );
    } catch (e) {
      watch.stop();
      return _fromNetworkError(e, target: target, ms: watch.elapsedMilliseconds);
    }
  }

  /// **纯函数**:把一次 HTTP Range 探测的原始结果分类成人话。
  ///
  /// [networkFailure] 非空时表示网络层就失败了(连不上 / 超时),此时不看 status。
  static ListeningProbeResult classify({
    int? statusCode,
    String? contentType,
    int bytes = 0,
    ListeningProbeFailure? networkFailure,
  }) {
    if (networkFailure != null) {
      return ListeningProbeResult(
        failure: networkFailure,
        statusCode: statusCode,
        contentType: contentType ?? '',
        bytes: bytes,
        reason: _networkReason(networkFailure),
      );
    }
    if (statusCode == null) {
      return const ListeningProbeResult(
        failure: ListeningProbeFailure.unreachable,
        reason: '连不上这个音频地址:检查网络,或换一个源',
      );
    }
    final String ct = (contentType ?? '').toLowerCase().trim();
    if (statusCode == 401 || statusCode == 403) {
      return ListeningProbeResult(
        failure: ListeningProbeFailure.forbidden,
        statusCode: statusCode,
        contentType: ct,
        bytes: bytes,
        reason: statusCode == 403
            ? '音频被防盗链拒绝(403):先点「用浏览器打开原始音频」再试'
            : '音频需要登录才能听(401),这个源不适合直接播',
      );
    }
    if (statusCode == 404 || statusCode == 410) {
      return ListeningProbeResult(
        failure: ListeningProbeFailure.notFound,
        statusCode: statusCode,
        contentType: ct,
        bytes: bytes,
        reason: '这一集已下架($statusCode):换一集,或去源页面看看',
      );
    }
    if (statusCode == 429) {
      return ListeningProbeResult(
        failure: ListeningProbeFailure.httpError,
        statusCode: statusCode,
        contentType: ct,
        bytes: bytes,
        reason: '源站限流了(429):等几分钟再试',
      );
    }
    if (statusCode >= 500) {
      return ListeningProbeResult(
        failure: ListeningProbeFailure.httpError,
        statusCode: statusCode,
        contentType: ct,
        bytes: bytes,
        reason: '音频服务器出错($statusCode):稍后再试,或换一个源',
      );
    }
    if (statusCode < 200 || statusCode >= 400) {
      return ListeningProbeResult(
        failure: ListeningProbeFailure.httpError,
        statusCode: statusCode,
        contentType: ct,
        bytes: bytes,
        reason: '音频地址返回异常状态($statusCode):换一集试试',
      );
    }
    // 2xx / 3xx:看返回的到底是不是音频
    if (ct.contains('text/html') ||
        ct.contains('application/json') ||
        ct.contains('text/xml') ||
        ct.contains('application/xml') ||
        ct.contains('text/plain')) {
      return ListeningProbeResult(
        failure: ListeningProbeFailure.notAudio,
        statusCode: statusCode,
        contentType: ct,
        bytes: bytes,
        reason: '这个地址返回的是网页,不是音频:换个源,或去源页面找真正的音频',
      );
    }
    if (bytes <= 0) {
      return ListeningProbeResult(
        failure: ListeningProbeFailure.notAudio,
        statusCode: statusCode,
        contentType: ct,
        bytes: 0,
        reason: '地址能连上但没读到音频数据:可能已失效,换一集试试',
      );
    }
    return ListeningProbeResult(
      failure: ListeningProbeFailure.none,
      statusCode: statusCode,
      contentType: ct,
      bytes: bytes,
      reason: '音频可访问',
    );
  }

  static String _networkReason(ListeningProbeFailure failure) {
    switch (failure) {
      case ListeningProbeFailure.timeout:
        return '连接超时:当前网络打不开这个音频(可换源,或稍后再试)';
      case ListeningProbeFailure.unreachable:
        return '连不上这个音频地址:检查网络,或换一个源';
      case ListeningProbeFailure.notAudio:
        return '这个地址不是音频';
      case ListeningProbeFailure.forbidden:
        return '音频被拒绝访问,可能需要登录';
      case ListeningProbeFailure.notFound:
        return '音频已下架';
      case ListeningProbeFailure.httpError:
        return '音频服务器返回异常';
      case ListeningProbeFailure.none:
        return '音频可访问';
    }
  }

  static ListeningProbeResult _fromNetworkError(
    Object e, {
    required String target,
    required int ms,
  }) {
    ListeningProbeFailure failure = ListeningProbeFailure.unreachable;
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.transformTimeout:
          failure = ListeningProbeFailure.timeout;
        case DioExceptionType.connectionError:
          failure = ListeningProbeFailure.unreachable;
        case DioExceptionType.badCertificate:
        case DioExceptionType.badResponse:
        case DioExceptionType.cancel:
        case DioExceptionType.unknown:
          failure = ListeningProbeFailure.unreachable;
      }
    }
    return ListeningProbeResult(
      failure: failure,
      ms: ms,
      reason: _networkReason(failure),
    );
  }
}

/// 失败域名账本(v2.35):反复打不开的域名,列表里给单集标"可能打不开"。
///
/// 只记 `host`(不记完整 URL),上限 20,脏数据一律当没有 —— 这个小账本是
/// 提示性的,不能因为它崩掉整个频道页。
class ListeningBadDomains {
  ListeningBadDomains._();

  static const String hiveKey = 'listening_bad_domains';
  static const int maxHosts = 20;

  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }

  /// 地址 → 域名(小写;解析失败返回 '',空域名不记账)
  static String hostOf(String? url) {
    if (url == null) return '';
    final String raw = url.trim();
    if (raw.isEmpty) return '';
    try {
      return Uri.parse(raw).host.toLowerCase();
    } catch (_) {
      return '';
    }
  }

  /// 全部坏域名(按记录顺序,新的在尾部)
  static List<String> all() {
    final Object? raw = _box?.get(hiveKey);
    if (raw is! List) return const <String>[];
    final List<String> out = <String>[];
    for (final Object? e in raw) {
      // 脏数据不崩:'垃圾'/空串/带空格的都不是域名
      if (e is String && _plausibleHost(e) && !out.contains(e)) out.add(e);
    }
    return out;
  }

  static final RegExp _hostPattern =
      RegExp(r'^[a-z0-9]([a-z0-9._-]*[a-z0-9])?$');

  static bool _plausibleHost(String host) =>
      host.isNotEmpty && _hostPattern.hasMatch(host);

  static bool containsHost(String host) =>
      host.isNotEmpty && all().contains(host.toLowerCase());

  /// 这个地址的域名是否在坏名单里
  static bool contains(String? url) => containsHost(hostOf(url));

  /// 记一个失败地址(域名为空忽略;超过上限丢最旧的)
  static Future<void> remember(String? url) async {
    final Box<dynamic>? box = _box;
    final String host = hostOf(url);
    if (box == null || host.isEmpty) return;
    final List<String> next = <String>[
      for (final String h in all())
        if (h != host) h,
      host,
    ];
    while (next.length > maxHosts) {
      next.removeAt(0);
    }
    await box.put(hiveKey, next);
  }

  /// 成功播过就把域名从坏名单里撤掉(网络恢复后不该一直标灰)
  static Future<void> forget(String? url) async {
    final Box<dynamic>? box = _box;
    final String host = hostOf(url);
    if (box == null || host.isEmpty) return;
    final List<String> all2 = all();
    if (!all2.contains(host)) return;
    await box.put(hiveKey, <String>[
      for (final String h in all2)
        if (h != host) h,
    ]);
  }

  static Future<void> clear() async {
    final Box<dynamic>? box = _box;
    if (box == null) return;
    await box.delete(hiveKey);
  }
}
