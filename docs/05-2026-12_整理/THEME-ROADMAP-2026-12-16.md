# 主题规划 · THEME-ROADMAP（2026-12-16 建）

> 用户 2026-12-15：「后面要开发几套主题，到时候就不能再重复犯前端这些坑了」；
> 2026-12-16：「A 和 B 都不错，搞两套皮肤选择，现在初始待定 A，B 存入后期的主题规划」。
> 这页只记**主题/皮肤**相关的决定与顺序；坑见 `DESIGN-PITFALLS.md`（动前端前必读）。

## 1 现状：主题层怎么搭的

| 层 | 位置 | 说明 |
|---|---|---|
| 全局皮肤令牌 | `lib/config/v4_theme.dart` → `V4Skin`（`jellyLight` / `jellyDark`） | 页面底、玻璃面、强调色、圆角、阴影、pastel 色组全在这 |
| 主题装配 | `lib/config/theme.dart` → `AppTheme.lightTheme/darkTheme` | 把 `V4Skin` 挂成 `ThemeExtension`；组件用 `V4Skin.of(context)` |
| 组件层 | `lib/widgets/rf/**` | 只读 `V4Skin` / `RfType` / `RfGap` / `RfGlass`，**不写裸色值**；旧组件（app_ui/design_kit/v4_kit/brief_kit/dash_kit/paper_kit）已委托 Rf |
| 主题枚举 | `V4Flavor { jelly, mono }` | `mono` 是用户早先要求保留的备用方向，**目前未实现**（只有枚举与注释） |
| 阅读器局部皮肤 | `lib/widgets/reader_paper.dart` → `ReaderPalette`（纸白/米黄/墨夜 + 砖红） | 它是独立于 `V4Skin` 的一套"阅读纸"调色板；**v2.39 起要接入全局 Rf 皮肤** |

## 2 已落地：阅读器两套皮肤（v2.39 做，2026-12-16 已实现）

| 皮肤 | 名称 | 正文容器 | 顶栏/工具坞/工具箱 | 默认 |
|---|---|---|---|---|
| **A 全玻璃** | 全玻璃阅读 | 淡紫琉璃底（`RfBackdrop`）+ 一张玻璃"纸"卡（圆角 26） | Rf 玻璃（`V4Skin` 令牌、靛青强调色） | **默认** |
| **B 纸面** | 纸面正文 + 玻璃外壳 | 安静纸面：纸白 `#F4F4F1` / 米黄 `#F4EFE3` / 墨夜 `#16181C` | 同一套 Rf 玻璃 | 可选（同时记入本规划） |

落点（v2.39 实际实现，和原方案有两处收口）：
- 皮肤枚举 `ReaderSkin { glass, paper }` 在 `lib/services/reader_settings.dart`，Hive key `reader_skin`，默认 `glass`；
  阅读设置（`ReaderSettingsSheet`）里「皮肤」两张卡可切，切 B 时才出现「纸张」三色卡。
- 正文面调色板在 `lib/widgets/reader_paper.dart`：`glassPalette(V4Skin)` / `paperPalette(ReaderPaper, V4Skin)`；
  **两套皮肤的强调色都取 `V4Skin.accent`**（原规划里"B 切强调色"没有做——用户验收要求"不出现第二种强调色"，
  旧 C 的砖红已下线；B 的差异只有纸面 / 墨色 / 选中底色）。
- 顶栏（返回 / 进度胶囊 / Aa）、底部工具坞（翻译 / 追问 / 收词 / 目录 + 工具箱，顶边 3px 进度线）、
  工具箱（四组）、所有弹层都读 `V4Skin` + `Rf`，`readerTheme()` 整页换肤已删除；
  B 纸面底部有一层"纸色渐隐"把正文收在工具坞之前（否则文字会从玻璃工具坞下透出来）。
- 默认字号档从 18 改成 **17**（对齐方案稿 A/B 的 17/1.8）；字阶全部相对 17 等比（标题 26 / 首段 20 / 译文 13.5 / 标签 11 / 署名 12）。
- 效果图：方案稿 `docs/ui-preview/plan/reader-style-*.png`；真实生产页
  `docs/ui-preview/real/v239-reader-{A,B}-{light,dark}.png`、`v239-reader-toolbox-{light,dark}.png`、
  `v239-reader-settings-{light,paper}-light.png`（渲染源码 `test/reader_v239_render_test.dart`）。

要点（继续守）：
- 两套皮肤**共用**顶栏、工具坞、工具箱、弹层与手势；只切「正文容器 + 纸色」；
- 换皮肤不许改布局：所有颜色/圆角/字号从 `V4Skin`/`RfType`/`ReaderType` 取；
- 以后新增主题/皮肤：在 `V4Skin` 或 `reader_paper.dart` 的调色板函数里加数值，不改 `material_reader_screen.dart` 的布局。

## 3 后期（未排期，按顺序记）

1. **`V4Flavor.mono`（极简工具风）**：用户 2026-11-03 要求保留的备用方向。
   做法：在 `V4Skin` 加 `monoLight/monoDark`（同一批字段、换数值），
   在 `AppTheme` 装配处按用户选择切 flavor；**页面与 Rf 组件零改动**（这是当初
   收 token 的目的）。做之前先读 `DESIGN-PITFALLS.md` 的布局/材质条目。
2. **阅读器纸色皮肤扩展**：纸白/米黄/墨夜 + B 纸面皮肤轻扫成"纸主题"。
3. **整机多主题**（如果用户要）：一个主题 = 一套 `V4Skin` + 一套 `RfType` 字阶 +
   一套 `RfRadius`；**不允许**在页面里写 `if (theme == ...)`。

## 4 做主题前必须守的几条（来自返工教训）

- 新颜色一律进 `V4Skin`（`theme_test` 有硬编码浅色闸门；测试会拦裸色值）；
- 每次改材质/布局必须出**浅+深真实渲染图**并 `read_image` 亲眼看（不是只跑 analyze）；
- 渐变/柔影/玻璃三件套（半透明 + 1px 高光边 + 柔影）从 `RfGlass` 取，别自己拼；
- 旧页面里如果还有裸字号/裸 `BoxShadow`，做主题时顺手收进 token，别新增第二套；
- 主题切换不改任何布局代码——如果某页面做不到，先把它改成只读 token 再谈主题。
