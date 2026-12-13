import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/material_resume.dart';

/// v2.38 · 「继续读」手动指定 + 自动顺延的验收测试。
///
/// 用户原话：「这个"继续读"的材料好像不会换？也不支持用户自己编辑换」。
/// 这里锁两条规则：
/// 1. 手动指定优先，并且**能一键回到自动**；
/// 2. 自动模式**不能永远卡在同一篇**：7 天没新进度就顺延到下一篇有进度的；
///    全都没进度才保持最近那一篇（不显示空卡）。
void main() {
  late Directory hiveDir;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('hive_resume_pin');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    await ReadingResumePin.clearAllForTest();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    hiveDir.deleteSync(recursive: true);
  });

  ResumeCandidate c(
    int id, {
    double percent = 40,
    bool finished = false,
    DateTime? at,
  }) =>
      ResumeCandidate(
        materialId: id,
        percent: percent,
        finished: finished,
        updatedAt: at,
      );

  final day0 = DateTime(2026, 12, 14, 9);

  group('自动选材', () {
    test('优先最近读过的那一篇', () {
      final id = pickResumeMaterialId(
        <ResumeCandidate>[
          c(1, at: day0.subtract(const Duration(days: 3))),
          c(2, at: day0.subtract(const Duration(hours: 2))),
          c(3, at: day0.subtract(const Duration(days: 1))),
        ],
        now: day0,
      );
      expect(id, 2);
    });

    test('最近那篇 7 天没动 → 顺延到下一篇有进度的', () {
      final id = pickResumeMaterialId(
        <ResumeCandidate>[
          c(1, at: day0.subtract(const Duration(days: 20))),
          c(2, at: day0.subtract(const Duration(days: 9))),
          c(3, at: day0.subtract(const Duration(days: 2))),
        ],
        now: day0,
      );
      expect(id, 3, reason: '不能永远卡在很久没动的那篇');
    });

    test('全都超过 7 天没进度 → 保持最近那一篇（不显示空卡）', () {
      final id = pickResumeMaterialId(
        <ResumeCandidate>[
          c(1, at: day0.subtract(const Duration(days: 30))),
          c(2, at: day0.subtract(const Duration(days: 20))),
        ],
        now: day0,
      );
      expect(id, 2);
    });

    test('读完的、还没开始读的都不算候选', () {
      final id = pickResumeMaterialId(
        <ResumeCandidate>[
          c(1, percent: 100, finished: true, at: day0),
          c(2, percent: 0, at: day0),
          c(3, percent: 12, at: day0.subtract(const Duration(hours: 1))),
        ],
        now: day0,
      );
      expect(id, 3);
    });

    test('一篇在读的都没有 → null（页面走"今天读什么"引导，不是空卡）', () {
      expect(
        pickResumeMaterialId(
          <ResumeCandidate>[
            c(1, percent: 100, finished: true, at: day0),
            c(2, percent: 0, at: day0),
          ],
          now: day0,
        ),
        isNull,
      );
      expect(pickResumeMaterialId(const <ResumeCandidate>[], now: day0), isNull);
    });

    test('缺进度时间的候选不会抢首位（排在有时间的后面）', () {
      final id = pickResumeMaterialId(
        <ResumeCandidate>[
          c(1),
          c(2, at: day0.subtract(const Duration(hours: 3))),
        ],
        now: day0,
      );
      expect(id, 2);
    });
  });

  group('手动指定', () {
    test('指定哪篇就是哪篇（哪怕它不是最近的、哪怕它很久没动）', () {
      final id = pickResumeMaterialId(
        <ResumeCandidate>[
          c(1, at: day0.subtract(const Duration(days: 40))),
          c(2, at: day0.subtract(const Duration(hours: 1))),
        ],
        pinnedId: 1,
        now: day0,
      );
      expect(id, 1);
    });

    test('指定的那篇已经读完/不存在 → 落回自动（不显示空卡）', () {
      final id = pickResumeMaterialId(
        <ResumeCandidate>[
          c(1, percent: 100, finished: true, at: day0),
          c(2, at: day0.subtract(const Duration(hours: 1))),
        ],
        pinnedId: 1,
        now: day0,
      );
      expect(id, 2);
    });
  });

  group('指定偏好的 Hive 往返', () {
    test('没指定过 = 自动；指定后读到；给 null 回到自动', () async {
      expect(ReadingResumePin.load(), isNull);
      expect(ReadingResumePin.isManual, isFalse);

      expect(await ReadingResumePin.save(42), isTrue);
      expect(ReadingResumePin.load(), 42);
      expect(ReadingResumePin.isManual, isTrue);

      expect(await ReadingResumePin.save(null), isTrue);
      expect(ReadingResumePin.load(), isNull);

      // 非法值不写坏
      await ReadingResumePin.save(0);
      expect(ReadingResumePin.load(), isNull);
    });

    test('脏数据（字符串/非法）当自动，不抛', () async {
      await Hive.box(AppConstants.hiveBoxSettings)
          .put(kReadingResumePinKey, '不是数字');
      expect(ReadingResumePin.load(), isNull);
      await Hive.box(AppConstants.hiveBoxSettings)
          .put(kReadingResumePinKey, '77');
      expect(ReadingResumePin.load(), 77);
    });
  });

  group('卡片上那句说明', () {
    test('手动 / 自动 / 几天没动 各说各的，不编', () {
      expect(
        describeResumeChoice(manual: true, staleDays: 7),
        contains('手动'),
      );
      expect(
        describeResumeChoice(
          manual: false,
          staleDays: 7,
          lastProgressAt: day0.subtract(const Duration(days: 9)),
          now: day0,
        ),
        contains('9 天'),
      );
      expect(
        describeResumeChoice(
          manual: false,
          staleDays: 7,
          lastProgressAt: day0,
          now: day0,
        ),
        contains('今天'),
      );
      expect(
        describeResumeChoice(
          manual: false,
          staleDays: 7,
          lastProgressAt: day0.subtract(const Duration(days: 2)),
          now: day0,
        ),
        contains('2 天前'),
      );
    });
  });
}
