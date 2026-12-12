# 代码清理报告（tidy §1+§2 · 2026-12-04）

> 本批是 Lead 的**保守版**执行报告：原负责 agent 中途异常退出（无任何落盘改动），
> 由 Lead 接手只做「低风险、可验证」的收拢与清废料；有歧义的项一律列在文末待定，不硬改。

## §1 同一条规矩只放一处（本批做了 1 项）

| 规则 | 原来 | 现在 |
|---|---|---|
| AI 改写字数不足的重试阈值（`wordLimit*0.75`，无限时 300） | `free_search_screen.dart` 与 `need_search_screen.dart` 各写一份 | `lib/services/material_ai_rewrite.dart` 的 `aiRewriteRetryMinWords(int? wordLimit)` 唯一出处；两处调用 |

- 行为不变（同样的 0.75 / 300 口径）。
- 验证：`test/find_material_ai_rewrite_test.dart` + `test/find_material_free_search_test.dart` **34 passed**。

## §2 清废料（本批做了 1 项）

- 删除 `lib/widgets/loading_overlay.dart`：全库 0 引用（`grep LoadingOverlay|loading_overlay` 无外部命中），最后改动停在 v2.9，等待界面早已换成 `waiting.dart` 的组件。已 `git rm`（可回滚）。

## §3 未做 / 待定（如实列出，不假装做了）

1. **注释清理**：本批未动。理由：大文件（`process_chat.dart` 15 万字节、`database.dart` 19 万字节）注释与行为耦合多，收益低于回归风险；留给下一次带测试的专项。
2. **更多重复规则**：仅抽查了「重试阈值」。以下候选未收拢（牵连大/需产品口径）：难度档位阈值、CET rubric 配置、来源分类表、成本/单价展示。建议下一次按域单独做（见各域 `_功能域索引`）。
3. **超标文件**：全库 >20KB 共 138 个源码/文档（清单见 `TIDY-HOOK-AGENTS.md` §3）。按 tidy 纪律**本批不顺手拆**；新文件由提交钩子拦住，历史大文件等到真正改动时再拆。
4. 根目录散件（25 个 `_tmp*/.bak`、旧 release notes）已由 Lead 归入 `_archive/2026-12-整理/root-scratch/`，未删除。

## 验证

- `bash tool/lockrun.sh analyze --no-pub lib` → 0 error / 0 warning（剩余 info 为存量）。
- 定向测试 34 passed（见上）。
- 未跑全量（按效率要求）。


## 补充 · tidy-code 二次清理（2026-12-12 Lead 复核后并入）

同一 agent 恢复后又清了一批**确认无引用**的旧页面与死链路（净删约 1450 行）：

- 删 `lib/screens/input/ai_material_search.dart`、`lib/screens/input/learner_profile_screen.dart`、`lib/screens/input/material_recommendation_detail_screen.dart`；
- 连带清掉 `material_center_screen.dart` / `material_discover_screen.dart` / `feed_parser.dart` / `html_text.dart` / `learner_profile_store.dart` / `material_discovery.dart` / `material_library.dart` / `material_prefs.dart` / `material_recommend_service.dart` / `tutor_engine.dart` / `material_cover.dart` 中的死引用；
- `git diff --stat`：15 files changed，+580 / -2028。
- 复核：全库 grep 三个被删文件名 0 引用；`analyze --no-pub lib` 0 error/0 warning；定向测试 9 个文件 **182 passed**（material_discovery/material_library/material_prefs/material_cover/material_result_list/tutor_engine 等）。
