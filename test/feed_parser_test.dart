/// v2.40 听力大图：`FeedParser.imageOf` 不再只靠扩展名判图。
///
/// 截图那集（NPR Life Kit，Nov 27 rerun）的 RSS item **有 `itunes:image`**，
/// URL 是 `.../format/jpg/?url=<encoded S3>` —— 不以 `.jpg` 结尾，旧逻辑直接
/// 丢弃 → 播放页只剩耳机占位。这里钉住新口径：`itunes:image` / `media:thumbnail`
/// 本身就是图片标签，href/url 是 http(s) 就收；`media:content` 仍按
/// type=image/* 或图片扩展名；追踪像素仍拒；`audioOf` 不把图片当音频。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';

const String _itunesImage =
    '<itunes:image href="https://npr.brightspotcdn.com/dims3/default/strip/'
    'false/crop/3000x3000+0+0/resize/3000/quality/66/format/jpg/'
    '?url=https%3A%2F%2Fnpr-production-npr.s3.us-east-1.amazonaws.com'
    '%2F17%2F9c%2Fcover.jpg"/>';

void main() {
  group('FeedParser.imageOf — itunes:image 无扩展名（v2.40 修复）', () {
    test('itunes:image 的 href 是 http 就收，不看扩展名', () {
      final String got = FeedParser.imageOf(_itunesImage) ?? '';
      expect(got, startsWith('https://npr.brightspotcdn.com/dims3/'));
      expect(got, contains('format/jpg/?url='));
      expect(got, contains('npr-production-npr.s3'));
    });

    test('真实 RSS 条目：封面 = itunes:image，音频 = enclosure，互不串', () {
      const String xml = '<?xml version="1.0" encoding="UTF-8"?>'
          '<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">'
          '<channel><title>NPR Life Kit</title>'
          '<item>'
          '<title>How to avoid counterfeit and unsafe products online</title>'
          '<link>https://www.npr.org/2026/11/27/nx-s1-5800000/how-to-avoid-counterfeit</link>'
          '<guid>https://www.npr.org/2026/11/27/nx-s1-5800000/how-to-avoid-counterfeit</guid>'
          '<pubDate>Fri, 27 Nov 2026 08:00:01 +0000</pubDate>'
          '<description>短简介</description>'
          '<enclosure url="https://prfx.byspotify.com/e/abc.mp3" type="audio/mpeg" length="1234"/>'
          '$_itunesImage'
          '</item></channel></rss>';
      final List<FeedItem> items = FeedParser.parse(xml);
      expect(items, hasLength(1));
      final FeedItem ep = items.first;
      expect(ep.imageUrl, contains('brightspotcdn.com'));
      expect(ep.audioUrl, 'https://prfx.byspotify.com/e/abc.mp3');
      expect(ep.published, 'Fri, 27 Nov 2026 08:00:01 +0000');
    });

    test('audioOf 不会把 itunes:image / 图片 enclosure 当音频', () {
      expect(FeedParser.audioOf(_itunesImage), isNull);
      expect(
        FeedParser.audioOf('<media:content url="https://x/cover" type="image/jpeg"/>'),
        isNull,
      );
      expect(
        FeedParser.audioOf('<enclosure url="https://x/cover" type="image/jpeg"/>'),
        isNull,
      );
    });

    test('media:thumbnail 无扩展名也收；media:content 仍要 type 或图片扩展名', () {
      expect(
        FeedParser.imageOf(
          '<media:thumbnail url="https://x.example/img?id=42&w=640"/>',
        ),
        'https://x.example/img?id=42&w=640',
      );
      expect(
        FeedParser.imageOf(
          '<media:content url="https://x.example/any?id=42"/>',
        ),
        isNull,
        reason: 'media:content 可能是音视频，没 type=image 也没图片扩展名时不收',
      );
      expect(
        FeedParser.imageOf(
          '<media:content url="https://x.example/photo.jpg"/>',
        ),
        'https://x.example/photo.jpg',
      );
    });

    test('追踪像素仍拒：pixel / 1x1 的 thumbnail 不当封面', () {
      expect(
        FeedParser.imageOf(
          '<media:thumbnail url="https://media.npr.org/include/images/tracking/npr-rss-pixel.png?story=1"/>'
          '<itunes:image href="https://x.example/real-cover?format=jpg"/>',
        ),
        'https://x.example/real-cover?format=jpg',
      );
      expect(
        FeedParser.imageOf('<media:thumbnail url="https://x.example/1x1"/>'),
        isNull,
      );
    });

    test('老行为不回归：enclosure type=image 仍可当封面；非 http / 空仍 null', () {
      expect(
        FeedParser.imageOf(
          '<enclosure url="https://x.example/cover.jpg" type="image/jpeg"/>',
        ),
        'https://x.example/cover.jpg',
      );
      expect(FeedParser.imageOf('<itunes:image href="/relative/cover.jpg"/>'), isNull);
      expect(FeedParser.imageOf('<itunes:image href=""/>'), isNull);
      expect(FeedParser.imageOf(''), isNull);
    });
  });
}
