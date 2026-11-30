import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:led_structure_studio/drawing/model.dart';
import 'package:led_structure_studio/drawing/power.dart';

/// 以 outputs/reference-current-v1.2.3 下的重构前基准文件为准，
/// 验证当前重构后项目的电源分组算法结果是否一致。
///
/// 基准文件：
/// - verification.json  数值基准（88台/528块/264支路/528端子/宽度分布/17.6kW）
/// - 对应关系-*.csv     逐电源逐支路逐模组的精确映射（最严格基准）
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const refDir =
      '/Users/smith/subject/ledDrawing/outputs/reference-current-v1.2.3';

  DrawParams refParams({required int groupColumns}) => DrawParams()
    ..cols = 22
    ..rows = 24
    ..mw = 320
    ..mh = 160
    ..modulesPerSupply = 6
    ..powerGroupColumns = groupColumns
    ..supplyWatts = 200
    ..moduleWatts = 15
    ..loadPercent = 80;

  // 读取 CSV 基准：{ "电源,支路" -> [模组序号(R*cols+C, 0-based)] }
  Map<String, List<int>> loadCsvBaseline(String file) {
    final lines = File('$refDir/$file').readAsLinesSync();
    final baseline = <String, List<int>>{};
    for (var i = 1; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      final parts = line.split(',');
      // 电源,支路,模组(RnCm),行,列
      final psu = parts[0];
      final branch = parts[1];
      final row = int.parse(parts[3]); // 1-based
      final col = int.parse(parts[4]); // 1-based
      final key = '$psu,$branch';
      final idx = (row - 1) * 22 + (col - 1); // 0-based module index
      final List<int> list = baseline[key] ?? <int>[];
      list.add(idx);
      baseline[key] = list;
    }
    return baseline;
  }

  test('verification.json 数值基准：横向3列', () {
    final json = jsonDecode(File('$refDir/verification.json').readAsStringSync());
    final ref = (json['results'] as List)[0] as Map<String, dynamic>;

    final info = computePower(computeModel(refParams(groupColumns: 3)));

    expect(info.groups.length, ref['powerSupplies'], reason: '电源数量');
    expect(info.total, ref['modules'], reason: '模组总数');
    expect(info.capacity, 6);
    expect(info.regions, 8);
    expect((info.ratedWatts / 1000).toStringAsFixed(1), ref['ratedKW'].toString());

    // 支路数与端子数
    final cols = 22;
    var branches = 0, terminals = 0;
    final dist = <int, int>{};
    for (final g in info.groups) {
      final cs = g.map((m) => m % cols).toSet();
      final w = cs.reduce((a, b) => a > b ? a : b) - cs.reduce((a, b) => a < b ? a : b) + 1;
      dist[w] = (dist[w] ?? 0) + 1;
      branches += powerBranches(g, cols).length;
      terminals += g.length;
    }
    expect(branches, ref['branches'], reason: '支路数');
    expect(terminals, ref['connectedTerminals'], reason: '接线端子数');
    expect(dist[1], ref['widthDistribution']['1']);
    expect(dist[3], ref['widthDistribution']['3']);
    expect(dist.keys.length, 2, reason: '只应存在 1 列与 3 列两种宽度');
  });

  test('verification.json 数值基准：横向1列', () {
    final json = jsonDecode(File('$refDir/verification.json').readAsStringSync());
    final ref = (json['results'] as List)[1] as Map<String, dynamic>;

    final info = computePower(computeModel(refParams(groupColumns: 1)));

    expect(info.groups.length, ref['powerSupplies'], reason: '电源数量');
    expect(info.total, ref['modules'], reason: '模组总数');
    expect((info.ratedWatts / 1000).toStringAsFixed(1), ref['ratedKW'].toString());

    final cols = 22;
    var branches = 0, terminals = 0;
    final dist = <int, int>{};
    for (final g in info.groups) {
      final cs = g.map((m) => m % cols).toSet();
      final w = cs.reduce((a, b) => a > b ? a : b) - cs.reduce((a, b) => a < b ? a : b) + 1;
      dist[w] = (dist[w] ?? 0) + 1;
      branches += powerBranches(g, cols).length;
      terminals += g.length;
    }
    expect(branches, ref['branches'], reason: '支路数');
    expect(terminals, ref['connectedTerminals'], reason: '接线端子数');
    expect(dist[1], ref['widthDistribution']['1']);
    expect(dist.keys.length, 1, reason: '1列模式应只有单列组');
  });

  test('CSV 精确对应：横向3列（逐电源逐支路逐模组）', () {
    final baseline = loadCsvBaseline('对应关系-横向3列.csv');
    expect(baseline.length, 88 * 3, reason: '88台 × 3支路');

    final info = computePower(computeModel(refParams(groupColumns: 3)));
    final cols = 22;

    // 当前实现：group 顺序 -> PSU 顺序；powerBranches 顺序 -> 支路顺序
    var groupIndex = 0;
    final matched = <String>{};
    for (final g in info.groups) {
      final branches = powerBranches(g, cols);
      for (var bi = 0; bi < branches.length; bi++) {
        final psu = 'PSU-${groupIndex + 1}';
        final branch = '${bi + 1}';
        final key = '$psu,$branch';
        final expectModules = baseline[key];
        expect(expectModules, isNotNull, reason: '基准中缺失 $key');
        expect(branches[bi].modules, expectModules, reason: '$key 的模组序列不匹配');
        matched.add(key);
      }
      groupIndex++;
    }
    expect(matched.length, baseline.length, reason: '应覆盖基准中全部电源支路');
  });

  test('CSV 精确对应：横向1列（逐电源逐支路逐模组）', () {
    final baseline = loadCsvBaseline('对应关系-横向1列.csv');
    expect(baseline.length, 88 * 3, reason: '88台 × 3支路');

    final info = computePower(computeModel(refParams(groupColumns: 1)));
    final cols = 22;

    var groupIndex = 0;
    final matched = <String>{};
    for (final g in info.groups) {
      final branches = powerBranches(g, cols);
      for (var bi = 0; bi < branches.length; bi++) {
        final psu = 'PSU-${groupIndex + 1}';
        final branch = '${bi + 1}';
        final key = '$psu,$branch';
        final expectModules = baseline[key];
        expect(expectModules, isNotNull, reason: '基准中缺失 $key');
        expect(branches[bi].modules, expectModules, reason: '$key 的模组序列不匹配');
        matched.add(key);
      }
      groupIndex++;
    }
    expect(matched.length, baseline.length, reason: '应覆盖基准中全部电源支路');
  });
}
