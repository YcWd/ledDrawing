import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:led_structure_studio/cloud/export_pass.dart';
import 'package:led_structure_studio/services/cloud_projects.dart';
import 'package:led_structure_studio/theme.dart';
import 'package:material_ui/material_ui.dart';

class _Cloud extends CloudProjects {
  _Cloud() {
    userId = 'user';
  }

  var balance = 2;
  var active = false;
  var gift = false;
  var offline = false;
  var loseResponse = false;
  final activations = <bool>[];
  String? source;

  PassAccess get access => (
    balance: balance,
    canClaimGift: gift,
    remainingMilliseconds: active ? 7200000 : 0,
  );

  @override
  Future<PassAccess> passAccess(
    PassRecordType type,
    String id, {
    String? sourceProjectId,
  }) async {
    if (offline) throw const SocketException('offline');
    return access;
  }

  @override
  Future<PassAccess> activatePass(
    PassRecordType type,
    String id, {
    required String requestKey,
    required bool allowCharge,
    String? sourceProjectId,
  }) async {
    activations.add(allowCharge);
    source = sourceProjectId;
    if (allowCharge) balance--;
    active = true;
    gift = false;
    if (loseResponse) throw TimeoutException('response lost');
    return access;
  }
}

Future<void> _mount(
  WidgetTester tester,
  _Cloud cloud,
  List<bool> results, {
  String Function(String)? recordId,
}) async {
  final pass = ExportPass(cloud);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: FLocalizations.localizationsDelegates,
      builder: (context, child) => FTheme(
        data: appLightTheme,
        child: FToaster(child: child!),
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => FButton(
            onPress: () async => results.add(
              await pass.authorize(
                context,
                type: PassRecordType.quote,
                recordId: recordId ?? (_) => 'original-record',
                isCurrent: () => true,
                action: '导出 Excel',
                scope: '导出图片和 Excel',
                sourceProjectId: 'drawing-id',
              ),
            ),
            child: const Text('导出 Excel'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('取消不扣次，确认一次后同一窗口和短时断网都可继续导出', (tester) async {
    final cloud = _Cloud(), results = <bool>[];
    await _mount(tester, cloud, results);
    await _tap(tester, '导出 Excel');
    expect(cloud.activations, isEmpty);
    await _tap(tester, '取消');
    expect(results, [false]);

    await _tap(tester, '导出 Excel');
    await _tap(tester, '消耗 1 次');
    await _tap(tester, '导出 Excel');
    cloud.offline = true;
    await _tap(tester, '导出 Excel');
    expect(cloud.activations, [true]);
    expect(cloud.balance, 1);
    expect(results, [false, true, true, true]);
  });

  testWidgets('确认后响应丢失时不放行导出，重试沿用已开通的窗口', (tester) async {
    final cloud = _Cloud()..loseResponse = true;
    final results = <bool>[];
    await _mount(tester, cloud, results);
    await _tap(tester, '导出 Excel');
    await _tap(tester, '消耗 1 次');
    expect(results, [false]);
    expect(cloud.activations, [true]);
    expect(cloud.balance, 1);

    await _tap(tester, '导出 Excel');
    expect(results, [false, true]);
    expect(cloud.activations, [true]);
    expect(cloud.balance, 1);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });

  testWidgets('余额为零时，关联绘图的赠送报价仍可开通', (tester) async {
    final cloud = _Cloud()
      ..balance = 0
      ..gift = true;
    final results = <bool>[];
    await _mount(tester, cloud, results);
    await _tap(tester, '导出 Excel');
    expect(results, [true]);
    expect(cloud.activations, [false]);
    expect(cloud.source, 'drawing-id');
    expect(cloud.balance, 0);
  });

  testWidgets('确认前记录或账号变化时不会扣次', (tester) async {
    final cloud = _Cloud(), results = <bool>[];
    var id = 'original';
    await _mount(tester, cloud, results, recordId: (_) => id);
    await _tap(tester, '导出 Excel');
    id = 'another';
    await _tap(tester, '消耗 1 次');
    await _tap(tester, '导出 Excel');
    cloud.userId = 'another-user';
    await _tap(tester, '消耗 1 次');
    expect(results, [false, false]);
    expect(cloud.activations, isEmpty);
  });

  test('未保存记录的 ID 按账号和记录生命周期复用', () {
    final draft = ExportDraft();
    final first = draft.idFor('first');
    expect(draft.idFor('first'), first);
    final second = draft.idFor('second');
    expect(second, isNot(first));
    draft.reset();
    expect(draft.idFor('second'), isNot(second));
  });
}
