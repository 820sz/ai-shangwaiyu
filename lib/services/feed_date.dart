/// RSS / Atom 发布时间解析（v2.39，唯一一份）。
///
/// 为什么单独一个文件：`FeedItem.published` 是**原始字符串**（见
/// `feed_parser.dart` 顶部注释：解析器刻意不做 DateTime 转换）——
/// RSS 2.0 的 `pubDate` 是 RFC 822 格式（`Mon, 15 Dec 2026 10:00:00 +0000`），
/// Atom 的 `published` 是 ISO 8601，两种写法混在同一个字段里。
/// `DateTime.tryParse` 只认 ISO 8601，直接拿它解析 RSS 会**全部返回 null**
/// （这就是"搜索材料没有发布时间"的根因之一）。
///
/// 用法：材料中心 / 搜索 / 频道页统一走 [parseFeedPublished]；显示格式统一走
/// `materialResultFormatDay`（`material_result_list.dart`），别再写第二套。
library;

const List<String> _months = <String>[
  'jan', 'feb', 'mar', 'apr', 'may', 'jun',
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
];

final RegExp _rfc822 = RegExp(
  r'^(?:[A-Za-z]{3,9},\s*)?'
  r'(\d{1,2})\s+([A-Za-z]{3,9})\s+(\d{2,4})\s+'
  r'(\d{1,2}):(\d{2})(?::(\d{2}))?'
  r'(?:\s*([+-]\d{2}:?\d{2}|[A-Za-z]{1,5}))?',
);

/// 解析一条 RSS/Atom 发布时间；解析不了返回 null（**绝不抛**、不编造）。
///
/// 返回值统一转成本地时区（`Asia/Shanghai` 下显示"今天/昨天"才对得上用户的日历）；
/// 没带时区的写法（如 `2026-12-15 10:00:00`）按本地时间理解。
DateTime? parseFeedPublished(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.isUtc ? raw.toLocal() : raw;
  final String s = '$raw'.trim();
  if (s.isEmpty) return null;

  // ① ISO 8601（Atom / 部分 RSS：2026-12-15T10:00:00Z / +08:00）
  final DateTime? iso = DateTime.tryParse(s);
  if (iso != null) return iso.isUtc ? iso.toLocal() : iso;

  // ② RFC 822 / 1123（RSS 2.0 主流写法）
  final RegExpMatch? m = _rfc822.firstMatch(s);
  if (m == null) return null;
  final int? day = int.tryParse(m.group(1) ?? '');
  final int month = _months.indexOf((m.group(2) ?? '').toLowerCase()) + 1;
  int? year = int.tryParse(m.group(3) ?? '');
  final int? hour = int.tryParse(m.group(4) ?? '');
  final int? minute = int.tryParse(m.group(5) ?? '');
  final int second = int.tryParse(m.group(6) ?? '') ?? 0;
  if (day == null || month <= 0 || year == null || hour == null || minute == null) {
    return null;
  }
  // 两位年份（RFC 822 允许）：<50 → 20xx，>=50 → 19xx
  if (year < 100) year += year < 50 ? 2000 : 1900;

  final int offsetMinutes = _offsetMinutesOf(m.group(7));
  final DateTime utc = DateTime.utc(
    year,
    month,
    day,
    hour,
    minute,
    second,
  ).subtract(Duration(minutes: offsetMinutes));
  return utc.toLocal();
}

/// 发布/活动时间的**唯一显示口径**（v2.39，材料中心各页面共用一份）：
///
/// 今天 / 昨天 / 2~6 天前 / 同年 `MM-DD` / 跨年 `YYYY-MM-DD`；
/// 未来时间（源站时钟偏差）不编"今天"、也不出现负数，按 `MM-DD` 如实写。
/// 输入若为 UTC 先转本地再比较日历日（跨时区/半夜不出错）。
///
/// `materialResultFormatDay`（结果卡）与 `materialDailyFormatDay`（今日精读）
/// 都委托到这里，别再各写一套分支。
String materialDateFormatDay(DateTime time, {DateTime? now}) {
  String two(int v) => v.toString().padLeft(2, '0');
  final DateTime rawNow = now ?? DateTime.now();
  final DateTime t = time.isUtc ? time.toLocal() : time;
  final DateTime n = rawNow.isUtc ? rawNow.toLocal() : rawNow;
  final DateTime today = DateTime(n.year, n.month, n.day);
  final DateTime day = DateTime(t.year, t.month, t.day);
  final int diff = today.difference(day).inDays;
  if (diff == 0) return '今天';
  if (diff == 1) return '昨天';
  if (diff > 1 && diff <= 6) return '$diff 天前';
  if (t.year == n.year) return '${two(t.month)}-${two(t.day)}';
  return '${t.year}-${two(t.month)}-${two(t.day)}';
}

/// `+0800` / `-05:00` / `GMT` / `UTC` / `CST`(按 RFC 822 的 US 中部 -6h，不猜中国标准时)
/// → 相对 UTC 的分钟偏移（东区为正）。
int _offsetMinutesOf(String? raw) {
  final String token = (raw ?? '').trim();
  if (token.isEmpty) return 0; // 没写时区按 UTC（RSS 约定）
  final RegExpMatch? num = RegExp(r'^([+-])(\d{2}):?(\d{2})$').firstMatch(token);
  if (num != null) {
    final int h = int.tryParse(num.group(2) ?? '0') ?? 0;
    final int m = int.tryParse(num.group(3) ?? '0') ?? 0;
    final int total = h * 60 + m;
    return num.group(1) == '-' ? -total : total;
  }
  switch (token.toUpperCase()) {
    case 'GMT':
    case 'UT':
    case 'UTC':
    case 'Z':
      return 0;
    case 'EST':
      return -5 * 60;
    case 'EDT':
      return -4 * 60;
    case 'CST':
      return -6 * 60;
    case 'CDT':
      return -5 * 60;
    case 'MST':
      return -7 * 60;
    case 'MDT':
      return -6 * 60;
    case 'PST':
      return -8 * 60;
    case 'PDT':
      return -7 * 60;
    default:
      return 0;
  }
}
