import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';

import '../theme.dart';
import '../widgets/controls.dart';
import '../widgets/workbench.dart';

import '../services/cloud_projects.dart';
import '../services/desktop.dart';
import 'receiver_diagram.dart';
import 'report.dart';

typedef _Json = Map<String, dynamic>;
typedef DrawingQuoteInput = ({_Json layout, _Json power, String? projectId});

Future<String?> _savePng(String name, Uint8List bytes) => saveFileDialog(
  suggestedName: name,
  format: 'png',
  video: false,
  bytes: bytes,
);

Future<String?> _saveExcel(String name, Uint8List bytes) => saveFileDialog(
  suggestedName: name,
  format: 'xlsx',
  video: false,
  bytes: bytes,
);

class QuoteScreen extends StatefulWidget {
  const QuoteScreen({
    super.key,
    required this.active,
    required this.cloud,
    required this.drawing,
    this.saveExcel = _saveExcel,
    this.savePng = _savePng,
  });

  final bool active;
  final CloudProjects cloud;
  final DrawingQuoteInput Function() drawing;
  final Future<String?> Function(String name, Uint8List bytes) saveExcel;
  final Future<String?> Function(String name, Uint8List bytes) savePng;

  @override
  State<QuoteScreen> createState() => _QuoteScreenState();
}

class _QuoteScreenState extends State<QuoteScreen> {
  static const equipmentNames = {
    'power': '电源',
    'receiver': '接收卡',
    'processor': '处理器',
    'structure': '屏体结构',
    'cabinet': '屏体箱体',
    'distribution': '配电柜',
  };
  static const accessoryNames = {
    'magnet': '磁铁',
    'ribbon': '排线',
    'network': '成品网线',
    'power5v': '5 V 电源线',
    'power220v': '220 V 三芯线',
  };
  static const controls = {'sync': '同步', 'async': '异步', 'dual': '双模'};
  final _reportKey = GlobalKey();
  final _horizontal = ScrollController();
  DateTime? _generatedAt;
  final _width = TextEditingController(text: '3.2');
  final _height = TextEditingController(text: '1.6');
  final _markup = TextEditingController();
  final _validity = TextEditingController();
  static const _serviceDefinitions = [
    ('service', '技术服务', '㎡'),
    ('computer', '控制电脑', '台'),
    ('cooling', '散热设备', '台'),
    ('audio', '音响功放', '套'),
    ('wiring', '外部布线', '米'),
    ('shipping', '车旅运输', '次'),
    ('install', '施工配套', '次'),
  ];
  static const _serviceNotes = {
    'service': '安装调试、使用培训、售后服务',
    'computer': '双输出显卡',
    'cooling': '空调或排风扇',
    'audio': '功放与音响',
    'wiring': '屏体以外的布线',
    'shipping': '送货并搬运至现场',
    'install': '脚手架、防护装置、吊车等',
  };
  final _services = {
    for (final (id, _, _) in _serviceDefinitions)
      id: List.generate(3, (_) => TextEditingController()),
  };
  final _tax = TextEditingController(text: '0');
  final _name = TextEditingController(text: 'LED 屏报价');
  final _contact = TextEditingController();
  final _phone = TextEditingController();
  final _overrides = <String, int>{};
  final _custom = <_Json>[];
  final _equipmentSkus = <String, String>{};
  final _equipmentChoices = <String, String>{};
  final _equipmentItemIds = <String, String>{};
  final _accessories = <String, bool>{};
  _Json? _catalog;
  _Json? _result;
  _Json? _submitted;
  _Json? _saved;
  _Json? _saveBody;
  List<_Json> _history = [];
  bool _historyFailed = false;
  int _historyRequest = 0;
  String? _requestKey;
  String? _type;
  String? _brand;
  String? _model;
  String? _sku;
  String? _controlMode;
  String? _controlBrand;
  String? _powerBrand;
  int? _loadTier;
  DrawingQuoteInput? _drawing;
  String? _drawingOwner;
  String? _resultOwner;
  String? _accountOwner;
  String? _notice;
  bool _loading = false;
  bool _working = false;
  bool _formEdited = false;
  int _revision = 0;

  CloudProjects get _cloud => widget.cloud;
  static List<_Json> _rows(Object? value) =>
      (value as List? ?? const []).cast<_Json>();
  _Json get _defaults => (_catalog?['defaults'] as _Json?) ?? {};
  Iterable<_Json> get _models => _rows(_catalog?['models']).where(
    (row) =>
        row['typeId'] == _type && (_brand == null || row['brandId'] == _brand),
  );
  _Json? get _selectedModel =>
      _models.where((row) => row['id'] == _model).firstOrNull;
  List<_Json> get _variants => _rows(_selectedModel?['variants']);

  @override
  void initState() {
    super.initState();
    _accountOwner = _cloud.userId;
    if (widget.active) {
      _scheduleLoad();
      _scheduleHistory();
    }
  }

  @override
  void didUpdateWidget(covariant QuoteScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ownerChanged = _accountOwner != _cloud.userId;
    _syncAccount();
    if (widget.active && (ownerChanged || !oldWidget.active)) {
      _scheduleHistory();
    }
    if (widget.active && !oldWidget.active) {
      if (_catalog == null) _scheduleLoad();
    }
  }

  void _scheduleLoad() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _catalog == null && !_loading) unawaited(_loadCatalog());
    });
  }

  @override
  void dispose() {
    for (final field in [
      _width,
      _height,
      _markup,
      _tax,
      _validity,
      ..._services.values.expand((fields) => fields),
      _name,
      _contact,
      _phone,
    ]) {
      field.dispose();
    }
    _horizontal.dispose();
    super.dispose();
  }

  void _invalidate() {
    _revision++;
    _result = null;
    _generatedAt = null;
    _submitted = null;
    _saved = null;
    _saveBody = null;
    _requestKey = null;
    _notice = null;
  }

  void _edit(VoidCallback change) => setState(() {
    change();
    _formEdited = true;
    _invalidate();
  });

  String _error(Object error) => switch (error) {
    CloudError(code: 'CATALOG_NOT_PUBLISHED') => '报价目录尚未发布。',
    CloudError(code: 'CATALOG_CHANGED' || 'PRICE_CHANGED') =>
      '目录或价格已更新，请刷新目录并重新生成。',
    CloudError(code: 'PRICE_FORBIDDEN') => '当前账号没有报价权限。',
    CloudError(code: 'DRAWING_MODULE_MISMATCH') => '所选规格与绘图模组尺寸不匹配。',
    CloudError(code: 'QUOTE_NOT_READY') => '报价尚未生成完整金额，无法保存。',
    CloudError(code: 'INVALID_DIMENSION') => '尺寸格式无效，请输入正数毫米值。',
    CloudError(code: 'VARIANT_UNAVAILABLE') => '该规格已停用或不适用，请重新选择。',
    CloudError(code: 'INVALID_OVERRIDE') => '调整的行或金额无效。',
    CloudError(code: 'CAPACITY_EXCEEDED') => '屏体超出计算范围，请检查尺寸。',
    CloudError(status: 401) => '请登录后重试。',
    SocketException() || TimeoutException() => '网络不可用，请重试。',
    FormatException(:final message) => message.toString(),
    _ => '操作失败，请检查输入后重试。',
  };

  Future<void> _loadCatalog() async {
    if (_loading || _working) return;
    setState(() {
      _loading = true;
      _notice = null;
    });
    final previousCatalog = _catalog?['catalogVersion'];
    try {
      final catalog = await _cloud.quoteJson(
        'catalog',
        query: {'include': 'variants'},
      );
      if (!mounted) return;
      if (catalog['models'] is! List)
        throw const FormatException('型号目录暂不可用，请刷新目录。');
      setState(() {
        _catalog = catalog;
        final types = _rows(catalog['types']);
        if (!types.any((row) => row['id'] == _type))
          _type = _defaults['typeId'] as String?;
        if (!_moduleBrands().containsKey(_brand)) _brand = null;
        _controlMode ??= _defaults['controlMode'] as String?;
        _loadTier ??= _defaults['loadTier'] as int?;
        if (previousCatalog != catalog['catalogVersion']) {
          _equipmentItemIds.clear();
          _equipmentSkus.clear();
          _equipmentChoices.clear();
          if (previousCatalog != null) _overrides.clear();
        }
        if (previousCatalog == null) {
          _tax.text = _percent(_defaults['taxBps'] as int? ?? 0);
        }
        _matchModule();
        _invalidate();
      });
    } on Object catch (error) {
      if (mounted) setState(() => _notice = _error(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _matchesDrawing(_Json variant) {
    final layout = _drawing?.layout;
    if (layout == null) return true;
    final spec = variant['spec'] as _Json;
    final vertical = layout['direction'] == 'vertical';
    return double.tryParse(
              spec[vertical ? 'heightMm' : 'widthMm'].toString(),
            ) ==
            double.tryParse(layout['moduleWidthMm'].toString()) &&
        double.tryParse(spec[vertical ? 'widthMm' : 'heightMm'].toString()) ==
            double.tryParse(layout['moduleHeightMm'].toString());
  }

  void _matchModule() {
    final current = _models.where((row) => row['id'] == _model).firstOrNull;
    if (current != null &&
        _rows(current['variants'])
            .any((row) => row['sku'] == _sku && _matchesDrawing(row)))
      return;
    _model = null;
    _sku = null;
    final preferred = (_defaults['skus'] as _Json?)?['module'];
    for (final model in _models) {
      for (final variant in _rows(model['variants'])) {
        if (!_matchesDrawing(variant)) continue;
        if (_drawing != null || preferred == variant['sku']) {
          _model = model['id'] as String;
          _sku = variant['sku'] as String;
          return;
        }
      }
    }
  }

  void _bringDrawing() {
    try {
      final drawing = widget.drawing();
      _edit(() {
        _drawing = drawing;
        _drawingOwner = _cloud.userId;
        _matchModule();
        if (_sku == null) _findDrawingType();
      });
      if (_sku == null) {
        setState(() => _notice = '目录没有匹配的模组。请选择规格，或使用手输尺寸。');
      }
    } on Object {
      setState(() => _notice = '请先修正绘图工具中的排布或电源参数。');
    }
  }

  void _findDrawingType() {
    final models = _rows(_catalog?['models']);
    for (final type in _rows(_catalog?['types'])) {
      final id = type['id'] as String;
      if (models.any(
        (row) =>
            row['typeId'] == id && _rows(row['variants']).any(_matchesDrawing),
      )) {
        _brand = null;
        _type = id;
        _matchModule();
        return;
      }
    }
  }

  static String _percent(int bps) =>
      (bps / 100).toString().replaceFirst(RegExp(r'\.0$'), '');
  static int _fixed(String text, String label, {int? max}) {
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text.trim())) {
      throw FormatException('$label格式无效。');
    }
    final parts = text.trim().split('.');
    final whole = int.tryParse(parts.first);
    if (whole == null || whole > 1000000000)
      throw FormatException('$label超出范围。');
    final value =
        whole * 100 +
        (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
    if (max != null && value > max) throw FormatException('$label超出范围。');
    return value;
  }

  static int _priceFen(String text, [String label = '单价']) =>
      _fixed(text, label, max: 100000000000);

  Widget _priceField(
    String? label, {
    String unit = '元',
    TextEditingController? controller,
    ValueChanged<String>? onChanged,
    FormFieldSetter<String>? onSaved,
    VoidCallback? onSubmit,
    bool autofocus = false,
    bool allowEmpty = false,
    bool enabled = true,
    AutovalidateMode autovalidateMode = .disabled,
  }) => FTextFormField(
    label: label == null ? null : Text(label),
    suffixBuilder: (context, _, _) => Align(
      widthFactor: 1,
      heightFactor: 1,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 6, end: 12),
        child: Text(
          unit,
          semanticsLabel: label == null ? '未税单价，单位$unit' : null,
          style: context.theme.typography.body.sm.copyWith(
            color: context.theme.colors.mutedForeground,
          ),
        ),
      ),
    ),
    control: .managed(
      controller: controller,
      onChange: onChanged == null ? null : (value) => onChanged(value.text),
    ),
    enabled: enabled,
    autofocus: autofocus,
    selectAllOnFocus: autofocus,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    autocorrect: false,
    enableSuggestions: false,
    autovalidateMode: autovalidateMode,
    validator: (value) {
      final text = value?.trim() ?? '';
      if (text.isEmpty) return allowEmpty ? null : '请输入单价';
      try {
        _priceFen(text);
        return null;
      } on FormatException catch (error) {
        return error.message.toString();
      }
    },
    onSaved: onSaved,
    onSubmit: onSubmit == null ? null : (_) => onSubmit(),
  );

  String? _selectedStructureBorder() {
    final itemId = _equipmentItemIds['structure'];
    final sku = _equipmentSkus['structure'];
    if (itemId == null || sku == null) return null;
    final item = _rows(_catalog?['options'])
        .where((row) => row['id'] == itemId)
        .firstOrNull;
    final variant = _rows(item?['variants'])
        .where((row) => row['sku'] == sku)
        .firstOrNull;
    return (variant?['spec'] as _Json?)?['borderMm']?.toString();
  }

  _Json _input() {
    if (_sku == null) throw const FormatException('请选择模组规格。');
    final structureBorder = _drawing == null
        ? _selectedStructureBorder()
        : null;
    return {
      'catalogVersion': _catalog?['catalogVersion'],
      'moduleSku': _sku,
      'layout':
          _drawing?.layout ??
          {
            'mode': 'target_size',
            'widthMm': _mm(_width.text),
            'heightMm': _mm(_height.text),
            'borderMm': ?structureBorder,
            'direction': 'horizontal',
          },
      if (_drawing != null) 'drawingPower': _drawing!.power,
      if (_loadTier != null) 'loadTier': _loadTier,
      if (_controlMode != null) 'controlMode': _controlMode,
      'taxBps': _fixed(_tax.text, '税率', max: 2500),
      if (_markup.text.trim().isNotEmpty)
        'markupBps': _fixed(_markup.text, '加价率', max: 10000),
      if (_controlBrand != null) 'controlBrandId': _controlBrand,
      if (_powerBrand != null) 'powerBrandId': _powerBrand,
      'equipmentChoices': {
        ..._equipmentChoices,
        if (_controlBrand == '') 'receiver': 'own',
        if (_controlBrand == '') 'processor': 'own',
        if (_powerBrand == '') 'power': 'own',
      },
      'equipmentSkus': Map.of(_equipmentSkus),
      'accessories': Map.of(_accessories),
      if (_validity.text.trim().isNotEmpty) 'validityDays': _validityDays(),
      'customItems': [
        ..._serviceInput(),
        for (final row in _custom) Map.of(row),
      ],
      'overrides': Map.of(_overrides),
    };
  }

  Future<void> _run(Future<void> Function(int revision) operation) async {
    if (_working) return;
    final revision = _revision;
    setState(() {
      _working = true;
      _notice = null;
    });
    try {
      await operation(revision);
    } on Object catch (error) {
      if (mounted && revision == _revision)
        setState(() => _notice = _error(error));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _scheduleHistory() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active) unawaited(_loadHistory());
    });
  }

  Future<void> _loadHistory() async {
    final owner = _cloud.userId;
    if (owner == null) return;
    final request = ++_historyRequest;
    try {
      final data = await _cloud.quoteJson('quotes', requireSession: true);
      final history = _rows(data['quotes']);
      if (!mounted || owner != _cloud.userId || request != _historyRequest)
        return;
      setState(() {
        _history = history;
        _historyFailed = false;
      });
    } on Object {
      if (mounted && owner == _cloud.userId && request == _historyRequest) {
        setState(() => _historyFailed = true);
      }
    }
  }

  Future<void> _openHistory(_Json record) async {
    final owner = _cloud.userId;
    _Json? loaded;
    await _run((_) async {
      final data = await _cloud.quoteJson(
        "quotes/${record['id']}",
        requireSession: true,
      );
      loaded = data['quote'] as _Json;
    });
    if (!mounted || owner != _cloud.userId || loaded == null) return;
    final snapshot = loaded!;
    final edit = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => AppDialog(
        title: Text(snapshot['name'] as String),
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 1120),
        content: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: constraints.maxWidth.clamp(QuoteReport.minWidth, 1080),
              child: _report(snapshot: snapshot),
            ),
          ),
        ),
        actions: [
          FButton(
            variant: .outline,
            onPress: _catalog == null || _loading
                ? null
                : () => Navigator.pop(dialog, true),
            child: const Text('编辑'),
          ),
          FButton(
            onPress: () async {
              try {
                final bytes = await _cloud.exportQuote(
                  snapshot['id'] as String,
                );
                if (!dialog.mounted || owner != _cloud.userId) return;
                final name = (snapshot['name'] as String).replaceAll(
                  RegExp(r'[\\/:*?"<>|]'),
                  '_',
                );
                await widget.saveExcel("$name-${snapshot['number']}", bytes);
              } on Object catch (error) {
                if (dialog.mounted)
                  showAppToast(dialog, _error(error), error: true);
              }
            },
            child: const Text('导出 Excel'),
          ),
        ],
      ),
    );
    if (edit == true && mounted && owner == _cloud.userId) {
      await _refillHistory(snapshot, owner);
    }
  }

  Future<void> _refillHistory(_Json snapshot, String? owner) async {
    if (_formEdited || _result != null) {
      final replace = await showAppDialog<bool>(
        context: context,
        builder: (dialog) => AppDialog(
          title: const Text('替换当前表单？'),
          content: const Text('编辑这条报价记录会用记录中的数据替换当前表单。'),
          actions: [
            FButton(
              variant: .outline,
              onPress: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FButton(
              onPress: () => Navigator.pop(dialog, true),
              child: const Text('替换并编辑'),
            ),
          ],
        ),
      );
      if (replace != true) return;
    }
    if (!mounted || owner != _cloud.userId || _catalog == null) return;
    final input = snapshot['input'] as _Json;
    final result = snapshot['result'] as _Json;
    final layout = input['layout'] as _Json;
    final screen = result['screen'] as _Json;
    final savedSku = input['moduleSku'];
    final model = _rows(_catalog?['models'])
        .where(
          (row) =>
              _rows(row['variants'])
                  .any((variant) => variant['sku'] == savedSku),
        )
        .firstOrNull;
    final locked = layout['mode'] == 'locked_grid';
    final equipmentSkus = (input['equipmentSkus'] as _Json?) ?? {};
    final equipmentChoices = (input['equipmentChoices'] as _Json?) ?? {};
    final equipmentItems = {
      for (final item in _rows(_catalog?['options']))
        if (_rows(item['variants'])
            .any((variant) => variant['sku'] == equipmentSkus[item['kind']]))
          item['kind'] as String: item['id'] as String,
    };
    final custom = _rows(input['customItems']);
    String metres(Object? millimetres) {
      final value = double.tryParse('$millimetres');
      return value == null ? '' : _decimal(value / 1000, 9);
    }

    _edit(() {
      _drawing = locked
          ? (
              layout: Map.of(layout),
              power: (input['drawingPower'] as _Json?) ?? {},
              projectId: snapshot['projectId'] as String?,
            )
          : null;
      _drawingOwner = locked ? owner : null;
      _width.text = metres(layout['widthMm'] ?? screen['widthMm']);
      _height.text = metres(layout['heightMm'] ?? screen['heightMm']);
      _type = model?['typeId'] as String? ?? _defaults['typeId'] as String?;
      _brand = null;
      _model = model?['id'] as String?;
      _sku = model == null ? null : savedSku as String;
      _controlMode =
          (input['controlMode'] ?? _defaults['controlMode']) as String?;
      _controlBrand = input['controlBrandId'] as String?;
      _powerBrand = input['powerBrandId'] as String?;
      _loadTier = (input['loadTier'] ?? _defaults['loadTier']) as int?;
      _equipmentItemIds
        ..clear()
        ..addAll(equipmentItems);
      _equipmentSkus
        ..clear()
        ..addAll({
          for (final kind in equipmentItems.keys)
            kind: equipmentSkus[kind] as String,
        });
      _equipmentChoices
        ..clear()
        ..addAll({
          for (final entry in equipmentChoices.entries)
            if (entry.value != 'specific' ||
                equipmentItems.containsKey(entry.key))
              entry.key: entry.value as String,
        });
      _accessories
        ..clear()
        ..addAll(((input['accessories'] as _Json?) ?? {}).cast<String, bool>());
      _overrides
        ..clear()
        ..addAll(((input['overrides'] as _Json?) ?? {}).cast<String, int>());
      _tax.text = _percent(
        input['taxBps'] as int? ??
            (result['summary'] as _Json?)?['taxBps'] as int? ??
            0,
      );
      _markup.text = input['markupBps'] == null
          ? ''
          : _percent(input['markupBps'] as int);
      _validity.text =
          (input['validityDays'] ?? result['validityDays'])?.toString() ?? '';
      _name.text = snapshot['name'] as String;
      _contact.text = snapshot['contact'] as String? ?? '';
      _phone.text = snapshot['phone'] as String? ?? '';
      final fixedIds = {for (final id in _services.keys) 'fixed-$id'};
      _custom
        ..clear()
        ..addAll(
          custom.where((row) => !fixedIds.contains(row['id'])).map(Map.of),
        );
      for (final entry in _services.entries) {
        final row = custom
            .where((row) => row['id'] == 'fixed-${entry.key}')
            .firstOrNull;
        entry.value[0].text = row?['quantity']?.toString() ?? '';
        entry.value[1].text = row == null
            ? ''
            : _percent(row['unitPriceFen'] as int);
        entry.value[2].text = row?['notes']?.toString() ?? '';
      }
    });
    if (model == null || equipmentItems.length != equipmentSkus.length) {
      setState(() => _notice = '部分原规格已停用，请重新选择模组或设备。');
    }
  }

  Future<void> _changeHistory(_Json record, String action) async {
    final owner = _cloud.userId;
    if (action == 'delete') {
      final confirmed = await showAppDialog<bool>(
        context: context,
        builder: (dialog) => AppDialog(
          title: const Text('删除报价记录？'),
          content: Text('删除后将无法再打开或导出「${record['name']}」。'),
          actions: [
            FButton(
              variant: .outline,
              onPress: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FButton(
              variant: .destructive,
              onPress: () => Navigator.pop(dialog, true),
              child: const Text('删除'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || owner != _cloud.userId) return;
    }
    await _run((_) async {
      final id = record['id'];
      final updated = await _cloud.quoteJson(
        'quotes/$id/$action',
        body: {},
        requireSession: true,
      );
      if (!mounted || owner != _cloud.userId) return;
      ++_historyRequest;
      setState(() {
        if (action == 'delete') {
          _history.removeWhere((row) => row['id'] == id);
          if (_saved?['id'] == id) {
            _saved = null;
            _requestKey = null;
            _saveBody = null;
          }
        } else {
          _history = [
            for (final row in _history)
              if (row['id'] == id)
                {...row, 'pinnedAt': updated['pinnedAt']}
              else
                row,
          ];
          _sortHistory();
        }
      });
    });
  }

  void _sortHistory() {
    _history.sort((a, b) {
      final pin = ((b['pinnedAt'] as int?) ?? 0).compareTo(
        (a['pinnedAt'] as int?) ?? 0,
      );
      if (pin != 0) return pin;
      final date = (b['createdAt'] as int).compareTo(a['createdAt'] as int);
      return date != 0
          ? date
          : (b['id'] as String).compareTo(a['id'] as String);
    });
  }

  Future<void> _preview() => _run((revision) async {
    await _cloud.restore();
    final owner = _cloud.userId;
    final input = _input();
    if (owner != null) input['manualPricing'] = true;
    if (owner == null && (input['customItems'] as List).isNotEmpty) {
      throw const FormatException('请登录后使用手填配套费用。');
    }
    final result = await _cloud.quoteJson(
      'preview',
      body: input,
      useSession: true,
    );
    if (!mounted || revision != _revision || owner != _cloud.userId) return;
    setState(() {
      _result = result;
      _generatedAt = DateTime.now();
      _resultOwner = owner;
      _submitted = input;
      _saved = null;
      _requestKey = null;
      _saveBody = null;
    });
  });

  Future<void> _save() => _run((revision) async {
    final result = _result, input = _submitted;
    if (result == null || input == null || result['status'] != 'priced') return;
    final owner = _resultOwner;
    if (owner == null || owner != _cloud.userId)
      throw const CloudError(401, 'UNAUTHENTICATED');
    final name = _name.text.trim();
    if (name.isEmpty) throw const FormatException('请输入报价名称。');
    final body = _saveBody ??= {
      'input': input,
      'previewId': result['previewId'],
      'releaseVersion': (result['versions'] as _Json)['releaseVersion'],
      'name': name,
      'contact': _contact.text.trim(),
      'phone': _phone.text.trim(),
      if (_drawing?.projectId != null && _drawingOwner == _cloud.userId)
        'projectId': _drawing!.projectId,
    };
    final response = await _cloud.quoteJson(
      'quotes',
      body: body,
      requireSession: true,
      idempotencyKey: _requestKey ??= CloudProject.newId(),
    );
    if (!mounted || owner != _cloud.userId) return;
    if (revision == _revision) {
      setState(() {
        _saved = response['quote'] as _Json;
        _notice = '报价已保存';
      });
    }
    await _loadHistory();
  });

  Future<void> _export() => _run((revision) async {
    final quote = _saved;
    if (quote == null) return;
    final owner = _resultOwner;
    if (owner == null || owner != _cloud.userId)
      throw const CloudError(401, 'UNAUTHENTICATED');
    final bytes = await _cloud.exportQuote(quote['id'] as String);
    if (!mounted || revision != _revision || owner != _cloud.userId) return;
    final fileName = (quote['name'] as String).replaceAll(
      RegExp(r'[\\/:*?"<>|]'),
      '_',
    );
    final path = await widget.saveExcel('$fileName-${quote['number']}', bytes);
    if (mounted && path != null) setState(() => _notice = 'Excel 已导出');
  });

  bool get _canSave =>
      _result?['status'] == 'priced' &&
      _resultOwner != null &&
      _resultOwner == _cloud.userId;

  String? get _previewBlockedReason {
    if (_working) return '报价正在处理，请稍候。';
    if (_loading) return '正在加载报价目录，请稍候。';
    if (_catalog == null) return '报价目录尚未加载，请点击「刷新目录」。';
    if (_result == null) return '请先点击「生成报价」。';
    return null;
  }

  String? _exportBlockedReason() {
    if (_previewBlockedReason case final reason?) return reason;
    final result = _result!;
    final owner = _cloud.userId;
    if (owner == null) return '请在设置中登录账号，再重新生成报价。';
    if (_resultOwner != owner) return '请用当前账号重新生成报价。';
    if (result['priceVisibility'] != 'visible') {
      return '当前账号没有查看报价价格的权限。';
    }
    if (result['status'] == 'needs_review') {
      return '设备或规格未匹配，请检查屏体设置后重新生成报价。';
    }
    if (!_canSave) {
      if (_missingPrices(_rows(result['items'])).isNotEmpty) {
        return '请先点击「填写缺少的单价」，补全报价金额。';
      }
      return '报价金额尚未完整，请检查数量和单价后重新生成报价。';
    }
    return null;
  }

  Future<void> _exportImage() => _run((revision) async {
    if (!_canSave) return;
    final boundary = _reportKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.hasSize) {
      throw const FormatException('报价表尚未完成绘制，请重试。');
    }
    final longestSide = boundary.size.longestSide;
    final pixelRatio = (8192 / longestSide).clamp(1.0, 2.0);
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    late final ByteData? data;
    try {
      data = await image.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      image.dispose();
    }
    if (data == null) throw const FormatException('无法生成报价图片。');
    if (!mounted || revision != _revision || !_canSave) return;
    final raw = _name.text.trim();
    final base = (raw.isEmpty ? 'LED 屏报价' : raw).replaceAll(
      RegExp(r'[\\/:*?"<>|]'),
      '_',
    );
    final number = _saved?['number'];
    final path = await widget.savePng(
      number == null ? base : '$base-$number',
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    if (mounted && path != null) setState(() => _notice = '图片已导出');
  });

  _Json? get _control =>
      (_result?['equipment'] as _Json?)?['control'] as _Json?;

  List<_Json> get _partitions => _rows(_control?['partitions']);

  Future<void> _showReceivers() async {
    final partitions = _partitions;
    if (partitions.isEmpty) return;
    final screen = _result!['screen'] as _Json;
    await showAppDialog<void>(
      context: context,
      builder: (dialog) => AppDialog(
        title: const Text('接收卡带载图'),
        content: SizedBox(
          width: 680,
          child: SingleChildScrollView(
            child: ReceiverDiagram(
              screen: screen,
              partitions: partitions,
              ports: _rows(_control?['ports']),
            ),
          ),
        ),
        actions: [
          FButton(
            onPress: () => Navigator.pop(dialog),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  void _syncAccount() {
    if (_accountOwner == _cloud.userId) return;
    _accountOwner = _cloud.userId;
    _history = [];
    _historyFailed = false;
    ++_historyRequest;
    _overrides.clear();
    _markup.clear();
    _invalidate();
  }

  Widget _equipmentDropdown(String kind, bool disabled) {
    final options = _rows(_catalog?['options'])
        .where((row) => row['kind'] == kind);
    final selectedSku = _equipmentSkus[kind];
    return _select<String>(
      equipmentNames[kind]!,
      _equipmentItemIds[kind] ?? '',
      {
        '': '不选（自备）',
        for (final item in options)
          item['id'] as String:
              item['id'] == _equipmentItemIds[kind] && selectedSku != null
              ? '${item['name']} · $selectedSku'
              : item['name'] as String,
      },
      disabled
          ? null
          : (item) {
              if (item != null) unawaited(_selectEquipmentItem(kind, item));
            },
    );
  }

  Future<void> _selectEquipmentItem(String kind, String item) async {
    if (item.isEmpty) {
      _edit(() {
        _equipmentItemIds.remove(kind);
        _equipmentSkus.remove(kind);
        _overrides.remove(kind);
        _equipmentChoices[kind] = 'own';
      });
      return;
    }
    await _run((revision) async {
      final selected = _rows(_catalog?['options'])
          .where((row) => row['kind'] == kind && row['id'] == item)
          .firstOrNull;
      final variants = _rows(selected?['variants']);
      if (variants.isEmpty) throw const FormatException('这个型号暂无可选规格。');
      final sku = variants.length == 1
          ? variants.single['sku'] as String
          : await showAppDialog<String>(
              context: context,
              builder: (context) => AppDialog(
                title: Text(equipmentNames[kind]!),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    for (final row in variants)
                      FButton(
                        variant: .outline,
                        onPress: () =>
                            Navigator.pop(context, row['sku'] as String),
                        child: Text(row['name'] as String),
                      ),
                  ],
                ),
                actions: [
                  FButton(
                    variant: .secondary,
                    onPress: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                ],
              ),
            );
      if (!mounted || revision != _revision || sku == null) return;
      _edit(() {
        _equipmentItemIds[kind] = item;
        _equipmentSkus[kind] = sku;
        _equipmentChoices[kind] = 'specific';
        _overrides.remove(kind);
      });
    });
  }

  Widget _accessoryField(bool disabled) => FieldLabel(
    '配件耗材',
    FButton(
      variant: .outline,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      suffix: const Icon(TablerIcons.chevron_down),
      onPress: disabled || _rows(_defaults['accessories']).isEmpty
          ? null
          : _accessoryMenu,
      child: Flexible(
        child: Text(_accessorySelection(), overflow: TextOverflow.ellipsis),
      ),
    ),
  );

  Future<void> _override(_Json row) async {
    final key = row['lineKey'] as String;
    final input = TextEditingController(
      text: row['unitPriceFen'] == null ? '' : quoteMoney(row['unitPriceFen']),
    );
    final value = await _amountDialog('调整 ${row['name']} 未税单价', input);
    input.dispose();
    if (value == null || !mounted) return;
    _edit(() {
      if (value == -1) {
        _overrides.remove(key);
      } else {
        _overrides[key] = value;
      }
    });
    await _preview();
  }

  Future<void> _fillMissingPrices(List<_Json> items) async {
    final missing = _missingPrices(items);
    final values = <String, int>{};
    final form = GlobalKey<FormState>();

    final prices = await showAppDialog<Map<String, int>>(
      context: context,
      builder: (context) => AppDialog(
        title: const Text('填写缺少的未税单价'),
        content: SizedBox(
          width: 500,
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 10,
              children: [
                for (final row in missing)
                  _priceField(
                    _lineName(row),
                    unit: '元/${row['unit']}',
                    allowEmpty: true,
                    onSaved: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isNotEmpty) {
                        values[row['lineKey'] as String] = _priceFen(text);
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          FButton(
            variant: .secondary,
            onPress: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FButton(
            onPress: () {
              if (!form.currentState!.validate()) return;
              form.currentState!.save();
              Navigator.pop(context, values);
            },
            child: const Text('应用并重算'),
          ),
        ],
      ),
    );
    if (!mounted || prices == null || prices.isEmpty) return;
    _edit(() => _overrides.addAll(prices));
    await _preview();
  }

  static List<_Json> _missingPrices(List<_Json> items) => items
      .where((row) => row['unitPriceFen'] == null && row['quantity'] != null)
      .toList();

  static String _lineName(_Json row) {
    final name = row['name'] as String;
    return row['lineKey'] == 'spares' ? '$name（备品）' : name;
  }

  Future<T?> _formDialog<T>(WidgetBuilder builder) async {
    ModalRoute<dynamic>? route;
    final result = await showAppDialog<T>(
      context: context,
      builder: (context) {
        route = ModalRoute.of(context);
        return builder(context);
      },
    );
    await route?.completed;
    return result;
  }

  Future<int?> _amountDialog(String title, TextEditingController input) {
    final form = GlobalKey<FormState>();
    return _formDialog<int>((dialog) {
      void submit() {
        if (form.currentState!.validate()) {
          Navigator.pop(dialog, _priceFen(input.text));
        }
      }

      return AppDialog(
        title: Text(title),
        content: Form(
          key: form,
          child: _priceField(
            null,
            controller: input,
            autofocus: true,
            onSubmit: submit,
          ),
        ),
        actions: [
          FButton(
            variant: .ghost,
            onPress: () => Navigator.pop(dialog, -1),
            child: const Text('恢复目录价'),
          ),
          FButton(
            variant: .secondary,
            onPress: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FButton(onPress: submit, child: const Text('确定')),
        ],
      );
    });
  }

  Future<void> _addCustom([_Json? current]) async {
    final name = TextEditingController(text: current?['name'] as String? ?? '');
    final quantity = TextEditingController(
      text: current?['quantity'] as String? ?? '1',
    );
    final price = TextEditingController(
      text: current == null ? '' : quoteMoney(current['unitPriceFen']),
    );
    final notes = TextEditingController(
      text: current?['notes'] as String? ?? '',
    );
    final priceForm = GlobalKey<FormState>();
    var area = current?['quantityMode'] == 'screen_area';
    var unit = current?['unit'] as String? ?? '项';
    String? error;
    final result = await _formDialog<_Json>(
      (dialog) => StatefulBuilder(
        builder: (context, setLocal) => AppDialog(
          title: Text(current == null ? '添加配套' : '编辑配套'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(controller: name, label: '名称'),
                FCheckbox(
                  value: area,
                  label: const Text('按显示面积计量'),
                  onChange: (value) => setLocal(() => area = value),
                ),
                if (!area) AppTextField(controller: quantity, label: '数量'),
                if (!area)
                  _select<String>('单位', unit, const {
                    '项': '项',
                    '次': '次',
                    '个': '个',
                    '台': '台',
                    '套': '套',
                    '米': '米',
                    '㎡': '㎡',
                  }, (value) => setLocal(() => unit = value!)),
                AppTextField(controller: notes, maxLength: 240, label: '备注'),
                Form(
                  key: priceForm,
                  child: _priceField('未税基价', controller: price),
                ),
                if (error case final message?)
                  Text(
                    message,
                    style: TextStyle(color: context.theme.colors.destructive),
                  ),
              ],
            ),
          ),
          actions: [
            FButton(
              variant: .secondary,
              onPress: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FButton(
              onPress: () {
                try {
                  if (name.text.trim().isEmpty)
                    throw const FormatException('请输入名称。');
                  if (!area && _fixed(quantity.text, '数量') <= 0)
                    throw const FormatException('数量须大于零。');
                  if (error != null) setLocal(() => error = null);
                  if (!priceForm.currentState!.validate()) return;
                  Navigator.pop(dialog, <String, dynamic>{
                    'id': current?['id'] ?? CloudProject.newId(),
                    'name': name.text.trim(),
                    'notes': notes.text.trim(),
                    'quantity': quantity.text.trim(),
                    'quantityMode': area ? 'screen_area' : 'fixed',
                    'unit': area ? '㎡' : unit,
                    'unitPriceFen': _priceFen(price.text),
                  });
                } on FormatException catch (e) {
                  setLocal(() => error = e.message.toString());
                }
              },
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    quantity.dispose();
    price.dispose();
    notes.dispose();
    if (!mounted || result == null) return;
    final regenerate = _result != null;
    _edit(() {
      final index = _custom.indexWhere((row) => row['id'] == result['id']);
      if (index < 0) {
        _custom.add(result);
      } else {
        _custom[index] = result;
      }
    });
    if (regenerate) await _preview();
  }

  Widget _field(
    String name,
    TextEditingController field, {
    bool details = false,
    bool isRequired = false,
    String? hint,
  }) => AppTextField(
    controller: field,
    enabled: !_working,
    isRequired: isRequired,
    label: name,
    hint: hint,
    onChanged: (_) => details
        ? setState(() {
            _formEdited = true;
            _saved = null;
            _saveBody = null;
            _requestKey = null;
          })
        : _edit(() {}),
  );

  Widget _select<T>(
    String label,
    T? value,
    Map<T, String> options,
    ValueChanged<T?>? change, {
    bool isRequired = false,
  }) => SelectField<T>(
    label: label,
    isRequired: isRequired,
    value: value,
    items: options,
    onChanged: change,
  );

  Widget _fields(
    List<Widget> children, {
    double minWidth = 210,
    int maxColumns = 4,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 12.0;
      final columns = ((constraints.maxWidth + gap) / (minWidth + gap))
          .floor()
          .clamp(1, maxColumns);
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );

  int _validityDays() {
    final days = int.tryParse(_validity.text.trim());
    if (days == null || days < 1 || days > 365) {
      throw const FormatException('报价有效期须为 1–365 天。');
    }
    return days;
  }

  List<_Json> _serviceInput() {
    final rows = <_Json>[];
    for (final (id, name, unit) in _serviceDefinitions) {
      final fields = _services[id]!;
      final amount = fields[1].text.trim();
      final quantity = fields[0].text.trim();
      if (amount.isEmpty) {
        if (quantity.isNotEmpty || fields[2].text.trim().isNotEmpty) {
          throw FormatException('请填写$name单价，或清空该行。');
        }
        continue;
      }
      final byArea = id == 'service' && quantity.isEmpty;
      if (!byArea && _fixed(quantity, '$name数量') <= 0) {
        throw FormatException('$name数量须大于零。');
      }
      rows.add({
        'id': 'fixed-$id',
        'name': name,
        'unit': unit,
        'quantityMode': byArea ? 'screen_area' : 'fixed',
        if (!byArea) 'quantity': quantity,
        'unitPriceFen': _priceFen(amount, '$name单价'),
        'notes': _serviceNote(id),
      });
    }
    return rows;
  }

  String _serviceNote(String id) {
    final note = _services[id]![2].text.trim();
    return note.isEmpty ? _serviceNotes[id]! : note;
  }

  Widget _serviceCard(String id, String name, String unit) {
    final fields = _services[id]!;
    final quantity = _field(
      '数量 / $unit',
      fields[0],
      hint: id == 'service' ? '留空用显示面积' : null,
    );
    final currentPrice = fields[1].text;
    final price = _priceField(
      '单价',
      unit: id == 'service' ? '元/㎡' : '元',
      controller: fields[1],
      enabled: !_working,
      allowEmpty: true,
      autovalidateMode: .onUnfocus,
      onChanged: (value) {
        if (value != currentPrice) _edit(() {});
      },
    );
    return PanelCard(
      key: ValueKey(id),
      title: name,
      children: [
        _fields([quantity, price], minWidth: 96, maxColumns: 2),
        _field('备注', fields[2], hint: _serviceNotes[id]),
      ],
    );
  }

  Widget _customCard(_Json item, {required bool disabled}) {
    final name = item['name'] as String;
    final notes = item['notes'] as String?;
    final quantity = item['quantityMode'] == 'screen_area'
        ? '按显示面积'
        : '${item['quantity']} ${item['unit']}';
    return PanelCard(
      key: ValueKey(item['id']),
      title: name,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIconButton(
            tooltip: '编辑 $name',
            icon: TablerIcons.pencil,
            size: .sm,
            onPress: disabled ? null : () => _addCustom(item),
          ),
          AppIconButton(
            tooltip: '移除 $name',
            icon: TablerIcons.circle_minus,
            size: .sm,
            onPress: disabled
                ? null
                : () => _edit(() {
                    _custom.remove(item);
                    _overrides.remove('custom:${item['id']}');
                  }),
          ),
        ],
      ),
      children: [
        _fields(
          [
            Text('数量 $quantity'),
            Text('单价 ¥${quoteMoney(item['unitPriceFen'])} / ${item['unit']}'),
          ],
          minWidth: 96,
          maxColumns: 2,
        ),
        if (notes != null && notes.isNotEmpty) Text(notes),
      ],
    );
  }

  Widget _rateSlider(String label, TextEditingController field, double max) {
    final value = (double.tryParse(field.text) ?? 0).clamp(0.0, max).toDouble();
    return FieldLabel(
      '$label ${_percent((value * 100).round())}%',
      Semantics(
        label: '$label百分比',
        child: ValueSlider(
          value: value,
          max: max,
          divisions: max.toInt(),
          onChanged: _working || _loading
              ? null
              : (next) => _edit(() => field.text = next.toStringAsFixed(0)),
        ),
      ),
    );
  }

  static int _scaledDimension(String text, int precision) {
    final parts = text.trim().split('.');
    if (parts.length > 2 ||
        !RegExp(r'^\d{1,7}$').hasMatch(parts.first) ||
        (parts.length == 2 &&
            (parts.last.length > precision ||
                !RegExp(r'^\d+$').hasMatch(parts.last)))) {
      throw const FormatException('请输入有效的屏体尺寸。');
    }
    final digits =
        parts.first +
        (parts.length == 2 ? parts.last : '').padRight(precision, '0');
    final value = int.parse(digits);
    if (value == 0 || value >= 10000000000000) {
      throw const FormatException('屏体尺寸超出范围。');
    }
    return value;
  }

  static String _mm(String text) {
    final micromm = _scaledDimension(text, 9);
    final whole = micromm ~/ 1000000;
    final fraction = (micromm % 1000000)
        .toString()
        .padLeft(6, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return fraction.isEmpty ? '$whole' : '$whole.$fraction';
  }

  _Json _draftScreen() {
    final screen = <String, dynamic>{};
    final spec =
        _variants.where((row) => row['sku'] == _sku).firstOrNull?['spec']
            as _Json?;
    if (spec != null) {
      final vertical = _drawing?.layout['direction'] == 'vertical';
      final pw = spec[vertical ? 'heightPx' : 'widthPx'] as int?;
      final ph = spec[vertical ? 'widthPx' : 'heightPx'] as int?;
      int nearest(int target, int module) {
        final whole = target ~/ module;
        final count = (target % module) * 2 > module ? whole + 1 : whole;
        return count < 1 ? 1 : count;
      }

      try {
        final mw = _scaledDimension(
          spec[vertical ? 'heightMm' : 'widthMm'] as String,
          6,
        );
        final mh = _scaledDimension(
          spec[vertical ? 'widthMm' : 'heightMm'] as String,
          6,
        );
        final cols =
            _drawing?.layout['cols'] as int? ??
            nearest(_scaledDimension(_width.text, 9), mw);
        final rows =
            _drawing?.layout['rows'] as int? ??
            nearest(_scaledDimension(_height.text, 9), mh);
        final matches = _drawing == null || _matchesDrawing({'spec': spec});
        if (matches && cols <= 1000 && rows <= 1000 && cols * rows <= 100000) {
          screen.addAll({
            'cols': cols,
            'rows': rows,
            'modules': cols * rows,
            'widthMm': cols * mw / 1000000,
            'heightMm': rows * mh / 1000000,
            'areaM2': (cols * mw / 1000000000) * (rows * mh / 1000000000),
            if (pw != null) 'widthPx': cols * pw,
            if (ph != null) 'heightPx': rows * ph,
          });
        }
      } on FormatException {
        // Show placeholders while dimensions are incomplete.
      }
    }
    return screen;
  }

  Map<String, String> _moduleBrands() {
    final byType = _catalog?['moduleBrandIds'] as _Json?;
    final ids = (byType?[_type] as List?)?.toSet();
    return {
      '': '全部品牌',
      for (final row in _rows(_catalog?['brands']))
        if (ids == null || ids.contains(row['id']))
          row['id'] as String: row['name'] as String,
    };
  }

  Map<String, String> _deviceBrands(Set<String> kinds) {
    final ids = _rows(_catalog?['options'])
        .where((row) => kinds.contains(row['kind']))
        .map((row) => row['brandId'])
        .toSet();
    return {
      'default': '默认品牌',
      '': '自备',
      for (final row in _rows(_catalog?['brands']))
        if (ids.contains(row['id'])) row['id'] as String: row['name'] as String,
    };
  }

  String _accessorySelection() {
    final options = _rows(_defaults['accessories']);
    final count = options
        .where((row) => _accessories[row['kind']] ?? row['enabled'] as bool)
        .length;
    return count == 0
        ? '不选'
        : count == options.length
        ? '全部需要'
        : '已选 $count 项';
  }

  Future<void> _accessoryMenu() => showAppDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => AppDialog(
        title: const Text('配件耗材'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final enabled in [true, false])
                  FButton(
                    mainAxisSize: MainAxisSize.min,
                    variant: .ghost,
                    onPress: () {
                      _edit(() {
                        for (final row in _rows(_defaults['accessories'])) {
                          final kind = row['kind'] as String;
                          _accessories[kind] = enabled;
                          if (!enabled) _overrides.remove('accessory:$kind');
                        }
                      });
                      refresh(() {});
                    },
                    child: Text(enabled ? '全选' : '全不选'),
                  ),
              ],
            ),
            for (final row in _rows(_defaults['accessories']))
              FCheckbox(
                value: _accessories[row['kind']] ?? row['enabled'] as bool,
                label: Text(
                  accessoryNames[row['kind']] ?? row['kind'] as String,
                ),
                onChange: (value) {
                  _edit(() {
                    final kind = row['kind'] as String;
                    _accessories[kind] = value;
                    if (!value) _overrides.remove('accessory:$kind');
                  });
                  refresh(() {});
                },
              ),
          ],
        ),
        actions: [
          FButton(
            onPress: () => Navigator.pop(context),
            child: const Text('完成'),
          ),
        ],
      ),
    ),
  );

  Widget _form() {
    final disabled = _working || _loading;
    final productTypes = _rows(_catalog?['types']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final types = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 6),
                if (productTypes.isNotEmpty)
                  WorkbenchChoiceTabs(
                    labels: [for (final row in productTypes) row['name'] as String],
                    index: productTypes
                        .indexWhere((row) => row['id'] == _type)
                        .clamp(0, productTypes.length - 1),
                    onChanged: disabled
                        ? null
                        : (index) {
                            final type = productTypes[index]['id'] as String;
                            if (_type == type) return;
                            _edit(() {
                              _type = type;
                              _brand = null;
                              _overrides.clear();
                              _model = null;
                              _sku = null;
                              _matchModule();
                            });
                          },
                  ),
              ],
            );
            final dimensions = _drawing == null
                ? _fields(
                    [
                      _field('输入宽度（米）', _width, isRequired: true),
                      _field('输入高度（米）', _height, isRequired: true),
                    ],
                    minWidth: 120,
                    maxColumns: 2,
                  )
                : Text(
                    '锁定 ${_drawing!.layout['cols']} 列 × ${_drawing!.layout['rows']} 行',
                  );
            if (constraints.maxWidth < 780) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [types, const SizedBox(height: 12), dimensions],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: types),
                const SizedBox(width: 14),
                Expanded(child: dimensions),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        _fields([
          _select<String>(
            '模组品牌',
            _brand ?? '',
            _moduleBrands(),
            disabled
                ? null
                : (value) {
                    _edit(() {
                      _brand = value == '' ? null : value;
                      _overrides.clear();
                      _model = null;
                      _sku = null;
                      _matchModule();
                    });
                  },
          ),
          _select<String>(
            '模组型号',
            _model,
            {
              for (final row in _models)
                row['id'] as String: '${row['name']} · ${row['model']}',
            },
            disabled
                ? null
                : (value) => _edit(() {
                    _model = value;
                    _overrides.clear();
                    _sku =
                        _variants.where(_matchesDrawing).firstOrNull?['sku']
                            as String?;
                  }),
            isRequired: true,
          ),
          if (_variants.length > 1)
            _select<String>(
              '模组规格',
              _sku,
              {
                for (final row in _variants)
                  row['sku'] as String: row['name'] as String,
              },
              disabled
                  ? null
                  : (value) => _edit(() {
                      _sku = value;
                      _overrides.clear();
                    }),
            ),
        ], maxColumns: _variants.length > 1 ? 3 : 2),
        const SizedBox(height: 12),
        _fields(
          [
            _select<String>(
              '控制系统品牌',
              _controlBrand ?? 'default',
              _deviceBrands({'receiver', 'processor'}),
              disabled
                  ? null
                  : (value) => _edit(() {
                      _controlBrand = value == 'default' ? null : value;
                      for (final kind in ['receiver', 'processor']) {
                        _overrides.remove(kind);
                      }
                    }),
            ),
            _select<String>(
              '屏幕控制方式',
              _controlMode,
              controls,
              disabled ? null : (value) => _edit(() => _controlMode = value),
            ),
            _select<String>(
              '开关电源品牌',
              _powerBrand ?? 'default',
              _deviceBrands({'power'}),
              disabled
                  ? null
                  : (value) => _edit(() {
                      _powerBrand = value == 'default' ? null : value;
                      _overrides.remove('power');
                    }),
            ),
            _select<int>(
              '电源带载数量',
              _drawing?.power['modulesPerSupply'] as int? ?? _loadTier,
              {
                for (final value in {
                  4,
                  6,
                  8,
                  10,
                  if (_drawing?.power['modulesPerSupply'] case final int count)
                    count,
                })
                  value: '带 $value 张模组',
              },
              disabled || _drawing != null
                  ? null
                  : (value) => _edit(() => _loadTier = value),
            ),
            for (final kind in ['structure', 'cabinet', 'distribution'])
              _equipmentDropdown(kind, disabled),
            _accessoryField(disabled),
          ],
          minWidth: 108,
          maxColumns: 2,
        ),
      ],
    );
  }

  Widget _inspector() {
    final disabled = _working || _loading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading('可选及配套'),
        const SizedBox(height: 8),
        for (final (id, name, unit) in _serviceDefinitions)
          _serviceCard(id, name, unit),
        for (final item in _custom) _customCard(item, disabled: disabled),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FButton(
            variant: .outline,
            onPress: disabled ? null : () => _addCustom(),
            prefix: const Icon(TablerIcons.plus),
            child: const Text('添加自定义项'),
          ),
        ),
      ],
    );
  }

  static const _lineTitles = {
    'module': 'LED模组',
    'spares': '备品备件',
    'power': '开关电源',
    'processor': '视频处理器',
    'accessory:magnet': '专用磁铁',
    'accessory:ribbon': '成品排线',
    'accessory:network': '成品网线',
    'accessory:power5v': '5V电源线',
    'accessory:power220v': '220V三芯线',
  };

  static const _accessorySpecs = {
    'accessory:magnet': '模组磁吸安装',
    'accessory:ribbon': '连接模组与接收卡',
    'accessory:network': '接收卡之间串连',
    'accessory:power5v': '接收卡供电线',
    'accessory:power220v': '电源连接线',
  };

  static const _accessoryUnits = {
    'magnet': '套',
    'ribbon': '条',
    'network': '根',
    'power5v': '根',
    'power220v': '根',
  };

  List<_Json> _draftMaterials(_Json screen) {
    final accessoryDefaults = {
      for (final row in _rows(_defaults['accessories']))
        row['kind']: row['enabled'] == true,
    };
    return [
      {
        'lineKey': 'module',
        'sku': _sku,
        'unit': '张',
        'quantity': screen['modules'],
      },
      if (_defaults['spareBps'] != 0) {'lineKey': 'spares', 'unit': '张'},
      if (_powerBrand != '') {'lineKey': 'power', 'unit': '台'},
      for (final entry in _equipmentSkus.entries)
        {
          'lineKey': entry.key,
          'sku': entry.value,
          'itemId': _equipmentItemIds[entry.key],
        },
      if (_controlBrand != '') ...[
        {'lineKey': 'receiver', 'unit': '张'},
        {'lineKey': 'processor', 'unit': '台'},
      ],
      for (final entry in _accessoryUnits.entries)
        if (_accessories[entry.key] ??
            accessoryDefaults[entry.key] ??
            _catalog == null)
          {
            'lineKey': 'accessory:${entry.key}',
            'unit': entry.value,
            if (entry.key == 'magnet' || entry.key == 'ribbon')
              'quantity': screen['modules'],
          },
    ];
  }

  static String _decimal(num number, int precision) =>
      number.toStringAsFixed(precision).replaceFirst(RegExp(r'\.?0+$'), '');

  static String _date(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  QuoteReport _report({_Json? snapshot}) {
    final historical = snapshot != null;
    final saved = snapshot ?? _saved;
    final input = historical ? snapshot['input'] as _Json : _submitted;
    final result = historical ? snapshot['result'] as _Json : _result;
    final moduleSku = historical ? (input?['moduleSku']) : _sku;
    final module = historical ? null : _selectedModel;
    final contact = historical
        ? snapshot['contact']?.toString() ?? ''
        : _contact.text.trim();
    final phone = historical
        ? snapshot['phone']?.toString() ?? ''
        : _phone.text.trim();
    final screen = (result?['screen'] as _Json?) ?? _draftScreen();
    final deviceInfo = result?['equipment'] as _Json?;
    final power = deviceInfo?['power'] as _Json?;
    final bySku = <String, ({_Json item, _Json variant})>{
      for (final item in [
        ..._rows(_catalog?['models']),
        ..._rows(_catalog?['options']),
      ])
        for (final variant in _rows(item['variants']))
          variant['sku'] as String: (item: item, variant: variant),
    };
    final brandNames = {
      for (final row in _rows(_catalog?['brands'])) row['id']: row['name'],
    };
    final typeNames = {
      for (final row in _rows(_catalog?['types'])) row['id']: row['name'],
    };
    final canEdit =
        !historical && !_working && result?['priceVisibility'] == 'visible';
    final materials = <String, List<QuoteLine>>{
      '屏体部分': [],
      '控制部分': [],
      '辅材部分': [],
    };
    final extras = <String, QuoteLine>{};
    final rows = result == null
        ? _draftMaterials(screen)
        : _rows(result['items']);
    for (final row in rows) {
      final key = row['lineKey'] as String;
      final entry = bySku[row['sku'] ?? (key == 'module' ? moduleSku : null)];
      final item = entry?.item;
      final variant = entry?.variant;
      final spec = (variant?['spec'] as _Json?) ?? {};
      final brand = brandNames[item?['brandId']]?.toString() ?? '';
      final model = (item?['model'] ?? item?['name'])?.toString() ?? '';
      final sizeMm = spec['widthMm'] != null && spec['heightMm'] != null
          ? '${spec['widthMm']} × ${spec['heightMm']} mm'
          : null;
      final pixels = spec['widthPx'] != null && spec['heightPx'] != null
          ? '${spec['widthPx']} × ${spec['heightPx']}'
          : null;
      final widthMm = double.tryParse('${spec['widthMm']}');
      final widthPx = spec['widthPx'] as int?;
      final pitch = widthMm != null && widthPx != null && widthPx > 0
          ? _decimal(widthMm / widthPx, 2)
          : null;
      final mode =
          controls[input?['controlMode'] ?? (historical ? null : _controlMode)];
      final specs = switch (key) {
        'module' => [
          if (pitch != null) '点间距 $pitch mm',
          if (pixels != null) '分辨率 $pixels',
          if (pitch != null &&
              widthMm != null &&
              widthPx != null &&
              widthMm > 0)
            '像素密度 ${(1000000 * widthPx * widthPx / (widthMm * widthMm)).round()} 点/㎡',
          if (sizeMm != null) '尺寸 $sizeMm',
          if (typeNames[item?['typeId']] case final Object type) '使用环境 $type',
          if (spec['connector'] case final Object connector) '接口类型 $connector',
        ],
        'spares' => ['同批次模组'],
        'power' => [
          if (power?['ratedWatts'] case final Object watts) '电源总额定功率 $watts W',
          if (spec['watts'] case final Object watts) '单台功率 $watts W',
          if (spec['voltage'] case final Object voltage) '输出电压 $voltage V',
        ],
        'receiver' => [
          if (spec['connector'] case final Object connector) '接口类型 $connector',
          if (spec['maxPixels'] case final Object pixels) '最大带载 $pixels 像素',
        ],
        'processor' => [
          if (row['specification'] case final String specification
              when row['sku'] == null)
            specification,
          if (spec['maxPixels'] case final Object pixels) '最大带载 $pixels 像素',
          if (spec['ports'] case final Object ports) '网口数量 $ports',
          if (mode != null) '控制方式 $mode',
        ],
        _ => [
          if (_accessorySpecs[key] case final String description) description,
          if (row['specification'] case final String name when name.isNotEmpty)
            name,
        ],
      };
      if (variant?['name'] case final String variantName
          when variantName.isNotEmpty &&
              variantName != model &&
              !{
                'module',
                'spares',
                'power',
                'receiver',
                'processor',
              }.contains(key) &&
              !specs.contains(variantName)) {
        specs.add(variantName);
      }
      final line = (
        name:
            _lineTitles[key] ??
            (key == 'receiver'
                ? (mode == '同步' ? '同步接收卡' : '接收卡')
                : (row['name'] ?? equipmentNames[key] ?? key).toString()),
        product: key == 'spares'
            ? ''
            : [brand, model].where((value) => value.isNotEmpty).join('\n'),
        spec: specs.isEmpty
            ? (row['specification']?.toString() ?? '')
            : specs.join('\n'),
        quantity: row['quantity']?.toString() ?? '',
        unit: (row['unit'] ?? variant?['unit'])?.toString() ?? '',
        price: row['unitPriceFen'],
        amount: row['amountFen'],
        included: result != null,
        edit: canEdit ? () => unawaited(_override(row)) : null,
      );
      if (key.startsWith('custom:')) {
        extras[key] = line;
      } else {
        final section = key.startsWith('accessory:')
            ? '辅材部分'
            : {'receiver', 'processor'}.contains(key)
            ? '控制部分'
            : '屏体部分';
        materials[section]!.add(line);
      }
    }

    final options = <QuoteLine>[];
    final area = screen['areaM2'];
    final areaLabel = area is num ? _decimal(area, 8) : area?.toString();
    for (final (id, name, unit) in _serviceDefinitions) {
      final qty = historical ? '' : _services[id]![0].text.trim();
      options.add(
        extras.remove('custom:fixed-$id') ??
            (
              name: name,
              product: '',
              spec: _serviceNote(id),
              quantity: qty.isEmpty && id == 'service' ? areaLabel ?? '' : qty,
              unit: unit,
              price: null,
              amount: null,
              included: false,
              edit: null,
            ),
      );
    }
    for (final item in historical ? const <_Json>[] : _custom) {
      options.add(
        extras.remove("custom:${item['id']}") ??
            (
              name: item['name'] as String,
              product: '',
              spec: item['notes']?.toString() ?? '',
              quantity: item['quantityMode'] == 'screen_area'
                  ? areaLabel ?? ''
                  : item['quantity']?.toString() ?? '',
              unit: item['unit'] as String,
              price: null,
              amount: null,
              included: false,
              edit: null,
            ),
      );
    }
    options.addAll(extras.values);

    final width = double.tryParse('${screen['widthMm']}');
    final height = double.tryParse('${screen['heightMm']}');
    final days =
        result?['validityDays'] ??
        int.tryParse(_validity.text.trim()) ??
        _defaults['validityDays'] ??
        3;
    final savedAt = saved?['createdAt'];
    final date = savedAt is int
        ? DateTime.fromMillisecondsSinceEpoch(savedAt)
        : _generatedAt;
    final summary = result?['summary'] as _Json?;
    final bps = summary?['taxBps'];
    return QuoteReport(
      number: saved?['number']?.toString() ?? '—',
      facts: {
        '产品型号':
            (module?['model'] ??
                    module?['name'] ??
                    bySku[moduleSku]?.item['model'] ??
                    moduleSku)
                ?.toString() ??
            '—',
        '模组数量': screen['modules'] == null
            ? '—'
            : '${screen['cols']} × ${screen['rows']} = ${screen['modules']} 张',
        '显示尺寸': width == null || height == null
            ? '—'
            : '${_decimal(width / 1000, 9)} m × ${_decimal(height / 1000, 9)} m',
        '显示面积': areaLabel == null ? '—' : '$areaLabel ㎡',
        '总分辨率': screen['widthPx'] == null || screen['heightPx'] == null
            ? '—'
            : '${screen['widthPx']} × ${screen['heightPx']}',
      },
      materials: materials,
      options: options,
      tax: bps is int ? _percent(bps) : _tax.text,
      summary: summary,
      details: {
        '联系人': contact.isEmpty ? '—' : contact,
        '联系电话': phone.isEmpty ? '—' : phone,
        '报价日期': date == null ? '—' : _date(date),
        '有效期限': '$days 天',
      },
    );
  }

  Widget _missingPriceAction() {
    final result = _result;
    if (result?['priceVisibility'] != 'visible') {
      return const SizedBox.shrink();
    }
    final items = _rows(result?['items']);
    if (_missingPrices(items).isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: FButton(
        variant: .outline,
        onPress: _working ? null : () => _fillMissingPrices(items),
        prefix: const Icon(TablerIcons.pencil),
        child: const Text('填写缺少的单价'),
      ),
    );
  }

  Widget _toolbar() {
    final disabled = _working || _loading;
    final hasCatalog = _catalog != null;
    return WorkbenchBar(
      toolbar: WorkbenchToolbar.workspace,
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 8,
          children: [
            InlineControls(
              children: [
                if (CloudProjects.quoteChannel == 'demo')
                  FBadge(child: const Text('演示目录')),
                FButton(
                  mainAxisSize: MainAxisSize.min,
                  variant: .outline,
                  onPress: disabled || !hasCatalog ? null : _bringDrawing,
                  prefix: const Icon(TablerIcons.arrow_bar_to_right),
                  child: const Text('带入绘图'),
                ),
                if (_drawing != null)
                  FButton(
                    mainAxisSize: MainAxisSize.min,
                    variant: .ghost,
                    onPress: disabled
                        ? null
                        : () => _edit(() {
                            _drawing = null;
                            _matchModule();
                          }),
                    child: const Text('手输尺寸'),
                  ),
              ],
            ),
            InlineControls(
              children: [
                FButton(
                  mainAxisSize: MainAxisSize.min,
                  variant: .ghost,
                  onPress: disabled ? null : _loadCatalog,
                  prefix: const Icon(TablerIcons.refresh),
                  child: const Text('刷新目录'),
                ),
                if (_canSave)
                  FButton(
                    mainAxisSize: MainAxisSize.min,
                    variant: .outline,
                    onPress: disabled || _saved != null ? null : _save,
                    child: Text(_saved == null ? '保存报价' : '已保存'),
                  ),
                FButton(
                  mainAxisSize: MainAxisSize.min,
                  onPress: disabled || !hasCatalog ? null : _preview,
                  child: const Text('生成报价'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _quoteActions() {
    final imageReason = _exportBlockedReason();
    final excelReason = imageReason ??
        (switch ((_saved, _name.text.trim().isEmpty)) {
          (null, true) => '请填写文件名称，再点击「保存报价」。',
          (null, false) => '请先点击「保存报价」，再导出 Excel。',
          _ => null,
        });
    final receiverReason = _previewBlockedReason ??
        (_partitions.isEmpty ? '当前报价没有接收卡带载图，请检查控制系统设置。' : null);
    return WorkbenchExportBar(
      title: '导出报价',
      controls: _fields([
        _field('文件名称', _name, details: true),
        _field('联系人', _contact, details: true),
        _field('联系电话', _phone, details: true),
        _field(
          '报价有效期 / 天',
          _validity,
          hint: '默认 ${_defaults['validityDays'] ?? 3} 天',
        ),
        _rateSlider('税率', _tax, 25),
        _rateSlider('利润率', _markup, 100),
      ], minWidth: 136, maxColumns: 6),
      actions: [
        WorkbenchBarButton(
          '查看接收卡带载图',
          onPressed: receiverReason == null ? _showReceivers : null,
          disabledReason: receiverReason,
          icon: TablerIcons.layout_grid,
        ),
        WorkbenchBarButton(
          '导出 Excel',
          onPressed: excelReason == null ? _export : null,
          disabledReason: excelReason,
          icon: TablerIcons.download,
        ),
        WorkbenchBarButton(
          '导出图片',
          onPressed: imageReason == null ? _exportImage : null,
          disabledReason: imageReason,
          icon: TablerIcons.photo,
        ),
      ],
    );
  }

  Widget _paper() => RepaintBoundary(key: _reportKey, child: _report());

  Widget _scrollPaper({required bool desktop, Widget? before}) => LayoutBuilder(
    builder: (context, constraints) {
      final viewport = constraints.maxWidth;
      const margins = 24.0;
      final width = (viewport - margins).clamp(QuoteReport.minWidth, 1300.0);
      final overflow = width + margins > viewport;

      Widget horizontal(Widget content) => Scrollbar(
        controller: _horizontal,
        thumbVisibility: overflow,
        child: SingleChildScrollView(
          controller: _horizontal,
          primary: false,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: overflow ? width + margins : viewport,
            child: content,
          ),
        ),
      );

      Widget document() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _missingPriceAction(),
            SizedBox(width: width, child: _paper()),
          ],
        ),
      );

      if (desktop) {
        return horizontal(
          SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: document(),
          ),
        );
      }
      return SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [?before, horizontal(document())],
        ),
      );
    },
  );

  Widget _historyPanel() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 4,
    children: [
      const SectionHeading('报价表记录'),
      if (_historyFailed)
        FButton(
          variant: .outline,
          onPress: _loadHistory,
          child: const Text('重试加载记录'),
        )
      else if (_history.isEmpty)
        Text(
          _cloud.userId == null ? '登录后查看报价记录' : '暂无报价记录',
          style: context.theme.typography.body.sm.copyWith(
            color: context.theme.colors.mutedForeground,
          ),
        ),
      for (final record in _history)
        _QuoteHistoryRow(
          key: ValueKey(record['id']),
          name: record['name'] as String,
          date: _date(
            DateTime.fromMillisecondsSinceEpoch(record['createdAt'] as int),
          ),
          pinned: record['pinnedAt'] != null,
          onOpen: _working ? null : () => _openHistory(record),
          onPin: _working
              ? null
              : () => _changeHistory(
                  record,
                  record['pinnedAt'] == null ? 'pin' : 'unpin',
                ),
          onDelete: _working ? null : () => _changeHistory(record, 'delete'),
        ),
    ],
  );

  Widget _screenSettings() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 24,
    children: [if (_catalog != null) _form(), _historyPanel()],
  );

  Widget _quoteBody({required bool split}) => LayoutBuilder(
    builder: (context, constraints) {
      if (!split || constraints.maxWidth < 720) {
        return _scrollPaper(
          desktop: false,
          before: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (!split) ...[
                  const SectionHeading('屏体设置'),
                  _screenSettings(),
                ],
                _inspector(),
              ],
            ),
          ),
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ColoredBox(
              color: WorkbenchColors.of(context).viewport,
              child: _scrollPaper(desktop: true),
            ),
          ),
          WorkbenchSidebar(
            title: '报价设置',
            showTitle: false,
            width: (constraints.maxWidth * .26).clamp(280.0, 350.0),
            trailing: true,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: _inspector(),
          ),
        ],
      );
    },
  );

  Widget _quoteContent({required bool split}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _toolbar(),
      if (_loading || _working) const FProgress(),
      if (_notice case final notice?)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: Semantics(liveRegion: true, child: Text(notice)),
        ),
      Expanded(child: _quoteBody(split: split)),
      _quoteActions(),
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final split = WorkbenchSidebar.canSplit(constraints.maxWidth);
      final content = WorkbenchContent(child: _quoteContent(split: split));
      if (!split) return content;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkbenchSidebar(
            width: WorkbenchSidebar.widthFor(constraints.maxWidth),
            title: '屏体设置',
            child: _screenSettings(),
          ),
          Expanded(child: content),
        ],
      );
    },
  );
}

class _QuoteHistoryRow extends StatefulWidget {
  const _QuoteHistoryRow({
    super.key,
    required this.name,
    required this.date,
    required this.pinned,
    required this.onOpen,
    required this.onPin,
    required this.onDelete,
  });

  final String name;
  final String date;
  final bool pinned;
  final VoidCallback? onOpen;
  final VoidCallback? onPin;
  final VoidCallback? onDelete;

  @override
  State<_QuoteHistoryRow> createState() => _QuoteHistoryRowState();
}

class _QuoteHistoryRowState extends State<_QuoteHistoryRow> {
  bool _hovered = false;
  bool _focused = false;
  bool _showOnTouch = false;

  @override
  Widget build(BuildContext context) {
    final showActions = _hovered || _focused || _showOnTouch;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: Row(
          children: [
            Expanded(
              child: FButton(
                variant: .ghost,
                onPress: widget.onOpen,
                onLongPress: widget.onOpen == null
                    ? null
                    : () => setState(() => _showOnTouch = !_showOnTouch),
                builder: (
                  context,
                  style,
                  textStyle,
                  iconStyle,
                  progressStyle,
                  child,
                ) => Expanded(child: child!),
                child: Row(
                  spacing: 6,
                  children: [
                    if (widget.pinned)
                      const Icon(
                        TablerIcons.pinned_filled,
                        size: 14,
                        semanticLabel: '已置顶',
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            widget.date,
                            style: context.theme.typography.body.sm,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Visibility(
              visible: showActions,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              maintainInteractivity: false,
              child: Row(
                children: [
                  AppIconButton(
                    icon: widget.pinned
                        ? TablerIcons.pinned_off
                        : TablerIcons.pinned,
                    tooltip: widget.pinned ? '取消置顶' : '置顶',
                    onPress: widget.onPin,
                    size: .sm,
                    iconSize: 16,
                  ),
                  AppIconButton(
                    icon: TablerIcons.trash,
                    tooltip: '删除',
                    onPress: widget.onDelete,
                    size: .sm,
                    iconSize: 16,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
