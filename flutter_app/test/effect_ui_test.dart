import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:led_structure_studio/effect/screen.dart';
import 'package:led_structure_studio/theme.dart';

class FakeFileSelector extends FileSelectorPlatform {
  String? path;
  bool canceled = false;
  String? suggestedName;
  List<String>? extensions;

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    suggestedName = options.suggestedName;
    extensions = acceptedTypeGroups?.expand((g) => g.extensions ?? const <String>[]).toList();
    if (canceled) return null;
    return FileSaveLocation(path!);
  }

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeFileSelector fake;
  late Directory dir;

  setUp(() {
    fake = FakeFileSelector();
    FileSelectorPlatform.instance = fake;
    dir = Directory.systemTemp.createTempSync('led_effect_ui_');
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1700, 1300));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // active: false 避免 ticker 持续 setState 导致 pumpAndSettle 不收敛
    await tester.pumpWidget(MaterialApp(
      theme: appTheme(),
      home: const Scaffold(body: EffectScreen(active: false)),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('默认状态显示一个屏体与屏体列表', (tester) async {
    await pumpApp(tester);
    expect(find.text('1 / 8'), findsOneWidget);
    expect(find.text('屏体 1'), findsWidgets);
    expect(find.text('＋ 添加屏体'), findsOneWidget);
    expect(find.text('↓ 导出 PNG'), findsOneWidget);
    expect(find.text('↓ 导出视频'), findsOneWidget);
  });

  testWidgets('添加屏体更新计数并选中', (tester) async {
    await pumpApp(tester);
    expect(find.text('1 / 8'), findsOneWidget);
    await tester.tap(find.text('＋ 添加屏体'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 8'), findsOneWidget);
    expect(find.text('屏体 2'), findsWidgets);
  });

  testWidgets('复制与删除屏体', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('复制'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 8'), findsOneWidget);
    expect(find.textContaining('副本'), findsWidgets);

    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 8'), findsOneWidget);
  });

  testWidgets('撤销与重做', (tester) async {
    await pumpApp(tester);
    expect(find.text('1 / 8'), findsOneWidget);
    await tester.tap(find.text('＋ 添加屏体'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 8'), findsOneWidget);

    await tester.tap(find.text('↶ 撤销'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 8'), findsOneWidget);

    await tester.tap(find.text('↷ 重做'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 8'), findsOneWidget);
  });

  testWidgets('切换屏内内容类型', (tester) async {
    await pumpApp(tester);
    // 默认文字内容，点击彩条切换
    await tester.tap(find.text('彩条'));
    await tester.pumpAndSettle();
    // 彩条模式下不显示文字配置，但应显示上传素材按钮（图片/视频才有）
    expect(find.text('图片'), findsWidgets);
    expect(find.text('视频'), findsWidgets);
    expect(find.text('文字'), findsWidgets);
    expect(find.text('彩条'), findsWidgets);
  });

  testWidgets('导出 PNG 请求 .png 保存对话框', (tester) async {
    await pumpApp(tester);
    fake.path = '${dir.path}/effect.png';
    await tester.ensureVisible(find.text('↓ 导出 PNG'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('↓ 导出 PNG'));
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (fake.suggestedName != null) break;
      }
    });
    await tester.pump();
    expect(fake.suggestedName, endsWith('.png'));
    expect(fake.extensions, contains('png'));
  });
}
