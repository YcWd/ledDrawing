import 'package:flex_color_picker/flex_color_picker.dart' as flex;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';

import '../theme.dart';

Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) => showFDialog<T>(
  context: context,
  builder: (context, _, _) => builder(context),
  barrierDismissible: barrierDismissible,
  useRootNavigator: true,
  useSafeArea: true,
);

FToasterEntry showAppToast(
  BuildContext context,
  String message, {
  bool error = false,
  Duration duration = const Duration(seconds: 5),
}) => showFToast(
  context: context,
  title: Text(message),
  variant: error ? .destructive : .primary,
  alignment: FToastAlignment.bottomCenter,
  duration: duration,
);

class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.content,
    this.actions = const [],
    this.canClose = true,
    this.useAccentForActions = false,
    this.constraints = const BoxConstraints(minWidth: 280, maxWidth: 560),
  });

  final Widget title;
  final Widget? content;
  final List<Widget> actions;
  final bool canClose;
  final bool useAccentForActions;
  final BoxConstraints constraints;

  @override
  Widget build(BuildContext context) => FDialog.adaptive(
    constraints: constraints,
    animation: ModalRoute.of(context)?.animation,
    horizontalBuilder: (context, style) =>
        _layout(context, style, vertical: false),
    verticalBuilder: (context, style) =>
        _layout(context, style, vertical: true),
  );

  Widget _layout(
    BuildContext context,
    FDialogStyle style, {
    required bool vertical,
  }) => Material(
    type: MaterialType.transparency,
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 20,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: DefaultTextStyle.merge(
                    style: style.titleTextStyle,
                    child: Semantics(header: true, child: title),
                  ),
                ),
              ),
              AppIconButton(
                icon: TablerIcons.x,
                tooltip: '关闭弹窗',
                size: .sm,
                iconSize: 16,
                onPress: canClose ? () => Navigator.maybePop(context) : null,
              ),
            ],
          ),
          if (content case final body?)
            Flexible(
              child: SingleChildScrollView(
                child: DefaultTextStyle.merge(
                  style: style.bodyTextStyle,
                  child: body,
                ),
              ),
            ),
          if (actions.isNotEmpty) _footer(context, vertical: vertical),
        ],
      ),
    ),
  );

  Widget _footer(BuildContext context, {required bool vertical}) {
    final theme = context.theme;
    final colors = theme.colors;
    return FTheme(
      data: FThemeData(
        touch: false,
        icons: theme.icons,
        typography: theme.typography,
        style: theme.style,
        colors: colors.copyWith(
          primary: useAccentForActions
              ? colors.primary
              : WorkbenchColors.solidControlFill(context),
          primaryForeground: useAccentForActions
              ? colors.primaryForeground
              : Colors.white,
          secondary: colors.muted,
          secondaryForeground: colors.foreground,
        ),
      ),
      child: vertical
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: actions,
            )
          : OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 12,
              overflowSpacing: 8,
              children: [
                for (final action in actions)
                  IntrinsicWidth(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 76),
                      child: action,
                    ),
                  ),
              ],
            ),
    );
  }
}

class AppAccordion extends StatefulWidget {
  const AppAccordion({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.expanded,
    this.onChange,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final bool? expanded;
  final ValueChanged<bool>? onChange;

  @override
  State<AppAccordion> createState() => _AppAccordionState();
}

class _AppAccordionState extends State<AppAccordion> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => FAccordion(
    control: FAccordionControl.lifted(
      expanded: (_) => widget.expanded ?? _expanded,
      onChange: (_, next) {
        if (widget.expanded == null) setState(() => _expanded = next);
        widget.onChange?.call(next);
      },
    ),
    children: [
      FAccordionItem(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(widget.title),
            if (widget.subtitle case final subtitle?)
              Text(
                subtitle,
                style: context.theme.typography.body.xs.copyWith(
                  color: context.theme.colors.mutedForeground,
                ),
              ),
          ],
        ),
        child: widget.child,
      ),
    ],
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      label,
      style: context.theme.typography.body.md.copyWith(
        fontWeight: FontWeight.normal,
        fontSize: 14,
      ),
    ),
  );
}

class PanelCard extends StatelessWidget {
  const PanelCard({
    super.key,
    required this.title,
    this.trailing,
    this.padding = const EdgeInsets.all(16),
    required this.children,
  });

  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: FCard(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              children: [
                Expanded(child: SectionHeading(title)),
                if (trailing case final widget?) widget,
              ],
            ),
            ...children,
          ],
        ),
      ),
    ),
  );
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.label, this.child, {super.key, this.hint});

  final String label;
  final Widget child;
  final String? hint;

  @override
  Widget build(BuildContext context) => FLabel(
    layout: .vertical,
    label: Text(label),
    description: hint == null ? null : Text(hint!),
    child: child,
  );
}

Widget? _formLabel(
  String? label, {
  required bool isRequired,
  required String badge,
}) {
  if (label == null) return null;
  if (!isRequired) return Text(label);
  return Semantics(
    isRequired: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        Flexible(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        ExcludeSemantics(
          child: Transform.translate(
            offset: const Offset(0, -2),
            child: FBadge(
              variant: .destructive,
              style: const .delta(
                padding: .value(
                  EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                ),
                labelTextStyle: .delta(fontSize: 9, height: 1.1),
              ),
              child: Text(badge),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Preserves the caller-owned controller and reports changes from editing only.
class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    required this.controller,
    this.label,
    this.hint,
    this.description,
    this.error,
    this.enabled = true,
    this.isRequired = false,
    this.autofocus = false,
    this.obscureText = false,
    this.keyboardType,
    this.textAlign = TextAlign.start,
    this.style = const .context(),
    this.maxLines = 1,
    this.maxLength,
    this.onChanged,
    this.onSubmitted,
    this.onEditingComplete,
  });

  final TextEditingController controller;
  final String? label, hint, description, error;
  final bool enabled, isRequired, autofocus, obscureText;
  final TextInputType? keyboardType;
  final TextAlign textAlign;
  final FTextFieldStyleDelta style;
  final int? maxLines, maxLength;
  final ValueChanged<String>? onChanged, onSubmitted;
  final VoidCallback? onEditingComplete;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  bool _userEdit = false;

  @override
  Widget build(BuildContext context) => FTextField(
    control: FTextFieldControl.managed(
      controller: widget.controller,
      onChange: (next) {
        if (!_userEdit) return;
        _userEdit = false;
        widget.onChanged?.call(next.text);
      },
    ),
    inputFormatters: [
      if (widget.maxLength case final limit?)
        LengthLimitingTextInputFormatter(limit),
      TextInputFormatter.withFunction((before, after) {
        _userEdit = before.text != after.text;
        return after;
      }),
    ],
    label: _formLabel(widget.label, isRequired: widget.isRequired, badge: '必填'),
    description: widget.description == null ? null : Text(widget.description!),
    error: widget.error == null ? null : Text(widget.error!),
    hint: widget.hint,
    enabled: widget.enabled,
    autofocus: widget.autofocus,
    obscureText: widget.obscureText,
    keyboardType: widget.keyboardType,
    textAlign: widget.textAlign,
    style: widget.style,
    maxLines: widget.maxLines,
    maxLength: widget.maxLength,
    onSubmit: widget.onSubmitted,
    onEditingComplete: widget.onEditingComplete,
  );
}

class NumberField extends StatelessWidget {
  const NumberField({
    super.key,
    required this.label,
    required this.controller,
    this.onChanged,
    this.hint,
    this.unit,
    this.min,
    this.max,
    this.integer = false,
    this.enabled = true,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final String? hint;
  final String? unit;
  final double? min, max;
  final bool integer;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: AppTextField(
      controller: controller,
      onChanged: onChanged,
      label: unit == null ? label : '$label  $unit',
      description: hint,
      hint: min != null && max != null ? '$min – $max' : null,
      enabled: enabled,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
    ),
  );
}

class SelectField<T> extends StatelessWidget {
  const SelectField({
    super.key,
    this.label,
    this.isRequired = false,
    required this.value,
    required this.items,
    this.icons = const {},
    required this.onChanged,
    this.disabledReason,
  });

  final String? label;
  final bool isRequired;
  final T? value;
  final Map<T, String> items;
  final Map<T, IconData> icons;
  final ValueChanged<T?>? onChanged;
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null && items.isNotEmpty;
    final select = FSelect<T>.rich(
      label: _formLabel(label, isRequired: isRequired, badge: '必选'),
      enabled: enabled,
      control: FSelectControl.lifted(
        value: items.containsKey(value) ? value : null,
        onChange: (next) => onChanged?.call(next),
      ),
      format: (value) => items[value] ?? '',
      children: [
        for (final entry in items.entries)
          FSelectItem<T>(
            value: entry.key,
            prefix: switch (icons[entry.key]) {
              final icon? => ExcludeSemantics(child: Icon(icon, size: 16)),
              null => null,
            },
            title: Text(entry.value, overflow: TextOverflow.ellipsis),
          ),
      ],
    );
    final reason = disabledReason;
    return !enabled && reason != null
        ? _DisabledSelectHint(message: reason, child: select)
        : select;
  }
}

class _DisabledSelectHint extends StatefulWidget {
  const _DisabledSelectHint({required this.message, required this.child});

  final String message;
  final Widget child;

  @override
  State<_DisabledSelectHint> createState() => _DisabledSelectHintState();
}

class _DisabledSelectHintState extends State<_DisabledSelectHint> {
  final _tooltip = GlobalKey<TooltipState>();

  @override
  Widget build(BuildContext context) => Focus(
    descendantsAreFocusable: false,
    onFocusChange: (focused) {
      if (focused) _tooltip.currentState?.ensureTooltipVisible();
    },
    child: Builder(
      builder: (context) => Tooltip(
        key: _tooltip,
        message: widget.message,
        triggerMode: TooltipTriggerMode.tap,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Focus.of(context).hasPrimaryFocus
                ? Border.all(color: context.theme.colors.primary)
                : null,
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

/// Groups related desktop actions and wraps only when the window is narrow.
class InlineControls extends StatelessWidget {
  const InlineControls({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: children,
  );
}

class ChoiceButton extends StatelessWidget {
  const ChoiceButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onPress,
    this.unselectedVariant = .outline,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPress;
  final FButtonVariant unselectedVariant;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: FButton(
      mainAxisSize: MainAxisSize.min,
      variant: selected ? .secondary : unselectedVariant,
      onPress: onPress,
      child: Flexible(
        child: Text(
          label,
          style: selected && onPress != null
              ? TextStyle(color: context.theme.colors.primary)
              : null,
        ),
      ),
    ),
  );
}

class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPress,
    this.selected,
    this.size = .md,
    this.iconSize,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPress;
  final bool? selected;
  final FButtonSizeVariant size;
  final double? iconSize;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: Tooltip(
      message: tooltip,
      child: FButton.icon(
        size: size,
        variant: selected == true ? .secondary : .ghost,
        onPress: onPress,
        semanticsLabel: tooltip,
        child: AnimatedSwitcher(
          duration: workbenchMotionDuration(context),
          switchInCurve: workbenchTransitionCurve,
          switchOutCurve: workbenchTransitionCurve,
          child: Icon(
            icon,
            key: ValueKey(icon),
            size: iconSize,
            color: selected == null || onPress == null
                ? null
                : selected == true
                ? context.theme.colors.primary
                : context.theme.colors.mutedForeground,
          ),
        ),
      ),
    ),
  );
}

class ValueSlider extends StatelessWidget {
  const ValueSlider({
    super.key,
    required this.value,
    this.min = 0,
    required this.max,
    this.divisions,
    required this.onChanged,
    this.label,
  });

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final span = max - min;
    final position = FSliderValue(max: (value.clamp(min, max) - min) / span);
    void update(FSliderValue selection) =>
        onChanged?.call(min + span * selection.max);
    return FSlider(
      enabled: onChanged != null,
      control: divisions == null
          ? FSliderControl.liftedContinuous(value: position, onChange: update)
          : FSliderControl.liftedDiscrete(value: position, onChange: update),
      marks: [
        if (divisions case final count?)
          for (var i = 0; i <= count; i++)
            FSliderMark(value: i / count, tick: false),
      ],
      label: label == null ? null : Text(label!),
      semanticValueFormatterCallback: (fraction) =>
          (min + span * fraction).toStringAsFixed(2),
    );
  }
}

class SliderRow extends StatelessWidget {
  const SliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.displayed,
    required this.onChanged,
  });

  final String label;
  final double value, min, max, step;
  final String displayed;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => ValueSlider(
    label: '$label  $displayed',
    value: value,
    min: min,
    max: max,
    divisions: ((max - min) / step).round(),
    onChanged: onChanged,
  );
}

class CheckRow extends StatelessWidget {
  const CheckRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: FCheckbox(label: Text(label), value: value, onChange: onChanged),
  );
}

class SideButton extends StatelessWidget {
  const SideButton(
    this.label, {
    super.key,
    this.icon,
    this.onPressed,
    this.primary = false,
    this.destructive = false,
    this.inline = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool primary;
  final bool destructive;
  final bool inline;

  @override
  Widget build(BuildContext context) => FButton(
    onPress: onPressed,
    mainAxisSize: inline ? MainAxisSize.min : MainAxisSize.max,
    variant: destructive ? .destructive : (primary ? .primary : .outline),
    prefix: icon == null ? null : Icon(icon, size: 14),
    child: Flexible(child: Text(label, textAlign: TextAlign.center)),
  );
}

class ColorField extends StatelessWidget {
  final String label;
  final Color value;
  final ValueChanged<Color> onChanged;
  const ColorField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => FieldLabel(
    label,
    FButton(
      variant: .outline,
      onPress: () async {
        final color = await showAppDialog<Color>(
          context: context,
          builder: (context) => AppDialog(
            title: Text(label),
            content: SizedBox(
              width: 450,
              child: ColorPicker(
                initial: value,
                onPicked: (color) => Navigator.of(context).pop(color),
              ),
            ),
          ),
        );
        if (color != null) onChanged(color);
      },
      prefix: Icon(TablerIcons.square_filled, color: value),
      child: Flexible(
        child: Text(
          '#${value.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ),
  );
}

class ColorPicker extends StatefulWidget {
  final Color initial;
  final ValueChanged<Color> onPicked;
  final bool enableOpacity;
  const ColorPicker({
    super.key,
    required this.initial,
    required this.onPicked,
    this.enableOpacity = true,
  });

  @override
  State<ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<ColorPicker> {
  late Color _color = widget.initial;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        flex.ColorPicker(
          color: _color,
          onColorChanged: (color) => setState(() => _color = color),
          pickersEnabled: const {
            flex.ColorPickerType.primary: true,
            flex.ColorPickerType.accent: false,
          },
          enableShadesSelection: false,
          enableTonalPalette: true,
          tonalSubheading: const Text('色调色板'),
          enableOpacity: widget.enableOpacity,
          opacityTrackHeight: 24,
          opacityThumbRadius: 15,
          showColorCode: true,
          colorCodeHasColor: true,
          colorCodeReadOnly: true,
          width: 40,
          height: 40,
          borderRadius: 4,
          padding: EdgeInsets.zero,
          copyPasteBehavior: const flex.ColorPickerCopyPasteBehavior(
            copyFormat: flex.ColorPickerCopyFormat.numHexRRGGBB,
          ),
        ),
        const SizedBox(height: 12),
        SideButton(
          '确定',
          primary: true,
          onPressed: () => widget.onPicked(_color),
        ),
      ],
    );
  }
}
