import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/material_title_translation.dart';

/// v2.40 标题译名服务（`MaterialTitleTranslation`）：
/// 批量 ≤20、Hive 缓存（成功 30 天 / 失败 6h 冷却 / 上限 500）、并发 in-flight
/// 去重、坏译文拒收、可注入 translator / 时钟（测试不调模型、不联网）。
void main() {
  late Directory hiveDir;
  late DateTime now;
  late List<List<String>> calls;
  late Map<String, String> dict;

  MaterialTitleTranslation svc({bool fail = false}) {
    return MaterialTitleTranslation(
      clock: () => now,
      translator: (List<String> titles) async {
        calls.add(List<String>.from(titles));
        if (fail) throw StateError('api down');
        return <String, String>{
          for (final t in titles)
            if (dict.containsKey(t)) t: dict[t]!,
        };
      },
    );
  }

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('hive_title_trans_240');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    now = DateTime(2026, 12, 16, 14, 30);
    calls = <List<String>>[];
    dict = <String, String>{};
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    if (hiveDir.existsSync()) hiveDir.deleteSync(recursive: true);
  });

  group('纯函数', () {
    test('normalizeMaterialTitleKey：trim/压空白/小写', () {
      expect(normalizeMaterialTitleKey('  The   Science of Sleep '),
          'the science of sleep');
      expect(normalizeMaterialTitleKey('睡眠 与记忆'), '睡眠 与记忆');
    });

    test('isUsableChineseTitle：必须含汉字、至少 2 字、不能与英文原题相同', () {
      expect(isUsableChineseTitle('The Science of Sleep', '睡眠与记忆的科学'), isTrue);
      expect(isUsableChineseTitle('AI and Learning', 'AI 与学习'), isTrue);
      expect(isUsableChineseTitle('The Science of Sleep', 'The Science of Sleep'), isFalse);
      expect(isUsableChineseTitle('Title', 'English only'), isFalse);
      expect(isUsableChineseTitle('Title', '中'), isFalse);
      expect(isUsableChineseTitle('Title', '  '), isFalse);
    });
  });

  group('批量翻译 + 缓存', () {
    test('每批 ≤20 条；25 条拆 2 批；同批/后续命中缓存不重复调 translator', () async {
      for (var i = 0; i < 25; i++) {
        dict['Research title number $i about learning'] = '学习研究标题第 $i 号';
      }
      final titles = <String>[
        for (var i = 0; i < 25; i++) 'Research title number $i about learning',
      ];
      final t = svc();
      final out = await t.translateAll(titles);
      expect(out, hasLength(25));
      expect(calls.map((c) => c.length).toList(), <int>[20, 5],
          reason: '20 条一批（与 DeepseekApiService.translateTitles 上限一致）');
      expect(out['Research title number 24 about learning'], '学习研究标题第 24 号');
      // 第二次：全部命中 Hive 缓存
      final again = await t.translateAll(titles);
      expect(again, hasLength(25));
      expect(again['Research title number 0 about learning'], '学习研究标题第 0 号');
      expect(calls, hasLength(2), reason: '缓存命中不重复调模型');
      // 缓存落 Hive（key 稳定）
      final raw = Hive.box(AppConstants.hiveBoxSettings)
          .get(MaterialTitleTranslation.cacheKey);
      expect(raw, isA<String>());
      final decoded = jsonDecode(raw as String) as Map<String, dynamic>;
      expect((decoded['entries'] as Map).length, 25);
    });

    test('归一标题命中缓存（多空格/大小写差异）；返回 map 用调用方原 key', () async {
      dict['The Science of Sleep'] = '睡眠的科学';
      final t = svc();
      await t.translateAll(<String>['The Science of Sleep']);
      expect(calls, hasLength(1));
      final out = await t.translateAll(<String>['  the   science of sleep  ']);
      expect(out['the   science of sleep'], '睡眠的科学');
      expect(calls, hasLength(1), reason: '归一后命中缓存');
    });

    test('成功缓存 30 天：29 天仍命中；超过 30 天重新翻译', () async {
      dict['A Long Article Title'] = '一篇长文章标题';
      final t = svc();
      await t.translateAll(<String>['A Long Article Title']);
      expect(calls, hasLength(1));
      now = now.add(const Duration(days: 29));
      await t.translateAll(<String>['A Long Article Title']);
      expect(calls, hasLength(1), reason: '29 天仍在 30 天有效期内');
      now = now.add(const Duration(days: 2));
      final out = await t.translateAll(<String>['A Long Article Title']);
      expect(calls, hasLength(2), reason: '超过 30 天 → 重新翻译');
      expect(out['A Long Article Title'], '一篇长文章标题');
    });

    test('失败 6 小时冷却：冷却内不重试；过冷却再试并能成功', () async {
      final bad = svc(fail: true);
      final first = await bad.translateAll(<String>['Some Failed Title']);
      expect(first, isEmpty);
      expect(calls, hasLength(1));
      // 同一实例/新实例（缓存是 Hive 级的）在冷却内都不再打模型
      final t = svc();
      dict['Some Failed Title'] = '某个失败过的标题';
      await t.translateAll(<String>['Some Failed Title']);
      expect(calls, hasLength(1), reason: '6h 冷却内不重试失败标题');
      now = now.add(const Duration(hours: 7));
      final out = await t.translateAll(<String>['Some Failed Title']);
      expect(calls, hasLength(2));
      expect(out['Some Failed Title'], '某个失败过的标题');
    });

    test('坏译文（与英文相同/无汉字）不入结果，并按失败冷却', () async {
      dict['Bad Translation Title'] = 'Bad Translation Title';
      dict['No Chinese Title'] = 'Only English Again';
      dict['Good Translation Title'] = '好的翻译标题';
      final t = svc();
      final out = await t.translateAll(<String>[
        'Bad Translation Title',
        'No Chinese Title',
        'Good Translation Title',
      ]);
      expect(out.keys, <String>['Good Translation Title']);
      expect(out['Good Translation Title'], '好的翻译标题');
      expect(calls, hasLength(1));
      // 坏的两条进失败冷却；好的进成功缓存
      final second = await t.translateAll(<String>[
        'Bad Translation Title',
        'Good Translation Title',
      ]);
      expect(second.keys, <String>['Good Translation Title']);
      expect(calls, hasLength(1), reason: '坏译文不反复重试');
    });

    test('模型没返回某条（漏译）：不入结果；其余照常', () async {
      dict['Translated One'] = '翻译出来的一条';
      final t = svc();
      final out = await t.translateAll(<String>[
        'Translated One',
        'Missing From Model',
      ]);
      expect(out, <String, String>{'Translated One': '翻译出来的一条'});
    });

    test('并发 in-flight 去重：同一标题并发调用只发一次模型请求，两边都拿到结果', () async {
      // 用可放行的 translator 模拟慢请求
      final gate = <String, Completer<Map<String, String>>>{};
      var modelCalls = 0;
      final t = MaterialTitleTranslation(
        clock: () => now,
        translator: (List<String> titles) {
          modelCalls++;
          final c = Completer<Map<String, String>>();
          gate[titles.first] = c;
          return c.future;
        },
      );
      final f1 = t.translateAll(<String>['A Slow Shared Title']);
      final f2 = t.translateAll(<String>['A Slow Shared Title']);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(modelCalls, 1, reason: '并发同标题只发一次');
      gate['A Slow Shared Title']!
          .complete(<String, String>{'A Slow Shared Title': '一个慢速共享标题'});
      final r1 = await f1;
      final r2 = await f2;
      expect(r1['A Slow Shared Title'], '一个慢速共享标题');
      expect(r2['A Slow Shared Title'], '一个慢速共享标题');
    });

    test('缓存上限 500：写超过 500 条后裁掉最旧，最新保留', () async {
      final t = MaterialTitleTranslation(
        clock: () => now,
        translator: (List<String> titles) async {
          calls.add(List<String>.from(titles));
          // 每批推进 1 分钟，让 at 有严格先后（裁最旧）
          now = now.add(const Duration(minutes: 1));
          return <String, String>{
            for (final title in titles) title: '中文译名 ${title.split(' ').last}',
          };
        },
      );
      final titles = <String>[
        for (var i = 0; i < 505; i++) 'Cache title number $i',
      ];
      final out = await t.translateAll(titles);
      expect(out, hasLength(505));
      expect(calls.map((c) => c.length).toList().first, 20);
      expect(calls, hasLength(26), reason: '505/20 → 26 批');
      final raw = Hive.box(AppConstants.hiveBoxSettings)
          .get(MaterialTitleTranslation.cacheKey) as String;
      final entries =
          (jsonDecode(raw) as Map<String, dynamic>)['entries'] as Map;
      expect(entries.length, MaterialTitleTranslation.maxEntries);
      expect(entries.containsKey('cache title number 504'), isTrue,
          reason: '最新一批（500..504）全部保留');
      for (var i = 500; i < 505; i++) {
        expect(entries.containsKey('cache title number $i'), isTrue);
      }
      // 裁掉 5 条最旧批次（0..19 同批同 at，裁哪 5 条不保证 → 只数数量）
      var firstBatchKept = 0;
      for (var i = 0; i < 20; i++) {
        if (entries.containsKey('cache title number $i')) firstBatchKept++;
      }
      expect(firstBatchKept, 15, reason: '最旧批次 20 条里裁掉 5 条');
      final newestAt =
          ((entries['cache title number 504'] as Map)['at'] as num).toInt();
      final oldestAt =
          ((entries['cache title number 0'] as Map)['at'] as num).toInt();
      expect(oldestAt, lessThan(newestAt));
    });

    test('translator 抛异常：不抛、返回 {}，并写失败冷却（下次短时间不再打）', () async {
      final t = svc(fail: true);
      final out = await t.translateAll(<String>['Will Fail Title']);
      expect(out, isEmpty);
      expect(calls, hasLength(1));
      final again = await t.translateAll(<String>['Will Fail Title']);
      expect(again, isEmpty);
      expect(calls, hasLength(1));
    });

    test('clearCache：清空后重新翻译', () async {
      dict['Cache Me Title'] = '缓存我标题';
      final t = svc();
      await t.translateAll(<String>['Cache Me Title']);
      expect(calls, hasLength(1));
      await MaterialTitleTranslation.clearCache();
      final out = await t.translateAll(<String>['Cache Me Title']);
      expect(out['Cache Me Title'], '缓存我标题');
      expect(calls, hasLength(2));
    });
  });
}
