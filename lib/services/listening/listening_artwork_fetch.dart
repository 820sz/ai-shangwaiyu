/// 听力大图：默认抓页 / 下载（v2.41 从 `listening_artwork.dart` 拆出，保持 <20KB）。
///
/// - `defaultArtworkPageFetch`：浏览器 UA、跟随重定向、12s、只认 2xx 非空；
/// - `defaultArtworkDownload`：content-type 必须 image/*（octet-stream 放行，靠
///   magic bytes 兜底）、≤6MB；v2.41 加整次总超时与 Dio CancelToken 取消。
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../material_cover_backfill.dart' show kCoverFetchUserAgent;
import 'listening_artwork_cache.dart';
import 'listening_artwork_parse.dart' show kListeningArtworkMaxBytes;

Dio? _dio;

/// 测试注入直连 Dio 替身（默认下载/抓页不联网）。
@visibleForTesting
void debugInjectDio(Dio? dio) => _dio = dio;

Dio _client() {
  final Dio? injected = _dio;
  if (injected != null) return injected;
  _dio = Dio(
    BaseOptions(
      connectTimeout: kListeningArtworkFetchTimeout,
      receiveTimeout: kListeningArtworkFetchTimeout,
      followRedirects: true,
      maxRedirects: 5,
    ),
  );
  return _dio!;
}

String _short(Object? error) {
  final String flat = '$error'.replaceAll(RegExp(r'\s+'), ' ').trim();
  return flat.length > 120 ? '${flat.substring(0, 120)}…' : flat;
}
/// 默认抓单集页 HTML（浏览器 UA、跟随重定向、12s、只认 2xx 非空）。
Future<String?> defaultArtworkPageFetch(String url) async {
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
        },
        sendTimeout: kListeningArtworkFetchTimeout,
        receiveTimeout: kListeningArtworkFetchTimeout,
        validateStatus: (int? s) => s != null && s >= 200 && s < 300,
      ),
    );
    final String? data = resp.data;
    return (data == null || data.trim().isEmpty) ? null : data;
  } catch (e) {
    debugPrint('ReadFlow 抓单集页大图失败($url): ${_short(e)}');
    return null;
  }
}

/// 默认下载图片字节：浏览器 UA、跟随重定向、content-type 必须 image/*
/// （octet-stream 放行，靠 magic bytes 兜底）、体积 ≤6MB；失败返回 null。
///
/// v2.41：加整次下载总超时 [totalTimeout]（不只块间空闲）与 [cancelToken]
/// （切集/退出能取消在途下载）。
Future<List<int>?> defaultArtworkDownload(
  String url, {
  Duration timeout = kListeningArtworkFetchTimeout,
  Duration? totalTimeout,
  CancelToken? cancelToken,
}) async {
  try {
    final Future<Response<List<int>>> req = _client().get<List<int>>(
      url,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.bytes,
        followRedirects: true,
        maxRedirects: 5,
        headers: <String, String>{
          'User-Agent': kCoverFetchUserAgent,
          'Accept': 'image/*,*/*;q=0.8',
        },
        sendTimeout: timeout,
        receiveTimeout: timeout,
        validateStatus: (int? s) => s != null && s >= 200 && s < 300,
      ),
    );
    final Response<List<int>> resp =
        totalTimeout == null ? await req : await req.timeout(totalTimeout);
    final String type = (resp.headers.value(Headers.contentTypeHeader) ?? '')
        .toLowerCase()
        .trim();
    if (type.isNotEmpty &&
        !type.startsWith('image/') &&
        !type.contains('octet-stream')) {
      return null;
    }
    final int? len = int.tryParse(
      (resp.headers.value(Headers.contentLengthHeader) ?? '').trim(),
    );
    if (len != null && len > kListeningArtworkMaxBytes) return null;
    final List<int>? data = resp.data;
    if (data == null || data.isEmpty) return null;
    if (data.length > kListeningArtworkMaxBytes) return null;
    return data;
  } on TimeoutException {
    debugPrint('ReadFlow 下载听力大图超时($url)');
    return null;
  } catch (e) {
    debugPrint('ReadFlow 下载听力大图失败($url): ${_short(e)}');
    return null;
  }
}
