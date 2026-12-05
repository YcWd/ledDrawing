import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

const workbenchTransitionDuration = Duration(milliseconds: 220);
const workbenchTransitionCurve = Curves.easeInOutCubic;

Duration workbenchMotionDuration(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) == true
    ? Duration.zero
    : workbenchTransitionDuration;

class WorkbenchColors extends ThemeExtension<WorkbenchColors> {
  const WorkbenchColors({required this.shell, required this.viewport});

  final Color shell;
  final Color viewport;

  static const light = WorkbenchColors(
    shell: Color(0xFFF1F2F6),
    viewport: Color(0xFFF5F6F9),
  );

  static const dark = WorkbenchColors(
    shell: Color(0xFF282A34),
    viewport: Color(0xFF232632),
  );

  static const flat = WorkbenchColors(
    shell: Colors.white,
    viewport: Colors.white,
  );

  static WorkbenchColors of(BuildContext context) =>
      Theme.of(context).extension<WorkbenchColors>() ??
      (context.theme.colors.brightness == Brightness.dark ? dark : light);

  static Color solidControlFill(BuildContext context) =>
      context.theme.colors.brightness == Brightness.dark
      ? const Color(0xFF414858)
      : const Color(0xFF303544);

  @override
  WorkbenchColors copyWith({Color? shell, Color? viewport}) => WorkbenchColors(
    shell: shell ?? this.shell,
    viewport: viewport ?? this.viewport,
  );

  @override
  WorkbenchColors lerp(covariant WorkbenchColors? other, double t) =>
      other == null
      ? this
      : WorkbenchColors(
          shell: Color.lerp(shell, other.shell, t)!,
          viewport: Color.lerp(viewport, other.viewport, t)!,
        );
}

const _tablerIcons = FIcons(
  arrowLeft: FIcon(TablerIcons.arrow_left),
  calendar: FIcon(TablerIcons.calendar),
  check: FIcon(TablerIcons.check),
  chevronDown: FIcon(TablerIcons.chevron_down),
  chevronLeft: FIcon(TablerIcons.chevron_left),
  chevronRight: FIcon(TablerIcons.chevron_right),
  chevronUp: FIcon(TablerIcons.chevron_up),
  chevronsUpDown: FIcon(TablerIcons.selector),
  circleAlert: FIcon(TablerIcons.alert_circle),
  clock4: FIcon(TablerIcons.clock_hour_4),
  ellipsis: FIcon(TablerIcons.dots),
  error: FIcon(TablerIcons.alert_circle),
  eye: FIcon(TablerIcons.eye),
  eyeClosed: FIcon(TablerIcons.eye_off),
  gripHorizontal: FIcon(TablerIcons.grip_horizontal),
  gripVertical: FIcon(TablerIcons.grip_vertical),
  loader: FIcon(TablerIcons.loader),
  loaderCircle: FIcon(TablerIcons.loader_2),
  loaderPinwheel: FIcon(TablerIcons.loader_3),
  search: FIcon(TablerIcons.search),
  userRound: FIcon(TablerIcons.user_circle),
  x: FIcon(TablerIcons.x),
);

FThemeData _withDialogDefaults(FThemeData theme) {
  final colors = theme.colors;
  final dark = colors.brightness == Brightness.dark;
  return theme.copyWith(
    dialogStyle: .delta(
      decoration: .shapeDelta(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.border),
        ),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .3 : .09),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      titleTextStyle: const .delta(fontSize: 20, height: 1.25),
      insetPadding: const .value(
        EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      ),
    ),
    dialogRouteStyle: .delta(
      barrierFilter: () =>
          (context, progress) => ColorFilter.mode(
            Colors.black.withValues(
              alpha:
                  progress *
                  (context.theme.colors.brightness == Brightness.dark
                      ? .46
                      : .14),
            ),
            BlendMode.srcOver,
          ),
    ),
  );
}

final appLightTheme = _withDialogDefaults(
  FThemeData(
    touch: false,
    icons: _tablerIcons,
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
  ),
);

final flatWorkbenchTheme = appLightTheme.copyWith(
  cardStyle: .delta(
    decoration: .shapeDelta(
      shape: RoundedSuperellipseBorder(
        borderRadius: appLightTheme.style.borderRadius.lg,
      ),
    ),
  ),
);

final appDarkTheme = _withDialogDefaults(
  FThemeData(
    touch: false,
    icons: _tablerIcons,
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
  ),
);

FThemeData themeWithAccent(FThemeData base, Color? accent) {
  if (accent == null) return base;
  final colors = base.colors;
  final dark = colors.brightness == Brightness.dark;
  final target = dark ? Colors.white : Colors.black;
  double contrast(Color a, Color b) {
    final ratio = (a.computeLuminance() + .05) / (b.computeLuminance() + .05);
    return ratio < 1 ? 1 / ratio : ratio;
  }

  var primary = accent;
  for (var step = 1; step <= 20 && contrast(primary, colors.card) < 4.5; step++) {
    primary = Color.lerp(accent, target, step / 20)!;
  }
  return _withDialogDefaults(
    FThemeData(
      touch: false,
      icons: base.icons,
      typography: base.typography,
      style: base.style,
      cardStyle: base.cardStyle,
      colors: colors.copyWith(
        primary: primary,
        primaryForeground: contrast(primary, Colors.white) >= 4.5
            ? Colors.white
            : Colors.black,
        secondary: Color.alphaBlend(
          primary.withValues(alpha: .15),
          colors.card,
        ),
      ),
    ),
  );
}
