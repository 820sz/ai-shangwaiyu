# BRIEF-v241-copy-slop · W5 全 App 去 slop 小字 + 更新说明大白话（copy-auditor）

> 先读 `PLAN-v2.41-2026-12-17.md` §0/§2-W5。基线 v2.40.0+118（HEAD `2fbe0c5`）。工作区是 ReadFlow Flutter App。不要 commit。
> 用户 2026-12-17 原话（核心）：「又开始给我软件塞 ai 小字补充的 slop 了（图5 的“皮肤、纸张、字号存进本机...” 、图8 的 “....也行”——谁关心这些了？保留必要的就行明白吗（skill-ai-slop），老是加这些干嘛啊，这是软件明白吗！使用者要看到的是能帮助理解的，不是你工程汇报——以后做任何板块都不要给我加一大堆没必要的 slop 注释；包括你的软件更新内容也是，每次更新些使用者看不懂的，使用者想看到什么更新公告？——软件发生了什么变化，使用者可以怎样体验到，所以说大白话！」。
> 原图：`docs/ui-preview/emu/v240-feedback/05-reader-settings-slop-footnote.jpg`、`08-free-write-slop-hint.jpg`。

## 1 原则（用户要的「必要」）
**删除**：
- 自明的操作说明 / 结果解释：用户看得懂不用你讲（「没有字数要求，写一句也行」「皮肤、纸张与字号存进本机设置，下次打开还是这个样子」这种）。
- 工程汇报/实现说明：算法、模型、缓存、统计口径、工程保证（「存进本机设置」「不花 AI 钱」「不编数字」「和上次一样」等）不是用户要看的。
- 重复解释：同一件事在标题、副标、卡片、页脚、空态各说一遍；按钮旁边重复解释按钮。
- 讨好/填充口气：「也行」「可以随便」「放心」「不用担心」「只需要」「就这么简单」「其实」等。
- 自证/免责式小字：不是安全/费用/隐私/删数据风险，却像开发备注的。
- 所谓「AI slop 注释」：为了显得贴心而堆的说明、动机解释、导语、小贴士。

**保留**（这些是有用的信息，不要误删）：
- 错误原因 + 可操作的下一步（重试/去设置/检查网络）。
- 费用/付费确认、Key 会发到哪、隐私、删数据/清空不可恢复、导入覆盖等风险提示。
- 空态里「下一步做什么」的必要入口文案（简洁）。
- 真正有歧义的选项解释、必要的数据「待测」如实说明（如果它是数据本身的一部分；不要长篇解释）。
- 无障碍/测试需要的语义标签、tooltip（如「保存到我的」）可以留（不是主要界面文案）。
- 用户第一次使用才会看到、且不讲会做错/丢数据的内容（尽量少，必要时只说明后果）。
判断法：**没有这句，用户会不会看不懂、点错、误会费用/数据？** 不会 → 删或缩短。每块只留一个必要的短句/标签。

## 2 具体第一步（用户点名的两处，已在别人写域里，只清单不直接改）
- `lib/widgets/reader_sheets.dart`（Lead 会改）：
  - `皮肤、纸张与字号存进本机设置，下次打开还是这个样子。` → 删。
  - A 皮肤下的解释 `全玻璃阅读的纸面颜色跟随 App 的浅色 / 深色主题；工具坞与弹层始终是玻璃。` → 删。
- `lib/screens/output/free_write_screen.dart`（**你可直接改**）：
  - 底部输入状态 `没有字数要求，写一句也行` → 删（或只保留中性计数，如已有字数统计则保留数字部分，别加态度）。
  - `手写稿/截图也行 —— 先转成文字，再按同一套给反馈` → 删除解释，只留「拍照/相册」按钮/必要标签；空态/主提示若已足够。
  - 注意测试可能断言这些字符串，更新对应测试（别删功能测试）。
- `lib/screens/input/find_material_screen.dart` + `need_search_screen.dart`（b2 会改）：底部整段「两张卡各进一个独立页面…」等；你只在审计报告列出（或消息 Lead），不直接改。
- 其它由 owner 改的文件（reader/material_channel/material_hub/need/find/listening）也**只审计列出，不直接改**；Lead 会转达。

## 3 你的直接编辑范围（无冲突屏幕）
你自己可以直接改并跑测试：
- `lib/screens/output/**`（含 `free_write_screen.dart`；这是用户点名「图8」所在，优先）
- `lib/screens/tutor/**`、`lib/screens/profile/**`、`lib/screens/input/input_home.dart`、其它未被 W1–W4 占用的 screen/widgets（如 `lib/screens/input/imported_materials_screen.dart`、`bookshelf_screen.dart`、`material_hub/**` 先确认 b4-input 不会改；如不确定只报告）
- 对应 `test/*` 精确文案断言（仅限你改的屏幕的文案），以及对应用户可见小字的测试。
**不要动**：`lib/screens/input/material_reader_screen.dart`、`lib/widgets/reader_*.dart`、`lib/screens/input/material_channel_screen.dart`、`find_material_screen.dart`、`need_search_screen.dart`、`lib/widgets/material_result_list.dart`、`lib/screens/input/listening/**`、`lib/services/listening/**`、`material_hub/**`（如确认后再改）、`lib/config/**`、`lib/widgets/rf/**`、`lib/services/**` 业务功能。不要改代码注释（内部注释可以留，不属用户可见 slop）。
- 用户可见文案的判定以 runs 在界面上的 `Text`/SnackBar/dialog/tooltip 为准；不要靠粗暴全局正则删字符串（会误伤测试/日志/报错）。逐个看上下文，改得克制。
- 改前先 `git status` 看是否有人改动；遇到别人并发改文件不要覆盖。你主要处理无冲突文件；大范围修改控制在明确清单。

## 4 交付物
1. `docs/05-2026-12_整理/SLOP-AUDIT-v241.md`（<20KB）：
   - 判定标准（删/留）；
   - **已改**：file:line、旧文案 → 新文案（或「删除」）、为什么是 slop、是否影响测试；列清文件；
   - **建议 owner 改**：reader/material/find/need/listening 的，附 file:line + 建议，Lead 可转达；
   - **保留且必要**：典型例子与该留的理由（证明你不是无脑删）。
   - 全 App 扫描发现的数量、覆盖范围、未覆盖部分。
2. 代码：安全删除/缩短的改动 + 对应测试更新，跑相关 test（优先该 screen 的测试与 `ui_copy_lint_test`/`theme_test`；所有 flutter 过 `tool/lockrun.sh`，加 `--no-pub`，单文件 `--timeout 180s`；不 commit）。
3. **用户版更新说明草稿**：`docs/05-2026-12_整理/RELEASE-v241-PLAIN-DRAFT.md`（<20KB）——站在用户角度用大白话写「v2.41 更新后你会看到什么/怎么试」，不要内部词（不写聚合/快照/TTL/epoch/schema/W1/AI 搜索能力增强这种；写「按方向找现在能找到更多全网好文章，封面回来了；阅读器乱排版会被拦下、深色看得清了；找材料页面更清爽；听力没公开文稿时可以 AI 转写、列表有封面了」等；还是按「发生了什么变化 / 你可以怎样体验」两个维度；避免夸大/未做项；具体数字/限制以实际交付为准，可留占位让 Lead 填）。
4. 最终给 Lead 的回报：改了哪些文件、删的代表旧→新文案、测试结果、审计报告路径、还有哪些建议未改。

## 5 注意
- 你的价值是**审得准、删得稳**：不要为了计数把有用提示删了，也不要把正常按钮/标签/标题当 slop；不要改功能/布局/颜色。
- 新文件 <20KB；不 commit；遇到 owned 文件不抢写，写进审计。
