import 'package:flutter_test/flutter_test.dart';
import 'package:led_structure_studio/main.dart';

void main() {
  testWidgets('应用可启动并显示两个工作台入口', (tester) async {
    await tester.pumpWidget(const LedApp());
    expect(find.text('绘图工具'), findsOneWidget);
    expect(find.text('效果图视频工具'), findsWidgets);
  });
}
