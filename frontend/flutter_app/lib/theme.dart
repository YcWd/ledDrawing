import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

class WorkbenchColors {
  const WorkbenchColors({
    required this.shell,
    required this.rail,
    required this.sidebar,
  });

  final Color shell;
  final Color rail;
  final Color sidebar;

  static const light = WorkbenchColors(
    shell: Color(0xFFEEEFF3),
    rail: Color(0xFFE9EBF1),
    sidebar: Color(0xFFF1F2F6),
  );

  static const dark = WorkbenchColors(
    shell: Color(0xFF202127),
    rail: Color(0xFF252630),
    sidebar: Color(0xFF282A34),
  );

  static WorkbenchColors of(BuildContext context) =>
      context.theme.colors.brightness == Brightness.dark ? dark : light;
}

final appLightTheme = FThemeData(
  touch: false,
  colors: FColors.neutralLight.copyWith(
    background: const Color(0xFFFFFFFF),
    card: const Color(0xFFFFFFFF),
    foreground: const Color(0xFF202431),
    muted: const Color(0xFFF5F6F9),
    mutedForeground: const Color(0xFF606676),
    border: const Color(0xFFDFE1E8),
    primary: const Color(0xFF4B53A1),
    primaryForeground: const Color(0xFFFFFFFF),
    secondary: const Color(0xFFE3E5F5),
    secondaryForeground: const Color(0xFF202431),
  ),
);

final appDarkTheme = FThemeData(
  touch: false,
  colors: FColors.neutralDark.copyWith(
    background: const Color(0xFF1B1D25),
    card: const Color(0xFF1B1D25),
    foreground: const Color(0xFFECEEF7),
    muted: const Color(0xFF232632),
    mutedForeground: const Color(0xFFADB3C6),
    border: const Color(0xFF363947),
    primary: const Color(0xFFA9AFFF),
    primaryForeground: const Color(0xFF212339),
    secondary: const Color(0xFF3B3C56),
    secondaryForeground: const Color(0xFFECEEF7),
  ),
);
