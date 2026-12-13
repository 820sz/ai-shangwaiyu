import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_hub/material_hub_home_view.dart';
import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_need.dart';

/// B4-1「不感兴趣」账本 + 首屏按天轮换的验收测试。
///
/// 守两类真实故障：
/// 1. 账本写不进/读不回 → 用户点「不感兴趣」后重进页面同一批又回来
///    （用户原话："也没法删去或者点不感兴趣"）；
/// 2. 首屏编排不稳 → 同一天进两次顺序不同（像乱翻），或跨天完全不变
///    （用户原话："推荐的每天都是那几个"）。
void main() {
  late Directory hiveDir;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('hive_material_hide');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    hiveDir.deleteSync(recursive: true);
  });

  /// 造一个"推荐条目"（只用 url + materialId 两种身份）
  ({String? url, int? id}) item(String? url, [int? id]) => (url: url, id: id);

  String keyOf(({String? url, int? id}) e) =>
      materialHideKey(url: e.url, materialId: e.id);

  group('隐藏键（recommendation identity）', () {
    test('http/https/utm/锚点/尾斜杠都归一成同一个键', () {
      final a = materialHideKey(url: 'https://www.npr.org/story/1');
      expect(a, 'www.npr.org/story/1');
      expect(materialHideKey(url: 'http://WWW.NPR.ORG/Story/1/'), a);
      expect(
        materialHideKey(url: 'https://www.npr.org/story/1?utm_source=x#top'),
        a,
      );
    });

    test('没有 url 的已入库材料用 id 兜底；两样都没有 = 空（不可隐藏）', () {
      expect(materialHideKey(url: '', materialId: 42), 'id:42');
      expect(materialHideKey(url: null, materialId: 42), 'id:42');
      expect(materialHideKey(url: '', materialId: null), '');
    });
  });

  group('账本封顶', () {
    test('超过 300 条丢最旧，保留最近的 300 条', () {
      final ledger = <String, int>{
        for (var i = 0; i < 305; i++) 'k$i': 1000 + i,
      };
      final capped = capMaterialHiddenLedger(ledger);
      expect(capped.length, kMaterialHiddenMax);
      // 最旧的 5 条（k0..k4）被丢掉，最新的一条还在
      expect(capped.keys, isNot(contains('k0')));
      expect(capped.keys, isNot(contains('k4')));
      expect(capped.containsKey('k5'), isTrue);
      expect(capped.containsKey('k304'), isTrue);
    });

    test('没超上限时原样（不改传入表）', () {
      final ledger = <String, int>{'a': 1, 'b': 2};
      final capped = capMaterialHiddenLedger(ledger);
      expect(capped, ledger);
      expect(identical(capped, ledger), isFalse);
    });
  });

  group('过滤已隐藏', () {
    test('隐藏的剔除，键为空的条目保留（无从判断就不藏）', () {
      final list = <({String? url, int? id})>[
        item('https://a.com/1'),
        item('https://b.com/2'),
        item(null, 9),
        item('', null),
      ];
      final out = filterHiddenMaterialItems(
        list,
        <String>{
          materialHideKey(url: 'https://a.com/1'),
          materialHideKey(url: '', materialId: 9),
        },
        keyOf,
      );
      expect(out.length, 2);
      expect(out.map((e) => e.url), <String?>['https://b.com/2', '']);
    });
  });

  group('按天稳定轮换', () {
    final items = <({String? url, int? id})>[
      for (var i = 0; i < 8; i++) item('https://x.com/$i'),
    ];

    test('同一天两次编排顺序完全一致（不是随机数）', () {
      final day = DateTime(2026, 12, 13, 9);
      final a = rotateMaterialByDay(items, day: day, keyOf: keyOf);
      final b = rotateMaterialByDay(
        items,
        day: DateTime(2026, 12, 13, 23, 59),
        keyOf: keyOf,
      );
      expect(a.map((e) => e.url), b.map((e) => e.url));
      expect(a.length, items.length, reason: '洗牌不能丢条目');
    });

    test('跨天顺序会变（否则"每天都是那几个"）', () {
      final d13 = rotateMaterialByDay(
        items,
        day: DateTime(2026, 12, 13),
        keyOf: keyOf,
      );
      // 连试两天：至少有一天与今天不同（单天可能恰好同序，不必苛求）
      final d14 = rotateMaterialByDay(
        items,
        day: DateTime(2026, 12, 14),
        keyOf: keyOf,
      );
      final d15 = rotateMaterialByDay(
        items,
        day: DateTime(2026, 12, 15),
        keyOf: keyOf,
      );
      final same =
          d13.map((e) => e.url).join('|') == d14.map((e) => e.url).join('|') &&
              d13.map((e) => e.url).join('|') ==
                  d15.map((e) => e.url).join('|');
      expect(same, isFalse, reason: '跨天必须换一批，不能三天一模一样');
    });
  });

  group('首屏优先给上次没给过的', () {
    test('上次首屏那 3 条被挪到后面，新条目先上', () {
      final items = <({String? url, int? id})>[
        for (var i = 0; i < 6; i++) item('https://x.com/$i'),
      ];
      final lastTop = <String>{
        materialHideKey(url: 'https://x.com/0'),
        materialHideKey(url: 'https://x.com/1'),
        materialHideKey(url: 'https://x.com/2'),
      };
      final arranged = preferFreshMaterialTop(
        items,
        lastTopKeys: lastTop,
        top: 3,
        keyOf: keyOf,
      );
      expect(
        arranged.take(3).map((e) => e.url).toSet(),
        <String?>{'https://x.com/3', 'https://x.com/4', 'https://x.com/5'},
      );
    });

    test('上次给过的只有 1 条时，剩下 2 个首屏位由新条目补齐', () {
      final items = <({String? url, int? id})>[
        for (var i = 0; i < 2; i++) item('https://x.com/$i'),
      ];
      final arranged = preferFreshMaterialTop(
        items,
        lastTopKeys: <String>{materialHideKey(url: 'https://x.com/0')},
        top: 3,
        keyOf: keyOf,
      );
      expect(arranged.first.url, 'https://x.com/1');
    });
  });

  group('今日精读首屏编排（过滤 + 轮换 + 新鲜度）', () {
    test('隐藏的被剔掉；take 生效；空隐藏/空上次不影响顺序稳定', () {
      final items = <({String? url, int? id})>[
        for (var i = 0; i < 6; i++) item('https://x.com/$i'),
      ];
      final day = DateTime(2026, 12, 13);
      final all = arrangeMaterialDailyCandidates(
        items,
        day: day,
        hiddenKeys: <String>{},
        lastTopKeys: <String>{},
        keyOf: keyOf,
        take: 0,
      );
      expect(all.length, 6);

      final hiddenOne = arrangeMaterialDailyCandidates(
        items,
        day: day,
        hiddenKeys: <String>{materialHideKey(url: 'https://x.com/2')},
        lastTopKeys: <String>{},
        keyOf: keyOf,
        take: 0,
      );
      expect(hiddenOne.length, 5);
      expect(
        hiddenOne.map((e) => e.url),
        isNot(contains('https://x.com/2')),
      );
      expect(
        hiddenOne.map((e) => e.url).join('|'),
        all
            .where((e) => e.url != 'https://x.com/2')
            .map((e) => e.url)
            .join('|'),
        reason: '剔掉一条后其余顺序不该被打乱',
      );

      final top3 = arrangeMaterialDailyCandidates(
        items,
        day: day,
        hiddenKeys: <String>{},
        lastTopKeys: <String>{},
        keyOf: keyOf,
      );
      expect(top3.length, kMaterialDailyTopCount);
    });
  });

  group('账本读写（Hive 往返）', () {
    test('隐藏 → 读到 → 计数；取消隐藏 → 空', () async {
      expect(MaterialHideLedger.hiddenKeys(), isEmpty);
      final key = materialHideKey(url: 'https://example.com/a');
      expect(await MaterialHideLedger.hide(key), isTrue);
      expect(MaterialHideLedger.hiddenKeys(), <String>{key});
      expect(MaterialHideLedger.count(), 1);
      expect(MaterialHideLedger.contains(key), isTrue);

      expect(await MaterialHideLedger.unhide(key), isTrue);
      expect(MaterialHideLedger.hiddenKeys(), isEmpty);
      expect(MaterialHideLedger.count(), 0);
    });

    test('重复隐藏幂等；空键不写；恢复返回条数', () async {
      final a = materialHideKey(url: 'https://example.com/a');
      final b = materialHideKey(url: 'https://example.com/b');
      await MaterialHideLedger.hide(a);
      await MaterialHideLedger.hide(a);
      await MaterialHideLedger.hide(b);
      expect(MaterialHideLedger.count(), 2);
      expect(await MaterialHideLedger.hide('  '), isFalse);
      expect(MaterialHideLedger.count(), 2);

      expect(await MaterialHideLedger.clearAll(), 2);
      expect(MaterialHideLedger.hiddenKeys(), isEmpty);
      expect(await MaterialHideLedger.clearAll(), 0);
    });

    test('账本超过上限后自动丢最旧（写 305 条留 300 条）', () async {
      for (var i = 0; i < 305; i++) {
        await MaterialHideLedger.hide(
          materialHideKey(url: 'https://example.com/$i'),
          now: DateTime(2026, 12, 13).add(Duration(minutes: i)),
        );
      }
      final keys = MaterialHideLedger.hiddenKeys();
      expect(keys.length, kMaterialHiddenMax);
      expect(keys.contains('example.com/0'), isFalse);
      expect(keys.contains('example.com/304'), isTrue);
    });

    test('脏数据（不是 Map / 值不是数字）当空账本，不抛', () async {
      final box = Hive.box(AppConstants.hiveBoxSettings);
      await box.put(kMaterialHiddenIdsKey, <String>['坏数据', '不是 map']);
      expect(MaterialHideLedger.hiddenKeys(), isEmpty);

      await box.put(kMaterialHiddenIdsKey, <String, Object?>{
        'good': 1,
        'bad': 'xx',
        'also': 3.0,
      });
      expect(MaterialHideLedger.hiddenKeys(), <String>{'good', 'also'});
    });

    test('首屏记录：存进去读回来是同一组;脏数据当空', () async {
      expect(MaterialHideLedger.lastDailyTopKeys(), isEmpty);
      await MaterialHideLedger.saveDailyTop(<String>['a', 'b', '']);
      expect(MaterialHideLedger.lastDailyTopKeys(), <String>{'a', 'b'});

      final box = Hive.box(AppConstants.hiveBoxSettings);
      await box.put(kMaterialDailyTopKey, '不是 map');
      expect(MaterialHideLedger.lastDailyTopKeys(), isEmpty);
    });
  });

  group('材料中心首页的「不感兴趣 / 恢复」入口（真实组件）', () {
    /// 只测展示层的契约:按钮点了要回调、隐藏数 > 0 才有恢复入口。
    Future<void> pumpHub(
      WidgetTester tester, {
      required List<MaterialHubDaily> daily,
      required ValueChanged<MaterialHubDaily>? onHideDaily,
      int hiddenCount = 0,
      VoidCallback? onRestoreHidden,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: MaterialHubHomeView(
              need: const MaterialNeed(),
              libraryCount: 5,
              daily: daily,
              onOpenDaily: (_) {},
              onShuffleDaily: () {},
              onOpenNeed: () {},
              onOpenDirection: (_) {},
              onOpenLibrary: () {},
              onHideDaily: onHideDaily,
              hiddenCount: hiddenCount,
              onRestoreHidden: onRestoreHidden,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }

    const daily = <MaterialHubDaily>[
      MaterialHubDaily(
        title: 'Alpha story',
        kind: 'news',
        url: 'https://example.com/alpha',
      ),
      MaterialHubDaily(
        title: 'Beta story',
        kind: 'news',
        url: 'https://example.com/beta',
      ),
    ];

    testWidgets('点「不感兴趣」→ 回调拿到是这张卡（页面据此记账并移除）', (tester) async {
      MaterialHubDaily? hidden;
      await pumpHub(
        tester,
        daily: daily,
        onHideDaily: (d) => hidden = d,
      );
      expect(find.text('Alpha story'), findsWidgets);
      // 「不感兴趣」在卡片的圆形动作行里:第一张卡的那个
      final buttons = find.byTooltip('不感兴趣');
      expect(buttons, findsWidgets);
      await tester.tap(buttons.first);
      await tester.pump();
      expect(hidden?.url, 'https://example.com/alpha');
    });

    testWidgets('没有隐藏过 → 不显示恢复入口；隐藏过 → 显示条数并可点', (tester) async {
      var restored = 0;
      await pumpHub(
        tester,
        daily: daily,
        onHideDaily: (_) {},
        hiddenCount: 0,
      );
      expect(find.textContaining('恢复已隐藏'), findsNothing);

      await pumpHub(
        tester,
        daily: daily,
        onHideDaily: (_) {},
        hiddenCount: 2,
        onRestoreHidden: () => restored++,
      );
      final restore = find.textContaining('恢复已隐藏');
      expect(restore, findsOneWidget);
      expect(tester.widget<Text>(restore).data, contains('2 条'));
      await tester.ensureVisible(restore);
      await tester.pump();
      await tester.tap(restore);
      await tester.pump();
      expect(restored, 1);
    });

    testWidgets('没传 onHideDaily（渲染/纯展示用法）时不出现点不动的按钮', (tester) async {
      await pumpHub(tester, daily: daily, onHideDaily: null);
      expect(find.byTooltip('不感兴趣'), findsNothing);
    });
  });
}
