import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'database.dart';
import 'material_hide_ledger.dart' show materialLedgerBox;
import 'material_source.dart';

/// 老材料"补抓封面"的失败表 Hive key。
///
/// 结构：`Map<String materialId, {at: 时间戳ms, reason: 'unreachable|no_image|bad_image'}>`。
/// 兼容旧值（纯 int = 旧版本写的，只当"曾经失败过、原因不明"）。
const String kMaterialCoverFailedKey = 'material_cover_failed';

/// 失败表上限：和隐藏账本同一个量级，超出丢最旧。
const int kMaterialCoverFailedMax = 300;

/// 单次补抓的超时（页面已经在显示排版封面了，不能为了等图把后台任务挂死）。
const Duration kMaterialCoverFetchTimeout = Duration(seconds: 12);

/// 「拿不到页面」/「找到的图不是图」的冷却时间：一天后可以再试。
///
/// 为什么不是永久：v2.37 就吃过这个亏——第一次补抓失败（比如那会儿正好断网、
/// 站点临时 403）就把这条材料**永久拉黑**，用户以后再也不可能看到封面。
const Duration kCoverRetryAfterTransientFailure = Duration(hours: 24);

/// 「页面拿到了、但页面本身没有 og:image」的冷却时间：这类失败几乎不会自己好转，
/// 但要"长期记住"而不是永久——站点改版/补上封面图之后还是值得再试一次。
const Duration kCoverRetryAfterNoImage = Duration(days: 30);

/// 封面图体积上限（超了不当作封面：列表里的缩略图不值得为它解码一张巨图）
const int kMaxMaterialCoverBytes = 8 * 1024 * 1024;

/// 抓页面时用的浏览器 UA。
///
/// 为什么不用 `MaterialSourceService.userAgent`（`ReadFlow/2.0 …`）：很多站点
/// 直接给非浏览器 UA 返 403/挑战页，连 HTML 都拿不到，更别说 `og:image`。
const String kCoverFetchUserAgent =
    'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/122.0.0.0 Mobile Safari/537.36';

/// 这个地址能不能当封面用（纯函数）。
///
/// 只认 `http(s)`：`file://`、本地路径、`data:`、空串一律 false ——
/// `MaterialCover` 里只支持网络图，塞别的进去只会走 errorBuilder。
bool usableMaterialCoverUrl(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty || s.contains(' ')) return false;
  return s.startsWith('http://') || s.startsWith('https://');
}

/// 一次补抓失败的原因（决定"多久之后允许再试"，也决定日志里怎么说）。
enum CoverFetchFailure {
  /// 拿不到页面：断网、超时、403/404、页面返回空
  pageUnreachable,

  /// 页面拿到了，但页面里没有 `og:image` / `twitter:image` / 正文首图
  pageNoImage,

  /// 找到了图地址，但它不可用（不是 http(s)、content-type 不是图片、图太大）
  imageRejected;

  /// 这种原因失败后，隔多久允许重试。
  Duration get retryAfter => switch (this) {
        CoverFetchFailure.pageUnreachable => kCoverRetryAfterTransientFailure,
        CoverFetchFailure.imageRejected => kCoverRetryAfterTransientFailure,
        CoverFetchFailure.pageNoImage => kCoverRetryAfterNoImage,
      };

  String get label => switch (this) {
        CoverFetchFailure.pageUnreachable => '拿不到页面',
        CoverFetchFailure.pageNoImage => '页面没有配图',
        CoverFetchFailure.imageRejected => '图片不可用',
      };
}

/// 一次封面抓取的结果：要么拿到地址，要么带原因失败（**永远不抛**）。
@immutable
class CoverFetchResult {
  final String? coverUrl;
  final CoverFetchFailure? failure;

  /// 人话补充（日志/调试用；不显示给用户）
  final String detail;

  const CoverFetchResult.found(String this.coverUrl)
      : failure = null,
        detail = '';

  const CoverFetchResult.failed(CoverFetchFailure this.failure, this.detail)
      : coverUrl = null;

  bool get ok => usableMaterialCoverUrl(coverUrl);
}

/// 抓一张封面的实现（生产默认 [defaultMaterialCoverFetcher]：抓文章页 HTML 取 og:image）。
typedef MaterialCoverFetcher = Future<CoverFetchResult> Function(String url);

/// 把封面写回材料的实现（生产默认 [DatabaseService.setMaterialCover]）。
typedef MaterialCoverWriter = Future<bool> Function(
  int materialId,
  String coverUrl,
);

/// 失败表里的一条记录。
@immutable
class CoverFailureEntry {
  final DateTime at;
  final CoverFetchFailure failure;

  const CoverFailureEntry({required this.at, required this.failure});

  /// 这条记录在 [now] 时刻是否还在冷却期（= 现在不该再试）。
  bool inCooldown(DateTime now) => now.difference(at) < failure.retryAfter;
}

/// 「继续读」等入口的**老数据补抓封面**。
///
/// 背景（用户 12-13 / 12-14 两次反馈："首页的'继续读'没有了原来的材料爬图功能"、
/// "依然没有显示爬取的图片封面"）：v2.11 起导入时会抓 `og:image` 存进
/// `materials.cover_url`，但**老数据没有这一列的值**，于是首页卡片只有排版封面。
///
/// 这里的口径（v2.38 修正 v2.37 的三个坑）：
/// 1. 已有合法封面 → 直接返回，**不联网**；
/// 2. 没有 URL 的材料（粘贴/图片 OCR）→ 抓不到，返回 null；
/// 3. 失败表**带原因 + 冷却期**：拿不到页面 / 图不可用 → 24h 后可重试；
///    只有"页面没有配图"才长期记住（30 天）；
/// 4. 抓取失败/超时/非 http(s) → 记失败表、返回 null，**绝不抛**；
/// 5. 成功 → 写回 DB（[DatabaseService.setMaterialCover]），返回地址给界面原地换上。
class MaterialCoverBackfill {
  MaterialCoverBackfill._();

  /// 本进程内正在补抓的材料 id（防止同一页多次 rebuild 触发重复抓取）。
  static final Set<int> _inFlight = <int>{};

  /// 单条材料的封面：有就返回、没有就试着补抓一次。
  ///
  /// [storedCoverUrl] 是数据库里已有的值；[url] 是材料原文地址（空 = 无法补抓）。
  /// 所有参数都可注入，便于单测不联网、不写库。
  static Future<String?> ensureCover({
    required int materialId,
    String? storedCoverUrl,
    required String url,
    MaterialCoverFetcher? fetch,
    MaterialCoverWriter? write,
    Duration timeout = kMaterialCoverFetchTimeout,
    DateTime? now,
  }) async {
    if (usableMaterialCoverUrl(storedCoverUrl)) {
      return storedCoverUrl!.trim();
    }
    final pageUrl = url.trim();
    if (materialId <= 0 || !usableMaterialCoverUrl(pageUrl)) return null;
    if (!shouldAttempt(materialId, now: now)) return null;
    if (!_inFlight.add(materialId)) return null;
    try {
      CoverFetchResult result;
      try {
        result = await (fetch ?? defaultMaterialCoverFetcher)(
          pageUrl,
        ).timeout(timeout);
      } catch (e) {
        // 超时/断网/解析崩了：都只是"这次没图"，用户看的排版封面本来就能用
        debugPrint('ReadFlow 补抓封面失败($materialId): $e');
        result = CoverFetchResult.failed(
          CoverFetchFailure.pageUnreachable,
          '$e',
        );
      }
      if (!result.ok) {
        await markCoverFetchFailed(
          materialId,
          reason: result.failure ?? CoverFetchFailure.pageUnreachable,
          now: now,
        );
        return null;
      }
      final cover = result.coverUrl!.trim();
      final writer = write ?? DatabaseService.setMaterialCover;
      final saved = await writer(materialId, cover);
      if (!saved) {
        // 写库失败也算"这次没成"：记失败表，避免每次进页面都白抓一遍
        await markCoverFetchFailed(
          materialId,
          reason: CoverFetchFailure.pageUnreachable,
          now: now,
        );
        return null;
      }
      await clearCoverFetchFailed(materialId);
      return cover;
    } finally {
      _inFlight.remove(materialId);
    }
  }

  /// 这条材料现在该不该补抓（纯判断，不联网、不写库）。
  ///
  /// 给界面用：不关心技术细节，只想知道"这条要不要补"。
  static bool shouldBackfill({
    required int materialId,
    String? storedCoverUrl,
    required String url,
    DateTime? now,
  }) {
    if (materialId <= 0) return false;
    if (usableMaterialCoverUrl(storedCoverUrl)) return false;
    if (!usableMaterialCoverUrl(url.trim())) return false;
    return shouldAttempt(materialId, now: now);
  }

  /// 失败表里这条是否还在冷却期（true = 现在别试）。
  static bool shouldSkip(int materialId, {DateTime? now}) =>
      !shouldAttempt(materialId, now: now);

  /// 失败表里这条记录的详情（测试/诊断用）。
  static CoverFailureEntry? failureOf(int materialId) =>
      failedLedger()[materialId];

  /// 现在能不能试：没有失败记录 → 能；有记录但已过冷却期 → 能。
  static bool shouldAttempt(int materialId, {DateTime? now}) {
    final entry = failedLedger()[materialId];
    if (entry == null) return true;
    return !entry.inCooldown(now ?? DateTime.now());
  }

  /// 失败表（materialId → 记录）。
  static Map<int, CoverFailureEntry> failedLedger() {
    final box = materialLedgerBox();
    if (box == null) return <int, CoverFailureEntry>{};
    try {
      return parseCoverFailureLedger(box.get(kMaterialCoverFailedKey));
    } catch (e) {
      debugPrint('ReadFlow 读取封面失败表失败(按空处理): $e');
      return <int, CoverFailureEntry>{};
    }
  }

  /// 这条材料是不是**正在冷却**（旧名兼容：v2.37 用 `coverFetchFailed` 表示"试过"）。
  static bool coverFetchFailed(int materialId) => shouldSkip(materialId);

  /// 记一条失败（覆盖同一条的旧记录；超出上限丢最旧）。
  static Future<void> markCoverFetchFailed(
    int materialId, {
    CoverFetchFailure reason = CoverFetchFailure.pageUnreachable,
    DateTime? now,
  }) async {
    if (materialId <= 0) return;
    final ledger = failedLedger()
      ..[materialId] = CoverFailureEntry(
        at: now ?? DateTime.now(),
        failure: reason,
      );
    await _writeLedger(ledger);
  }

  /// 抓到了就把它从失败表里划掉（用户下次换网络也许能抓到）。
  static Future<void> clearCoverFetchFailed(int materialId) async {
    final ledger = failedLedger();
    if (ledger.remove(materialId) == null) return;
    await _writeLedger(ledger);
  }

  /// 统一写回（封顶 + 序列化），写失败不抛。
  static Future<void> _writeLedger(Map<int, CoverFailureEntry> ledger) async {
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      final capped = capCoverFailureLedger(ledger);
      await box.put(
        kMaterialCoverFailedKey,
        <String, Object?>{
          for (final e in capped.entries)
            '${e.key}': <String, Object?>{
              'at': e.value.at.millisecondsSinceEpoch,
              'reason': e.value.failure.name,
            },
        },
      );
    } catch (e) {
      debugPrint('ReadFlow 写封面失败表失败: $e');
    }
  }

  /// 测试专用：清掉失败表，别让它串到下一个用例。
  static Future<void> clearAllForTest() async {
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      await box.delete(kMaterialCoverFailedKey);
    } catch (e) {
      debugPrint('ReadFlow 清理封面失败表测试数据失败: $e');
    }
  }
}

/// 生产环境的封面抓法：**抓文章页 HTML 里的 og:image**（不是 feed 里那张）。
///
/// 为什么不再复用 `MaterialSourceService.fetchAnyUrl`（v2.37 用的就是它，结果没生效）：
/// 那条链路是"抓正文"——它有自己的正文质量闸门（<120 字/购买页/导航页直接
/// **抛异常**），很多正常文章页因为正文抽取失败被拒，但页面里的 `og:image`
/// 明明存在，于是补抓永远失败、封面永远不出现。这里只做"取网页里那张图"，
/// 与正文能不能读无关。
Future<CoverFetchResult> defaultMaterialCoverFetcher(String url) async {
  final pageUrl = url.trim();
  if (!usableMaterialCoverUrl(pageUrl)) {
    return const CoverFetchResult.failed(
      CoverFetchFailure.imageRejected,
      '不是 http(s) 地址',
    );
  }
  String html;
  String baseUrl = pageUrl;
  try {
    final resp = await MaterialSourceService.dio.get<String>(
      pageUrl,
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
        sendTimeout: kMaterialCoverFetchTimeout,
        receiveTimeout: kMaterialCoverFetchTimeout,
        // 3xx 由 dio 自己跟随；非 2xx 只当"拿不到页面"，不当异常
        validateStatus: (s) => s != null && s >= 200 && s < 300,
      ),
    );
    html = resp.data ?? '';
    final finalUri = resp.realUri.toString();
    if (finalUri.startsWith('http')) baseUrl = finalUri;
  } catch (e) {
    return CoverFetchResult.failed(CoverFetchFailure.pageUnreachable, '$e');
  }
  if (html.trim().isEmpty) {
    return const CoverFetchResult.failed(
      CoverFetchFailure.pageUnreachable,
      '页面返回空内容',
    );
  }
  // 复用仓库里唯一一份 og:image 解析（认 property=、补相对路径、NPR CDN 拆包）
  var cover = MaterialSourceService.articleCoverUrl(html, baseUrl);
  // 公版书页面的「官方封面」是现成的、无 404 风险的兜底（HTML 里未必有 og:image）
  if (cover == null || cover.trim().isEmpty) {
    final bookId = MaterialSourceService.gutenbergIdOf(baseUrl) ??
        MaterialSourceService.gutenbergIdOf(pageUrl);
    if (bookId != null) {
      cover = MaterialSourceService.gutenbergCoverUrlOf('$bookId');
    }
  }
  if (cover == null || cover.trim().isEmpty) {
    return const CoverFetchResult.failed(
      CoverFetchFailure.pageNoImage,
      '页面里没有 og:image / twitter:image / 正文首图',
    );
  }
  return validateMaterialCoverImage(cover.trim());
}

/// 校验"这张图真的可以当封面"（纯 HTTP 行为，不解析图片内容）。
///
/// 只认 http(s)；能拿到 `content-type` 就必须是 `image/*`；体积超过
/// [kMaxMaterialCoverBytes] 也不要（列表缩略图不值得解码一张巨图）。
///
/// ⚠️ 故意**宽松**的两种情形：HEAD 被站点拒绝（405/超时）或响应里没有
/// content-type —— 这时既不否定也不盲信，交给 `MaterialCover` 的
/// `errorBuilder` 兜底（加载失败就露出排版封面，不会出现破图）。
Future<CoverFetchResult> validateMaterialCoverImage(String url) async {
  if (!usableMaterialCoverUrl(url)) {
    return const CoverFetchResult.failed(
      CoverFetchFailure.imageRejected,
      '不是 http(s) 地址',
    );
  }
  Response<void>? head;
  try {
    head = await MaterialSourceService.dio.head<void>(
      url,
      options: Options(
        followRedirects: true,
        maxRedirects: 5,
        headers: <String, String>{
          'User-Agent': kCoverFetchUserAgent,
          'Accept': 'image/*,*/*;q=0.8',
        },
        sendTimeout: kMaterialCoverFetchTimeout,
        receiveTimeout: kMaterialCoverFetchTimeout,
        validateStatus: (s) => s != null && s >= 200 && s < 400,
      ),
    );
  } catch (e) {
    debugPrint('ReadFlow 封面 HEAD 校验失败(不否定这张图): $e');
    return CoverFetchResult.found(url);
  }
  final headers = head.headers;
  final type = (headers.value(Headers.contentTypeHeader) ?? '')
      .toLowerCase()
      .trim();
  final length =
      int.tryParse((headers.value(Headers.contentLengthHeader) ?? '').trim()) ??
          -1;
  if (type.isNotEmpty && !type.startsWith('image/')) {
    return CoverFetchResult.failed(
      CoverFetchFailure.imageRejected,
      'content-type=$type',
    );
  }
  if (length > kMaxMaterialCoverBytes) {
    return CoverFetchResult.failed(
      CoverFetchFailure.imageRejected,
      'content-length=$length',
    );
  }
  return CoverFetchResult.found(url);
}

/// 容错解析失败表（纯函数）：坏值跳过；旧格式（int）当"拿不到页面"。
Map<int, CoverFailureEntry> parseCoverFailureLedger(Object? raw) {
  final out = <int, CoverFailureEntry>{};
  if (raw is! Map) return out;
  raw.forEach((key, value) {
    final id = key is int ? key : int.tryParse('$key'.trim());
    if (id == null || id <= 0) return;
    if (value is Map) {
      final at = value['at'];
      final ts = at is int
          ? at
          : (at is num
                ? at.toInt()
                : int.tryParse('${at ?? ''}'.trim()));
      if (ts == null) return;
      out[id] = CoverFailureEntry(
        at: DateTime.fromMillisecondsSinceEpoch(ts),
        failure: _failureByName('${value['reason'] ?? ''}'),
      );
      return;
    }
    // v2.37 的旧格式：value 就是时间戳（int / 数字字符串）
    final ts = value is int
        ? value
        : (value is num
              ? value.toInt()
              : int.tryParse('${value ?? ''}'.trim()));
    if (ts == null) return;
    out[id] = CoverFailureEntry(
      at: DateTime.fromMillisecondsSinceEpoch(ts),
      // 原因不明 → 按"拿不到页面"处理（24h 后可重试，宁可再试也别永久拉黑）
      failure: CoverFetchFailure.pageUnreachable,
    );
  });
  return out;
}

CoverFetchFailure _failureByName(String name) {
  for (final f in CoverFetchFailure.values) {
    if (f.name == name) return f;
  }
  return CoverFetchFailure.pageUnreachable;
}

/// 失败表封顶（纯函数）：超过 [max] 条时丢最旧的。
Map<int, CoverFailureEntry> capCoverFailureLedger(
  Map<int, CoverFailureEntry> ledger, {
  int max = kMaterialCoverFailedMax,
}) {
  if (max <= 0) return <int, CoverFailureEntry>{};
  if (ledger.length <= max) return Map<int, CoverFailureEntry>.of(ledger);
  final entries = ledger.entries.toList()
    ..sort((a, b) {
      final byTime = a.value.at.compareTo(b.value.at);
      return byTime != 0 ? byTime : a.key.compareTo(b.key);
    });
  return <int, CoverFailureEntry>{
    for (final e in entries.sublist(entries.length - max)) e.key: e.value,
  };
}
