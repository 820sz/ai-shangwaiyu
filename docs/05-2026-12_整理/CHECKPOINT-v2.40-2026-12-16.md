# CHECKPOINT · v2.40.0 中途暂停（2026-12-16 17:00 · compact 前）

> 用户要求：「先暂停一下后台任务，做一个规划回顾梳理，整理项目区，我对你进行一次 compact」。
> **当前状态：W1–W5 全部写码/测试/实图/文档收口；未 commit、未发布；`pubspec.yaml` 仍是 2.39.0+117。**
> 三个子代理（b2-freewrite / b4-input / b4-listen）全部空闲；无 flutter 测试进程；`.buildlock` 已释放。
> 恢复后从 §5「发布步骤」继续，先读本页 + `HANDOVER-2026-12-16-v2.39.md` §3。

## 1 一句话回顾

四条用户需求（阅读器顶栏收起/译文/丰富形式提示；按方向找彻底重做；助理每日任务；听力同步文稿+原文大图）**全部实现**，另恢复今日精读横滑轮播。4 个前端域的浅/深真实渲染已逐张 `read_image` 看过；数据层/行为测试 Lead 已抽跑全绿；`analyze lib` 0 error / 0 warning（19 条 info）。**剩下纯发布工作**：最终批次复跑、写 RELEASE/HANDOVER、bump、构建、校验、commit/tag/push/Release。

## 2 已完成（W1–W5）

| 工作流 | 落地 | 测试/实图 | 文档 |
|---|---|---|---|
| **W1 阅读器**（Lead） | 顶栏改叠层浮层：下滑上滑淡出（220ms）/上滑回顶回来，渐隐底防压字，程序化跳转不收起；译文整宽卡（去左竖列/右菜单列，头部「中译」+追问/重翻图标，15 号/1.72）；丰富形式开始/完成/失败统一 SnackBar（「正在生成…排在文末/第 N 节末尾」「生成完毕+查看」「失败+重试」），块锚点滚动；`material_blocks` 加测试注入；`waiting.dart` RichText 显式继承字体；`reader_paper` 译文令牌 15/1.72；`_topBar` 固定 52 高 + 内容顶部让位 | `reader_v240_{topbar,translation,richform,render}_test`（3 行为 + 8 渲染）；旧 v239 阅读器批次 26 条；10 张实图 `v240-reader-{topbar-visible,topbar-hidden,translation,richform-toast,richform-done}-{light,dark}` | `BRIEF-v240-reader.md`、`DESIGN-PITFALLS` L13-L16/T14-T15、`INDEX.md` |
| **W2 按方向找**（b4-input） | 按题材/形式/场景（含整个方向）改**公开源聚合**：NPR 主题 feed、ScienceDaily、Phys.org/TechXplore、Smithsonian、Ars、The Verge、WIRED、Fast Company、Gutenberg、arXiv；文章级过滤（拒栏目页/站点简介/促销/非英文/无文章 URL）、去重、每源/来源名封顶、整方向每子分类保底、时间新→旧；`title` 英文原题 + `titleCn` 批量译名（Hive 缓存 30d/失败 6h/上限 500/并发合并）；卡片只留中文主标题+英文副题+来源+日期+开始读/收藏/溢出；元信息卡 2 行 + 换一批（池内下一批，删底部分页/继续找更多）；源失败行可重试；空/错误态去重；「我的」单页隐藏分页；`need` 保留旧搜索；打开正文清导航残渣、入库 `title_cn` | `v240_material_direction_{quality,text,select,pool}` 纯逻辑 56；`material_title_translation` 12；`material_channel_test` 38；旧 channel 行为 9 文件 15；新行为 4 文件（translate/open_save/exam/need）；`material_channel_render_test` 4 用例（8 张实图）；Lead 抽跑：9 文件 60 + 10 channel 文件 51 + render 4 全绿；8 张实图 `v240-direction-{discover,mine,empty,error}-{light,dark}`（已逐张看） | `MATERIAL-DIRECTION-v240.md`(19.7K) + `MATERIAL-DIRECTION-v240-SOURCES.md`(16.1K) 回答用户四问；`INDEX.md` |
| **W3 首页轮播**（b2） | 今日精读改真 `PageView.builder`（viewportFraction 0.93、邻卡露边 24px、跟手、箭头 animateToPage、`1/N`、换一批回第 1 张、单条不露边）；拆 `material_hub_daily_card.dart`；`material_hub_home_view` 只认 depth==0 防轮播通知误触发紧凑条；`MaterialCover/ArtCover` 加 `showKindText`（默认 true，首页 false → 去掉封面右下重复类型）；原文链接灰字 | `v240_material_home_carousel` 5、`v240_cover_kind_text` 4、`v240_material_home_render` 9 场景（8 张 `v240-material-home-*` + 旧 preview harness）；`material_hub_test` 14；b2 最终批 128/128 | `BRIEF-v240-material-home.md`；`INDEX.md` |
| **W4 助理每日任务**（b2） | 新 `tutor_daily_plan.dart`（纯逻辑：≤5、同标题/同 kind 去重、已完成/自建不再派、跳过排后）+ `tutor_daily_plan_store.dart`（ensure 每天最多自动一次+并发合并；refresh 删未完成 auto、保留 custom/已完成、按当前数据重排；clear 未完成→skipped+当天不回填；跨天旧 pending/active→expired）；复习限流 30 词（「先复习 30 个到期词」/3 分钟/理由写剩余）；首页段头显眼「换一批/清空」+确认；自定义任务行（标题完整 2–3 行、理由 2 行、分钟/进行中）；Hero 空态三口径 + `metaMaxLines:2`；复盘页同服务；**修** `_addCustomTask` controller 提前 dispose 真 bug（独立 `_AddCustomTaskDialog`） | `v240_tutor_daily_plan` 14、`v240_tutor_home_clear`、`v240_tutor_home_refresh`、`v240_tutor_review`；`v240_tutor_home_render` 6 图；Lead 复跑 W4 行为 17 条 + render/旧套件 97 条全绿；b2 21/21、128/128；6 张 `v240-tutor-today-{light,dark,cleared-*,refreshed-*}` 已看 | `BRIEF-v240-tutor-daily.md`；`DESIGN-PITFALLS` L17-L18/T16-T18 |
| **W5 听力**（b4-listen） | `listening_transcript*` 服务：NPR 真实形态 `body.has-transcript` + `/transcripts/<storyId>`；直连→官方 fetch 回退；HTML/Markdown 解析/去噪/说话人/句切分；朗读权重比例时间轴；Hive 缓存 30d/失败冷却 24h/无文稿 30d/并发合并/切集 epoch；**无文稿 rerun 用官方搜索按标题找原集文稿**（截图那集原集 `/transcripts/1211483966`）；播放页「01 录音稿」固定高 300 全文，当前句 accent+粗+淡底+左条、自动跟随可关、点句 seek、全文弹层；无文稿如实；`listening_artwork*`：RSS/og:image/正文图候选、解 brightspot→S3、下载字节本地缓存、RSS 有图也升级原文图；`FeedParser.imageOf` 收无扩展名 `itunes:image`；200 大图；页头拆「听力 · NPR / Life Kit」；日期 `parseFeedPublished`+`materialDateFormatDay`；区块号顺延 | `listening_transcript` 14、`_search` 4、`_parse` 11、`artwork` 12、`artwork_parse` 10、`display` 7、`feed_parser` 6、`player_transcript` 3、`transcript_state` 4、`player_cover` 6、`v240 render` 3；b4 最终 `listening_*+feed+gates` 220/220、material 侧 182/182；Lead 抽跑 47 条全绿；6 张 `v240-listening-{transcript,artwork,no-transcript}-{light,dark}` 已看 | `BRIEF-v240-listening-transcript.md`、`DESIGN-PITFALLS` D6/T17、`INDEX.md` |

## 3 规划回顾（好在哪 / 踩了什么 / 下一批建议）

**做得好的**
- 先写 PLAN + 5 brief + 共享任务板，再并行；四块边界清楚，冲突少（唯一共享件改动都先报 Lead：`showKindText`、`RfHeroCard.metaMaxLines`、`waiting.dart`、`rf_cards.dart`、`material_cover/art_cover`）。
- W2 先预览→Lead 看→改 4 点→落生产；用户最痛的「按方向找」从根因（泛词搜出栏目页）改成公开源聚合，8 张实图能直接给用户看。
- W4 把「每日计划」生命周期收进服务；清空/换一批/跨天结算/复习限流有真实 DB 行为测试；同时抓出两个真 bug（controller dispose、`_ShowDialog` 后刷新被打断）。
- W5 的 NPR 原集文稿回退让用户截图那集也有望出文稿（原集 URL 已实测 200）。

**踩过的坑（都已写进 DESIGN-PITFALLS）**
- 顶栏 overlay 没底色 → 文字从按钮下穿过（L13）；程序化跳转被当"下滑"把顶栏收掉（L14）；悬浮 SnackBar 压工具坞（L15）；译文三列 Row 挤窄（L16）；弹窗 controller 提前 dispose（L17）；Hero 单行 meta（L18）；RichText/ SnackBar 字体方块（T14）；提示条动画未结束就 tap（T15）；`_ensureInFlight` × `runAsync` 死锁（T16）；`Image.file`/Hive 收尾抢队列（T17）；测试凭记忆写建议标题（T18）；方向页泛词搜索（D5）；RSS itunes:image 无扩展名被丢（D6）。
- 多 agent 并发的两个操作性坑：① 某个 flutter 测试挂住会占 `.buildlock` 很久，要 `Get-CimInstance Win32_Process` 看命令行定位并 kill 进程树（本次 kill 过 b4-input 的 `material_channel_render_test`、b2 的 `v240_tutor_home_clear_test`）；② 测试收尾用 `Hive.close()`+删目录/加 timeout，不要用 `Hive.deleteFromDisk()`（fake zone 会挂）。
- **16:49 发生过一次 8 张 `v240-direction-*.png` 变成 1 字节**；Lead 16:56 重跑 `material_channel_render_test.dart` 已恢复（400KB 级）。发布前若再出图/跑 render，务必 `Get-ChildItem` 检查长度，别只信测试绿。

**下一批建议（非本批）**
- 材料方向：给旅行/语言补更多可达源（如实测可行）；真题供给更稳；方向池内"换一批"与刷新可再考虑体验；WIRED/FastCompany 偶发超时/429 的长期容错。
- 听力：列表/收藏缩略图（需 `RfListRow` 加 leading 或自建行）；官方 fetch/search 真机抽样；S3 大图慢网下载可加进度/超时提示。
- 助理：首页换一批后复盘行 planned 数字等下一次重载再更新；清空后同数据再换一批"跳过优先换别的、不够再补"造成的同名新待做可在 UI 上说明。
- 阅读器：如用户还想"工具坞也随滚动收起"，可再做一次；当前只收顶栏。

## 4 待你/我确认的遗留（不阻塞发布）
- `test/material_channel_w1a_render_test.dart` 已删除（W1a 旧「已过滤 N 条」语义，已过期且会挂；旧图 `channel-form.png`/`channel-filtered.png` 保留在盘上）。`v239_material_channel_preview_*` 未重跑（旧预览组件未改），不纳入最终批。
- 旧 `v239_material_home_render_test.dart` 已删（由 v240 render 替代）；`v239-listening-cover-*` / `v238-listening-player-*` 被重出为含录音稿/200 大图的新形态，`INDEX.md` 已注明。
- `material_channel_render_test.dart` / `test/v240_tutor_*` 等新测试均 <20KB；已跟踪老文件（`material_channel_render_test.dart` 21.5K、`material_channel_test.dart` 21.6K、`material_reader_screen.dart` 100K+）不受新文件钩子。
- `ANALYZE` 仍有 4 条新 info（`material_channel_screen` 2 条 brace、`material_direction_pool`/`material_title_translation` 各 1 条 initializing formal）+ 15 条既有 info；全部 info，**0 error / 0 warning**。
- 设计/测试文档已写：`MATERIAL-DIRECTION-v240.md`、`MATERIAL-DIRECTION-v240-SOURCES.md`、`BRIEF-v240-*.md`、`PLAN-v2.40-2026-12-16.md`（19,926B）、`DESIGN-PITFALLS.md`（L13-L18/T14-T18/D5-D6）、`INDEX.md`（v2.40 段）。
- **还没有**：`RELEASE-2026-12-16-v2.40.0.md`、`HANDOVER-2026-12-16-v2.40.md`；`AGENTS.md` 版本仍是 2.39.0+117；`pubspec.yaml` 未 bump；未 commit/tag/push；桌面仍是 `ReadFlow-v2.39.0.apk`；`tool/symbols/2.40.0/` 未建。

## 5 恢复后的发布步骤（按顺序）

1. **确认状态**：`git status --short`；无 flutter 进程；`.buildlock` 不存在；`Get-ChildItem docs/ui-preview/real/v240-direction-*.png` 长度正常（不是 1 字节）。
2. **最终集成批次**（先 analyze，再分批串行；单条命令包 `timeout`，全部 `tool/lockrun.sh`）：
   - `bash tool/lockrun.sh analyze --no-pub lib` → 期望 **0 error / 0 warning**（info 可留）。
   - 阅读器：`test/reader_v239_{dock,layout,palette,progress,skin_back,skin,toolbox}_test.dart test/reader_v240_{topbar,translation,richform}_test.dart test/reader_followup_ui_test.dart`（行为）+ 渲染单独跑 `reader_v240_render_test.dart`（跑完检查 10 张长度）。
   - 材料：`test/v240_material_direction_{quality,text,select,pool}_test.dart test/v240_material_title_translation_test.dart test/material_channel_{test,paging,swap,swap_empty,auto_refresh,auto_failure,fresh_snapshot,pull_refresh,auto_switch,hide,query,ttl}_test.dart test/v240_material_direction_{need,open_save,exam,translate}_test.dart test/v240_material_home_carousel_test.dart test/v240_cover_kind_text_test.dart test/material_hub_test.dart test/material_center_* test/material_result_* test/material_discovery_* test/material_daily* test/original_search_test.dart test/material_source*_test.dart test/content_quality_test.dart test/html_text_test.dart`；渲染单独跑 `v240_material_home_render_test.dart`、`material_channel_render_test.dart`（跑完检查 8 张）。
   - 助理：`test/v240_tutor_{daily_plan,home_clear,home_refresh,review}_test.dart`（已有 17 绿）+ `test/tutor_{pages,briefing,insights,engine}_test.dart`（已有 97 绿）；渲染 `v240_tutor_home_render_test.dart` 重出 6 张。
   - 听力：`test/listening_*_test.dart test/feed_parser_test.dart test/feed_date_test.dart`（b4 已 220/220）；渲染 `listening_v240_render_test.dart`。
   - 闸门：`test/theme_test.dart test/ui_copy_lint_test.dart`；如时间允许 `test/input_home*` 与 `test/material_hub*`。
   - 记录每批结果（建议写 `build/final_v240_*.log`），尤其别让 `material_channel_render_test`/`v240_tutor_home_clear_test` 再挂；若挂先看 `Get-CimInstance Win32_Process` 命令行并 kill 进程树，别空等。
3. **文档**：
   - 写 `docs/05-2026-12_整理/RELEASE-2026-12-16-v2.40.0.md`（<20KB：四条需求、关键落点、验证数字、承诺的界面入口、未做/限制）。
   - 写 `docs/05-2026-12_整理/HANDOVER-2026-12-16-v2.40.md`（<20KB：§0 发布记录、§1 这次发了什么、§2 关键落点、§3 验证、§4 已知没做、§5 下一批建议、§6 坑）。
   - `AGENTS.md` 当前版本 → `2.40.0+118`；`README.md` 只有 checklist 无需改（如提到版本则改）；`PLAN.md` 可不动（长线状态）。
   - `docs/ui-preview/real/INDEX.md` v2.40 段已写；发布后核对图片都存在；`docs/05-2026-12_整理/README.md` 若需要可加本页/RELEASE 链接。
   - `MATERIAL-DIRECTION-v240.md` 状态"未 commit"可在发布后改一句（可选）。
4. **Bump/构建**（参考 `HANDOVER-2026-12-16.md` §3）：
   - `pubspec.yaml` → `2.40.0+118`；`flutter build apk --release --target-platform android-arm64 --no-pub`（走 `tool/lockrun.sh`，日志 `build/apk_build.log`）。
   - `aapt dump badging build/app/outputs/flutter-apk/app-release.apk` 核对 `versionName 2.40.0` / `versionCode 118`。
   - 复制到桌面为 `ReadFlow-v2.40.0.apk`，**删除桌面的 `ReadFlow-v2.39.0.apk`**（桌面只留最新）；`sha256sum` 本地/桌面/Release digest 对齐。
   - `tool/symbols/2.40.0/mapping.txt` 归档（`build/app/outputs/mapping/release/mapping.txt` → `tool/symbols/2.40.0/mapping.txt`；已有的 2.39 保留）。
5. **提交/发布**：
   - `git add -A`（确认没有 build/、没有 1 字节图；新文件 <20KB；`check_file_size.sh` 会跑；`docs/05-...` 新文档已 <20KB）。
   - commit（feat(v2.40.0) 说明四条 + 验证数字）→ tag `v2.40.0` → `git push origin master --tags`（网络 reset 就重试 3–5 次）。
   - `gh release create v2.40.0 ReadFlow-v2.40.0.apk --title "v2.40.0 · 阅读器顶栏收起/整幅译文 · 按方向找重做 · 今日精读轮播 · 助理每日任务 · 听力同步文稿+大图" --notes-file docs/05-2026-12_整理/RELEASE-2026-12-16-v2.40.0.md`。
   - 发布后把 tag/commit/Release/APK 大小/sha256 写进 HANDOVER §0，docs 提交并 push。
6. **最终回复用户**：四条需求逐条「设备上怎么点」+ 关键设计回答（按方向找的运作/标准/前端/slop 清单/质量定位需求——引用 `MATERIAL-DIRECTION-v240.md`）+ 验证数字 + **诚实未做/建议真机点一次**（官方 fetch/search 文稿、方向 feed 联网、S3 大图、真题供给、列表缩略图没做）。

## 6 关键命令/定位速查

- 版本/文件：`pubspec.yaml`；`AGENTS.md:10`。
- 构建产出：`build/app/outputs/flutter-apk/app-release.apk`；`build/app/outputs/mapping/release/mapping.txt`。
- 发布步骤原文：`HANDOVER-2026-12-16.md` §3；checklist：`README.md` 发布流程。
- 阅读器：`lib/screens/input/material_reader_screen.dart`（`_buildReaderBody` / `_readerTopBar` / `_buildTranslationArea` / `_generateBlock` / `_scrollToBlock`）；`reader_paper.dart`（`ReaderType`）；`material_blocks.dart`（`debugGenerateBlocksOverride`）；`waiting.dart`。
- 按方向找：`lib/services/material_direction_*.dart`、`material_title_translation.dart`、`material_channel_screen.dart`、`widgets/material_direction_card.dart`；文档两篇。
- 首页轮播：`material_hub_daily.dart` + `material_hub_daily_card.dart`；`material_cover.dart`/`art_cover.dart` 的 `showKindText`。
- 助理：`tutor_daily_plan.dart` + `tutor_daily_plan_store.dart`；`tutor_home.dart`（`_AddCustomTaskDialog`、`_refreshPlan`、`_clearPlan`）；`tutor_review_screen.dart`；`rf_cards.dart`（`RfHeroCard.metaMaxLines`）。
- 听力：`lib/services/listening/listening_transcript*.dart`、`listening_artwork*.dart`、`listening_display.dart`；`screens/input/listening/listening_transcript_panel.dart` 等；`feed_parser.dart imageOf`。
- 任务板：task-1..5 completed；task-6（发布）待领；子代理都空闲，可随时 `send_message` 唤醒修单个问题。
