/// v2.33 听力理解题的单测：解析容错 / 判分 / 缓存，全部不联网。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_exercise.dart';

const String _fenced = '''
好的，这是题目：
```json
{"questions":[
 {"stem":"What is the episode mainly about?","options":["Sleep habits","Stock markets","Space travel","Cooking"],"answer":0,"why":"简介讲的是睡前习惯。"},
 {"stem":"Who is the intended listener?","options":["Beginners","Experts","Kids","Teachers"],"answer":1,"why":"简介写的是给有经验的人。"}
]}
```
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_listen_ex');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  setUp(() async {
    await Hive.box(AppConstants.hiveBoxSettings).clear();
  });

  group('解析（容错，绝不抛）', () {
    test('带 ``` 围栏 + 前导废话也能解析出题目', () {
      final List<ListeningQuestion> qs = ListeningExercise.parse(_fenced);
      expect(qs.length, 2);
      expect(qs.first.stem, contains('mainly about'));
      expect(qs.first.options.length, 4);
      expect(qs.first.answerIndex, 0);
      expect(qs.first.why, contains('睡前'));
    });

    test('中文键名 + 字母答案（"B"）也能认', () {
      const String zh =
          '{"题目":[{"题干":"这集讲什么？","选项":["A 睡眠","B 股市"],"答案":"B","解析":"简介是股市"}]}';
      final List<ListeningQuestion> qs = ListeningExercise.parse(zh);
      expect(qs.length, 1);
      expect(qs.single.answerIndex, 1, reason: 'B → 下标 1');
      expect(qs.single.stem, contains('讲什么'));
    });

    test('答案越界 → 落 0，不抛', () {
      const String bad =
          '{"questions":[{"stem":"Q","options":["a","b"],"answer":9}]}';
      expect(ListeningExercise.parse(bad).single.answerIndex, 0);
    });

    test('选项不足 2 个 → 丢掉这一题', () {
      const String bad =
          '{"questions":[{"stem":"Q","options":["only"],"answer":0},'
          '{"stem":"Q2","options":["a","b"],"answer":1}]}';
      final List<ListeningQuestion> qs = ListeningExercise.parse(bad);
      expect(qs.length, 1);
      expect(qs.single.stem, 'Q2');
    });

    test('纯文本 / 空串 → 空列表（界面据此说"出不了题"）', () {
      expect(ListeningExercise.parse('模型今天不想干活'), isEmpty);
      expect(ListeningExercise.parse(''), isEmpty);
      expect(ListeningExercise.parse('{"questions":[]}'), isEmpty);
    });
  });

  group('判分（纯本地）', () {
    final ListeningQuiz quiz = ListeningQuiz(
      episodeId: 'ep-1',
      createdAt: DateTime(2026, 12, 13),
      questions: ListeningExercise.parse(_fenced),
    );

    test('全对', () {
      final ListeningGrade g =
          ListeningExercise.grade(quiz, <int?>[0, 1]);
      expect(g.correct, 2);
      expect(g.total, 2);
      expect(g.wrongIndexes, isEmpty);
      expect(g.passedHalf, isTrue);
    });

    test('错一题 + 未作答按错算（不崩）', () {
      final ListeningGrade g =
          ListeningExercise.grade(quiz, <int?>[1, null]);
      expect(g.correct, 0);
      expect(g.wrongIndexes, <int>[0, 1]);
      expect(g.passedHalf, isFalse);
    });

    test('答案数组比题目短也不越界', () {
      final ListeningGrade g = ListeningExercise.grade(quiz, <int?>[0]);
      expect(g.perQuestion.length, 2);
      expect(g.correct, 1);
    });
  });

  test('简介太短不出题（底线：不编题）', () {
    const ListeningEpisode short = ListeningEpisode(
      id: 'e',
      sourceId: 's',
      title: 't',
      audioUrl: 'https://x/y.mp3',
      summary: '太短了',
    );
    const ListeningEpisode ok = ListeningEpisode(
      id: 'e2',
      sourceId: 's',
      title: 't',
      audioUrl: 'https://x/y.mp3',
      summary: 'This episode is about how to sleep better in five minutes, with a doctor explaining the routine step by step.',
    );
    expect(ListeningExercise.canMakeQuiz(short), isFalse);
    expect(ListeningExercise.canMakeQuiz(ok), isTrue);
  });

  test('缓存：存了能读回，超过 30 套丢最早的', () async {
    ListeningQuiz make(int i) => ListeningQuiz(
          episodeId: 'ep-$i',
          createdAt: DateTime(2026, 12, 13, 0, i),
          questions: ListeningExercise.parse(_fenced),
        );

    await ListeningExercise.saveCache(make(1));
    final ListeningQuiz? back = ListeningExercise.cached('ep-1');
    expect(back, isNotNull);
    expect(back!.questions.length, 2);
    expect(back.questions.first.answerIndex, 0);

    for (int i = 2; i <= 35; i++) {
      await ListeningExercise.saveCache(make(i));
    }
    // 上限 30：最早的几套被丢
    expect(ListeningExercise.cached('ep-1'), isNull);
    expect(ListeningExercise.cached('ep-35'), isNotNull);
  });
}
