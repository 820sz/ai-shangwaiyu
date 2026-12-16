/// v2.40 听力页头/日期展示口径（纯函数）。
///
/// 真机反馈：页头 `NPR · Life Kit` 28 号被 `RfPage` 单行截成 `NPR · …`；
/// `published` 直接显示 RFC822（`Fri, 27 Nov 2026 08:00:01 +0000`）又长又难读。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/listening/listening_display.dart';

void main() {
  group('页头拆分：来源网络进 eyebrow，节目名进 title', () {
    test('NPR · Life Kit → 听力 · NPR / Life Kit（不再截成 NPR · …）', () {
      final ListeningHeaderParts p = listeningHeaderParts('NPR · Life Kit');
      expect(p.eyebrow, '听力 · NPR');
      expect(p.title, 'Life Kit');
      expect(p.title, isNot(contains('·')));
    });

    test('其它预置源同样拆', () {
      expect(listeningHeaderParts('BBC · 6 Minute').title, '6 Minute');
      expect(listeningHeaderParts('BBC · 6 Minute').eyebrow, '听力 · BBC');
      expect(listeningHeaderParts('TED Talks Daily').title, 'TED Talks Daily');
      expect(listeningHeaderParts('TED Talks Daily').eyebrow, '听力 · 播放');
    });

    test('无分隔符 / 空串 / 只有分隔符：不崩、不截', () {
      expect(listeningHeaderParts('My Podcast').title, 'My Podcast');
      expect(listeningHeaderParts('').title, '听力');
      expect(listeningHeaderParts('  ').title, '听力');
      expect(listeningHeaderParts('NPR · ').title, 'NPR ·');
      expect(listeningHeaderParts(' · Life Kit').title, '· Life Kit');
    });
  });

  group('日期：RFC822 / ISO → 人话日期，不显示原始串', () {
    final DateTime now = DateTime(2026, 12, 16, 12);

    test('截图那集：Fri, 27 Nov 2026 08:00:01 +0000 → 11-27', () {
      final String label = listeningPublishedLabel(
        'Fri, 27 Nov 2026 08:00:01 +0000',
        now: now,
      );
      expect(label, '11-27');
      expect(label, isNot(contains('+0000')));
      expect(label, isNot(contains('Fri')));
    });

    test('ISO 8601 / 今天 / 昨天 / 前几天都按材料中心同一口径', () {
      expect(
        listeningPublishedLabel('2026-12-16T01:00:00Z', now: now),
        '今天',
      );
      expect(
        listeningPublishedLabel('2026-12-15T01:00:00Z', now: now),
        '昨天',
      );
      expect(
        listeningPublishedLabel('2026-12-14T01:00:00Z', now: now),
        '2 天前',
      );
    });

    test('解析不了 / 空 → 空串（绝不把原始 RFC822 漏到界面）', () {
      expect(listeningPublishedLabel(null, now: now), '');
      expect(listeningPublishedLabel('', now: now), '');
      expect(listeningPublishedLabel('not a date', now: now), '');
      expect(listeningPublishedLabel('Fri, 99 Xxx 2026 99:99:99 +0000', now: now),
          '');
    });
  });
}
