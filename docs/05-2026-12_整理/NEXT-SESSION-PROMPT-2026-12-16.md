# 新对话开局提示词（2026-12-16 交接）

> 用一段话把新会话"接"上。直接复制下面代码块里的内容作为第一条消息即可。

```
继续做 AI上外语 / ReadFlow（D:\readflow，Flutter Android，用户 xi283 中文）。

先读这三份（按顺序）：
1. docs/05-2026-12_整理/HANDOVER-2026-12-16.md（交接：已发版本、待办、根因线索、工作方式）
2. docs/05-2026-12_整理/PLAN-READER-v2.40.md（阅读器方案，已拍板：默认 A 全玻璃、B 纸面皮肤放主题规划、工具箱保留）
3. docs/05-2026-12_整理/DESIGN-PITFALLS.md + THEME-ROADMAP-2026-12-16.md

当前状态：最新版本 2.38.0+116（tag v2.38.0），HEAD=7c276e1，工作区干净已推送；
桌面上只留 ReadFlow-v2.38.0.apk。这一批是 v2.39.0，要做完这四件事（用户 2026-12-16 原话）：
① 阅读器重做完成（两套皮肤：A 全玻璃默认 / B 纸面正文+玻璃外壳；工具箱保留并优化各工具定位/使用方式/交互，
  效果图在 docs/ui-preview/plan/reader-style-*.png，样式与 V4Skin/Rf 对齐）；
② 材料中心"死数据"：每日精读与搜索材料不更新、没有发布时间 → 接上发布时间、刷新/TTL、能真的更新；
③ 材料中心全局 UI + 每个分类页面 UI 重新设计（按 Rf 设计系统，先出真实渲染图再实施）；
④ 听力材料有封面时也要让 AI 爬取（复用 material_cover_backfill 的 og:image 抓取思路）。

工作方式（必须守）：
- 一批 = 一次构建 = 一个版本；发布前 analyze lib 必须 0 error/0 warning；定向批次测试全绿；
  动前端要出浅/深真实渲染图并 read_image 亲眼看；测试照用户操作顺序写行为测试，不用静态字符串守门。
- 子代理最多 2 个并发、复用熟手：b4-input（材料中心/输入域）、b4-listen（听力）、b2-freewrite（输出）；
  brief 写进 docs/05-2026-12_整理/BRIEF-*.md，消息只发一行"读 xxx"；子代理不 commit，Lead 集成/验证/构建/发布。
- flutter 命令：& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && timeout 900 tool/lockrun.sh test <文件> --no-pub --timeout 180s"；
  analyze 只看日志里 error •/warning •，退出码不可信；widget 测试真实 I/O 用 tester.runAsync，
  tearDownAll 不 await Hive.close()；重异步页面一个用例一个测试文件；新文件别超 20KB（提交钩子会拦）。
- 发布：bump pubspec → analyze → 测试 → build apk --release --target-platform android-arm64 → aapt 核对 →
  sha256 === Release digest → 桌面只留新 APK（删旧）→ tool/symbols/<ver>/mapping.txt → commit/tag/push（网络失败重试）→ gh release create。

先写 docs/05-2026-12_整理/PLAN-v2.39-2026-12-16.md 与各 brief，再开工；做完统一发 v2.39.0。
```
