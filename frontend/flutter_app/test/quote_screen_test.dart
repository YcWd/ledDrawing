import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:led_structure_studio/quote/calculation.dart';
import 'package:led_structure_studio/quote/custom_catalog.dart';
import 'package:led_structure_studio/quote/screen.dart';
import 'package:led_structure_studio/services/cloud_projects.dart';
import 'package:led_structure_studio/settings/quote_catalog_dialog.dart';
import 'package:led_structure_studio/theme.dart';
import 'package:led_structure_studio/widgets/controls.dart';
import 'package:led_structure_studio/widgets/workbench.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

typedef _Json = Map<String, dynamic>;

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.support);

  final String support;

  @override
  Future<String?> getApplicationSupportPath() async => support;
}

final _module = <String, dynamic>{
  'id': 'module',
  'kind': 'module',
  'typeId': 'indoor',
  'brandId': 'test',
  'name': '室内模组',
  'model': 'M320',
  'active': true,
  'sortOrder': 0,
};
final _variant = <String, dynamic>{
  'sku': 'M320',
  'itemId': 'module',
  'name': '320 × 160',
  'unit': '个',
  'active': true,
  'sortOrder': 0,
  'spec': {'widthMm': '320', 'heightMm': '160', 'widthPx': 128, 'heightPx': 64},
  'referenceOnly': true,
};

_Json _catalog() {
  final equipment = <String, _Json>{
    'power': {'watts': '200'},
    'receiver': {'moduleCols': 1, 'moduleRows': 12},
    'processor': {
      'ports': 8,
      'controlModes': ['sync'],
    },
  };
  final pricing = <String, dynamic>{
    'visible': true,
    'prices': {'M320': 1045, for (final kind in equipment.keys) kind: 10},
  };
  final defaults = <String, dynamic>{
    'typeId': 'indoor',
    'controlMode': 'sync',
    'loadTier': 4,
    'skus': {'module': 'M320', for (final kind in equipment.keys) kind: kind},
    'accessories': [],
    'taxBps': 1300,
    'validityDays': 7,
  };
  return {
    'channel': 'production',
    'catalogVersion': 'catalog-1',
    'releaseVersion': 'release-1',
    'priceVersion': 'price-1',
    'rulesVersion': 'rules-1',
    'models': [
      {
        ..._module,
        'variants': [_variant],
      },
    ],
    'options': <_Json>[],
    'brands': [
      {'id': 'test', 'name': '测试品牌', 'sortOrder': 0},
    ],
    'types': [
      {'id': 'indoor', 'name': '室内', 'sortOrder': 0},
    ],
    'defaults': defaults,
    'calculation': {
      'schema': 1,
      'items': [
        _module,
        for (final kind in equipment.keys)
          {..._module, 'id': kind, 'kind': kind, 'name': kind},
      ],
      'variants': [
        _variant,
        for (final entry in equipment.entries)
          {
            ..._variant,
            'sku': entry.key,
            'itemId': entry.key,
            'spec': entry.value,
          },
      ],
      'brands': ['test'],
      'compatibility': <_Json>[],
      'rules': {
        ...defaults,
        'defaultSkus': defaults['skus'],
        'markupBps': 1000,
        'spareBps': 100,
        'catalogEstimates': true,
      },
      'publicPricing': pricing,
      'accountPricing': pricing,
    },
  };
}

const _quoteId = r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$';

class _QuoteCloud extends CloudProjects {
  _QuoteCloud(this.catalog);

  final Future<_Json> catalog;
  final requests = <String>[];
  final savedQuoteIds = <String>[];

  @override
  Future<void> restore() async {}

  @override
  Future<_Json> quoteJson(
    String path, {
    Map<String, String> query = const {},
    _Json? body,
    String? idempotencyKey,
    bool useSession = false,
    bool requireSession = false,
  }) async {
    requests.add(body == null ? 'GET $path' : 'POST $path');
    switch (path) {
      case 'catalog':
        expect(query['calculation'], '1');
        expect(requireSession, userId != null);
        return catalog;
      case 'quotes' when body == null:
        return {'quotes': <_Json>[]};
      case 'quotes':
        expect(requireSession, isTrue);
        expect(idempotencyKey, isNotEmpty);
        expect(body!['calculationHash'], matches(r'^[a-f0-9]{64}$'));
        expect(body['releaseVersion'], 'release-1');
        expect(body.containsKey('previewId'), isFalse);
        final id = body['id'] as String?;
        if (id != null) {
          expect(id, matches(_quoteId));
          if (savedQuoteIds.contains(id)) {
            throw const CloudError(409, 'QUOTE_ID_TAKEN');
          }
          savedQuoteIds.add(id);
        }
        return {
          'quote': {'id': id ?? 'test-quote'},
        };
      default:
        fail('Unexpected network request: $path');
    }
  }
}

Widget _screen(_QuoteCloud cloud) => MaterialApp(
  localizationsDelegates: FLocalizations.localizationsDelegates,
  builder: (context, child) => FTheme(
    data: appLightTheme,
    child: FToaster(child: child!),
  ),
  home: Scaffold(
    body: QuoteScreen(
      active: true,
      cloud: cloud,
      drawing: () => (
        layout: {'mode': 'locked_grid', 'cols': 10, 'rows': 10},
        power: {'modulesPerSupply': 6},
        projectId: null,
      ),
    ),
  ),
);

Future<void> _pumpUntil(WidgetTester tester, String label) async {
  final ready = find.byWidgetPredicate(
    (widget) =>
        widget is WorkbenchPrimaryAction &&
        widget.label == label &&
        (label == '已保存' || widget.onPressed != null),
  );
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 16));
    if (ready.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  expect(ready, findsOneWidget, reason: '未出现可用的「$label」按钮');
}

Future<void> _openCatalogDialog(
  WidgetTester tester,
  CustomQuoteCatalog catalog,
  List<CustomQuoteCatalog> writes,
) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: FLocalizations.localizationsDelegates,
      builder: (context, child) => FTheme(data: appLightTheme, child: child!),
      home: Scaffold(
        body: Center(
          child: QuoteCatalogDialog(
            catalog: catalog,
            save: (value) async {
              writes.add(value);
              return value;
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapCatalogControl(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test('local quotes keep manual prices, fractional amounts and rounding', () {
    final quote = calculateLocalQuote(_catalog(), {
      'layout': {'mode': 'target_size', 'widthMm': '3360', 'heightMm': '1600'},
      'equipmentChoices': {
        'power': 'own',
        'receiver': 'own',
        'processor': 'own',
      },
      'manualPricing': true,
      'customItems': [
        {
          'id': 'installation',
          'name': '施工',
          'unit': '㎡',
          'quantityMode': 'screen_area',
          'unitPriceFen': 2000,
        },
      ],
      'overrides': {'module': 1000},
    }, signedIn: true);
    expect(quote['status'], 'priced');
    expect(quote['screen']['widthDeltaMm'], '-160');
    expect(quote['items'].map((row) => row['amountFen']), [
      100000,
      1150,
      11264,
    ]);
    expect(quote['summary']['totalFen'], 127028);
  });

  testWidgets('accessory dropdown fits the sidebar and updates selections', (
    tester,
  ) async {
    final support = Directory.systemTemp.createTempSync('quote-accessories-');
    final previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(support.path);
    addTearDown(() {
      PathProviderPlatform.instance = previousPaths;
      support.deleteSync(recursive: true);
    });
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final catalog = _catalog();
    catalog['defaults']['accessories'] = [
      for (final kind in [
        'magnet',
        'ribbon',
        'network',
        'power5v',
        'power220v',
      ])
        {'kind': kind, 'enabled': true},
    ];
    await tester.pumpWidget(_screen(_QuoteCloud(Future.value(catalog))));
    await _pumpUntil(tester, '生成报价');

    final field = find.byWidgetPredicate(
      (widget) => widget is FMultiSelect<String>,
    );
    expect(tester.getSize(field).width, lessThan(150));
    expect(tester.getSize(field).height, lessThan(80));
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    final tags = find.descendant(
      of: field,
      matching: find.byType(FMultiSelectTag),
    );
    final overflow = find.textContaining(RegExp(r'^\+\d+$'));
    expect(tags, findsOneWidget);
    expect(overflow, findsOneWidget);
    await tester.tap(overflow);
    await tester.pumpAndSettle();
    expect(find.text('全选'), findsNothing);
    expect(find.text('全不选'), findsNothing);
    await tester.tap(find.text('220 V 三芯线'));
    await tester.pumpAndSettle();
    expect(find.text('+3'), findsOneWidget);
    await tester.tapAt(const Offset(800, 450));
    await tester.pumpAndSettle();
    await tester.tap(tags.first);
    await tester.pumpAndSettle();
    expect(find.text('+2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'cached catalog can generate and save without a preview request',
    (tester) async {
      final support = Directory.systemTemp.createTempSync('quote-screen-test-');
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestPaths(support.path);
      addTearDown(() {
        PathProviderPlatform.instance = previousPaths;
        support.deleteSync(recursive: true);
      });
      await tester.binding.setSurfaceSize(const Size(1450, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final cloud = _QuoteCloud(Future.value(_catalog()))
        ..userId = 'quote-test';
      await tester.pumpWidget(_screen(cloud));
      await _pumpUntil(tester, '生成报价');

      const reason = '带载数量来自绘图。请在「绘图工具」的「电源配置」中修改后，重新带入绘图。';
      final load = find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is SelectField<int> && widget.label == '电源带载数量',
        ),
        matching: find.byWidgetPredicate((widget) => widget is FSelect<int>),
      );
      expect(tester.widget<FSelect<int>>(load).enabled, isTrue);
      expect(find.byTooltip(reason), findsNothing);

      await tester.tap(find.text('带入绘图'));
      await tester.pumpAndSettle();
      final hint = find.byTooltip(reason);
      expect(tester.widget<FSelect<int>>(load).enabled, isFalse);
      expect(find.text('带 6 张模组'), findsOneWidget);
      expect(find.text(reason), findsNothing);
      await tester.ensureVisible(hint);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(hint));
      await tester.pumpAndSettle();
      expect(find.text(reason), findsOneWidget);
      await mouse.removePointer();
      await tester.pumpAndSettle();

      Focus.of(tester.element(hint)).requestFocus();
      await tester.pumpAndSettle();
      expect(find.text(reason), findsOneWidget);
      await tester.tap(find.text('手输尺寸'));
      await tester.pumpAndSettle();
      expect(tester.widget<FSelect<int>>(load).enabled, isTrue);
      expect(find.byTooltip(reason), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      await tester.tap(find.text('生成报价'));
      await _pumpUntil(tester, '保存报价');
      expect(cloud.requests, unorderedEquals(['GET quotes', 'GET catalog']));
      await tester.tap(find.text('保存报价'));
      await _pumpUntil(tester, '已保存');
      expect(cloud.requests.where((path) => path.startsWith('POST ')), [
        'POST quotes',
      ]);

      // Reopen while catalog refresh is pending. The cached public catalog
      // is sufficient to generate another quote.
      await tester.pumpWidget(const SizedBox.shrink());
      final pending = Completer<_Json>();
      final offline = _QuoteCloud(pending.future)..userId = 'quote-test';
      await tester.pumpWidget(_screen(offline));
      await _pumpUntil(tester, '生成报价');
      await tester.tap(find.text('生成报价'));
      await _pumpUntil(tester, '保存报价');
      expect(offline.requests, contains('GET catalog'));
      expect(
        offline.requests.where((path) => path.startsWith('POST ')),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete(_catalog());
      await tester.pump(const Duration(milliseconds: 200));
    },
  );

  testWidgets(
    'switching to a new quote after saving starts a fresh record identity',
    (tester) async {
      final support = Directory.systemTemp.createTempSync('quote-identity-');
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestPaths(support.path);
      addTearDown(() {
        PathProviderPlatform.instance = previousPaths;
        support.deleteSync(recursive: true);
      });
      await tester.binding.setSurfaceSize(const Size(1450, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final cloud = _QuoteCloud(Future.value(_catalog()))
        ..userId = 'quote-test';
      await tester.pumpWidget(_screen(cloud));
      await _pumpUntil(tester, '生成报价');

      Future<String> save() async {
        await tester.tap(find.text('生成报价'));
        await _pumpUntil(tester, '保存报价');
        await tester.tap(find.text('保存报价'));
        await _pumpUntil(tester, '已保存');
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        return cloud.savedQuoteIds.last;
      }

      final first = await save();
      expect(first, matches(_quoteId));
      // 切换为新报价后，未保存内容是新的记录：保存沿用新 ID，导出不复用上一条的权益。
      await tester.tap(find.text('切换为新报价'));
      await _pumpUntil(tester, '生成报价');
      final second = await save();
      expect(second, isNot(first));
      expect(cloud.savedQuoteIds, [first, second]);
    },
  );

  testWidgets('load tier can be edited and deleted after confirmation', (
    tester,
  ) async {
    final writes = <CustomQuoteCatalog>[];
    await _openCatalogDialog(
      tester,
      const CustomQuoteCatalog({
        'loadTiers': [12],
      }),
      writes,
    );
    await _tapCatalogControl(tester, find.text('电源带载'));
    await _tapCatalogControl(tester, find.byTooltip('编辑 带 12 张模组'));
    final input = find.byType(EditableText);
    expect(tester.widget<EditableText>(input).controller.text, '12');
    await tester.enterText(input, '14');
    await _tapCatalogControl(tester, find.text('保存'));
    expect(writes.single.loadTiers, [14]);
    expect(find.text('带 14 张模组'), findsOneWidget);

    await _tapCatalogControl(tester, find.byTooltip('删除 带 14 张模组'));
    expect(find.text('删除后，新报价将无法选择此配置。'), findsOneWidget);
    await _tapCatalogControl(tester, find.text('取消'));
    expect(writes, hasLength(1));
    await _tapCatalogControl(tester, find.byTooltip('删除 带 14 张模组'));
    await _tapCatalogControl(tester, find.text('删除'));
    expect(writes.last.loadTiers, isEmpty);
    expect(find.text('暂无电源带载数量'), findsOneWidget);
  });

  testWidgets(
    'editing keeps the power item and SKU, deleting keeps a shared brand',
    (tester) async {
      final writes = <CustomQuoteCatalog>[];
      await _openCatalogDialog(
        tester,
        const CustomQuoteCatalog({
          'brands': [
            {'id': 'local-brand', 'name': '测试品牌'},
          ],
          'items': [
            {
              'id': 'local-power',
              'kind': 'power',
              'brandId': 'local-brand',
              'model': 'P200',
            },
            {
              'id': 'local-module',
              'kind': 'module',
              'brandId': 'local-brand',
              'model': 'M320',
            },
          ],
          'variants': [
            {
              'sku': 'local-power-sku',
              'itemId': 'local-power',
              'spec': {'watts': '200', 'voltage': '5'},
            },
            {'sku': 'local-module-sku', 'itemId': 'local-module'},
          ],
        }),
        writes,
      );
      await _tapCatalogControl(tester, find.text('开关电源'));
      await _tapCatalogControl(tester, find.byTooltip('编辑 P200'));
      final inputs = find.byType(EditableText);
      expect(
        tester
            .widgetList<EditableText>(inputs)
            .map((input) => input.controller.text),
        ['测试品牌', 'P200', '200', '5'],
      );
      await tester.enterText(inputs.at(2), '220');
      await _tapCatalogControl(tester, find.text('保存'));
      expect(writes.single.items.first['id'], 'local-power');
      final variant = writes.single.variants.first;
      expect(variant['sku'], 'local-power-sku');
      expect(variant['spec']['watts'], '220');

      await _tapCatalogControl(tester, find.byTooltip('删除 P200'));
      await _tapCatalogControl(tester, find.text('删除'));
      expect(writes.last.brands.single['id'], 'local-brand');
      expect(writes.last.items.single['id'], 'local-module');
      expect(writes.last.variants.single['sku'], 'local-module-sku');
    },
  );
}
