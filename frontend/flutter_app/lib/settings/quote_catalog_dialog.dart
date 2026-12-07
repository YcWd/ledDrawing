import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../quote/custom_catalog.dart';
import '../services/cloud_projects.dart';
import '../widgets/controls.dart';
import '../widgets/workbench.dart';

enum _Kind {
  module('模组型号'),
  load('电源带载数量'),
  control('控制系统品牌'),
  power('开关电源');

  const _Kind(this.label);
  final String label;

  bool includes(CatalogRow item) => this == control
      ? item['kind'] == 'receiver' || item['kind'] == 'processor'
      : item['kind'] == name;
}

typedef _Entry = ({
  String title,
  String? detail,
  int? tier,
  List<CatalogRow> items,
});

class QuoteCatalogDialog extends StatefulWidget {
  const QuoteCatalogDialog({
    super.key,
    required this.catalog,
    required this.save,
    this.localCatalog,
  });

  final CustomQuoteCatalog catalog;
  final Future<CustomQuoteCatalog> Function(CustomQuoteCatalog) save;
  final CustomQuoteCatalog? localCatalog;

  @override
  State<QuoteCatalogDialog> createState() => _QuoteCatalogDialogState();
}

class _QuoteCatalogDialogState extends State<QuoteCatalogDialog> {
  late var _catalog = widget.catalog;
  bool _saving = false;
  String? _error;

  _Kind _kind = _Kind.module;

  Future<void> _edit([_Entry? entry]) async {
    final value = await showAppDialog<CustomQuoteCatalog>(
      context: context,
      builder: (_) =>
          _CatalogEntryDialog(kind: _kind, catalog: _catalog, entry: entry),
    );
    if (value == null || !mounted) return;
    await _save(value);
  }

  Future<void> _delete(_Entry entry) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        title: Text('删除「${entry.title}」？'),
        content: const Text('删除后，新报价将无法选择此配置。'),
        actions: [
          FButton(
            variant: .outline,
            onPress: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FButton(
            variant: .destructive,
            onPress: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final removed = entry.items.map((item) => item['id']).toSet();
    final brands = entry.items.map((item) => item['brandId']).toSet();
    final items = _catalog.items
        .where((item) => !removed.contains(item['id']))
        .toList();
    brands.removeAll(items.map((item) => item['brandId']));
    await _save(
      CustomQuoteCatalog({
        ..._catalog.data,
        'items': items,
        'brands': _catalog.brands
            .where((brand) => !brands.contains(brand['id']))
            .toList(),
        'variants': _catalog.variants
            .where((variant) => !removed.contains(variant['itemId']))
            .toList(),
        'loadTiers': _catalog.loadTiers
            .where((tier) => tier != entry.tier)
            .toList(),
      }),
    );
  }

  Future<void> _save(CustomQuoteCatalog value) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.save(value);
      if (mounted) setState(() => _catalog = saved);
    } on Exception catch (error) {
      if (mounted) {
        setState(
          () => _error = switch (error) {
            CloudError(code: 'CUSTOM_CATALOG_STALE') => '目录已在其他设备更新，请重新打开后再操作。',
            CloudError(code: 'CUSTOM_CATALOG_ACCOUNT_CHANGED') =>
              '账号已切换，请重新打开设置。',
            CloudError(code: 'INVALID_CUSTOM_CATALOG') => '目录规格无效，请检查填写的内容。',
            _ => '保存失败，请重试。',
          },
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Iterable<_Entry> _entries() sync* {
    if (_kind == _Kind.load) {
      for (final tier in _catalog.loadTiers) {
        yield (title: '带 $tier 张模组', detail: null, tier: tier, items: []);
      }
      return;
    }
    final names = {
      for (final brand in _catalog.brands) brand['id']: brand['name'] as String,
    };
    final processedBrands = <Object?>{};
    for (final item in _catalog.items.where(_kind.includes)) {
      final brand = item['brandId'];
      final name = names[brand] ?? item['model'] as String;
      if (_kind == _Kind.control) {
        if (!processedBrands.add(brand)) continue;
        final devices = _catalog.items
            .where(
              (row) =>
                  row['brandId'] == brand &&
                  (row['kind'] == 'receiver' || row['kind'] == 'processor'),
            )
            .toList();
        yield (
          title: name,
          detail: devices.map((item) => item['model']).join(' · '),
          tier: null,
          items: devices,
        );
      } else {
        yield (
          title: item['model'] as String,
          detail: name,
          tier: null,
          items: [item],
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries().toList();
    final colors = context.theme.colors;
    final local = widget.localCatalog;
    final canImport = local != null && !_catalog.contains(local);
    return PopScope(
      canPop: !_saving,
      child: AppDialog(
        canClose: !_saving,
        title: const Text('自定义报价配置'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            WorkbenchChoiceTabs(
              labels: const ['模组', '电源带载', '控制系统', '开关电源'],
              index: _kind.index,
              onChanged: _saving
                  ? null
                  : (index) => setState(() => _kind = _Kind.values[index]),
            ),
            DecoratedBox(
              decoration: ShapeDecoration(
                color: colors.card,
                shape: RoundedSuperellipseBorder(
                  borderRadius: context.theme.style.borderRadius.md,
                  side: BorderSide(color: colors.border),
                ),
              ),
              child: entries.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 36,
                        horizontal: 12,
                      ),
                      child: Text(
                        '暂无${_kind.label}',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.mutedForeground),
                      ),
                    )
                  : Column(
                      children: [
                        for (final (index, entry) in entries.indexed) ...[
                          if (index > 0) const FDivider(),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                            child: Row(
                              spacing: 4,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 3,
                                    children: [
                                      Text(
                                        entry.title,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if (entry.detail case final detail?)
                                        Text(
                                          detail,
                                          style: TextStyle(
                                            color: colors.mutedForeground,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                AppIconButton(
                                  icon: TablerIcons.pencil,
                                  tooltip: '编辑 ${entry.title}',
                                  onPress: _saving ? null : () => _edit(entry),
                                ),
                                AppIconButton(
                                  icon: TablerIcons.trash,
                                  tooltip: '删除 ${entry.title}',
                                  onPress: _saving
                                      ? null
                                      : () => _delete(entry),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
            if (_error case final error?)
              Text(error, style: TextStyle(color: colors.error)),
          ],
        ),
        actions: [
          if (canImport)
            FButton(
              variant: .outline,
              onPress: _saving ? null : () => _save(local.including(_catalog)),
              child: const Text('导入本机配置'),
            ),
          FButton(
            prefix: _saving
                ? const FCircularProgress()
                : const Icon(TablerIcons.plus, size: 16),
            onPress: _saving ? null : _edit,
            child: Text(_saving ? '保存中' : '新增${_kind.label}'),
          ),
        ],
      ),
    );
  }
}

class _CatalogEntryDialog extends StatefulWidget {
  const _CatalogEntryDialog({
    required this.kind,
    required this.catalog,
    this.entry,
  });
  final _Entry? entry;
  final _Kind kind;
  final CustomQuoteCatalog catalog;

  @override
  State<_CatalogEntryDialog> createState() => _CatalogEntryDialogState();
}

class _CatalogEntryDialogState extends State<_CatalogEntryDialog> {
  final _fields = <String, TextEditingController>{};
  String _type = 'indoor';
  String _mode = 'sync';
  String? _error;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    if (entry == null) return;
    void fill(String label, Object? value) {
      if (value != null) _fields[label] = TextEditingController(text: '$value');
    }

    if (entry.tier case final tier?) {
      fill('每台电源带载张数', tier);
      return;
    }
    final brand = widget.catalog.brands
        .where((brand) => brand['id'] == entry.items.first['brandId'])
        .firstOrNull;
    fill('品牌名称', brand?['name']);
    final filledKinds = <Object?>{};
    for (final item in entry.items) {
      final kind = item['kind'];
      if (!filledKinds.add(kind)) continue;
      final variant = widget.catalog.variants
          .where((variant) => variant['itemId'] == item['id'])
          .firstOrNull;
      final spec = variant?['spec'] as CatalogRow? ?? const {};
      fill(switch (kind) {
        'receiver' => '接收卡型号',
        'processor' => '处理器型号',
        _ => '型号',
      }, item['model']);
      if (kind == 'module') _type = item['typeId'] as String? ?? _type;
      if (kind == 'processor') {
        final modes = (spec['controlModes'] as List? ?? const []);
        _mode = modes.contains('dual') || modes.length > 1
            ? 'dual'
            : modes.firstOrNull as String? ?? _mode;
      }
      for (final MapEntry(:key, :value) in switch (kind) {
        'module' => _moduleFields,
        'receiver' => _receiverFields,
        'processor' => _processorFields,
        _ => _powerFields,
      }.entries) {
        fill(value, spec[key]);
      }
    }
  }

  static const _powerFields = {'watts': '功率（W）', 'voltage': '电压（V）'};
  static const _moduleFields = {
    ..._powerFields,
    'widthMm': '宽度（mm）',
    'heightMm': '高度（mm）',
    'widthPx': '横向像素',
    'heightPx': '纵向像素',
    'connector': '接口类型',
  };
  static const _receiverFields = {
    'connector': '接口类型',
    'moduleCols': '接收卡最大模组列数',
    'moduleRows': '接收卡最大模组行数',
    'maxWidthPx': '接收卡最大宽度（像素）',
    'maxHeightPx': '接收卡最大高度（像素）',
    'maxPixels': '接收卡最大带载像素',
  };
  static const _processorFields = {
    'ports': '网口数量',
    'pixelsPerPort': '单网口带载像素',
    'maxWidthPx': '处理器最大宽度（像素）',
    'maxHeightPx': '处理器最大高度（像素）',
    'maxPixels': '处理器最大带载像素',
  };

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Widget _field(String label, {bool numeric = false}) => AppTextField(
    label: label,
    controller: _fields.putIfAbsent(label, TextEditingController.new),
    isRequired: true,
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true)
        : TextInputType.text,
  );

  String _text(String label) {
    final value = _fields[label]?.text.trim() ?? '';
    if (value.isEmpty || value.length > 160) {
      throw FormatException('请输入有效的$label。');
    }
    return value;
  }

  String _decimal(String label) {
    final value = _text(label);
    if (!RegExp(r'^(0|[1-9]\d{0,6})(\.\d{1,6})?$').hasMatch(value) ||
        double.parse(value) <= 0) {
      throw FormatException('$label须为大于零的数字，最多 6 位小数。');
    }
    return value;
  }

  int _integer(String label, {int max = 1000000000}) {
    final value = int.tryParse(_text(label));
    if (value == null || value < 1 || value > max) {
      throw FormatException('$label须为 1–$max 的整数。');
    }
    return value;
  }

  CustomQuoteCatalog _buildCatalog() {
    final catalog = widget.catalog;
    final entry = widget.entry;
    if (widget.kind == _Kind.load) {
      final count = _integer('每台电源带载张数', max: 32);
      final tiers = catalog.loadTiers.where((tier) => tier != entry?.tier);
      if ({4, 6, 8, 10, ...tiers}.contains(count)) {
        throw const FormatException('该带载数量已存在。');
      }
      return CustomQuoteCatalog({
        ...catalog.data,
        'loadTiers': [...tiers, count]..sort(),
      });
    }

    final brandName = _text('品牌名称');
    final existingBrand = catalog.brands
        .where((row) => row['name'] == brandName)
        .firstOrNull;
    final oldItems = entry?.items ?? const <CatalogRow>[];
    final oldIds = oldItems.map((item) => item['id']).toSet();
    final remainingItems = catalog.items
        .where((item) => !oldIds.contains(item['id']))
        .toList();
    final oldBrandId = oldItems.firstOrNull?['brandId'];
    final canRename =
        oldBrandId != null &&
        !remainingItems.any((item) => item['brandId'] == oldBrandId);
    final brandId =
        existingBrand?['id'] ??
        (canRename ? oldBrandId : 'local-${CloudProject.newId()}');
    final addedItems = <CatalogRow>[];
    final addedVariants = <CatalogRow>[];
    void add(String kind, String name, String unit, CatalogRow spec) {
      if (remainingItems.any(
        (item) =>
            item['kind'] == kind &&
            item['brandId'] == brandId &&
            (kind == 'receiver' ||
                kind == 'processor' ||
                item['model'] == name),
      )) {
        throw const FormatException('该品牌或型号已存在。');
      }
      final previous = oldItems
          .where((item) => item['kind'] == kind)
          .firstOrNull;
      final sortOrder =
          previous?['sortOrder'] ??
          (10000 + catalog.items.length + addedItems.length);
      final id = previous?['id'] ?? 'local-${CloudProject.newId()}';
      final variant = catalog.variants
          .where((row) => row['itemId'] == id)
          .firstOrNull;
      addedItems.add({
        ...?previous,
        'id': id,
        'kind': kind,
        'brandId': brandId,
        'typeId': kind == 'module' ? _type : null,
        'name': name,
        'model': name,
        'active': previous?['active'] ?? true,
        'sortOrder': sortOrder,
      });
      addedVariants.add({
        ...?variant,
        'sku': variant?['sku'] ?? id,
        'itemId': id,
        'name': name,
        'unit': variant?['unit'] ?? unit,
        'spec': {...?variant?['spec'] as CatalogRow?, ...spec},
        'active': variant?['active'] ?? true,
        'sortOrder': variant?['sortOrder'] ?? sortOrder,
      });
    }

    switch (widget.kind) {
      case _Kind.module:
        add('module', _text('型号'), '张', {
          'widthMm': _decimal(_moduleFields['widthMm']!),
          'heightMm': _decimal(_moduleFields['heightMm']!),
          'widthPx': _integer(_moduleFields['widthPx']!),
          'heightPx': _integer(_moduleFields['heightPx']!),
          'watts': _decimal(_moduleFields['watts']!),
          'voltage': _decimal(_moduleFields['voltage']!),
          'connector': _text(_moduleFields['connector']!),
        });
      case _Kind.power:
        add('power', _text('型号'), '台', {
          'watts': _decimal(_powerFields['watts']!),
          'voltage': _decimal(_powerFields['voltage']!),
        });
      case _Kind.control:
        add('receiver', _text('接收卡型号'), '张', {
          'connector': _text(_receiverFields['connector']!),
          'moduleCols': _integer(_receiverFields['moduleCols']!, max: 32),
          'moduleRows': _integer(_receiverFields['moduleRows']!, max: 32),
          'maxWidthPx': _integer(_receiverFields['maxWidthPx']!),
          'maxHeightPx': _integer(_receiverFields['maxHeightPx']!),
          'maxPixels': _integer(_receiverFields['maxPixels']!),
        });
        add('processor', _text('处理器型号'), '台', {
          'ports': _integer(_processorFields['ports']!, max: 128),
          'pixelsPerPort': _integer(_processorFields['pixelsPerPort']!),
          'maxWidthPx': _integer(_processorFields['maxWidthPx']!),
          'maxHeightPx': _integer(_processorFields['maxHeightPx']!),
          'maxPixels': _integer(_processorFields['maxPixels']!),
          'controlModes': _mode == 'dual' ? ['sync', 'async', 'dual'] : [_mode],
        });
      case _Kind.load:
        break;
    }
    final updatedItems = {for (final item in addedItems) item['id']: item};
    final updatedVariants = {
      for (final variant in addedVariants) variant['sku']: variant,
    };
    return CustomQuoteCatalog({
      ...catalog.data,
      'brands': [
        for (final brand in catalog.brands)
          if (!canRename ||
              brand['id'] != oldBrandId ||
              existingBrand?['id'] == oldBrandId)
            brand,
        if (existingBrand == null)
          {
            'id': brandId,
            'name': brandName,
            'sortOrder':
                catalog.brands
                    .where((brand) => brand['id'] == brandId)
                    .firstOrNull?['sortOrder'] ??
                10000,
          },
      ],
      'items': [
        for (final item in catalog.items)
          updatedItems.remove(item['id']) ??
              (oldIds.contains(item['id'])
                  ? {...item, 'brandId': brandId}
                  : item),
        ...updatedItems.values,
      ],
      'variants': [
        for (final variant in catalog.variants)
          updatedVariants.remove(variant['sku']) ?? variant,
        ...updatedVariants.values,
      ],
    });
  }

  void _submit() {
    try {
      Navigator.pop(context, _buildCatalog());
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Iterable<Widget> _form() sync* {
    if (widget.kind == _Kind.load) {
      yield _field('每台电源带载张数', numeric: true);
      return;
    }
    yield _field('品牌名称');
    if (widget.kind == _Kind.control) {
      yield _field('接收卡型号');
      yield _field('接口类型');
      for (final label in [
        '接收卡最大模组列数',
        '接收卡最大模组行数',
        '接收卡最大宽度（像素）',
        '接收卡最大高度（像素）',
        '接收卡最大带载像素',
      ]) {
        yield _field(label, numeric: true);
      }
      yield const FDivider();
      yield _field('处理器型号');
      yield SelectField<String>(
        label: '控制方式',
        value: _mode,
        items: const {'sync': '同步', 'async': '异步', 'dual': '双模'},
        onChanged: (value) {
          if (value != null) setState(() => _mode = value);
        },
      );
      for (final label in [
        '网口数量',
        '单网口带载像素',
        '处理器最大宽度（像素）',
        '处理器最大高度（像素）',
        '处理器最大带载像素',
      ]) {
        yield _field(label, numeric: true);
      }
      return;
    }
    yield _field('型号');
    if (widget.kind == _Kind.module) {
      yield SelectField<String>(
        label: '产品类型',
        value: _type,
        items: const {
          'indoor': '室内',
          'outdoor': '户外',
          'flex': '柔性',
          'cob': 'COB',
        },
        onChanged: (value) {
          if (value != null) setState(() => _type = value);
        },
      );
      for (final label in ['宽度（mm）', '高度（mm）', '横向像素', '纵向像素']) {
        yield _field(label, numeric: true);
      }
      yield _field('接口类型');
    }
    yield _field('功率（W）', numeric: true);
    yield _field('电压（V）', numeric: true);
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: Text('${widget.entry == null ? '新增' : '编辑'}${widget.kind.label}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .55,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: _form().toList(),
            ),
          ),
        ),
        if (_error != null)
          Text(_error!, style: TextStyle(color: context.theme.colors.error)),
      ],
    ),
    actions: [
      FButton(
        variant: .outline,
        onPress: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FButton(
        onPress: _submit,
        child: Text(widget.entry == null ? '新增' : '保存'),
      ),
    ],
  );
}
