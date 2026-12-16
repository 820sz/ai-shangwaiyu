/// v2.40 录音稿纯解析测试：入口识别 / HTML+Markdown 抽句去噪 / 句切分 /
/// 朗读权重时间对齐 / 质量校验（全部不联网、不碰 Hive）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/listening/listening_transcript.dart';

import 'listening_transcript_fixtures.dart';

void main() {
  group('页面/文稿入口识别（纯函数）', () {
    test('真实 NPR 单集页：body class has-transcript + 非纯数字 storyId 的文稿链接', () {
      final String html = episodeHtml(withTranscript: true);
      expect(pageDeclaresTranscript(html), isTrue,
          reason: 'has-transcript 是 body 的 class，不是属性');
      // 页脚永远有 /transcripts/ 索引链接；必须选 audio-tool 的本集文稿页
      expect(html, contains('href="/transcripts/"'));
      expect(
        transcriptUrlFromPage(html, pageUrl: kTranscriptEpisodeUrl),
        kTranscriptStoryUrl,
        reason: 'NPR storyId 是 nx-s1-6075931（字母数字+连字符），不能只认数字',
      );
    });

    test('旧重播集 no-transcript：不声明有文稿、没有文稿链接（页脚索引不算）', () {
      for (final String html in <String>[
        episodeHtml(withTranscript: false),
        nov27EpisodeHtml(),
      ]) {
        expect(pageDeclaresTranscript(html), isFalse,
            reason: 'no-transcript class 不能误判成 has-transcript');
        expect(transcriptUrlFromPage(html, pageUrl: kNov27EpisodeUrl), isNull,
            reason: '/transcripts/ 索引页不是这一集的文稿');
      }
    });

    test('相对路径 /transcripts/<id> 也能绝对化；没有就是 null', () {
      expect(
        transcriptUrlFromPage(
          '<a href="/transcripts/42">Transcript</a>',
          pageUrl: 'https://www.npr.org/2026/12/14/story',
        ),
        'https://www.npr.org/transcripts/42',
      );
      expect(
        transcriptUrlFromPage(
          '<a href="/transcripts/1211483966">Transcript</a>',
          pageUrl: kNov27EpisodeUrl,
        ),
        'https://www.npr.org/transcripts/1211483966',
      );
    });

    test('页面自带 transcript 区块（div.transcript.storytext）可识别', () {
      expect(pageHasTranscriptBlock(transcriptHtml()), isTrue);
      expect(pageHasTranscriptBlock('<p>没有文稿的普通文章</p>'), isFalse);
      expect(pageHasTranscriptBlock(episodeHtml(withTranscript: true)), isFalse,
          reason: '单集页的 audio-tool-transcript 不是文稿正文区块');
    });

    test('Markdown 文稿入口：Transcript 标题 + 链接；正文页链接可识别', () {
      expect(markdownHasTranscriptHeading(transcriptMarkdown()), isTrue);
      expect(markdownHasTranscriptHeading('# Just notes\n\nHello.'), isFalse);
      expect(
        transcriptUrlFromPage(
          '# Show\n\n[Read the transcript](https://www.npr.org/transcripts/77)',
          pageUrl: kTranscriptEpisodeUrl,
          markdown: true,
        ),
        'https://www.npr.org/transcripts/77',
      );
    });

    test('搜索兜底：query 带标题 + transcript；只挑 npr.org/transcripts/<id>', () {
      expect(
        transcriptSearchQuery('How to avoid counterfeit and unsafe products online'),
        '"How to avoid counterfeit and unsafe products online" NPR transcript',
      );
      expect(
        pickTranscriptUrlFromSearch(<String>[
          'https://www.npr.org/2026/10/22/nx-s1-1211483/how-to-avoid',
          'https://www.npr.org/transcripts/',
          'https://example.com/transcripts/1211483966',
          'https://www.npr.org/transcripts/1211483966?utm=x',
          'https://www.npr.org/transcripts/nx-s1-other',
        ]),
        'https://www.npr.org/transcripts/1211483966',
        reason: '跳过单集页/索引页/非 npr 站点；规范化去掉 query',
      );
      expect(
        pickTranscriptUrlFromSearch(<String>[
          'https://www.npr.org/transcripts/',
          'https://example.com/transcripts/1',
          'not a url',
        ]),
        isNull,
      );
      expect(pickTranscriptUrlFromSearch(const <String>[]), isNull);
    });
  });

  group('HTML / Markdown 抽句：说话人 + 去噪 + 校验', () {
    test('NPR 文稿页 HTML：抽句、说话人、去 Sponsor/订阅/页脚/导航', () {
      final List<TranscriptSentence> ss = parseTranscriptHtml(transcriptHtml());
      expect(isValidTranscriptSentences(ss), isTrue);
      expect(ss.first.speaker, 'MARIELLE SEGARRA, HOST');
      expect(ss.first.text, startsWith('Today we are talking about sleep'));
      expect(
        ss.any((TranscriptSentence s) =>
            s.speaker == 'STEVEN LOCKLEY, SLEEP SCIENTIST'),
        isTrue,
      );
      // 单字说话人（SEGARRA: / LOCKLEY:）与独占一行的说话人都要认
      expect(
        ss.any((TranscriptSentence s) => s.speaker == 'SEGARRA'),
        isTrue,
      );
      expect(
        ss.any((TranscriptSentence s) => s.speaker == 'LOCKLEY'),
        isTrue,
      );
      final String all = ss.map((TranscriptSentence s) => s.text).join(' ');
      expect(all, isNot(contains('Sponsor Message')));
      expect(all, isNot(contains('Subscribe')));
      expect(all, isNot(contains('All rights reserved')));
      expect(all, isNot(contains('Read more')));
      expect(all, isNot(contains('SOUNDBITE')), reason: '音效提示不跟读');
      expect(all, isNot(contains('MARIELLE SEGARRA')));
      expect(all, isNot(contains('SEGARRA:')));
      expect(ss.first.startFrac, 0);
      expect(ss.last.endFrac, 1);
    });

    test('官方 fetch 的 Markdown：优先 Transcript 标题后、去标题/链接/Sponsor', () {
      final List<TranscriptSentence> ss =
          parseTranscriptMarkdown(transcriptMarkdown());
      expect(isValidTranscriptSentences(ss), isTrue);
      expect(ss.first.speaker, 'MARIELLE SEGARRA, HOST');
      expect(ss.first.text, startsWith('Today we are talking about sleep'));
      expect(
        ss.any((TranscriptSentence s) => s.speaker == 'SEGARRA'),
        isTrue,
      );
      final String all = ss.map((TranscriptSentence s) => s.text).join(' ');
      expect(all, isNot(contains('Skip to main content')));
      expect(all, isNot(contains('Sponsor Message')));
      expect(all, isNot(contains('Support for NPR')));
      expect(all, contains('A short nap can be useful'));
      // 标题与元信息不进句子
      expect(all, isNot(contains('# How to sleep better')));
      expect(all, isNot(contains('Transcript')));
    });

    test('短/导航页文本校验不达标（不拿摘要/导航冒充文稿）', () {
      final List<TranscriptSentence> short = parseTranscriptHtml(
        '<div class="transcript storytext"><p>Hello there.</p>'
        '<p>Goodbye.</p></div>',
      );
      expect(isValidTranscriptSentences(short), isFalse);
      final List<TranscriptSentence> nav = parseTranscriptHtml(
        '<div class="transcript storytext">'
        '${List<String>.filled(14, '<p>Home News Culture Music Podcasts Listen Watch.</p>').join()}</div>',
      );
      expect(isValidTranscriptSentences(nav), isFalse);
    });

    test('页面没有 transcript 区块：allowWholePage=false 时不硬抽', () {
      expect(
        parseTranscriptHtml(
          '<main><p>Just an article paragraph with words.</p></main>',
          allowWholePage: false,
        ),
        isEmpty,
      );
    });
  });

  group('朗读权重时间对齐（官方无时间戳）', () {
    test('权重 = 词数 + 0.6 × 标点；比例单调、覆盖全句；120s 里 0/中/末 active 正确', () {
      expect(transcriptSentenceWeight('One two three.'), closeTo(3.6, 1e-9));
      final List<TranscriptLine> lines = <TranscriptLine>[
        const TranscriptLine(text: 'One two three.'),
        const TranscriptLine(text: 'Four five six seven eight nine ten.'),
        const TranscriptLine(text: 'Eleven twelve.'),
      ];
      final List<TranscriptSentence> ss = buildTranscriptTimeline(lines);
      expect(ss, hasLength(3));
      expect(ss.first.startFrac, 0);
      expect(ss.last.endFrac, 1);
      expect(ss[1].startFrac, closeTo(ss[0].endFrac, 1e-9));
      expect(ss[2].startFrac, closeTo(ss[1].endFrac, 1e-9));
      expect(ss[1].endFrac - ss[1].startFrac,
          greaterThan(ss[0].endFrac - ss[0].startFrac));

      const Duration total = Duration(seconds: 120);
      expect(activeTranscriptIndex(ss, Duration.zero, total), 0);
      expect(activeTranscriptIndex(ss, const Duration(seconds: 60), total), 1);
      expect(activeTranscriptIndex(ss, const Duration(seconds: 120), total), 2);
      expect(activeTranscriptIndex(ss, const Duration(seconds: 200), total), 2);
      // 单调、每一句都能被覆盖到
      final Set<int> seen = <int>{};
      int last = -1;
      for (int sec = 0; sec <= 120; sec++) {
        final int idx = activeTranscriptIndex(ss, Duration(seconds: sec), total);
        expect(idx, greaterThanOrEqualTo(last),
            reason: '位置越往后 active index 不能倒退');
        last = idx;
        seen.add(idx);
      }
      expect(seen, <int>{0, 1, 2});
      // 点句跳转：起点 = startFrac × 总时长
      expect(
        transcriptSentenceStart(ss[1], total).inMilliseconds,
        (ss[1].startFrac * 120000).round(),
      );
      // 时长未知（0）时先落在第 0 句，不崩
      expect(activeTranscriptIndex(ss, const Duration(seconds: 5), Duration.zero), 0);
      expect(
        activeTranscriptIndex(
          const <TranscriptSentence>[],
          Duration.zero,
          total,
        ),
        -1,
      );
    });

    test('真实文稿句子的时间表：与 UI 的 duration 解耦（存比例，不存秒）', () {
      final List<TranscriptSentence> ss = parseTranscriptHtml(transcriptHtml());
      const Duration total = Duration(minutes: 17, seconds: 49);
      final int mid = activeTranscriptIndex(
        ss,
        Duration(milliseconds: total.inMilliseconds ~/ 2),
        total,
      );
      expect(mid, inInclusiveRange(0, ss.length - 1));
      final int late = activeTranscriptIndex(
        ss,
        Duration(milliseconds: (total.inMilliseconds * 0.9).round()),
        total,
      );
      expect(late, greaterThanOrEqualTo(mid));
    });
  });

  group('句切分 / 长句 / 校验（纯函数）', () {
    test('缩写与点名不误拆：Mr. / Dr. / U.S. / e.g. 仍是一句', () {
      final List<String> s = splitTranscriptSentences(
        'Mr. Smith works in the U.S. Senate, e.g. on health policy. '
        'Dr. Jones said hello! "Is it working?" she asked. '
        'Wait... What happened next?',
      );
      expect(s, hasLength(4));
      expect(s[0], contains('Mr. Smith works in the U.S. Senate'));
      expect(s[0], contains('e.g. on health policy.'));
      expect(s[1], contains('Dr. Jones said hello!'));
      expect(s[2], '"Is it working?" she asked.');
      expect(s[3], 'Wait... What happened next?');
    });

    test('过长句子按分号/逗号再切，每段 ≤ 220 字符，不丢字', () {
      final String long =
          List<String>.filled(40, 'This is a fairly long clause').join(', ');
      final List<String> parts = splitLongTranscriptSentence(long);
      expect(parts.length, greaterThan(1));
      for (final String p in parts) {
        expect(p.length, lessThanOrEqualTo(kTranscriptMaxSentenceChars));
      }
      expect(parts.join(' ').replaceAll(RegExp(r'\s+'), ' '), long);
    });

    test('校验：短文本/无标点不达标；13 句 × 10 词达标、9 句不达标', () {
      final List<TranscriptSentence> short = <TranscriptSentence>[
        for (int i = 0; i < 3; i++)
          TranscriptSentence(
            text: 'Hello there.',
            startFrac: i / 3,
            endFrac: (i + 1) / 3,
          ),
      ];
      expect(isValidTranscriptSentences(short), isFalse);

      List<TranscriptSentence> words(int n) => buildTranscriptTimeline(
            <TranscriptLine>[
              for (int i = 0; i < n; i++)
                TranscriptLine(
                  text:
                      'This is a complete sentence about sleep and health number $i.',
                ),
            ],
          );
      expect(isValidTranscriptSentences(words(13)), isTrue);
      expect(isValidTranscriptSentences(words(9)), isFalse);
    });
  });
}
