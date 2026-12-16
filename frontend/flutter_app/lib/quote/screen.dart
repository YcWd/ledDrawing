import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';

import '../theme.dart';
import '../widgets/controls.dart';
import '../widgets/record_list.dart';
import '../widgets/workbench.dart';

import '../cloud/export_pass.dart';
import '../services/cloud_projects.dart';
import '../services/desktop.dart';
import '../services/record_storage.dart';
import 'calculation.dart';
import 'custom_catalog.dart';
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
    this.customCatalog = const CustomQuoteCatalog(),
    this.saveExcel = _saveExcel,
    this.savePng = _savePng,
  });

  final bool active;
  final CloudProjects cloud;
  final CustomQuoteCatalog customCatalog;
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
  static const _defaultWidth = '3.2';
  static const _defaultHeight = '1.6';
  final _reportKey = GlobalKey();
  final _screenSettingsKey = GlobalKey();
  final _horizontal = ScrollController();
  DateTime? _generatedAt;
  DateTime? _quoteDate;
  bool _renderingImage = false;
  final _width = TextEditingController(text: _defaultWidth);
  final _height = TextEditingController(text: _defaultHeight);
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
  static const _defaultTitle = 'LED显示屏报价表';
  final _name = TextEditingController(text: _defaultTitle);
  final _contact = TextEditingController();
  final _phone = TextEditingController();
  final _overrides = <String, int>{};
  final _custom = <_Json>[];
  static final _fixedServiceIds = {
    for (final (id, _, _) in _serviceDefinitions) 'fixed-$id',
  };
  final _insertedOptions = <String>{..._fixedServiceIds};
  bool _optionalServicesEnabled = true;
  final _equipmentSkus = <String, String>{};
  final _equipmentChoices = <String, String>{};
  final _equipmentItemIds = <String, String>{};
  final _accessories = <String, bool>{};
  _Json? _publishedCatalog;
  var _savedCustomCatalog = const CustomQuoteCatalog();
  CustomQuoteCatalog get _customCatalog =>
      widget.customCatalog.including(_savedCustomCatalog);
  _Json? get _catalog {
    final published = _publishedCatalog;
    return published == null ? null : _customCatalog.merge(published);
  }

  _Json? _result;
  String? _calculationHash;
  ({String inputHash, int totalFen})? _staleQuote;
  _Json? _submitted;
  _Json? _saved;
  _Json? _saveBody;
  ({String id, String? revision})? _editingQuote;
  List<_Json> _history = [];
  String? _selectedHistoryId;
  bool _newQuoteSelected = false;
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
  bool _loading = false;
  bool _refreshingCatalog = false;
  int _catalogRequest = 0;
  String? _catalogRequestOwner;
  bool _working = false;
  bool _attemptedSessionRestore = false;
  bool _formEdited = false;
  int _revision = 0;

  CloudProjects get _cloud => widget.cloud;
  late final _exportPass = ExportPass(_cloud);
  final _exportDraft = ExportDraft();

  String _exportRecordId(String owner) =>
      _saved?['id'] as String? ??
      _editingQuote?.id ??
      _exportDraft.idFor(owner);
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
    if (widget.customCatalog != oldWidget.customCatalog) {
      _reconcileCustomCatalog(oldWidget.customCatalog);
    }
    if (widget.active && (ownerChanged || !oldWidget.active)) {
      _scheduleHistory();
      _scheduleLoad();
    }
  }

  void _reconcileCustomCatalog(CustomQuoteCatalog previous) {
    if (_publishedCatalog == null) return;
    bool missing(String? id, Iterable<Object?> ids) =>
        id != null && id.startsWith('local-') && !ids.contains(id);

    final previousSelection = previous
        .including(_savedCustomCatalog)
        .forSelection(_sku, _controlBrand, _powerBrand);
    final currentSelection = _customCatalog.forSelection(
      _sku,
      _controlBrand,
      _powerBrand,
    );
    var changed =
        quoteCalculationHash({'selection': previousSelection}) !=
        quoteCalculationHash({'selection': currentSelection});
    if (missing(_brand, _moduleBrands().keys)) {
      _brand = null;
      changed = true;
    }
    if (missing(_sku, _variants.map((variant) => variant['sku']))) {
      _model = null;
      _sku = null;
      _overrides.remove('module');
      _overrides.remove('spares');
      _matchModule();
      changed = true;
    }
    if (missing(_controlBrand, _deviceBrands({'receiver', 'processor'}).keys)) {
      _controlBrand = null;
      _overrides.remove('receiver');
      _overrides.remove('processor');
      changed = true;
    }
    if (missing(_powerBrand, _deviceBrands({'power'}).keys)) {
      _powerBrand = null;
      _overrides.remove('power');
      changed = true;
    }
    if (_editingQuote == null &&
        previous.loadTiers.contains(_loadTier) &&
        !widget.customCatalog.loadTiers.contains(_loadTier)) {
      _loadTier = _defaults['loadTier'] as int?;
      changed = true;
    }
    if (changed) _invalidate();
  }

  void _scheduleLoad() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      unawaited(_restoreQuoteSession());
      unawaited(_loadCatalog(background: true));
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
    _calculationHash = null;
    _generatedAt = null;
    _submitted = null;
    _saved = null;
    _saveBody = null;
    _requestKey = null;
  }

  void _edit(VoidCallback change) => setState(() {
    change();
    _formEdited = true;
    _invalidate();
  });

  String _error(Object error) => switch (error) {
    QuoteCalculationError(:final code) => _error(CloudError(400, code)),
    CloudError(code: 'CALCULATION_UNAVAILABLE') => '目录暂不支持本地计算，请稍后刷新。',
    CloudError(code: 'AMOUNT_LIMIT_EXCEEDED') => '报价金额超出计算范围，请检查数量和单价。',
    CloudError(code: 'QUOTE_NUMBER_LIMIT') => '该报价日期的 999 个编号已用完。',
    CloudError(code: 'INVALID_CUSTOM_CATALOG') => '自定义品牌或设备规格无法用于当前报价目录。',
    CloudError(code: 'CATALOG_NOT_PUBLISHED') => '报价目录尚未发布。',
    CloudError(code: 'CATALOG_CHANGED' || 'PRICE_CHANGED') =>
      '目录或价格已更新，请刷新目录并重新生成。',
    CloudError(code: 'ENTITLEMENT_REQUIRED') => '导出权益已到期，请重新开通。',
    CloudError(code: 'PRICE_FORBIDDEN') => '当前账号没有报价权限。',
    CloudError(code: 'DRAWING_MODULE_MISMATCH') => '所选规格与绘图模组尺寸不匹配。',
    CloudError(code: 'QUOTE_NOT_FOUND') => '报价记录已不存在，请重新选择记录。',
    CloudError(code: 'QUOTE_ID_TAKEN') => '这份报价已保存，请从报价记录中打开后继续。',
    CloudError(code: 'QUOTE_VERSION_CONFLICT') => '报价已在别处更新，请重新打开记录后编辑。',
    CloudError(code: 'INVALID_QUOTE_DATE') => '请选择有效的报价日期。',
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

  void _showNotice(String message, {bool error = false}) {
    showFToast(
      context: context,
      title: Text(message),
      variant: error ? .destructive : .primary,
      alignment: FToastAlignment.topRight,
      duration: const Duration(seconds: 5),
      suffixBuilder: (context, entry) => AppIconButton(
        icon: TablerIcons.x,
        tooltip: '关闭提示',
        onPress: entry.dismiss,
        size: .sm,
        iconSize: 16,
      ),
    );
  }

  static bool _samePricing(_Json? a, _Json? b) =>
      a?['visible'] == b?['visible'] &&
      mapEquals(a?['prices'] as _Json?, b?['prices'] as _Json?);

  static bool _supportsCalculation(_Json? catalog) =>
      catalog?['models'] is List &&
      catalog?['calculation'] is _Json &&
      (catalog!['calculation'] as _Json)['schema'] == 1;

  void _installCatalog(_Json catalog) {
    final previous = _publishedCatalog;
    final previousCatalog = previous?['catalogVersion'];
    final catalogChanged = previousCatalog != catalog['catalogVersion'];
    final oldCalculation = previous?['calculation'] as _Json?;
    final calculation = catalog['calculation'] as _Json;
    final pricingChanged = ['publicPricing', 'accountPricing'].any(
      (key) => !_samePricing(
        oldCalculation?[key] as _Json?,
        calculation[key] as _Json?,
      ),
    );
    setState(() {
      _publishedCatalog = catalog;
      _loading = false;
      final types = _rows(catalog['types']);
      if (!types.any((row) => row['id'] == _type)) {
        _type = _defaults['typeId'] as String?;
      }
      if (!_moduleBrands().containsKey(_brand)) _brand = null;
      _controlMode ??= _defaults['controlMode'] as String?;
      _loadTier ??= _defaults['loadTier'] as int?;
      if (catalogChanged) {
        _equipmentItemIds.clear();
        _equipmentSkus.clear();
        _equipmentChoices.clear();
        if (previousCatalog != null) _overrides.clear();
      }
      if (previousCatalog == null) {
        _tax.text = _percent(_defaults['taxBps'] as int? ?? 0);
      }
      _matchModule();
      if (previous?['releaseVersion'] != catalog['releaseVersion'] ||
          pricingChanged) {
        _invalidate();
      }
    });
  }

  static _Json _publicCatalog(_Json catalog) => {
    ...catalog,
    'calculation': {...catalog['calculation'] as _Json}
      ..remove('accountPricing'),
  };

  Future<void> _loadCatalog({bool background = false}) async {
    final owner = _cloud.userId;
    if (_refreshingCatalog && _catalogRequestOwner == owner) return;
    final request = ++_catalogRequest;
    _catalogRequestOwner = owner;
    setState(() {
      _refreshingCatalog = true;
      _loading = _publishedCatalog == null;
    });
    bool current() =>
        mounted && request == _catalogRequest && owner == _cloud.userId;
    final storage = RecordStorage(
      'public',
      'quote-catalog-${CloudProjects.quoteChannel}',
    );
    final ownerStorage = owner == null ? null : _quoteStorage(owner);
    try {
      if (background) {
        final cached = await storage.read('catalog');
        final cachedAccess = await ownerStorage?.read('public-pricing');
        if (!current()) return;
        final available = _publishedCatalog ?? cached;
        if (_supportsCalculation(available)) {
          final data = available!['calculation'] as _Json;
          if (data['accountPricing'] == null &&
              cachedAccess?['releaseVersion'] == available['releaseVersion'] &&
              _samePricing(
                cachedAccess?['publicPricing'] as _Json?,
                data['publicPricing'] as _Json?,
              )) {
            _installCatalog({
              ...available,
              'calculation': {...data, 'accountPricing': data['publicPricing']},
            });
          } else if (_publishedCatalog == null) {
            _installCatalog(available);
          }
        }
      }
      final catalog = await _cloud.quoteJson(
        'catalog',
        query: {'include': 'variants', 'calculation': '1'},
        requireSession: owner != null,
      );
      if (!current()) return;
      if (!_supportsCalculation(catalog)) {
        throw const QuoteCalculationError('CALCULATION_UNAVAILABLE');
      }
      _installCatalog(catalog);
      unawaited(storage.write('catalog', _publicCatalog(catalog)));
      if (ownerStorage != null) {
        final data = catalog['calculation'] as _Json;
        final publicPricing = data['publicPricing'] as _Json;
        unawaited(
          ownerStorage.write(
            'public-pricing',
            _samePricing(data['accountPricing'] as _Json?, publicPricing)
                ? {
                    'releaseVersion': catalog['releaseVersion'],
                    'publicPricing': publicPricing,
                  }
                : {},
          ),
        );
      }
    } on Object catch (error) {
      if (current() && (!background || _publishedCatalog == null)) {
        _showNotice(_error(error), error: true);
      }
    } finally {
      if (mounted && request == _catalogRequest) {
        setState(() {
          _refreshingCatalog = false;
          _loading = false;
        });
      }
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
        _showNotice('目录没有匹配的模组。请选择规格，或使用手输尺寸。');
      }
    } on Object {
      _showNotice('请先修正绘图工具中的排布或电源参数。', error: true);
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
    final customItems = [
      if (_optionalServicesEnabled) ...[
        ..._serviceInput(),
        for (final row in _custom)
          if (_insertedOptions.contains(row['id'])) Map.of(row),
      ],
    ];
    final customLineKeys = {
      for (final row in customItems) "custom:${row['id']}",
    };
    final customCatalog = _customCatalog.forSelection(
      _sku,
      _controlBrand,
      _powerBrand,
    );
    return {
      'customCatalog': ?customCatalog,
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
      if (_validity.text.trim().isNotEmpty)
        'validityDays': _validityDays(_validity.text),
      'customItems': customItems,
      'optionalServicesEnabled': _optionalServicesEnabled,
      'optionalServiceIds': [
        for (final (id, _, _) in _serviceDefinitions)
          if (_optionalServicesEnabled &&
              _insertedOptions.contains('fixed-$id'))
            id,
      ],
      'overrides': {
        for (final entry in _overrides.entries)
          if (!entry.key.startsWith('custom:') ||
              customLineKeys.contains(entry.key))
            entry.key: entry.value,
      },
    };
  }

  Future<void> _run(Future<void> Function(int revision) operation) async {
    if (_working) return;
    final revision = _revision;
    setState(() => _working = true);
    try {
      await operation(revision);
    } on Object catch (error) {
      if (mounted && revision == _revision)
        _showNotice(_error(error), error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _newQuote() async {
    if (_working || _loading) return;
    if (_saved == null && (_formEdited || _result != null)) {
      final owner = _cloud.userId;
      final confirmed = await showAppDialog<bool>(
        context: context,
        builder: (dialog) => AppDialog(
          title: const Text('新建报价单？'),
          content: const Text('当前报价单中未保存的改动将丢失。'),
          actions: [
            FButton(
              variant: .outline,
              onPress: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FButton(
              variant: .destructive,
              onPress: () => Navigator.pop(dialog, true),
              child: const Text('新建'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || owner != _cloud.userId) return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _editingQuote = null;
      _savedCustomCatalog = const CustomQuoteCatalog();
      _selectedHistoryId = null;
      _newQuoteSelected = true;
      _exportDraft.reset();
      _drawing = null;
      _drawingOwner = null;
      _resultOwner = null;
      _quoteDate = null;
      _formEdited = false;
      _width.text = _defaultWidth;
      _height.text = _defaultHeight;
      _name.text = _defaultTitle;
      _contact.clear();
      _phone.clear();
      _tax.text = _percent(_defaults['taxBps'] as int? ?? 0);
      _markup.clear();
      _validity.clear();
      for (final field in _services.values.expand((fields) => fields)) {
        field.clear();
      }
      _custom.clear();
      _insertedOptions
        ..clear()
        ..addAll(_fixedServiceIds);
      _optionalServicesEnabled = true;
      _overrides.clear();
      _equipmentItemIds.clear();
      _equipmentSkus.clear();
      _equipmentChoices.clear();
      _accessories.clear();
      _type = _defaults['typeId'] as String?;
      _brand = null;
      _model = null;
      _sku = null;
      _controlMode = _defaults['controlMode'] as String?;
      _controlBrand = null;
      _powerBrand = null;
      _loadTier = _defaults['loadTier'] as int?;
      _matchModule();
      _invalidate();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_screenSettingsKey.currentContext case final settings?) {
        unawaited(
          Scrollable.ensureVisible(
            settings,
            duration: workbenchMotionDuration(settings),
            curve: workbenchTransitionCurve,
          ),
        );
      }
    });
  }

  void _scheduleHistory() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.active) unawaited(_loadHistory(force: false));
    });
  }

  _Json? _localQuoteDraft;
  bool _refreshingHistory = false;

  RecordStorage _quoteStorage(String owner) =>
      RecordStorage(owner, 'quote-${CloudProjects.quoteChannel}');

  Future<void> _retryQuoteDraft() => _run((_) async {
    final owner = _cloud.userId;
    final draft = _localQuoteDraft;
    if (owner == null || draft == null) return;
    try {
      await _cloud.quoteJson(
        draft['path'] as String,
        body: draft['body'] as _Json,
        requireSession: true,
        idempotencyKey: draft['key'] as String,
      );
    } on CloudError catch (error) {
      if (_isStaleDraft(error)) await _clearQuoteDraft(owner);
      rethrow;
    }
    await _clearQuoteDraft(owner);
    if (!mounted || owner != _cloud.userId) return;
    _showNotice('报价已保存');
    await _loadHistory();
  });

  Future<void> _loadHistory({bool force = true}) async {
    final owner = _cloud.userId;
    if (owner == null || (!force && _refreshingHistory)) return;
    _refreshingHistory = true;
    final request = ++_historyRequest;
    final storage = RecordStorage(owner, 'quote-${CloudProjects.quoteChannel}');
    bool current() =>
        mounted && owner == _cloud.userId && request == _historyRequest;
    void show(List<_Json> history) {
      if (!current()) return;
      setState(() {
        if (!_newQuoteSelected &&
            !history.any((row) => row['id'] == _selectedHistoryId)) {
          _selectedHistoryId = history.firstOrNull?['id'] as String?;
        }
        _history = history;
        _historyFailed = false;
      });
    }

    try {
      if (!force) {
        final cache = await storage.read('history');
        final draft = await storage.read('draft');
        if (!current()) return;
        if (draft?.isNotEmpty == true) setState(() => _localQuoteDraft = draft);
        if (cache != null && _history.isEmpty) show(_rows(cache['rows']));
        if (RecordStorage.fresh(cache)) return;
      }
      final data = await _cloud.quoteJson('quotes', requireSession: true);
      if (!current()) return;
      final history = _rows(data['quotes']);
      show(history);
      unawaited(_cacheHistory(owner));
    } on Exception {
      if (current()) setState(() => _historyFailed = _history.isEmpty);
    } finally {
      if (request == _historyRequest) _refreshingHistory = false;
    }
  }

  Future<void> _cacheHistory(String owner) =>
      RecordStorage(owner, 'quote-${CloudProjects.quoteChannel}').write(
        'history',
        {
          'time': DateTime.now().millisecondsSinceEpoch,
          'rows': [..._history],
        },
      );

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
    setState(() {
      _newQuoteSelected = false;
      _selectedHistoryId = record['id'] as String;
    });
    var exportingHistory = false;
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
              if (exportingHistory || owner != _cloud.userId) return;
              exportingHistory = true;
              try {
                final id = snapshot['id'] as String;
                if (!await _exportPass.authorize(
                  dialog,
                  type: PassRecordType.quote,
                  recordId: (_) => id,
                  isCurrent: () => dialog.mounted && owner == _cloud.userId,
                  action: '导出 Excel',
                  scope: '导出图片和 Excel',
                )) {
                  return;
                }
                final bytes = await _cloud.exportQuote(id);
                if (!dialog.mounted || owner != _cloud.userId) return;
                final path = await widget.saveExcel(
                  _quoteFileName(snapshot['name'] as String),
                  bytes,
                );
                if (mounted && dialog.mounted && path != null) {
                  _showNotice('Excel 已导出');
                }
              } on Object catch (error) {
                if (mounted && dialog.mounted) {
                  _showNotice(_error(error), error: true);
                }
              } finally {
                exportingHistory = false;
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
    final savedCatalog = CustomQuoteCatalog(
      (input['customCatalog'] as _Json?) ?? {},
    );
    final editCatalog = widget.customCatalog
        .including(savedCatalog)
        .merge(_publishedCatalog!);
    final model = _rows(editCatalog['models'])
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
      for (final item in _rows(editCatalog['options']))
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
      _savedCustomCatalog = savedCatalog;
      _exportDraft.reset();
      _editingQuote = (
        id: snapshot['id'] as String,
        revision: snapshot['revision'] as String?,
      );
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
      _quoteDate = _snapshotDate(snapshot);
      _name.text = snapshot['name'] as String;
      _contact.text = snapshot['contact'] as String? ?? '';
      _phone.text = snapshot['phone'] as String? ?? '';
      _optionalServicesEnabled = input['optionalServicesEnabled'] != false;
      _insertedOptions
        ..clear()
        ..addAll(custom.map((row) => row['id']).whereType<String>())
        ..addAll(_selectedServices(input).map((id) => 'fixed-$id'));
      _custom
        ..clear()
        ..addAll(
          custom
              .where((row) => !_fixedServiceIds.contains(row['id']))
              .map(Map.of),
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
      _showNotice('部分原规格已停用，请重新选择模组或设备。');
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
      _refreshingHistory = false;
      setState(() {
        if (action == 'delete') {
          _history.removeWhere((row) => row['id'] == id);
          if (_selectedHistoryId == id) {
            _selectedHistoryId = _history.firstOrNull?['id'] as String?;
          }
          if (_editingQuote?.id == id) {
            _editingQuote = null;
            _exportDraft.reset();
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
      unawaited(_cacheHistory(owner!));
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

  Future<void> _restoreQuoteSession() async {
    if (_attemptedSessionRestore) return;
    _attemptedSessionRestore = true;
    if (_cloud.userId != null) return;
    try {
      await _cloud.restore();
    } on Exception {
      // Session restore can require the network or keychain access.
      // The cached public catalog can still be used.
    }
  }

  Future<void> _generateQuote() => _run(_generatePreview);

  Future<void> _saveCurrentQuote() => _run(_save);

  static String _quoteInputHash(_Json input) =>
      quoteCalculationHash({...input}..remove('catalogVersion'));

  Future<void> _generatePreview(int revision) async {
    final catalog = _publishedCatalog;
    if (catalog == null) return;
    final owner = _cloud.userId;
    final input = _input();
    if (owner != null) input['manualPricing'] = true;
    if (owner == null && (input['customItems'] as List).isNotEmpty) {
      throw const FormatException('请登录后使用手填配套费用。');
    }
    final preview = await previewLocalQuote(
      catalog,
      input,
      signedIn: owner != null,
    );
    if (!mounted || revision != _revision || owner != _cloud.userId) return;
    final stale = _staleQuote;
    setState(() {
      _staleQuote = null;
      _result = preview.result;
      _calculationHash = preview.hash;
      _generatedAt = DateTime.now();
      _resultOwner = owner;
      _submitted = input;
      _saved = null;
      _requestKey = null;
      _saveBody = null;
    });
    if (stale != null && stale.inputHash == _quoteInputHash(input)) {
      final total = (preview.result['summary'] as _Json?)?['totalFen'] as int?;
      if (total != null && total != stale.totalFen) {
        _showNotice(
          '报价合计由 ¥${quoteMoney(stale.totalFen)} 更新为 ¥${quoteMoney(total)}，请核对后保存。',
        );
      }
    }
  }

  static bool _isStaleDraft(Object error) =>
      error is CloudError &&
      ['PRICE_CHANGED', 'QUOTE_VERSION_CONFLICT'].contains(error.code);

  Future<void> _clearQuoteDraft(String owner) async {
    await _quoteStorage(owner).write('draft', {});
    if (mounted && owner == _cloud.userId) {
      setState(() => _localQuoteDraft = null);
    }
  }

  Future<void> _save(int revision) async {
    final result = _result, input = _submitted, hash = _calculationHash;
    if (result == null || input == null || hash == null || _saved != null) {
      return;
    }
    final owner = _resultOwner;
    if (owner == null || owner != _cloud.userId) {
      throw const CloudError(401, 'UNAUTHENTICATED');
    }
    final name = _name.text.trim();
    if (name.isEmpty) throw const FormatException('请输入报价单标题。');
    final editing = _editingQuote;
    final body = _saveBody ??= {
      if (editing != null) 'baseRevision': editing.revision,
      if (editing == null) 'id': _exportDraft.idFor(owner),
      'input': input,
      'calculationHash': hash,
      'releaseVersion': (result['versions'] as _Json)['releaseVersion'],
      'name': name,
      'contact': _contact.text.trim(),
      'phone': _phone.text.trim(),
      'quoteDate': _date(_quoteDate ?? _generatedAt ?? DateTime.now()),
      if (_drawing?.projectId != null && _drawingOwner == _cloud.userId)
        'projectId': _drawing!.projectId,
    };
    final path = editing == null ? 'quotes' : 'quotes/${editing.id}/update';
    final key = _requestKey ??= CloudProject.newId();
    final draft = {'path': path, 'body': body, 'key': key};
    final storage = _quoteStorage(owner);
    await storage.write('draft', draft);
    if (!mounted || owner != _cloud.userId) return;
    final _Json response;
    try {
      response = await _cloud.quoteJson(
        path,
        body: body,
        requireSession: true,
        idempotencyKey: key,
      );
    } on Exception catch (error) {
      if (_isStaleDraft(error)) {
        await _clearQuoteDraft(owner);
        if (mounted &&
            owner == _cloud.userId &&
            error is CloudError &&
            error.code == 'PRICE_CHANGED') {
          _staleQuote = (
            inputHash: _quoteInputHash(input),
            totalFen: (result['summary'] as _Json)['totalFen'] as int,
          );
        }
      } else if (mounted && owner == _cloud.userId) {
        setState(() => _localQuoteDraft = draft);
      }
      rethrow;
    }
    await _clearQuoteDraft(owner);
    if (!mounted || owner != _cloud.userId) return;
    if (revision == _revision) {
      final quote = response['quote'] as _Json;
      setState(() {
        _saved = quote;
        _newQuoteSelected = false;
        _selectedHistoryId = quote['id'] as String;
        _editingQuote = (
          id: quote['id'] as String,
          revision: quote['revision'] as String?,
        );
        _exportDraft.reset();
      });
      _showNotice('报价已保存');
    }
    await _loadHistory();
  }

  Future<void> _export() => _run((revision) async {
    final quote = _saved;
    if (quote == null) return;
    final owner = _resultOwner;
    if (owner == null || owner != _cloud.userId)
      throw const CloudError(401, 'UNAUTHENTICATED');
    if (!await _authorizeQuoteExport('导出 Excel', revision)) return;
    final bytes = await _cloud.exportQuote(quote['id'] as String);
    if (!mounted || revision != _revision || owner != _cloud.userId) return;
    final path = await widget.saveExcel(
      _quoteFileName(quote['name'] as String),
      bytes,
    );
    if (mounted && path != null) _showNotice('Excel 已导出');
  });

  bool get _canSave =>
      _result?['status'] == 'priced' &&
      _resultOwner != null &&
      _resultOwner == _cloud.userId;

  String? get _previewBlockedReason {
    if (_working) return '报价正在处理，请稍候。';
    if (_loading) return '正在加载报价目录，请稍候。';
    if (_catalog == null) return '报价目录尚未加载，请点击「刷新目录」。';
    if (_result == null) return '请先生成报价。';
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

  Future<bool> _authorizeQuoteExport(String action, int revision) =>
      _exportPass.authorize(
        context,
        type: PassRecordType.quote,
        recordId: _exportRecordId,
        isCurrent: () => widget.active && revision == _revision && _canSave,
        action: action,
        scope: '导出图片和 Excel',
        sourceProjectId: _drawingOwner == _cloud.userId
            ? _drawing?.projectId
            : null,
      );

  Future<void> _exportImage() => _run((revision) async {
    if (!_canSave || !await _authorizeQuoteExport('导出图片', revision)) return;
    if (!mounted) return;
    setState(() => _renderingImage = true);
    late final ByteData? data;
    try {
      data = await _captureReport(revision);
    } finally {
      if (mounted) setState(() => _renderingImage = false);
    }
    if (!mounted || revision != _revision) return;
    if (data == null) throw const FormatException('无法生成报价图片。');
    if (!_canSave) return;
    final path = await widget.savePng(
      _quoteFileName(_name.text),
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    if (mounted && path != null) _showNotice('图片已导出');
  });

  Future<ByteData?> _captureReport(int revision) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || revision != _revision) return null;
    final boundary = _reportKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.hasSize) {
      throw const FormatException('报价表尚未完成绘制，请重试。');
    }
    final longestSide = boundary.size.longestSide;
    final pixelRatio = (8192 / longestSide).clamp(1.0, 2.0);
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      return await image.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      image.dispose();
    }
  }

  static String _quoteFileName(String title) {
    final name = title.trim().replaceAll(
      RegExp(r'[\\/:*?"<>|\x00-\x1f\x7f]'),
      '_',
    );
    return name.isEmpty ? _defaultTitle : name;
  }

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
    _exportDraft.reset();
    _staleQuote = null;
    if (_publishedCatalog case final catalog?) {
      _publishedCatalog = _publicCatalog(catalog);
    }
    _editingQuote = null;
    if (_savedCustomCatalog.data.isNotEmpty) {
      _savedCustomCatalog = const CustomQuoteCatalog();
      if (!_moduleBrands().containsKey(_brand)) _brand = null;
      if (!_deviceBrands({'receiver', 'processor'})
          .containsKey(_controlBrand)) {
        _controlBrand = null;
      }
      if (!_deviceBrands({'power'}).containsKey(_powerBrand))
        _powerBrand = null;
      _matchModule();
    }
    _localQuoteDraft = null;
    _refreshingHistory = false;
    _history = [];
    _selectedHistoryId = null;
    _newQuoteSelected = false;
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

  Widget _accessoryField(bool disabled) {
    final defaults = {
      for (final row in _rows(_defaults['accessories']))
        row['kind'] as String: row['enabled'] as bool,
    };
    final selected = {
      for (final MapEntry(:key, :value) in defaults.entries)
        if (_accessories[key] ?? value) key,
    };

    return FMultiSelect<String>(
      label: const Text('配件耗材'),
      hint: const Text('不选'),
      keepHint: false,
      tagBuilder: (context, enabled, controller, style, value, _) {
        if (value != controller.value.first) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, constraints) {
            final tagStyle = style.tagStyle;
            final direction = Directionality.of(context);
            final counterStyle = tagStyle.labelTextStyle.resolve({});
            final painter = TextPainter(
              textDirection: direction,
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            );
            double textWidth(String text) {
              painter.text = TextSpan(text: text, style: counterStyle);
              painter.layout();
              return painter.width.ceilToDouble();
            }

            final tags = <Widget>[];
            final tagInsets =
                tagStyle.padding.resolve(direction).horizontal +
                tagStyle.spacing +
                (tagStyle.iconStyle.resolve({}).size ?? 24);
            var usedWidth = 0.0;
            var remaining = controller.value.length;
            for (final kind in controller.value) {
              final name = accessoryNames[kind] ?? kind;
              final width = textWidth(name) + tagInsets;
              final counterWidth = remaining > 1
                  ? style.spacing + textWidth('+${remaining - 1}')
                  : 0.0;
              final spacing = tags.isEmpty ? 0.0 : style.spacing;
              final available =
                  constraints.maxWidth - usedWidth - spacing - counterWidth;
              if (width > available &&
                  (tags.isNotEmpty || available < tagInsets + textWidth('…'))) {
                break;
              }
              final label = Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
              tags.add(
                FMultiSelect.defaultTagBuilder<String>(
                  context,
                  enabled,
                  controller,
                  style,
                  kind,
                  width <= available
                      ? label
                      : SizedBox(width: available - tagInsets, child: label),
                ),
              );
              usedWidth += spacing + width.clamp(0.0, available);
              remaining--;
            }
            painter.dispose();

            return Row(
              mainAxisSize: MainAxisSize.min,
              spacing: style.spacing,
              children: [
                ...tags,
                if (remaining > 0)
                  Flexible(
                    child: Text(
                      '+$remaining',
                      style: counterStyle,
                      semanticsLabel: '另有 $remaining 项已选',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            );
          },
        );
      },
      enabled: !disabled && defaults.isNotEmpty,
      contentConstraints: const FPortalConstraints(
        minWidth: 200,
        maxWidth: 200,
        maxHeight: 300,
      ),
      items: {
        for (final kind in defaults.keys) accessoryNames[kind] ?? kind: kind,
      },
      control: .lifted(
        value: selected,
        onChange: (values) => _edit(() {
          for (final kind in defaults.keys) {
            final enabled = values.contains(kind);
            if (enabled == selected.contains(kind)) continue;
            _accessories[kind] = enabled;
            if (!enabled) _overrides.remove('accessory:$kind');
          }
        }),
      ),
    );
  }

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
    await _generateQuote();
  }

  Future<void> _fillMissingPrices(List<_Json> items) async {
    final owner = _cloud.userId;
    final revision = _revision;
    final missing = _missingPrices(items);
    final values = <String, int>{};
    final form = GlobalKey<FormState>();

    final prices = await _formDialog<Map<String, int>>(
      (context) => AppDialog(
        useAccentForActions: true,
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
            child: const Text('应用'),
          ),
        ],
      ),
    );
    if (!mounted ||
        revision != _revision ||
        owner != _cloud.userId ||
        prices == null ||
        prices.isEmpty) {
      return;
    }
    _edit(() => _overrides.addAll(prices));
    await _generateQuote();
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
        _insertedOptions.add(result['id'] as String);
      } else {
        _custom[index] = result;
      }
    });
    if (regenerate) await _generateQuote();
  }

  Widget _field(
    String name,
    TextEditingController field, {
    bool isRequired = false,
    String? hint,
  }) => AppTextField(
    controller: field,
    enabled: !_working,
    isRequired: isRequired,
    label: name,
    hint: hint,
    onChanged: (_) => _edit(() {}),
  );

  Widget _select<T>(
    String label,
    T? value,
    Map<T, String> options,
    ValueChanged<T?>? change, {
    bool isRequired = false,
    String? disabledReason,
  }) => SelectField<T>(
    label: label,
    isRequired: isRequired,
    value: value,
    items: options,
    onChanged: change,
    disabledReason: disabledReason,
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

  int _validityDays(String text) {
    final days = int.tryParse(text.trim());
    if (days == null || days < 1 || days > 365) {
      throw const FormatException('报价有效期须为 1–365 天。');
    }
    return days;
  }

  List<_Json> _serviceInput() {
    final rows = <_Json>[];
    for (final (id, name, unit) in _serviceDefinitions) {
      if (!_insertedOptions.contains('fixed-$id')) continue;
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

  Iterable<String> _selectedServices(_Json? input) {
    final selected = input?['optionalServiceIds'];
    return selected is List ? selected.whereType<String>() : const [];
  }

  void _editOptions(VoidCallback change) {
    final regenerate = _result != null;
    _edit(change);
    if (regenerate) unawaited(_generateQuote());
  }

  Widget _insertOption(String id, String name, {required bool disabled}) =>
      Transform.scale(
        scale: .72,
        alignment: Alignment.centerRight,
        transformHitTests: false,
        child: FSwitch(
          semanticsLabel: '插入$name',
          value: _insertedOptions.contains(id),
          enabled: !disabled,
          onChange: (value) => _editOptions(() {
            if (value) {
              _insertedOptions.add(id);
            } else {
              _insertedOptions.remove(id);
            }
          }),
        ),
      );

  static const _optionCardPadding = EdgeInsetsDirectional.fromSTEB(
    16,
    4,
    12,
    14,
  );

  Widget _serviceCard(
    String id,
    String name,
    String unit, {
    required bool disabled,
  }) {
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
      padding: _optionCardPadding,
      trailing: _insertOption('fixed-$id', name, disabled: disabled),
      children: [
        _fields([quantity, price], minWidth: 96, maxColumns: 2),
        _field('备注', fields[2], hint: _serviceNotes[id]),
      ],
    );
  }

  Widget _customCard(_Json item, {required bool disabled}) {
    final id = item['id'] as String;
    final name = item['name'] as String;
    final notes = item['notes'] as String?;
    final quantity = item['quantityMode'] == 'screen_area'
        ? '按显示面积'
        : '${item['quantity']} ${item['unit']}';
    return PanelCard(
      key: ValueKey(item['id']),
      title: name,
      padding: _optionCardPadding,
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
                    _insertedOptions.remove(id);
                    _overrides.remove('custom:$id');
                  }),
          ),
          _insertOption(id, name, disabled: disabled),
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

  Future<void> _editReportField(
    String label,
    TextEditingController field, {
    String? hint,
    required int maxRate,
  }) async {
    final input = TextEditingController(text: field.text);
    final form = GlobalKey<FormState>();
    final owner = _cloud.userId;
    final edited = await _formDialog<String>((dialog) {
      void submit() {
        if (form.currentState!.validate()) {
          Navigator.pop(dialog, input.text.trim());
        }
      }

      return AppDialog(
        title: Text(label),
        content: Form(
          key: form,
          child: Semantics(
            label: label,
            child: FTextFormField(
              control: .managed(controller: input),
              hint: hint,
              autofocus: true,
              selectAllOnFocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onSubmit: (_) => submit(),
              validator: (value) {
                final text = value?.trim() ?? '';
                try {
                  if (text.isNotEmpty || field == _tax) {
                    _fixed(text, label, max: maxRate * 100);
                  }
                } on FormatException catch (error) {
                  return error.message.toString();
                }
                return null;
              },
            ),
          ),
        ),
        actions: [
          FButton(
            variant: .outline,
            onPress: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FButton(onPress: submit, child: const Text('确定')),
        ],
      );
    });
    input.dispose();
    if (!mounted ||
        owner != _cloud.userId ||
        edited == null ||
        edited == field.text)
      return;
    final regenerate = _result != null;
    _edit(() => field.text = edited);
    if (regenerate) await _generateQuote();
  }

  void _editReportDetails([VoidCallback? change]) => setState(() {
    change?.call();
    _formEdited = true;
    _saved = null;
    _saveBody = null;
    _requestKey = null;
  });

  Widget _reportTextField(
    String label,
    TextEditingController controller, {
    String? hint,
    TextInputType? keyboardType,
    TextAlign textAlign = TextAlign.start,
    FTextFieldStyleDelta style = const .context(),
  }) => Semantics(
    label: label,
    child: AppTextField(
      controller: controller,
      hint: hint,
      keyboardType: keyboardType,
      textAlign: textAlign,
      style: style,
      maxLength: 120,
      onChanged: (_) => _editReportDetails(),
    ),
  );

  Future<void> _changeValidity(int? days) async {
    if (days == null || days.toString() == _validity.text) return;
    final regenerate = _result != null;
    _edit(() => _validity.text = days.toString());
    if (regenerate) await _generateQuote();
  }

  static final _validityOptions = {
    for (var day = 1; day <= 365; day++) '$day 天': day,
  };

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
    final ids = _rows(_catalog?['models'])
        .where((row) => row['typeId'] == _type)
        .map((row) => row['brandId'])
        .toSet();
    return {
      '': '全部品牌',
      for (final row in _rows(_catalog?['brands']))
        if (ids.contains(row['id'])) row['id'] as String: row['name'] as String,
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
                    labels: [
                      for (final row in productTypes) row['name'] as String,
                    ],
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
                  ...widget.customCatalog.loadTiers,
                  if (_loadTier case final int selected) selected,
                  if (_drawing?.power['modulesPerSupply'] case final int count)
                    count,
                })
                  value: '带 $value 张模组',
              },
              disabled || _drawing != null
                  ? null
                  : (value) => _edit(() => _loadTier = value),
              disabledReason: _drawing == null
                  ? null
                  : '带载数量来自绘图。请在「绘图工具」的「电源配置」中修改后，重新带入绘图。',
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
        Row(
          children: [
            const Expanded(child: SectionHeading('可选及配套')),
            FSwitch(
              semanticsLabel: '启用可选及配套',
              value: _optionalServicesEnabled,
              enabled: !disabled,
              onChange: (value) =>
                  _editOptions(() => _optionalServicesEnabled = value),
            ),
          ],
        ),
        if (_optionalServicesEnabled) ...[
          const SizedBox(height: 8),
          for (final (id, name, unit) in _serviceDefinitions)
            _serviceCard(id, name, unit, disabled: disabled),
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

  static DateTime? _snapshotDate(_Json? snapshot) {
    final date = DateTime.tryParse(snapshot?['quoteDate']?.toString() ?? '');
    if (date != null) return date;
    final createdAt = snapshot?['createdAt'];
    return createdAt is int
        ? DateTime.fromMillisecondsSinceEpoch(createdAt)
        : null;
  }

  Widget _report({_Json? snapshot}) {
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
    final reportCatalog = historical
        ? CustomQuoteCatalog((input?['customCatalog'] as _Json?) ?? {})
              .merge(_publishedCatalog ?? {})
        : _catalog;
    final bySku = <String, ({_Json item, _Json variant})>{
      for (final item in [
        ..._rows(reportCatalog?['models']),
        ..._rows(reportCatalog?['options']),
      ])
        for (final variant in _rows(item['variants']))
          variant['sku'] as String: (item: item, variant: variant),
    };
    final brandNames = {
      for (final row in _rows(reportCatalog?['brands'])) row['id']: row['name'],
    };
    final typeNames = {
      for (final row in _rows(reportCatalog?['types'])) row['id']: row['name'],
    };
    final editFields = !historical && !_working && !_loading;
    final canEdit = editFields && result?['priceVisibility'] == 'visible';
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
    if (historical || _optionalServicesEnabled) {
      final savedSelections = _selectedServices(input).toSet();
      for (final (id, name, unit) in _serviceDefinitions) {
        final priced = extras.remove('custom:fixed-$id');
        final selected = historical
            ? savedSelections.contains(id)
            : _insertedOptions.contains('fixed-$id');
        if (priced == null && !selected) continue;
        final qty = historical ? '' : _services[id]![0].text.trim();
        options.add(
          priced ??
              (
                name: name,
                product: '',
                spec: historical ? _serviceNotes[id]! : _serviceNote(id),
                quantity: qty.isEmpty && id == 'service'
                    ? areaLabel ?? ''
                    : qty,
                unit: unit,
                price: null,
                amount: null,
                included: false,
                edit: null,
              ),
        );
      }
      for (final item in historical ? const <_Json>[] : _custom) {
        if (!_insertedOptions.contains(item['id'])) continue;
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
    }

    final width = double.tryParse('${screen['widthMm']}');
    final height = double.tryParse('${screen['heightMm']}');
    final days =
        result?['validityDays'] ??
        (historical
            ? (input?['validityDays'])
            : int.tryParse(_validity.text.trim())) ??
        _defaults['validityDays'] ??
        3;
    final date = historical
        ? _snapshotDate(snapshot)
        : _quoteDate ?? _snapshotDate(saved) ?? _generatedAt ?? DateTime.now();
    final dateValue = date == null
        ? null
        : DateTime.utc(date.year, date.month, date.day);
    final inline = !historical && !_renderingImage;
    final summary = result?['summary'] as _Json?;
    final bps = summary?['taxBps'] ?? input?['taxBps'];
    final title =
        (historical ? snapshot['name']?.toString() : _name.text.trim()) ?? '';
    return FTheme(
      data: appLightTheme,
      child: QuoteReport(
        title: title.isEmpty ? _defaultTitle : title,
        titleEditor: inline
            ? SizedBox(
                width: 420,
                child: _reportTextField(
                  '报价单标题',
                  _name,
                  hint: _defaultTitle,
                  textAlign: TextAlign.center,
                  style: .delta(
                    contentTextStyle: .delta([
                      .all(const .delta(fontSize: 20)),
                    ]),
                    hintTextStyle: .delta([.all(const .delta(fontSize: 20))]),
                  ),
                ),
              )
            : null,
        editTax: editFields
            ? () => _editReportField('税率', _tax, hint: '0–25%', maxRate: 25)
            : null,
        editMarkup: editFields
            ? () =>
                  _editReportField('利润率', _markup, hint: '0–100%', maxRate: 100)
            : null,
        markup: _markup.text.isEmpty ? '0' : _markup.text,
        detailEditors: {
          if (inline) ...{
            '联系人': _reportTextField('联系人', _contact, hint: '请输入联系人'),
            '联系电话': _reportTextField(
              '联系电话',
              _phone,
              hint: '请输入联系电话',
              keyboardType: TextInputType.phone,
            ),
            '报价日期': Semantics(
              label: '报价日期',
              child: FDateField.calendar(
                style: const .delta(
                  calendarStyle: .delta(
                    dayPickerStyle: .delta(daySize: Size(44, 32)),
                  ),
                ),
                clearable: false,
                format: (_, value, _) => _date(value),
                selectionControl: FDateSelectionControl.liftedSingle(
                  value: dateValue,
                  toggleable: false,
                  onChange: (value) {
                    if (value != null && value != dateValue) {
                      _editReportDetails(() => _quoteDate = value);
                    }
                  },
                ),
              ),
            ),
            '有效期限': Semantics(
              label: '有效期限',
              child: FSelect<int>.search(
                items: _validityOptions,
                control: .lifted(value: days as int, onChange: _changeValidity),
              ),
            ),
          },
        },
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
        tax: bps is int ? _percent(bps) : (historical ? '0' : _tax.text),
        summary: summary,
        details: {
          '联系人': contact.isEmpty ? '—' : contact,
          '联系电话': phone.isEmpty ? '—' : phone,
          '报价日期': date == null ? '—' : _date(date),
          '有效期限': '$days 天',
        },
      ),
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
                  onPress: disabled || _refreshingCatalog ? null : _loadCatalog,
                  prefix: const Icon(TablerIcons.refresh),
                  child: const Text('刷新目录'),
                ),
                if (_editingQuote != null)
                  FButton(
                    mainAxisSize: MainAxisSize.min,
                    variant: .ghost,
                    onPress: disabled
                        ? null
                        : () => _edit(() => _editingQuote = null),
                    child: const Text('切换为新报价'),
                  ),
                WorkbenchPrimaryAction(
                  _saved != null
                      ? '已保存'
                      : _canSave
                      ? '保存报价'
                      : '生成报价',
                  icon: _saved != null
                      ? TablerIcons.check
                      : _canSave
                      ? TablerIcons.device_floppy
                      : TablerIcons.bolt,
                  onPressed: disabled || !hasCatalog || _saved != null
                      ? null
                      : _canSave
                      ? _saveCurrentQuote
                      : _generateQuote,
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
    final excelReason =
        imageReason ?? (_saved == null ? '请先保存报价，再导出 Excel。' : null);
    final receiverReason =
        _previewBlockedReason ??
        (_partitions.isEmpty ? '当前报价没有接收卡带载图，请检查控制系统设置。' : null);
    return WorkbenchExportBar(
      title: '导出报价',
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
      Row(
        children: [
          const Expanded(child: SectionHeading('报价表记录')),
          AppIconButton(
            icon: TablerIcons.plus,
            tooltip: '新建报价单',
            size: context.platformVariant.touch ? .lg : .sm,
            iconSize: 16,
            onPress: _working || _loading ? null : _newQuote,
          ),
        ],
      ),
      if (_localQuoteDraft != null)
        FButton(
          variant: .outline,
          onPress: _working ? null : _retryQuoteDraft,
          child: const Text('提交本地报价草稿'),
        ),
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
      if (_history.isNotEmpty)
        RecordList(
          rows: [
            for (final record in _history)
              RecordListRow(
                key: ValueKey(record['id']),
                name: record['name'] as String,
                date: DateTime.fromMillisecondsSinceEpoch(
                  record['createdAt'] as int,
                ),
                selected: record['id'] == _selectedHistoryId,
                pinned: record['pinnedAt'] != null,
                onOpen: _working ? null : () => _openHistory(record),
                onPin: _working
                    ? null
                    : () => _changeHistory(
                        record,
                        record['pinnedAt'] == null ? 'pin' : 'unpin',
                      ),
                onDelete: _working
                    ? null
                    : () => _changeHistory(record, 'delete'),
              ),
          ],
        ),
    ],
  );

  Widget _screenSettings() => Column(
    key: _screenSettingsKey,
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
      Expanded(child: _quoteBody(split: split)),
      _quoteActions(),
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final split = WorkbenchSidebar.canSplit(constraints.maxWidth);
      final content = WorkbenchContent(
        windowInset: 3.5,
        child: _quoteContent(split: split),
      );
      final busy = widget.active && (_loading || _working);
      final colors = context.theme.colors;
      return Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: busy,
            child: split
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      WorkbenchSidebar(
                        width: WorkbenchSidebar.widthFor(constraints.maxWidth),
                        title: '屏体设置',
                        child: _screenSettings(),
                      ),
                      Expanded(child: content),
                    ],
                  )
                : content,
          ),
          if (busy) ...[
            ModalBarrier(
              dismissible: false,
              color: colors.foreground.withValues(alpha: .12),
            ),
            Center(
              child: Semantics(
                liveRegion: true,
                child: FCard(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: SizedBox.square(
                      dimension: 28,
                      child: CircularProgressIndicator(
                        color: colors.primary,
                        strokeWidth: 3,
                        semanticsLabel: _loading ? '正在加载目录' : '正在处理',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );
}
