import 'package:flutter/material.dart';

/// 设计令牌 —— 工业实用（Industrial）方向
///
/// 面向 LED 钢结构工程师的桌面工具，采用深色仪表盘基调：
/// - 主导色：工程蓝（精炼，不刺眼）
/// - 强调色：琥珀橙，只用于关键动作（生成/导出），形成锐利对比
/// - 状态色：绿=正常/已生成，红=错误，与主导色严格区分
/// - 数据数字统一等宽（tabular-nums），保证对齐与可读性

// ---- 表面层级（由深到浅）----
const Color kBg = Color(0xFF0E1420); // 应用底色（最暗）
const Color kPanel = Color(0xFF151D2E); // 卡片/面板
const Color kInset = Color(0xFF101828); // 输入框凹槽
const Color kCanvas = Color(0xFF090E17); // 预览画布底

// ---- 边框（统一发丝线，消除历史硬编码漂移）----
const Color kBorder = Color(0xFF263044); // 标准发丝边框
const Color kBorderStrong = Color(0xFF35445F); // 强调边框（卡片外缘）

// ---- 文字层级 ----
const Color kText = Color(0xFFE8EEF7); // 主文字
const Color kTextSub = Color(0xFFB7C3D6); // 次级文字
const Color kMuted = Color(0xFF8A98B0); // 弱化/辅助文字
const Color kFaint = Color(0xFF5E6A80); // 最弱（单位、提示）

// ---- 语义色 ----
const Color kBlue = Color(0xFF3D8BFD); // 主导工程蓝（主色）
const Color kBlueDeep = Color(0xFF1E5FB8); // 蓝的深色变体（按钮底）
const Color kAccent = Color(0xFFF5A623); // 琥珀强调（生成/导出关键动作）
const Color kAccentDeep = Color(0xFFC77E0B); // 琥珀深色（hover/边框）
const Color kGreen = Color(0xFF3CCB7F); // 正常/已生成
const Color kRed = Color(0xFFF0675A); // 错误/危险

// 效果图工具专用表面（语义别名，保留兼容）
const Color kEffectPanel = Color(0xFF182133); // 效果工具侧栏面板
const Color kEffectCenter = kCanvas; // 效果工具中央预览底

/// 应用主题。字体族使用内置的 Noto Sans SC（思源黑体子集），
/// 覆盖中文与拉丁字形，避免系统默认字体带来的"未打磨"观感。
ThemeData appTheme() {
  const family = 'NotoSansSC';

  // 等宽数字特性：数据密集场景（统计值、坐标、尺寸）保证纵向对齐
  const tabular = FontFeature.tabularFigures();

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: kBg,
    colorScheme: const ColorScheme.dark(
      primary: kBlue,
      secondary: kAccent,
      surface: kPanel,
      onSurface: kText,
      error: kRed,
    ),
    fontFamily: family,
    textTheme: const TextTheme(
      bodyMedium: TextStyle(fontSize: 13, color: kText, height: 1.5),
      bodySmall: TextStyle(fontSize: 11, color: kMuted, height: 1.5),
      titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kText),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: kInset,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: const BorderSide(color: kBorder)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: const BorderSide(color: kBorder)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(7), borderSide: const BorderSide(color: kBlue, width: 1.4)),
      labelStyle: const TextStyle(fontSize: 11, color: kMuted),
      hintStyle: const TextStyle(fontSize: 11, color: kFaint),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: kBlueDeep,
        foregroundColor: const Color(0xFFC9E2FF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        textStyle: const TextStyle(fontSize: 12, fontFeatures: [tabular]),
      ),
    ),
    // 等宽数字应用到数字型文字
    sliderTheme: const SliderThemeData(
      activeTrackColor: kBlue,
      thumbColor: kBlue,
      inactiveTrackColor: kBorder,
    ),
    dividerTheme: const DividerThemeData(color: kBorder, thickness: 1),
  );
}
