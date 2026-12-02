import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/cloud_projects.dart';
import '../services/desktop.dart';
import '../theme.dart';

typedef _Json = Map<String, dynamic>;
typedef DrawingQuoteInput = ({_Json layout, _Json power, String? projectId});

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
    required this.openAccount,
    this.saveExcel = _saveExcel,
  });

  final bool active;
  final CloudProjects cloud;
  final DrawingQuoteInput Function() drawing;
  final Future<void> Function() openAccount;
  final Future<String?> Function(String name, Uint8List bytes) saveExcel;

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
  final _resultAnchor = GlobalKey();
  final _width = TextEditingController(text: '3.2');
  final _height = TextEditingController(text: '1.6');
  final _border = TextEditingController(text: '50');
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
  final _services = {
    for (final (id, _, _) in _serviceDefinitions)
      id: List.generate(3, (_) => TextEditingController()),
  };
  final _tax = TextEditingController(text: '0');
  final _spares = TextEditingController(text: '1');
  final _name = TextEditingController(text: 'LED 屏报价');
  final _contact = TextEditingController();
  final _phone = TextEditingController();
  final _overrides = <String, int>{};
  final _custom = <_Json>[];
  final _equipmentSkus = <String, String>{};
  final _equipmentChoices = <String, String>{};
  final _equipmentItemIds = <String, String>{};
  final _equipmentOptions = <String, List<_Json>>{};
  final _accessories = <String, bool>{};
  _Json? _catalog;
  _Json? _result;
  _Json? _submitted;
  _Json? _saved;
  _Json? _saveBody;
  String? _requestKey;
  String? _type;
  String? _brand;
  String? _model;
  String? _sku;
  String? _controlMode;
  String? _controlBrand;
  String? _powerBrand;
  int? _loadTier;
  List<_Json> _models = [];
  DrawingQuoteInput? _drawing;
  String? _drawingOwner;
  String? _resultOwner;
  String? _notice;
  bool _loading = false;
  bool _loadingModels = false;
  bool _working = false;
  bool _vertical = false;
  int _modelRequest = 0;
  int _revision = 0;

  CloudProjects get _cloud => widget.cloud;
  static List<_Json> _rows(Object? value) =>
      (value as List? ?? const []).cast<_Json>();
  _Json get _defaults => (_catalog?['defaults'] as _Json?) ?? {};
  _Json? get _selectedModel =>
      _models.where((row) => row['id'] == _model).firstOrNull;
  List<_Json> get _variants => _rows(_selectedModel?['variants']);

  @override
  void initState() {
    super.initState();
    if (widget.active) _scheduleLoad();
  }

  @override
  void didUpdateWidget(covariant QuoteScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      if (_resultOwner != _cloud.userId && _result != null) {
        _overrides.clear();
        _markup.clear();
        _invalidate();
      }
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
      _border,
      _markup,
      _tax,
      _validity,
      ..._services.values.expand((fields) => fields),
      _spares,
      _name,
      _contact,
      _phone,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  void _invalidate() {
    _revision++;
    _result = null;
    _submitted = null;
    _saved = null;
    _saveBody = null;
    _requestKey = null;
    _notice = null;
  }

  void _edit(VoidCallback change) => setState(() {
    change();
    _invalidate();
  });

  String _error(Object error) => switch (error) {
    CloudError(code: 'CATALOG_NOT_PUBLISHED') => '报价目录尚未发布。',
    CloudError(code: 'CATALOG_CHANGED' || 'PRICE_CHANGED') =>
      '目录或价格已更新，请刷新目录并重新生成。',
    CloudError(code: 'PRICE_FORBIDDEN') => '当前账号没有报价权限。',
    CloudError(code: 'DRAWING_MODULE_MISMATCH') => '所选规格与绘图模组尺寸不匹配。',
    CloudError(code: 'QUOTE_NOT_READY') => '报价还有待复核项目，无法保存。',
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
      final catalog = await _cloud.quoteJson('catalog');
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        final types = _rows(catalog['types']);
        if (!types.any((row) => row['id'] == _type))
          _type = _defaults['typeId'] as String?;
        final brands = _rows(catalog['brands']);
        if (!brands.any((row) => row['id'] == _brand)) _brand = null;
        _controlMode ??= _defaults['controlMode'] as String?;
        _loadTier ??= _defaults['loadTier'] as int?;
        if (previousCatalog != catalog['catalogVersion']) {
          _equipmentOptions.clear();
          _equipmentItemIds.clear();
          _equipmentSkus.clear();
          _equipmentChoices.clear();
          if (previousCatalog != null) _overrides.clear();
        }
        if (previousCatalog == null) {
          _tax.text = _percent(_defaults['taxBps'] as int? ?? 0);
          _spares.text = _percent(_defaults['spareBps'] as int? ?? 100);
        }
        _invalidate();
      });
      await _loadModels();
    } on Object catch (error) {
      if (mounted) setState(() => _notice = _error(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadModels() async {
    final type = _type;
    if (type == null) return;
    final request = ++_modelRequest;
    setState(() => _loadingModels = true);
    try {
      final response = await _cloud.quoteJson(
        'models',
        query: {'typeId': type, if (_brand != null) 'brandId': _brand!},
      );
      if (!mounted || request != _modelRequest) return;
      setState(() {
        _models = _rows(response['models']);
        _matchModule();
        _loadingModels = false;
      });
    } on Object catch (error) {
      if (mounted && request == _modelRequest)
        setState(() {
          _notice = _error(error);
          _loadingModels = false;
        });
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
      });
      if (_sku == null) {
        unawaited(_findDrawingType());
      }
    } on Object {
      setState(() => _notice = '请先修正绘图工具中的排布或电源参数。');
    }
  }

  Future<void> _findDrawingType() async {
    final revision = _revision;
    final drawing = _drawing;
    final request = ++_modelRequest;
    if (_catalog == null || drawing == null) return;
    setState(() => _loadingModels = true);
    try {
      for (final type in _rows(_catalog?['types'])) {
        final id = type['id'] as String;
        final value = await _cloud.quoteJson('models', query: {'typeId': id});
        if (!mounted || revision != _revision || request != _modelRequest)
          return;
        final models = _rows(value['models']);
        if (!models.any((row) => _rows(row['variants']).any(_matchesDrawing)))
          continue;
        setState(() {
          _brand = null;
          _type = id;
          _models = models;
          _matchModule();
        });
        return;
      }
      if (mounted && revision == _revision)
        setState(() => _notice = '目录没有匹配的模组。请选择规格，或使用手输尺寸。');
    } on Object catch (error) {
      if (mounted && revision == _revision)
        setState(() => _notice = _error(error));
    } finally {
      if (mounted && request == _modelRequest)
        setState(() => _loadingModels = false);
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

  _Json _input() {
    if (_sku == null) throw const FormatException('请选择模组规格。');
    return {
      'catalogVersion': _catalog?['catalogVersion'],
      'moduleSku': _sku,
      'layout':
          _drawing?.layout ??
          {
            'mode': 'target_size',
            'widthMm': _mm(_width.text),
            'heightMm': _mm(_height.text),
            'borderMm': _border.text.trim().isEmpty
                ? null
                : _border.text.trim(),
            'direction': _vertical ? 'vertical' : 'horizontal',
          },
      if (_drawing != null) 'drawingPower': _drawing!.power,
      if (_loadTier != null) 'loadTier': _loadTier,
      if (_controlMode != null) 'controlMode': _controlMode,
      'taxBps': _fixed(_tax.text, '税率', max: 2500),
      'spareBps': _fixed(_spares.text, '备品率', max: 10000),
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
      _resultOwner = owner;
      _submitted = input;
      _saved = null;
      _requestKey = null;
      _saveBody = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _resultAnchor.currentContext;
      if (mounted && widget.active && target != null && revision == _revision) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 220),
        );
      }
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
    if (!mounted || revision != _revision || owner != _cloud.userId) return;
    setState(() {
      _saved = response['quote'] as _Json;
      _notice = '报价已保存';
    });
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

  Future<void> _account() async {
    final previous = _cloud.userId;
    await widget.openAccount();
    if (!mounted || previous == _cloud.userId) return;
    _edit(() {
      _overrides.clear();
      _markup.clear();
    });
  }

  Future<void> _loadEquipment(String kind) async {
    if (_equipmentOptions.containsKey(kind)) return;
    final revision = _revision;
    final options = _rows(_catalog?['options'])
        .where((row) => row['kind'] == kind);
    final items = await Future.wait(
      options.map((item) async {
        final value = await _cloud.quoteJson('items/${item['id']}/variants');
        return _rows(value['variants'])
            .map((variant) => {...variant, 'itemName': item['name']});
      }),
    );
    if (!mounted || revision != _revision) return;
    _equipmentOptions[kind] = items.expand((row) => row).toList();
  }

  Future<void> _equipment(String kind) => _run((revision) async {
    await _loadEquipment(kind);
    if (!mounted || revision != _revision) return;
    final rows = _equipmentOptions[kind] ?? [];
    var mode =
        _equipmentChoices[kind] ??
        (['structure', 'cabinet', 'distribution'].contains(kind)
            ? 'own'
            : 'default');
    var sku = _equipmentSkus[kind];
    final change = await showDialog<({String mode, String? sku})>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(equipmentNames[kind]!),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _select<String>('供货方式', mode, const {
                  'default': '默认',
                  'specific': '指定',
                  'own': '自备',
                }, (value) => setLocal(() => mode = value!)),
                if (mode != 'default')
                  _select<String>('规格', sku, {
                    for (final row in rows)
                      row['sku'] as String:
                          '${row['itemName']} · ${row['name']}',
                  }, (value) => setLocal(() => sku = value)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: mode == 'specific' && sku == null
                  ? null
                  : () => Navigator.pop(context, (
                      mode: mode,
                      sku: mode == 'default' ? null : sku,
                    )),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || change == null) return;
    _edit(() {
      _equipmentChoices[kind] = change.mode;
      _overrides.remove(kind);
      if (change.sku case final value?) {
        _equipmentSkus[kind] = value;
      } else {
        _equipmentSkus.remove(kind);
      }
    });
  });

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
      final list = await _cloud.quoteJson('items/$item/variants');
      if (!mounted || revision != _revision) return;
      final variants = _rows(list['variants']);
      if (variants.isEmpty) throw const FormatException('这个型号暂无可选规格。');
      final sku = variants.length == 1
          ? variants.single['sku'] as String
          : await showDialog<String>(
              context: context,
              builder: (context) => SimpleDialog(
                title: Text(equipmentNames[kind]!),
                children: [
                  for (final row in variants)
                    SimpleDialogOption(
                      onPressed: () =>
                          Navigator.pop(context, row['sku'] as String),
                      child: Text(row['name'] as String),
                    ),
                ],
              ),
            );
      if (!mounted || sku == null) return;
      _edit(() {
        _equipmentItemIds[kind] = item;
        _equipmentSkus[kind] = sku;
        _equipmentChoices[kind] = 'specific';
        _overrides.remove(kind);
      });
    });
  }

  Widget _accessoryField(bool disabled) => Semantics(
    button: true,
    child: InkWell(
      onTap: disabled || _rows(_defaults['accessories']).isEmpty
          ? null
          : _accessoryMenu,
      borderRadius: BorderRadius.circular(7),
      child: InputDecorator(
        decoration: const InputDecoration(labelText: '配件耗材'),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(_accessorySelection()),
            const Icon(Icons.arrow_drop_down, size: 22),
          ],
        ),
      ),
    ),
  );

  Future<void> _override(_Json row) async {
    final key = row['lineKey'] as String;
    final input = TextEditingController(
      text: row['unitPriceFen'] == null ? '' : _money(row['unitPriceFen']),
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
    final missing = items
        .where((row) => row['unitPriceFen'] == null && row['quantity'] != null)
        .toList();
    final fields = <String, String>{};
    final form = GlobalKey<FormState>();
    int? price(String value) {
      try {
        return _fixed(value, '单价', max: 100000000000);
      } on FormatException {
        return null;
      }
    }

    final prices = await showDialog<Map<String, int>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('填写缺少的未税单价'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final row in missing)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TextFormField(
                        decoration: InputDecoration(
                          labelText: _lineName(row),
                          suffixText: '元 / ${row['unit']}',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (value) =>
                            fields[row['lineKey'] as String] = value.trim(),
                        validator: (value) =>
                            (value ?? '').trim().isEmpty ||
                                price(value!) != null
                            ? null
                            : '请输入有效单价',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              Navigator.pop(context, {
                for (final entry in fields.entries)
                  if (entry.value.isNotEmpty) entry.key: price(entry.value)!,
              });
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

  static String _lineName(_Json row) {
    final name = row['name'] as String;
    return row['lineKey'] == 'spares' ? '$name（备品）' : name;
  }

  Future<int?> _amountDialog(String title, TextEditingController input) =>
      showDialog<int>(
        context: context,
        builder: (dialog) {
          String? error;
          return StatefulBuilder(
            builder: (context, setLocal) => AlertDialog(
              title: Text(title),
              content: TextField(
                controller: input,
                autofocus: true,
                decoration: InputDecoration(labelText: '元', errorText: error),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, -1),
                  child: const Text('恢复目录价'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () {
                    try {
                      Navigator.pop(
                        dialog,
                        _fixed(input.text, '单价', max: 100000000000),
                      );
                    } on FormatException catch (e) {
                      setLocal(() => error = e.message.toString());
                    }
                  },
                  child: const Text('确定'),
                ),
              ],
            ),
          );
        },
      );

  Future<void> _addCustom([_Json? current]) async {
    final name = TextEditingController(text: current?['name'] as String? ?? '');
    final quantity = TextEditingController(
      text: current?['quantity'] as String? ?? '1',
    );
    final price = TextEditingController(
      text: current == null ? '' : _money(current['unitPriceFen']),
    );
    final notes = TextEditingController(
      text: current?['notes'] as String? ?? '',
    );
    var area = current?['quantityMode'] == 'screen_area';
    var unit = current?['unit'] as String? ?? '项';
    String? error;
    final result = await showDialog<_Json>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(current == null ? '添加配套' : '编辑配套'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: '名称'),
                ),
                CheckboxListTile(
                  value: area,
                  title: const Text('按显示面积计量'),
                  onChanged: (value) => setLocal(() => area = value!),
                ),
                if (!area)
                  TextField(
                    controller: quantity,
                    decoration: const InputDecoration(labelText: '数量'),
                  ),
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
                TextField(
                  controller: notes,
                  maxLength: 240,
                  decoration: const InputDecoration(
                    labelText: '备注',
                    counterText: '',
                  ),
                ),
                TextField(
                  controller: price,
                  decoration: InputDecoration(
                    labelText: '未税基价 / 元',
                    errorText: error,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  if (name.text.trim().isEmpty)
                    throw const FormatException('请输入名称。');
                  if (!area && _fixed(quantity.text, '数量') <= 0)
                    throw const FormatException('数量须大于零。');
                  Navigator.pop(dialog, <String, dynamic>{
                    'id': current?['id'] ?? CloudProject.newId(),
                    'name': name.text.trim(),
                    'notes': notes.text.trim(),
                    'quantity': quantity.text.trim(),
                    'quantityMode': area ? 'screen_area' : 'fixed',
                    'unit': area ? '㎡' : unit,
                    'unitPriceFen': _fixed(
                      price.text,
                      '未税基价',
                      max: 100000000000,
                    ),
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

  static String _money(Object? fen) {
    if (fen is! int) return '—';
    return '${fen ~/ 100}.${(fen % 100).toString().padLeft(2, '0')}';
  }

  Widget _field(
    String name,
    TextEditingController field, {
    bool details = false,
    String? hint,
  }) => TextField(
    controller: field,
    enabled: !_working,
    decoration: InputDecoration(labelText: name, hintText: hint),
    onChanged: (_) => details
        ? setState(() {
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
    ValueChanged<T?>? change,
  ) => InputDecorator(
    decoration: InputDecoration(labelText: label),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        value: options.containsKey(value) ? value : null,
        isExpanded: true,
        isDense: true,
        onChanged: change,
        items: [
          for (final entry in options.entries)
            DropdownMenuItem(
              value: entry.key,
              child: Text(entry.value, overflow: TextOverflow.ellipsis),
            ),
        ],
      ),
    ),
  );

  Widget _section(Widget child) => Material(
    color: kPanel,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: kBorder),
      borderRadius: BorderRadius.circular(12),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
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

  Widget _optionalSection(String title, Widget child) => _section(
    ExpansionTile(
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [child],
    ),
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
        'unitPriceFen': _fixed(amount, '$name单价', max: 100000000000),
        'notes': fields[2].text.trim(),
      });
    }
    return rows;
  }

  Widget _serviceRow(String id, String name, String unit) {
    final fields = _services[id]!;
    final label = Text(name, style: Theme.of(context).textTheme.titleSmall);
    final quantity = _field(
      '数量 / $unit',
      fields[0],
      hint: id == 'service' ? '留空用显示面积' : null,
    );
    final price = _field(id == 'service' ? '单价 / 元每㎡' : '单价 / 元', fields[1]);
    final notes = _field('备注', fields[2]);
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth < 740) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              label,
              const SizedBox(height: 6),
              _fields([quantity, price, notes], minWidth: 145, maxColumns: 3),
            ],
          );
        }
        return Row(
          children: [
            SizedBox(width: 100, child: label),
            Expanded(flex: 2, child: quantity),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: price),
            const SizedBox(width: 8),
            Expanded(flex: 5, child: notes),
          ],
        );
      },
    );
  }

  Widget _rateSlider(String label, TextEditingController field, double max) {
    final value = (double.tryParse(field.text) ?? 0).clamp(0.0, max).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label ${_percent((value * 100).round())}%'),
        Semantics(
          label: '$label百分比',
          child: Slider(
            value: value,
            max: max,
            divisions: max.toInt(),
            label: '${value.toStringAsFixed(0)}%',
            onChanged: _working
                ? null
                : (next) => _edit(() => field.text = next.toStringAsFixed(0)),
          ),
        ),
      ],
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

  Widget _screenMetrics() {
    Map<String, String> values = {};
    final spec =
        _variants.where((row) => row['sku'] == _sku).firstOrNull?['spec']
            as _Json?;
    if (spec != null) {
      final vertical = _drawing == null
          ? _vertical
          : _drawing!.layout['direction'] == 'vertical';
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
          String format(double number) =>
              number.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
          values = {
            '实际宽度': '${format(cols * mw / 1000000000)} m',
            '实际高度': '${format(rows * mh / 1000000000)} m',
            '显示面积':
                '${format((cols * mw / 1000000000) * (rows * mh / 1000000000))} ㎡',
            '模组数量': '${cols * rows} 张',
            if (pw != null && ph != null) '分辨率': '${cols * pw} × ${rows * ph}',
            if (pw != null && ph != null) '屏体总像素': '${cols * pw * rows * ph}',
          };
        }
      } on FormatException {
        /* Incomplete dimensions have no readout. */
      }
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: kInset,
        border: Border.all(color: kBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: _fields(
          [
            for (final name in ['实际宽度', '实际高度', '显示面积', '模组数量', '分辨率', '屏体总像素'])
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: Theme.of(context).textTheme.labelMedium),
                  const SizedBox(height: 4),
                  Text(
                    values[name] ?? '—',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
          ],
          minWidth: 125,
          maxColumns: 3,
        ),
      ),
    );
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

  Future<void> _accessoryMenu() => showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => AlertDialog(
        title: const Text('配件耗材'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final enabled in [true, false])
                  TextButton(
                    onPressed: () {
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
              CheckboxListTile(
                value: _accessories[row['kind']] ?? row['enabled'] as bool,
                title: Text(
                  accessoryNames[row['kind']] ?? row['kind'] as String,
                ),
                onChanged: (value) {
                  _edit(() {
                    final kind = row['kind'] as String;
                    _accessories[kind] = value!;
                    if (!value) _overrides.remove('accessory:$kind');
                  });
                  refresh(() {});
                },
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('完成'),
          ),
        ],
      ),
    ),
  );

  Widget _form() {
    final disabled = _working || _loading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _section(
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Text(
                      '屏体设置',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: disabled ? null : _bringDrawing,
                          icon: const Icon(Icons.input),
                          label: const Text('带入绘图'),
                        ),
                        if (_drawing != null)
                          TextButton(
                            onPressed: disabled
                                ? null
                                : () => _edit(() {
                                    _drawing = null;
                                    _matchModule();
                                  }),
                            child: const Text('手输尺寸'),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final types = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '产品类型',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final row in _rows(_catalog?['types']))
                              ChoiceChip(
                                label: Text(row['name'] as String),
                                selected: _type == row['id'],
                                onSelected: disabled
                                    ? null
                                    : (selected) {
                                        if (!selected) return;
                                        _edit(() {
                                          _type = row['id'] as String;
                                          _brand = null;
                                          _overrides.clear();
                                          _model = null;
                                          _sku = null;
                                          _models = [];
                                        });
                                        unawaited(_loadModels());
                                      },
                              ),
                          ],
                        ),
                      ],
                    );
                    final dimensions = _drawing == null
                        ? _fields(
                            [
                              _field('输入宽度（米）', _width),
                              _field('输入高度（米）', _height),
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
                        children: [
                          types,
                          const SizedBox(height: 12),
                          dimensions,
                        ],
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
                              _models = [];
                            });
                            unawaited(_loadModels());
                          },
                  ),
                  _select<String>(
                    '模组型号',
                    _model,
                    {
                      for (final row in _models)
                        row['id'] as String: '${row['name']} · ${row['model']}',
                    },
                    disabled || _loadingModels
                        ? null
                        : (value) => _edit(() {
                            _model = value;
                            _overrides.clear();
                            _sku =
                                _variants
                                        .where(_matchesDrawing)
                                        .firstOrNull?['sku']
                                    as String?;
                          }),
                  ),
                  if (_variants.length > 1)
                    _select<String>(
                      '模组规格',
                      _sku,
                      {
                        for (final row in _variants)
                          row['sku'] as String: row['name'] as String,
                      },
                      disabled || _loadingModels
                          ? null
                          : (value) => _edit(() {
                              _sku = value;
                              _overrides.clear();
                            }),
                    ),
                ], maxColumns: _variants.length > 1 ? 3 : 2),
                const SizedBox(height: 12),
                _screenMetrics(),
                const SizedBox(height: 12),
                _fields([
                  _select<String>(
                    '控制系统品牌',
                    _controlBrand ?? 'default',
                    _deviceBrands({'receiver', 'processor'}),
                    disabled
                        ? null
                        : (value) => _edit(() {
                            _controlBrand = value == 'default' ? null : value;
                            for (final kind in ['receiver', 'processor']) {
                              _equipmentSkus.remove(kind);
                              _overrides.remove(kind);
                              _equipmentChoices.remove(kind);
                            }
                          }),
                  ),
                  _select<String>(
                    '屏幕控制方式',
                    _controlMode,
                    controls,
                    disabled
                        ? null
                        : (value) => _edit(() => _controlMode = value),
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
                            _equipmentChoices.remove('power');
                            _equipmentSkus.remove('power');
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
                        if (_drawing?.power['modulesPerSupply']
                            case final int count)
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
                ]),
                if (_drawing == null) ...[
                  const SizedBox(height: 12),
                  _fields([
                    _field('包边 / mm', _border),
                    SwitchListTile(
                      value: _vertical,
                      title: const Text('模组竖装'),
                      onChanged: disabled
                          ? null
                          : (value) => _edit(() => _vertical = value),
                    ),
                  ], maxColumns: 4),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _optionalSection(
          '设备规格',
          _fields([
            for (final kind in ['power', 'receiver', 'processor'])
              ListTile(
                title: Text(equipmentNames[kind]!),
                subtitle: _equipmentSkus[kind] == null
                    ? null
                    : Text(_equipmentSkus[kind]!),
                trailing: const Icon(Icons.chevron_right),
                onTap: disabled ? null : () => _equipment(kind),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        _optionalSection(
          '可选及配套',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (id, name, unit) in _serviceDefinitions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _serviceRow(id, name, unit),
                ),
              for (final item in _custom)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item['name'] as String),
                  onTap: disabled ? null : () => _addCustom(item),
                  trailing: IconButton(
                    tooltip: '移除 ${item['name']}',
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: disabled
                        ? null
                        : () => _edit(() {
                            _custom.remove(item);
                            _overrides.remove('custom:${item['id']}');
                          }),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: disabled ? null : () => _addCustom(),
                icon: const Icon(Icons.add),
                label: const Text('添加自定义项'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _optionalSection(
          '信息与税率',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _fields([
                _field('文件名称', _name, details: true),
                _field('联系人', _contact, details: true),
                _field('联系电话', _phone, details: true),
                _field(
                  '报价有效期 / 天',
                  _validity,
                  hint: '默认 ${_defaults['validityDays'] ?? 3} 天',
                ),
              ]),
              const SizedBox(height: 12),
              _fields([
                _rateSlider('税率', _tax, 25),
                _rateSlider('利润率', _markup, 100),
              ], maxColumns: 2),
              _fields([_field('备品率 / %', _spares)]),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: disabled || _loadingModels ? null : _preview,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
          child: const Text('生成报价'),
        ),
      ],
    );
  }

  Widget _output() {
    final result = _result;
    if (result == null) return const SizedBox.shrink();
    final screen = result['screen'] as _Json;
    final equipment = result['equipment'] as _Json;
    final control = equipment['control'] as _Json;
    final power = equipment['power'] as _Json;
    final visible = result['priceVisibility'] == 'visible';
    final summary = result['summary'] as _Json?;
    final items = _rows(result['items']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${screen['widthMm']} × ${screen['heightMm']} mm',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Text(
          '${screen['cols']} 列 × ${screen['rows']} 行 · ${screen['modules']} 张 · ${screen['areaM2']} ㎡ · ${screen['widthPx']} × ${screen['heightPx']} px',
        ),
        const SizedBox(height: 8),
        Text(
          '电源 ${power['quantity'] ?? '待复核'} · 接收卡 ${control['receiverCount'] ?? '待复核'} · 网口 ${(control['ports'] as List?)?.length ?? '待复核'}',
        ),
        if ((result['issues'] as List).isNotEmpty)
          for (final issue in _rows(result['issues']))
            Text(
              '${_issueLabel(issue['code'])} · ${_fieldLabel(issue['field'])}',
            ),
        if (visible &&
            items.any(
              (row) => row['unitPriceFen'] == null && row['quantity'] != null,
            ))
          OutlinedButton.icon(
            onPressed: _working ? null : () => _fillMissingPrices(items),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('填写缺少的单价'),
          ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: DataTable(
                columns: [
                  const DataColumn(label: Text('品项')),
                  const DataColumn(label: Text('数量'), numeric: true),
                  if (visible) ...[
                    const DataColumn(label: Text('未税单价 / 元'), numeric: true),
                    const DataColumn(label: Text('小计 / 元'), numeric: true),
                  ],
                ],
                rows: [
                  for (final row in items)
                    DataRow(
                      cells: [
                        DataCell(
                          Text(
                            '${_lineName(row)} ${row['specification'] ?? ''}',
                          ),
                          onTap: _working || row['group'] != 'custom'
                              ? null
                              : () {
                                  final item = _custom
                                      .where(
                                        (item) =>
                                            'custom:${item['id']}' ==
                                            row['lineKey'],
                                      )
                                      .firstOrNull;
                                  if (item != null) unawaited(_addCustom(item));
                                },
                        ),
                        DataCell(
                          Text('${row['quantity'] ?? '待确认'} ${row['unit']}'),
                        ),
                        if (visible) ...[
                          DataCell(
                            Text(_money(row['unitPriceFen'])),
                            showEditIcon: true,
                            onTap: _working ? null : () => _override(row),
                          ),
                          DataCell(Text(_money(row['amountFen']))),
                        ],
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (summary != null) ...[
          Text(
            '未税 ¥${_money(summary['subtotalFen'])} · 税额 ¥${_money(summary['taxFen'])}',
          ),
          Text(
            '含税合计 ¥${_money(summary['totalFen'])}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text('含税均价 ¥${_money(summary['averageFenPerM2'])} / ㎡'),
        ] else
          Text(
            !visible
                ? '当前账号无价格权限'
                : result['status'] == 'needs_review'
                ? '待复核'
                : '待询价',
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed:
                  _working || result['status'] != 'priced' || _saved != null
                  ? null
                  : _save,
              child: const Text('保存报价'),
            ),
            OutlinedButton.icon(
              onPressed: _working || _saved == null ? null : _export,
              icon: const Icon(Icons.download),
              label: const Text('导出 Excel'),
            ),
          ],
        ),
        if (_saved != null)
          Text('${_saved!['number']} · 有效期至 ${_saved!['validUntil']}'),
      ],
    );
  }

  static String _issueLabel(Object? code) => switch (code) {
    'MISSING_PRICE' => '缺少价格',
    'ACCESSORY_QUANTITY_UNKNOWN' => '辅材数量待确认',
    'NO_COMPATIBLE_DEVICE' => '找不到兼容设备',
    'DRAWING_POWER_SPEC_MISMATCH' => '绘图电源参数与目录不一致',
    'CAPACITY_EXCEEDED' => '设备容量不足',
    'MISSING_BORDER' => '缺少包边尺寸',
    _ => '需要复核',
  };

  static String _fieldLabel(Object? field) {
    final name = field?.toString() ?? '';
    return equipmentNames[name] ??
        accessoryNames[name.replaceFirst('accessory:', '')] ??
        const {'module': '模组', 'spares': '备品', 'control': '控制系统'}[name] ??
        name;
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            if (CloudProjects.quoteChannel == 'demo')
              const Chip(label: Text('演示目录')),
            const Spacer(),
            TextButton.icon(
              onPressed: _working || _loading ? null : _loadCatalog,
              icon: const Icon(Icons.refresh),
              label: const Text('刷新目录'),
            ),
            OutlinedButton.icon(
              onPressed: _working ? null : _account,
              icon: const Icon(Icons.person_outline),
              label: Text(_cloud.username ?? '账号'),
            ),
          ],
        ),
      ),
      if (_loading || _loadingModels || _working)
        const LinearProgressIndicator(),
      if (_notice case final notice?)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
          child: Semantics(liveRegion: true, child: Text(notice)),
        ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_catalog != null) _form(),
                  if (_result != null) ...[
                    const SizedBox(height: 20),
                    _section(
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: KeyedSubtree(
                          key: _resultAnchor,
                          child: _output(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
