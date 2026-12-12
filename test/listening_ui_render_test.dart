/// v2.33 听力频道（输入 tab「听」档）真实渲染自检。
///
/// 想证明的不是"能跑"，而是三件事：
/// 1. 它和「读」档长在同一套骨架里（同一个 RfPage 页头 + 分段 + 玻璃卡）；
/// 2. 6 个源 + 难度档 + 可达性提示 + 「添加 RSS」+ 我的听力 + 版权口径**都在一屏可读**；
/// 3. 浅色/深色都成立，没有溢出（`takeException` 空）。
///
/// 不联网：页面只在用户点开某个源时才请求 feed。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_home_body.dart';
import 'package:readflow/widgets/rf/rf.dart';

const String _ff = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';

Future<void> _font() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(_ff)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> _icons() async {
  for (final String p in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(Future<ByteData>.value(
              ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

ThemeData _theme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _ff),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _ff),
  );
}

/// 与生产里「输入」tab 一样的壳：同一个 RfPage + 读/听 分段。
Widget _shell() => RfPage(
      back: false,
      eyebrow: '12 月 13 日 · 星期六',
      title: '输入',
      subHeader: Row(
        children: <Widget>[
          const RfPillButton(label: '读', icon: Icons.menu_book_rounded),
          const SizedBox(width: RfGap.xs),
          const RfPillButton(
            label: '听',
            icon: Icons.headphones_rounded,
            selected: true,
          ),
        ],
      ),
      body: const ListeningHomeBody(),
    );

Future<void> _shoot(WidgetTester tester, String name) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey<String>(name),
      debugShowCheckedModeBanner: false,
      theme: _theme(name.endsWith('dark')),
      home: RepaintBoundary(key: key, child: _shell()),
    ),
  );
  await tester.pumpAndSettle(const Duration(milliseconds: 16));
  expect(
    Theme.of(key.currentContext!).brightness,
    name.endsWith('dark') ? Brightness.dark : Brightness.light,
    reason: '主题没生效会让浅/深两张图一模一样',
  );
  expect(tester.takeException(), isNull, reason: '布局不能溢出');
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File f = File('$_outDir/v233-listening-$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_listening_ui');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('听力频道：源/难度/可达性/我的听力/版权口径 都在，浅+深各一张', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;

    await _shoot(tester, 'light');
    // 关键内容必须真的在（不是空壳）
    expect(find.textContaining('选一个源'), findsOneWidget);
    expect(find.text('添加 RSS'), findsOneWidget);
    expect(find.textContaining('我的听力'), findsOneWidget);
    expect(find.textContaining('NPR · Life Kit'), findsOneWidget);
    // 实测打不开的源必须如实标注（行内断网图标 + 一段说明）
    expect(find.byIcon(Icons.wifi_off_rounded), findsWidgets,
        reason: 'BBC/VOA/TED 打不开要看得见');
    expect(find.textContaining('当前网络可能打不开'), findsWidgets);
    expect(find.textContaining('不下载、不再分发'), findsOneWidget);

    await _shoot(tester, 'dark');
  });
}
