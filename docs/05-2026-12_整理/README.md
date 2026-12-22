# 2026-12 整理批次（tidy）

> 本目录放本次 tidy 的报告与待办；不是产品文档与验收依据。

## v2.42 已发布（2026-12-23 · 2.42.0+121）

- `HANDOVER-2026-12-23-v2.42.md`：**v2.42 最新交接**（听力录音稿接入阅读器 + 可选大肥鱼主题：常驻小监工/鲸鱼尾巴/浪花/思考脸/分区探头/空态加载；发布记录、验证、限制、真机确认、坑）
- 发布记录：tag `v2.42.0`（`8467326`），[Release v2.42.0](https://github.com/820sz/ai-shangwaiyu/releases/tag/v2.42.0)；APK `ReadFlow-v2.42.0.apk` 31,912,566B，sha256 `36a7e54f…27983c`
- `RELEASE-2026-12-23-v2.42.0.md`：v2.42 用户版更新说明（大白话：两件事 → 怎么试 → 验证与限制）
- `PLAN-v2.42-2026-12-22.md`：规划稿（听力文档化 + 大肥鱼主题；现已实施）
- `THEME-BIGFISH-2026-12-22.md`：大肥鱼角色小传、来历/萌点/视觉规范/参考链接（非官方二创，带署名）
- 素材与方向：`docs/ui-preview/theme-bigfish/`（`DIRECTION-v1.png`、GPT 原始概念图、v1.1/v1.2 追加、素材 README）
- 实截证据：`docs/ui-preview/emu/README.md` + `emu/v242/`（模拟机 12 张，浅色主流程 + 深色外观）；渲染图 `docs/ui-preview/real/v242-theme-*`、`v243-bigfish-*`

## v2.41 已发布（2026-12-17 · 最终 2.41.1+120）
## v2.41 已发布（2026-12-17 · 最终 2.41.1+120）

- `HANDOVER-2026-12-17-v2.41.md`：**v2.41 最新交接**（真机反馈批：阅读器内容体检/墨夜可读/正文封面、方向旧快照+封面+AI 全网选材、找材料与按我的情况找、全 App 去 slop、听力缩略图+AI 转写；发布记录/落点/验证/限制/下一批）
- 发布记录：tag `v2.41.1`（`035ab4b`），[Release v2.41.1](https://github.com/820sz/ai-shangwaiyu/releases/tag/v2.41.1)（最终包；v2.41.0 初版 `1083eb7` 发布后模拟机复核发现听力缩略图首帧前空白，已由 `v2.41.1` 补丁修；请只发/装 2.41.1）
- `RELEASE-2026-12-17-v2.41.1.md`：v2.41 用户版更新说明（**大白话**：发生了什么变化/怎么试/真机确认项 + v2.41.1 补丁说明）
- `PLAN-v2.41-2026-12-17.md` + `BRIEF-v241-{reader,material-direction,find-need,listening,copy-slop,qa-release}.md`：v2.41 计划与分工
- `MATERIAL-DIRECTION-v241.md`：方向找旧快照失效/封面回归/AI 全网选材与费用口径
- `SLOP-AUDIT-v241.md`：全 App 用户可见小字审计（判定/已改/保留必要/owner 建议）
- 实截证据：`docs/ui-preview/emu/README.md`（用户 8 张原图 `v240-feedback/` + 修复后模拟机 10 张 `v241/`）
- `CHECKPOINT-v2.40-2026-12-16.md`：v2.40 发布前的暂停快照（历史记录）

## v2.40 已发布（2026-12-16 · 2.40.0+118）

- `HANDOVER-2026-12-16-v2.40.md`：**v2.40 最新交接**（阅读器顶栏收起/整宽译文/丰富形式提示、按方向找重做、今日精读横滑轮播、助理每日任务、听力同步录音稿+原文大图；落点/验证/未做/下一批）；发布记录：tag `v2.40.0`（`a0d1cf7`），[Release v2.40.0](https://github.com/820sz/ai-shangwaiyu/releases/tag/v2.40.0)
- `RELEASE-2026-12-16-v2.40.0.md`：v2.40.0 发布说明（一屏入口 + 四条需求 + slop 清单 + 验证 + 真机确认项）
- `MATERIAL-DIRECTION-v240.md` + `MATERIAL-DIRECTION-v240-SOURCES.md`：按方向找重做（四问/标准/slop 清单/源清单）
- `PLAN-v2.40-2026-12-16.md` + `BRIEF-v240-{reader,material-direction,material-home,tutor-daily,listening-transcript}.md`：v2.40 计划与分工
- `CHECKPOINT-v2.40-2026-12-16.md`：发布前的暂停快照（历史记录：当时未 commit/未发布；现状以上面两篇为准）

## 当前交接（v2.39 已发）

- `HANDOVER-2026-12-16-v2.39.md`：**v2.39 最新交接**（阅读器两套皮肤 / 材料中心活起来+重设计 / 听力封面爬取；文件落点、验证记录、留待下一批）
- `RELEASE-2026-12-16-v2.39.0.md`：v2.39.0 发布说明
- `PLAN-v2.39-2026-12-16.md` + `BRIEF-v239-{reader,material-home,material-channel,listening-cover}.md`：v2.39 计划与分工（含 Lead 用的阅读器自 brief）
- `HANDOVER-2026-12-16.md`：上一份交接（v2.38.0 已发 → v2.39 开工包：根因线索、工作方式、发布流程）
- `NEXT-SESSION-PROMPT-2026-12-16.md`：v2.39 的开局提示词（历史；新一轮请按 HANDOVER-v2.39 的 §5 写）
- `PLAN-READER-v2.40.md`：阅读器改造方案（已拍板：默认 A 全玻璃 / B 纸面皮肤 / 工具箱保留；v2.39 已落地）
- `THEME-ROADMAP-2026-12-16.md`：主题/皮肤规划（阅读器两套皮肤已落地、mono 方向、换主题守则）
- `DESIGN-PITFALLS.md`：前端坑账本（布局/材质/状态/测试/发布；动前端前必读；v2.40 补了 L13-L18/T14-T18/D5-D6）
- 阅读器效果图：方案稿 `docs/ui-preview/plan/reader-style-*.png`；真实渲染 `docs/ui-preview/real/v239-reader-*.png`

## 12 月测试问题（用户 2026-12-10 反馈）

- `PLAN-2026-12-10-12月测试问题.md`：10 条问题的逐条定位（file:line）、根因、修法选项、分批计划与待拍板清单。**先规划未动手。**

## tidy 报告

- `CODE-CLEANUP.md`：§1 规则收拢 + §2 死代码/注释清理报告
- `TIDY-HOOK-AGENTS.md`：§3 大小钩子 + §4 AGENTS.md 报告
- 本批次只移动/删废料，不改用户可见行为；版本仍为 2.30.0。
