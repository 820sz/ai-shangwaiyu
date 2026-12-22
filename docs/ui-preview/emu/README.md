# 模拟机 / 真机截图证据（emu）

> 为什么有这层：v2.40 只出了 widget 渲染图就发布，用户 2026-12-16 真机一用抓到 8 个渲染图没覆盖的问题（旧快照、纸色与主题串、真实卡片拥挤、封面退化）。
> v2.41 起前端验收硬规矩：**UI 修复必须在模拟机（或真机）上实截并逐张 `read_image` 看过**才算完成；widget 渲染图只作补充（`docs/ui-preview/real/`）。

## 设备与方式

- AVD：`rigong_test`（android-36 google_apis x86_64，1080×2400 @420dpi，headless + swiftshader）。
- 发布 APK 只打 arm64，x86_64 模拟机跑不了（会缺 x64 `libflutter/libapp`）；模拟机用同代码 **x64 debug 包**：
  `FLUTTER_STORAGE_BASE_URL=https://storage.googleapis.com tool/lockrun.sh build apk --debug --target-platform android-x64 --no-pub`
  （Gradle 下载走官方 storage；sqlite3 x64 首次下载卡住时见 `BRIEF-v241-qa-release.md` / `DESIGN-PITFALLS` T20）。
- 截图：`adb shell screencap -p /sdcard/emu.png` → `adb pull`；设备 `emulator-5554`。用 `read_image` 亲看。
- 模拟机**没有用户的 DeepSeek Key**：公开源/封面/阅读/导航/文案可实测；AI 全网选材、中文译名、AI 转写、真题搜索依赖 Key 的路径由注入测试 + widget 渲染验证，真机请用户点一次。模拟机第一跑还出现过「方向页文章抓不到正文」——因为无 Key 时官方抓取回退不可用、部分站点反爬；用户真机有 Key 时会走官方抓取。

## `v240-feedback/` · 用户 2026-12-16 真机反馈原图（8 张）

| 文件 | 内容 |
|---|---|
| `01-reader-dark-list-word-per-line.jpg` | 深色阅读：NASA 目录式短标题被当正文，一行一个词/一标题一段 |
| `02-reader-light-nasa-nav-junk.jpg` | 浅色阅读：`Multimedia/NASA+/Highlights/5 min read/article/7 days ago` 列表页被当文章 |
| `03-direction-old-snapshot-no-covers.jpg` | 按题材：新页头 + 旧 v2.39 快照（`Nature News & Comment` / `DeepSeek 搜索` / 无封面） |
| `04-reader-dark-unreadable-text.jpg` | 阅读器「黑色皮肤」深字叠深底，几乎看不清 |
| `05-reader-settings-slop-footnote.jpg` | 阅读设置底部 slop 小字「皮肤、纸张与字号存进本机设置…」 |
| `06-need-search-english-title-crowded.jpg` | 按我的情况找：英文标题、元数据堆叠、卡片挤、无分隔 |
| `07-find-material-hub-unclear.jpg` | 找材料入口：两个小卡、标题截断「按我的情…」、标签/统计/底部解释堆叠 |
| `08-free-write-slop-hint.jpg` | 自由写 slop：「没有字数要求，写一句也行」「手写稿/截图也行…」 |

## `v242/` · v2.42.0 大肥鱼主题（2026-12-23，1080×2400）

同代码 x64 debug 包 + 生产页面；模拟机里在「外观 → 主题风格」切到大肥鱼（浅色「海盐奶油」），深色页见 `01-appearance-fish-dark.png`（系统深色时）。逐张 `read_image` 看过。**12 张**：

| 文件 | 内容 |
|---|---|
| `01-appearance-fish-dark.png` | 外观页：大肥鱼选中 + 鲸鱼小标志 + 主题色样（深色「深海夜航」） |
| `02-appearance-fish-light.png` | 外观页浅色「海盐奶油」：主题风格 / 预览 / 深色页头尾巴水印 |
| `03-profile-fish-light.png` | 我的：分区标题「01 数据」旁顶一只 + 底栏上沿常驻小监工（不遮内容） |
| `04-assistant-fish-light.png` | 助理首页：底栏上沿小监工 + 主题页底浪花/尾鳍 |
| `05-output-fish-light.png` | 输出首页：「01 系统练习」旁顶一只 + 小监工 |
| `06-input-fish-light.png` | 输入首页：无在读材料的新副标「挑一篇开始读,本鱼帮你记进度~」+「今天读什么」旁顶一只 + 小监工 |
| `07-material-center-fish-light.png` | 材料中心（已加载）：找材料卡上沿「监工鱼」+ 鲸鱼标志气泡；「02 按方向找」旁顶一只；尾鳍水印/浪花 |
| `08-material-center-loading-fish-light.png` | 材料中心加载态：今日精读卡里托腮思考的小肥鱼 + 小思考泡（替换加载圈） |
| `09-reader-fish-light-top.png` | 阅读器加载完成：正文/顶栏/工具坞正常；工具坞上沿趴一只探头小肥鱼 |
| `10-reader-fish-light-end.png` | 阅读器文末：书堆旁合上书的小肥鱼 +「读到这儿啦，本鱼也合上书~」+ 小浪花 |
| `11-exit-fish-light.png` | 退出弹层：冬装鲸鱼帽趴睡 + 浪花 +「辛苦啦用户~ / 本鱼先睡啦~」 |
| `12-assistant-chat-fish-light.png` | 与 AI 聊聊：AI 头像换成软萌大肥鱼 +「本鱼知道你现在的全部学习数据~」 |

说明：
- 这一轮用真实 DeepSeek Key 在模拟机里生成过一次「这一集讲什么」的中文导读（成功），验证了文本 Key 链路；**测试后已 `pm clear` 清掉 App 数据（含 Key）并关机**。Key 未进入代码、文档或截图。
- 试的 NPR Life Kit 单集（"How to survive (and thrive) this holiday season"）公开文稿没有拿到，所以模拟机没截到「读稿」按钮；读稿的有稿/无稿/更新/隔离/音频续播/离线快照由 **18 项读稿测试**覆盖（`test/listening_reader_*`），真机有 Key 请再实点一集有稿的收藏。
- 深色：模拟机实截了外观页；其余深色图见 `docs/ui-preview/real/v243-bigfish-{splash,exit}-dark.png` / `v242-theme-appearance-fish-dark.png`（同代码渲染）。
- 旧 `v243/` 是加常驻小监工/分区探头之前的中间版，已删除；最终以本目录为准。
- 截图里部分旧内容（NPR 文章来源页尾的 `Facebook / Flipboard / Email`）是来源页抓取文本的历史行为，不是主题元素。

## `v241/` · v2.41 修复后模拟机实截（1080×2400）

| 文件 | 验证的问题 |
|---|---|
| `01-reader-title-cover-body-light.png` | 新需求：有封面文章 → 标题 → 插图 → 正文（种子数据 `The Quiet Hour`，封面为公网图片；正文/工具坞正常） |
| `02-reader-night-paper-in-light-app.png` | 图4 回归：浅色 App + 纸面「墨夜」→ 深色纸 + 浅色字，可读；工具坞/顶栏正常（旧版此处深字几乎不可见） |
| `03-reader-blocked-junk-page-light.png` | 图1/2 回归：NASA 栏目/列表页打开 → 不再硬读，显示「这篇没抓到正文 / 抓到的内容像是栏目或目录页，不是文章正文」+ 重新抓正文/打开原文/返回（浅色 A 全玻璃） |
| `04-reader-settings-paper-no-slop.png` | 图5 回归：阅读设置已无底部「皮肤、纸张与字号存进本机设置…」与 A 皮肤工程解释；纸白/米黄/墨夜与预览仍在 |
| `05-direction-discover-covers-light.png` | 图3 回归：按题材·整个方向（全新拉取）→ 页头「按质量与发布时间排序」、无旧栏目垃圾/`DeepSeek 搜索`、卡片带 104px 真封面（Phys.org / TechXplore 等真实图）、新卡片排版；模拟机无 Key 故中文标题回落英文，属预期 |
| `06-find-material-entry-light.png` | 图7 回归：找材料入口 → 两张大卡（自由搜 / 按我的情况找）完整不截断、无小标签/底部解释；「最近搜过/上次结果」空时自动隐藏 |
| `07-need-search-top-light.png` | 图6（上半）：按我的情况找 → 页头压缩成「你的情况」一张短摘要卡 + 一个主按钮 + 一行费用说明；无 4 行依据/胶囊/「为什么推这些」块 |
| `08-material-center-carousel-light.png` | 材料中心首页（v2.40 横滑轮播仍在；真数据/真封面）——顺手确认没回归 |
| `09-free-write-after-slop-light.png` | 图8 回归：自由写已删「没有字数要求，写一句也行」「手写稿/截图也行…」；拍照/相册/语音入口仍在 |
| `10-reader-blocked-junk-page-night.png` | 拦截页在夜间纸面下同样可读（浅色 App + 墨夜纸） |
| `11-listening-episode-placeholders-light.png` | 最终 x64 包复核 NPR Planet Money 选集弹层：网络图未到首帧时每行都显示彩色耳机占位（旧 `loadingBuilder(progress==null)` 留出 46px 空白格，v2.41.1 已改用 `frameBuilder` 首帧前占位）；模拟机慢网所以本张全为占位，真封面见 `real/v241-listening-list-cover-*` |

`v241/transcode-probe-result.json`：AVD 上真实 NPR Life Kit MP3（14,741,034B / 921.31s / `audio/mpeg`）经 `tool/audio_transcode_probe.dart` 原生转码的干净结果——9 块 WAV 全 `valid:true`（3,360,044B×8 @105s + 2,602,050B @81.31s，16k/mono/16-bit），`elapsedMs=82307`。

> 种子：`tool/emu_seed_test.dart` 生成 `build/emu_seed/readflow.db`（`The Quiet Hour` 带封面 + `NASA+ Highlights` 列表垃圾），经 `adb push` + `run-as` 放进 debug 包的 databases。页面本身是生产代码 + 生产组件；未给模拟机配 API Key。
> 详情/验收见 `docs/05-2026-12_整理/HANDOVER-2026-12-17-v2.41.md`。
