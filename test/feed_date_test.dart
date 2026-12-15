import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_date.dart';

/// v2.39 · RSS/Atom 发布时间解析（纯函数）。
///
/// 为什么重要：RSS 2.0 的 pubDate 是 RFC 822（`Mon, 15 Dec 2026 10:00:00 +0000`），
/// `DateTime.tryParse` 解析不了 → 这就是"搜索材料没有发布时间"的根因之一。
void main() {
  test('ISO 8601（Atom）→ 本地时间', () {
    final d = parseFeedPublished('2026-12-15T10:00:00Z');
    expect(d, isNotNull);
    expect(d!.toUtc(), DateTime.utc(2026, 12, 15, 10));
    expect(d.isUtc, isFalse, reason: '统一转本地时区，显示"今天/昨天"才对');
  });

  test('ISO 8601 带偏移', () {
    final d = parseFeedPublished('2026-12-15T18:00:00+08:00');
    expect(d!.toUtc(), DateTime.utc(2026, 12, 15, 10));
  });

  test('RFC 822：Mon, 15 Dec 2026 10:00:00 +0000', () {
    final d = parseFeedPublished('Mon, 15 Dec 2026 10:00:00 +0000');
    expect(d, isNotNull);
    expect(d!.toUtc(), DateTime.utc(2026, 12, 15, 10));
  });

  test('RFC 822：GMT / 负时区 / 无星期 / 无秒', () {
    expect(
      parseFeedPublished('Tue, 16 Dec 2026 08:30:00 GMT')!.toUtc(),
      DateTime.utc(2026, 12, 16, 8, 30),
    );
    expect(
      parseFeedPublished('15 Dec 2026 10:00:00 -0500')!.toUtc(),
      DateTime.utc(2026, 12, 15, 15),
    );
    expect(
      parseFeedPublished('Wed, 16 Dec 2026 09:00 +0800')!.toUtc(),
      DateTime.utc(2026, 12, 16, 1),
    );
  });

  test('脏数据 / 空 / 非日期 → null，不抛', () {
    expect(parseFeedPublished(null), isNull);
    expect(parseFeedPublished(''), isNull);
    expect(parseFeedPublished('最新'), isNull);
    expect(parseFeedPublished('Mon, 99 Foo 2026 10:00:00 +0000'), isNull);
    expect(parseFeedPublished(12345), isNull);
  });

  test('DateTime 直通（UTC 转本地）', () {
    final raw = DateTime.utc(2026, 12, 15, 10);
    final d = parseFeedPublished(raw)!;
    expect(d.isUtc, isFalse);
    expect(d.toUtc(), raw);
  });
}
