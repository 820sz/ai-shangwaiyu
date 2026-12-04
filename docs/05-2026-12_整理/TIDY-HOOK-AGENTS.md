# TIDY §3+§4 报告 · 提交前文件大小钩子 + AGENTS.md

> 执行：tidy-hook（agent）· 2026-12-04 · 仓库 `D:\readflow` · 版本 2.30.0+101（未 bump）
> 范围：tidy §3（文件大小钩子）+ §4（AGENTS.md、工具建议）。
> **全程未 commit、未产生提交**；未改 `lib/`、`test/` 与既有 `docs/` 文件；未改动 Lead/其他 agent 的暂存内容。

## 1. 钩子装在哪

| 文件 | 作用 | 入库 |
|---|---|---|
| `tool/check_file_size.sh` | 判定逻辑；默认查 **git 暂存区**，`--all` 查全部已跟踪文件做体检 | 是（新文件） |
| `.git/hooks/pre-commit` | 仓库没设 `core.hooksPath`，用默认钩子位置；只转调上面的脚本 | **否**（`.git/hooks` 不入库） |

判定：

- 单文件 **> 20,000 字节**（≈5,000 token，字节 ÷ 4 粗算）→ exit 1；报错逐行列出「文件 / 字节 / 估算 token / 共几个超标」，要求按功能拆。
- 读的是 **index 里的 blob**（`git cat-file -s :path`），工作区改大但没 stage 的不算；只看 `--diff-filter=ACMR`（新增/修改/重命名）。
- 退出码 0 = 通过（没有暂存文件也 0）；1 = 有超标；不在 git 仓库里静默通过。
- 临时改阈值（应急）：`MAX_BYTES=40000 bash tool/check_file_size.sh`。

跳过清单（维护在 `tool/check_file_size.sh`）：

| 类别 | 规则 |
|---|---|
| 锁 / 生成物 | `pubspec.lock`、`*.g.dart`、`*.freezed.dart`、`build/**`、`.dart_tool/**` |
| 映射 / 二进制 | `mapping.txt`；png/jpg/jpeg/webp/gif/ico/bmp；mp4/mp3/wav/m4a/aac/ogg；apk/aab/jar/zip/pdf；ttf/otf/woff/woff2；keystore/jks |
| 数据 / 平台 | `assets/data/**`（App 自带词频词表）、`*.pbxproj`/`*.xib`/`*.storyboard` |
| 自身 | `AGENTS.md`、`tool/check_file_size.sh` |

「数据 / 平台」这一行是任务给定清单之外补的：这些文件 agent 不读，且 Flutter 正常流程（加词表、加插件改 pbxproj）会动到，拦住只会逼人 `--no-verify`。其余按任务清单执行。

## 2. 拦截测试（不产生提交）

测试时真实暂存区里是 Lead 的文档重排（140 项）。为不碰它，用 Git Bash 临时 index 隔离：

```bash
export GIT_INDEX_FILE="$(mktemp -u /tmp/tidy-hook-index-XXXXXX)"
git read-tree HEAD        # 临时 index = HEAD 树，暂存区为空
# 之后的 git add / git reset / 钩子都只作用于临时 index
```

### 用例与实测

**A. 21000 字节新文件 → 必须拦截**

```bash
head -c 21000 /dev/zero | tr '\0' 'a' > tool/_size_probe_big.dart
git add tool/_size_probe_big.dart
bash .git/hooks/pre-commit
```

```text
❌ 提交被拦下：以下文件超过 20000 字节（≈5000 token 上限）
  tool/_size_probe_big.dart                                     21000 字节 ≈   5250 token
  共 1 / 1 个文件超标。请按功能拆成几个文件后重新提交。
  （确属生成物/素材请加进 tool/check_file_size.sh 的跳过清单，不要拆。）
exit = 1
```

| 用例 | 操作 | 预期 | 实测 |
|---|---|---|---|
| A | 21000B 新文件 stage 后直接跑钩子 | exit 1 + 报文件/大小 | ✅ exit 1，输出见上 |
| A2 | 正好 20000B（边界） | exit 0 | ✅ 0 |
| B | 小文件（一行文本） | exit 0 | ✅ 0 |
| C | 4×25KB 但命中跳过：`*.g.dart`、`*.png`、`assets/data/*.txt`、`*.pbxproj` 同时 stage | exit 0 | ✅ 0 |
| D | 暂存区为空直接跑 `bash tool/check_file_size.sh` | exit 0 | ✅ 0 |
| E | `AGENTS.md` + `tool/check_file_size.sh` 自身 stage | exit 0 | ✅ 0 |

各用例跑完都 `git reset -q -- <该文件>` 并按文件名删掉临时文件。

**未污染真实暂存区的证据**：测试前后 `.git/index` 的 md5 都是 `749f719c0e8354176a9a5b7a5bc80c78`，`git diff --cached --name-only | wc -l` 前后都是 140；临时大文件已删（`ls tool/_size_probe_*` 无结果），没有真实 unstage / commit。

## 3. 现存超标清单（只列不拆）

口径：`git ls-tree -r -l HEAD`（HEAD = `1693fe8`）全库扫描，跳过规则与钩子完全一致。路径是 **HEAD 里的旧路径**；Lead §5 重排后的新路径以暂存区为准。

- HEAD 里 >20KB 的文件共 **354** 个；按钩子跳过规则过滤后，**源码/文档超标 138 个**。
- 被排除的 216 个：二进制/媒体 174、`mapping.txt` 34（每个约 29MB，在 `tool/symbols/`）、`assets/data` 数据 3、平台工程 3（iOS/macOS 的 pbxproj/xib）、锁/生成物 2。
- 138 个的分类：`lib/` **78**、`test/` **29**、`docs/` **24**、`_refcheck/` 5（另一 agent §2 正在删）、根目录 **2**（`PLAN.md` 99,775、`LICENSE` 34,523）。
- 前 10：`lib/services/database.dart` 195,240；`lib/screens/input/process_chat.dart` 152,137；`test/ui_v4_probe/probe_screens.dart` 117,656；`_refcheck/cefr.html` 115,729；`lib/screens/input/material_reader_screen.dart` 115,515；`lib/screens/input/legacy_material_center_screen.dart` 110,592；`lib/screens/input/material_channel_screen.dart` 104,113；`test/ui_v4_preview_test.dart` 103,812；`PLAN.md` 99,775；`lib/screens/writing/write_review_screen.dart` 87,331。

全 138 项（字节 · 路径）：

```text
 195240  lib/services/database.dart
 152137  lib/screens/input/process_chat.dart
 117656  test/ui_v4_probe/probe_screens.dart
 115729  _refcheck/cefr.html
 115515  lib/screens/input/material_reader_screen.dart
 110592  lib/screens/input/legacy_material_center_screen.dart
 104113  lib/screens/input/material_channel_screen.dart
 103812  test/ui_v4_preview_test.dart
  99775  PLAN.md
  87331  lib/screens/writing/write_review_screen.dart
  79625  lib/screens/input/free_search_screen.dart
  75390  lib/services/material_source.dart
  75080  lib/services/doubao_api.dart
  73612  test/find_material_preview_test.dart
  72145  test/reader_redesign_preview_test.dart
  67506  test/assistant_mine_preview_test.dart
  60265  lib/screens/review/review_screen.dart
  58603  lib/screens/input/input_home.dart
  56783  lib/widgets/material_result_list.dart
  56441  lib/screens/output/drill_plan_screen.dart
  56016  test/splash_preview_test.dart
  55545  test/material_source_test.dart
  55384  lib/services/backup_service.dart
  54191  lib/services/output_composer.dart
  52958  docs/research/output-and-tutor.md
  52770  test/db_v2_queries_test.dart
  52734  _refcheck/db1.html
  52330  test/output_preview_render_test.dart
  50880  lib/screens/input/widgets/follow_up_drawer.dart
  50822  docs/CODE-REVIEW-2026-09-19.md
  50740  docs/research/bugs.md
  50371  docs/ASSISTANT-MINE-REDESIGN-2026-11-06.md
  49404  _refcheck/hep1.html
  49335  lib/widgets/v4/v4_kit.dart
  49329  lib/widgets/material_cover.dart
  47102  docs/SPEC-material-discovery-2026-10-01.md
  46162  lib/screens/output/practice_setup_screen.dart
  45889  lib/widgets/profile_name_card.dart
  45350  lib/screens/output/drill_screen.dart
  44947  lib/services/material_discovery.dart
  44135  docs/QA-IMPLEMENT-ROUND3.md
  42934  docs/FIND-MATERIAL-REDESIGN-2026-11-06.md
  42706  _refcheck/hep2.html
  42229  lib/services/output_rubric.dart
  42202  lib/widgets/reader_sheets.dart
  41870  lib/screens/input/need_search_screen.dart
  41305  lib/services/drill_planner.dart
  40016  lib/services/tutor_insights.dart
  38952  lib/screens/profile/api_settings.dart
  38256  docs/FIND-MATERIAL-IMPLEMENT.md
  37484  lib/screens/input/material_import_flow.dart
  37351  lib/screens/output/practice_flow_screen.dart
  37263  test/drill_planner_test.dart
  37173  docs/research/input-ai.md
  36176  lib/services/sentence_practice.dart
  36042  test/find_material_render_test.dart
  35925  lib/services/material_blocks.dart
  35556  lib/screens/output/widgets/paper_kit.dart
  35221  lib/services/input_prefs.dart
  34943  lib/widgets/material_blocks.dart
  34614  lib/screens/input/widgets/my_materials_section.dart
  34523  LICENSE
  34501  lib/screens/profile/bookmarks_screen.dart
  34120  lib/screens/tutor/placement_test_screen.dart
  33859  lib/services/deepseek_search.dart
  33543  docs/PLAN-2.0.md
  33360  lib/services/material_library.dart
  33267  test/vocab_estimator_test.dart
  33178  docs/PLAN-V3.md
  33005  lib/screens/input/material_hub/material_hub_home_view.dart
  32274  lib/screens/profile/weekly_report_screen.dart
  32273  lib/screens/input/category_material_screen.dart
  32177  lib/widgets/bookshelf_view.dart
  32169  docs/HANDOFF-2.5.md
  32108  lib/services/output_bank.dart
  31933  lib/widgets/graphics/domain_graphics.dart
  31922  test/ui_v4_ai_ux_probe_test.dart
  31836  docs/ASSISTANT-MINE-IMPLEMENT.md
  31774  lib/widgets/design_kit.dart
  31568  docs/READER-C-IMPLEMENT.md
  31363  docs/TASK-BOARD-V3.md
  31170  docs/QA-IMPLEMENT-CHECKLISTS.md
  31164  lib/screens/input/learner_preferences_screen.dart
  31138  lib/services/material_ai_rewrite.dart
  30490  docs/OUTPUT-REDESIGN-PLAN-2026-11-06.md
  30176  lib/screens/output/sentence_practice_screen.dart
  30128  lib/services/output_source.dart
  29224  lib/screens/tutor/tutor_home.dart
  29099  lib/screens/input/bookshelf_screen.dart
  28848  lib/services/vocab_estimator.dart
  28806  lib/screens/output/output_home.dart
  28479  docs/research/reader-translation.md
  27897  _refcheck/opac1.html
  27834  test/ui_v4_flows_probe_test.dart
  27530  docs/READER-REDESIGN-OPTIONS-2026-11-06.md
  27359  lib/services/weekly_report.dart
  27092  lib/services/text_difficulty.dart
  27083  test/material_discovery_batch_test.dart
  27049  docs/SPLASH-LOGO-OPTIONS-2026-11-07.md
  26928  lib/screens/input/find_material_screen.dart
  26591  lib/services/tutor_engine.dart
  26272  lib/widgets/graphics/data_graphics.dart
  25998  test/profile_card_test.dart
  25977  lib/screens/tutor/tutor_chat_screen.dart
  25921  test/backup_v2_test.dart
  25670  test/reader_design_previews_test.dart
  25509  lib/screens/profile/error_archive_screen.dart
  24755  docs/HANDOFF-FRONTEND-UPGRADE.md
  24697  lib/services/deepseek_api.dart
  24674  lib/screens/profile/profile_home.dart
  24638  test/ability_task_db_test.dart
  24544  lib/widgets/word_action_sheet.dart
  24164  lib/widgets/brief_kit.dart
  24124  lib/widgets/splash_graphics.dart
  23969  lib/widgets/shelf_carousel_view.dart
  23188  test/output_impl_render_test.dart
  22873  lib/screens/input/material_discover_screen.dart
  22786  lib/screens/input/ai_material_search.dart
  22766  lib/services/html_text.dart
  22734  lib/services/update_service.dart
  22307  test/deepseek_search_test.dart
  22297  lib/screens/input/material_recommendation_detail_screen.dart
  21503  test/reader_c_render_test.dart
  21414  lib/screens/writing/writing_logs_screen.dart
  21379  docs/PHILOSOPHY-REFERENCES.md
  21362  docs/QA-REPORT-2026-11-06.md
  21313  test/ui_v4_input_final_test.dart
  21253  docs/OUTPUT-IMPLEMENT.md
  21207  test/material_cover_test.dart
  21145  lib/config/theme.dart
  20976  lib/screens/profile/stats_page.dart
  20975  test/theme_test.dart
  20796  test/text_difficulty_test.dart
  20776  test/material_channel_test.dart
  20678  lib/screens/input/material_library_screen.dart
  20282  test/graphics_preview_test.dart
  20197  test/tutor_insights_test.dart
  20124  lib/services/tutor_briefing.dart
```

> 这批是**历史存量**，按 tidy §3 不当场拆。以后动到哪个文件，钩子就拦哪个 —— 到时按功能拆。

## 4. AGENTS.md

- 新建 `AGENTS.md`：**50 行 / 5,440 字节**（要求 ≤100 行），UTF-8 无 BOM、LF。
- 内容（不抄 `--help` / README 已有的细节）：
  1. 项目是什么：Flutter Android App、无内置 Key、技术栈、当前版本 2.30.0+101、功能/安装/发布指 README。
  2. 目录与架构地图：`lib/main.dart` 入口、`lib/app.dart` 根壳与四栏、`lib/screens/` 六个 tab 分区、`lib/services/` 84 个关键件、`lib/widgets|config|models|providers`、`assets/`、`test/` + `tool/`；docs 导航三连指到 `docs/README.md` 与横向索引。
  3. 构建与验证：`lockrun.sh` 4 条（analyze / 定向测试 / 全量 `-j 1` / final_gate）+ `check_file_size.sh --all`；写明 `-j 1` 原因（sqflite 共用磁盘库）与 analyze 退出码坑。
  4. 本项目特有的坑：多 agent 并发抢 `sqlite3.dll`、渲染测试字体、fake-async 真实 I/O 挂死、`profile_card_test` 已知假失败、`ReadFlowTab` 与 `IndexedStack` 顺序绑定、release 版本/APK 流程（8 步指 README）、tidy 大小钩子。
  5. 动手前：先搜现有实现、同一条规则只留一处；不 commit/push。
- 路标依赖：`docs/README.md`、`docs/横向索引-按功能域看各版本痕迹.md` 是 Lead §5 的产出，写本报告时已落盘（untracked），路径与 Lead 的 `docs/README.md` 一致。若 §5 后续改名，要同步改 `AGENTS.md` 两处。

## 5. 工具建议（全局配置未改）

按本机 DSH desktop profile（`~/.dsh/profiles/desktop/package.json`）和本会话可见工具核对：

- **用得上**：base/web-app、subagent/任务板、文件/Git/终端；skill：`tidy`、`dev-builder`、`prove-it`、`open-code-review`、`writing-for-agents`（做前端 UI 时 `de-slop` / `emil-design-eng` 也相关）。
- **本项目用不上的全局 bundle**（建议在 readflow 里关掉，或给 readflow 单开精简 profile）：`dsh-douyin-agent`、`dsh-drawai`、`dsh-tavern`、`dsh-world` / `dsh-world-room`、`dsh-pet` / `dsh-meme`、`dsh-cet-vocab`、`agentero-dsh`（arXiv 论文库）、`dsh-guizang-design`、`@linxin666/dsh-remote-web-ui`、`ds-harness-remote`、`dsh-background-by-model`。
- **全局 skill** 里与 Flutter 无关的一大批（ppt-builder/ppt-master、st-debug、animation/apple-design 系、office 系、drawai-video、douyin 等）默认都在；建议按需启用，不要默认全开。
- **记忆插件**（web profile 里的 `@openviking/dsh-memory-plugin`）：写代码时建议关掉 —— 最新代码和 git 记录就是记忆。
- 全局配置没有改；要收窄请用户自己在 DSH 里按 profile/项目处理。

## 6. 需要 Lead / 用户拍板

1. **本次重排提交会被钩子拦**：测试时 Lead 暂存区 140 项里有 **29 个 >20KB**（24 个是重排后的历史文档，5 个是 `_archive/2026-12-整理/refcheck/*.html`）。按规格会被拦。可选：a) 拆文档（违背「历史归档不拆」）；b) 这次用 `MAX_BYTES=999999999 git commit …` 或 `git commit --no-verify` 放行，钩子以后照常生效；c) 把 `_archive/**` 加进跳过清单（只解决归档 html，文档照样被拦）。本次没改既定策略，留给 Lead 决定。
2. `docs/横向索引-按功能域看各版本痕迹.md`（31,059 字节，未暂存）一旦 stage 也会被拦：它是新文档，建议拆成「索引页 + 各域 `_功能域索引/` 明细」（结构已具备），或临时放行。
3. `_refcheck/` 5 个 html 在另一 agent §2 清理范围内，删掉后超标数 138 → 133。
4. 建议加 `.gitattributes`：`*.sh text eol=lf`（本机 `core.autocrlf=true`，否则 clone 后脚本可能 CRLF 化）；本次未加，不在写作用域。

## 7. 附录：重装钩子

`.git/hooks` 不入库，新 clone 后把下面内容写成 `.git/hooks/pre-commit`，再 `chmod +x .git/hooks/pre-commit`：

```bash
#!/usr/bin/env bash
# ReadFlow · pre-commit：拦截单文件超过 20,000 字节（≈5,000 token）的提交
# 判定逻辑在 tool/check_file_size.sh（可独立跑，也可 --all 做全库体检）。
# 注意：.git/hooks 不入库，换机器/clone 后要重新装一次（见 AGENTS.md）。
set -u

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
SCRIPT="$ROOT/tool/check_file_size.sh"
if [ ! -f "$SCRIPT" ]; then
  echo "[pre-commit] 找不到 $SCRIPT，跳过文件大小检查" >&2
  exit 0
fi

exec bash "$SCRIPT"
```

---

## 7. Lead 裁决（2026-12-04 深夜，覆盖本文 §6 的待拍板项）

1. **钩子改为只拦「新增文件」(git status A)**：历史遗留大文件被修改不再拦（否则老代码没人敢动）；新文件从第一天起必须拆小。这样本次文档重排（140 项主要是 R 改名）可直接提交。
2. **新增跳过**：_archive/**（归档不拆）、docs/0[1-4]-*/**（历史时间区归档只移动不拆）。ASSETS/data/** 保持跳过。
3. **横向索引已拆分**：docs/横向索引-按功能域看各版本痕迹.md 现在 3.3KB（版本速览 + 跨版本教训 + 域链接），明细在各 docs/_功能域索引/*.md，不会再被 20KB 钩子拦。
4. 本次提交由 Lead 在有钩子的情况下直接 git commit（不放宽阈值、不用 --no-verify）；若被拦说明真的有新增大文件，按报错拆。
5. _refcheck/ 已随 _archive/2026-12-整理/ 归档；core.autocrlf 建议用 .gitattributes（已加 *.sh/*.dart eol=lf）收口。
