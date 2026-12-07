part of 'calculation.dart';

final _scale = BigInt.from(1000000);
final _areaScale = _scale.pow(3);
final _basis = BigInt.from(10000);
final _dimensionPattern = RegExp(r'^(?:0|[1-9]\d{0,6})(?:\.\d{1,6})?$');
final _quantityPattern = RegExp(r'^(?:0|[1-9]\d{0,14})(?:\.\d{1,18})?$');
const _catalogPixelsPerPort = 655000;

BigInt _round(BigInt value, BigInt divisor) =>
    (value * BigInt.two + divisor) ~/ (BigInt.two * divisor);

int _ceil(int value, int divisor) => (value + divisor - 1) ~/ divisor;

BigInt _ceilBig(BigInt value, BigInt divisor) =>
    (value + divisor - BigInt.one) ~/ divisor;

BigInt _scaled(String value, int digits, BigInt scale) {
  final parts = value.split('.');
  final fraction = parts.length == 2 ? parts[1] : '';
  return BigInt.parse(parts[0]) * scale +
      BigInt.parse(fraction.padRight(digits, '0'));
}

BigInt _decimal(Object? value, String code, {bool allowZero = false}) {
  if (value is! String || !_dimensionPattern.hasMatch(value)) _reject(code);
  final result = _scaled(value, 6, _scale);
  if (!allowZero && result == BigInt.zero) _reject(code);
  return result;
}

BigInt _quantity(Object? value) {
  if (value is! String || !_quantityPattern.hasMatch(value)) {
    _reject('INVALID_QUANTITY');
  }
  return _scaled(value, 18, _areaScale);
}

String _asDecimal(BigInt value, [int digits = 6]) {
  final scale = digits == 6 ? _scale : _areaScale;
  final absolute = value.abs();
  final fraction = (absolute % scale)
      .toString()
      .padLeft(digits, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '${value.isNegative ? '-' : ''}${absolute ~/ scale}${fraction.isEmpty ? '' : '.$fraction'}';
}

_Json _spec(_Json row) => row['spec'] as _Json;

int _nearest(BigInt target, BigInt module) {
  final whole = target ~/ module;
  return math.max(
    1,
    (whole +
            ((target % module) * BigInt.two > module
                ? BigInt.one
                : BigInt.zero))
        .toInt(),
  );
}

_Json _layoutScreen(_Json layout, _Json spec) {
  const code = 'INVALID_DIMENSION';
  if (layout.containsKey('direction') &&
      !['horizontal', 'vertical'].contains(layout['direction'])) {
    _reject(code);
  }
  final vertical = layout['direction'] == 'vertical';
  final width = _decimal(spec[vertical ? 'heightMm' : 'widthMm'], code);
  final height = _decimal(spec[vertical ? 'widthMm' : 'heightMm'], code);
  if ((layout.containsKey('moduleWidthMm') &&
          _decimal(layout['moduleWidthMm'], code) != width) ||
      (layout.containsKey('moduleHeightMm') &&
          _decimal(layout['moduleHeightMm'], code) != height)) {
    _reject('DRAWING_MODULE_MISMATCH');
  }
  final int cols, rows;
  BigInt? targetWidth, targetHeight;
  switch (layout['mode']) {
    case 'target_size':
      targetWidth = _decimal(layout['widthMm'], code);
      targetHeight = _decimal(layout['heightMm'], code);
      cols = _nearest(targetWidth, width);
      rows = _nearest(targetHeight, height);
    case 'locked_grid':
      cols = _integer(layout['cols'], 1, 1000, code);
      rows = _integer(layout['rows'], 1, 1000, code);
    default:
      _reject(code);
  }
  if (cols > 1000 || rows > 1000 || cols * rows > 100000) {
    _reject('CAPACITY_EXCEEDED');
  }
  final widthMm = BigInt.from(cols) * width;
  final heightMm = BigInt.from(rows) * height;
  final border = layout['borderMm'] == null
      ? null
      : _decimal(layout['borderMm'], code, allowZero: true);
  final widthPxPerModule = spec[vertical ? 'heightPx' : 'widthPx'] as int;
  final heightPxPerModule = spec[vertical ? 'widthPx' : 'heightPx'] as int;
  final widthPx = cols * widthPxPerModule;
  final heightPx = rows * heightPxPerModule;
  final pixels = BigInt.from(widthPx) * BigInt.from(heightPx);
  if (pixels > BigInt.from(9007199254740991)) _reject('CAPACITY_EXCEEDED');
  return {
    'cols': cols,
    'rows': rows,
    'modules': cols * rows,
    'direction': vertical ? 'vertical' : 'horizontal',
    'moduleWidthMm': _asDecimal(width),
    'moduleHeightMm': _asDecimal(height),
    'moduleWidthPx': widthPxPerModule,
    'moduleHeightPx': heightPxPerModule,
    'widthPx': widthPx,
    'heightPx': heightPx,
    'totalPixels': pixels.toInt(),
    'widthMm': _asDecimal(widthMm),
    'heightMm': _asDecimal(heightMm),
    'areaM2': _asDecimal(widthMm * heightMm, 18),
    'borderMm': border == null ? null : _asDecimal(border),
    'structureAreaM2': border == null
        ? null
        : _asDecimal(
            (widthMm + BigInt.two * border) * (heightMm + BigInt.two * border),
            18,
          ),
    'targetWidthMm': targetWidth == null ? null : _asDecimal(targetWidth),
    'targetHeightMm': targetHeight == null ? null : _asDecimal(targetHeight),
    'widthDeltaMm': targetWidth == null
        ? null
        : _asDecimal(widthMm - targetWidth),
    'heightDeltaMm': targetHeight == null
        ? null
        : _asDecimal(heightMm - targetHeight),
  };
}

_Json? _powerPlan(_Json screen, _Json config) {
  const code = 'INVALID_POWER_CONFIG';
  final cols = screen['cols'] as int, rows = screen['rows'] as int;
  final tiers = _integer(config['modulesPerSupply'], 1, 32, code);
  final region = _integer(config['groupColumns'], 1, 3, code);
  final load = _integer(config['loadBps'], 1, 10000, code);
  final supply = _decimal(config['supplyWatts'], code);
  final module = _decimal(config['moduleWatts'], code);
  final rated = _integer(config['ratedModules'] ?? tiers, 1, 32, code);
  final capacity = math.min(
    math.min(tiers, rated),
    (supply * BigInt.from(load) ~/ (_basis * module)).toInt(),
  );
  if (capacity < 1) return null;
  var quantity = 0;
  for (var start = 0; start < cols; start += region) {
    quantity += _ceil(rows * math.min(region, cols - start), capacity);
  }
  return {
    'quantity': quantity,
    'capacity': capacity,
    'groupColumns': region,
    'regions': _ceil(cols, region),
    'moduleWatts': config['moduleWatts'],
    'supplyWatts': config['supplyWatts'],
    'ratedWatts': _asDecimal(supply * BigInt.from(quantity)),
    'totalModuleWatts': _asDecimal(module * BigInt.from(rows * cols)),
    'loadBps': load,
    'reason': 'REGIONAL_SNAKE_GROUPING',
  };
}

typedef _Control = ({_Json? receiver, _Json? processor, _Json plan});
typedef _Grid = ({int columns, int rows, int count, int unused});

_Json _partition(int row, int col, int rows, int cols, int pixels) => {
  'row': row,
  'col': col,
  'rows': rows,
  'cols': cols,
  'pixels': pixels,
};

_Json _appendPort(List<_Json> ports) {
  final port = <String, dynamic>{
    'port': ports.length + 1,
    'pixels': 0,
    'receivers': <int>[],
  };
  ports.add(port);
  return port;
}

_Json? _controlPlan(_Json screen, _Json receiver, _Json processor) {
  final r = _spec(receiver), p = _spec(processor);
  if (screen['widthPx'] > p['maxWidthPx'] ||
      screen['heightPx'] > p['maxHeightPx'] ||
      screen['totalPixels'] > p['maxPixels']) {
    return null;
  }
  final cols = screen['cols'] as int, rows = screen['rows'] as int;
  final w = screen['moduleWidthPx'] as int, h = screen['moduleHeightPx'] as int;
  final pixels = w * h;
  final pixelsPerPort = p['pixelsPerPort'] as int;
  final maxCells = math.min(r['maxPixels'] as int, pixelsPerPort) ~/ pixels;
  final maxColumns = math.min(
    math.min(cols, (r['maxWidthPx'] as int) ~/ w),
    maxCells,
  );
  _Json? best;
  for (var columns = 1; columns <= maxColumns; columns++) {
    final height = math.min(
      math.min(rows, (r['maxHeightPx'] as int) ~/ h),
      maxCells ~/ columns,
    );
    if (height < 1) continue;
    final count = _ceil(cols, columns) * _ceil(rows, height);
    if (count > 1000 || (best != null && count > best['receiverCount'])) {
      continue;
    }
    final partitions = <_Json>[], ports = <_Json>[];
    // Receivers stay in scan order and each receiver is assigned to a single port.
    for (var row = 0; row < rows; row += height) {
      for (var col = 0; col < cols; col += columns) {
        final partRows = math.min(height, rows - row);
        final partCols = math.min(columns, cols - col);
        final partPixels = partRows * partCols * pixels;
        partitions.add(_partition(row, col, partRows, partCols, partPixels));
        var port = ports.lastOrNull;
        if (port == null || port['pixels'] + partPixels > pixelsPerPort) {
          port = _appendPort(ports);
        }
        port['pixels'] += partPixels;
        (port['receivers'] as List<int>).add(partitions.length);
      }
    }
    if (ports.length > p['ports']) continue;
    if (best == null ||
        count < best['receiverCount'] ||
        ports.length < (best['ports'] as List).length) {
      best = {'receiverCount': count, 'partitions': partitions, 'ports': ports};
    }
  }
  return best;
}

_Grid _catalogReceiverGrid(_Json screen, _Json spec) {
  final cols = screen['cols'] as int, rows = screen['rows'] as int;
  final w = screen['moduleWidthPx'] as int, h = screen['moduleHeightPx'] as int;
  final width = (spec['moduleCols'] as int? ?? 1) * math.max<int>(1, 128 ~/ w);
  final height = math.min(
    spec['moduleRows'] as int? ?? 12,
    math.max(1, 1350 ~/ h),
  );
  final columns = _ceil(cols, width);
  var cardRows = _ceil(rows, height);
  while (cardRows < rows &&
      _ceil(rows, cardRows) * _ceil(cols, columns) * w * h >
          _catalogPixelsPerPort) {
    cardRows++;
  }
  final count = columns * cardRows;
  return (
    columns: columns,
    rows: cardRows,
    count: count,
    unused: count * width * height - cols * rows,
  );
}

_Json _catalogControlPlan(_Json screen, _Grid grid) {
  final cols = screen['cols'] as int, rows = screen['rows'] as int;
  final w = screen['moduleWidthPx'] as int, h = screen['moduleHeightPx'] as int;
  int size(int total, int count, int index) =>
      total ~/ count + (index >= count - total % count ? 1 : 0);
  final partitions = <_Json>[], ports = <_Json>[];
  _Json? previous;
  var row = 0;
  for (var y = 0; y < grid.rows; y++) {
    final partRows = size(rows, grid.rows, y);
    var col = 0;
    for (var x = 0; x < grid.columns; x++) {
      final partCols = size(cols, grid.columns, x);
      final pixels = partRows * partCols * w * h;
      final adjacent = x > 0 || grid.columns == 1;
      if (previous == null ||
          !adjacent ||
          previous['pixels'] + pixels > _catalogPixelsPerPort) {
        previous = _appendPort(ports);
      }
      partitions.add(_partition(row, col, partRows, partCols, pixels));
      previous['pixels'] += pixels;
      (previous['receivers'] as List<int>).add(partitions.length);
      col += partCols;
    }
    row += partRows;
  }
  return {
    'receiverCount': partitions.length,
    'partitions': partitions,
    'ports': ports,
  };
}

_Control _selectCatalogControl(
  _Json screen,
  List<_Json> receivers,
  List<_Json> processors,
  String? connector,
  Object? mode,
) {
  final matches = receivers.where((row) {
    final supported = _spec(row)['connector'] as String?;
    return connector == null ||
        connector.isEmpty ||
        supported == null ||
        supported
            .toUpperCase()
            .split(RegExp(r'[,/]'))
            .any((value) => value.trim() == connector.trim().toUpperCase());
  }).toList();
  final cards = _sorted(
    (matches.isEmpty ? receivers : matches).map(
      (row) => (row: row, grid: _catalogReceiverGrid(screen, _spec(row))),
    ),
    (a, b) => _firstOrder([
      a.grid.rows.compareTo(b.grid.rows),
      b.grid.count.compareTo(a.grid.count),
      a.grid.unused.compareTo(b.grid.unused),
    ]),
  );
  final card = cards.firstOrNull;
  final plan = _catalogControlPlan(
    screen,
    card?.grid ?? _catalogReceiverGrid(screen, {}),
  );
  final inMode = processors
      .where(
        (row) => (_spec(row)['controlModes'] as List?)?.contains(mode) == true,
      )
      .toList();
  final candidates = inMode.isEmpty ? processors : inMode;
  final withPorts = candidates
      .where((row) => _spec(row)['ports'] != null)
      .toList();
  final byCapacity = _sorted(
    candidates.where((row) => _spec(row)['maxPixels'] != null),
    (a, b) => (_spec(a)['maxPixels'] as int).compareTo(_spec(b)['maxPixels']),
  );
  final ports = (plan['ports'] as List).cast<_Json>();
  final overflow = ports.any((port) => port['pixels'] > _catalogPixelsPerPort);
  final processor = overflow
      ? null
      : withPorts.isNotEmpty
      ? _sorted(
          withPorts.where((row) => _spec(row)['ports'] >= ports.length),
          (a, b) => (_spec(a)['ports'] as int).compareTo(_spec(b)['ports']),
        ).firstOrNull
      : byCapacity
                .where(
                  (row) => _spec(row)['maxPixels'] >= screen['totalPixels'],
                )
                .firstOrNull ??
            byCapacity.lastOrNull;
  return (receiver: card?.row, processor: processor, plan: plan);
}
