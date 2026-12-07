import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

part 'calculation_layout.dart';

typedef _Json = Map<String, dynamic>;

class QuoteCalculationError implements Exception {
  const QuoteCalculationError(this.code);

  final String code;
}

Never _reject(String code) => throw QuoteCalculationError(code);

_Json _record(Object? value, String code) =>
    value is _Json ? value : _reject(code);

List<_Json> _rows(Object? value) => (value as List).cast<_Json>();

int _integer(Object? value, int min, int max, String code) =>
    value is int && value >= min && value <= max ? value : _reject(code);

const _versionKeys = [
  'channel',
  'releaseVersion',
  'catalogVersion',
  'priceVersion',
  'rulesVersion',
];

/// The server uses the same canonical JSON when checking a local calculation.
String quoteCalculationHash(Map<String, dynamic> result) =>
    sha256.convert(utf8.encode(jsonEncode(_canonical(result)))).toString();

Future<({Map<String, dynamic> result, String? hash})> previewLocalQuote(
  Map<String, dynamic> catalog,
  Map<String, dynamic> input, {
  required bool signedIn,
}) => Isolate.run(() {
  final result = calculateLocalQuote(catalog, input, signedIn: signedIn);
  return (
    result: result,
    hash: signedIn && result['status'] == 'priced'
        ? quoteCalculationHash(result)
        : null,
  );
});

Object? _canonical(Object? value) => switch (value) {
  _Json() => {
    for (final key in value.keys.toList()..sort()) key: _canonical(value[key]),
  },
  List() => value.map(_canonical).toList(),
  _ => value,
};

/// Calculates from a versioned catalog and the current form without network I/O.
Map<String, dynamic> calculateLocalQuote(
  Map<String, dynamic> catalog,
  Map<String, dynamic> input, {
  required bool signedIn,
}) {
  final data = _record(catalog['calculation'], 'CALCULATION_UNAVAILABLE');
  if (data['schema'] != 1) _reject('CALCULATION_UNAVAILABLE');
  final publicPricing = data['publicPricing'] as _Json;
  final pricing = signedIn ? data['accountPricing'] as _Json? : publicPricing;
  final prices = pricing?['prices'] as _Json? ?? const {};
  final publicPrices = publicPricing['prices'] as _Json;
  final visible =
      (signedIn && input['manualPricing'] == true) ||
      pricing?['visible'] == true;
  final rules = data['rules'] as _Json;
  final defaults = rules['defaultSkus'] as _Json;
  final estimates = rules['catalogEstimates'] == true;

  final custom = input['customCatalog'] == null
      ? null
      : _record(input['customCatalog'], 'INVALID_CUSTOM_CATALOG');
  final customItems = custom == null ? <_Json>[] : _rows(custom['items']);
  final customVariants = custom == null ? <_Json>[] : _rows(custom['variants']);
  final customBrands = custom == null ? <_Json>[] : _rows(custom['brands']);
  if (customItems.length > 80 ||
      customVariants.length > 80 ||
      customBrands.length > 3) {
    _reject('INVALID_CUSTOM_CATALOG');
  }
  final brands = {
    ...data['brands'] as List,
    ...customBrands.map((row) => row['id']),
  };
  final items = {
    for (final row in [..._rows(data['items']), ...customItems])
      if (row['active'] == true) row['id']: row,
  };
  final variants = {
    for (final row in [..._rows(data['variants']), ...customVariants])
      if (row['active'] == true && items.containsKey(row['itemId']))
        row['sku']: row,
  };
  final customSkus = customVariants.map((row) => row['sku']).toSet();
  Object? kindOf(_Json row) => items[row['itemId']]!['kind'];
  Object? brandOf(_Json row) => items[row['itemId']]!['brandId'];
  final compatibility = [..._rows(data['compatibility'])];

  void addCustomLinks(
    String fromKind,
    String toKind,
    String relation,
    bool Function(_Json, _Json) matches,
  ) {
    final targets = variants.values
        .where((row) => kindOf(row) == toKind)
        .toList();
    final localTargets = targets.where(
      (row) => customSkus.contains(row['sku']),
    );
    for (final from in variants.values.where(
      (row) => kindOf(row) == fromKind,
    )) {
      for (final to
          in customSkus.contains(from['sku']) ? targets : localTargets) {
        if (matches(from, to)) {
          compatibility.add({
            'fromSku': from['sku'],
            'toSku': to['sku'],
            'relation': relation,
          });
        }
      }
    }
  }

  if (customSkus.isNotEmpty) {
    addCustomLinks('module', 'power', 'module_power', (module, power) {
      final voltage = _spec(module)['voltage'];
      return voltage != null &&
          double.parse(voltage) ==
              double.tryParse('${_spec(power)['voltage']}');
    });
    addCustomLinks('module', 'receiver', 'module_receiver', (module, receiver) {
      final connector = _spec(module)['connector'];
      return connector is String && connector == _spec(receiver)['connector'];
    });
    addCustomLinks(
      'receiver',
      'processor',
      'receiver_processor',
      (receiver, processor) => brandOf(receiver) == brandOf(processor),
    );
  }
  final links = {
    for (final link in compatibility)
      (link['fromSku'], link['toSku'], link['relation']),
  };
  bool linked(Object? from, Object? to, String relation) =>
      links.contains((from, to, relation));

  _Json byKind(Object? sku, Object? kind) {
    final variant = variants[sku];
    if (variant == null || kindOf(variant) != kind) {
      _reject('VARIANT_UNAVAILABLE');
    }
    return variant;
  }

  final module = byKind(input['moduleSku'] ?? defaults['module'], 'module');
  final moduleSpec = _spec(module);
  final screen = _layoutScreen(
    _record(input['layout'], 'INVALID_DIMENSION'),
    moduleSpec,
  );
  final modules = screen['modules'] as int;
  final issues = <_Json>[];
  final lines = <_Json>[];
  final equipment = <String, _Json>{};
  void warn(String code, Object? field) =>
      issues.add({'code': code, 'field': field, 'severity': 'warning'});

  void add(String key, String group, _Json variant, Object? quantity) {
    if (!estimates && variant['referenceOnly'] == true && key != 'spares') {
      warn('SPEC_REVIEW_REQUIRED', key);
    }
    lines.add({
      'lineKey': key,
      'group': group,
      'sku': variant['sku'],
      'itemId': variant['itemId'],
      'name': items[variant['itemId']]!['name'],
      'specification': variant['name'],
      'unit': variant['unit'],
      'quantity': quantity?.toString(),
      'baseFen': visible ? prices[variant['sku']] : null,
    });
  }

  void unlisted(
    String key,
    String name,
    String unit,
    int quantity, {
    String specification = '',
  }) {
    lines.add({
      'lineKey': key,
      'group': 'equipment',
      'sku': null,
      'name': name,
      'specification': specification,
      'unit': unit,
      'quantity': quantity.toString(),
      'baseFen': null,
    });
  }

  final controlBrand = input['controlBrandId'];
  final powerBrand = input['powerBrandId'];
  for (final value in [controlBrand, powerBrand]) {
    if (value != null && value != '' && !brands.contains(value)) {
      _reject('INVALID_FILTER');
    }
  }
  bool brandMatches(_Json variant, Object? brand) =>
      brand == null || brand == '' || brandOf(variant) == brand;
  final chosen = _record(
    input['equipmentSkus'] ?? <String, dynamic>{},
    'VARIANT_UNAVAILABLE',
  );
  final choices = _record(
    input['equipmentChoices'] ?? <String, dynamic>{},
    'INVALID_EQUIPMENT_CHOICE',
  );
  const structuralKinds = ['structure', 'cabinet', 'distribution'];
  const kinds = ['power', 'receiver', 'processor', ...structuralKinds];
  for (final entry in chosen.entries) {
    if (!kinds.contains(entry.key)) _reject('VARIANT_UNAVAILABLE');
    byKind(entry.value, entry.key);
  }
  for (final entry in choices.entries) {
    if (!kinds.contains(entry.key) ||
        !['default', 'specific', 'own'].contains(entry.value) ||
        (entry.value == 'specific' && chosen[entry.key] == null)) {
      _reject('INVALID_EQUIPMENT_CHOICE');
    }
  }
  Object? selection(String kind) => chosen[kind] ?? defaults[kind];
  bool own(String kind) =>
      choices[kind] == 'own' ||
      (structuralKinds.contains(kind) && selection(kind) == null);

  add('module', 'screen', module, modules);
  final spares = _integer(
    input['spareBps'] ?? rules['spareBps'],
    0,
    10000,
    'INVALID_SPARE_RATE',
  );
  if (spares != 0) {
    add('spares', 'screen', module, _ceil(modules * spares, 10000));
  }
  final cabinetSku = selection('cabinet');
  final cabinet = cabinetSku == null ? null : byKind(cabinetSku, 'cabinet');
  final suppliedCabinet = cabinet != null && !own('cabinet');
  final factoryCabinet =
      estimates &&
      (double.parse(moduleSpec['widthMm']) - 600).abs() < 0.01 &&
      (double.parse(moduleSpec['heightMm']) - 337.5).abs() < 0.01;
  if (suppliedCabinet &&
      !(estimates && cabinet['referenceOnly'] == true) &&
      !linked(module['sku'], cabinetSku, 'module_cabinet')) {
    warn('NO_COMPATIBLE_DEVICE', 'cabinet');
  }

  final drawing = input['drawingPower'] == null
      ? null
      : _record(input['drawingPower'], 'INVALID_POWER_CONFIG');
  final expectedVoltage = drawing?['voltage'] ?? moduleSpec['voltage'];
  const powerError = 'INVALID_POWER_CONFIG';
  BigInt powerDecimal(Object? value) => _decimal(value, powerError);
  bool voltageMatches(_Json row) =>
      expectedVoltage == null ||
      powerDecimal(expectedVoltage) == powerDecimal(_spec(row)['voltage']);
  final compatiblePower = _sorted(
    variants.values.where(
      (row) =>
          kindOf(row) == 'power' &&
          row['referenceOnly'] != true &&
          brandMatches(row, powerBrand) &&
          voltageMatches(row) &&
          linked(module['sku'], row['sku'], 'module_power'),
    ),
    (a, b) => _firstOrder([
      (b['sku'] == defaults['power'] ? 1 : 0) -
          (a['sku'] == defaults['power'] ? 1 : 0),
      (a['sortOrder'] as int).compareTo(b['sortOrder']),
      _compareSku(a['sku'], b['sku']),
    ]),
  );
  final power = chosen['power'] != null
      ? byKind(chosen['power'], 'power')
      : own('power')
      ? null
      : compatiblePower.firstOrNull;

  if (factoryCabinet ||
      (suppliedCabinet && _spec(cabinet)['integratedPower'] == true)) {
    equipment['power'] = {'status': 'included', 'quantity': 0};
  } else if (estimates) {
    final defaultPower = variants[defaults['power']];
    final brand = powerBrand != null && powerBrand != ''
        ? powerBrand
        : defaultPower == null
        ? null
        : brandOf(defaultPower);
    final catalogPower = own('power')
        ? null
        : chosen['power'] != null
        ? power
        : defaultPower != null && brandMatches(defaultPower, brand)
        ? defaultPower
        : _sorted(
            variants.values.where(
              (row) => kindOf(row) == 'power' && brandMatches(row, brand),
            ),
            (a, b) => _firstOrder([
              _comparePrice(publicPrices[a['sku']], publicPrices[b['sku']]),
              (a['sortOrder'] as int).compareTo(b['sortOrder']),
            ]),
          ).firstOrNull;
    final capacity = _integer(
      drawing?['modulesPerSupply'] ?? input['loadTier'] ?? rules['loadTier'],
      1,
      32,
      powerError,
    );
    final quantity = own('power') ? 0 : _ceil(modules, capacity);
    final watts = (catalogPower?['spec'] as _Json?)?['watts'];
    equipment['power'] = {
      'status': own('power')
          ? 'own'
          : catalogPower != null
          ? 'selected'
          : 'unavailable',
      'sku': catalogPower?['sku'],
      'quantity': quantity,
      'capacity': capacity,
      'ratedWatts': watts == null
          ? null
          : _asDecimal(powerDecimal(watts) * BigInt.from(quantity)),
    };
    if (catalogPower != null) {
      add('power', 'equipment', catalogPower, quantity);
    } else if (!own('power')) {
      unlisted('power', '开关电源', '台', quantity);
    }
  } else if ((drawing != null && power?['referenceOnly'] != true) ||
      (power != null &&
          power['referenceOnly'] != true &&
          moduleSpec['watts'] != null)) {
    final powerSpec = power == null ? null : _spec(power);
    final plan = _powerPlan(screen, {
      'supplyWatts': drawing?['supplyWatts'] ?? powerSpec?['watts'],
      'moduleWatts': drawing?['moduleWatts'] ?? moduleSpec['watts'],
      'loadBps': drawing?['loadBps'] ?? input['loadBps'] ?? 8000,
      'modulesPerSupply':
          drawing?['modulesPerSupply'] ??
          input['loadTier'] ??
          rules['loadTier'],
      'groupColumns': drawing?['groupColumns'] ?? 3,
      'ratedModules': powerSpec?['maxModules'],
    });
    if (plan == null) warn('CAPACITY_EXCEEDED', 'power');
    final voltageMismatch =
        powerSpec?['voltage'] != null &&
        moduleSpec['voltage'] != null &&
        powerDecimal(moduleSpec['voltage']) !=
            powerDecimal(powerSpec!['voltage']);
    if (!own('power') &&
        (power == null ||
            !linked(module['sku'], power['sku'], 'module_power') ||
            voltageMismatch)) {
      warn('NO_COMPATIBLE_DEVICE', 'power');
    }
    if (drawing != null &&
        power != null &&
        power['referenceOnly'] != true &&
        moduleSpec['watts'] != null &&
        (powerDecimal(drawing['supplyWatts']) !=
                powerDecimal(powerSpec!['watts']) ||
            powerDecimal(drawing['voltage']) !=
                powerDecimal(powerSpec['voltage']) ||
            powerDecimal(drawing['moduleWatts']) !=
                powerDecimal(moduleSpec['watts']))) {
      warn('DRAWING_POWER_SPEC_MISMATCH', 'power');
    }
    equipment['power'] = {
      'status': own('power')
          ? 'own'
          : plan != null && power != null
          ? 'selected'
          : 'unavailable',
      'sku': power?['sku'],
      ...?plan,
    };
    if (power != null && !own('power')) {
      add('power', 'equipment', power, plan?['quantity']);
    }
  } else {
    equipment['power'] = {
      'status': own('power') ? 'own' : 'unavailable',
      'quantity': null,
    };
    if (!own('power')) {
      final reference =
          power ??
          variants.values
              .where(
                (row) =>
                    row['referenceOnly'] == true &&
                    kindOf(row) == 'power' &&
                    brandMatches(row, powerBrand) &&
                    ((powerBrand != null && powerBrand != '') ||
                        row['sku'] == defaults['power']),
              )
              .firstOrNull;
      if (reference != null) {
        equipment['power'] = {
          'status': 'needs_review',
          'quantity': null,
          'sku': reference['sku'],
        };
        add('power', 'equipment', reference, null);
      } else {
        warn('NO_COMPATIBLE_DEVICE', 'power');
      }
    }
  }

  final mode = input['controlMode'] ?? rules['controlMode'];
  if (!['sync', 'async', 'dual'].contains(mode)) {
    _reject('INVALID_CONTROL_MODE');
  }
  _Control? control;
  var pairedControl = false;
  if (estimates) {
    final defaultReceiver = variants[defaults['receiver']];
    final brand = controlBrand != null && controlBrand != ''
        ? controlBrand
        : defaultReceiver == null
        ? null
        : brandOf(defaultReceiver);
    List<_Json> candidates(String kind) => _sorted(
      variants.values.where(
        (row) =>
            kindOf(row) == kind &&
            brandMatches(row, brand) &&
            (chosen[kind] == null || row['sku'] == chosen[kind]),
      ),
      (a, b) => _firstOrder([
        (items[a['itemId']]!['sortOrder'] as int).compareTo(
          items[b['itemId']]!['sortOrder'],
        ),
        (a['sortOrder'] as int).compareTo(b['sortOrder']),
      ]),
    );
    control = _selectCatalogControl(
      screen,
      candidates('receiver'),
      candidates('processor'),
      moduleSpec['connector'],
      mode,
    );
  } else {
    final receivers = <Object?, _Json>{};
    final processors = <Object?, _Json>{};
    for (final row in variants.values) {
      if (row['referenceOnly'] == true || !brandMatches(row, controlBrand)) {
        continue;
      }
      final kind = kindOf(row);
      final sku = row['sku'];
      if (kind == 'receiver' &&
          (chosen['receiver'] == null || chosen['receiver'] == sku) &&
          (!own('receiver') || chosen['receiver'] != null) &&
          _spec(row)['connector'] == moduleSpec['connector'] &&
          linked(module['sku'], sku, 'module_receiver')) {
        receivers[sku] = row;
      }
      if (kind == 'processor' &&
          (chosen['processor'] == null || chosen['processor'] == sku) &&
          (!own('processor') || chosen['processor'] != null) &&
          (_spec(row)['controlModes'] as List).any(
            (value) => value == mode || value == 'dual',
          )) {
        processors[sku] = row;
      }
    }
    int? selectedCost;
    for (final link in compatibility) {
      if (link['relation'] != 'receiver_processor') continue;
      final receiver = receivers[link['fromSku']];
      final processor = processors[link['toSku']];
      if (receiver == null || processor == null) continue;
      pairedControl = true;
      final plan = _controlPlan(screen, receiver, processor);
      if (plan == null) continue;
      final receiverPrice = visible ? prices[receiver['sku']] as int? : null;
      final processorPrice = visible ? prices[processor['sku']] as int? : null;
      final count = plan['receiverCount'] as int;
      final cost = receiverPrice == null || processorPrice == null
          ? null
          : receiverPrice * count + processorPrice;
      final current = control;
      if (current == null ||
          _firstOrder([
                count.compareTo(current.plan['receiverCount']),
                _comparePrice(cost, selectedCost),
                _compareSku(receiver['sku'], current.receiver!['sku']),
                _compareSku(processor['sku'], current.processor!['sku']),
              ]) <
              0) {
        control = (receiver: receiver, processor: processor, plan: plan);
        selectedCost = cost;
      }
    }
  }

  final includedReceiver =
      factoryCabinet ||
      (suppliedCabinet && _spec(cabinet)['integratedReceiver'] == true);
  if (control != null) {
    final (receiver: receiver, processor: processor, plan: plan) = control;
    equipment['control'] = {
      ...plan,
      'receiverSku': receiver?['sku'],
      'processorSku': processor?['sku'],
      'receiverStatus': includedReceiver
          ? 'included'
          : own('receiver')
          ? 'own'
          : receiver != null
          ? 'selected'
          : 'unavailable',
      'processorStatus': own('processor')
          ? 'own'
          : processor != null
          ? 'selected'
          : 'unavailable',
      'reason': estimates
          ? 'CATALOG_ESTIMATE'
          : 'COMPATIBILITY_AND_PIXEL_CAPACITY',
    };
    if (!includedReceiver && !own('receiver')) {
      if (receiver != null) {
        add('receiver', 'equipment', receiver, plan['receiverCount']);
      } else {
        unlisted('receiver', '接收卡', '张', plan['receiverCount']);
      }
    }
    if (!own('processor')) {
      if (processor != null) {
        add('processor', 'equipment', processor, 1);
      } else {
        unlisted('processor', '视频处理器', '台', 1, specification: '商品未入库，请联系客服');
      }
    }
  } else {
    equipment['control'] = {
      'receiverStatus': includedReceiver
          ? 'included'
          : own('receiver')
          ? 'own'
          : 'unavailable',
      'processorStatus': own('processor') ? 'own' : 'unavailable',
    };
    if (!own('receiver') || !own('processor')) {
      warn(
        pairedControl ? 'CAPACITY_EXCEEDED' : 'NO_COMPATIBLE_DEVICE',
        'control',
      );
    }
  }

  for (final kind in structuralKinds) {
    final sku = selection(kind);
    equipment[kind] = {'status': own(kind) ? 'own' : 'selected', 'sku': sku};
    if (own(kind)) continue;
    final variant = byKind(sku, kind);
    final spec = _spec(variant);
    const dimensionError = 'INVALID_DIMENSION';
    BigInt dimension(Object? value) => _decimal(value, dimensionError);
    Object? quantity = '1';
    if (kind == 'structure') {
      quantity = screen['structureAreaM2'];
      if (quantity == null && estimates && spec['borderMm'] != null) {
        final border =
            BigInt.two *
            _decimal(spec['borderMm'], dimensionError, allowZero: true);
        quantity = _asDecimal(
          (dimension(screen['widthMm']) + border) *
              (dimension(screen['heightMm']) + border),
          18,
        );
      }
    }
    if (kind == 'cabinet') {
      quantity = variant['unit'] == '㎡'
          ? screen['areaM2']
          : variant['referenceOnly'] == true
          ? null
          : _ceilBig(dimension(screen['widthMm']), dimension(spec['widthMm'])) *
                _ceilBig(
                  dimension(screen['heightMm']),
                  dimension(spec['heightMm']),
                );
    }
    final ratedWatts = equipment['power']?['ratedWatts'];
    if (kind == 'distribution' &&
        spec['capacityKw'] != null &&
        ratedWatts != null &&
        powerDecimal(ratedWatts) >
            powerDecimal(spec['capacityKw']) * BigInt.from(1000)) {
      warn('CAPACITY_EXCEEDED', 'distribution');
    }
    if (quantity == null) warn('MISSING_BORDER', kind);
    add(kind, 'equipment', variant, quantity);
  }

  final accessories = _record(
    input['accessories'] ?? <String, dynamic>{},
    'INVALID_ACCESSORIES',
  );
  final accessoryRules = _rows(rules['accessories']);
  if (accessories.entries.any(
    (entry) =>
        entry.value is! bool ||
        !accessoryRules.any((rule) => rule['kind'] == entry.key),
  )) {
    _reject('INVALID_ACCESSORIES');
  }
  for (final rule in accessoryRules) {
    final kind = rule['kind'];
    if (factoryCabinet || (accessories[kind] ?? rule['enabled']) != true) {
      continue;
    }
    final quantity = switch (kind) {
      'magnet' || 'ribbon' => modules,
      'network' || 'power5v' => control?.plan['receiverCount'],
      'power220v' => equipment['power']!['quantity'],
      _ => null,
    };
    if (quantity == null) warn('ACCESSORY_QUANTITY_UNKNOWN', kind);
    if (quantity != 0) {
      add(
        'accessory:$kind',
        'accessories',
        byKind(rule['sku'], 'accessory'),
        quantity,
      );
    }
  }

  final validityDays = _integer(
    input['validityDays'] ?? rules['validityDays'],
    1,
    365,
    'INVALID_VALIDITY',
  );
  _addCustomLines(lines, input['customItems'], screen['areaM2'], visible);
  final markupBps = _integer(
    input['markupBps'] ?? rules['markupBps'],
    0,
    10000,
    'INVALID_MARKUP',
  );
  final taxBps = _integer(
    input['taxBps'] ?? rules['taxBps'],
    0,
    2500,
    'INVALID_TAX',
  );
  final technicalReview = issues.isNotEmpty;
  final (items: output, summary: summary, missing: missing) = _calculateAmounts(
    lines,
    screen['areaM2'],
    markupBps,
    taxBps,
    _record(input['overrides'] ?? <String, dynamic>{}, 'INVALID_OVERRIDE'),
    visible,
  );
  if (missing) {
    for (final row in output.where((row) => row['unitPriceFen'] == null)) {
      warn('MISSING_PRICE', row['lineKey']);
    }
  }
  return {
    'versions': {for (final key in _versionKeys) key: catalog[key]},
    'validityDays': validityDays,
    'screen': screen,
    'equipment': equipment,
    'items': output,
    'issues': issues,
    'summary': technicalReview ? null : summary,
    'priceVisibility': visible ? 'visible' : 'hidden',
    'status': technicalReview
        ? 'needs_review'
        : summary != null
        ? 'priced'
        : 'unpriced',
  };
}

int _comparePrice(int? a, int? b) =>
    a == null ? (b == null ? 0 : 1) : (b == null ? -1 : a.compareTo(b));

int _firstOrder(List<int> orders) =>
    orders.where((order) => order != 0).firstOrNull ?? 0;

// Catalog identifiers use ASCII letters, digits, underscores and hyphens.
int _compareSku(String a, String b) {
  String key(String value) =>
      value.toLowerCase().replaceAll('_', '!').replaceAll('-', '"');
  final order = key(a).compareTo(key(b));
  if (order != 0) return order;
  for (var i = 0; i < a.length; i++) {
    final order = b.codeUnitAt(i).compareTo(a.codeUnitAt(i));
    if (order != 0) return order;
  }
  return 0;
}

List<T> _sorted<T>(Iterable<T> rows, int Function(T, T) compare) {
  final indexed = rows.indexed.toList();
  indexed.sort((a, b) {
    final order = compare(a.$2, b.$2);
    return order == 0 ? a.$1.compareTo(b.$1) : order;
  });
  return indexed.map((row) => row.$2).toList();
}

void _addCustomLines(
  List<_Json> lines,
  Object? input,
  String area,
  bool visible,
) {
  const code = 'INVALID_CUSTOM_ITEM';
  final custom = input ?? const [];
  if (custom is! List || custom.length > 24) _reject(code);
  if (custom.isNotEmpty && !visible) _reject('PRICE_FORBIDDEN');
  final ids = <String>{};
  const units = ['个', '张', '台', '套', '根', '米', '㎡', '项', '次', '条'];
  for (final value in custom) {
    final row = _record(value, code);
    final id = row['id'], name = row['name'], notes = row['notes'];
    if (id is! String ||
        !RegExp(r'^[a-zA-Z0-9_-]{1,40}$').hasMatch(id) ||
        !ids.add(id) ||
        name is! String ||
        name.trim().isEmpty ||
        name.length > 120 ||
        !units.contains(row['unit']) ||
        (notes != null && (notes is! String || notes.length > 240))) {
      _reject(code);
    }
    final quantity = row['quantityMode'] == 'screen_area'
        ? area
        : row['quantity'];
    if (_quantity(quantity) == BigInt.zero) _reject('INVALID_QUANTITY');
    lines.add({
      'lineKey': 'custom:$id',
      'group': 'custom',
      'sku': null,
      'name': name.trim(),
      'specification': (notes as String?)?.trim() ?? '',
      'unit': row['unit'],
      'quantity': quantity,
      'baseFen': _integer(row['unitPriceFen'], 0, 100000000000, code),
    });
  }
}

({List<_Json> items, _Json? summary, bool missing}) _calculateAmounts(
  List<_Json> lines,
  String area,
  int markupBps,
  int taxBps,
  _Json overrides,
  bool visible,
) {
  final allowed = lines.map((row) => row['lineKey']).toSet();
  if (!overrides.keys.every(allowed.contains)) _reject('INVALID_OVERRIDE');
  if (!visible && overrides.isNotEmpty) _reject('PRICE_FORBIDDEN');
  final output = <_Json>[];
  var subtotal = BigInt.zero;
  var missing = false;
  for (final source in lines) {
    final line = Map<String, dynamic>.of(source);
    final base = line.remove('baseFen') as int?;
    output.add(line);
    if (!visible) continue;
    final key = line['lineKey'];
    final price = overrides.containsKey(key)
        ? BigInt.from(
            _integer(overrides[key], 0, 100000000000, 'INVALID_OVERRIDE'),
          )
        : base == null
        ? null
        : _round(BigInt.from(base) * BigInt.from(10000 + markupBps), _basis);
    final amount = price == null || line['quantity'] == null
        ? null
        : _round(_quantity(line['quantity']) * price, _areaScale);
    if (amount == null) {
      missing = true;
    } else {
      subtotal += amount;
    }
    if (subtotal > BigInt.from(799999999999999)) {
      _reject('AMOUNT_LIMIT_EXCEEDED');
    }
    line['unitPriceFen'] = price?.toInt();
    line['amountFen'] = amount?.toInt();
  }
  if (!visible || missing) {
    return (items: output, summary: null, missing: missing);
  }
  final tax = _round(subtotal * BigInt.from(taxBps), _basis);
  final total = subtotal + tax;
  final average = _round(total * _areaScale, _quantity(area));
  if (average > BigInt.from(999999999999999)) _reject('AMOUNT_LIMIT_EXCEEDED');
  return (
    items: output,
    missing: false,
    summary: {
      'subtotalFen': subtotal.toInt(),
      'taxFen': tax.toInt(),
      'totalFen': total.toInt(),
      'averageFenPerM2': average.toInt(),
      'markupBps': markupBps,
      'taxBps': taxBps,
      'roundingAdjustmentFen': 0,
    },
  );
}
