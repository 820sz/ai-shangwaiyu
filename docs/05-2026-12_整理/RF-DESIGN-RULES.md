# Rf 设计系统 · 纪律与迁移配方（v2.32）

> 用户 2026-12-12/13 拍板：「保留原味琉璃玻璃（V4 jelly 材质/配色），只统一结构」+
> 「前端不要只升级大屏表面，其余的子界面等等这些点进去也要符合我们的前端设计原则」。
>
> 这份文件是 **v2.32 所有前端改动的唯一口径**。改任何页面前先读完它 + `lib/widgets/rf/rf.dart`。

## 0 一句话目标

全 App 只剩**一套**页头、**一套**卡片、**一套**字号、**一套**按钮层级、**一套**弹层。
一级 tab 和点进去的**每一个子界面**都必须是同一副骨架——不许"首页是新设计、点进去还是旧设计"。

## 1 唯一事实源

| 层 | 唯一出处 | 说明 |
|---|---|---|
| 颜色/材质/圆角/柔影 | `lib/config/v4_theme.dart` → `V4Skin.jellyLight/jellyDark` | 不新开色值，不写裸色 |
| 字号/间距/玻璃/背景 | `lib/widgets/rf/rf_tokens.dart` → `RfType` `RfGap` `RfRadius` `RfGlass` `RfBackdrop` | 页面里不写裸字号 |
| 页面骨架/页头 | `lib/widgets/rf/rf_page.dart` → `RfPage` `RfPageHeader` `RfBottomBar` | 全 App 同款 |
| 卡片/行/标题 | `lib/widgets/rf/rf_cards.dart` → `RfCard` `RfHeroCard` `RfSectionTitle` `RfListRow` `RfMetricRow` `RfGridTile` `RfTag` | 卡片只 2 种 |
| 按钮 | `lib/widgets/rf/rf_buttons.dart` → `RfPrimaryButton` `RfSecondaryButton` `RfTertiaryButton` `RfHeaderAction` `RfPillButton` | 每屏主按钮 ≤1 |
| 弹层/状态 | `lib/widgets/rf/rf_overlays.dart` → `showRfSheet` `showRfConfirm` `RfEmptyState` `RfLoading` `RfErrorState` `RfNotice` | 不许各写一套 |

旧组件（`AppCard`/`AppSectionHeader`/`AppActionTile`/`AppWideCard`/`AppEmptyState`/
`V4JellyAppBar`/`V4DetailHeader`/`V4IconAction`/`DashPageHead`/`BriefDateHead`/`PaperScaffold`）
**保留类名和构造参数**，内部改为委托 Rf 层——所以老页面的调用点不用批量改，
但**页面骨架必须换成 `RfPage`**（页头不能靠旧 AppBar 混着来）。

## 2 硬规格（设计系统 v2 §2）

### 2.1 页头（全 App 一种）

```
┌───────────────────────────────────┐
│ [←] eyebrow(12 弱)          [◯][◯]│  ← 柔光玻璃渐变带（白 75%→透明 / 深色 #171A24→透明）
│     title 28 w800                  │
│     subtitle 12（可选，1 行）        │
└───────────────────────────────────┘
```

- 一级 tab：`RfPage(back: false, eyebrow: 日期/上下文, title: '输入'…)`
- 二级页：`RfPage(back: true, title: 页面名)`，返回按钮 = `RfHeaderAction` 玻璃圆钮
- 右侧动作**最多 2 个**，用 `RfHeaderAction`；多出来的收进列表行
- 页面里**不许再画**顶栏、渐变头、`Scaffold(appBar:)`、`DashPageHead`、`BriefDateHead`

### 2.2 字号（最小 12，badge 11 例外）

`RfType.pageTitle 28` / `heroNumber 20` / `cardTitle 16` / `sectionTitle 15` /
`rowTitle 13.5` / `body 14` / `label 13` / `meta 12` / `badge 11`。
**一屏最多 4 种字号**；所有可截断文本 `maxLines + overflow`；数字/英文词不折行。

### 2.3 卡片（只 2 种）

- `RfHeroCard`：每屏**最多 1 个**，渐变底 + 封面图 + 一个主按钮（"继续读"必须有真实文章封面）
- `RfCard`：琉璃玻璃面（半透 + 1px 高光边 + 柔影），圆角 26，**无渐变、无阴影叠加、卡中卡只 1 层**
- 列表行 `RfListRow`：34×34 pastel 图标底座 + 标题 + 1 行副标 + 箭头
- 指标 `RfMetricRow`：label 左 / value 右（最多 2 行、右对齐），长数值折行不裁

### 2.4 按钮（每屏主按钮 ≤1）

`RfPrimaryButton`（48 高，整宽，渐变底）｜`RfSecondaryButton`（40 高，可并排 2 个）｜
`RfTertiaryButton`（32 高，文字链）。
禁止：3 个以上整宽按钮竖排；动作写进标题；同一动作两个入口。

### 2.5 交互

- 一级入口 = 卡片/列表行（点击 → push / 切 tab）；**不许按钮套按钮、卡片套卡片做入口**
- 选择/筛选 = `showRfSheet`（标题 17、右上关闭、底部主按钮）
- 确认/危险 = `showRfConfirm`（一句问句 + 取消/确认，删除必须二次确认）
- 折叠只用于"高级/次要信息"；一级功能不许折叠进卡里

### 2.6 间距

只用 `4 / 8 / 12 / 16 / 20 / 24`；页面左右 16（`RfGap.page`）、卡片内 16、区块间 20。

## 3 迁移配方（二级页/子界面照这个改）

```dart
// 改前
return Scaffold(
  appBar: const V4JellyAppBar(title: '词汇本'),
  body: ListView(padding: Insets.page, children: [ ... ]),
);

// 改后
return RfPage(
  title: '词汇本',
  eyebrow: '共 486 词 · 12 个待复习',   // 有就用，没有就算了
  actions: const <Widget>[RfHeaderAction(icon: Icons.search_rounded, onTap: _search)],
  body: Column(children: <Widget>[
    const RfSectionTitle(index: '01', title: '按页码'),
    RfCard(child: ...),
  ]),
);
```

- `RfPage` 自带玻璃底 + 柔光斑 + 安全区，页面**不要再包 Scaffold**
- 需要底部主按钮 → `RfPage(bottomBar: RfPrimaryButton(...))`，不要塞进滚动内容
- 分段/筛选条 → `RfPage(subHeader: Row(children: [RfPillButton...]))`
- 页面要自己控制滚动（CustomScrollView/列表分页）→ `RfPage(scroll: false, body: ...)`

## 4 谁在改什么（v2.32 期间的文件归属）

| 线 | 目录/文件 | 归属 |
|---|---|---|
| 设计系统内核 | `lib/widgets/rf/**`、`lib/config/**`、`design_kit/dash_kit/brief_kit/v4_kit/app_ui`、`app.dart`、`main.dart`、`bottom_nav.dart`、`pubspec.yaml`、`test/**` | Lead（别人只读） |
| 输入 tab + 子页 | `lib/screens/input/**`（除 `widgets/word_detail_sheet.dart`） | rf-input |
| 输出主页/难度阶梯/练习中心 | `output_home` / `drill_plan_screen` / `practice_setup_screen` / `practice_history_screen` / `widgets/output_tier_card` | rf-output-ia |
| 输出练习流程/反馈 | `practice_flow_screen` / `sentence_practice_screen` / `widgets/practice_result_view` / `widgets/paper_kit` / `drill_screen` / `cloze_practice_screen` / `exercise_screen` / `article_reader` / `word_bank_drill_screen` / `lib/services/output_*` | rf-output-flow |
| 我的 + 复习 | `lib/screens/profile/**`（除 `appearance_screen.dart`）、`lib/screens/review/**`、`lib/widgets/profile_name_card.dart` | rf-profile |
| 助理 + 写译 | `lib/screens/tutor/**`、`lib/screens/writing/**` | rf-tutor |
| 语音 | `lib/services/voice/**`、`tts_service`/`tts_accent`、`vocab_card`/`word_action_sheet`/`reader_action_bar`、`input/widgets/word_detail_sheet`、`profile/appearance_screen` | rf-voice |

**只改自己那一格里的文件。** 共享文件（`lib/widgets/*_kit.dart`、`app.dart` 等）Lead 正在同时改，
你 analyze 时看到这些文件的报错**不要去修**，只在报告里提一句。

## 5 验证（每个 agent 交差必做）

```bash
B="C:\Program Files\Git\bin\bash.exe"
"$B" tool/lockrun.sh analyze --no-pub lib                     # 只看 error/warning，info 忽略
"$B" tool/lockrun.sh test test/<相关>_test.dart --no-pub --timeout 180s
```

- `analyze` 目标：**你负责的文件 0 error / 0 warning**（info 不计）
- 渲染测试产物在 `docs/ui-preview/real/*.png`；改完要看图（`read_image`）确认页头/卡片真的统一了
- 不 commit、不 push、不改 pubspec、不加依赖、不改 DB schema
- 新文件每个 < 20,000 字节（提交钩子会拦）
