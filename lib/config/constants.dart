/// API 端点与全局常量
class AppConstants {
  AppConstants._();

  // ── API 端点 ──
  /// 豆包（火山方舟）视觉模型
  static const String doubaoBaseUrl =
      'https://ark.cn-beijing.volces.com/api/v3';
  static const String doubaoVisionModel = 'doubao-seed-2-1-turbo-260628';

  /// DeepSeek 文本模型。
  /// **2026-09-10 官方发布 DeepSeek-V4.1-Flash,模型名 `deepseek-flash`,原生多模态**
  /// (文本与视觉同一个模型);旧名 `deepseek-v4-flash` / `deepseek-v4-flash-vision-exp`
  /// 已退役,官方只做兼容路由 —— 本 App 直接用新名。
  static const String deepseekBaseUrl = 'https://api.deepseek.com';
  static const String deepseekChatModel = 'deepseek-flash';

  /// DeepSeek 视觉入口:V4.1 起与文本同款(V4.1-Flash 原生支持图片输入),
  /// 不再有单独的 vision 实验模型。保留该常量作为旧配置的迁移锚点。
  static const String deepseekVisionModel = 'deepseek-flash';

  /// 副槽位(专项文本)内置模型清单 — 拉取 /models 失败时的兜底
  static const List<String> deepseekFallbackModels = [
    'deepseek-flash', // V4.1-Flash:多模态 + 快,默认
    'deepseek-v4-pro', // 高能力(官方 2026-09-14 后继续提供)
  ];

  /// 主槽位(多模态)内置模型清单 — 拉取 /models 失败时的兜底。
  /// 2026-09-10:主槽位加入 `deepseek-flash`(DS 的 V4.1-Flash 原生多模态),
  /// 旧的 `deepseek-v4-flash-vision-exp` 已退役,不再出现在菜单里。
  static const List<String> primaryFallbackModels = [
    'doubao-seed-2-0-mini-260715',   // 最快：速度和成本优先
    'doubao-seed-1-6-flash-250615',  // 闪推：上一代极速
    'doubao-seed-2-1-turbo-260628',  // 新 turbo
    'doubao-seed-2-0-lite-260428',   // 当前默认
    'doubao-seed-2-1-pro-260628',
    'doubao-seed-2-0-pro-260215',
    'doubao-seed-1-6-vision-250815',
    'doubao-seed-1-6-250615',
    'doubao-seed-evolving',
    'deepseek-flash',                // DeepSeek V4.1-Flash(原生多模态)
  ];

  // ── 本地存储 Key ──
  static const String hiveBoxSettings = 'settings';
  static const String keyDoubaoApiKey = 'doubao_api_key';
  static const String keyDoubaoModel = 'doubao_model';
  static const String keyDoubaoBaseUrl = 'doubao_base_url';
  static const String keyDoubaoThinking = 'doubao_thinking';
  static const String keyDeepseekApiKey = 'deepseek_api_key';
  static const String keyDeepseekModel = 'deepseek_model';
  static const String keyDeepseekBaseUrl = 'deepseek_base_url';
  /// 副槽位(专项文本)思考模式,默认 disabled
  static const String keyDeepseekThinking = 'deepseek_thinking';
  /// 追问对话使用的槽位:primary=多模态 / secondary=专项文本
  static const String keyFollowUpSlot = 'follow_up_slot';
  /// 追问对话的思考档位(独立于识图档位)— v1.3.0 起追问恢复 4 档:
  /// 识图(槽位 thinking)只留 2 档是 2026-08-08 用户对应识别延迟的决策,
  /// 追问抽屉不该连坐,v1.3.0 拆分独立存储。
  static const String keyFollowUpThinking = 'follow_up_thinking';
  /// 追问思考档位(4 档,跨模型族通用文案;识图仍用 [thinkingOptions] 2 档)
  static const Map<String, String> followUpThinkingOptions = {
    'disabled': '不思考',
    'low': '低',
    'medium': '中',
    'high': '高',
  };
  /// 暂存的识图会话列表(SavedSession.toJson 的 List)
  static const String keySavedSessions = 'saved_sessions';
  /// 最多保留的暂存会话数
  static const int maxSavedSessions = 5;

  // ── 思考模式 ──
  // (2026-08-08 用户决策:识图只留 不思考/低度 两档——中/高思考调了多轮仍慢,
  //   存量 medium/high 设置自动迁移到 low)
  // disabled → thinking: {type: disabled},完全跳过推理
  // low → thinking: {type: enabled} + reasoning_effort: minimal
  //   (2026-08-07 实测 doubao-seed-2-0-lite-260428:minimal≈3s 复杂图;
  //    budget_tokens 对豆包完全无效)
  // 文案带预估耗时——思考模式实测速度差异大,选择时心里有数
  static const Map<String, String> thinkingOptions = {
    'disabled': '不思考',
    'low': '低·约3s',
  };

  /// DeepSeek 系思考档位(v1.4.4 修正):
  /// DS 官方 reasoning_effort 只有 **low / high / max**(无 medium!
  /// 官方 llm-deepseek 源码 serialize.ts 明确校验:非 low/high/max 直接报错)。
  /// 参考:https://api-docs.deepseek.com/zh-cn/guides/thinking_mode/
  static const Map<String, String> deepseekThinkingOptions = {
    'disabled': '不思考',
    'low': '低',
    'high': '高',
    'max': '极致',
  };

  /// 按模型族取思考档位表:
  /// DeepSeek 系 4 档(官方 low/high/max);豆包/其他维持 2 档。
  static Map<String, String> thinkingOptionsFor(String model) {
    return model.toLowerCase().contains('deepseek')
        ? deepseekThinkingOptions
        : thinkingOptions;
  }

  /// 追问思考档位(按模型族):
  /// DS 与识图同源(disabled/low/high/max,官方无 medium);
  /// 豆包系保留 disabled/low/medium/high 4 档。
  /// v1.7.0 修复:此前追问与设置页共用一张含 medium 的表,
  /// DS 下选「极致」/「高」会被校验打回 disabled(用户实测"点了变不思考")。
  static Map<String, String> followUpThinkingOptionsFor(String model) {
    return model.toLowerCase().contains('deepseek')
        ? deepseekThinkingOptions
        : followUpThinkingOptions;
  }

  // ── 数据库 ──
  static const String dbName = 'readflow.db';

  /// 22(v2.18.0):**助理数据层** —— 新表 `ability_snapshots`(能力项时间序列:
  /// vocab/grammar/reading/output/habit × 数值/单位/来源/置信度/证据)与
  /// `task_events`(任务状态变化的只追加审计);`tutor_tasks` 扩列
  /// (origin/status/started_at/actual_minutes/note/parent_id/goal_tag)支撑
  /// "可编辑任务 + 状态机 + 追踪复盘"。老任务按 `done_at` 非空回填
  /// `status='done'`(只加列不删旧列,周报/小组件读取不受影响)。
  /// 之前是 21(v2.17.0:输出模块数据层 exercise_sets/exercise_items/rubrics/output_attempts)。
  static const int dbVersion = 22;

  // ── 收藏夹 ──
  /// 收藏来源(v2.8 扩展:用户第 10 条"收藏夹要体现不同功能区收藏进来的东西")
  /// - follow_up:追问抽屉里的回答(对话收藏夹)
  /// - vocab:词汇卡片 / 词条(词汇收藏夹)
  /// - article:材料阅读器 / AI 文章里的好句段(文章收藏夹)
  /// - writing:写译批改里的错句与点评(写译收藏夹)
  static const String bookmarkSourceFollowUp = 'follow_up';
  static const String bookmarkSourceVocab = 'vocab';
  static const String bookmarkSourceArticle = 'article';
  static const String bookmarkSourceWriting = 'writing';

  /// 收藏夹分区(顺序即展示顺序;id → 显示名 + 图标说明)
  static const List<Map<String, String>> bookmarkSections = [
    {'id': bookmarkSourceVocab, 'label': '词汇', 'hint': '你在词条上点过 ☆ 的单词'},
    {'id': bookmarkSourceFollowUp, 'label': '对话', 'hint': '追问抽屉里收藏的回答'},
    {'id': bookmarkSourceArticle, 'label': '文章', 'hint': '阅读材料里收藏的句子/段落'},
    {'id': bookmarkSourceWriting, 'label': '写译', 'hint': '写译批改里收藏的问题与好句'},
  ];

  // ── 分类系统 ──
  static const List<String> learningCategories = [
    '教材',
    '书籍',
    '外刊',
    '碎片文章',
    '其他',
  ];
  static const String dbCategoryDefault = '其他';

  // ── Hive 额外 Key ──
  /// 找材料的搜索框记忆(v2.7,用户第 2(3) 条):{分类: 上次搜索词} 的 JSON。
  /// v2.6 之前这个 key 声明了却没人用,而搜索框显示的是**学习画像里的兴趣词** ——
  /// 用户以为"上次搜的东西没清掉",其实是拿画像词冒充搜索历史。
  static const String keyMaterialSearchHistory = 'material_search_history';

  /// 材料中心的个性化找资源偏好(v2.7,用户第 5 条):
  /// 难度档(i+1/i+10/i+100/不限)+ 内容类型 + 题材倾向 + 补充需求,JSON 存。
  static const String keyMaterialPrefs = 'material_prefs';

  /// 「我的」个性化名片(v2.8,用户第 9 条):头像 / 背景 / 签名。
  static const String keyProfileCard = 'profile_card';

  /// 长页面区块的展开/收起/隐藏状态(v2.9,用户 3(1) 条)。
  static const String keyUiSections = 'ui_sections';

  /// 用户自定义的「发现更多」分区(v2.9,用户 3(3) 条)。
  static const String keyCustomTopics = 'custom_topics';

  /// 内容源可用性记忆(v2.2):{sourceId: {ok, at, msg}} 的 JSON。
  /// 为什么存:公开源在不同网络下可达性差别极大(BBC/VOA/TED/Wikipedia 在
  /// 中国大陆实测超时),记住了才能"下次落在上次成功的源上"并如实标注。
  static const String keyMaterialSourceStatus = 'material_source_status';

  /// 朗读音色(v2.0):'system' | 'uk' | 'us',默认跟随系统。
  /// 存的是**语义档位**而不是 BCP-47 语言码:'system' 要按手机当前语区解析
  /// (解析不了才回退 en-US),存语言码就把这层信息丢了。
  static const String keyTtsAccent = 'tts_accent';

  /// 音色档位 → 设置页文案(顺序即展示顺序:默认项在第一个)
  static const Map<String, String> ttsAccentOptions = {
    'system': '跟随系统',
    'uk': '英式发音',
    'us': '美式发音',
  };

  /// 深浅色(v2.2):'system' | 'light' | 'dark',默认跟随系统。
  /// 存语义档位而不是 `Brightness`:'跟随系统' 是用户意图,
  /// 存成当时的亮/暗就把这层意图丢了(系统夜间切换后 App 不会跟着变)。
  static const String keyThemeMode = 'theme_mode';
  static const Map<String, String> themeModeOptions = {
    'system': '跟随系统',
    'light': '浅色',
    'dark': '深色',
  };

  /// 主题风格(v2.42 大肥鱼):与深浅模式正交。'jelly' | 'fish',默认明亮果冻。
  /// 只认这两个 id;缺失/脏数据/读失败一律回退 jelly(见 ThemeController)。
  static const String keyThemeFlavor = 'theme_flavor';
  static const Map<String, String> themeFlavorOptions = {
    'jelly': '明亮果冻',
    'fish': '大肥鱼',
  };

  /// 开屏文案(v2.5,M3):用户可自定义;空串 = 用默认「让语言,回归本质」
  static const String keySplashTagline = 'splash_tagline';

  /// 退出提示"一天只问一次"的日期戳(v2.5)
  static const String keyExitPromptDate = 'exit_prompt_date';

  /// 阅读器显示设置(v2.5,U2):字号乘数与行距 —— 材料阅读器与文章阅读器共用
  static const String keyReaderFontScale = 'reader_font_scale';
  static const String keyReaderLineHeight = 'reader_line_height';

  /// 写译批改的预设提示词(2026-10-20 用户要求可查看/修改/恢复默认)。
  /// 未设置或空串 = 用 `WritingReviewSettings.defaultPrompt`;
  /// 用户把提示词改回默认时会**删除**这个 key,而不是存一份默认文本 ——
  /// 这样以后 App 升级默认提示词时,没自定义过的用户能跟着升级。
  static const String keyWritingReviewPrompt = 'writing_review_prompt';

  /// 写译批改的思考强度(独立于识图/追问的档位,因为批改是另一条链路)。
  /// 存语义档位(disabled/low/...),按当前批改模型族取合法档位表。
  static const String keyWritingReviewThinking = 'writing_review_thinking';

  // ── 生词类型 ──
  static const String wordTypeWord = 'word';
  static const String wordTypePhrase = 'phrase';
  static const String wordTypeSentence = 'sentence';

  // ── 掌握度 ──
  static const int masteryNew = 0;
  static const int masteryLearning = 1;
  static const int masteryMastered = 2;

  // ── 练习类型 ──
  static const String exerciseBackTranslation = 'back_translation';

  // ── 分析模式 ──
  static const String analysisModeMarked = 'marked';
  static const String analysisModeFullText = 'fullText';

  // ── 自动更新(GitHub Release)──
  /// GitHub 用户名,为空则跳过更新检查
  static const String githubOwner = '820sz';
  static const String githubRepo = 'ai-shangwaiyu';
}
