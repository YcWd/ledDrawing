import 'dart:convert' as convert;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';

import '../cloud/project_dialog.dart';
import '../services/cloud_projects.dart';
import '../services/desktop.dart';
import '../theme.dart';
import '../widgets/controls.dart';
import '../widgets/workbench.dart';
import 'drawing_doc.dart';
import 'model.dart';
import 'ops.dart';
import 'pdf_export.dart';
import 'power.dart';

const List<String> _views = ['combined', 'modules', 'steel', 'power'];
const Map<String, String> _viewNames = {
  'combined': '完整图',
  'modules': '模组排列图',
  'steel': '钢结构图',
  'power': 'LED电源连接图',
};

class DocPainter extends CustomPainter {
  final DrawDoc doc;
  const DocPainter(this.doc);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / doc.width;
    canvas.save();
    canvas.scale(scale, scale);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, doc.width, doc.height),
      Paint()..color = Colors.white,
    );
    for (final op in doc.ops) {
      op.paint(canvas, 1);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(DocPainter oldDelegate) => oldDelegate.doc != doc;
}

class DrawingScreen extends StatefulWidget {
  const DrawingScreen({super.key, this.cloud});

  final CloudProjects? cloud;

  @override
  State<DrawingScreen> createState() => DrawingScreenState();
}

class DrawingScreenState extends State<DrawingScreen> {
  final Map<String, TextEditingController> _c = {};
  static const _numericKeys = [
    'cols',
    'rows',
    'gap',
    'moduleWatts',
    'supplyWatts',
    'voltage',
    'loadPercent',
    'modulesPerSupply',
    'powerGroupColumns',
    'mw',
    'mh',
    'tubeW',
    'tubeH',
    'wt',
    'htubes',
    'vtubes',
    'frameW',
    'frameH',
    'wtFrame',
  ];
  late String _preset;
  bool _vertical = false;
  bool _advancedOpen = false;
  bool _powerOpen = false;
  String _view = 'combined';
  int _zoom = 100;
  DrawModel? _model;
  DrawDoc? _doc;
  bool _dirty = false;
  String _error = '';
  String _pngSize = '4800';
  bool _exporting = false;
  late final _cloud = widget.cloud ?? CloudProjects();
  CloudProject? _cloudProject;
  String? _cloudOwner;
  String? _pendingProjectId;
  String? _pendingOwner;

  CloudProject? get _currentCloudProject =>
      _cloud.userId == _cloudOwner ? _cloudProject : null;

  String _newProjectId({bool replace = false}) {
    if (replace || _pendingOwner != _cloud.userId) {
      _pendingProjectId = null;
      _pendingOwner = _cloud.userId;
    }
    return _pendingProjectId ??= CloudProject.newId();
  }

  void _associateProject(CloudProject project) {
    _cloudProject = project;
    _cloudOwner = _cloud.userId;
    _pendingProjectId = null;
  }

  Uint8List _captureDrawing() {
    final fields = {for (final key in _numericKeys) key: _c[key]!.text.trim()};
    if (fields.values.any((value) => value.length > 64)) {
      throw const FormatException('绘图参数过长。');
    }
    try {
      computeModel(_readParams());
    } on Object {
      throw const FormatException('请先修正绘图参数。');
    }
    return Uint8List.fromList(
      convert.utf8.encode(
        convert.jsonEncode({
          'kind': 'led-drawing',
          'preset': _preset,
          'vertical': _vertical,
          'fields': fields,
        }),
      ),
    );
  }

  void _openCloudDrawing(CloudProject project, Uint8List bytes) {
    final Object? decoded;
    try {
      decoded = convert.jsonDecode(convert.utf8.decode(bytes));
    } on FormatException {
      throw const FormatException('项目文件无法读取。');
    }
    if (decoded is! Map<String, dynamic> ||
        decoded['kind'] != 'led-drawing' ||
        decoded['vertical'] is! bool ||
        decoded['fields'] is! Map<String, dynamic>) {
      throw const FormatException('项目文件格式无效。');
    }
    final preset = decoded['preset'];
    final index = preset is String ? int.tryParse(preset) : null;
    if (preset != 'custom' &&
        (index == null ||
            index < 0 ||
            index >= presets.length ||
            '$index' != preset)) {
      throw const FormatException('项目中的模组规格无效。');
    }
    final fields = decoded['fields'] as Map<String, dynamic>;
    if (_numericKeys.any(
      (key) => fields[key] is! String || (fields[key] as String).length > 64,
    )) {
      throw const FormatException('项目中的绘图参数无效。');
    }

    final previous = {
      for (final entry in _c.entries) entry.key: entry.value.text,
    };
    final previousPreset = _preset;
    final previousVertical = _vertical;
    for (final key in _numericKeys) {
      _c[key]!.text = fields[key] as String;
    }
    _preset = preset as String;
    _vertical = decoded['vertical'] as bool;
    try {
      final model = computeModel(_readParams());
      if (_view == 'power') computePower(model);
      final doc = _view == 'power'
          ? renderPower(model)
          : renderDrawing(model, _view);
      setState(() {
        _model = model;
        _doc = doc;
        _dirty = false;
        _error = '';
        _associateProject(project);
      });
    } on Object {
      for (final entry in previous.entries) {
        _c[entry.key]!.text = entry.value;
      }
      _preset = previousPreset;
      _vertical = previousVertical;
      throw const FormatException('项目中的绘图参数无效。');
    }
  }

  ({Map<String, dynamic> layout, Map<String, dynamic> power, String? projectId})
  quoteDrawing() {
    final params = _readParams();
    final drawing = computeModel(params);
    computePower(drawing);
    String measure(num value) =>
        value.toStringAsFixed(6).replaceFirst(RegExp(r'\.?0+$'), '');
    return (
      layout: {
        'mode': 'locked_grid',
        'cols': params.cols,
        'rows': params.rows,
        'direction': params.vertical ? 'vertical' : 'horizontal',
        'borderMm': measure(params.gap),
        'moduleWidthMm': measure(drawing.mw),
        'moduleHeightMm': measure(drawing.mh),
        'source': 'drawing',
      },
      power: {
        'moduleWatts': measure(params.moduleWatts),
        'supplyWatts': measure(params.supplyWatts),
        'voltage': measure(params.voltage),
        'loadBps': (params.loadPercent * 100).round(),
        'modulesPerSupply': params.modulesPerSupply,
        'groupColumns': params.powerGroupColumns,
      },
      projectId: _currentCloudProject?.id,
    );
  }

  Future<void> showCloudProjects() => showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ProjectDialog(
      cloud: _cloud,
      capture: _captureDrawing,
      openDrawing: _openCloudDrawing,
      onSaved: _associateProject,
      current: () => _currentCloudProject,
      newProjectId: _newProjectId,
    ),
  );

  @override
  void initState() {
    super.initState();
    for (final key in _numericKeys) {
      _c[key] = TextEditingController();
    }
    _fillDefaults();
    _generate();
  }

  @override
  void dispose() {
    for (final controller in _c.values) {
      controller.dispose();
    }
    super.dispose();
  }

  static final DrawParams _defaults = DrawParams();

  void _fillDefaults() {
    final d = _defaults;
    _c['cols']!.text = d.cols.toString();
    _c['rows']!.text = d.rows.toString();
    _c['gap']!.text = d.gap.toString();
    _c['mw']!.text = d.mw.toString();
    _c['mh']!.text = d.mh.toString();
    _c['tubeW']!.text = d.tubeW.toString();
    _c['tubeH']!.text = d.tubeH.toString();
    _c['wt']!.text = d.wt.toString();
    _c['htubes']!.text = d.htubes.toString();
    _c['vtubes']!.text = '';
    _c['frameW']!.text = d.frameW.toString();
    _c['frameH']!.text = d.frameH.toString();
    _c['wtFrame']!.text = d.wtFrame.toString();
    _c['moduleWatts']!.text = d.moduleWatts.toString();
    _c['supplyWatts']!.text = d.supplyWatts.toString();
    _c['voltage']!.text = d.voltage.toString();
    _c['loadPercent']!.text = d.loadPercent.toString();
    _c['modulesPerSupply']!.text = d.modulesPerSupply.toString();
    _c['powerGroupColumns']!.text = d.powerGroupColumns.toString();
    _preset = d.preset;
    _vertical = false;
  }

  void _markDirty() {
    if (!mounted) return;
    setState(() {
      _dirty = true;
      _error = '';
    });
  }

  num? _number(String key) {
    if (key == 'vtubes' && _c[key]!.text.trim().isEmpty) return null;
    return num.tryParse(_c[key]!.text.trim());
  }

  DrawParams _readParams() {
    final p = DrawParams();
    p.preset = _preset;
    p.vertical = _vertical;
    final values = <String, dynamic>{};
    for (final key in _numericKeys) {
      final value = _number(key);
      values[key] = value;
    }
    void assignInt(String key, void Function(int) set) {
      final v = values[key] as num?;
      set(v == null ? -999999 : v.round());
    }

    void assignDouble(String key, void Function(double) set) {
      final v = values[key] as num?;
      set(v == null ? double.nan : v.toDouble());
    }

    assignInt('cols', (v) => p.cols = v);
    assignInt('rows', (v) => p.rows = v);
    assignInt('htubes', (v) => p.htubes = v);
    assignDouble('gap', (v) => p.gap = v);
    assignDouble('mw', (v) => p.mw = v);
    assignDouble('mh', (v) => p.mh = v);
    assignDouble('tubeW', (v) => p.tubeW = v);
    assignDouble('tubeH', (v) => p.tubeH = v);
    assignDouble('wt', (v) => p.wt = v);
    assignDouble('frameW', (v) => p.frameW = v);
    assignDouble('frameH', (v) => p.frameH = v);
    assignDouble('wtFrame', (v) => p.wtFrame = v);
    assignDouble('moduleWatts', (v) => p.moduleWatts = v);
    assignDouble('supplyWatts', (v) => p.supplyWatts = v);
    assignDouble('voltage', (v) => p.voltage = v);
    assignDouble('loadPercent', (v) => p.loadPercent = v);
    final vt = values['vtubes'] as num?;
    p.vtubes = vt == null ? null : vt.round();
    assignInt('modulesPerSupply', (v) => p.modulesPerSupply = v);
    assignInt('powerGroupColumns', (v) => p.powerGroupColumns = v);
    return p;
  }

  bool _generate() {
    try {
      final model = computeModel(_readParams());
      if (_view == 'power') computePower(model);
      setState(() {
        _model = model;
        _doc = _view == 'power'
            ? renderPower(model)
            : renderDrawing(model, _view);
        _dirty = false;
        _error = '';
      });
      return true;
    } catch (e) {
      setState(() {
        _model = null;
        _doc = null;
        _dirty = true;
        _error = e
            .toString()
            .replaceFirst(RegExp(r'^FormatException:\s*'), '')
            .replaceFirst('Exception: ', '');
      });
      return false;
    }
  }

  void _switchView(String view) {
    setState(() {
      _view = view;
      _zoom = 100;
      if (view == 'power') _powerOpen = true;
    });
    if (_dirty) {
      _generate();
    } else {
      try {
        final model = _model;
        if (model == null) return;
        setState(() {
          _doc = view == 'power'
              ? renderPower(model)
              : renderDrawing(model, view);
        });
      } catch (e) {
        setState(() {
          _doc = null;
          _dirty = true;
          _error = e.toString().replaceFirst(
            RegExp(r'^FormatException:\s*'),
            '',
          );
        });
      }
    }
  }

  FToasterEntry? _lastToast;

  void _toast(String message, [bool error = false]) {
    if (!mounted) return;
    _lastToast?.dismiss();
    _lastToast = showAppToast(context, message, error: error);
  }

  void _selectPreset(String value) {
    setState(() {
      _preset = value;
      if (value != 'custom') {
        final preset = presets[int.parse(value)];
        _c['mw']!.text = preset.width.toString();
        _c['mh']!.text = preset.height.toString();
      } else {
        _advancedOpen = true;
      }
      _dirty = true;
      _error = '';
    });
  }

  Future<void> _export(String format) async {
    if (_exporting) return;
    if ((_dirty || _model == null || _doc == null) && !_generate()) return;
    final model = _model!, doc = _doc!;
    final p = model.params;
    final name =
        'LED-${_viewNames[_view]}-${p.vertical ? '竖装' : '横装'}-${p.cols}x${p.rows}-${fmt(model.width)}x${fmt(model.height)}mm';
    setState(() => _exporting = true);
    try {
      late final Uint8List bytes;
      if (format == 'svg') {
        bytes = Uint8List.fromList(convert.utf8.encode(doc.toSvg()));
      } else if (format == 'png') {
        bytes = await doc.toPng(int.parse(_pngSize));
      } else {
        bytes = await renderPdf(doc);
      }
      final path = await saveFileDialog(
        suggestedName: name,
        format: format,
        video: false,
        bytes: bytes,
      );
      _toast(path == null ? '已取消保存' : '图片已保存：$path');
    } catch (e) {
      _toast('导出失败：$e', true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  List<List<String>> _stats() {
    final m = _model!;
    final p = m.params;
    final stats = <List<String>>[
      ['模组排列', '${p.cols} 列 × ${p.rows} 行', ''],
      ['显示区域', '${fmt(m.width)}×${fmt(m.height)}', 'mm'],
      ['包框外尺寸', '${fmt(m.outerWidth)}×${fmt(m.outerHeight)}', 'mm'],
      ['竖管 / 横管', '${m.verticalCount} / ${p.htubes}', '根'],
      ['结构形式', m.embedded ? '内嵌式' : '外框式', ''],
      ['管材规格', '${fmt(p.tubeW)}×${fmt(p.tubeH)}', 'mm'],
      ['每跨宽度', fmt(m.bay), 'mm'],
      [
        '整屏分辨率',
        p.preset == 'custom' ? '自定义尺寸' : m.resolution,
        p.preset == 'custom' ? '' : 'px',
      ],
      ['结构管重量', m.tubeWeight.toStringAsFixed(1), 'kg'],
      ['包边框重量', m.frameWeight.toStringAsFixed(1), 'kg'],
      ['结构管总长', m.tubeLength.toStringAsFixed(2), 'm'],
      ['包边框总长', m.frameLength.toStringAsFixed(2), 'm'],
    ];
    if (_view == 'power') {
      final power = computePower(m);
      stats.insertAll(0, [
        ['电源数量', '${power.groups.length}', '台'],
        ['横向区域', '${power.regions}', '个'],
        ['每台实际容量上限', '${power.capacity}', '块'],
        ['每组横向最多', '${p.powerGroupColumns}', '列'],
        ['电源额定总功率', '${power.ratedWatts / 1000}', 'kW'],
        ['模组标称总功耗', '${power.totalWatts}', 'W'],
        ['输出电压', '${p.voltage}', 'V'],
      ]);
    }
    return stats;
  }

  Widget _field(
    String key,
    String label, {
    String? unit,
    String? hint,
    double? min,
    double? max,
  }) {
    return NumberField(
      label: label,
      controller: _c[key]!,
      unit: unit,
      hint: hint,
      min: min,
      max: max,
      onChanged: (_) {
        if (key == 'mw' || key == 'mh') setState(() => _preset = 'custom');
        _markDirty();
      },
    );
  }

  Widget _buildForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '安装方向',
          style: TextStyle(
            fontSize: 11,
            color: context.theme.colors.mutedForeground,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          spacing: 16,
          children: [
            for (final vertical in [false, true])
              Expanded(
                child: FRadio(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Icon(
                        vertical
                            ? TablerIcons.rectangle_vertical
                            : TablerIcons.rectangle,
                        size: 14,
                      ),
                      Text(vertical ? '竖装' : '横装'),
                    ],
                  ),
                  value: _vertical == vertical,
                  onChange: (_) {
                    if (_vertical == vertical) return;
                    setState(() => _vertical = vertical);
                    _markDirty();
                  },
                ),
              ),
          ],
        ),
        SelectField<String>(
          label: '模组点间距',
          value: _preset,
          items: {
            for (var i = 0; i < presets.length; i++)
              i.toString(): presets[i].label,
            'custom': '自定义模组尺寸',
          },
          onChanged: (v) => _selectPreset(v ?? '6'),
        ),
        Row(
          children: [
            Expanded(child: _field('cols', '宽（列数）', min: 1, max: 200)),
            const SizedBox(width: 10),
            Expanded(child: _field('rows', '高（行数）', min: 1, max: 200)),
          ],
        ),
        _field(
          'gap',
          '包边尺寸',
          unit: 'mm',
          hint: '小于 50mm 时采用内嵌式，不绘制外框钢结构',
          min: 0,
          max: 2000,
        ),
        AppAccordion(
          title: '电源配置',
          subtitle: '功耗 / 额定功率 / 带载数',
          expanded: _powerOpen,
          onChange: (value) => setState(() => _powerOpen = value),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: _field('moduleWatts', '模组功耗 / W')),
                  const SizedBox(width: 10),
                  Expanded(child: _field('supplyWatts', '电源额定功率 / W')),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _field('voltage', '输出电压 / V')),
                  const SizedBox(width: 10),
                  Expanded(child: _field('loadPercent', '负载上限 / %')),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _field('modulesPerSupply', '每台指定带载块数')),
                  const SizedBox(width: 10),
                  Expanded(child: _field('powerGroupColumns', '每组横向最多列数')),
                ],
              ),
              Text(
                '在最多3列宽的区域内按相邻模组分组，功率不足时减少数量，区域尾组独立配置。电源符号固定大小，线路按实际模组位置计算；设为1列可使用竖向分组。',
                style: TextStyle(
                  fontSize: 10,
                  color: context.theme.colors.mutedForeground,
                  height: 1.8,
                ),
              ),
            ],
          ),
        ),
        AppAccordion(
          title: '高级参数',
          subtitle: '模组尺寸 / 管材规格 / 壁厚',
          expanded: _advancedOpen,
          onChange: (value) => setState(() => _advancedOpen = value),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: _field('mw', '模组宽度', unit: 'mm')),
                  const SizedBox(width: 10),
                  Expanded(child: _field('mh', '模组高度', unit: 'mm')),
                ],
              ),
              Text(
                '填写横装尺寸，竖装时自动交换宽高',
                style: TextStyle(
                  fontSize: 10,
                  color: context.theme.colors.mutedForeground,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '内框管',
                style: TextStyle(
                  fontSize: 12,
                  color: context.theme.colors.foreground,
                ),
              ),
              Row(
                children: [
                  Expanded(child: _field('tubeW', '管宽', unit: 'mm')),
                  const SizedBox(width: 8),
                  Expanded(child: _field('tubeH', '管高', unit: 'mm')),
                  const SizedBox(width: 8),
                  Expanded(child: _field('wt', '壁厚', unit: 'mm')),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _field('htubes', '横管数')),
                  const SizedBox(width: 10),
                  Expanded(child: _field('vtubes', '竖管数', hint: '留空自动：列数 + 1')),
                ],
              ),
              Text(
                '外框管',
                style: TextStyle(
                  fontSize: 12,
                  color: context.theme.colors.foreground,
                ),
              ),
              Row(
                children: [
                  Expanded(child: _field('frameW', '管宽', unit: 'mm')),
                  const SizedBox(width: 8),
                  Expanded(child: _field('frameH', '管高', unit: 'mm')),
                  const SizedBox(width: 8),
                  Expanded(child: _field('wtFrame', '壁厚', unit: 'mm')),
                ],
              ),
              Text(
                '理论米重 = 2 × 壁厚 ×（宽 + 高 − 2 × 壁厚）× 0.00785 kg/m',
                style: TextStyle(
                  fontSize: 10,
                  color: context.theme.colors.mutedForeground,
                  height: 1.8,
                ),
              ),
            ],
          ),
        ),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _error,
              style: TextStyle(color: context.theme.colors.error),
            ),
          ),
      ],
    );
  }

  Widget _buildToolbar() => WorkbenchBar(
    toolbar: WorkbenchToolbar.workspace,
    child: Align(
      alignment: Alignment.centerRight,
      child: InlineControls(
        children: [
          FButton(
            mainAxisSize: MainAxisSize.min,
            variant: .outline,
            onPress: showCloudProjects,
            prefix: const Icon(TablerIcons.cloud, size: 17),
            child: const Text('云项目'),
          ),
          FButton(
            mainAxisSize: MainAxisSize.min,
            onPress: _generate,
            prefix: const Icon(TablerIcons.bolt, size: 17),
            child: const Text('生成图纸'),
          ),
          FButton(
            mainAxisSize: MainAxisSize.min,
            variant: .outline,
            onPress: () {
              setState(() {
                _fillDefaults();
                _zoom = 100;
              });
              _generate();
              _toast('已恢复默认参数');
            },

            prefix: const Icon(TablerIcons.rotate, size: 17),
            child: const Text('恢复默认参数'),
          ),
        ],
      ),
    ),
  );

  Widget _buildPreview() {
    final doc = _doc;
    final colors = context.theme.colors;
    final statusColor = _dirty ? colors.mutedForeground : colors.foreground;
    return FCard(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(child: SectionHeading('图纸预览')),
                Row(
                  spacing: 3,
                  children: [
                    Icon(
                      TablerIcons.point_filled,
                      size: 14,
                      color: statusColor,
                    ),
                    Text(
                      _dirty ? '参数已修改，待生成' : '已生成',
                      style: TextStyle(fontSize: 11, color: statusColor),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                InlineControls(
                  children: [
                    for (final view in _views)
                      ChoiceButton(
                        label: view == 'power' ? '电源连接图' : _viewNames[view]!,
                        selected: _view == view,
                        unselectedVariant: .ghost,
                        onPress: () => _switchView(view),
                      ),
                  ],
                ),

                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FButton.icon(
                      variant: .ghost,
                      onPress: _zoom == 50
                          ? null
                          : () => setState(
                              () => _zoom = (_zoom - 25).clamp(50, 300),
                            ),
                      child: const Icon(TablerIcons.minus, semanticLabel: '缩小'),
                    ),
                    Text(
                      '$_zoom%',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.theme.colors.mutedForeground,
                      ),
                    ),
                    FButton.icon(
                      variant: .ghost,
                      onPress: _zoom == 300
                          ? null
                          : () => setState(
                              () => _zoom = (_zoom + 25).clamp(50, 300),
                            ),
                      child: const Icon(TablerIcons.plus, semanticLabel: '放大'),
                    ),
                    FButton(
                      variant: .ghost,
                      onPress: () => setState(() => _zoom = 100),
                      child: const Text('适应', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(minHeight: 160, maxHeight: 360),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: context.theme.colors.muted,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: context.theme.colors.border),
              ),
              child: doc == null
                  ? Center(
                      child: Text(
                        _error.isEmpty ? '等待生成图纸' : _error,
                        style: TextStyle(
                          fontSize: 12,
                          color: _error.isEmpty
                              ? context.theme.colors.mutedForeground
                              : context.theme.colors.error,
                        ),
                      ),
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final width = constraints.maxWidth * _zoom / 100;
                        final height = width * doc.height / doc.width;
                        return SingleChildScrollView(
                          primary: false,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: width < constraints.maxWidth
                                  ? constraints.maxWidth
                                  : width,
                              child: Center(
                                child: SizedBox(
                                  width: width,
                                  height: height,
                                  child: AnimatedSwitcher(
                                    duration: workbenchMotionDuration(context),
                                    switchInCurve: workbenchTransitionCurve,
                                    switchOutCurve: workbenchTransitionCurve,
                                    child: CustomPaint(
                                      key: ValueKey(_view),
                                      painter: DocPainter(doc),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _view == 'power'
                        ? '绿色：电源　紫色：按实际模组位置计算的支路'
                        : '模组 / 包边　结构管　尺寸标注',
                    style: TextStyle(
                      fontSize: 10,
                      color: context.theme.colors.mutedForeground,
                    ),
                  ),
                ),
                Text(
                  '单位：mm',
                  style: TextStyle(
                    fontSize: 10,
                    color: context.theme.colors.mutedForeground,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExportBar() => WorkbenchBar(
    bottom: true,
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeading('导出当前图纸'),
            Text(
              '${_viewNames[_view]} · 白色背景 · SVG 矢量图片',
              style: context.theme.typography.body.xs.copyWith(
                color: context.theme.colors.mutedForeground,
              ),
            ),
          ],
        ),
        InlineControls(
          children: [
            Semantics(
              label: '输出宽度',
              child: SizedBox(
                width: 120,
                child: SelectField<String>(
                  value: _pngSize,
                  items: const {
                    '2400': '2400 px',
                    '4800': '4800 px',
                    '8000': '8000 px',
                  },
                  onChanged: (v) => setState(() => _pngSize = v ?? '4800'),
                ),
              ),
            ),
            SideButton(
              '导出 SVG',
              icon: TablerIcons.download,
              inline: true,
              onPressed: _exporting ? null : () => _export('svg'),
            ),
            SideButton(
              '导出 PNG',
              icon: TablerIcons.download,
              inline: true,
              onPressed: _exporting ? null : () => _export('png'),
            ),
            SideButton(
              '导出 PDF',
              icon: TablerIcons.download,
              inline: true,
              onPressed: _exporting ? null : () => _export('pdf'),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _buildStats() {
    final model = _model;
    return FCard(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeading('结构数据'),
            const SizedBox(height: 16),
            if (model != null)
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final stat in _stats())
                    SizedBox(
                      width: 150,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            stat[0],
                            style: TextStyle(
                              fontSize: 10,
                              color: context.theme.colors.mutedForeground,
                            ),
                          ),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Flexible(
                                child: Text(
                                  stat[1],
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: context.theme.colors.foreground,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                stat[2],
                                style: TextStyle(
                                  fontSize: 10,
                                  color: context.theme.colors.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            const FDivider(),
            if (model != null)
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '理论总用钢量',
                          style: TextStyle(
                            fontSize: 10,
                            color: context.theme.colors.mutedForeground,
                          ),
                        ),
                        Text(
                          '${model.weight.toStringAsFixed(1)} kg',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: context.theme.colors.primary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '折合吨位',
                          style: TextStyle(
                            fontSize: 10,
                            color: context.theme.colors.mutedForeground,
                          ),
                        ),
                        Text(
                          '${(model.weight / 1000).toStringAsFixed(3)} t',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: context.theme.colors.primary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            Text(
              '按钢材密度 7850kg/m³ 估算，不含焊缝、连接件与下料损耗。',
              style: TextStyle(
                fontSize: 10,
                color: context.theme.colors.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final split = WorkbenchSidebar.canSplit(constraints.maxWidth);
        final content = WorkbenchContent(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildToolbar(),
              Expanded(
                child: SingleChildScrollView(
                  primary: false,
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1280),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 16,
                        children: [
                          if (!split)
                            PanelCard(title: '输入参数', children: [_buildForm()]),
                          _buildPreview(),
                          _buildStats(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _buildExportBar(),
            ],
          ),
        );
        if (!split) return content;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            WorkbenchSidebar(
              width: WorkbenchSidebar.widthFor(constraints.maxWidth),
              title: '输入参数',
              child: _buildForm(),
            ),
            Expanded(child: content),
          ],
        );
      },
    );
  }
}
