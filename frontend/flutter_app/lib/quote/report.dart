import 'package:material_ui/material_ui.dart';

String quoteMoney(Object? fen) {
  if (fen is! int) return '—';
  return '${fen ~/ 100}.${(fen % 100).toString().padLeft(2, '0')}';
}

String _currency(Object? fen) => fen == null ? '—' : '¥${quoteMoney(fen)}';

typedef QuoteLine = ({
  String name,
  String product,
  String spec,
  String quantity,
  String unit,
  Object? price,
  Object? amount,
  bool included,
  VoidCallback? edit,
});

class QuoteReport extends StatelessWidget {
  const QuoteReport({
    super.key,
    required this.title,
    required this.number,
    required this.facts,
    required this.materials,
    required this.options,
    required this.tax,
    required this.summary,
    required this.details,
    this.titleEditor,
    this.editTax,
    this.editMarkup,
    this.markup = '0',
    this.detailEditors = const {},
  });

  static const minWidth = 710.0;
  static const _ink = Color(0xff242a38);
  static const _muted = Color(0xff586273);
  static const _accent = Color(0xff4b518d);
  static const _wash = Color(0xfff0f1fa);
  static const _rule = Color(0xffe1e4eb);

  final String title;
  final String number;
  final Map<String, String> facts;
  final Map<String, List<QuoteLine>> materials;
  final List<QuoteLine> options;
  final String tax;
  final Map<String, dynamic>? summary;
  final Map<String, String> details;
  final Widget? titleEditor;
  final VoidCallback? editTax;
  final VoidCallback? editMarkup;
  final String markup;
  final Map<String, Widget> detailEditors;

  Widget _editable(String label, Widget child, VoidCallback? edit) {
    if (edit == null) return child;
    return Semantics(
      button: true,
      label: '编辑$label',
      child: InkWell(
        onTap: edit,
        child: DefaultTextStyle.merge(
          style: const TextStyle(
            decoration: TextDecoration.underline,
            decorationColor: _accent,
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _facts(
    Map<String, String> data, {
    Map<String, Widget> editors = const {},
  }) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(color: _rule),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final MapEntry(:key, :value) in data.entries)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    key,
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                  editors[key] ??
                      Text(
                        value,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _section(String title, Iterable<QuoteLine> lines) {
    final billed = lines.where((line) => line.included).toList();
    final complete =
        billed.isNotEmpty && billed.every((line) => line.amount is int);
    final subtotal = complete
        ? billed.fold<int>(0, (sum, line) => sum + (line.amount as int))
        : null;
    return _band(title, '小计 ${_currency(subtotal)}', color: _wash);
  }

  Widget _band(
    String label,
    String value, {
    Color? color,
    bool total = false,
    Widget? labelContent,
  }) => ColoredBox(
    color: color ?? Colors.transparent,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          color: total ? Colors.white : _ink,
          fontWeight: FontWeight.w600,
          fontSize: total ? 16 : 13,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [labelContent ?? Text(label), Text(value)],
        ),
      ),
    ),
  );

  Widget _cell(
    String value,
    int column, {
    bool heading = false,
    VoidCallback? edit,
  }) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Text(
        value.isEmpty ? '—' : value,
        textAlign: column >= 6
            ? TextAlign.right
            : column == 0 || column == 4 || column == 5
            ? TextAlign.center
            : TextAlign.left,
        style: TextStyle(
          fontSize: 12,
          color: heading || edit != null ? _accent : _ink,
          fontWeight: heading || column == 7 ? FontWeight.w600 : null,
          decoration: edit == null ? null : TextDecoration.underline,
          decorationColor: _accent,
          fontFeatures: column >= 4
              ? const [FontFeature.tabularFigures()]
              : null,
        ),
      ),
    );
    if (edit == null) return content;
    return Semantics(
      button: true,
      label: '调整单价 $value',
      child: InkWell(onTap: edit, child: content),
    );
  }

  Widget _table(
    List<QuoteLine> lines, {
    required int start,
    bool headings = false,
  }) {
    const labels = ['序号', '产品名称', '品牌型号', '规格参数', '数量', '单位', '单价', '金额'];
    return Table(
      columnWidths: const {
        0: FixedColumnWidth(48),
        1: FlexColumnWidth(1.1),
        2: FlexColumnWidth(1.3),
        3: FlexColumnWidth(1.8),
        4: FlexColumnWidth(.9),
        5: FixedColumnWidth(44),
        6: FlexColumnWidth(.9),
        7: FlexColumnWidth(1.1),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: const TableBorder(
        horizontalInside: BorderSide(color: _rule),
        bottom: BorderSide(color: _rule),
      ),
      children: [
        if (headings)
          TableRow(
            decoration: const BoxDecoration(color: Color(0xfff7f8fc)),
            children: [
              for (final (index, label) in labels.indexed)
                Semantics(
                  header: true,
                  child: _cell(label, index, heading: true),
                ),
            ],
          ),
        for (final (index, line) in lines.indexed)
          TableRow(
            children: [
              _cell('${start + index}', 0),
              _cell(line.name, 1),
              _cell(line.product, 2),
              _cell(line.spec, 3),
              _cell(line.quantity, 4),
              _cell(line.unit, 5),
              _cell(quoteMoney(line.price), 6, edit: line.edit),
              _cell(quoteMoney(line.amount), 7),
            ],
          ),
      ],
    );
  }

  Widget _subsection(String title) =>
      _band(title, '', color: const Color(0xfff7f8fc));

  @override
  Widget build(BuildContext context) {
    var lineNumber = 1;
    final groups = <Widget>[];
    for (final section in materials.entries) {
      if (section.value.isEmpty) continue;
      groups.addAll([
        _subsection(section.key),
        _table(section.value, start: lineNumber),
      ]);
      lineNumber += section.value.length;
    }
    return Material(
      color: Colors.white,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: _ink, fontSize: 13, height: 1.35),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child:
                    titleEditor ??
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _accent,
                        fontSize: 23,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
              ),
              const SizedBox(height: 6),
              Text(number, textAlign: TextAlign.center),
              const SizedBox(height: 18),
              _facts(facts),
              const SizedBox(height: 16),
              _table(const [], start: 1, headings: true),
              _section('一、LED显示屏材料清单', materials.values.expand((rows) => rows)),
              ...groups,
              if (options.isNotEmpty) ...[
                const SizedBox(height: 8),
                _section('二、可选项及客户自备项', options),
                _subsection('相关明细'),
                _table(options, start: lineNumber),
              ],
              const SizedBox(height: 8),
              _band(
                '税额（税率 $tax%）',
                _currency(summary?['taxFen']),
                labelContent: editTax == null
                    ? null
                    : Row(
                        spacing: 16,
                        children: [
                          _editable('税率', Text('税额（税率 $tax%）'), editTax),
                          if (editMarkup != null)
                            _editable('利润率', Text('利润率 $markup%'), editMarkup),
                        ],
                      ),
              ),
              _band(
                '总计',
                _currency(summary?['totalFen']),
                color: _accent,
                total: true,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  '均价 ${_currency(summary?['averageFenPerM2'])} / ㎡',
                  textAlign: TextAlign.right,
                ),
              ),
              _facts(details, editors: detailEditors),
              const SizedBox(height: 18),
              const Text('报价说明', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text('报价按表列型号与参数计算，实际价格以双方签订的合同为准。'),
              const SizedBox(height: 24),
              const Divider(color: _rule, height: 1),
              const SizedBox(height: 18),
              const Row(
                children: [
                  Expanded(child: Text('需方（签章）____________\n日期 ____________')),
                  Expanded(child: Text('供方（签章）____________\n日期 ____________')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
