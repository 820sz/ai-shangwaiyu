import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_channel.dart';
import 'package:readflow/widgets/material_result_list.dart';

/// v2.39「搜索材料不更新」的纯函数口径：快照 TTL / 年龄文案 / 发布时间统一格式。
///
/// 这些纯函数是 TTL 自动更新与"发布时间"两件事的底座：
/// - `channelSnapshotIsStale` 决定进频道要不要后台重找（错一次 = 要么天天花钱、
///   要么永远看旧数据）；
/// - `materialResultFormatDay` 是全 App 唯一发布时间口径（今天/昨天/N 天前/
///   MM-DD/YYYY-MM-DD），卡片与频道页都调它，不新造第二套格式。
void main() {
  final DateTime now = DateTime(2026, 12, 16, 1, 20);
  ChannelRunSnapshot snap(DateTime at) =>
      ChannelRunSnapshot(items: const <Map<String, Object?>>[], updatedAt: at);

  group('channelSnapshotIsStale（TTL = 12h）', () {
    test('TTL 常量是 12 小时：太短 = 频繁花钱，太长 = 用户看到旧数据', () {
      expect(materialChannelSnapshotTtl, const Duration(hours: 12));
    });

    test('没有快照 / 脏快照（解析为 null）→ 过期', () {
      expect(channelSnapshotIsStale(null, now: now), isTrue);
      // 脏 updated_at 在解析层就已经是 null（不是有效快照）
      expect(
        channelSnapshotFromJson(<String, Object?>{
          'items': <Object?>[],
          'updated_at': '不是时间',
        }),
        isNull,
      );
      expect(channelSnapshotIsStale(channelSnapshotFromJson('不是 JSON'), now: now), isTrue);
    });

    test('刚好 12 小时 / 超过 12 小时 → 过期（边界取"满 TTL 就更新"）', () {
      expect(
        channelSnapshotIsStale(
          snap(now.subtract(const Duration(hours: 12))),
          now: now,
        ),
        isTrue,
      );
      expect(
        channelSnapshotIsStale(
          snap(now.subtract(const Duration(hours: 12, seconds: 1))),
          now: now,
        ),
        isTrue,
      );
      expect(
        channelSnapshotIsStale(
          snap(now.subtract(const Duration(hours: 30))),
          now: now,
        ),
        isTrue,
      );
    });

    test('11h59m / 刚存的 → 仍新鲜，进频道不自动联网', () {
      expect(
        channelSnapshotIsStale(
          snap(now.subtract(const Duration(hours: 11, minutes: 59))),
          now: now,
        ),
        isFalse,
      );
      expect(channelSnapshotIsStale(snap(now), now: now), isFalse);
      expect(
        channelSnapshotIsStale(
          snap(now.subtract(const Duration(minutes: 3))),
          now: now,
        ),
        isFalse,
      );
    });

    test('未来时间（时钟回拨/脏数据）→ 过期，不能当"永久新鲜"', () {
      expect(
        channelSnapshotIsStale(
          snap(now.add(const Duration(hours: 1))),
          now: now,
        ),
        isTrue,
      );
      expect(
        channelSnapshotIsStale(
          snap(now.add(const Duration(seconds: 1))),
          now: now,
        ),
        isTrue,
      );
    });

    test('不传 now 时用当前时间（生产入口）：20 小时前 = 过期，1 小时前 = 新鲜', () {
      final DateTime realNow = DateTime.now();
      expect(
        channelSnapshotIsStale(
          snap(realNow.subtract(const Duration(hours: 20))),
        ),
        isTrue,
      );
      expect(
        channelSnapshotIsStale(
          snap(realNow.subtract(const Duration(hours: 1))),
        ),
        isFalse,
      );
    });
  });

  group('channelSnapshotAgeLabel（状态行："已过期（3 小时前）"）', () {
    test('刚刚 / N 分钟前 / N 小时前 / 昨天 HH:mm / MM-DD HH:mm', () {
      expect(
        channelSnapshotAgeLabel(now.subtract(const Duration(seconds: 20)), now: now),
        '刚刚',
      );
      expect(
        channelSnapshotAgeLabel(now.subtract(const Duration(minutes: 12)), now: now),
        '12 分钟前',
      );
      expect(
        channelSnapshotAgeLabel(now.subtract(const Duration(hours: 3)), now: now),
        '3 小时前',
      );
      // ≥24h 且日历上是昨天 → "昨天 HH:mm"
      expect(
        channelSnapshotAgeLabel(
          DateTime(2026, 12, 15, 22, 3),
          now: DateTime(2026, 12, 16, 23, 30),
        ),
        '昨天 22:03',
      );
      expect(
        channelSnapshotAgeLabel(DateTime(2026, 12, 14, 9, 20), now: now),
        '12-14 09:20',
      );
    });

    test('跨天但不足 24h 仍说"N 分钟前/小时前"（半夜看昨晚 22:03 更准）', () {
      final DateTime n = DateTime(2026, 12, 16, 0, 30);
      expect(
        channelSnapshotAgeLabel(DateTime(2026, 12, 15, 23, 50), now: n),
        '40 分钟前',
      );
      expect(
        channelSnapshotAgeLabel(DateTime(2026, 12, 15, 22, 3), now: n),
        '2 小时前',
      );
    });

    test('未来时间不显示负数：按"刚刚"（是否过期由 isStale 判 true）', () {
      expect(
        channelSnapshotAgeLabel(now.add(const Duration(hours: 2)), now: now),
        '刚刚',
      );
    });
  });

  group('materialResultFormatDay（发布时间唯一口径）', () {
    test('今天 / 昨天 / N 天前 / MM-DD / YYYY-MM-DD', () {
      expect(materialResultFormatDay(DateTime(2026, 12, 16, 9), now: now), '今天');
      expect(materialResultFormatDay(DateTime(2026, 12, 16, 0, 5), now: now), '今天');
      expect(materialResultFormatDay(DateTime(2026, 12, 15, 23, 59), now: now), '昨天');
      expect(materialResultFormatDay(DateTime(2026, 12, 14), now: now), '2 天前');
      expect(materialResultFormatDay(DateTime(2026, 12, 10), now: now), '6 天前');
      // 7 天前起回到 MM-DD；跨年才带年份
      expect(materialResultFormatDay(DateTime(2026, 12, 9), now: now), '12-09');
      expect(materialResultFormatDay(DateTime(2026, 1, 5), now: now), '01-05');
      expect(materialResultFormatDay(DateTime(2025, 12, 31), now: now), '2025-12-31');
    });

    test('未来时间不编"今天"：按 MM-DD / YYYY-MM-DD 如实显示', () {
      expect(materialResultFormatDay(DateTime(2026, 12, 18), now: now), '12-18');
      expect(materialResultFormatDay(DateTime(2027, 1, 2), now: now), '2027-01-02');
    });

    test('UTC 时间先转本地再判断今天/昨天（同一时刻不因时区跳到前一天）', () {
      // 用"本地墙钟"构造再转 UTC，断言在任意时区都稳定
      final DateTime localToday = DateTime(2026, 12, 16, 9);
      final DateTime localYesterday = DateTime(2026, 12, 15, 23);
      expect(
        materialResultFormatDay(localToday.toUtc(), now: localToday),
        '今天',
      );
      expect(
        materialResultFormatDay(localYesterday.toUtc(), now: localToday),
        '昨天',
      );
    });

    test('不传 now 时以当前时间为准（生产入口）', () {
      final DateTime today = DateTime.now();
      final DateTime old = today.subtract(const Duration(days: 30));
      final String label = materialResultFormatDay(old);
      // 30 天前一定落到 MM-DD 或跨年 YYYY-MM-DD，不可能是"今天/昨天/N 天前"
      expect(label, matches(RegExp(r'^(\d{4}-)?\d{2}-\d{2}$')));
    });
  });
}
