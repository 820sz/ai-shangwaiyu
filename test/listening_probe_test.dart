/// v2.35 B1：音频探针的两层单测。
///
/// 1. `ListeningProbe.classify`（纯函数）把 status/content-type 翻译成人话，
///    覆盖 403 防盗链 / 404 下架 / 200 返回网页 / 连不上 / 超时 / 正常；
/// 2. `ListeningProbe.probe` 的可注入网络层（不联网）也能走通同样的分类；
/// 3. `ListeningBadDomains` 坏域名账本：记住 / 撤销 / 上限 20 / 脏数据不崩。
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/listening/listening_probe.dart';

DioException _dioError(DioExceptionType type) => DioException(
      requestOptions: RequestOptions(path: 'https://cdn.example.com/a.mp3'),
      type: type,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('classify — 状态码/内容类型 → 人话', () {
    test('206 + audio/mpeg + 字节 > 0 = 正常', () {
      final ListeningProbeResult r = ListeningProbe.classify(
        statusCode: 206,
        contentType: 'audio/mpeg',
        bytes: 1024,
      );
      expect(r.ok, isTrue);
      expect(r.reason, isNotEmpty);
    });

    test('200 + audio/mp4 / application/octet-stream 也算正常', () {
      expect(
        ListeningProbe.classify(
          statusCode: 200,
          contentType: 'audio/mp4',
          bytes: 512,
        ).ok,
        isTrue,
      );
      expect(
        ListeningProbe.classify(
          statusCode: 200,
          contentType: 'application/octet-stream',
          bytes: 512,
        ).ok,
        isTrue,
      );
    });

    test('200 但返回 text/html = 返回的是网页不是音频', () {
      final ListeningProbeResult r = ListeningProbe.classify(
        statusCode: 200,
        contentType: 'text/html; charset=utf-8',
        bytes: 900,
      );
      expect(r.failure, ListeningProbeFailure.notAudio);
      expect(r.reason, contains('网页'));
    });

    test('200 + application/json / text/xml 也判成 notAudio', () {
      expect(
        ListeningProbe.classify(
          statusCode: 200,
          contentType: 'application/json',
          bytes: 100,
        ).failure,
        ListeningProbeFailure.notAudio,
      );
      expect(
        ListeningProbe.classify(
          statusCode: 200,
          contentType: 'text/xml',
          bytes: 100,
        ).failure,
        ListeningProbeFailure.notAudio,
      );
    });

    test('200 但一个字节都没读到 = notAudio（地址能连上但没数据）', () {
      final ListeningProbeResult r = ListeningProbe.classify(
        statusCode: 200,
        contentType: 'audio/mpeg',
        bytes: 0,
      );
      expect(r.failure, ListeningProbeFailure.notAudio);
      expect(r.reason, contains('没读到音频数据'));
    });

    test('403 = 防盗链，提示先用浏览器打开', () {
      final ListeningProbeResult r = ListeningProbe.classify(
        statusCode: 403,
        contentType: 'text/html',
      );
      expect(r.failure, ListeningProbeFailure.forbidden);
      expect(r.reason, contains('防盗链'));
      expect(r.reason, contains('浏览器'));
    });

    test('401 = 需要登录', () {
      expect(
        ListeningProbe.classify(statusCode: 401).failure,
        ListeningProbeFailure.forbidden,
      );
    });

    test('404 / 410 = 已下架', () {
      for (final int code in <int>[404, 410]) {
        final ListeningProbeResult r = ListeningProbe.classify(statusCode: code);
        expect(r.failure, ListeningProbeFailure.notFound);
        expect(r.reason, contains('下架'));
        expect(r.shouldRememberHost, isFalse, reason: '单集下架不是域名问题');
      }
    });

    test('429 / 5xx / 其它 4xx = httpError（可重试的人话）', () {
      for (final int code in <int>[429, 500, 502, 400]) {
        final ListeningProbeResult r = ListeningProbe.classify(statusCode: code);
        expect(r.failure, ListeningProbeFailure.httpError, reason: 'code=$code');
        expect(r.reason, isNotEmpty);
      }
    });

    test('status 为 null = unreachable', () {
      expect(
        ListeningProbe.classify().failure,
        ListeningProbeFailure.unreachable,
      );
    });

    test('网络层失败优先于状态码：超时/连不上各自人话', () {
      final ListeningProbeResult timeout = ListeningProbe.classify(
        statusCode: 403,
        networkFailure: ListeningProbeFailure.timeout,
      );
      expect(timeout.failure, ListeningProbeFailure.timeout);
      expect(timeout.reason, contains('超时'));

      final ListeningProbeResult offline = ListeningProbe.classify(
        networkFailure: ListeningProbeFailure.unreachable,
      );
      expect(offline.failure, ListeningProbeFailure.unreachable);
      expect(offline.reason, contains('连不上'));
    });

    test('失败域名记账口径：404 不记，403/超时/不是音频都记', () {
      expect(
        ListeningProbe.classify(statusCode: 404).shouldRememberHost,
        isFalse,
      );
      expect(
        ListeningProbe.classify(statusCode: 403).shouldRememberHost,
        isTrue,
      );
      expect(
        ListeningProbe.classify(networkFailure: ListeningProbeFailure.timeout)
            .shouldRememberHost,
        isTrue,
      );
      expect(
        ListeningProbe.classify(statusCode: 200, contentType: 'text/html')
            .shouldRememberHost,
        isTrue,
      );
      expect(
        ListeningProbe.classify(
          statusCode: 206,
          contentType: 'audio/mpeg',
          bytes: 1024,
        ).shouldRememberHost,
        isFalse,
      );
    });
  });

  group('probe — 可注入网络层（不联网）', () {
    tearDown(() => ListeningProbe.debugFetchOverride = null);

    test('正常：注入 206 + audio/mpeg', () async {
      ListeningProbe.debugFetchOverride = (String url, Map<String, String> h) async =>
          const ProbeHttpResponse(
            statusCode: 206,
            contentType: 'audio/mpeg',
            bytes: 1024,
          );
      final ListeningProbeResult r =
          await ListeningProbe.probe('https://cdn.example.com/a.mp3');
      expect(r.ok, isTrue);
      expect(r.statusCode, 206);
      expect(r.contentType, 'audio/mpeg');
      expect(r.bytes, 1024);
    });

    test('超时：注入 DioException(connectionTimeout) → timeout', () async {
      ListeningProbe.debugFetchOverride = (String url, Map<String, String> h) async =>
          throw _dioError(DioExceptionType.connectionTimeout);
      final ListeningProbeResult r =
          await ListeningProbe.probe('https://cdn.example.com/a.mp3');
      expect(r.failure, ListeningProbeFailure.timeout);
      expect(r.reason, contains('超时'));
    });

    test('连不上：注入 DioException(connectionError) → unreachable', () async {
      ListeningProbe.debugFetchOverride = (String url, Map<String, String> h) async =>
          throw _dioError(DioExceptionType.connectionError);
      final ListeningProbeResult r =
          await ListeningProbe.probe('https://cdn.example.com/a.mp3');
      expect(r.failure, ListeningProbeFailure.unreachable);
    });

    test('非 Dio 异常也归为连不上，不把异常抛给界面', () async {
      ListeningProbe.debugFetchOverride = (String url, Map<String, String> h) async =>
          throw StateError('boom');
      final ListeningProbeResult r =
          await ListeningProbe.probe('https://cdn.example.com/a.mp3');
      expect(r.failure, ListeningProbeFailure.unreachable);
    });

    test('空地址直接给 notAudio，不发请求', () async {
      var called = false;
      ListeningProbe.debugFetchOverride = (String url, Map<String, String> h) async {
        called = true;
        return const ProbeHttpResponse(statusCode: 200);
      };
      final ListeningProbeResult r = await ListeningProbe.probe('   ');
      expect(r.failure, ListeningProbeFailure.notAudio);
      expect(called, isFalse);
    });
  });

  group('ListeningBadDomains — 失败域名账本', () {
    late Box<dynamic> box;

    setUpAll(() async {
      Hive.init(
        (await Directory.systemTemp.createTemp('rf_probe_test')).path,
      );
      box = await Hive.openBox(AppConstants.hiveBoxSettings);
    });

    tearDownAll(() async {
      await Hive.close();
    });

    setUp(() async {
      await box.delete(ListeningBadDomains.hiveKey);
    });

    test('hostOf：小写、去端口、非法地址为空', () {
      expect(
        ListeningBadDomains.hostOf('https://CDN.Example.com:8443/a.mp3'),
        'cdn.example.com',
      );
      expect(ListeningBadDomains.hostOf('not a url'), '');
      expect(ListeningBadDomains.hostOf(''), '');
      expect(ListeningBadDomains.hostOf(null), '');
    });

    test('remember → contains → forget / clear', () async {
      const String url = 'https://npr.simplecastaudio.com/a.mp3';
      expect(ListeningBadDomains.contains(url), isFalse);
      await ListeningBadDomains.remember(url);
      expect(ListeningBadDomains.contains(url), isTrue);
      expect(ListeningBadDomains.all(), <String>['npr.simplecastaudio.com']);

      await ListeningBadDomains.forget(url);
      expect(ListeningBadDomains.contains(url), isFalse);

      await ListeningBadDomains.remember(url);
      await ListeningBadDomains.clear();
      expect(ListeningBadDomains.all(), isEmpty);
    });

    test('同一个域名只记一次；超过 20 个丢最旧的', () async {
      await ListeningBadDomains.remember('https://a.com/1.mp3');
      await ListeningBadDomains.remember('https://a.com/2.mp3');
      expect(ListeningBadDomains.all(), <String>['a.com']);

      for (int i = 0; i < 25; i++) {
        await ListeningBadDomains.remember('https://h$i.example/audio.mp3');
      }
      final List<String> all = ListeningBadDomains.all();
      expect(all.length, ListeningBadDomains.maxHosts);
      expect(all.contains('h24.example'), isTrue, reason: '最新的保留');
      expect(all.contains('a.com'), isFalse, reason: '最旧的被挤掉');
    });

    test('脏数据不崩：存的不是 List 就当没有', () async {
      await box.put(ListeningBadDomains.hiveKey, <Object?>['垃圾', 42, null]);
      expect(ListeningBadDomains.all(), isEmpty);
      expect(ListeningBadDomains.contains('https://a.com/x.mp3'), isFalse);
    });
  });
}
