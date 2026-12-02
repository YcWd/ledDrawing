import 'model.dart';
import 'ops.dart';

class PowerBranch {
  final String side;
  final List<int> modules;
  final double pinX, busX, terminalX;
  final List<String> paths;
  PowerBranch(this.side, this.modules, this.pinX, this.busX, this.terminalX, this.paths);
}

class PowerLayout {
  final double x, y, pw, ph;
  final int firstRow, firstCol, lastCol;
  final List<PowerBranch> branches;
  PowerLayout(this.x, this.y, this.pw, this.ph, this.firstRow, this.firstCol, this.lastCol, this.branches);
}

class PowerInfo {
  final List<List<int>> groups;
  final int capacity;
  final int total;
  final double totalWatts;
  final double ratedWatts;
  final int regions;
  PowerInfo({
    required this.groups,
    required this.capacity,
    required this.total,
    required this.totalWatts,
    required this.ratedWatts,
    required this.regions,
  });
}

// 多列组按实际列分支；单列组保留上、左折返、右下引的三路布局。
List<PowerBranch> powerBranches(List<int> group, int cols) {
  final columns = <int>{...group.map((m) => m % cols)}.toList()..sort();
  if (columns.length > 1) {
    return columns.asMap().entries.map((entry) {
      final index = entry.key;
      final side = columns.length == 3 && index == 1 ? 'upper' : index == 0 ? 'left' : 'right';
      return PowerBranch(
        side,
        group.where((m) => m % cols == columns[index]).toList()..sort(),
        0, 0, 0, const [],
      );
    }).toList();
  }
  final branches = <PowerBranch>[];
  var first = 0;
  for (var index = 0; index < 3; index++) {
    final count = ((group.length - first) / (3 - index)).ceil();
    if (count > 0) {
      branches.add(PowerBranch(['upper', 'left', 'right'][index], group.sublist(first, first + count), 0, 0, 0, const []));
    }
    first += count;
  }
  return branches;
}

// 在最多三列宽的区域内按相邻蛇形顺序分组，功率约束优先，尾组独立供电。
PowerInfo computePower(DrawModel model) {
  final p = model.params;
  for (final key in [p.moduleWatts, p.supplyWatts, p.voltage, p.loadPercent]) {
    if (!key.isFinite || key <= 0) throw FormatException('电源配置参数须大于 0。');
  }
  if (p.loadPercent > 100 || p.modulesPerSupply < 1 || p.modulesPerSupply > 32) {
    throw FormatException('负载比例不超过 100%，每台电源最多带载数为 1–32 的整数。');
  }
  if (p.powerGroupColumns < 1 || p.powerGroupColumns > 3) {
    throw FormatException('每组横向最多列数应为1–3的整数。');
  }
  final capacity = p.modulesPerSupply < (p.supplyWatts * p.loadPercent / 100 / p.moduleWatts).floor()
      ? p.modulesPerSupply
      : (p.supplyWatts * p.loadPercent / 100 / p.moduleWatts).floor();
  if (capacity < 1) throw FormatException('当前电源可用功率不足以带载一个模组，请调整电源配置。');
  final total = p.cols * p.rows;
  final groups = <List<int>>[];
  for (var firstCol = 0; firstCol < p.cols; firstCol += p.powerGroupColumns) {
    final regionWidth = p.powerGroupColumns < p.cols - firstCol ? p.powerGroupColumns : p.cols - firstCol;
    final modules = <int>[];
    for (var row = 0; row < p.rows; row++) {
      for (var offset = 0; offset < regionWidth; offset++) {
        final col = firstCol + (row % 2 == 0 ? offset : regionWidth - 1 - offset);
        modules.add(row * p.cols + col);
      }
    }
    for (var first = 0; first < modules.length; first += capacity) {
      groups.add(modules.sublist(first, (first + capacity > modules.length ? modules.length : first + capacity)));
    }
  }
  return PowerInfo(
    groups: groups,
    capacity: capacity,
    total: total,
    totalWatts: total * p.moduleWatts,
    ratedWatts: groups.length * p.supplyWatts,
    regions: (p.cols / p.powerGroupColumns).ceil(),
  );
}

class PowerGrid {
  final double cellWidth, cellHeight, gridWidth, gridHeight, width, height, left, top;
  PowerGrid(this.cellWidth, this.cellHeight, this.gridWidth, this.gridHeight, this.width, this.height, this.left, this.top);
}

PowerGrid powerGrid(DrawModel model) {
  final cellWidth = (model.mw * 0.3) > 48 ? model.mw * 0.3 : 48.0;
  final cellHeight = (model.mh * 0.3) > 40 ? model.mh * 0.3 : 40.0;
  final gridWidth = cellWidth * model.params.cols, gridHeight = cellHeight * model.params.rows;
  final width = (gridWidth + 120) > 1080 ? gridWidth + 120 : 1080.0;
  return PowerGrid(cellWidth, cellHeight, gridWidth, gridHeight, width, gridHeight + 240, (width - gridWidth) / 2, 120);
}

// 根据本组模组坐标计算电源位置和正交支路，不拉伸固定电路模板。
PowerLayout layoutPowerGroup(DrawModel model, List<int> group) {
  final grid = powerGrid(model), cols = model.params.cols;
  final rows = group.map((m) => m ~/ cols).toList(), columns = group.map((m) => m % cols).toList();
  final firstRow = rows.reduce((a, b) => a < b ? a : b), lastRow = rows.reduce((a, b) => a > b ? a : b);
  final firstCol = columns.reduce((a, b) => a < b ? a : b), lastCol = columns.reduce((a, b) => a > b ? a : b);
  final x = grid.left + (firstCol + lastCol + 1) / 2 * grid.cellWidth;
  final y = grid.top + (firstRow + lastRow + 1) / 2 * grid.cellHeight;
  const pw = 12.0, ph = 28.0;
  final powerTop = y - ph / 2;
  final singleColumn = firstCol == lastCol;
  final rawBranches = powerBranches(group, cols);
  final branches = rawBranches.asMap().entries.map((entry) {
    final index = entry.key, branch = entry.value;
    final col = branch.modules.first % cols;
    final cellLeft = grid.left + col * grid.cellWidth;
    final firstY = grid.top + (branch.modules.first ~/ cols + 0.5) * grid.cellHeight;
    final lastY = grid.top + (branch.modules.last ~/ cols + 0.5) * grid.cellHeight;
    final pinX = singleColumn
        ? x + (branch.side == 'left' ? -3 : branch.side == 'right' ? 3 : 0)
        : x + (index - (rawBranches.length - 1) / 2) * 4;
    final busX = singleColumn && branch.side == 'upper'
        ? x
        : cellLeft + (branch.side == 'left' ? 8 : grid.cellWidth - 8);
    final turnY = (powerTop - 6 - (singleColumn ? 0 : index * 5)) < (firstY - 6)
        ? powerTop - 6 - (singleColumn ? 0 : index * 5)
        : firstY - 6;
    final terminalX = singleColumn && branch.side != 'right'
        ? cellLeft + grid.cellWidth / 2 - 16
        : cellLeft + grid.cellWidth / 2;
    late final List<String> paths;
    if (singleColumn && branch.side == 'upper') {
      paths = ['M$pinX $powerTop V${firstY < powerTop ? firstY : powerTop}'];
    } else {
      final lower = lastY < turnY ? lastY : turnY;
      final joinY = firstY > lower ? firstY : lower;
      paths = ['M$pinX $powerTop V$turnY H$busX V$joinY', 'M$busX $firstY V$lastY'];
    }
    return PowerBranch(branch.side, branch.modules, pinX, busX, terminalX, paths);
  }).toList();
  return PowerLayout(x, y, pw, ph, firstRow, firstCol, lastCol, branches);
}

// 在真实行列网格上逐组绘制电源、支路与模组接点。
DrawDoc renderPower(DrawModel model) {
  final p = model.params, info = computePower(model);
  final grid = powerGrid(model);
  final ops = <DrawOp>[];

  void text(double x, double y, String value, [double size = 13, String color = '#26384d']) {
    ops.add(TextOp(x, y, value, size, color));
  }

  void line(double x1, double y1, double x2, double y2, [String color = '#db19e9', double stroke = 1]) {
    ops.add(LineOp(x1, y1, x2, y2, color, false, stroke));
  }

  void path(String d, String color) {
    // 支路均为正交折线，解析 M/V/H 后转为线段。
    // 路径字符串可能是 "M123 456V789"，先把命令字母拆成独立 token。
    final tokens = d
        .replaceAllMapped(RegExp(r'([MVH])'), (match) => ' ${match.group(1)} ')
        .trim()
        .split(RegExp(r'\s+'));
    var x = 0.0, y = 0.0;
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (t == 'M') {
        x = double.parse(tokens[++i]);
        y = double.parse(tokens[++i]);
      } else if (t == 'V') {
        final ny = double.parse(tokens[++i]);
        line(x, y, x, ny, color);
        y = ny;
      } else if (t == 'H') {
        final nx = double.parse(tokens[++i]);
        line(x, y, nx, y, color);
        x = nx;
      }
    }
  }

  text(grid.width / 2, 34, 'LED 电源连接图 · 整屏模组供电分区', 23);
  text(grid.width / 2, 62,
      '${p.cols}列 × ${p.rows}行　模组 ${fmt(model.mw)}×${fmt(model.mh)}mm　显示区域 ${fmt(model.width)}×${fmt(model.height)}mm', 14);
  text(grid.width / 2, 88,
      '指定 ${p.modulesPerSupply}块 / 台　功率限制后最多 ${info.capacity}块 / 台　横向最多 ${p.powerGroupColumns}列　电源 ${info.groups.length}台 × ${fmt(p.supplyWatts)}W', 14);
  for (var col = 0; col <= p.cols; col++) {
    line(grid.left + col * grid.cellWidth, grid.top, grid.left + col * grid.cellWidth, grid.top + grid.gridHeight, '#969696', 0.8);
  }
  for (var row = 0; row <= p.rows; row++) {
    line(grid.left, grid.top + row * grid.cellHeight, grid.left + grid.gridWidth, grid.top + row * grid.cellHeight, '#969696', 0.8);
  }
  for (var gi = 0; gi < info.groups.length; gi++) {
    final group = info.groups[gi];
    final layout = layoutPowerGroup(model, group);
    for (final branch in layout.branches) {
      for (final route in branch.paths) {
        path(route, '#db19e9');
      }
      for (final module in branch.modules) {
        final row = module ~/ p.cols;
        final my = grid.top + (row + 0.5) * grid.cellHeight;
        line(branch.terminalX, my, branch.busX, my);
      }
    }
    ops.add(RectOp(layout.x - layout.pw / 2, layout.y - layout.ph / 2, layout.pw, layout.ph, '#228822', 1.8, 'white'));
    ops.add(RectOp(layout.x - layout.pw / 2 + layout.pw * 0.2, layout.y - layout.ph / 2 + layout.ph * 0.08,
        layout.pw * 0.6, layout.ph * 0.84, '#228822', 0.7));
  }
  text(grid.width / 2, grid.top + grid.gridHeight + 32,
      '电源数量：${info.groups.length}台　电源额定总功率：${fmt(info.ratedWatts / 1000)}kW　模组标称总功耗：${fmt(info.totalWatts / 1000)}kW', 16);
  text(grid.width / 2, grid.height - 50,
      '绿色：电源　紫色：按组内模组坐标计算的供电支路（不区分正负极）　DC ${fmt(p.voltage)}V', 12);
  text(grid.width / 2, grid.height - 25,
      '每组横向不超过3列，功率不足时减小组容量，区域尾组独立配置；电源符号固定大小，线路随实际布局重算。', 12);
  return DrawDoc(width: grid.width, height: grid.height, ops: ops, label: 'LED电源连接图');
}
