# BRIEF · B1 听力可用性修复 + 播放器/频道交互（v2.35.0）

> 执行者：`2d90870c`（听力/输入域）。Lead 已把根因实测完，**不要重新猜，直接按结论修**。
> 用户原话：「听力的音频大部分都没法听，而且没法切换、刷新、筛选、搜索音频」。

## Lead 已实测的根因（本机 2026-12-13 实测）

1. **源文件太大**：NPR 510338 feed = **3,483,807 字节 / 1208 条** ep。
   `lib/services/listening/listening_catalog.dart` 的 `_client()` 是
   `ResponseType.plain` 全量下载 + `receiveTimeout: 20s` → 弱网必超时，
   表现就是「列表都出不来 / 连不上」。
2. **音频是 4 跳跳转链**：
   `tracking.swap.fm` → `prfx.byspotify.com` → `play.podtrac.com` → `npr.simplecastaudio.com`。
   本机实测 TTFB **3.9–7.2s**、吞吐 **~117KB/s**、Range 请求返 **206** 正常。
   能播但起播很慢；失败时用户只看到「音频打不开:xxx」，没有可行动信息。
3. **后缀硬拦是误判源**：`lib/services/audio_service.dart` 的 `load()` 用
   `looksPlayable()` 按后缀白名单**硬拦**；跳转后的最终 URL 是
   `.../default.mp3/default.mp3_ywr3ahjkcgo_....mp3` 这种双后缀 / CDN 无后缀地址，
   会被判成「这个地址看起来不是音频」直接拒绝。

## 必须交付

### A. `lib/services/listening/listening_catalog.dart`

- 下载改**流式 + 字节上限**：默认 `maxBytes = 1.5MB`；超过上限时
  **截到最后一个完整 `</item>`**，只要前缀能解析出 ep 就正常返回（标记 truncated，不报错）。
- `receiveTimeout` 提到 60s，`connectTimeout` 保持 20s。
- 「按上限截断 XML」做成**纯静态函数**（如 `truncateFeedXml(xml, maxBytes)`），必须单测。

### B. 新文件 `lib/services/listening/listening_probe.dart`

- `probe(url)`：Dio `Range: bytes=0-1023`，返回
  `{ok, statusCode, contentType, bytes, ms, reason}`。
- 分类成人话（**纯函数**，必须单测）：
  - 连不上 / 超时 / 403 防盗链 / 404 下架 / 200 但返回网页不是音频 / 正常。
- 失败域名写进 Hive `listening_bad_domains`（上限 20）供列表标「可能打不开」。

### C. `lib/services/audio_service.dart`

- `load()` 去掉后缀硬拦：改成先 `probe`，`looksPlayable()` 降级为提示不再拦截。
- 暴露 buffering 状态与 `bufferedPosition`。
- 错误映射补三种人话：403 / 404 / content-type 不是音频。

### D. `lib/screens/input/listening/listening_player_screen.dart`

- 新增入参：可选 episode 列表 + 当前 index，加**上一集/下一集**。
- buffering 指示 + **已缓冲秒数**（慢网时用户得知道它在动）。
- 失败态给两个按钮：「重试」+「用浏览器打开原始音频」（走 `app/open_url` 通道），
  并把 probe 的**人话原因**显示出来，不要 raw exception。

### E. `lib/screens/input/listening/listening_home_body.dart`

- 频道页补：**刷新**（绕过缓存）、**按难度筛选** chips、**按标题搜索**框、其它源常驻入口。
- 失败域名对应的单集标「可能打不开」小标。

### F. 测试

- 截断解析单测（含「刚好切在标签中间」的边界）
- probe 分类单测（各分支）
- 播放器错误回退 widget 测试（点重试/浏览器按钮不崩）
- 首页搜索 / 筛选 widget 测试

## 纪律

- **你独占**：`lib/services/listening/**`、`lib/services/audio_service.dart`、
  `lib/screens/input/listening/**`、你新建的 `test/listening_*_test.dart`。
- **不要动**：`lib/widgets/rf/**`、`lib/config/**`、`pubspec.yaml`、
  `lib/screens/input/input_home.dart`（Lead 的）。需要改就告诉 Lead。
- 不新增依赖、不 bump 版本、不 build apk、不做 DB 迁移、不 commit。
- flutter 一律：
  `& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && tool/lockrun.sh <args> --no-pub"`
- `analyze` 必须 **0 error / 0 warning**（info 不看，退出码别信）。
- 文案延续现有中文风格，**不放假按钮**（做不到的功能不许出现在界面上）。

## 回报格式

1. 改动文件清单 / 新增文件清单
2. 新增测试 + 跑的完整命令 + 结果摘要
3. 没做到的部分（为什么）
4. 需要 Lead 改的共享文件

做完停下等 Lead 集成，**不要自己提交**。
