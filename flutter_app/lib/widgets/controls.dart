import 'package:flutter/material.dart';
import '../theme.dart';

class PanelCard extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  final Color color;
  const PanelCard({
    super.key,
    required this.title,
    this.trailing,
    required this.children,
    this.padding = const EdgeInsets.all(15),
    this.color = kEffectPanel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: kBorderStrong),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kTextSub))),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 13),
          ...children,
        ],
      ),
    );
  }
}

class FieldLabel extends StatelessWidget {
  final String label;
  final Widget child;
  final String? hint;
  const FieldLabel(this.label, this.child, {super.key, this.hint});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: kMuted, height: 1.7)),
          const SizedBox(height: 5),
          child,
          if (hint != null) ...[
            const SizedBox(height: 5),
            Text(hint!, style: const TextStyle(fontSize: 10, color: kFaint, height: 1.8)),
          ],
        ],
      ),
    );
  }
}

class NumberField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final String? hint;
  final String? unit;
  final double? min, max;
  final bool integer;
  final bool enabled;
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

  @override
  Widget build(BuildContext context) {
    return FieldLabel(
      unit == null ? label : '$label  $unit',
      TextField(
        controller: controller,
        enabled: enabled,
        keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
        onChanged: onChanged,
        style: const TextStyle(fontSize: 12, color: kText),
        decoration: InputDecoration(isDense: true, hintText: min != null && max != null ? '$min – $max' : null),
      ),
      hint: hint,
    );
  }
}

class SelectField<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  const SelectField({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return FieldLabel(
      label,
      DropdownButtonFormField<T>(
        value: value,
        items: items,
        onChanged: onChanged,
        isExpanded: true,
        decoration: const InputDecoration(isDense: true),
        style: const TextStyle(fontSize: 12, color: kText),
        dropdownColor: kPanel,
      ),
    );
  }
}

class SliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min, max;
  final double step;
  final String displayed;
  final ValueChanged<double> onChanged;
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

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 11, color: kMuted))),
            Text(displayed, style: const TextStyle(fontSize: 10, color: kBlue, fontFeatures: [FontFeature.tabularFigures()])),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: ((max - min) / step).round(),
          activeColor: kBlue,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class CheckRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool?> onChanged;
  const CheckRow({super.key, required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: Checkbox(value: value, onChanged: onChanged, activeColor: kBlue, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 11, color: kTextSub))),
          ],
        ),
      ),
    );
  }
}

class SideButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final Color? textColor;
  final bool primary;
  const SideButton(
    this.label, {
    super.key,
    this.onPressed,
    this.color,
    this.textColor,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: color ?? kInset,
        foregroundColor: textColor ?? kTextSub,
        side: primary ? null : const BorderSide(color: kBorderStrong),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        textStyle: const TextStyle(fontSize: 11),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}

class ColorField extends StatelessWidget {
  final String label;
  final Color value;
  final ValueChanged<Color> onChanged;
  const ColorField({super.key, required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final color = await showDialog<Color>(
          context: context,
          builder: (_) => AlertDialog(
            backgroundColor: kPanel,
            title: Text(label, style: const TextStyle(fontSize: 13, color: kText)),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 320,
                height: 320,
                child: ColorPicker(initial: value, onPicked: (c) => Navigator.of(context).pop(c)),
              ),
            ),
          ),
        );
        if (color != null) onChanged(color);
      },
      child: FieldLabel(
        label,
        Container(
          height: 34,
          decoration: BoxDecoration(color: kInset, border: Border.all(color: kBorder), borderRadius: BorderRadius.circular(6)),
          padding: const EdgeInsets.all(3),
          child: Row(
            children: [
              Container(width: 26, height: 26, decoration: BoxDecoration(color: value, borderRadius: BorderRadius.circular(4))),
              const SizedBox(width: 6),
              Flexible(
                child: Text('#${value.value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
                    style: const TextStyle(fontSize: 11, color: kText), overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// 简易调色面板：色相滑块 + 常用色板，避免引入额外依赖。
class ColorPicker extends StatefulWidget {
  final Color initial;
  final ValueChanged<Color> onPicked;
  const ColorPicker({super.key, required this.initial, required this.onPicked});

  @override
  State<ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<ColorPicker> {
  static const palette = <Color>[
    Color(0xFFFFFFFF), Color(0xFF050505), Color(0xFFFF3B3B), Color(0xFFFFE636),
    Color(0xFF36E5ED), Color(0xFF4CDE72), Color(0xFFEF4BCA), Color(0xFFED4856),
    Color(0xFF3D61E9), Color(0xFF228822), Color(0xFF253248), Color(0xFF141A24),
    Color(0xFFFF5F5F), Color(0xFF969696), Color(0xFFCC2222), Color(0xFF666666),
  ];
  late int _argb;

  @override
  void initState() {
    super.initState();
    _argb = widget.initial.value;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: palette.map((c) {
            return GestureDetector(
              onTap: () => setState(() => _argb = c.value),
              child: Container(width: 34, height: 34, decoration: BoxDecoration(color: c, border: Border.all(color: _argb == c.value ? kBlue : kBorder))),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        for (final channel in ['R', 'G', 'B'])
          Slider(
            value: ((_argb >> {'R': 16, 'G': 8, 'B': 0}[channel]!) & 0xFF).toDouble(),
            max: 255,
            activeColor: kBlue,
            onChanged: (v) {
              final shift = {'R': 16, 'G': 8, 'B': 0}[channel]!;
              setState(() => _argb = (_argb & ~(0xFF << shift)) | (v.round() << shift));
            },
          ),
        const Spacer(),
        SideButton('确定', primary: true, onPressed: () => widget.onPicked(Color(_argb))),
      ],
    );
  }
}
