# 前端坑账本 · DESIGN-PITFALLS（2026-12-14 建；2026-12-16 v2.39 补充 L9-L12 / T10-T13 / D1-D3；v2.40 补 L13-L18 / T14-T18 / D5-D6）

> 为什么有这页：用户 12-14 明确说「设计的原则、bug 经验这些也要注意收集，因为后面要让你开发
> 几套主题，到时候就不能再重复犯前端这些坑」。
> 规则：**踩过的坑写进这里，下次动前端之前先读**。每条都要能追溯到一次真机反馈或真实渲染。

## 一、布局 / 滚动（真实用户踩过的）

| # | 坑 | 症状（用户看到的） | 正确做法 |
|---|---|---|---|
| L1 | 页头钉在 `Column` 固定行里 | 「输入/输出」大字一直悬浮，下滑不动 | 页头必须是**滚动内容的一部分**（`CustomScrollView` + `SliverToBoxAdapter`），滚过阈值才用迷你玻璃条接住标题 |
| L2 | 大块信息放在滚动容器之外 | 错误档案「待处理 8 / 93 次 / 三条排行」永远钉在顶部，列表被挤成一条缝 | 统计条、筛选条一律放进**同一个滚动区**；只有"操作"才留在底部条 |
| L3 | 编辑框 `maxLines` 随便给大值 | 长文时编辑框铺满整屏，手指在框里滑页面不动 → 用户说"卡死" | 编辑框**固定高度、框内自滚**；页面自己滚 |
| L4 | 提交结果渲染在可视区之外 | 点「批改」后什么都没变 → 用户说"没反应" | 提交成功后 `Scrollable.ensureVisible` 把结果滚进视野；同时给一句提示 |
| L5 | 按钮只是换状态没有可见反馈 | 「改一版」点了像没反应 | 至少两处可见变化：标题/提示条/滚动位置 |
| L6 | 胶囊/按钮行与下面字段贴太近 | 输入框标签被 pill 底盘压住 | 段与段之间留 `RfGap.xs`；靠渲染图验收，不靠肉眼读代码 |
| L7 | 文本按钮（TextButton）当整行入口 | 游离的文字按钮和全 App 的"列表行"语言不一致 | 整行操作一律 `RfListRow`（标题+副标+chevron） |
| L8 | 副标题超一行 | RfListRow 的 subtitle 只显示 1 行，长文案被截成"…" | 副标控制在 ~16 个汉字；要长文案就换块级说明 |
| L9 | 底部弹层用半透明玻璃底（`alpha 0.96~0.97`） | 弹层后面的正文**透出来**，工具箱/设置像"糊了一层灰" | 弹层面用**不透明** `s.surface`；玻璃感交给 28 圆角 + 1px 高光边 + 柔影 + 背后的 RfBackdrop（v2.39 实测，0.97 也会透字） |
| L10 | B 纸面皮肤正文滚到屏幕底部，从悬浮玻璃工具坞下透出来 | 工具坞里看到正文残影，字和图标打架 | 底部铺一层 `page → 透明` 的**纸色渐隐**（高约 104 + 安全区）盖住正文；列表底部 padding 留够 `84 + 安全区`。全玻璃皮肤靠玻璃纸卡自己裁边，不需要 |
| L11 | 悬浮玻璃工具坞用整条不透明顶条来"不压字" | 顶条厚、和 Rf 语言不一致 | 顶栏改成几枚玻璃圆钮浮在页面底上（返回 / 进度胶囊 / Aa），正文从顶栏 Row 下面开始滚；工具坞同理（悬浮、底部留 ~10px） |
| L12 | 段落小标/译文小标沿用旧 C 的 8.5/10.5 号 | 小字发虚、和全局字阶不一致 | 阅读器小标也守 Rf 最小 12（badge 11）：chunk 小标 12、译文小标 10.5+；正文默认 17/1.8（对齐方案稿 A/B） |
| L13 | 顶栏做成叠层但**没有底色** | 下滑后正文从顶栏按钮下面穿过：返回/进度/Aa 直接压在字上（v2.40 第一次渲染实拍） | 叠层顶栏必须带**渐隐底**（玻璃皮肤 = `alphaBlend(s.glass, pageBg)`，纸面 = `p.page`；顶部不透明、向下 10px 渐隐到透明），正文初始顶部让出 `顶栏高 + 间距`。收起时整块（含渐隐）一起滑走 |
| L14 | 程序化跳转（进度菜单「跳到底部」/目录/「查看」）也按"下滑"处理 | 跳到底后顶栏被收掉，用户想再点胶囊回顶时找不到按钮（v2.39 进度测试失败） | 程序化 `jumpTo/animateTo` 期间 `_suppressTopBarHide=true`：跳的过程保持顶栏可见，跳完恢复；只有**用户手滑**向下才收起。跳完下一帧重置 `_lastScrollOffset`，避免下一次手滑被当成反方向 |
| L15 | 悬浮 SnackBar 默认贴底，阅读器有底部工具坞 | 提示条压在工具坞上/被挡住，「查看/重试」点不到（v2.40 richform 测试实拍） | 阅读器里的 SnackBar 统一 `margin: fromLTRB(16,0,16, 96 + 底部安全区)`，抬到工具坞上方；开始/完成/失败都走同一个 `_showGenerationSnack` |
| L16 | 译文卡用「左标签竖列 + 正文 + 右菜单列」的三列 Row | 390dp 宽下中文被挤成细长条、一屏放不下几句（用户 2026-12-16 截图） | 译文用**整宽卡**：头部一行放 `中译` + 追问/重翻小图标（只占 2 个 32px 位），正文 15 号/1.72 占满整宽；不要再给标签/菜单各留一列 |
| L17 | `showDialog` 返回后立刻 `dispose()` 两个 `TextEditingController` | 弹窗退场动画还在 build `TextField` → `A TextEditingController was used after being disposed`，后续刷新被异常打断（v2.40 加自定义任务的真实 bug；测试里表现为「加进去的任务不出现」） | 弹窗做成 `StatefulWidget`，controller 归它自己持有、在它的 `dispose()` 释放；`Navigator.pop` 回结果 record，由调用方落库/刷新。不要在调用方法里手动 dispose 对话框里的 controller |
| L18 | Hero 的 `meta` 只给一行 | 助理页「今天」建议被截成「…从下面任意一件小事开始，做…」（用户：显示了一点点后面就省略，UI 利用率低） | `RfHeroCard` 加可选 `metaMaxLines`（默认 1，兼容其它页）；助理 Hero 传 2~3 行，并让文案本身简短；标题/任务行同样不要用单行 `RfListRow` 硬塞长文案 |

## 二、材质 / 视觉

| # | 坑 | 正确做法 |
|---|---|---|
| V1 | 用"白 75%→透明渐变"冒充玻璃 | 真玻璃 = `BackdropFilter` 模糊 + 半透明底 + 1px 细边（`RfGlass.hairline`） |
| V2 | 直接写死颜色 | 一律走 `V4Skin`/`RfType`；`theme_test` 有硬编码浅色闸门 |
| V3 | 页面成了"卡片墙" | 每屏最多 1 张 `RfHeroCard`；其余用玻璃 `RfCard`；≤1 个 primary 按钮 |

## 三、状态 / 数据

| # | 坑 | 正确做法 |
|---|---|---|
| S1 | 聚合表当明细用 | `error_tags` 是聚合表 → 详情缺上下文；要"回原处"必须**写入时存引用**（见 `ErrorEvidence`） |
| S2 | 列表用富文本当副标 | 副标只放一句短说明，别塞完整句子 |
| S3 | 推荐结果写死/缓存后不更新 | 要有"不感兴趣账本 + 换一批 + 按天轮换"，并且**可逆** |
| S4 | 后台异步任务在退出页面后不停 | 页面的 `dispose` 必须停掉自己发起的声音/轮询（AI 朗读正在犯这个错） |
| D1 | 拿 `DateTime.tryParse` 解析 RSS `pubDate` | RSS 2.0 是 RFC 822（`Mon, 15 Dec 2026 10:00:00 +0000`），`tryParse` **全部返回 null** → "没有发布时间"；统一走 `lib/services/feed_date.dart` 的 `parseFeedPublished`（RFC 822 + ISO 8601，统一转本地时区） |
| D2 | 快照只存不刷新（无 TTL） | `MaterialChannelStore.loadSnapshot` 无过期判断 → 用户永远看到旧结果；TTL（12h）过期要**自动替换刷新**（保留旧结果直到新一批到，失败如实保留），下拉刷新要真的联网 |
| D3 | 打开候选时写死 `sourceId:'npr'` | 加多源后 gutenberg/arxiv 等会走错抓取器；候选数据必须带 `sourceId` 并在 `OriginalHit` 里原样传 |
| D4 | 今日精读候选池只有 2 个源 + 书架 | 书架未读完那几篇天天在池里 → 看起来"不更新"；扩到实测可达的多源（npr/nasa/sciencedaily/gutenberg/arxiv）、按发布时间新→旧 + 当日缓存 TTL + 换一批真换 |
| D5 | 「按方向找」把泛英文词（`science technology news`）交给官方搜索 | 搜回来的是官网**栏目/索引页**（`Nature News & Comment` + 站点简介），不是文章；卡片又没有中文标题，还叠 snippet/覆盖率/B2/权威度 → 用户说"文字一塌糊涂"。正解：按方向映射**实测可达的公开源 feed**（NPR 主题/ScienceDaily/Phys.org/Smithsonian/Ars/Verge/WIRED/Fast Company/Gutenberg/arXiv），只收文章级条目；标题清洗 + 批量中文译名（Hive 缓存）+ 只留来源/日期；需求走独立的「找材料」 |
| D6 | 用扩展名判断 RSS 图片（`itunes:image`） | NPR 的 `itunes:image href` 是 `brightspotcdn.com/dims3/...format/jpg/?url=<S3>`，**没有 `.jpg` 结尾** → `FeedParser.imageOf` 整条丢掉 → 播放页只有耳机。正确：`itunes:image`/`media:thumbnail` 的 href/url 只要是 http(s) 就收（`media:content` 才看 type/扩展名）；CDN 包装 URL 解 `url=` 拿 S3 直链并下载字节本地缓存；RSS 有图也后台升级原文 `og:image`/正文图；日期走 `parseFeedPublished`+`materialDateFormatDay`，绝不裸显 RFC822 |

## 四、测试（这一条最贵，2026-12-13 一晚返工两次）

| # | 坑 | 正确做法 |
|---|---|---|
| T1 | 只写"代码里有这个字符串"的静态守门 | 必须写**照用户操作顺序**的行为测试：点→看→滚动→断言可见 |
| T2 | widget 测试里 await 真实 I/O | Hive 写盘/关库/图片解码一律 `tester.runAsync`；`tearDownAll` 不 await `Hive.close()` |
| T3 | 测试命令不包超时 | 一律 `timeout N tool/lockrun.sh ...`；曾因挂死白烧 30 分钟 |
| T4 | 提交时才发现新文件超 20KB | 新文件按功能拆（`part` 可保持私有性），别等钩子拦 |
| T5 | 只跑 analyze 不看渲染 | 布局类改动必须出真实渲染图并 `read_image` 亲眼看 |
| T6 | 一个测试文件里连跑多个"重异步页面"用例 | 页面同时有 SQLite + Hive 写盘 + 网络三路真实异步时，**第 3 个用例起必挂**（实测 9 分钟不返回）→ 拆成"一个用例一个文件"，公共脚手架放 `test/xxx_harness.dart` |
| T7 | 用"抓正文"的服务去抓图片/元信息 | 正文抽取有质量闸门（字数不足/购买页/导航页直接抛异常），拿它抓 `og:image` 会**永远失败**；抓元信息要单独一个轻量 GET（浏览器 UA + 跟随重定向 + 超时 + 只认 http(s)/image content-type） |
| T8 | 失败缓存"一次失败永久拉黑" | 失败要分原因存 `{at, reason}`：临时失败（拿不到页面/图片不可用）**24h 后可重试**；确定性失败（页面没有配图）才长期记住，否则用户永远看不到图 |
| T9 | 固定高度包按钮 | 按钮套 `SizedBox(height: 42)` 而主题 `minimumSize` 是 52 → 文字/圆角被切；**按钮按内容自撑**，要紧凑就改 `padding/minimumSize`，不要覆盖 `textStyle`（会顶掉带 fontFamily 的样式 → 渲染成方框） |
| T10 | 一个测试文件里连跑 2 个「阅读器重异步页面」用例 | v2.39 实测：`reader_v239_skin_test` 第二个用例直接 10 分钟超时（真 sqflite + 真 Hive + 模态路由）；**拆成两个文件**（`skin_test` / `skin_back_test`）后各自 2~3 秒通过 → 阅读器/材料中心这类页面**一个文件只放 1 个重页面用例** |
| T11 | 用初始 `maxScrollExtent` 断言「跳到底部」 | `ListView.builder` 的 max 是**估算值**，滚到末段会被修正（初值 2913、真实 2263）→ 断言"pixels ≈ maxScrollExtent"会先过冲再回落；正确写法：多推几帧（pump+runAsync 轮转）等稳定，再断言 `pixels ≈ maxScrollExtent` 与徽标 99% |
| T12 | `find.text('目录')` / `'工具箱'` 断言唯一 | 工具坞标签与弹层标题同名 → `findsNWidgets(2)` 失败；用 `findsWidgets`，或用弹层独有文案（`共 6 节` / `阅读设置`）或 Key 断言 |
| T13 | 模态底部弹层只 pump 360+160ms 就截图/断言 | Flutter 3.44 的 M3 底部弹层动画比 520ms 长：截图里 sheet 还在半路、最后一组行被屏底裁掉（当时以为是布局 bug）。改为连推 `4 × 300ms`（`settleSheet`），并加断言「最后一组行 bottom ≤ 屏高」 |
| T14 | 渲染图里 SnackBar / `RichText` 的中文变成方块（Ahem） | v2.40 实拍：`AppTheme.snackBarTheme.contentTextStyle` 是裸 `TextStyle`（不继承 `textTheme.apply`），`RichText` 也不继承 `DefaultTextStyle` → 真实测试字体下掉到 Ahem。修法：①`waiting.dart` 的 RichText 显式带 `DefaultTextStyle.of(context).style.fontFamily/Fallback`（顺带修真机自定义字体）；②渲染测试 theme 给 `snackBarTheme.contentTextStyle` 补 `fontFamily: _cjk` + `fontFamilyFallback: ['Roboto']`。真机系统字体能兜底，但渲染验收必须让字出来 |
| T15 | 提示条刚出现就 `tap` 它的动作 | `hideCurrentSnackBar` + 新 `showSnackBar` 有退场/入场动画；`find.text('查看')` 已经找到但还在动画里，tap 命中别处（v2.40 richform 测试）。文字出现后再 `pump 400~500ms` 等动画结束再点；不要用 `warnIfMissed:false` 骗过 |
| T16 | 给「进程级 in-flight 合并」的服务在 `tester.runAsync` 里再调一次 | `TutorDailyPlan._ensureInFlight` 合并了前一次（fake zone 发起、尚未完成）的 future；测试又在 `runAsync` 里 `await` 它，而 runAsync 内不能 `pump` → 续体永不推进，挂到超时（v2.40 clear 测试）。写法：在测试区先启动 `final f = ensureTodayPlan(...)`，用 `settleTutor` 交替 `pump`+`runAsync` 推进，再 `await f`；或 `@visibleForTesting` 等待 in-flight 清空。服务本身不用改 |
| T17 | widget 测试里 `Image.file` 直接进页面 + 上一用例 dispose 的 fire-and-forget 写盘 | 假时钟下读盘 future 挂住；上一用例退出落盘的 Hive 写与下一用例 `runAsync(Hive.put)` 抢队列 → 随机挂死（听力封面/播放页测试）。修法：先 `runAsync(precacheImage)` 再 pump 页面；预置缓存挪到 `setUpAll` 一次写完，别在每用例里跟退出写盘抢 |
| T18 | 测试期望凭记忆写建议标题/数量 | 真实 `suggestTutorTasks` 的标题是 `写一段:中译英回译或写 3 句`、`先复习 30 个到期词`；`refresh` 只按「同标题/同 kind+标题」去重，已完成旧标题不会挡住当前新标题 → 期望 2 条实际 3 条。测试要么引用 `dailySuggestions(source)` 的真实输出，要么先确认口径；不要为让测试绿去改生产去重规则 |

## 五、发布

| # | 坑 | 正确做法 |
|---|---|---|
| R1 | 一批改动多次构建/多次发版 | 一批 = 一次构建 = 一个版本；桌面只留最新 APK |
| R2 | Release 里声称的功能界面上点不到 | 每条发布说明都要能点出来；做不到的写"未做" |
| R3 | 子代理中途掉线留下"引用不存在文件"的半成品 | 子代理异常后先 `analyze lib` 确认编译；保住半成品到 `_wip/` 再回退到可编译基线 |

## 六、v2.41 新增（2026-12-17 真机反馈批）

| # | 坑 | 正确做法 |
|---|---|---|
| L19 | 纸面皮肤从当前 App 的 `V4Skin` 取 `ink/accent` | 浅色 App + B 墨夜纸 = 深字叠深底、深色 App + 纸白 = 浅字叠白纸（用户图4「黑色皮肤看不清」）；纸面字色/强调色只按**纸张自身明暗**取（白/黄=亮纸深字，墨夜=暗纸浅字），不跟 App 主题走；A 全玻璃才跟主题。测试要跑 `{玻璃,白,黄,夜}×{浅,深}` 全组合，不能只跑「纸与主题同明暗」的顺风组合 |
| L20 | 方向页重做时把真封面降成 48px 小图标/丢失 `cover_url` 落库 | 用户把「材料爬图」视作已交付的好能力，**不能退化**：feed imageUrl → pool → snapshot → card → `materials.cover_url` 全链验证；无图才占位（不画假图）；旧快照没 `imageUrl` 必须按新 schema 作废。同时保证阅读器正文开头 **标题→插图→正文** 用同一张 `cover_url` |
| D7 | 给快照加字段但不加版本/校验 → 旧快照污染新 UI | 用户图3：新页头 + v2.39 的 `Nature News & Comment`/`DeepSeek 搜索`/无封面旧卡（12h 内仍被信任）。快照必须带 schema/版本；升级后旧 schema 当**无快照**（自动重拉，不当 0 篇空快照），读侧再逐条校验（栏目/站点名/内部来源/非法 URL 丢弃）；`need` 旧行为显式保留 |
| D8 | 按方向找把「10 个公开源」当答案，放弃 AI 搜索 | 用户原话：「你提供的源只是其中之一……途径不可能穷尽，重要的是质量」。目录源只是**免费基线**；同时用官方搜索按方向生成质量查询 + 抓正文/体检 + 质量分（正文完整/相关/信息量/新鲜/来源/封面/非重复）从全网选材，目录外也能进；质量差宁缺勿滥。手动刷新才出 AI 费用确认（金额/成功请求计费说明），不静默扣费；无 Key 自动降级；来源只显示站名 |
| T19 | 只出 widget 渲染图/看测试绿就交差 | 用户 8 张真机问题（旧快照、纸色主题错配、真实卡片间距、无封面）widget 渲染图都没覆盖——**前端修复必须有模拟机/真机实截**（本轮 AVD `rigong_test`），逐张 `read_image` 对照用户原图；没实截不算完成。模拟机无 Key 的 AI/译名/ASR 用注入测试并在交付里如实列真机确认项 |
| T20 | 构建 x64 debug 包在 Gradle 卡死 | 根因是 `sqlite3` native-assets 钩子要从 GitHub 下 `libsqlite3.x64.android.so`（默认 12s 无超时，国内没梯子会一直挂）；先让梯子/代理生效，或手动下 `https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-3.5.2/libsqlite3.x64.android.so` 到 `.dart_tool/hooks_runner/shared/sqlite3/build/download-949965f0/libsqlite3.so`（sha256 `949965f0…`）再 build。x64 包仅用于模拟机截图；发布仍 arm64。卡住时看 `build/emu_build.log` + `jstack` 判是否在等下载，别空等 |
| C1 | 给软件加「AI 小字补充」slop、更新说明写工程汇报 | 用户原话：「谁关心这些了？保留必要的就行」「更新公告说大白话」。**不加**自明的操作说明/工程解释/重复解释/「也行」填充；只留安全、费用、隐私、错误原因+下一步、必要空态。新增前问「没它用户会看不懂/点错/受损失吗？」；更新说明只写「发生了什么变化 + 你可以怎样体验」，不写内部词、技术自夸、实现细节；发布前跑 `SLOP-AUDIT` |
