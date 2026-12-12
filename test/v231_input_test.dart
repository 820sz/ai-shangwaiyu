import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/providers/article_provider.dart';
import 'package:readflow/providers/vocab_provider.dart';
import 'package:readflow/screens/input/input_home.dart';
import 'package:readflow/services/database.dart';

/// v2.31 · 输入页「两处拍照入口整合（S 方案）」+ 输入首页 de-slop 批1 的验收测试。
///
/// 守三件事：
/// 1. **拍照只剩一处**：首页不再有「拍照/相册」四砖与「链接导入」四砖；
///    唯一入口是「拍照识别」卡里的「拍照 / 相册」，点它 → 图片来源弹层；
/// 2. **配置只剩一处**：识图模型/思考行已从首页移除（API 设置里本来就有），
///    首页不再出现 `Icons.model_training`；
/// 3. **文案与通道口径**：
///    - 「最多 10 张」与代码 `_maxImages = 10` 一致（旧文案写死 9）；
///    - 「材料导入 → 导入」不再提供 image 通道（消灭第三处拍照入口）；
///    - 输入首页浅色/深色**真实渲染**各出一张图（`docs/ui-preview/real/v231-input-*`）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await _loadFont();
    await _loadIcons();
    // 整份文件共用一个临时库：旧写法每个测试 setUp/tearDown 都开/关库，
    // 而 v2.32 的输入首页会异步加载材料/文章/词汇，加载回来时库已经被关掉，
    // 抛 "database has already been closed" 把渲染测试打成失败（不是真回归）。
    tmp = await Directory.systemTemp.createTemp('rf_v231_input');
    await databaseFactory.setDatabasesPath(tmp.path);
    await DatabaseService.resetForTest();
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    await DatabaseService.resetForTest();
    await Hive.close();
    try {
      await databaseFactory.deleteDatabase(p.join(tmp.path, AppConstants.dbName));
    } catch (_) {}
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('输入首页真实渲染 · 浅色', (tester) async {
    _phone(tester);
    final key = await _pumpHome(tester, dark: false);
    // 滚到"两张动作砖 + 拍照识别卡"的位置：这一屏能看出两处拍照已合并成一处
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v231-input-light.png');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2500)),
    );
    await tester.pump();
  });

  testWidgets('输入首页真实渲染 · 深色', (tester) async {
    _phone(tester);
    final key = await _pumpHome(tester, dark: true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v231-input-dark.png');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2500)),
    );
    await tester.pump();
  });

  test('口径守门：导入通道不再含 image；输入首页文案/张数与代码一致', () {
    final imported = File(
      'lib/screens/input/widgets/imported_materials_section.dart',
    ).readAsStringSync();
    expect(
      imported.contains('ImportChannel.image'),
      isFalse,
      reason: '「材料导入→导入」不能再提供 image 通道（否则又成第三处拍照入口）',
    );
    expect(imported.contains('channels: const <ImportChannel>['), isTrue);

    final flow = File('lib/screens/input/material_import_flow.dart')
        .readAsStringSync();
    expect(flow.contains('List<ImportChannel>? channels,'), isTrue);

    final home = File('lib/screens/input/input_home.dart').readAsStringSync();
    // v2.32：首页重写为 RfPage 骨架（Hero + 两个区块 + 最多 5 个一级入口）。
    expect(home.contains('RfPage('), isTrue, reason: '输入首页必须是统一页头骨架');
    expect(home.contains("title: '上传材料'"), isTrue);
    expect(
      home.contains('最多 \$_maxImages 张,一次识别完'),
      isTrue,
      reason: '张数文案必须引用 _maxImages（代码是 10，旧文案写死 9）',
    );
    expect(home.contains('_buildModelThinkingRow'), isFalse);
    // 旧的两处拍照入口（`_pickImageSource` 四砖）已合并进「上传材料」一个入口
    expect(
      '_pickImageSource'.allMatches(home).length,
      0,
      reason: '拍照不能再有第二处入口',
    );
    // 旧四砖文案与链接砖不得再出现在首页
    expect(home.contains("title: '拍照/相册'"), isFalse);
    expect(home.contains("title: '链接导入'"), isFalse);
  });
}

// ═══════════════════════════════════════════════════════════════════════
// 渲染管线（与 test/material_channel_render_test.dart 同一套）
// ═══════════════════════════════════════════════════════════════════════

const String _fontFamily = 'PreviewCJK';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<GlobalKey> _pumpHome(WidgetTester tester, {required bool dark}) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider<VocabProvider>(
            create: (_) => VocabProvider(),
          ),
          ChangeNotifierProvider<ArticleProvider>(
            create: (_) => ArticleProvider(),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _theme(dark: dark),
          // 关掉入场 stagger 的 Future.delayed，避免测试结束残留 pending timer。
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const InputHomeScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
  // 首帧后 initState 的异步读（词库/书架/难度建议）放真实时钟里跑完
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 1200)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return key;
}

ThemeData _theme({required bool dark}) {
  final base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _fontFamily),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _fontFamily),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: _fontFamily, fontSize: 13),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: base.outlinedButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: _fontFamily, fontSize: 13),
        ),
      ),
    ),
  );
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey key,
  String fileName,
) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final data = bytes!.buffer.asUint8List();
    Directory('build/ui_real').createSync(recursive: true);
    File('build/ui_real/$fileName').writeAsBytesSync(data);
    Directory('docs/ui-preview/real').createSync(recursive: true);
    File('docs/ui-preview/real/$fileName').writeAsBytesSync(data);
    image.dispose();
  });
}

Future<void> _loadFont() async {
  for (final path in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    final bytes =
        Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()));
    await (FontLoader('Roboto')..addFont(bytes)).load();
    await (FontLoader(_fontFamily)..addFont(bytes)).load();
    return;
  }
}

Future<void> _loadIcons() async {
  for (final path in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(
            Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync())),
          ))
        .load();
    return;
  }
}
