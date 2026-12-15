# BRIEF · 听力材料封面抓取（v2.39.0）

> 执行者：`b4-listen`（听力熟手）。不 commit；Lead 集成 / 验证 / 构建 / 发布。
> 先读：`docs/05-2026-12_整理/HANDOVER-2026-12-16.md` → `PLAN-v2.39-2026-12-16.md` →
> `DESIGN-PITFALLS.md`（T7/T8 就是你上一轮踩过的封面坑）→ 上轮 `BRIEF-v238-listening.md`（你写的听力五修，别回退）。

## 0 用户原话（2026-12-16）

> 「④ 听力材料有封面时也要让 AI 爬取（复用 material_cover_backfill 的 og:image 抓取思路）」

交接里的口径：**听力材料封面目前只有 RSS 的 `imageUrl`，没有就回落耳机图标**；现在要让听力也像阅读材料一样
**按单集页面抓 `og:image`**，抓到就落缓存 / 显示，抓不到才回落耳机图标。RSS 已经带了可用封面就直接用（不重复联网）。

## 1 现状（已核过，别重查）

- `ListeningEpisode.imageUrl`：来自 RSS 条目（`listening_catalog.dart` 的 `fromFeedItem` ← `FeedItem.imageUrl`）；很多源/单集没有。
- 播放页 `lib/screens/input/listening/listening_player_screen.dart` 的 `_cover(V4Skin s)`（约 711 行）：
  只认 `_episode.imageUrl`（`http` 开头才 `Image.network`），否则耳机图标 `fallback`（148×148 圆角 20）。
- 单集列表（`listening_source_sheet.dart` 的 `RfListRow`）与源列表只有图标；**不要求**改列表视觉，重点在播放页封面。
- 现成抓取件：`lib/services/material_cover_backfill.dart` 的
  `defaultMaterialCoverFetcher(String url)`：浏览器 UA、跟随重定向、12s 超时、解析 `og:image`/`twitter:image`/正文首图、
  HEAD 校验 `http(s)` + `content-type: image` + 体积上限 → 返回 `CoverFetchResult{coverUrl|failure, detail}`，
  **永不抛**；失败原因枚举 `CoverFetchFailure { pageUnreachable, pageNoImage, imageRejected }` 自带冷却期
  （`retryAfter`：临时失败 24h，页面无图 30 天）。`usableMaterialCoverUrl(url)` 也在那。
  → **直接 import 复用**，不要复制一份 og:image 解析（T7：别用抓正文的服务抓图；仓库唯一一份 og:image 解析在 `material_source.dart` 里被它调用）。

## 2 你独占的文件

- `lib/services/listening/**`（建议新建 `listening_cover.dart` + 在现有 store 旁落缓存；可拆 `listening_cover_cache.dart`）
- `lib/screens/input/listening/**`（播放页 `_cover`、可选的集列表/源弹层封面展示）
- 相关 test：`test/listening_*`（新增 + 更新；你上轮的测试别删有价值覆盖）
- 渲染图：`docs/ui-preview/real/v239-listening-cover-{light,dark}.png`（播放页有自绘/占位封面时的真实渲染，浅+深）

**只读不改**：`lib/services/material_cover_backfill.dart`（只 import；确实需要抽公共件 → 发消息给 Lead）、
`lib/widgets/rf/**`、`lib/config/**`、`pubspec.yaml`、`lib/services/voice/**`、`listening_catalog.dart` 里
`fromFeedItem` 的既有语义（可加字段但别破 `toMap/fromMap` 兼容）。不 commit、不改版本号。

## 3 要做的事

### A. 新服务：听力封面解析 + 缓存（`lib/services/listening/listening_cover.dart`）

接口建议（名字可微调，但测试面要清楚）：

```dart
typedef ListeningCoverFetcher = Future<CoverFetchResult> Function(String pageUrl);

class ListeningCoverService {
  // 纯/可注入：resolve(episode) → 可用封面 url 或 null（不抛、不阻塞太久）
  static Future<String?> resolve(
    ListeningEpisode ep, {
    ListeningCoverFetcher? fetch,
    DateTime? now,
    Duration timeout = const Duration(seconds: 12),
  });
}
```

规则（与 `MaterialCoverBackfill` 同口径）：
1. **缓存优先**：`ep.imageUrl` 可用（`usableMaterialCoverUrl`）→ 直接返回（不联网）；
2. 命中 Hive 成功缓存（按 `episode.id`）且未过期 → 直接返回（不联网）；建议成功缓存 30 天过期（封面 URL 可能换，且减少长期脏数据）；
3. 命中失败缓存且在冷却期内 → 返回 null（**不重试**，避免每次进播放页都等 12s）；冷却期用 `CoverFetchFailure.retryAfter` 或等价口径
   （临时失败 24h、页面无图 30 天），缓存条目存 `{at, reason}`（T8：不能一次失败永久拉黑）；
4. 需要抓时：抓 `ep.link`（**不是音频地址**；`link` 为空/非 http → 直接 null，不抓）；
   调注入的 `fetch ?? defaultMaterialCoverFetcher`，外层再 `.timeout(timeout)` 兜底；异常/超时都当 `pageUnreachable`；
5. 成功 → 写成功缓存（按 `episode.id`，存 url + at，封顶容量如 300 条，超出丢最旧）；失败 → 写失败缓存（`{at, reason}`）；
6. **绝不抛**，返回 `String?`。
7. 缓存落 Hive settings box（key 如 `listening_cover_cache`；结构/脏数据容错，坏值当没有；测试用 `clearAllForTest` 之类的口子）。
   注意：`episode.id` 可能很长（guid），做 key 时哈希/截断（参考 `listening_*` 现有 Hive key 做法），别把整条 guid 当 key 撑爆。
8. 同一集并发两次 resolve 不要发两次请求（进程内 `_inFlight` 集合，参考 `MaterialCoverBackfill._inFlight`）。

### B. 播放页：封面原地出现（不阻塞播放）

- `listening_player_screen.dart`：进页面 / 切集时调 `ListeningCoverService.resolve(_episode)`（在 `initState` / `_switchTo` 的合适位置，
  **不 await 阻塞 `_open()` 播放链路**）；拿到结果后 `setState` 更新 `_coverUrl`（注意切集后旧结果不能盖新集：按 `episode.id`/epoch 判断）；
- 封面解析顺序：`_episode.imageUrl`（RSS 可用）→ 已解析缓存/抓取结果 → 耳机图标 fallback；
- 抓取中显示 fallback/占位即可（不能转圈卡住）；`Image.network` 保持 `errorBuilder` 回落 fallback；尺寸/圆角/布局别改坏（148×148、r20）；
- 可用 `episode.link` 没封面时的封面占位仍保持现有渐变 + 耳机图标，别把页面撑高；
- 可选（有余力再做，不强制）：`我的收藏`/单集列表有缓存封面时显示小缩略图 —— 但 **不要改 `lib/widgets/rf/**`**；
  若 RfListRow 不支持 leading 图片，就只做播放页，别为这个硬改公共组件。
- 退出/切集时若有未完成的抓取：不要 `setState after dispose`（`mounted` 判断 + epoch）。

### C. 行为测试（照用户操作顺序，不写静态字符串守门）

1. **纯服务（注入假 fetcher / 假时间，不连网）**：
   - 无 RSS 图 + 假 fetcher 返回 `found('https://img/x.jpg')` → `resolve` 返回该 url；再次 resolve **不再调用 fetcher**（缓存命中）；
   - RSS 已有可用 `imageUrl` → 不调用 fetcher；
   - 假 fetcher 返回 `failed(pageNoImage)` → 返回 null + 缓存失败；冷却期内再 resolve 不调用 fetcher；冷却期后（假时间 + 31 天）会再试；
   - `pageUnreachable` 24h 后可重试（假时间 + 25h）；
   - fetcher 抛异常/超时 → 返回 null、不抛、记失败；
   - `link` 为空/非 http → 直接 null、不调用 fetcher；
   - 缓存脏数据（非 map/坏值）→ 当没有、不抛；容量封顶（如写 301 条 → 丢最旧）。
2. **播放页行为（widget 测试）**：
   - 用注入的假解析器/假 fetcher（如果直接构造页面，加可选注入参数，默认走真实服务）或预置 Hive 缓存 url：
     进播放页 → 封面区域最终出现 `Image.network`/封面（断言关键 key 或 fallback 消失），且播放状态机（v2.38 的"已播放就是暂停图标"）不回退；
   - 无封面且抓取失败 → 仍是耳机 fallback、`takeException()` 为空；
   - 切集：上一集的封面结果不覆盖新集（如果做了 epoch 判断，写测试钉住）。
3. 渲染图：播放页在有封面（预置缓存/假网络图可能加载不到 → 用本地假图或直接渲染 `_cover` 的 fallback/封面状态？
   按你上轮渲染测试的做法，能真实加载本地图片文件最好；最低要求：出 `v239-listening-cover-light/dark.png` 证明布局没坏、封面位正常）并 `read_image` 亲眼看。

## 4 验收

- [ ] `analyze --no-pub lib`：**0 error / 0 warning**。
- [ ] 定向测试全绿：`listening_*`（原有 + 新增）；命令走 `tool/lockrun.sh` 且包 `timeout 900`。
- [ ] 行为测试覆盖：缓存命中不联网 / 失败冷却 24h 与 30 天 / 并发不重复抓 / link 为空不抓 / 播放页封面出现且不阻塞播放 / 切集不串封面。
- [ ] 新文件 ≤ 20,000 字节；不新增依赖；不改 DB schema；不 commit。
- [ ] 渲染图浅+深 `read_image` 看过。

## 5 命令备忘

```powershell
& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && timeout 600 tool/lockrun.sh analyze --no-pub lib"
& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && timeout 900 tool/lockrun.sh test test/listening_cover_test.dart --no-pub --timeout 180s"
```

- 真实 I/O（Hive / DB）一律 `tester.runAsync`；`tearDownAll` 不 await `Hive.close()`；重异步页面一个用例一个文件（T6）。
- 改文件前 `git status`，别覆盖别人文件；别动 Lead 的文档 / PLAN。

## 6 回报格式（做完停下等 Lead 集成）

1. 改动/新增文件清单；
2. 新增测试 + 完整命令 + 结果摘要；
3. 渲染图路径 + 你 `read_image` 看到的问题与修正；
4. 没做到 / 需要 Lead 改共享文件的地方。
