/// 回译对照（v2.37 · B4-4）· 服务层与入口的行为测试。
///
/// 用户原话：「用户可上传原英文或者译文，然后再上传自己的写的答案，ai 在原来的
/// 作文改错的基础上增加一个原文对比环节——原文为什么好，原文和我写的表达有什么区别？」
///
/// 守的是"缺东西不许假装能提交"和"两份都在才给差异化分析"：
/// 1. 只有一份文本 → 明确提示缺哪份，不调用模型；
/// 2. 两份都在 → 出「原文为什么这么写」「你差在哪」两块，且引用原文；
/// 3. 全屏无分数（回译是现代学习动作，不是考试）。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:readflow/services/output_backtranslate.dart';

void main() {
  group('缺文本就不许提交（不假装能用）', () {
    test('两份都空 → 提示先填', () {
      expect(backTranslateMissingHint('', ''), isNotNull);
    });

    test('只填了原文 → 提示还缺"我的译文"', () {
      final String? hint =
          backTranslateMissingHint('The train was crowded.', '');
      expect(hint, isNotNull);
      expect(hint!, contains('译'));
    });

    test('只填了我的译文 → 提示还缺原文', () {
      final String? hint = backTranslateMissingHint('', '地铁好挤。');
      expect(hint, isNotNull);
      expect(hint!, contains('原文'));
    });

    test('两份都在 → 不报缺', () {
      expect(
        backTranslateMissingHint('The train was crowded.', '地铁很挤。'),
        isNull,
      );
    });

    test('只有空白/换行也算缺', () {
      expect(backTranslateMissingHint('   \n ', '译文'), isNotNull);
    });
  });

  group('解析：原文为什么好 + 我差在哪（含引用）', () {
    const String modelJson = '''
{
  "intents": [
    {"source": "The train was packed", "intent": "用 packed 一个词交代拥挤程度", "why": "比 crowded 更有画面感，也更口语"},
    {"source": "I stood the whole way", "intent": "用一个动作代替形容词", "why": "让读者自己感到累，而不是直接说 tired"}
  ],
  "differences": [
    {"source": "The train was packed", "mine": "地铁很挤", "type": "用词", "why": "原文的 packed 有画面，译文只是陈述事实"}
  ]
}
''';

    test('两块都能解析出来，且都引用原文', () {
      final BackTranslateResult? r =
          parseBackTranslateResult(modelJson);
      expect(r, isNotNull);
      expect(r!.intents, isNotEmpty);
      expect(r.pairs, isNotEmpty);
      expect(r.intents.first.source, contains('packed'));
      expect(r.pairs.first.mine, contains('挤'));
      // 原文为什么好：必须给出"意图/为什么"
      expect(r.intents.first.why.trim(), isNotEmpty);
    });

    test('模型乱答（不是 JSON）→ 降级成原文文本，不崩不白屏', () {
      final BackTranslateResult? r =
          parseBackTranslateResult('这两句都不错，继续努力。');
      expect(r == null || r.isDegraded, isTrue,
          reason: '要么明确 null，要么降级展示，不能抛异常');
    });

    test('空响应 / 空对象：不崩；没结构就当降级文本处理', () {
      // 空串：不抛异常即可（界面按"没拿到对比"提示）
      expect(() => parseBackTranslateResult(''), returnsNormally);
      // 非 JSON 内容：降级成原文展示，绝不假装有分析
      final BackTranslateResult blank = parseBackTranslateResult('{}');
      expect(blank.isDegraded || !blank.hasComparison, isTrue);
    });
  });
}
