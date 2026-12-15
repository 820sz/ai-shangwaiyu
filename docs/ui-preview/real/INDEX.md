# 真实渲染图索引（v2.27.0 起；v2.39 新增见最上）

> 旧图 390×844 @3x = 1170×2532 PNG；**v2.39 起统一 393×852 @2x = 786×1704 PNG**；生产组件 + 假数据（不联网）。
> 看设计稿请用 `docs/ui-preview/real/*`；`build/ui_real/` 是测试运行时写出的临时副本（build/ 不入库）。
> 方案稿（拍板用）在 `docs/ui-preview/plan/`。

## 阅读器 v2.39（A 全玻璃默认 / B 纸面正文 + 玻璃外壳 / 工具箱保留）

| 文件 | 内容 |
|---|---|
| `v239-reader-A-light.png` / `v239-reader-A-dark.png` | A 全玻璃：淡紫琉璃底 + 玻璃纸卡 + 玻璃顶栏（返回/37%/Aa）+ 悬浮工具坞（翻译/追问/收词/目录 + 工具箱 + 顶边 3px 进度线） |
| `v239-reader-B-light.png` / `v239-reader-B-dark.png` | B 纸面：纸白 `#F4F4F1`（浅）/ 墨夜 `#16181C`（深）；同一套玻璃外壳；底部纸色渐隐避免正文透到工具坞下 |
| `v239-reader-toolbox-light.png` / `v239-reader-toolbox-dark.png` | 工具箱四组：进度卡（37% + 第 4 段/共 10 段 + 继续阅读）/ 学习三宫格 / 阅读设置四行 / 目录（当前第 3 节/共 6 节 + 全部 6 节） |
| `v239-reader-settings-light.png` | 阅读设置（A 皮肤）：皮肤卡两张（全玻璃阅读 / 纸面正文）+ 字号/行距分段 + 实时预览 |
| `v239-reader-settings-paper-light.png` | 阅读设置（B 皮肤）：纸张三色卡（纸白/米黄/墨夜）出现 + 纸面预览 |

> 方案稿对照：`docs/ui-preview/plan/reader-style-{A,B,C-toolbox}-{light,dark}.png`（v2.39 实现按它落地）。
> 旧 C 方案图 `reader-c-*.png` 保留为历史（砖红纸色 + 上滑控制台已下线）。

## 材料中心 v2.39（全局首页重设计 + 分类/频道页重设计 + 发布时间/过期自动更新）

| 文件 | 内容 |
|---|---|
| `v239-material-home-light.png` / `v239-material-home-dark.png` | 材料中心首页：日期页头（12 月 16 日 · 周三）+ 今日精读玻璃大卡（封面/来源 · **今天发布**/词数时长/建议/开始阅读+换一篇+原文链接+不感兴趣）+ 找材料 + 按方向找 |
| `v239-material-home-scrolled-light.png` / `v239-material-home-scrolled-dark.png` | 首页滚动后：紧凑毛玻璃顶栏 + 按方向找 + 书架/材料库 + 恢复已隐藏 |
| `v239-material-home-scale13.png` | 首页在系统字号 1.3 下不裁字 |
| `v239-material-channel-discover-light.png` / `v239-material-channel-discover-dark.png` | 频道「发现」：过期快照先显示旧结果 + 「已过期（13 小时前）· 正在更新…」+ 旧结果卡带 `2 天前` 发布时间；过程行默认收起 |
| `v239-material-channel-mine-light.png` / `v239-material-channel-mine-dark.png` | 频道「我的」：3 张频道材料卡（进度条 `已读 42%`、`最近更新 今天/昨天/4 天前`、已保存/类型/导入标签、分页） |

> 方案稿：`docs/ui-preview/plan/v239-material-home-{light,dark,scrolled-*}.png`、`v239-material-channel-{discover,mine}-{light,dark}.png`、`discover-{updated,bottom}-{light,dark}.png`。
> 频道页旧图 `channel-*.png` / `material-hub-home.png` 等为历史（旧 UI）；`channel-form.png` / `channel-filtered.png` 已由新 UI 重出。

## 听力 v2.39（封面 og:image 爬取）

| 文件 | 内容 |
|---|---|
| `v239-listening-cover-light.png` / `v239-listening-cover-dark.png` | 播放页：148×148 圆角 20 真实封面（无 RSS 图时按单集页 og:image 抓取 / 缓存；失败回落耳机图标）；暂停图标/已缓冲/控制卡与 v2.38 同位 |

## 阅读器 C（历史 · 选型 C + 纸张三色 + 真实进度%）

| 文件 | 内容 |
|---|---|
| `reader-c-first-white.png` | 首屏：刊头双线 / 标题 28 / 首段 20 / 零常驻按钮 / 顶部 0% |
| `reader-c-paper-white.png` | 纸白纸 · 37% |
| `reader-c-paper-beige.png` | 米黄纸 · 37% |
| `reader-c-paper-night.png` | 墨夜纸 · 37%（砖红提亮 #E0604F） |
| `reader-c-console.png` | 上滑「阅读控制台」4 组（进度卡/学习/目录/材料） |
| `reader-c-console-material.png` | 控制台滚到底（材料组完整、当前节 03=90%） |
| `reader-c-console-night.png` | 墨夜纸上的控制台 |
| `reader-c-settings.png` | 阅读设置：5 档字号 / 3 档行距 / 三色卡 / 实时预览 |
| `reader-c-settings-night.png` | 墨夜纸上的设置 |
| `reader-c-toc.png` | 完整目录（每节 %、当前节砖红） |
| `reader-c-resume.png` | 续读弹层（上次 37%） |
| `reader-c-translating.png` | 翻译进行中（砖红进度，不压正文） |
| `reader-c-word.png` | 查词弹层（正常词条：词性/释义/音标/例句/询问 AI/收藏） |

## 找材料 A（并列大卡：自由搜 / 按我的情况找）

| 文件 | 内容 |
|---|---|
| `find-material-impl-entry.png` | 入口首屏：两张等宽大卡 + 最近搜过 + 上次结果 + [历史] |
| `find-material-impl-free-empty.png` | 自由搜空态（5 类筛选全可见） |
| `find-material-impl-free-result.png` | 自由搜结果（13 条/5 组/第 1-2 页） |
| `find-material-impl-free-pager.png` | 滚到底：页码控件 + 继续找更多 |
| `find-material-impl-free-empty-result.png` | 空结果 + 再搜一次 |
| `find-material-impl-need-panel.png` | 按需找依据面板（4 行真实数据 + 为什么推这些） |
| `find-material-impl-need-result.png` | 按需找结果（每卡"为什么推"只在有覆盖率时出现） |
| `find-material-impl-need-pager.png` | 按需找滚到底（页内分组 + 页码） |
| `find-material-impl-need-empty.png` | 缺数据降级（全部「待测」不显示数字） |
| `find-material-impl-no-cover.png` | 无真封面 → 纯文字版式（不画假封面） |
| `find-material-impl-history.png` | [历史] sheet（回填 / 清空） |

## 材料中心 / 书架（上一轮修复）

`channel-discover-p1.png`、`channel-discover-p2.png`、`channel-my-p1.png`、`channel-no-cover.png`、`channel-collapsed.png`（分类条滚走后紧凑范围条）、`shelf-carousel.png`、`shelf_detail.png`（书架 3D/网格：有真封面才显示，无图文字版式）

## 助理 / 我的（B 每日简报 + A 诊断台）

`assist-mine-impl-assistant-home.png`（助理首页 B）、`assist-mine-impl-mine-home.png`（我的首页 B）、`assist-mine-impl-stats.png`（A 诊断）、`assist-mine-impl-weekly.png`（A 诊断周报）、`assist-mine-impl-error-archive.png`（错误档案）、`assist-mine-impl-task-detail.png`（任务详情页）、`assist-mine-impl-review.png`（复盘页）、`assist-mine-impl-writing-logs.png`、`assist-mine-impl-api-settings.png`、`assist-mine-impl-appearance.png`、`assist-mine-impl-backup.png`、`assist-mine-impl-widget-settings.png`、`assist-mine-impl-about.png`、`assist-mine-impl-interview.png`、`assist-mine-impl-chat.png`、`assist-mine-impl-placement.png`

## 输出（A 纸面工作台 + 来源修复 + 四六级分桶）

| 文件 | 内容 |
|---|---|
| `output-impl-home.png` | 输出首页（B 果冻头图 + 四阶纸面清单） |
| `output-impl-practice-center.png` | 练习中心（纸面行） |
| `output-impl-setup.png` | 四阶设置（等级筛选 / 两种来源 / 来源说明） |
| `output-impl-setup-bottom.png` | 四阶设置滚到底（最后一张卡完整、CTA 不遮挡） |
| `output-impl-answer.png` | 答题页（来源行 + 等级徽标 + 白纸作答区 + rubric 预告） |
| `output-impl-result.png` | 批改结果（分数环 + 编号区块 + 低干扰问题条） |
| `output-impl-history.png` | 题库（等级筛选 + 统一来源行 + 回填按钮） |
| `output-impl-plan.png` | 旧计划页（5 个编号区块） |
| `output-impl-write.png` | 写译工作台（编号 01-04 + 纸面分段 + 唯一主行动） |

## 历史上的设计稿（选型阶段，保留备查，不是当前实现）

`reader-redesign-*.png`、`reader-plan-*.png`、`find-material-{A,B,C}-*.png`、`assistant-{A,B,C}.png`、`mine-{A,B,C}.png`、`detail-{A,B,C}.png`、`output-preview-*.png`、`material-hub-home.png`、`material-library.png`、`import-channel-picker.png`、`category-picker.png`、`fulltext-result-card.png`、`process-results.png`、`material-center*.png`。
