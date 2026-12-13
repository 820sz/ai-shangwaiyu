# BRIEF · 输入域（v2.37）：材料中心不再"死材料" + 继续读封面抓图

> 执行者：输入域子代理。开工前先读 `docs/05-2026-12_整理/PLAN-v2.37-2026-12-13.md`。
> 用户原话：「材料中心死材料，一直没有更新，推荐的每天都是那几个，而且用户也没法删去或者点不感兴趣；
> 首页的'继续读'没有了原来的材料爬图功能」。

## B4-1 材料中心：能"不感兴趣"、能"换一批"、不再天天同几篇

现状（Lead 已查）：发现/频道页的推荐来自 `lib/services/material_discover*.dart` +
频道预设，结果会缓存进 Hive；**没有隐藏账本、没有换一批**，所以同一批条目天天出。

### 要做的
1. **不感兴趣**：单条推荐卡加入口（右上角 `...` 或长按 >「不感兴趣」），
   写入 Hive `material_hidden_ids`（`Map<String,int>`，value=时间戳，上限 300，超出丢最旧）；
   发现页/频道页的推荐列表**过滤掉已隐藏**；不感兴趣后立刻从当前列表消失（setState，不重进页面）。
2. **换一批**：发现页顶部加「换一批」按钮 —— 绕开本地缓存重新取，
   **排除已隐藏 + 排除本次会话已展示过的 id**；如果没有可换的就如实提示
   「暂时没有更多新推荐（已经看完全部 N 条）」，不要假刷新。
3. **不再天天同几篇**：首屏推荐做**按天轮换**：用 `当天日期` 作种子对候选做稳定洗牌
   （同一天内顺序稳定、跨天变化），并把"上次首屏 3 条"记下来，本次优先给不同的。
   纯函数实现（可单测），不要靠随机数（否则每次进页面都变，用户会觉得乱）。
4. **可逆**：设置或材料中心底部给「恢复已隐藏的材料（N 条）」，一键清空账本。
5. **测试**（行为测试，不是数字符串）：点不感兴趣 → 卡片消失 → 重进页面仍不出现 →
   恢复后重新出现 → 换一批确实换了（用固定假候选注入，不联网）。

## B4-2 「继续读」卡片要真实封面（材料爬图）

现状：`lib/screens/input/input_home.dart` 用
`MaterialCover(imageUrl: item.coverUrl)`，所以**有 coverUrl 就会显示图**；
用户看到的是排版占位封面 = `coverUrl` 为空。

### 要做的
1. 查清导入链路（`material_import*` / `material_source*` / `material_cover*`）：
   - 导入网页/链接时，有没有抓 `og:image` / `<img>` 首图并写进 materials 的 cover 列？
   - 若没有（或只有某些来源有）→ **在导入时补抓**：解析 `og:image` 优先，
     其次正文第一张 ≥ 一定尺寸的 `<img>`；失败就留空（**不要抛异常、不要卡导入**）。
2. **老数据按需补抓**：进「继续读」的材料若没有 coverUrl，
   在后台抓一次并回写 DB（同一材料只试一次，失败记入 Hive 防重复尝试，
   如 `material_cover_failed`）；界面先显示排版封面，抓到后原地替换。
3. **图片内容合法**：只允许 http(s)；下载体积上限（如 2MB）；
   失败/超时/非图片 → 保持排版封面（现状已可用），绝不显示破图。
4. 测试：有 coverUrl 渲染图片；无 coverUrl 渲染排版封面；
   抓取失败不抛异常且不会无限重试；`og:image` 解析是纯函数（单测覆盖相对路径/协议相对/无图）。

## 你独占的文件范围

- `lib/services/material_*.dart`（发现/导入/封面/库）
- `lib/screens/input/material_center_screen.dart`、`material_discover*`、`material_channel_screen.dart`
- `lib/screens/input/input_home.dart` 里**只动「继续读」卡片的封面与推荐数据接入**（别改 tab/入口结构）
- 你新建的 test 文件

**只读不改**：`lib/widgets/rf/**`、`lib/config/**`、`lib/services/database.dart`、
`lib/services/listening/**`、`lib/screens/output/**`、`pubspec.yaml`。
要改共享文件先告诉 Lead。

## 死磕纪律

- 不新增依赖；不改 DB schema（新增列要问 Lead）；不 commit；
- 所有 flutter 命令走 `tool/lockrun.sh`，analyze 0 error/0 warning；
- widget 测试里真实 I/O 一律 `tester.runAsync`；`tearDownAll` 不 await `Hive.close()`；
- 命令一律包 `timeout`（曾有一次测试挂死 30 分钟）；
- 测试要**照用户操作顺序**（点进去、点了什么、看到什么），不要只断言代码里有某个字符串。

## 回报

改动/新增文件、测试命令与结果、没做到的部分、需要 Lead 改的共享文件。做完停下不要 commit。
