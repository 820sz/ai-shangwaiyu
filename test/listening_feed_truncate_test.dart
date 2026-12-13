/// v2.35 B1：feed 流式下载的**按上限截断**纯函数单测。
///
/// 守这些事：
/// 1. 没超上限时原样返回（不偷偷改内容）；
/// 2. 超上限时只留**最后一个完整 `</item>`** 之前的内容 —— 半个 item 会被解析成脏数据；
/// 3. 截断点落在标签中间 / UTF-8 多字节字符中间也不崩（allowMalformed）；
/// 4. 连一个完整条目都没有时返回空串（调用方按"内容太大读不出"报人话，不硬解析）；
/// 5. 截断后的前缀仍能被 `episodesFrom` 正常解析。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/listening/listening_catalog.dart';

/// 三个带音频的 item；标题是中英混排（验证按**字节**截断不会切坏 UTF-8）
const String _rss = '''
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0">
<channel>
  <title>Test Feed</title>
  <item>
    <title>How to sleep better 睡好一点</title>
    <link>https://example.com/ep1</link>
    <guid>ep-1</guid>
    <enclosure url="https://cdn.example.com/ep1.mp3" type="audio/mpeg"/>
  </item>
  <item>
    <title>Money in the morning 早间经济</title>
    <link>https://example.com/ep2</link>
    <guid>ep-2</guid>
    <enclosure url="https://cdn.example.com/ep2.mp3" type="audio/mpeg"/>
  </item>
  <item>
    <title>Third one 第三集</title>
    <link>https://example.com/ep3</link>
    <guid>ep-3</guid>
    <enclosure url="https://cdn.example.com/ep3.mp3" type="audio/mpeg"/>
  </item>
</channel>
</rss>
''';

void main() {
  group('truncateFeedXml — 按字节上限截断', () {
    test('没超上限：原样返回', () {
      expect(
        ListeningCatalog.truncateFeedXml(_rss, maxBytes: 1024 * 1024),
        _rss,
      );
    });

    test('超上限：只留最后一个完整 item，半截 item 不进入解析', () {
      // 截到第二个 item 中间（包含第二个 </item> 之前的字节）
      final int bytes = utf8.encode(_rss).length;
      final String cut = ListeningCatalog.truncateFeedXml(
        _rss,
        maxBytes: (bytes * 0.45).round(),
      );
      expect(cut, isNotEmpty);
      expect(cut.endsWith('</item>'), isTrue, reason: '必须收在完整条目边界');
      expect(cut.contains('Money in the morning'), isFalse,
          reason: '被切掉的那条 item 不能留半截');
      final List<ListeningEpisode> eps =
          ListeningCatalog.episodesFrom(cut, sourceId: 'x');
      expect(eps.length, 1);
      expect(eps.single.id, 'ep-1');
    });

    test('截断点正好等于第一个 </item> 边界：保留第一条完整条目', () {
      final int firstEnd = _rss.indexOf('</item>') + '</item>'.length;
      final String boundary = _rss.substring(0, firstEnd);
      final int boundaryBytes = utf8.encode(boundary).length;
      // 用"边界前 1 字节"当上限：允许的字节不足以包含整个 </item>，于是回退到无完整条目
      expect(
        ListeningCatalog.truncateFeedXml(_rss, maxBytes: boundaryBytes - 1),
        '',
      );
      // 上限 >= 边界字节：保留第一条
      final String kept =
          ListeningCatalog.truncateFeedXml(_rss, maxBytes: boundaryBytes);
      expect(kept, boundary);
    });

    test('上限小于第一条 item：返回空串（不硬解析半条）', () {
      expect(ListeningCatalog.truncateFeedXml(_rss, maxBytes: 120), '');
      expect(ListeningCatalog.truncateFeedXml(_rss, maxBytes: 0), '');
      expect(ListeningCatalog.truncateFeedXml(_rss, maxBytes: -5), '');
      expect(ListeningCatalog.truncateFeedXml('', maxBytes: 100), '');
    });

    test('截断点落在 UTF-8 多字节字符中间：不抛、能解析', () {
      // 从 1..整体字节数逐步试：任何位置都不能抛异常
      final int total = utf8.encode(_rss).length;
      for (int cap = 1; cap < total; cap += 37) {
        final String cut =
            ListeningCatalog.truncateFeedXml(_rss, maxBytes: cap);
        expect(cut.endsWith('</item>') || cut.isEmpty, isTrue,
            reason: 'cap=$cap 截断结果必须是空或完整条目结尾');
        // 能解析（不抛）即可；条目数 0..3
        final List<ListeningEpisode> eps =
            ListeningCatalog.episodesFrom(cut, sourceId: 'x');
        expect(eps.length, lessThanOrEqualTo(3));
      }
    });

    test('三集都能装下后按 limit 截断', () {
      final String all = ListeningCatalog.truncateFeedXml(_rss, maxBytes: 1024 * 1024);
      expect(ListeningCatalog.episodesFrom(all, sourceId: 'x', limit: 2).length, 2);
    });
  });

  group('completeItemsOnly — 丢掉尾部不完整条目', () {
    test('尾部有半截标签时切到最后一个 </item>', () {
      const String messy = '<item><title>a</title></item><item><title>half';
      expect(
        ListeningCatalog.completeItemsOnly(messy),
        '<item><title>a</title></item>',
      );
    });

    test('大小写混写的 </ITEM> 也认', () {
      const String mixed = '<item><title>a</title></ITEM><item><title>half';
      expect(
        ListeningCatalog.completeItemsOnly(mixed),
        '<item><title>a</title></ITEM>',
      );
    });

    test('一条完整 item 都没有 → 空串', () {
      expect(ListeningCatalog.completeItemsOnly('<item><title>half'), '');
      expect(ListeningCatalog.completeItemsOnly(''), '');
    });
  });

  group('默认上限口径', () {
    test('默认 1.5MB（NPR 整包 3.48MB 的下半区）', () {
      expect(ListeningCatalog.defaultMaxFeedBytes, 1500 * 1024);
    });
  });
}
