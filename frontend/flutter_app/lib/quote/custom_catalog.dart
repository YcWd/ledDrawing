import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

typedef CatalogRow = Map<String, dynamic>;

class CustomQuoteCatalog {
  const CustomQuoteCatalog([this.data = const {}]);

  final CatalogRow data;

  static List<CatalogRow> rows(Object? value) =>
      (value as List? ?? const []).cast<CatalogRow>();

  List<CatalogRow> get brands => rows(data['brands']);
  List<CatalogRow> get items => rows(data['items']);
  List<CatalogRow> get variants => rows(data['variants']);
  List<int> get loadTiers =>
      (data['loadTiers'] as List? ?? const []).cast<int>();

  bool get isEmpty => items.isEmpty && loadTiers.isEmpty;

  CatalogRow get writableData => {
    'brands': brands,
    'items': items,
    'variants': variants,
    'loadTiers': loadTiers,
  };

  bool contains(CustomQuoteCatalog other) {
    final ids = items.map((row) => row['id']).toSet();
    return other.items.every((row) => ids.contains(row['id'])) &&
        loadTiers.toSet().containsAll(other.loadTiers);
  }

  CustomQuoteCatalog including(CustomQuoteCatalog saved) => CustomQuoteCatalog({
    'loadTiers': {...loadTiers, ...saved.loadTiers}.toList()..sort(),
    for (final (key, id) in [
      ('brands', 'id'),
      ('items', 'id'),
      ('variants', 'sku'),
    ])
      key: {
        for (final row in [...rows(data[key]), ...rows(saved.data[key])])
          row[id]: row,
      }.values.toList(),
  });

  CatalogRow merge(CatalogRow catalog) {
    final byItem = <Object?, List<CatalogRow>>{};
    for (final variant in variants) {
      (byItem[variant['itemId']] ??= []).add(variant);
    }
    final localItems = [
      for (final item in items)
        {...item, 'variants': byItem[item['id']] ?? const <CatalogRow>[]},
    ];
    return {
      ...catalog,
      'brands': [...rows(catalog['brands']), ...brands],
      'models': [
        ...rows(catalog['models']),
        ...localItems.where((row) => row['kind'] == 'module'),
      ],
      'options': [
        ...rows(catalog['options']),
        ...localItems.where((row) => row['kind'] != 'module'),
      ],
    };
  }

  CatalogRow? forSelection(
    Object? moduleSku,
    Object? controlBrand,
    Object? powerBrand,
  ) {
    final moduleItem = variants
        .where((row) => row['sku'] == moduleSku)
        .firstOrNull?['itemId'];
    final selected = items
        .where(
          (row) => switch (row['kind']) {
            'module' => row['id'] == moduleItem,
            'power' => row['brandId'] == powerBrand,
            _ => row['brandId'] == controlBrand,
          },
        )
        .toList();
    if (selected.isEmpty) return null;
    final ids = selected.map((row) => row['id']).toSet();
    final brandIds = selected.map((row) => row['brandId']).toSet();
    return {
      'items': selected,
      'brands': brands.where((row) => brandIds.contains(row['id'])).toList(),
      'variants': variants.where((row) => ids.contains(row['itemId'])).toList(),
    };
  }

  Future<void> save() async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final temp = await file.parent.createTemp('quote-catalog-');
    try {
      final pending = File('${temp.path}/catalog.json');
      await pending.writeAsString(jsonEncode(data), flush: true);
      await pending.rename(file.path);
    } finally {
      await temp.delete(recursive: true);
    }
  }

  static Future<CustomQuoteCatalog> read() async {
    final file = await _file();
    if (!await file.exists()) return const CustomQuoteCatalog();
    return CustomQuoteCatalog(
      jsonDecode(await file.readAsString()) as CatalogRow,
    );
  }

  static Future<File> _file() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}/custom-quote-catalog.json');
  }
}
