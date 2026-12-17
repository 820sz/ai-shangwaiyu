import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_content_review.dart';

String _reps(int n) => List<String>.generate(n, (int i) => 'Paragraph $i').join('\n\n');

void main() {
  group('MaterialContentReview 结构质检', () {
    test('NASA 目录串（图1：一个标题一段，无正文）→ 拦截', () {
      const String raw = 'Asteroids, Comets & Meteors\n\n'
          'The Kuiper Belt\n\nThe Oort Cloud\n\nSkywatching\n\nThe Universe\n\n'
          'Exoplanets\n\nThe Search for Life in the Universe\n\nStars\n\n'
          'Galaxies\n\nBlack Holes';
      final MaterialContentFinding f = MaterialContentReview.evaluate(raw);
      expect(f.isArticle, isFalse);
      expect(f.kind, 'listing');
      expect(f.reason, contains('栏目'));
      expect(f.metrics!.proseParagraphs, 0);
    });

    test('NASA+ Highlights 列表页（图2：Multimedia/5 min read/article/7 days ago）→ 拦截', () {
      const String raw = 'Multimedia\n\nNASA+\n\nHighlights\n\n5 min read\n\n'
          "NASA's Chandra Confirms Record-Breaking Black Hole Pair\n\narticle\n\n"
          '7 days ago\n\n9 min read\n\n'
          "NASA's IMAP Reveals New Structures at Solar System's Edge\n\narticle\n\n"
          '3 days ago\n\n7 min read';
      final MaterialContentFinding f = MaterialContentReview.evaluate(raw);
      expect(f.isArticle, isFalse);
      expect(f.metrics!.navHits, greaterThanOrEqualTo(3));
      expect(f.reason, contains('栏目'));
    });

    test('同样的栏目内容用单换行（无空行）也会被拦', () {
      const String raw = 'Multimedia\nNASA+\nHighlights\n5 min read\n'
          "NASA's Chandra Confirms Record-Breaking Black Hole Pair\n"
          'article\n7 days ago\n9 min read\n'
          "NASA's IMAP Reveals New Structures at Solar System's Edge\n"
          'article\n3 days ago\n7 min read';
      final MaterialContentFinding f = MaterialContentReview.evaluate(raw);
      expect(f.isArticle, isFalse);
    });

    test('只有标题、没有句子的短目录（连续短段）→ 拦截', () {
      final String raw = List<String>.generate(
        8,
        (int i) => 'Topic Number $i',
      ).join('\n\n');
      final MaterialContentFinding f = MaterialContentReview.evaluate(raw);
      expect(f.isArticle, isFalse);
      expect(f.metrics!.headingRun, greaterThanOrEqualTo(6));
    });

    test('同一句重复多次的导航/模板页 → 拦截', () {
      final String raw = '${List<String>.filled(4, 'article').join('\n\n')}\n\n'
          'A short label\n\nAnother label\n\nMore label';
      final MaterialContentFinding f = MaterialContentReview.evaluate(raw);
      expect(f.isArticle, isFalse);
    });

    test('正常英文新闻/评论文章 → 放行且不标可疑', () {
      const String raw = 'That is why a quiet hour can feel more productive. '
          'When the inbox goes silent, the mind finally has enough room to '
          'connect two ideas that were sitting on opposite sides of the day.\n\n'
          'Researchers who study attention call this the default mode network. '
          'It is not a switch you can flip on demand, but a set of habits that '
          'make deep thought more likely: a walk without headphones, a notebook '
          'on the table, a meeting that ends ten minutes early.\n\n'
          'The point is not to fill every gap with another task. The point is to '
          'let the gap do its work. Most people need far less discipline than '
          'they think, and far more unclaimed time.\n\n'
          'None of this requires a new app. It requires a decision about what '
          'deserves the next hour of your attention, and then protecting it.';
      final MaterialContentFinding f =
          MaterialContentReview.evaluate(raw, title: 'The Quiet Hour');
      expect(f.isArticle, isTrue);
      expect(f.suspicious, isFalse);
      expect(f.metrics!.proseParagraphs, 4);
    });

    test('带小标题的科普长文（标题 + 正文交替）不误杀', () {
      const String raw = 'Why sleep matters\n\n'
          'Sleep is not a passive state. During the night the brain sorts through '
          'the events of the day, strengthens some memories and lets others fade. '
          'People who regularly get less than six hours tend to notice the effect '
          'first in attention and mood.\n\n'
          'What the evidence says\n\n'
          'Large studies have linked short sleep to a wide range of health '
          'outcomes, though the size of the effect varies by person and habits. '
          'The strongest advice is also the most boring: keep regular hours and '
          'make the room dark and quiet.\n\n'
          'A modest plan\n\n'
          'Set a reminder for the end of your day rather than the start of your '
          'sleep. Dim the lights an hour before bed and leave your phone in '
          'another room. Over several weeks, most people find a small change in '
          'bedtime is easier to keep than a dramatic new routine.';
      final MaterialContentFinding f = MaterialContentReview.evaluate(raw);
      expect(f.isArticle, isTrue, reason: '标题+正文交替的正常文章不能被拦');
    });

    test('Gutenberg 小说段落（长叙述）放行', () {
      const String raw = 'It is a truth universally acknowledged, that a single man '
          'in possession of a good fortune, must be in want of a wife.\n\n'
          'However little known the feelings or views of such a man may be on '
          'his first entering a neighbourhood, this truth is so well fixed in the '
          'minds of the surrounding families, that he is considered as the '
          'rightful property of some one or other of their daughters.\n\n'
          '"My dear Mr. Bennet," said his lady to him one day, "have you heard '
          'that Netherfield Park is let at last?"\n\n'
          'Mr. Bennet replied that he had not.';
      expect(MaterialContentReview.evaluate(raw).isArticle, isTrue);
    });

    test('空正文 → 拦截；超短但有句子的粘贴材料不误杀', () {
      expect(MaterialContentReview.evaluate('   ').isArticle, isFalse);
      expect(MaterialContentReview.evaluate('').kind, 'empty');
      expect(
        MaterialContentReview.evaluate('This is a short note I pasted.').isArticle,
        isTrue,
      );
    });

    test('正常文章里偶尔出现 Share / 1 min read 行不会误杀', () {
      const String raw = 'The city council approved a new plan on Tuesday that '
          'would turn twelve blocks of empty offices into apartments and small '
          'shops. Supporters said it would bring people back downtown after '
          'years of decline.\n\nShare\n\nCritics argued that the plan does not '
          'reserve enough units for families who already live nearby. The mayor '
          'said the first phase would begin next spring and added that details '
          'would be published online before builders could apply for permits.\n\n'
          'The vote was seven to two. Construction is expected to take three '
          'years, with the first residents moving in after the first phase is '
          'complete.';
      expect(MaterialContentReview.evaluate(raw).isArticle, isTrue);
    });

    test('evaluateChunks 会把多个 chunk 拼起来判断，不会只看第一块', () {
      final List<Map<String, Object?>> chunks = <Map<String, Object?>>[
        <String, Object?>{'text': 'Multimedia\n\nNASA+\n\nHighlights\n\n5 min read'},
        <String, Object?>{'text': 'article\n\n7 days ago\n\n9 min read\n\narticle'},
        <String, Object?>{'text': 'article\n\n3 days ago\n\n7 min read\n\narticle'},
      ];
      expect(
        MaterialContentReview.evaluateChunks(chunks).isArticle,
        isFalse,
      );
    });

    test('可疑但非明显拦截的内容标 suspicious，供 AI 复核', () {
      final String raw = 'Short heading one\n\nShort heading two\n\n'
          'Short heading three\n\nShort heading four\n\n'
          'A real paragraph follows here with enough words to be noticed, and it '
          'ends with a full stop so the reader sees prose in the page.\n\n'
          'Another paragraph also contains several words and a complete sentence.';
      final MaterialContentFinding f = MaterialContentReview.evaluate(raw);
      expect(f.isArticle, isTrue);
      expect(f.suspicious, isTrue);
    });
  });

  group('AI 复核（注入 fake completeJson）', () {
    test('AI 判 false → 拦截，标 byAi', () async {
      final MaterialContentFinding? f = await MaterialContentReview.askAi(
        title: 'T',
        text: _reps(10),
        complete: ({required String system, required String user}) async =>
            '```json\n{"is_article": false, "kind": "listing", "reason": "栏目页"}\n```',
      );
      expect(f, isNotNull);
      expect(f!.isArticle, isFalse);
      expect(f.byAi, isTrue);
      expect(f.kind, 'ai');
    });

    test('AI 判 true → 放行，标 byAi', () async {
      final MaterialContentFinding? f = await MaterialContentReview.askAi(
        title: 'T',
        text: _reps(10),
        complete: ({required String system, required String user}) async =>
            '{"is_article": true, "kind": "article", "reason": "正文"}',
      );
      expect(f!.isArticle, isTrue);
      expect(f.byAi, isTrue);
    });

    test('AI 返回坏 JSON / 为空 / 抛错 / 超时 → 返回 null（保留结构结论，不抛）', () async {
      expect(
        await MaterialContentReview.askAi(
          title: 'T',
          text: _reps(10),
          complete: ({required String system, required String user}) async => 'not json',
        ),
        isNull,
      );
      expect(
        await MaterialContentReview.askAi(
          title: 'T',
          text: _reps(10),
          complete: ({required String system, required String user}) async => null,
        ),
        isNull,
      );
      expect(
        await MaterialContentReview.askAi(
          title: 'T',
          text: _reps(10),
          complete: ({required String system, required String user}) async {
            throw Exception('offline');
          },
        ),
        isNull,
      );
      expect(
        await MaterialContentReview.askAi(
          title: 'T',
          text: _reps(10),
          timeout: const Duration(milliseconds: 10),
          complete: ({required String system, required String user}) async {
            await Future<void>.delayed(const Duration(seconds: 1));
            return '{"is_article": false}';
          },
        ),
        isNull,
      );
    });

    test('parseAiIsArticle 支持 bool/字符串/数字；空与坏值 null', () {
      expect(MaterialContentReview.parseAiIsArticle('{"is_article": false}'), isFalse);
      expect(MaterialContentReview.parseAiIsArticle('{"is_article": "yes"}'), isTrue);
      expect(MaterialContentReview.parseAiIsArticle('{"is_article": 1}'), isTrue);
      expect(MaterialContentReview.parseAiIsArticle('{"is_article": "0"}'), isFalse);
      expect(MaterialContentReview.parseAiIsArticle('nonsense'), isNull);
      expect(MaterialContentReview.parseAiIsArticle(null), isNull);
    });

    test('AI 摘录不超过上限，头尾都带、长文本不爆 token', () {
      final String long = '${'A' * 4000}${'B' * 9000}${'C' * 2000}';
      final String ex = MaterialContentReview.excerptForAi(long);
      expect(ex.length, lessThanOrEqualTo(MaterialContentReview.aiExcerptChars + 20));
      expect(ex.contains('A'), isTrue);
      expect(ex.contains('C'), isTrue);
      expect(ex.contains('中间省略'), isTrue);
    });
  });
}
