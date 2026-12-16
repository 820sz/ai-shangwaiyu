/// 听力大图：CDN 解包 + 页面候选图抽取 + 图片字节嗅探（v2.40，纯函数）。
///
/// 已核实事实（BRIEF v2.40 §0）：
/// - NPR 的 `itunes:image` / `og:image` 常是 `npr.brightspotcdn.com/dims3/...?url=<encoded>`
///   包装地址：直连 403；把 `url=` 参数解出来才是 S3 直链（实测 200，1.7–5.4MB）；
/// - 所以候选图统一先过 [unwrapCoverUrl] 再下载；非包装站点原样保留；
/// - 只是"文本/正则"抽取，不联网、不抛；下载与落盘在 `listening_artwork.dart`。
library;

import 'dart:convert';

import '../html_text.dart';
import '../material_cover_backfill.dart' show usableMaterialCoverUrl;

/// 单张图下载体积上限（原图常见 1.7–5.4MB；上限 6MB，超出不缓存）。
const int kListeningArtworkMaxBytes = 6 * 1024 * 1024;

/// 从候选地址里解出**真正可下载的图片直链**（纯函数）。
///
/// `brightspotcdn.com/dims3/...?...&url=<URL-encoded 原址>` → 解出原址，
/// 并把 `http://` 升级成 `https://`（Android 明文 http 会被系统策略挡掉）。
/// 非包装地址（没有 CDN 特征 / 没有合法 `url=` 参数）原样返回（若本身是 http(s)）。
String? unwrapCoverUrl(String? raw) {
  String u = (raw ?? '').trim();
  if (u.isEmpty) return null;
  if (u.startsWith('//')) u = 'https:$u';
  if (!usableMaterialCoverUrl(u)) return null;
  final Uri? uri = Uri.tryParse(u);
  if (uri == null) return null;
  final bool wrapped = uri.host.toLowerCase().contains('brightspotcdn.com') ||
      uri.path.toLowerCase().contains('/dims3/');
  if (!wrapped) return u;
  final String? inner = _queryParam(uri, 'url');
  if (inner == null) return u;
  String d = inner.trim();
  // 有些 CDN 对 url= 做了两层编码；最多再解一次
  if (!d.startsWith('http') && d.contains('%3A')) {
    try {
      d = Uri.decodeComponent(d).trim();
    } catch (_) {
      return u;
    }
  }
  if (d.startsWith('http://')) d = 'https://${d.substring(7)}';
  return usableMaterialCoverUrl(d) ? d : u;
}

String? _queryParam(Uri uri, String name) {
  final String q = uri.query;
  if (q.isEmpty) return null;
  for (final String part in q.split('&')) {
    final int eq = part.indexOf('=');
    if (eq <= 0) continue;
    if (part.substring(0, eq) != name) continue;
    final String raw = part.substring(eq + 1);
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }
  return null;
}

/// 图片字节是不是真的图片（JPEG/PNG/GIF/WebP/BMP 的 magic bytes）。
///
/// 防的是"CDN 返回 200 的 HTML 错误页/登录页当图存下来"：只有扩展名/URL
/// 不够，落盘前必须看头几个字节。
bool looksLikeImageBytes(List<int> bytes) {
  if (bytes.length < 4) return false;
  bool at(int i, int v) => bytes[i] == v;
  // JPEG: FF D8 FF
  if (at(0, 0xFF) && at(1, 0xD8) && at(2, 0xFF)) return true;
  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (bytes.length >= 8 &&
      at(0, 0x89) && at(1, 0x50) && at(2, 0x4E) && at(3, 0x47) &&
      at(4, 0x0D) && at(5, 0x0A) && at(6, 0x1A) && at(7, 0x0A)) {
    return true;
  }
  // GIF: GIF87a / GIF89a
  if (bytes.length >= 6 &&
      at(0, 0x47) && at(1, 0x49) && at(2, 0x46) && at(3, 0x38) &&
      (at(4, 0x37) || at(4, 0x39)) && at(5, 0x61)) {
    return true;
  }
  // WebP: RIFF....WEBP
  if (bytes.length >= 12 &&
      at(0, 0x52) && at(1, 0x49) && at(2, 0x46) && at(3, 0x46) &&
      at(8, 0x57) && at(9, 0x45) && at(10, 0x42) && at(11, 0x50)) {
    return true;
  }
  // BMP: BM
  if (at(0, 0x42) && at(1, 0x4D)) return true;
  return false;
}

/// 页面候选图（按"离正文近 → 大图优先"排序，已解 CDN 包装、已绝对化、去重）。
///
/// 顺序：`og:image` → `twitter:image` → JSON-LD `image` → 正文 `<img>`
/// （按声明面积从大到小，滤掉 logo/icon/avatar/追踪像素/小图）。
List<String> artworkCandidatesFromPage(String html, {required String pageUrl}) {
  if (html.trim().isEmpty) return const <String>[];
  final List<String> out = <String>[];
  final Set<String> seen = <String>{};

  void add(String? raw, {String? base}) {
    var u = (raw ?? '').trim();
    if (u.isEmpty || u.startsWith('data:')) return;
    u = HtmlText.decodeEntities(u);
    if (!u.startsWith('http://') &&
        !u.startsWith('https://') &&
        !u.startsWith('//')) {
      if (base == null || base.isEmpty) return;
      u = HtmlText.resolveUrl(u, base);
    } else if (u.startsWith('//')) {
      u = HtmlText.resolveUrl(u, pageUrl);
    }
    final String? unwrapped = unwrapCoverUrl(u);
    if (unwrapped == null || !seen.add(unwrapped)) return;
    out.add(unwrapped);
  }

  // ① og:image / twitter:image（property 或 name 都认；NPR 用 property）
  for (final String key in const <String>[
    'og:image',
    'og:image:url',
    'og:image:secure_url',
    'twitter:image',
    'twitter:image:src',
  ]) {
    add(_metaContent(html, key), base: pageUrl);
  }

  // ② JSON-LD image（结构可能是 string / [string] / {url|contentUrl}）
  for (final RegExpMatch m in RegExp(
    r'''<script\b[^>]*type\s*=\s*["']application/ld\+json["'][^>]*>([\s\S]*?)</script\s*>''',
    caseSensitive: false,
  ).allMatches(html)) {
    for (final String raw in _jsonLdImages(m.group(1) ?? '')) {
      add(raw, base: pageUrl);
    }
  }

  // ③ 正文图片：按声明面积排序，跳过明显的装饰图
  final List<({String url, int area, int order})> imgs =
      <({String url, int area, int order})>[];
  int order = 0;
  for (final RegExpMatch m in RegExp(
    r'<img\b[^>]*>',
    caseSensitive: false,
  ).allMatches(html)) {
    final String tag = m.group(0)!;
    final Map<String, String> attrs = _attrs(tag);
    final String src = (attrs['data-src'] ??
            attrs['data-lazy-src'] ??
            attrs['data-original'] ??
            attrs['src'] ??
            '')
        .trim();
    if (src.isEmpty || src.startsWith('data:')) continue;
    final String? resolved = _resolveImageUrl(src, pageUrl);
    if (resolved == null) continue;
    final String low = resolved.toLowerCase();
    if (_noiseImageRe.hasMatch(low)) continue;
    final int w = int.tryParse(attrs['width'] ?? '') ?? 0;
    final int h = int.tryParse(attrs['height'] ?? '') ?? 0;
    if (w > 0 && h > 0 && (w < 120 || h < 120)) continue;
    imgs.add((url: resolved, area: w * h, order: order++));
  }
  imgs.sort((a, b) {
    final int byArea = b.area.compareTo(a.area);
    return byArea != 0 ? byArea : a.order.compareTo(b.order);
  });
  for (final ({String url, int area, int order}) img in imgs.take(4)) {
    add(img.url);
  }
  return out;
}

final RegExp _noiseImageRe = RegExp(
  r'(?:^|[/_.\-])(?:logo|logos|icon|icons|avatar|avatars|sprite|sprites|pixel|tracking|beacon|badge|emoji|placeholder|spacer|favicon)(?:[/_.\-]|$)',
  caseSensitive: false,
);

String? _resolveImageUrl(String raw, String pageUrl) {
  var u = HtmlText.decodeEntities(raw).trim();
  if (u.isEmpty || u.startsWith('data:')) return null;
  if (u.startsWith('//')) u = 'https:$u';
  if (!u.startsWith('http')) u = HtmlText.resolveUrl(u, pageUrl);
  return usableMaterialCoverUrl(u) ? u : null;
}

String _metaContent(String html, String key) {
  for (final RegExpMatch m in RegExp(
    r'<meta\b[^>]*>',
    caseSensitive: false,
  ).allMatches(html)) {
    final Map<String, String> a = _attrs(m.group(0)!);
    final String k = (a['property'] ?? a['name'] ?? '').trim().toLowerCase();
    if (k != key) continue;
    final String c = (a['content'] ?? '').trim();
    if (c.isNotEmpty) return c;
  }
  return '';
}

Map<String, String> _attrs(String tag) {
  final Map<String, String> out = <String, String>{};
  for (final RegExpMatch m in RegExp(
    r'''([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
  ).allMatches(tag)) {
    final String k = (m.group(1) ?? '').toLowerCase();
    out.putIfAbsent(k, () => m.group(2) ?? m.group(3) ?? '');
  }
  return out;
}

List<String> _jsonLdImages(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) return const <String>[];
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    // 有些站点 JSON-LD 里带 HTML 注释/尾逗号：退回正则抠 image 字段
    final List<String> out = <String>[];
    for (final RegExpMatch m in RegExp(
      r'"image"\s*:\s*"([^"]+)"',
      caseSensitive: false,
    ).allMatches(text)) {
      out.add((m.group(1) ?? '').replaceAll(r'\/', '/'));
    }
    return out;
  }
  final List<String> out = <String>[];
  void collect(Object? v) {
    if (v is String) {
      final String s = v.trim();
      if (s.isNotEmpty) out.add(s);
    } else if (v is List) {
      for (final Object? e in v) {
        collect(e);
      }
    } else if (v is Map) {
      for (final String k in const <String>['url', 'contentUrl', '@id']) {
        final Object? x = v[k];
        if (x is String && x.trim().isNotEmpty) out.add(x.trim());
      }
    }
  }

  void visit(Object? node) {
    if (node is Map) {
      node.forEach((Object? k, Object? v) {
        final String key = k.toString().toLowerCase();
        if (key == 'image' || key == 'thumbnailurl' || key == 'thumbnail') {
          collect(v);
        } else if (key != 'url' && key != '@id') {
          visit(v);
        }
      });
    } else if (node is List) {
      for (final Object? e in node) {
        visit(e);
      }
    }
  }

  visit(decoded);
  return out;
}
