import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class ReceiverDiagram extends StatelessWidget {
  const ReceiverDiagram({
    super.key,
    required this.screen,
    required this.partitions,
    required this.ports,
  });

  final Map<String, dynamic> screen;
  final List<Map<String, dynamic>> partitions;
  final List<Map<String, dynamic>> ports;

  static const _colors = [
    Color(0xff5063a4),
    Color(0xff327a70),
    Color(0xff9c536a),
    Color(0xff906318),
    Color(0xff745ca1),
    Color(0xff4a778f),
  ];

  static Color _portColor(int port) => _colors[(port - 1) % _colors.length];

  @override
  Widget build(BuildContext context) {
    final cols = screen['cols'] as int;
    final rows = screen['rows'] as int;
    final width = (screen['widthPx'] as int?) ?? cols;
    final height = (screen['heightPx'] as int?) ?? rows;
    final ratio = width / height;
    final portByCard = {
      for (final port in ports)
        for (final card
            in (port['receivers'] as List? ?? const []).whereType<int>())
          card: port['port'] as int,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 14,
      children: [
        Text(
          '$cols 列 × $rows 行 · ${partitions.length} 张接收卡 · ${ports.length} 个网口',
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final diagramWidth = math.min(constraints.maxWidth, 340 * ratio);
            return Semantics(
              image: true,
              label: '接收卡分区图。每个区域中的数字为接收卡编号。',
              child: Center(
                child: CustomPaint(
                  size: Size(diagramWidth, diagramWidth / ratio),
                  painter: _ReceiverPainter(cols, rows, partitions, portByCard),
                ),
              ),
            );
          },
        ),
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            for (final port in ports)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  ExcludeSemantics(
                    child: ColoredBox(
                      color: _portColor(port['port'] as int),
                      child: const SizedBox.square(dimension: 10),
                    ),
                  ),
                  Text(
                    '网口 ${port['port']} · ${(port['receivers'] as List).length} 张 · ${port['pixels']} px',
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _ReceiverPainter extends CustomPainter {
  const _ReceiverPainter(
    this.cols,
    this.rows,
    this.partitions,
    this.portByCard,
  );

  final int cols;
  final int rows;
  final List<Map<String, dynamic>> partitions;
  final Map<int, int> portByCard;

  @override
  void paint(Canvas canvas, Size size) {
    final cellWidth = size.width / cols;
    final cellHeight = size.height / rows;
    final fill = Paint();
    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final (index, part) in partitions.indexed) {
      final card = index + 1;
      final rect = Rect.fromLTWH(
        (part['col'] as int) * cellWidth,
        (part['row'] as int) * cellHeight,
        (part['cols'] as int) * cellWidth,
        (part['rows'] as int) * cellHeight,
      );
      fill.color = ReceiverDiagram._portColor(portByCard[card] ?? 1);
      canvas.drawRect(rect, fill);
      canvas.drawRect(rect, stroke);
      if (rect.width < 25 || rect.height < 16) continue;
      final label = TextPainter(
        text: TextSpan(
          text: '$card',
          style: const TextStyle(color: Colors.white, fontSize: 12),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        rect.center - Offset(label.width / 2, label.height / 2),
      );
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _ReceiverPainter oldDelegate) =>
      cols != oldDelegate.cols ||
      rows != oldDelegate.rows ||
      partitions != oldDelegate.partitions ||
      portByCard != oldDelegate.portByCard;
}
