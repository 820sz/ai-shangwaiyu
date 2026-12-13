# BRIEF · 听力域 bug 修复（v2.38）

> 用户 2026-12-14 真机反馈（截图：TED 播放页转圈 + 已缓冲 1:05）。
> 动前先读 `docs/05-2026-12_整理/DESIGN-PITFALLS.md`。

## 1 播放按钮一直转圈（明明已经在播）

截图证据：进度 00:09 / 17:49、已缓冲 01:05、中央按钮是**转圈**而不是播放/暂停图标。

根因方向：`listening_player_screen` 的 `_loading` 只在 `_open()` 的 finally 里复位，
而 `probe + setUrl` 之后 just_audio 还有一段 buffering；现在的状态映射把 `loading` 与
`buffering` 混在一起，只要 `buffering` 为真就画转圈，**即使 `playing` 已为真**。

要做的：
1. 状态机明确三态：`未开始 / 连接中 / 播放中`（+ 独立的 `暂停`），
   **`playing == true` 时中央按钮必须是暂停图标**，buffering 只在进度条旁用小字"缓冲中"；
2. `_loading` 只用于"探测 + setUrl"这一段（首播），播起来就永不回到 loading；
3. `PositionStream`/`PlayerState` 的订阅在切集时正确取消，避免上一集的状态覆盖这一集；
4. 行为测试：注入一个"立刻 playing + buffering=true"的假播放器 →
   断言中央是**暂停图标**、且不显示转圈；再注入"未开始"→ 显示播放图标。

## 2 刷新没用（还是那些材料）

- 频道页刷新要**绕过本地快照 + 绕开源站缓存**：`ListeningCatalog.fetch(forceRefresh: true)`，
  并且刷新后**排除本次会话已展示过的集**（换一批），不是把同一批重新排一遍；
- 换不到时如实说"这一源暂时没有新的一集"，不要假装刷新成功；
- 加载态要给可见反馈（下拉刷新 + 顶部细进度条），并在失败时保留旧列表。

## 3 「部分板块一直打不开」→ 优先展示能打开的

预置源里有几个是长期打不开的（BBC/VOA/TED 在部分网络下）。用户要求：
「打不开就要优先提高能打开的」。

要做的：
1. **源可达性探测 + 记忆**：进入听力首页时对 6 个预置源各做一次轻量探测（HEAD/小 Range，
   并发、各 6s 超时、结果缓存 24h 到 Hive `listening_source_reachable`）；
2. **排序**：能打开的源排前面，打不开的折叠进「可能打不开的源（展开）」一节，
   **不删除**（用户网络可能变化）；
3. **单集层面**：列表里对已知坏域名的集仍是"可能打不开"小标；
4. **不要用探测阻塞首屏**：先渲染列表，探测结果回来了再重排（避免又慢又空）。

## 4 简介要「先中文、再英文」，并支持**流式**输出听力原文全文

用户原话：「听力内容简介要支持中文呈现再呈现英文，且支持流式输出听力原文全文」。

1. **简介区**：默认显示**中文导读**（让用户先知道这集讲什么），下面可展开英文原文简介；
   中文导读用 `DeepseekApiService` 生成并缓存（Hive `listening_summary_cn`，按 episode id）；
   生成中给骨架/逐块流式显示，**不要整块空白**；
2. **原文全文**：新增「看原文（AI 转写/生成）」——因播客没有字幕文件，
   说明清楚是 **AI 根据简介扩写的学习文本**（不许声称是逐字稿），
   **必须流式显示**（`completeStream`/SSE 逐段追加），可边出边读；
3. 流式过程中可取消（返回上一页要真的停）。

## 5 AI 朗读退出页面后还在读（必须打断）

- `listening_player_screen.dispose()` 里没有停 `VoiceService`：
  修成退出页面就 `await VoiceService.instance.stop()`（若该页正在 AI 朗读）；
- 同理，暂停/切集时也要停掉 AI 朗读；并且 AI 朗读与播放器**同一时刻只能有一个出声**；
- 行为测试：进入页面 → 点「让 AI 朗读」→ `pumpWidget` 换掉页面（模拟退出）→
  断言 fake voice player 收到了 stop。

## 纪律

- 你独占：`lib/services/listening/**`、`lib/screens/input/listening/**`、你新建的 test。
- 只读不改：`lib/widgets/rf/**`、`lib/config/**`、`lib/services/voice/**`（要改语音门面就报给 Lead）、
  `pubspec.yaml`、`input_home.dart`。
- 不新增依赖、不改 DB schema、不 commit；命令走 `tool/lockrun.sh` 且**包 timeout**；
  analyze 0 error/0 warning；widget 测试真实 I/O 用 `tester.runAsync`，
  `tearDownAll` 不 await `Hive.close()`（历史挂死点）。
