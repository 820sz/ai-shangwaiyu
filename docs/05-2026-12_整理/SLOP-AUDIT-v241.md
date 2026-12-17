# SLOP-AUDIT-v241 · 全 App 用户可见小字审计（W5 / copy-auditor）

> 基线 v2.40.0+118（`2fbe0c5`）；v2.41 批。审计/改动：2026-12-17 00:35–01:50（工作区快照，未 commit）。
> 依据：`BRIEF-v241-copy-slop.md`、`PLAN-v2.41-2026-12-17.md`、用户原话（图5/图8）。
> 口径：**用户看得见的 Text / SnackBar / dialog / 空态 / 小字**；不算注释、日志、测试、提示词、按钮标签。
> 配套：用户版更新说明草稿 [`RELEASE-v241-PLAIN-DRAFT.md`](RELEASE-v241-PLAIN-DRAFT.md)。

## 0. 结论

- 用户点名的两处都清了：**图5 阅读设置脚注**（`lib/widgets/reader_sheets.dart`，Lead 已删；审计时确认已无「皮肤、纸张与字号存进本机设置…」「全玻璃阅读的纸面颜色…」）；**图8 自由写**（`free_write_screen.dart`，§2.1）。
- 本报告作者**直接改 32 个 `lib/` 文件（107 个 hunk，约 90 条文案删/缩）+ 3 个测试文件 4 处断言**；集中在 output / tutor / profile / input_home 与十来处未占用屏；不改功能、布局结构、颜色、业务逻辑。
- **owned 文件（reader / material_channel / find / need / free_search / material_result_list / listening / material_hub）一处没动**，只在 §3 给 `file:line` 收尾建议（行号为审计时快照，owner 并行改动后可能漂移）。
- 必要提示没误删：错误下一步、费用确认、Key/隐私、删/清空/覆盖风险、空态入口、歧义选项解释、真实「待测」、tooltip/语义标签、首用防错，见 §4。

## 1. 判定标准（删 / 留）

**没有这句，用户会不会看不懂、点错、误会费用/数据？** 会 → 留（尽量缩短）；不会 → 删或缩短。每块只留一个必要的短句/标签。

| 删 / 缩（本轮动手的） | 留（本轮特意没删） |
|---|---|
| 自明操作说明：「点右边喇叭可以听一遍」「点题号跳转」「点这里选目标」「可以直接问下面的问题，或自己打字」 | 错误原因 + 可操作下一步（重试/去设置/检查网络） |
| 工程汇报/自证：「位置留好了，功能还在做」「日常首页不再让应试占 C 位」「按规则丢掉——不拿空话充数」「不假装完整」「只基于正文出题」「按今天的正确率自动调整」 | 费用/付费确认、单价上限、按成功请求计费 |
| 重复解释：标题/按钮/空态已说清，小字再说一遍；同一屏两行同义 | Key/隐私：存哪、发给谁、诊断露不露 |
| 讨好/填充：「也行」「随便」「都行」「写多写少都行」「不用写满」「不用等全部完成」「少而稳比多而断更有效」「作答越诚实…基线越准」 | 删数据/清空/覆盖导入/移出书架不动原文等风险提示 |
| 用户不据此行动的算法/口径：「数据没变，今天的建议还是这批」「按 FSRS」「快照没存上」 | 空态下一步；真歧义选项一句解释（如「合并补缺 / 覆盖先清空」） |
| 动机解释/小贴士：为什么这样设计、我们怎么想 | 「待测」「未评」等如实状态；防做错的关键说明（如「里面混了编造出来的词」） |
| 元叙述/自证：「跟你说明一下」「这次为什么长这样」「我不假装有」 | 首用不讲会做错的说明（首启公告、测试前必读），但不堆长段 |

## 2. 已改（本报告作者直接改，未越权）

> 行号为**改后**文件当前行号；整段删除写「原 L…」。`测试` 只列需改断言，其余现有测试无该文案断言或仅语义断言。

### 2.1 用户点名：自由写（图8）+ 共享图片输入

| 位置 | 旧 → 新（或删） | 为什么是 slop |
|---|---|---|
| `free_write_screen.dart:265` | `没有字数要求，写一句也行` → **删**（0 字时计数位留空；写了才显示 `已写 N 字词`） | 自明+讨好 |
| `:447` | `手写稿/截图也行 —— 先转成文字，再按同一套给反馈` → **删**（hint 传空） | 解释按钮+流程 |
| `:285` / `:308` | `随便写，写完我给你人话反馈` → `写完给你人话反馈`；`…更好的说法。写多写少、中英混写都行。` → 只留前三句 | 填充/讨好；重复 |
| `:341` / `:362` / `:404` / `:177` | `改一版：上一版已填回来` → `改一版`；`（照着改）` 删；hint 去 `—— 写多写少都行`；SnackBar → `上一版已填回编辑区` | 编辑器里已看见；按钮已写着下一步 |
| `answer_image_input.dart:33` | 默认 hint `答案也可以拍照上传 —— AI 会先转写成文字,再按同一套标准批改` → `''`；`:163` 空 hint 不再占 6px 行 | 删后 `practice_flow_screen.dart:771`、`sentence_practice_screen.dart:460/580` 也一并干净 |

**测试**：`freewrite_render_test.dart:194-198`（新副标 + 负断言 `没有字数要求`/`写一句也行` 不出现）；`freewrite_flow_test.dart:174`（→ `find.text('改一版')`）；`output_home_freewrite_test.dart:83` 副标、`:116` eyebrow `可选模式 · 默认收起` → `考试冲刺`。

### 2.2 output 其它

- `backtranslate_screen.dart:233` 副标 → `原文和你的译文，逐句对照`；原 L252-255 整块 RfNotice `两份都要有内容才能对照：…可以粘贴、拍照或语音转文字。` **删**（缺内容有 `还缺「我的译文」` 提示）；原 L267/L287 两条 imageHint 删；原 L381 `不用写满，一句也行` → 空。
- `backtranslate_compare_view.dart:121/143/181/213/251`：去 `（先看上面的差异分析）`、`—— 不假装有`、`（只说"不错"不算分析）`、`先按上面 03 的 fix 改也可以`、`这次模型`→`这次`。
- `expression_feedback_sections.dart:55/87/157/192/214/289/300/317/331`：删 `不拿空话充数`、`不假装完整`、`按规则丢掉`、`这次模型…`；例 `没有可执行的建议，不拿空话充数。` → `没有可执行的建议。`、`再提交一次，会重新给「内容 / 语言」两块。`、`没发现明显问题。`；保留「没给到」「可执行」的如实降级。
- `practice_result_view.dart:186/418`：`评分详情（可选）` → `评分详情`；默认评语 `意思基本传达到了；具体哪里可以更自然，看下面语言块。` → `意思基本传达到了。`
- `output_home.dart:135/357` eyebrow → `考试冲刺`、口语说明压短；原 L392-409 `升级路径：i+0 写词 → …` 一行、原 L434 写作工坊导语、原 L485-489 `考试冲刺是可选模式：…不再让应试占 C 位。` 整段删（保留进度行，无进度不占位）。
- `drill_screen.dart:433/714` `先写点什么再提交` / 无作答 `detail` → `null`；原 L1265 `点右边喇叭可以听一遍`、原 L1330-1335 `明天的题量会按今天的正确率自动调整` 删。
- `drill_plan_screen.dart:83/693/813/917/969` 去解释与重复（`可多选，比如…` / `练习会按这句话选材料。` / `随时可切` / `…按「兴趣阅读」的强度练` / `学习数据 + 你的补充`）；原 L1402-1405 删开关副标。
- `practice_flow_screen.dart:409` 去 `· 点题号跳转`；`practice_history_screen.dart:191` 去 `· 点开可重练`；`practice_setup_screen.dart:533/800/970` 去「页面没写就不猜」、`（FSRS）`、官方搜索自证；`sentence_practice_screen.dart:676` 去括号、原 L854-863 删结果页 `错题与改写记录已进…`；`word_bank_drill_screen.dart:221` 删 `—— 这个词错了会记进错误档案…`；`article_reader.dart:78` 删 `,可到微信/备忘录粘贴`。

### 2.3 tutor

- `placement_test_screen.dart:279/404/811/826/886`：退出确认 → `退出后本次作答不会保存。`；`:404` 压短（保留「编造」断言）；删 `这通常意味着…`、`为了不污染你的学习画像,`、`作答越诚实…基线越准。`；`:886` `已写入你的学习者模型…` / `结果将用于:…(i+1)…` → `基线已保存，材料和任务会按它来。` / `结果尚未保存。` / `本次结果未写入，旧基线保持不变。`
- `tutor_home.dart:352/354/632/640` 换一批/刷新 SnackBar 去前缀明细；`目标 · 时长 · 题材`；`聊卡点与计划`；原 L656 删副标 `自己定标题与预计时长`；`:900-919` 三个空态 heroMeta 与 stateHint 重复 → 各留一句并缩写。
- `tutor_review_screen.dart:110/112/538` 换一批同口径；无副标时 `点击看详情与操作` → `null`。
- `tutor_chat_screen.dart:635` 删 `· 答案只依据这些真实数据,不会编造`；原 L639-641 删 `可以直接问下面的问题,或自己打字:`。
- `tutor_interview_screen.dart:47/60/65/70/76` 五条「为什么问」压成功能句：如 `这决定我给你排什么材料、练什么题型 —— 需求可以不止一个` → `用来决定推荐什么材料、练什么题型`；`少而稳比多而断更有效` → `用来定每天的任务量`；其余三条去重复「可多选」、改短。

### 2.4 profile

- `profile_home.dart:283` `按 FSRS 排期抽认` → `按记忆强度排期抽认`。
- `stats_page.dart:284/476/原L518-523`：去 `· 来自每日学习日志`、`(进度由阅读器自动保存)`、删底部 `退出也不用记进度。`
- `bookmarks_screen.dart:114` 空态 hint → `在追问回答、词条卡片、阅读器里点 ☆ 就会收在这里。`
- `error_archive_screen.dart:673` → `这条记录没有留下样例文本。`
- `widget_settings_screen.dart:145` `手动添加(所有启动器都行)` → `手动添加`。

### 2.5 input_home + 未被其它 owner 占用的屏

- `input_home.dart:331` 自动规则 → `优先最近读过的那篇；7 天没新进度就顺延下一篇。`；`:773` 去 `，随时可改`；原 L851 删上传弹层副标 `五种方式最后都进同一个材料库`；`:875` 去 `,最快`；`:895` 去 ` —— 抓正文在软件内读`。
- `material_library_screen.dart:460` 隐藏空态 → 只留 `没有隐藏的材料。`；`learner_preferences_screen.dart:342` 删第二句 `这两个数字决定学习助理…`；`:435` 去 `,想听另一种口音随时切换`；`bookshelf_screen.dart:524` 移出确认去 `,随时可以重新加入。`；`material_import_flow.dart:26/36` 与 input_home 同文案同步；`writing_logs_screen.dart:133` 空态去 `;攒几篇回看,能看出自己反复踩的坑`；`process_chat.dart:1958` 去 `,不用等全部完成`。

### 2.6 测试更新（只改断言，不删功能断言）

`test/freewrite_render_test.dart:194-198`、`test/freewrite_flow_test.dart:174`、`test/output_home_freewrite_test.dart:83/116`。其余改到的字符串无精确断言；`ui_copy_lint_test` / `theme_test` 未改。

## 3. 建议 owner 改（未越权；行号＝审计时快照）

- **Lead · reader**：`reader_sheets.dart` 图5 两句已删，确认干净（`阅读设置`/`立即生效`/皮肤卡合理）。`material_reader_screen.dart` 残留：`:801` `note: '导出/听写/读完都会记进学习数据;原文链接用系统浏览器打开。'`、`:951` `note: '进度照常记录;回顶/回底只是移动视图,不会改动已读比例。'` → 删；`:1809` `已标记读完 —— 进度与用时已记入学习数据` → `已标记读完`；`:748` 的 `· 点译文可问 AI` 与 `:3083` `message: '点译文可追问 AI'` 重复留一处；`:3358-3359` → `生成内容会排在这一段下面。`；`:3389` → `按这一段的文字特征推荐:`；`:3374` → `让 AI 推荐`。**内容体检拦截原因 + 重抓/原文 = 必要，不动**。
- **b4-input · material_channel**：`:3096` `上次结果只存链接;点「开始读」会补抓正文。`；`:3114-3116` 的 2–3 行「怎么找的」；`:3277-3278`、`:3310` 可各缩一句。**保留**：`:2681`/`:2717-2719`/`:2734-2735` 费用确认，`:1152-1159` `AI 精选…· 本次约 ¥` 状态。`material_direction_card.dart` 审计时未见明显 slop。
- **b2 · find/need/free_search/result_list**：`find_material_screen.dart` 底部「两张卡各进一个独立页面…」审计时已删净。`need_search_screen.dart:276`「快照」snack、`:735-736` `(不凭空编)`、`:998` `全部读自本机学习助理,没有编造。` 可去掉内部词/自证。`free_search_screen.dart:1408` `来源级预计,非精确覆盖率`、`:1737/1752` `源说明`、`:1778` `· 免费:不走 AI 检索;…`、`:1947` `依据:N 条真实线索`、`:1958` `线索少,依据有限;…`、`:1970` `…不冒充原文。`、`:2150` `依据有限…内容偏概括。` 建议删缩。`material_result_list.dart:857/863` 覆盖率/权威度、`:1838` `已保存到「我的」,可以在那里离线读、改中文名、删除。`、`:1959` 可收；**保存/打开原文失败原因与下一步保留**。
- **b4-listen · listening**：`listening_home_body.dart:132/379-380/419/428/470/527/633` 可删缩（保留源打不开如实态与刷新入口）；`listening_player_screen.dart:796` `让 AI 朗读这一集（不用源站）` → 去括号；`listening_player_notes.dart:173` `AI 生成 · 已缓存` → `AI 生成`、`:198` → `英文原文简介`、`:249` → `正在生成…`；`listening_exercise_screen.dart:90` `全部答对，不用记错误档案。` → `全部答对。`；**`:228`「AI 按公开简介扩写 · 不是逐字稿」与 `listening_transcript_panel.dart:507`「不会用 AI 文字冒充逐字稿」是必要披露，保留**。
- **未占用/未细审的大文件（只扫关键词，建议下批）**：`material_hub/**`、`material_center_screen.dart`、`material_discover_screen.dart:530-532`（整段「会先用公开源…算出真实难度」）、`review_screen.dart:683`（去 `复习队列是按记忆强度本地算的,`）、`write_review_screen.dart`（`:1183-1189` 两个手写按钮下 `先转写可顺手改错字；直接批改由 AI 读图。`、`:2128-2130` `…这部分不用自己写。`——该文件历史索引为 CRLF+`eol=lf`，一改就整文件 2200 行 diff，本轮未动，建议 Lead 换行归一时一起删）、`lib/services/output_backtranslate.dart:247`（缺内容提示可缩成 `先贴「参考原文」和你的译文。`）、其余 54 个 widget 未逐条审。

## 4. 保留且必要（不是无脑删）

| 类型 | 例子（改后行号） | 为什么留 |
|---|---|---|
| 错误+下一步 | `free_write_screen.dart:126` `还没配文本模型：去「我的 → API 设置」填一个 DeepSeek key，再回来写。`；`:140` `反馈没回来…再点一次试试。`；`backtranslate_screen.dart:135/147`；`practice_setup_screen.dart:690` | 说明为什么失败、去哪儿修 |
| 删/清空风险 | `free_write_screen.dart:225-226` `重新开始写？`；`backtranslate_screen.dart:185-186`；`tutor_home.dart:374-377` 清空确认（记为「跳过」）；`profile_home.dart:576-578` 清空崩溃日志；`bookmarks_screen.dart:835-836`；`backup_screen.dart:176-183` 覆盖导入先清空 | 看不懂会丢数据 |
| 费用确认 | `material_channel_screen.dart:2681` `本次最多约 ¥…（按成功请求计费）`、`:2717-2719`、`:2734-2735`；`free_search_screen.dart:2016` `1 次模型调用(按你的 API 计费)`；`api_settings.dart:740` 按张计费 | 花钱前必须知道 |
| Key/隐私 | `api_settings.dart:690` `Key 只保存在本机,不上传任何服务器;导出的备份文件里也不含 Key。`；`:700` 端点配对；`profile_home.dart:523`；`backup_screen.dart:433`；`about_screen.dart:147-154` | 用户要确认数据去哪 |
| 空态入口 | `output_home.dart:525` `还没设考试目标：去「我的 → 学习偏好」…`；`input_home.dart:619`；`practice_history_screen.dart:208` `换个等级，或去练一组。` | 空态要有出口，简短 |
| 歧义/如实 | `backup_screen.dart:358` `「合并」补缺,「覆盖」先清空`；`tutor_review_screen.dart:193/475` `待测`；`practice_result_view.dart:192`；`tutor_home.dart:632` `待测:…` | 不解释会选错；不伪造数字 |
| 首用防错 | `about_notice_screen.dart:36-54` 首启说明+重看点；`placement_test_screen.dart:404` 混有编造词；`practice_setup_screen.dart:447-448` 真题需 Key；reader 拦截原因+重抓/原文 | 不讲会做错，但克制 |
| 语义/tooltip | `free_write_screen.dart:289/429`；`article_reader.dart:140`；`tutor_chat_screen.dart:599`；各处 `semanticLabel` | 读屏/长按需要，不是主文案 |
| 事实披露 | `listening_player_notes.dart:228`「AI 按公开简介扩写 · 不是逐字稿」；`listening_transcript_panel.dart:507`；`output_home.dart:357`「功能还在做」 | 不夸大、不冒充 |

## 5. 覆盖范围、方法与验证

- **范围**：`lib/screens` 101 个 + `lib/widgets` 55 个 = **160 个界面文件**都过了中文串抽取；其中 output 20 / tutor 6 / profile 14 / input_home 及 `material_library`、`learner_preferences`、`bookshelf`、`material_import_flow`、`writing_logs`、`process_chat`、`material_discover` 等未占用屏逐文件人工看上下文。
- **方法**：脚本逐行抽含中文的字符串字面量（跳过纯注释行），疑似项回读代码上下文；另用 slop 词表（`也行/都行/不用/不花/不编/快照/缓存/本机/自动/说明/依据/——/为什么/…`）补扫其余 60+ 屏与 55 个 widget。**没有全局正则替换**；只删字符串/随之空掉的提示行，不改条件、状态、接口与布局参数。无 commit，无版本 bump。
- **直接改动**：32 个 `lib/` 文件 / 107 hunk（约 90 条文案 + 少量删空块结构行；净删 73 行）/ 3 个测试文件 4 处断言。
- **未覆盖（如实）**：`material_reader_screen.dart`、`material_channel_screen.dart`、`find_material_screen.dart`、`need_search_screen.dart`、`free_search_screen.dart`、`material_result_list.dart`、`listening/**`、`material_hub/**`、`material_center_screen.dart` 属 W1–W4 owner，只扫关键词并给 §3 建议，**未逐行通读**；`legacy_material_center_screen.dart`(110KB) 与 `process_chat.dart`(156KB) 只做关键词抽样；`lib/services/**` 只抽查 `output_backtranslate.dart`；`lib/widgets/**` 除 `answer_image_input.dart` 未改；`assets/about/**`、全量 `semanticsLabel` 未审；`lib/config/**` 未动。
- **验证（01:20–01:55 快照）**：`bash tool/lockrun.sh analyze --no-pub lib`：0 error；本人改动文件仅 7 条既有 info（process_chat×5、article_reader:320、practice_result_view:205），无 error/warning。定向测试通过：`freewrite_flow`、`freewrite_expression`、`output_home_freewrite`、`backtranslate_flow`、`backtranslate_test`、`expression_sections`、`v233_revision`、`sentence_practice`、`drill_planner`、`output_composer`、`output_draft`、`output_bank`、`tutor_briefing/insights/engine`、`bookmark_view`、`error_evidence`、`weekly_report*`、`vocab_occurrence`、`placement_test_screen`、`ui_copy_lint`、`theme_test`。
- **已知失败（与本次改动无关，疑基线即失败）**：`feedback_render_v237_test` 3 条——fixture 用 `"language"` 键而 `output_expression_content.dart:451` 只读 `"natural"` → `parseExpressionFeedback` 返回 null/语言条空；`practice_flow_test` 1 条——仍断言 v2.37 前的三段标题「意思到没到」「哪里不自然」，现 UI 是「内容：说了什么 / 语言：怎么说」。另 `tutor_pages`、`v240_tutor_*`、`input_home_*` 等 7 个文件在 01:40 批次曾因 b4-listen 并行文件编译错误未加载，01:41 复跑 **28/28 全过**。
- **未做**：不 commit、不 bump、不写 DESIGN-PITFALLS（`docs/05` 为 Lead 写域；建议加一句：「用户可见小字只留能改变下一步动作的信息；工程汇报/自证/自明说明不写；更新说明用大白话」）。
