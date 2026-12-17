# AGENTS.md · ReadFlow / AI上外语

> 在这个仓库干活前先读这页；要往细里看，按 `docs/README.md` 的导航走，本页不重复产品文档。
> 环境：Windows 11 + Git Bash（`C:\Program Files\Git\bin\bash.exe`）；源码与文档用 UTF-8（无 BOM）。

## 项目是什么

Flutter Android App「AI上外语 / ReadFlow」：拍照取词、生词归档与复习、AI 文章/写译批改、材料中心 + 阅读器。
**不含任何内置 API Key**，全靠用户自备（火山方舟 `ark-` 做视觉，DeepSeek `sk-` 做文本）。
技术栈 Flutter · Provider · SQLite(sqflite) · Hive · Dio；版本号在 `pubspec.yaml`（当前 2.41.0+119）。
功能清单、安装、权限、发布 checklist 看 `README.md`。

## 目录与架构地图

- `lib/main.dart` 入口：CrashLogger → Hive → ThemeController → MultiProvider → runApp；首帧后 2s 静默查更新、同步桌面小组件。
- `lib/app.dart` 根壳：`appNavigatorKey`、`AppTabs`（跨 tab 跳转）、底栏四栏「输入 / 输出 / 我的 / 助理」（默认落最右的助理）。
- `lib/screens/` 按 tab 分区：`input/`（拍照取词、材料中心、阅读器、书架）、`output/`（四阶练习、作文批改）、`profile/`（我的/设置/备份/统计）、`tutor/`（学习助理）、`review/`、`writing/`，根目录 `splash_screen.dart`。
- `lib/services/` 业务全在这（84 个文件）：`database.dart`（SQLite 门面 + 迁移）、`doubao_api`/`deepseek_api`/`base_api`、`material_*`（发现/导入/库/封面/AI 改写）、`output_*`（草稿/评分/来源）、`tutor_*`、`reader_*`、`backup_service`、`update_service`、`vision_*`、`fsrs`/`review_queue`、`widget_service`。**加功能前先搜这里**。
- `lib/widgets/` 复用组件（`design_kit`/`brief_kit`/`dash_kit`/`v4/`）、`lib/config/` 常量主题与设计 token、`lib/models/` 数据模型、`lib/providers/` 4 个 ChangeNotifier。
- `assets/data/` 离线词频/词表；`assets/about/` 应用内文案（用户可见，改动要克制）。
- 测试在 `test/`（扁平；`*_preview_test`/`*_render_test` 会把图重出到 `docs/ui-preview/real/`）；`tool/` 是运维脚本（`lockrun.sh` 串行锁、`final_gate.sh` 闸门、`check_file_size.sh` 大小钩子）；`tool/symbols/<版本>/mapping.txt` 是 R8 混淆映射，别删。

## 构建与验证

```bash
bash tool/lockrun.sh analyze --no-pub lib                              # 静态检查（所有 flutter 命令都要过锁）
bash tool/lockrun.sh test test/xxx_test.dart --no-pub --timeout 180s   # 定向测试
bash tool/lockrun.sh test --no-pub -j 1                                # 全量（串行）
bash tool/final_gate.sh                                                # 最终闸门：analyze + 渲染重出 + 全量 + 版本
bash tool/check_file_size.sh --all                                     # 全库 >20KB 体检（不拦提交）
```

- 全量测试必须 `-j 1`：多个测试文件共用同一份 sqflite 磁盘库，并行会偶发 `database is locked`。
- `flutter analyze` 有 info 也会 exit 1：只看日志里有没有 `error/warning •`，别用退出码判断成败。

## 本项目特有的坑

- **多 agent 并发**：同时跑 flutter 会抢 `build/native_assets/windows/sqlite3.dll`，后到的静默失败 —— 一律走 `tool/lockrun.sh`；改文件前先 `git status`，别覆盖队友正在写的文件。
- **渲染测试字体**：flutter_tester 没有中文字体。只设 `ThemeData(fontFamily:)` 不生效（渲染成 Ahem 方块），必须 `textTheme.apply(fontFamily:)` + `FontLoader` 显式加载 ttf，`Text` 也显式写 `fontFamily`。
- **fake-async 陷阱**：测试默认假时钟，`await` 真实 I/O（Hive 写盘、`image.toByteData`、`SplashSettings` 写入）会永久挂住 —— 放进 `tester.runAsync`，`pumpAndSettle` 换成有界 `pump`。
- **已知假失败**：`test/profile_card_test.dart` 的 Hive 假时钟失败是历史问题，文档标注「别修」，不算回归。
- **已知偶发（渲染类）**：全量串行跑时，**每次挂的那个渲染用例不一样**（先后见过
  `v231_input_test` 浅色、`reader_v239_render_test` 工具箱深色），**单独跑必过**。
  根因是渲染用例里的真实异步（图片解码 / `runAsync` drain）在全量负载下的时序抖动，
  不是功能回归。处理方式：**先单独跑一遍确认**；功能回归以定向批次为准（那些批次稳定全绿）。
- **导航枚举**：`lib/widgets/bottom_nav.dart` 的 `ReadFlowTab` 顺序必须与 `app.dart` 的 `IndexedStack.children` 一一对应，改一处要同时改另一处。
- **发布**：bump `pubspec.yaml` 的 `version: X.Y.Z+NN`（四段都比较，只升 build 也算新版）；只打 arm64；`aapt dump badging` 核对 versionName/Code；`sha256sum` 与 Release digest 对齐；`mapping.txt` 归档到 `tool/symbols/<版本>/`。完整 8 步见 README「发布流程 checklist」。
- **提交被大小钩子拒**：`.git/hooks/pre-commit` 调 `tool/check_file_size.sh`，单文件 >20,000 字节（≈5,000 token）直接拦下 —— **照报错把这个文件按功能拆成几个**再提交，不要加跳过。历史超标清单见 `docs/05-2026-12_整理/TIDY-HOOK-AGENTS.md`。钩子在 `.git/hooks`、不入库，换机器要按报告重装。
- **文档导航**：`docs/README.md` → `docs/横向索引-按功能域看各版本痕迹.md` → `docs/_功能域索引/<域>.md` → 时间区具体文档。带「⚠️ 历史文档」横幅的只当记录，不照着执行。根目录 `PLAN.md`（约 10 万字节）是长线状态，别通读。

## 动手前

- 写新函数/新规则前先搜现有实现（`lib/services/`、`lib/widgets/` 多半已有）；同一条业务规则只留一处出处。
- 改完写清验证命令与结果；不 commit、不 push，除非用户明确要求。
