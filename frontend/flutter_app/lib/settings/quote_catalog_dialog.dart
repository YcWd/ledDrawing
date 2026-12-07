import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../quote/custom_catalog.dart';
import '../services/cloud_projects.dart';
import '../widgets/controls.dart';

enum _Kind {
  module('模组型号'),
  load('电源带载数量'),
  control('控制系统品牌'),
  power('开关电源');

  const _Kind(this.label);
  final String label;
}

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

  Future<void> _add(_Kind kind) async {
    final value = await showAppDialog<CustomQuoteCatalog>(
      context: context,
      builder: (_) => _CatalogEntryDialog(kind: kind, catalog: _catalog),
    );
    if (value == null || !mounted) return;
    await _save(value);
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
            CloudError(code: 'CUSTOM_CATALOG_STALE') => '目录已在其他设备更新，请重新打开后再添加。',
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

  Iterable<String> _entries(_Kind kind) {
    if (kind == _Kind.load) {
      return _catalog.loadTiers.map((tier) => '带 $tier 张模组');
    }
    final names = {
      for (final brand in _catalog.brands) brand['id']: brand['name'],
    };
    final items = _catalog.items.where(
      (item) =>
          item['kind'] == (kind == _Kind.control ? 'receiver' : kind.name),
    );
    return items.map(
      (item) => kind == _Kind.control
          ? names[item['brandId']] as String
          : "${names[item['brandId']]} · ${item['model']}",
    );
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    canClose: !_saving,
    title: const Text('自定义品牌及模组'),
    content: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .65,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            for (final kind in _Kind.values) ...[
              Row(
                children: [
                  Expanded(child: SectionHeading(kind.label)),
                  FButton(
                    variant: .outline,
                    onPress: _saving ? null : () => _add(kind),
                    child: const Text('添加'),
                  ),
                ],
              ),
              for (final entry in _entries(kind)) Text(entry),
              if (kind != _Kind.power) const FDivider(),
            ],
            if (widget.localCatalog case final local?
                when !_catalog.contains(local))
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FButton(
                  variant: .outline,
                  onPress: _saving
                      ? null
                      : () => _save(local.including(_catalog)),
                  child: const Text('导入本机配置'),
                ),
              ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: context.theme.colors.error),
              ),
          ],
        ),
      ),
    ),
  );
}

class _CatalogEntryDialog extends StatefulWidget {
  const _CatalogEntryDialog({required this.kind, required this.catalog});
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
    if (widget.kind == _Kind.load) {
      final count = _integer('每台电源带载张数', max: 32);
      if ({4, 6, 8, 10, ...catalog.loadTiers}.contains(count)) {
        throw const FormatException('该带载数量已存在。');
      }
      return CustomQuoteCatalog({
        ...catalog.data,
        'loadTiers': [...catalog.loadTiers, count]..sort(),
      });
    }

    final brandName = _text('品牌名称');
    final existingBrand = catalog.brands
        .where((row) => row['name'] == brandName)
        .firstOrNull;
    final brandId = existingBrand?['id'] ?? 'local-${CloudProject.newId()}';
    final addedItems = <CatalogRow>[];
    final addedVariants = <CatalogRow>[];
    void add(String kind, String name, String unit, CatalogRow spec) {
      if (catalog.items.any(
        (item) =>
            item['kind'] == kind &&
            item['brandId'] == brandId &&
            (kind == 'receiver' ||
                kind == 'processor' ||
                item['model'] == name),
      )) {
        throw const FormatException('该品牌或型号已存在。');
      }
      final sortOrder = 10000 + catalog.items.length + addedItems.length;
      final id = 'local-${CloudProject.newId()}';
      addedItems.add({
        'id': id,
        'kind': kind,
        'brandId': brandId,
        'typeId': kind == 'module' ? _type : null,
        'name': name,
        'model': name,
        'active': true,
        'sortOrder': sortOrder,
      });
      addedVariants.add({
        'sku': id,
        'itemId': id,
        'name': name,
        'unit': unit,
        'spec': spec,
        'active': true,
        'sortOrder': sortOrder,
      });
    }

    switch (widget.kind) {
      case _Kind.module:
        add('module', _text('型号'), '张', {
          'widthMm': _decimal('宽度（mm）'),
          'heightMm': _decimal('高度（mm）'),
          'widthPx': _integer('横向像素'),
          'heightPx': _integer('纵向像素'),
          'watts': _decimal('功率（W）'),
          'voltage': _decimal('电压（V）'),
          'connector': _text('接口类型'),
        });
      case _Kind.power:
        add('power', _text('型号'), '台', {
          'watts': _decimal('功率（W）'),
          'voltage': _decimal('电压（V）'),
        });
      case _Kind.control:
        add('receiver', _text('接收卡型号'), '张', {
          'connector': _text('接口类型'),
          'moduleCols': _integer('接收卡最大模组列数', max: 32),
          'moduleRows': _integer('接收卡最大模组行数', max: 32),
          'maxWidthPx': _integer('接收卡最大宽度（像素）'),
          'maxHeightPx': _integer('接收卡最大高度（像素）'),
          'maxPixels': _integer('接收卡最大带载像素'),
        });
        add('processor', _text('处理器型号'), '台', {
          'ports': _integer('网口数量', max: 128),
          'pixelsPerPort': _integer('单网口带载像素'),
          'maxWidthPx': _integer('处理器最大宽度（像素）'),
          'maxHeightPx': _integer('处理器最大高度（像素）'),
          'maxPixels': _integer('处理器最大带载像素'),
          'controlModes': _mode == 'dual' ? ['sync', 'async', 'dual'] : [_mode],
        });
      case _Kind.load:
        break;
    }
    return CustomQuoteCatalog({
      ...catalog.data,
      'brands': [
        ...catalog.brands,
        if (existingBrand == null)
          {'id': brandId, 'name': brandName, 'sortOrder': 10000},
      ],
      'items': [...catalog.items, ...addedItems],
      'variants': [...catalog.variants, ...addedVariants],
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
    title: Text('添加${widget.kind.label}'),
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
      FButton(onPress: _submit, child: const Text('添加')),
    ],
  );
}
