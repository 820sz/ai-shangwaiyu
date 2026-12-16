import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_direction_quality.dart';
import 'package:readflow/services/material_direction_text.dart';

/// v2.40「按方向找」正文清理（stripLeadingBoilerplate）：
/// 删开头导航/元信息/重复标题/Published 残留/图片说明；不误删正文首段。
void main() {  group('正文清理（stripLeadingBoilerplate）', () {
    test('截图那类开头残渣（中文/Home/CAE in Media/Detail/栏目名/简介/Published）全删，首段保留', () {
      const raw = '''
中文
Home
CAE in Media
Detail
Nature News & Comment
# Latest science news, discoveries and analysis
Published: 16 December 2026
Updated: 17:03
This is the first real paragraph of the article, long enough to be kept as body text and not mistaken for navigation.

The second paragraph follows here with more evidence and detail about the study.
''';
      final out = stripLeadingBoilerplate(
        raw,
        title: 'Why deep reading still matters',
      );
      expect(out, startsWith('This is the first real paragraph'));
      expect(out, contains('The second paragraph follows here'));
      for (final bad in <String>['中文', 'Home', 'CAE in Media', 'Detail', 'Nature News & Comment', 'Latest science news', 'Published:']) {
        expect(out.contains(bad), isFalse, reason: '残渣「$bad」应被删掉');
      }
    });

    test('重复标题（含 markdown 井号/标点差异）与图片说明/分享行被删', () {
      const raw = '''
The Quiet Hour: Why Deep Reading Still Matters
## The Quiet Hour: Why Deep Reading Still Matters
Photo: Getty Images
Image caption: A reader in a quiet library.
Share this article
Help us keep journalism free. Our reporting takes time and resources, and readers like you make it possible to keep going every single day.
''';
      final out = stripLeadingBoilerplate(
        raw,
        title: 'The Quiet Hour: Why Deep Reading Still Matters',
      );
      expect(out, startsWith('Help us keep journalism free.'));
      expect(out.contains('The Quiet Hour'), isFalse);
      expect(out.contains('Photo:'), isFalse);
      expect(out.contains('Image caption'), isFalse);
      expect(out.contains('Share this article'), isFalse);
    });

    test('带句末标点的短首句不被当导航删掉；≥70 字符首行直接停', () {
      const raw = 'It works.\n\nThis article explains why short sentences should not be eaten by navigation cleanup rules.';
      final out = stripLeadingBoilerplate(raw, title: 'Short');
      expect(out, startsWith('It works.'));
      final longFirst = 'A' * 75;
      expect(
        stripLeadingBoilerplate('$longFirst\nSecond line', title: 'X'),
        startsWith(longFirst),
      );
    });

    test('正文中间的 Published/Photo 元信息行也删；普通正文不动', () {
      const raw = '''The first paragraph is real body text that stays in the article after cleanup.

Published: 16 December 2026
The second paragraph is also real body text and should stay here.

Photo: AP
The third paragraph should stay as well.
''';
      final out = stripLeadingBoilerplate(raw, title: 'T');
      expect(out, contains('The first paragraph is real body text'));
      expect(out, contains('The second paragraph is also real body text'));
      expect(out, contains('The third paragraph should stay as well.'));
      expect(out.contains('Published:'), isFalse);
      expect(out.contains('Photo: AP'), isFalse);
    });

    test('空串/纯空白不抛，返回空串', () {
      expect(stripLeadingBoilerplate('   \n\n  '), '');
    });
  });

  group('小工具', () {
    test('hasCjk / titleDedupeKey', () {
      expect(hasCjk('睡眠与记忆的科学'), isTrue);
      expect(hasCjk('The Science of Sleep'), isFalse);
      expect(titleDedupeKey('The Science of Sleep!'), titleDedupeKey('the science of sleep'));
      expect(titleDedupeKey('睡眠与记忆的科学'), isNot(titleDedupeKey('The Science of Sleep')));
    });
  });
}
