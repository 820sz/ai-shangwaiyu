/// 听力播放页/列表的展示口径（v2.40，纯函数，唯一一份）。
///
/// 根因（BRIEF v2.40 §0）：
/// - 页头把 `NPR · Life Kit` 整个 28 号单行塞进 `RfPage.title` → 被截成 `NPR · …`；
///   这里拆成「听力 · NPR」+「Life Kit」，页头标题只放节目名；
/// - `published` 是 RSS 原始 RFC822（`Fri, 27 Nov 2026 08:00:01 +0000`），
///   直接显示又长又难读 → 统一走 `parseFeedPublished` + `materialDateFormatDay`
///   （与材料中心同一口径：今天/昨天/N 天前/MM-DD/YYYY-MM-DD）。
library;

import '../feed_date.dart';

/// 页头拆分结果：eyebrow = 网络/频道小字，title = 节目名（页头大字）。
class ListeningHeaderParts {
  const ListeningHeaderParts({required this.eyebrow, required this.title});

  final String eyebrow;
  final String title;
}

/// `sourceLabel`（如 `NPR · Life Kit`）→ 页头 eyebrow + title。
///
/// - `NPR · Life Kit` → eyebrow `听力 · NPR`，title `Life Kit`；
/// - `BBC · 6 Minute` → `听力 · BBC` / `6 Minute`；
/// - 没有分隔符（用户自加源/纯节目名）→ eyebrow `听力 · 播放`，title 原样。
ListeningHeaderParts listeningHeaderParts(String sourceLabel) {
  final String raw = sourceLabel.trim();
  if (raw.isEmpty) {
    return const ListeningHeaderParts(eyebrow: '听力 · 播放', title: '听力');
  }
  int sep = raw.indexOf(' · ');
  int skip = 3;
  if (sep < 0) {
    sep = raw.indexOf('·');
    skip = 1;
  }
  if (sep > 0) {
    final String network = raw.substring(0, sep).trim();
    final String show = raw.substring(sep + skip).trim();
    if (network.isNotEmpty && show.isNotEmpty) {
      return ListeningHeaderParts(
        eyebrow: '听力 · $network',
        title: show,
      );
    }
  }
  return ListeningHeaderParts(eyebrow: '听力 · 播放', title: raw);
}

/// `published`（RFC822 / ISO）→ 人话日期；解析不了返回空串（**不显示原始串**）。
String listeningPublishedLabel(String? published, {DateTime? now}) {
  final DateTime? t = parseFeedPublished(published);
  if (t == null) return '';
  return materialDateFormatDay(t, now: now);
}
