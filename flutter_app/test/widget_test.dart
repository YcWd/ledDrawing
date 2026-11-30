import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:led_structure_studio/main.dart';

void main() {
  testWidgets('应用可启动并显示两个工作台入口', (tester) async {
    await tester.pumpWidget(const LedApp());
    expect(find.text('绘图工具'), findsOneWidget);
    expect(find.text('效果图视频工具'), findsWidgets);

    // 卸载 LedApp，触发其 dispose，清理 initState 中启动的定时器
    // （窗口状态轮询 + 启动后延迟检查更新），避免测试结束时报 pending timer。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
