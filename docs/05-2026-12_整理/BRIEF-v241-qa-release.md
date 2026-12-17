# BRIEF-v241-qa-release · W6 模拟机实截 + 集成验证 + v2.41.0 发布（Lead）

> 本文件是 Lead 的验收/发布 runbook，子代理只需读各自 brief；与 `PLAN-v2.41-2026-12-17.md` 配套。

## 1 模拟机（AVD `rigong_test`）
- 已存在 AVD：`rigong_test`，android-36 google_apis x86_64，1080×2400 @420dpi。启动（headless）：
  `& "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe" -avd rigong_test -no-window -no-boot-anim -no-audio -no-snapshot -gpu swiftshader_indirect`（后台 job；别 kill 除非重启用）。
- `adb`：`$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe`。当前设备 `emulator-5554`。等 `getprop sys.boot_completed = 1`。
- **为什么不能用 release APK**：项目只发 arm64；x86_64 模拟机缺 `libflutter.so/libapp.so` 的 x64 版本，v2.40 release 安装后闪退（`System.load` UnsatisfiedLinkError）。模拟机改用同代码 debug x64 包：
  `bash tool/lockrun.sh build apk --debug --target-platform android-x64 --no-pub`（走锁；日志 `build/emu_build.log`；产物一般 `build/app/outputs/flutter-apk/app-debug.apk`）。构建期间别让子代理跑 flutter 测试抢锁；统筹。
- 安装：`adb install -r build/app/outputs/flutter-apk/app-debug.apk`；启动：`adb shell am start -W -n com.readflow.readflow/.MainActivity`；等待 6–10s 后截图。
- 截图：`adb shell screencap -p /sdcard/s.png` + `adb pull /sdcard/s.png <path>`（不要用 `adb exec-out ... >` 在 PowerShell 重定向，可能损坏二进制）。用 `read_image` 亲看每张。
- 交互：`adb shell input tap X Y` / `swipe` / `text` / `keyevent`。截图 1080×2400，坐标按图。系统语言/深色模式；阅读器内浅/深主题用 App 内设置。
- 数据：模拟机是全新数据（未装 ReadFlow）。装 v2.41 后用 UI 走真实路径（公开 feed 方向页、今日精读、公开文稿听力；无 Key 时 AI 搜索/译名/ASR 不实时，分别用注入测试/渲染确认，并在最终回复说明真机确认点）。要复现「旧快照污染」等：用单元/行为测试 + 渲染；模拟机截新链路（新快照带封面/中文标题由缓存/真实译文，视 Key 而定）。
- 截图归档：`docs/ui-preview/emu/v241/`（文件名说明状态 + 浅/深）；反馈原图在 `docs/ui-preview/emu/v240-feedback/`。每张看过后在最终回复/交接里引用。模拟机不是真机；最终真机项（需要用户 Key 的 AI 搜索/译名/ASR/大图慢网）如实列。
- 构建 x64 debug 可能和 release 产物路径冲突：用 `--target-platform android-x64` 后记住 `app-debug.apk` 与 release 的 `app-release.apk` 不同；最终发布仍重新 `build apk --release --target-platform android-arm64 --no-pub` 并 `aapt` 核对 2.41.0/119。

## 2 集成验证顺序（v2.41）
1. 子代理回报后：`git status` 检查改动/大小（新文件 <20KB）；`analyze --no-pub lib` 0 error/0 warning。
2. 分域定向测试（全部 `-j 1`、`tool/lockrun.sh`、超时）：reader v241 + 旧 reader 回归；direction/旧 channel 行为 + 新 AI 搜索/旧快照/封面；find/need + result list/free search 旧回归；listening 旧 185+新转写/缩略图/封面；copy 改动相关；`theme_test`/`ui_copy_lint_test`。
3. 渲染重出：`reader_v241_render_test`、`material_channel_render_test`（8 张更新+可能有新）、`v241_need/find`、`v241_listening_*` 等；跑完 `Get-ChildItem docs/ui-preview/real/v241-*.png` + v240 相关文件看长度（别出 1 字节/小文件，防止上次截断事故）。用 `read_image` 亲看关键图。
4. 模拟机：构建 x64 debug → 安装 → 走查/截图（v2.40 基线可选，先确保 v2.41 各项实截；用户原图是 v2.40 问题证据）。
5. 文档：`RELEASE-2026-12-17-v2.41.0.md` 用大白话（先看 copy-auditor 的 PLAIN-DRAFT；按「发生了什么变化→你可以怎样体验」组织，少技术词；列真实已做/未做）；`HANDOVER-2026-12-17-v2.41.md`（§0 发布记录、§1 这次什么、§2 落点、§3 验证、§4 未做/真机确认、§5 下一批、§6 坑）；`docs/05 README`、`INDEX`、`DESIGN-PITFALLS` 增补；`MATERIAL-DIRECTION-v241.md` 由 b4-input 提供后纳入。
6. 发布：bump 2.41.0+119（`pubspec.yaml`、`AGENTS.md`）→ 最终 analyze + 定向测试 + 模拟机截图 → build arm64 `--release --target-platform android-arm64 --no-pub` → `aapt dump badging` 核对 versionName/code → 复制桌面 `ReadFlow-v2.41.0.apk`、删除 `ReadFlow-v2.40.0.apk`（确认绝对路径）→ sha256 与 Release digest 对齐 → 归档 `tool/symbols/2.41.0/mapping.txt` → commit/tag `v2.41.0`/push → `gh release create v2.41.0 ... --notes-file docs/.../RELEASE-...md` → 回填 HANDOVER §0 + docs 再提交 push。
- 不 commit 前：确认没有 build/、没有 1 字节图、无残留 flutter 进程/锁。所有新文件（文档/源码/测试）<20,000 字节。

## 3 上批经验/坑
- 渲染测试偶发 pending timer：`SkeletonLines` 的入场 Timer 必须 dispose 取消（上批已修）；后台 DB 写入 fire-and-forget 要在 render 测试收尾等落库。
- 全量测试可能偶发渲染时序挂，单跑常过；以定向批次为准，但本批以模拟机实截为准。
- 文档 >20k 会被 pre-commit 拦；新文档规划在 15–19KB 内，超了先剪。
- 用户最烦「AI slop 小字」和「更新说明看不懂」：RELEASE 正文只写用户能感知的变化与怎么试；不要写内部文件路径/测试计数当主体（可有一小段「验证/已知限制」但用大白话）。不要把「未做」藏起来。
- 模拟机 adb 操作不要和子代理 flutter 抢锁（adb 独立）；构建/测试期间不要同时做大量 CPU 重活。
