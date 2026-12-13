# BRIEF · B2 输出去应试化（自由写入口，v2.35.0）

> 执行者：`d482063a`（输出域）。
> 用户原话：「输出界面好多了，但**内在本质还是纯应试练习**」。

## 产品口径（Lead 已定，照这个做）

输出的本质是 **写 → 得到人话反馈 → 改一版**，不是打分。

- **自由写 = 默认主入口**：没有任何分数 / 维度分 / rubric / 字数要求，只有三段反馈 + 改一版；
- **四阶练习保留**，但降级为「系统练习」里的第二入口（不删）；
- **考试冲刺** section 原样不动。

## 必须交付

### A. 新文件 `lib/services/output_freewrite.dart`

- 话题 chips（日常 / 工作 / 观点 / 自由写）只是「给你一个起头」，不是命题作文。
- 三段反馈模型：
  1. **意思到没到**
  2. **哪里不自然**
  3. **更好的说法**

  各 1–3 条，中文、具体、**引用用户原句**。
- **复用**：`output_expression.dart` 的反馈结构、`output_expression_diff.dart` 的
  `RevisionDiff` / `diffTokens` / `revisionDigest`。**不要另造一套 diff。**
- 记录落 Hive（给稳定 key，别改 DB schema）。

### B. 新文件 `lib/screens/output/free_write_screen.dart`

- 顶部一句话「随便写，写完我给你人话反馈」+ 话题 chips（可跳过）。
- 编辑区可复用 `VoiceInputButton` / `AnswerImageInput`。
- 提交后**只出三段反馈**，**不出现任何数字分数**。
- 「改一版」：把原稿预填进编辑区，提交后用 `RevisionDiff` 做前后逐句对比，可回退。
- 底部栏只有 **1 个主按钮**（提交 / 改一版切换）。

### C. `lib/screens/output/output_home.dart`

- 首屏 hero 改成「自由写 · 日常表达」→ 直达 `free_write_screen`。
- 四阶练习移到新 section「系统练习」（原来的 `i+0 → i+3` 卡片降级到那里）。
- 「考试冲刺」、写译记录、题库入口全部保留。

### D. 验收硬标准（写进代码注释 + 测试断言）

- 从输出首页 **2 次点击**能进自由写；
- 自由写页面 **0 个分数 / 0 个维度分 / 0 个 rubric**；
- 只有三段反馈；「改一版」有前后对比。

### E. 测试

- `test/freewrite_expression_test.dart`：解析、三段反馈、无分数、diff
- 渲染 widget 测试（浅色 + 深色各一张）
- 首页入口可达性测试

## 纪律

- **你独占**：新建的 `free_write_screen.dart`、`output_freewrite.dart`、
  `lib/screens/output/output_home.dart`、你新建的 test 文件。
- **只读不改**：`practice_flow_screen.dart`、`output_expression.dart`、
  `output_expression_diff.dart`、`lib/widgets/rf/**`、`lib/config/**`、`pubspec.yaml`。
  确实需要动就告诉 Lead，由 Lead 改。
- 不新增依赖、不 bump 版本、不 build apk、不 commit。
- flutter 一律：
  `& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && tool/lockrun.sh <args> --no-pub"`
- `analyze` 必须 **0 error / 0 warning**。
- UI 用现有 Rf 设计系统：每屏最多 1 张 `RfHeroCard`、≤1 个 primary 按钮。
  中文文案，延续现有风格，**不放假按钮**。

## 回报格式

1. 改动文件清单 / 新增文件清单
2. 新增测试 + 跑的完整命令 + 结果摘要
3. 没做到的部分（为什么）
4. 需要 Lead 改的共享文件

做完停下等 Lead 集成，**不要自己提交**。
