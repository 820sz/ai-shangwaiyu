/// v2.40 听力大图：候选图抽取 / CDN 解包 / 字节嗅探（纯函数，不联网）。
///
/// 实测口径（BRIEF v2.40 §0）：
/// - NPR 的 `itunes:image` / `og:image` 常是 `brightspotcdn.com/dims3/...?url=<S3>`
///   包装：直连 403，解出 `url=` 得到 S3 直链 200；
/// - 候选顺序：og:image → twitter:image → JSON-LD image → 正文大图（滤 logo/小图）；
/// - 落盘前必须嗅探 magic bytes（防 CDN 返回 200 的 HTML 错误页当图）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/listening/listening_artwork.dart';

const String _s3 =
    'https://npr-production-npr.s3.us-east-1.amazonaws.com/17/9c/cover.jpg';

String _brightspot(String inner) =>
    'https://npr.brightspotcdn.com/dims3/default/strip/false/crop/'
    '3000x3000+0+0/resize/3000/quality/66/format/jpg/'
    '?url=${Uri.encodeComponent(inner)}';

void main() {
  group('unwrapCoverUrl：brightspot → S3 直链，其它站点原样', () {
    test('解出 url= 并保留 https 直链（不是 403 的 brightspot）', () {
      final String? got = unwrapCoverUrl(_brightspot(_s3));
      expect(got, _s3);
      expect(got, isNot(contains('brightspotcdn')));
    });

    test('编码里的 http:// 升级为 https://（Android 明文 http 会被系统挡）', () {
      final String httpS3 = _s3.replaceFirst('https://', 'http://');
      expect(unwrapCoverUrl(_brightspot(httpS3)), _s3);
    });

    test('非包装站点带 ?url= 参数不瞎拆；无 url 参数的原样返回', () {
      const String normal = 'https://example.com/photo.jpg?url=https%3A%2F%2Fevil.example%2Fx.jpg';
      expect(unwrapCoverUrl(normal), normal);
      const String noParam =
          'https://npr.brightspotcdn.com/dims3/default/format/jpg/photo';
      expect(unwrapCoverUrl(noParam), noParam);
    });

    test('非 http(s) / 空 → null；protocol-relative 补 https', () {
      expect(unwrapCoverUrl('ftp://x/y.jpg'), isNull);
      expect(unwrapCoverUrl('file:///tmp/a.jpg'), isNull);
      expect(unwrapCoverUrl(''), isNull);
      expect(unwrapCoverUrl(null), isNull);
      expect(
        unwrapCoverUrl('//cdn.example.com/a.jpg'),
        'https://cdn.example.com/a.jpg',
      );
    });
  });

  group('artworkCandidatesFromPage：原文图候选', () {
    test('og:image → twitter:image → JSON-LD → 正文大图；已解 CDN 包装', () {
      final String html = '''
<html><head>
<meta property="og:image" content="${_brightspot(_s3)}"/>
<meta name="twitter:image" content="https://cdn.example.com/twitter.jpg"/>
<script type="application/ld+json">
{"@type":"NewsArticle","image":[{"@type":"ImageObject","url":"https://cdn.example.com/ld-1.jpg"},
  "https://cdn.example.com/ld-2.jpg"]}
</script>
</head><body>
<img src="/static/logo.png" width="800" height="200"/>
<img src="https://cdn.example.com/small.jpg" width="80" height="80"/>
<img src="https://cdn.example.com/content-big.jpg" width="1200" height="800"/>
<img src="https://cdn.example.com/content-mid.jpg" width="600" height="400"/>
</body></html>
''';
      final List<String> got =
          artworkCandidatesFromPage(html, pageUrl: 'https://www.npr.org/story');
      expect(got, <String>[
        _s3,
        'https://cdn.example.com/twitter.jpg',
        'https://cdn.example.com/ld-1.jpg',
        'https://cdn.example.com/ld-2.jpg',
        'https://cdn.example.com/content-big.jpg',
        'https://cdn.example.com/content-mid.jpg',
      ]);
      expect(got.where((String u) => u.contains('logo')), isEmpty);
      expect(got.where((String u) => u.contains('small')), isEmpty);
    });

    test('相对 og:image 绝对化；追踪像素/头像不进来；空页面 → 空列表', () {
      final List<String> got = artworkCandidatesFromPage(
        '<meta property="og:image" content="/images/hero.jpg"/>'
        '<img src="/images/pixel.png"/>'
        '<img src="https://x.example/avatar-1.jpg"/>',
        pageUrl: 'https://example.com/news/story',
      );
      expect(got, <String>['https://example.com/images/hero.jpg']);
      expect(artworkCandidatesFromPage('', pageUrl: 'https://x.example'), isEmpty);
      expect(
        artworkCandidatesFromPage('<p>no image</p>',
            pageUrl: 'https://x.example'),
        isEmpty,
      );
    });

    test('正文图按声明面积从大到小（没有尺寸的排后面）', () {
      final List<String> got = artworkCandidatesFromPage(
        '<img src="https://x.example/a.jpg" width="300" height="200"/>'
        '<img src="https://x.example/b.jpg"/>'
        '<img src="https://x.example/c.jpg" width="1000" height="700"/>',
        pageUrl: 'https://x.example/s',
      );
      expect(got, <String>[
        'https://x.example/c.jpg',
        'https://x.example/a.jpg',
        'https://x.example/b.jpg',
      ]);
    });
  });

  group('looksLikeImageBytes：落盘前的 magic bytes', () {
    test('JPEG / PNG / GIF / WebP / BMP 认得出', () {
      expect(looksLikeImageBytes(<int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2]), isTrue);
      expect(
        looksLikeImageBytes(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        isTrue,
      );
      expect(looksLikeImageBytes('GIF89a'.codeUnits), isTrue);
      expect(
        looksLikeImageBytes(<int>[
          0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50,
        ]),
        isTrue,
      );
      expect(looksLikeImageBytes(<int>[0x42, 0x4D, 0, 0]), isTrue);
    });

    test('HTML 错误页 / 空 / 太短都不是图', () {
      expect(looksLikeImageBytes('<html>403</html>'.codeUnits), isFalse);
      expect(looksLikeImageBytes(<int>[]), isFalse);
      expect(looksLikeImageBytes(<int>[1, 2, 3]), isFalse);
      expect(looksLikeImageBytes('{"error":"forbidden"}'.codeUnits), isFalse);
    });
  });
}
