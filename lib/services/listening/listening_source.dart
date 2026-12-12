/// 听力源注册表(v2.33 听力频道第一步)。
///
/// 为什么单开一层而不是把 URL 散在页面里:
/// 1. **合法边界要写在一处**——只用**公开发布**的播客/订阅源(RSS 生来就是给程序读的),
///    只用条目里提供的音频地址(enclosure),不抓站内播放器、不下载重分发、不内置版权音频;
/// 2. **可达性必须如实标注**——2026-09 在本项目开发环境实测(见 `material_source.dart`
///    顶部注释):`feeds.npr.org` 直连正常;BBC / VOA / TED(feedburner)超时不可达。
///    所以预置源分两档:[ListeningReach.verified] 与 [ListeningReach.maybeBlocked],
///    界面对后者写"当前网络可能打不开,可用「添加 RSS」换源",**不假装能用**;
/// 3. 用户可自己加 RSS(设置里粘贴 feed 地址),这是主入口之外唯一的逃生口。
///
/// 纯函数 + Hive 读写,不联网。
library;

import 'package:hive_flutter/hive_flutter.dart';

import '../../config/constants.dart';

/// 预置源可达性(实测结论,不是猜的)
enum ListeningReach {
  /// 开发环境实测可直连
  verified,

  /// 实测超时/不可达(用户当前网络也许可以,所以不删,只如实标注)
  maybeBlocked,
}

/// 一个听力源(公开订阅源)。
class ListeningSource {
  const ListeningSource({
    required this.id,
    required this.label,
    required this.feedUrl,
    required this.description,
    required this.license,
    this.topics = const <String>[],
    this.level = 3,
    this.reach = ListeningReach.maybeBlocked,
    this.preset = true,
  });

  /// 稳定 id(`npr_planet_money` / `user_<hash>`)
  final String id;

  final String label;

  /// 订阅源地址(RSS/Atom)
  final String feedUrl;

  /// 一句话内容说明(界面副标题)
  final String description;

  /// 版权/使用边界(界面必须能看到,不藏起来)
  final String license;

  /// 主题标签(新闻/科普/生活/文化…)
  final List<String> topics;

  /// 难度档 1~5(1 = i+0 易,5 = 挑战);用于"按难度挑一集"
  final int level;

  final ListeningReach reach;

  /// 是否内置预置源(用户自加 = false,可删)
  final bool preset;

  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'label': label,
        'feedUrl': feedUrl,
        'description': description,
        'topics': topics,
      };

  static ListeningSource? fromMap(Map<Object?, Object?> raw) {
    final String id = (raw['id'] ?? '').toString();
    final String url = (raw['feedUrl'] ?? '').toString();
    if (id.isEmpty || url.isEmpty) return null;
    return ListeningSource(
      id: id,
      label: (raw['label'] ?? '').toString().isEmpty
          ? _hostOf(url)
          : raw['label'].toString(),
      feedUrl: url,
      description: '自己添加的订阅源',
      license: '来源与版权以该订阅源自身声明为准;仅限个人学习收听,不再分发',
      topics: const <String>[],
      level: 3,
      reach: ListeningReach.verified,
      preset: false,
    );
  }

  static String hostOf(String url) => _hostOf(url);

  static String _hostOf(String url) {
    try {
      return Uri.parse(url).host.isEmpty ? '我的订阅源' : Uri.parse(url).host;
    } catch (_) {
      return '我的订阅源';
    }
  }
}

/// 源注册表:预置 + 用户自加(Hive,不新建 box,沿用 settings)。
class ListeningSources {
  ListeningSources._();

  static const String hiveKeyUser = 'listening_user_sources';

  /// 预置源。
  ///
  /// 只放**公开分发的播客订阅**(RSS/Atom)。每一条都写明来源与版权口径:
  /// NPR 内容 © NPR,个人学习收听;BBC/VOA/TED 同理,且在中国大陆网络下大概率打不开。
  static const List<ListeningSource> presets = <ListeningSource>[
    ListeningSource(
      id: 'npr_life_kit',
      label: 'NPR · Life Kit',
      feedUrl: 'https://feeds.npr.org/510338/podcast.xml',
      description: '生活建议短节目,句子短、语速自然,适合每天 5 分钟泛听',
      license: '内容 © NPR,仅限个人学习收听,请勿再分发或商用',
      topics: <String>['生活', '科普'],
      level: 2,
      reach: ListeningReach.verified,
    ),
    ListeningSource(
      id: 'npr_planet_money',
      label: 'NPR · Planet Money',
      feedUrl: 'https://feeds.npr.org/510289/podcast.xml',
      description: '经济与生活故事,叙事性强,适合练"抓大意 + 关键数字"',
      license: '内容 © NPR,仅限个人学习收听,请勿再分发或商用',
      topics: <String>['经济', '故事'],
      level: 3,
      reach: ListeningReach.verified,
    ),
    ListeningSource(
      id: 'npr_up_first',
      label: 'NPR · Up First',
      feedUrl: 'https://feeds.npr.org/510318/podcast.xml',
      description: '每日新闻简报,信息密度高,适合中高级泛听',
      license: '内容 © NPR,仅限个人学习收听,请勿再分发或商用',
      topics: <String>['新闻'],
      level: 4,
      reach: ListeningReach.verified,
    ),
    ListeningSource(
      id: 'ted_talks',
      label: 'TED Talks Daily',
      feedUrl: 'https://feeds.feedburner.com/TEDTalks_audio',
      description: '演讲音频,主题广、表达地道,适合精听段落',
      license: 'TED 内容版权归 TED Conferences 所有,仅限个人学习收听',
      topics: <String>['演讲', '科普'],
      level: 4,
      reach: ListeningReach.maybeBlocked,
    ),
    ListeningSource(
      id: 'bbc_6min',
      label: 'BBC · 6 Minute English',
      feedUrl:
          'https://feeds.bbci.co.uk/learningenglish/english/features/6-minute-english/rss.xml',
      description: '六分钟教学节目,配文字稿,难度平滑',
      license: 'BBC 版权内容,仅限个人学习收听/阅读,请勿再分发或商用',
      topics: <String>['教学', '新闻'],
      level: 2,
      reach: ListeningReach.maybeBlocked,
    ),
    ListeningSource(
      id: 'voa_le',
      label: 'VOA Learning English',
      feedUrl: 'https://learningenglish.voanews.com/api/zkupxuqomt',
      description: '慢速英语新闻,适合入门听力',
      license: 'VOA 为美国联邦政府资助的公共领域内容;仍仅限个人学习使用',
      topics: <String>['新闻', '教学'],
      level: 1,
      reach: ListeningReach.maybeBlocked,
    ),
  ];

  /// 预置 + 用户自加(用户的排在前面:是他自己加的,优先显示)
  static List<ListeningSource> all() {
    final List<ListeningSource> users = userSources();
    return <ListeningSource>[...users, ...presets];
  }

  static ListeningSource? byId(String id) {
    for (final ListeningSource s in all()) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// 用户自加的源(坏数据跳过,不抛)
  static List<ListeningSource> userSources() {
    final Object? raw = _box?.get(hiveKeyUser);
    if (raw is! List) return const <ListeningSource>[];
    final List<ListeningSource> out = <ListeningSource>[];
    for (final Object? e in raw) {
      if (e is Map) {
        final ListeningSource? s =
            ListeningSource.fromMap(<Object?, Object?>{...e});
        if (s != null) out.add(s);
      }
    }
    return out;
  }

  /// 校验用户粘贴的地址;返回给用户看的一句话,null = 通过。
  ///
  /// 只接受 http(s):别的 scheme(file/ftp/content)不属于"公开订阅源"。
  static String? validateUrl(String raw) {
    final String url = raw.trim();
    if (url.isEmpty) return '先粘贴订阅源地址(RSS / Atom 链接)';
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return '这不像一个链接,检查一下有没有复制完整';
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return '只支持 http / https 的订阅源地址';
    }
    if (uri.host.isEmpty) return '链接里没有域名,可能复制漏了';
    if (byId(userIdFor(url)) != null || _presetHasUrl(url)) {
      return '这个订阅源已经加过了';
    }
    return null;
  }

  static bool _presetHasUrl(String url) {
    for (final ListeningSource s in presets) {
      if (s.feedUrl == url) return true;
    }
    return false;
  }

  /// 由地址推导稳定 id(同一个地址重复添加不会产生两条)
  static String userIdFor(String url) =>
      'user_${url.trim().hashCode.toRadixString(16)}';

  /// 添加用户源;返回失败原因(null = 成功)
  static Future<String?> addUser(String url, {String? label}) async {
    final String? err = validateUrl(url);
    if (err != null) return err;
    final ListeningSource src = ListeningSource(
      id: userIdFor(url),
      label: (label ?? '').trim().isEmpty
          ? ListeningSource.hostOf(url)
          : label!.trim(),
      feedUrl: url.trim(),
      description: '自己添加的订阅源',
      license: '来源与版权以该订阅源自身声明为准;仅限个人学习收听,不再分发',
      preset: false,
      reach: ListeningReach.verified,
    );
    final List<Map<String, Object?>> next = <Map<String, Object?>>[
      for (final ListeningSource s in userSources()) s.toMap(),
      src.toMap(),
    ];
    await _box?.put(hiveKeyUser, next);
    return null;
  }

  static Future<void> removeUser(String id) async {
    final List<Map<String, Object?>> next = <Map<String, Object?>>[
      for (final ListeningSource s in userSources())
        if (s.id != id) s.toMap(),
    ];
    await _box?.put(hiveKeyUser, next);
  }

  /// Hive 可能还没打开(测试/冷启动早期):读写一律走 getter,返回 null 时当"没有"。
  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }
}
