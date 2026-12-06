import 'package:flutter/foundation.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/controls.dart';
import 'appearance.dart';

class AppearanceDialog extends StatelessWidget {
  const AppearanceDialog({
    super.key,
    required this.appearance,
    required this.onChanged,
  });

  final ValueListenable<AppearanceSettings> appearance;
  final ValueChanged<AppearanceSettings> onChanged;

  static const _accents = <(String, Color?)>[
    ('默认', null),
    ('靛蓝', Color(0xFF4063C7)),
    ('紫色', Color(0xFF8652BE)),
    ('青色', Color(0xFF178789)),
    ('绿色', Color(0xFF39824D)),
    ('橙色', Color(0xFFE16D34)),
    ('玫红', Color(0xFFC84164)),
  ];

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: appearance,
    builder: (context, value, _) => AppDialog(
      title: const Text('外观'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          const SectionHeading('颜色模式'),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 336 ? 3 : 2;
              const gap = 10.0;
              final width =
                  (constraints.maxWidth - (columns - 1) * gap) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final (mode, label) in const [
                    (ThemeMode.system, '跟随系统'),
                    (ThemeMode.light, '浅色'),
                    (ThemeMode.dark, '深色'),
                  ])
                    SizedBox(
                      width: width,
                      child: _ModeCard(
                        label: label,
                        mode: mode,
                        accent: value.accent,
                        selected: mode == value.mode,
                        onPressed: () =>
                            onChanged((mode: mode, accent: value.accent)),
                      ),
                    ),
                ],
              );
            },
          ),
          const FDivider(),
          _accentPicker(context, value),
        ],
      ),
    ),
  );

  Widget _accentPicker(BuildContext context, AppearanceSettings value) {
    final custom = !_accents.any((entry) => entry.$2 == value.accent);
    return LayoutBuilder(
      builder: (context, constraints) {
        final inline = constraints.maxWidth >= 438;
        final palette = Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: inline ? WrapAlignment.end : WrapAlignment.start,
          children: [
            for (final (label, accent) in _accents)
              _AccentSwatch(
                label: label,
                color: accent ?? appLightTheme.colors.primary,
                selected: accent == value.accent,
                onPressed: () => onChanged((mode: value.mode, accent: accent)),
              ),
            _AccentSwatch(
              label: '自定强调色',
              color: custom ? value.accent : null,
              selected: custom,
              onPressed: () => _pickAccent(context),
            ),
          ],
        );
        const title = SectionHeading('强调色');
        return inline
            ? Row(
                spacing: 16,
                children: [
                  title,
                  Expanded(child: palette),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [title, palette],
              );
      },
    );
  }

  Future<void> _pickAccent(BuildContext context) async {
    final color = await showAppDialog<Color>(
      context: context,
      builder: (dialog) => AppDialog(
        title: const Text('自定强调色'),
        content: SizedBox(
          width: 450,
          child: ColorPicker(
            initial: appearance.value.accent ?? context.theme.colors.primary,
            enableOpacity: false,
            onPicked: (color) => Navigator.pop(dialog, color),
          ),
        ),
      ),
    );
    if (context.mounted && color != null) {
      onChanged((mode: appearance.value.mode, accent: color));
    }
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.label,
    required this.mode,
    required this.accent,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final ThemeMode mode;
  final Color? accent;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    return Semantics(
      selected: selected,
      child: FButton.raw(
        onPress: onPressed,
        semanticsLabel: label,
        variant: selected ? .secondary : .outline,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: AspectRatio(
                  aspectRatio: 2.15,
                  child: CustomPaint(painter: _WorkbenchPreview(mode, accent)),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: context.theme.typography.body.sm.copyWith(
                        color: colors.foreground,
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(TablerIcons.check, size: 14, color: colors.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkbenchPreview extends CustomPainter {
  const _WorkbenchPreview(this.mode, this.accent);

  final ThemeMode mode;
  final Color? accent;

  @override
  void paint(Canvas canvas, Size size) {
    void scene({required bool dark, Rect? clip}) {
      canvas.save();
      if (clip != null) canvas.clipRect(clip);
      canvas.scale(size.width / 128, size.height / 60);
      final colors = dark ? appDarkTheme.colors : appLightTheme.colors;
      final brand = accent ?? colors.primary;
      final paint = Paint();
      void panel(Rect rect, Color color, [double radius = 2]) =>
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(radius)),
            paint..color = color,
          );
      panel(const Rect.fromLTWH(0, 0, 128, 60), colors.muted, 0);
      panel(const Rect.fromLTWH(0, 0, 128, 9), colors.card, 0);
      for (var i = 0; i < 3; i++) {
        panel(Rect.fromLTWH(5 + i * 5, 3, 2.5, 2.5), colors.mutedForeground);
      }
      panel(const Rect.fromLTWH(5, 13, 15, 12), brand);
      panel(const Rect.fromLTWH(8, 29, 9, 3), colors.border);
      panel(const Rect.fromLTWH(8, 36, 9, 3), colors.border);
      panel(const Rect.fromLTWH(25, 13, 98, 42), colors.card, 3);
      paint
        ..color = colors.border
        ..strokeWidth = .7;
      for (var col = 0; col < 8; col++) {
        final x = 42 + col * 9.0;
        canvas.drawLine(Offset(x, 21), Offset(x, 47), paint);
      }
      for (var row = 0; row < 4; row++) {
        final y = 21 + row * (26 / 3);
        canvas.drawLine(Offset(42, y), Offset(105, y), paint);
      }
      paint.color = brand;
      canvas.drawLine(const Offset(38, 49), const Offset(109, 49), paint);
      canvas.restore();
    }

    if (mode == ThemeMode.system) {
      final split = size.width * .54;
      scene(dark: false, clip: Rect.fromLTWH(0, 0, split, size.height));
      scene(dark: true, clip: Rect.fromLTRB(split, 0, size.width, size.height));
    } else {
      scene(dark: mode == ThemeMode.dark);
    }
  }

  @override
  bool shouldRepaint(_WorkbenchPreview oldDelegate) =>
      mode != oldDelegate.mode || accent != oldDelegate.accent;
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.label,
    required this.color,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final Color? color;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: Tooltip(
      message: label,
      child: FButton.raw(
        semanticsLabel: label,
        onPress: onPressed,
        variant: .ghost,
        child: SizedBox.square(
          dimension: 38,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                border: Border.all(
                  color: selected || color == null
                      ? context.theme.colors.foreground
                      : Colors.transparent,
                ),
              ),
              child: color == null || selected
                  ? Icon(
                      color == null
                          ? TablerIcons.color_picker
                          : TablerIcons.check,
                      size: 16,
                      color: color == null
                          ? context.theme.colors.foreground
                          : color!.computeLuminance() > .18
                          ? Colors.black
                          : Colors.white,
                    )
                  : null,
            ),
          ),
        ),
      ),
    ),
  );
}
