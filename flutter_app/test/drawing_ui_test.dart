import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:led_structure_studio/drawing/screen.dart';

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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeFileSelector fake;
  late Directory dir;

  setUp(() {
    fake = FakeFileSelector();
    FileSelectorPlatform.instance = fake;
    dir = Directory.systemTemp.createTempSync('led_drawing_ui_');
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
  });

  Future<void> settleIo(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() async {
      // 轮询等待导出写入完成（toImage/toByteData 为真实异步）
      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (fake.path != null && File(fake.path!).existsSync()) return;
      }
    });
    await tester.pump();
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: DrawingScreen())));
    await tester.pumpAndSettle();
  }

  testWidgets('默认状态与生成/待生成状态切换', (tester) async {
    await pumpApp(tester);
    expect(find.text('● 已生成'), findsOneWidget);
    expect(find.textContaining('7040'), findsWidgets);

    await tester.enterText(find.byType(TextField).first, '8');
    await tester.pumpAndSettle();
    expect(find.text('● 参数已修改，待生成'), findsOneWidget);

    await tester.tap(find.text('ϟ  生成图纸'));
    await tester.pumpAndSettle();
    expect(find.text('● 已生成'), findsOneWidget);
  });

  testWidgets('图纸类型切换与缩放', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('钢结构图'));
    await tester.pumpAndSettle();
    expect(find.textContaining('钢结构图 · 白色背景'), findsOneWidget);

    await tester.tap(find.text('＋'));
    await tester.pumpAndSettle();
    expect(find.text('125%'), findsOneWidget);
    await tester.tap(find.text('−'));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
  });

  testWidgets('恢复默认参数', (tester) async {
    await pumpApp(tester);
    await tester.enterText(find.byType(TextField).first, '12');
    await tester.pumpAndSettle();
    await tester.tap(find.text('↺ 恢复默认参数'));
    await tester.pumpAndSettle();
    expect(find.text('● 已生成'), findsOneWidget);
    expect(find.text('22'), findsWidgets);
  });

  testWidgets('导出 SVG 写入所选路径', (tester) async {
    await pumpApp(tester);
    fake.path = '${dir.path}/drawing.svg';
    await tester.tap(find.text('↓ 导出 SVG'));
    await settleIo(tester);
    final file = File(fake.path!);
    expect(file.existsSync(), isTrue);
    expect(file.readAsStringSync(), contains('<svg'));
    expect(file.readAsStringSync(), contains('整屏尺寸 7040×3840mm'));
  });

  testWidgets('导出 PNG 请求 .png 保存对话框', (tester) async {
    await pumpApp(tester);
    fake.path = '${dir.path}/drawing.png';
    await tester.runAsync(() async {
      await tester.tap(find.text('↓ 导出 PNG'));
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (fake.suggestedName != null) break;
      }
    });
    await tester.pump();
    // 验证导出链路：请求了 .png 后缀与 png 类型组（字节有效性由 port_test 的 toPng 覆盖）
    expect(fake.suggestedName, endsWith('.png'));
    expect(fake.extensions, contains('png'));
  });

  testWidgets('导出 PDF 生成单页矢量文件', (tester) async {
    await pumpApp(tester);
    fake.path = '${dir.path}/drawing.pdf';
    await tester.tap(find.text('↓ 导出 PDF'));
    await settleIo(tester);
    final file = File(fake.path!);
    expect(file.existsSync(), isTrue);
    expect(String.fromCharCodes(file.readAsBytesSync().take(4)), '%PDF');
  });

  testWidgets('取消保存不写文件', (tester) async {
    await pumpApp(tester);
    fake.canceled = true;
    final path = '${dir.path}/canceled.svg';
    fake.path = path;
    await tester.tap(find.text('↓ 导出 SVG'));
    await settleIo(tester);
    expect(File(path).existsSync(), isFalse);
  });

  testWidgets('电源连接图统计与导出', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('电源连接图'));
    await tester.pumpAndSettle();
    expect(find.text('电源数量'), findsOneWidget);
    expect(find.text('● 已生成'), findsOneWidget);
    fake.path = '${dir.path}/power.svg';
    await tester.tap(find.text('↓ 导出 SVG'));
    await settleIo(tester);
    expect(File(fake.path!).readAsStringSync(), contains('LED 电源连接图'));
  });
}
