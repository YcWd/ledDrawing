import 'dart:async';
import 'package:flutter/material.dart';
import 'drawing/screen.dart';
import 'effect/screen.dart';
import 'services/window_controls.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  WindowControls.instance.initialize();
  runApp(const LedApp());
}

class LedApp extends StatefulWidget {
  const LedApp({super.key});

  @override
  State<LedApp> createState() => _LedAppState();
}

class _LedAppState extends State<LedApp> {
  int _tool = 0;
  bool _maximized = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      final value = WindowControls.instance.isMaximized;
      if (value != _maximized && mounted) setState(() => _maximized = value);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _switch(int index) => setState(() => _tool = index);

  Widget _windowButton(IconData icon, String tooltip, VoidCallback onPressed) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: 46,
          height: 32,
          child: Icon(icon, size: 15, color: kMuted),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final effect = _tool == 1;
    final compact = MediaQuery.of(context).size.width < 1150;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 100,
              padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 36),
              color: kBg,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onDoubleTap: () => WindowControls.instance.toggleMaximize(),
                onPanStart: (_) => WindowControls.instance.startDrag(),
                child: Row(
                  children: [
                    Image.asset('assets/images/app-icon.png', width: 48, height: 48),
                    const SizedBox(width: 14),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        RichText(
                          text: TextSpan(
                            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: Color(0xFF62B3FF), letterSpacing: 0.6),
                            children: [
                              const TextSpan(text: 'LED '),
                              TextSpan(text: effect ? '效果图视频工具' : '钢结构绘图工具', style: const TextStyle(color: kText)),
                            ],
                          ),
                        ),
                        if (!compact)
                          Text(effect ? '场景合成 · 多屏编辑 · 本地导出' : '参数化绘图 · 本地图片导出',
                              style: const TextStyle(fontSize: 11, color: kMuted, letterSpacing: 1.5)),
                      ],
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(color: const Color(0xFF111B2E), border: Border.all(color: kBorder), borderRadius: BorderRadius.circular(10)),
                      child: Row(
                        children: [
                          for (final entry in [0, 1])
                            TextButton(
                              onPressed: () => _switch(entry),
                              style: TextButton.styleFrom(
                                backgroundColor: _tool == entry ? const Color(0xFF2C507A) : Colors.transparent,
                                foregroundColor: _tool == entry ? const Color(0xFFD3EAFF) : kMuted,
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                                textStyle: const TextStyle(fontSize: 13),
                              ),
                              child: Text(entry == 0 ? '绘图工具' : '效果图视频工具'),
                            ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (!compact)
                      const Row(
                        children: [
                          Icon(Icons.circle, size: 6, color: kGreen),
                          SizedBox(width: 9),
                          Text('离线工作台 ', style: TextStyle(fontSize: 12, color: kMuted)),
                          Text('v1.3', style: TextStyle(fontSize: 12, color: Color(0xFF7386A4))),
                        ],
                      ),
                    SizedBox(width: compact ? 4 : 24),
                    Row(
                      children: [
                        _windowButton(Icons.remove, '最小化', WindowControls.instance.minimize),
                        _windowButton(_maximized ? Icons.filter_none : Icons.crop_square, _maximized ? '向下还原' : '最大化',
                            WindowControls.instance.toggleMaximize),
                        _windowButton(Icons.close, '关闭', WindowControls.instance.close),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _tool,
                children: [
                  const DrawingScreen(),
                  EffectScreen(active: _tool == 1),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
