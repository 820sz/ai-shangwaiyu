# PLAN-v2.41-2026-12-17 · 真机反馈修复批（阅读器体检/深色/插图、方向找封面+AI 选材、找材料重做、去 slop、听力收尾）

> 基线：**v2.40.0+118**（tag `v2.40.0` / commit `a0d1cf7`；回填 docs 在 `2fbe0c5`；已发布、干净）。
> 用户 2026-12-16 23:33–00:05 发来 8 张真机截图 + 8 条反馈（原图归档 `docs/ui-preview/emu/v240-feedback/01…08`）。
> 目标版本 **v2.41.0+119**。用户要求：「工作流建好，合理启用智能体团队开工」「你自己跑个模拟机」「很多问题是没实机截图偷懒导致的」。
> **验收硬规矩：每个 UI 修复必须有模拟机真实截图对照；只有 widget 图不算过关。** 模拟机 = 现成 AVD `rigong_test`（android-36 google_apis x86_64，1080×2400@420dpi，已启动，`emulator-5554`）；发布 APK 仍是 arm64，模拟机装同代码的 x64 debug 包。
> 详细要求逐个见 `BRIEF-v241-*.md`（本文件只做总览/边界/节奏；有冲突以 brief + 用户原话为准）。

## 0 用户反馈 → 工作项

| # | 用户原话/截图 | 判定 | 归属 / brief |
|---|---|---|---|
| 1 | 图1/2 阅读排版错乱（栏目/导航/“一个单词一行”、`NASA+ Highlights` 等），要「点击转换阅读器加载时对原文进行审视」 | P0 所有入口打开阅读器都过内容体检；垃圾正文不硬读，如实拦截 + 重抓/原文兜底；重建短行/导航残渣 | W1 Lead · `BRIEF-v241-reader.md` |
| 2 | 「阅读器自带的黑色皮肤开启后…看不清……没吸取全局深色教训，一看没实机截图」 | P0 纸色 ≠ App 主题：图4 很可能是浅色 App + 纸面墨夜（或相反的纸白）把 `paperPalette` 的字色/强调色错取当前主题 token；8 组合过对比度 + 模拟机截 | W1 Lead · reader brief |
| 3 | 图3 按题材/按形式无封面（`Nature News & Comment`/`DeepSeek 搜索` 旧条目）；「好的东西为啥改歪」 | P0 旧 v2.39 快照 12h 内被 v2.40 新 UI 直接显示（无版本/校验）；快照失效 + 方向卡恢复明显真封面 + 抓图/缓存、`cover_url` 落库 | W2 b4-input · `BRIEF-v241-material-direction.md` |
| 4 | 图5 阅读设置「皮肤、纸张与字号存进本机设置…」、图8 自由写「没有字数要求，写一句也行」「手写稿/截图也行…」；以后别堆 slop 小字；更新内容说大白话 | P0 全 App 去 slop 小字：审/删自明操作说明、工程汇报、重复解释；保留安全/费用/隐私/错误/必要空态；写进 `DESIGN-PITFALLS`；RELEASE 用大白话 | W5 copy-auditor + Lead · `BRIEF-v241-copy-slop.md` |
| 5 | 图6「按我的情况找」标题还是英文、UI 很挤、不同材料之间没有分隔 | P0 按我的情况找：中文主标题+英文副题、去 `DeepSeek 搜索/覆盖率/C1/权威度/i+1/为什么推` 堆叠、卡片留白/分隔、可读推荐理由、浅/深/1.3 字号 | W3 b2-freewrite · `BRIEF-v241-find-need.md` |
| 6 | 图7「找材料」整体不够清爽 | P0 找材料入口重排：两条路清晰、不截断（`按我的情…`）、去小标签/重复统计/底部解释 | W3 b2-freewrite · find-need brief |
| 7 | 新需求：凡爬到封面的材料，阅读器正文开头按 **标题 → 插图 → 正文** 插入 | P1 reader 封面 hero（有 cover_url 显示、无图不占位；空 cover 静默补抓写回；新导入尤其方向 feed 图落库） | W1 Lead + W2 b4-input |
| 8 | 「把听力板块的需求继续做完」（AI 自动语音转写、列表/收藏缩略图、S3 慢网、rerun 时轴） | P1 列表/收藏/选集缩略图；无公开文稿时用已有 DeepSeek 官方 ASR 做 **AI 转写**（明确标 AI 转写、不冒充公开文稿、无 Key 不请求、费用/超限/取消/缓存有数）；封面下载超时/重试/取消/缓存；rerun 时长缩放 | W4 b4-listen · `BRIEF-v241-listening.md` |
| 9 | 「AI 搜索能力进一步增强，你提供的源只是其中之一；途径不可能穷尽；重要的是质量」 | P1 方向找 = 公开源基线 + **AI 全网选材**（已有官方搜索/抓取/质量评分，目录外文章也能进；质量/相关/可读正文优先，不限目录；官方搜索不静默扣费、无 Key 降级；旧目录源只是其中一路） | W2 b4-input · direction brief |
| — | 「工作流建好」+ 模拟机 | 计划/任务板/brief/owner/实截门槛；Lead 独占模拟机；每项 before→after 实截 + `read_image` 亲看；发布前逐条对照 | W6 Lead · `BRIEF-v241-qa-release.md` |

## 1 工作流与节奏

1. **计划/brief/任务板**：本文件 + 6 份 `BRIEF-v241-*.md`；team_task `task-7…12` 标 owner/写域/验收。
2. **并行开工（4 个执行 + 1 个审计）**：
   - **Lead**：模拟机 x64 debug 基线/实截；W1 阅读器（深色、内容体检、封面 hero、设置去 slop）；集成验证/发布。
   - **b4-input**：W2 方向页（旧快照失效、封面链路、AI 全网选材/质量排序、文档 `MATERIAL-DIRECTION-v241.md`）。
   - **b2-freewrite**：W3 找材料 + 按我的情况找（含本页 slop），先给 Lead 发方案/预览，再落生产。
   - **b4-listen**：W4 听力收尾（缩略图 → 封面健壮 → AI 转写 → rerun 测试）。
   - **copy-auditor（新）**：W5 全 App 去 slop 审计 + 无冲突屏幕安全删除 + 用户版更新说明大白话草稿。
3. **合流**：各 owner 渲染图/测试 → Lead 验收（必要时打回）；Lead 做集成批（analyze 0/0、定向测试、主题/文案闸门）。
4. **模拟机实截**：x64 debug 包 → `rigong_test` 真实页面 → `adb screencap` → 存 `docs/ui-preview/emu/v241/` → `read_image` 亲看；按 8 条逐条对照。没有实截的项不算完成；无 Key 的 AI 路径如实标「模拟机无 Key，注入测试/真机确认」。
5. **发布**：bump 2.41.0+119 → `RELEASE-2026-12-17-v2.41.0.md`（**大白话**）→ `HANDOVER-2026-12-17-v2.41.md` → arm64 build → aapt 2.41.0/119 + sha256 + 桌面换新删旧 + mapping → commit/tag/push → gh release → 回填 docs commit。

## 2 边界/共享契约（重要）

- **写域**（约）：
  - Lead：`lib/screens/input/material_reader_screen.dart`、`lib/widgets/reader_paper.dart`、`reader_sheets.dart`、新 `lib/services/material_content_review.dart`、`lib/widgets/waiting.dart`（如需）、reader 测试/渲染、emu 截图、发布文档。
  - b4-input：`material_direction_*`、`material_title_translation.dart`、`material_channel_screen.dart`、`lib/screens/input/widgets/material_direction_card.dart`、`material_channel.dart`、`material_cover_backfill.dart`、`material_discovery.dart`/`original_search.dart`/`deepseek_search.dart` 方向选材相关、相关 tests/renders/docs。
  - b2：`find_material_screen.dart`、`need_search_screen.dart`、`lib/widgets/material_result_list.dart`、`free_search_screen.dart`（只共用卡片兼容/必要 slop）、相关 tests/renders/plan。
  - b4-listen：`lib/services/listening/**`、`lib/screens/input/listening/**`、`lib/services/voice/asr_service.dart`（向后兼容扩展）、相关 tests/renders。
  - copy-auditor：`lib/screens/output/**`、`tutor/**`、`profile/**`、`input_home.dart` 等无冲突屏幕文案 + 对应测试；**不碰** owned 文件，只在审计报告列建议。
  - 共享 `lib/widgets/rf/**`、`lib/config/**`、`database.dart`、`pubspec.yaml`：只有 Lead 改；如确需可选参数，owner 先消息 Lead 并说明只加 default null。
- **内容体检**：Lead 新建 `lib/services/material_content_review.dart`（名可调）纯函数+可注入 AI 判官；W2 在候选筛选/导入前复用（先现有 `ContentQuality`，接口可用再接）；W1 在 reader 加载时必过。判定非文章 → 不显示正文，给原因+重新抓正文+打开原文；重抓通过可读。
- **封面**：`materials.cover_url` 唯一 DB 字段。W2 负责把方向 feed/补抓图写进它（导入/保存时）；W1 读它并显示 hero、空则静默补抓一次写回。列表可直接 `imageUrl`/`coverUrl`。不新增 DB 列（除非 Lead 同意）。`usableMaterialCoverUrl` 过滤坏图；无图不画假图。
- **中文标题**：`MaterialTitleTranslation` 唯一服务（缓存 30d/失败 6h/上限 500/并发合并）；`title` 英文原题 + `titleCn` 中文；方向/按需共用，不各写一份；没译出不显示「英文（英文）」。
- **AI 搜索**：官方搜索付费必须可见/可确认，不静默计费；没 Key 必须降级可用；目录源只是基线，不是唯一答案；质量优先（正文完整可读、相关、信息量、新鲜、来源、非重复、封面），不要为凑数塞垃圾；来源显示站名，不显示 `DeepSeek 搜索` 等内部标签；不要新增长篇过程/说明 slop。真实调用本机无 Key → 注入 fake + 真实响应结构 fixture，文档/真机说明。
- **文案**：新增用户可见文字问「用户需要它来理解/行动吗？」不需要就不写。更新说明只写用户感知的变化+怎么试，大白话、不炫技术/不写内部词/不写「AI 搜索能力增强」这种空话（写「按方向找现在能找到更多全网好文章」）。
- **流程**：所有 Flutter 命令过 `tool/lockrun.sh`（`-j 1`，超时，日志写明）；子代理不 commit；新文件（含文档/测试）<20,000 字节；改动前 `git status`；写共用 helper 先协调。模拟机 adb 仅 Lead 操作，避免抢/乱；构建/测试期间不要同时重负载。

## 3 完成判词（DoD）

1. 用户 8 条（加新需求第 7 条）逐条有根因 + 修复 + 测试/实截证据；图1/2/3/4/6/7/8 对应问题在模拟机上不再出现（或如实说明无 Key 的局限）。
2. 方向页不再展示旧快照垃圾；有封面材料列表和 reader 都能看到真封面；reader 垃圾正文会被拦下并给可读出口；浅/深主题 × 玻璃/纸白/纸黄/墨夜都读得清；标题→插图→正文。
3. 找材料/按我的情况找清晰、不截断、有中文标题与留白/分隔；全 App slop 明显收敛，必要提示未误删。
4. 听力有列表/收藏缩略图 + 无公开文稿时的 AI 转写路径 + 封面缓存健壮 + rerun 缩放；无 Key/失败都如实。
5. 模拟机实截归档并逐张看过；单测/渲染/analyze 全绿；v2.41.0 发布，更新说明大白话、用户能照着试。

## 4 证据/参考

- 原图：`docs/ui-preview/emu/v240-feedback/01-reader-dark-list-word-per-line.jpg`、`02-reader-light-nasa-nav-junk.jpg`、`03-direction-old-snapshot-no-covers.jpg`、`04-reader-dark-unreadable-text.jpg`、`05-reader-settings-slop-footnote.jpg`、`06-need-search-english-title-crowded.jpg`、`07-find-material-hub-unclear.jpg`、`08-free-write-slop-hint.jpg`。
- 上批：`HANDOVER-2026-12-16-v2.40.md`、`RELEASE-2026-12-16-v2.40.0.md`、`MATERIAL-DIRECTION-v240.md`、`DESIGN-PITFALLS.md`。
- 实截与模拟机命令见 `BRIEF-v241-qa-release.md`；结果存 `docs/ui-preview/emu/v241/`。
