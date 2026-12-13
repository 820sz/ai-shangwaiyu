# BRIEF · 输入域 bug 修复（v2.38）

> 用户 2026-12-14 真机反馈（含截图）。读完先看 `docs/05-2026-12_整理/DESIGN-PITFALLS.md`。

## 1 「继续读」还是没显示封面图（上一版补抓没生效）

用户原话：「输入界面的"继续读"依然没有显示爬取的图片封面」。

排查方向（按顺序）：
1. `MaterialCover` 真的拿到 `imageUrl` 了吗？上一版是"有 cover_url 才显示"，
   但**用户那篇材料的 cover_url 可能一直为空** → 要看补抓是否真的跑过：
   补抓失败会记 `material_cover_failed`，**同一个材料只试一次** → 第一次失败后永远不会再试。
   → 修：失败表加**过期时间**（如 24h 后可重试），并且失败原因分「拿不到页面 / 页面没有 og:image / 下载失败」，
   只有"页面没有图"才可长期记住。
2. 补抓时机：现在只在 `input_home._loadShelf` 里跑，且最多 3 篇；用户那篇可能不在前 3 条。
   → 修：「继续读」那一篇**必须优先补抓**（它就是用户最可能点开的那篇）。
3. 抓取实现：确认抓的是**文章页面 HTML 里的 og:image**，而不是 feed 里的图；
   很多站点反爬 → 带上正常 UA；跟随重定向；12s 超时；只接受 http(s) 且 content-type 是 image。
4. 抓到后必须**原地换图**（`setState` + override），不能等用户重进。

验收（行为测试）：给一篇 cover_url 为空、但页面含 og:image 的假材料 →
进首页 → 断言最终 `MaterialCover.imageUrl` 非空、且失败表里没有它。

## 2 「继续读」的材料不会换、也不能自己换

用户原话：「这个"继续读"的材料好像不会换？也不支持用户自己编辑换」。

要做：
1. **能自己换**：「继续读」卡片右侧/长按给「换一篇」——从"最近读过的材料"里挑一篇
   （排除当前这篇），换了以后首页 Hero 立刻显示新的那篇；选择结果落 Hive
   （如 `reading_resume_pin`：materialId 或 null=自动）。
2. **自动换**：`reading_resume_pin` 为空时，按"最近在读"自动选——
   但**不能永远卡在同一篇**：如果这篇连续 N 天（如 7 天）没有新进度，就顺延到下一篇有进度的；
   都没有进度就保持最后一篇（不要显示空卡）。
3. 卡片上说明当前是"自动"还是"手动指定"，并能一键回到自动。

验收：换一篇 → 立刻生效 + 重进保持；清掉 pin → 回到自动规则；7 天没进度会顺延（纯函数单测）。

## 3 「材料中心」的「开始」按钮轻微截断

用户截图：今日精读卡底部主按钮「开始」文字的圆角/文字被裁了一点。
- 检查按钮高度与 `RfPrimaryButton` 的最小高度、卡片底部 padding、以及 SafeArea 叠加；
- 修完出**真实渲染图**（浅+深）确认文字完整、圆角不缺。

## 纪律

- 你独占：`lib/screens/input/input_home.dart`、`material_center_screen.dart`、
  `material_hub/**`、`lib/services/material_cover_backfill.dart`、`material_hide_ledger.dart`、你新建的 test。
- 只读不改：`lib/widgets/rf/**`（按钮有 bug 就报给 Lead）、`lib/config/**`、`database.dart`、`pubspec.yaml`。
- 不新增依赖、不改 DB schema、不 commit；命令走 `tool/lockrun.sh` 且**包 timeout**；
  analyze 0 error/0 warning；widget 测试真实 I/O 用 `tester.runAsync`。
