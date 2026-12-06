import 'dart:math' as math;
import 'dart:ui' as ui;

const Map<String, String> shapeNames = {
  'plane': '平面',
  'circle': '圆形',
  'curve': '弧形',
  'fold': '折角',
  'cylinder': '圆柱',
  'free': '自由形状',
};

ui.Color colorFromHex(String value) {
  final hex = value.replaceFirst('#', '');
  return ui.Color(int.parse('FF${hex.length == 6 ? hex : '00$hex'}', radix: 16));
}

String colorToHex(ui.Color color) => '#${color.value.toRadixString(16).padLeft(8, '0').substring(2)}';

class ScreenConfig {
  int id;
  String name;
  double x, y, width, height;
  double rotation;
  String shape;
  double bend;
  int cols, rows;
  List<List<double>> corners;
  Map<String, List<double>> mesh;
  String content;
  int? resource;
  String text;
  ui.Color textColor;
  double fontSizePercent;
  String textAlign;
  String textVerticalAlign;
  String textScroll;
  double textAngle;
  bool textFollowShape;
  ui.Color textBackground;
  double textSpeed;
  String fit;
  double contentZoom;
  double opacity;
  double brightness;
  double border;
  ui.Color borderColor;
  bool shadow;
  bool dimensions;
  double physicalWidth, physicalHeight;
  ui.Color annotationColor;
  double annotationSize;

  ScreenConfig({
    required this.id,
    this.name = '',
    this.x = 0,
    this.y = 0,
    this.width = 1050,
    this.height = 340,
    this.rotation = 0,
    this.shape = 'plane',
    this.bend = 0.4,
    this.cols = 4,
    this.rows = 2,
    required this.corners,
    required this.mesh,
    this.content = 'text',
    this.resource,
    this.text = '欢迎光临',
    required this.textColor,
    this.fontSizePercent = 28,
    this.textAlign = 'center',
    this.textVerticalAlign = 'middle',
    this.textScroll = 'fixed',
    this.textAngle = 0,
    this.textFollowShape = true,
    required this.textBackground,
    this.textSpeed = 60,
    this.fit = 'cover',
    this.contentZoom = 1,
    this.opacity = 1,
    this.brightness = 1,
    this.border = 12,
    required this.borderColor,
    this.shadow = true,
    this.dimensions = false,
    this.physicalWidth = 3000,
    this.physicalHeight = 1000,
    required this.annotationColor,
    this.annotationSize = 24,
  });

  factory ScreenConfig.create(int id) => ScreenConfig(
        id: id,
        name: '屏体 $id',
        x: 410 + (id - 1) * 50,
        y: 340 + (id - 1) * 35,
        width: 1050,
        height: 340,
        corners: [[0.0, 0.0], [0.0, 0.0], [0.0, 0.0], [0.0, 0.0]],
        mesh: {},
        textColor: colorFromHex('#ff3b3b'),
        textBackground: colorFromHex('#050505'),
        borderColor: colorFromHex('#141a24'),
        annotationColor: colorFromHex('#ff5f5f'),
      );

  ScreenConfig copy() => ScreenConfig(
        id: id,
        name: name,
        x: x,
        y: y,
        width: width,
        height: height,
        rotation: rotation,
        shape: shape,
        bend: bend,
        cols: cols,
        rows: rows,
        corners: corners.map((c) => List<double>.from(c)).toList(),
        mesh: {for (final entry in mesh.entries) entry.key: List<double>.from(entry.value)},
        content: content,
        resource: resource,
        text: text,
        textColor: textColor,
        fontSizePercent: fontSizePercent,
        textAlign: textAlign,
        textVerticalAlign: textVerticalAlign,
        textScroll: textScroll,
        textAngle: textAngle,
        textFollowShape: textFollowShape,
        textBackground: textBackground,
        textSpeed: textSpeed,
        fit: fit,
        contentZoom: contentZoom,
        opacity: opacity,
        brightness: brightness,
        border: border,
        borderColor: borderColor,
        shadow: shadow,
        dimensions: dimensions,
        physicalWidth: physicalWidth,
        physicalHeight: physicalHeight,
        annotationColor: annotationColor,
        annotationSize: annotationSize,
      );

  void assignFrom(ScreenConfig other) {
    id = other.id;
    name = other.name;
    x = other.x;
    y = other.y;
    width = other.width;
    height = other.height;
    rotation = other.rotation;
    shape = other.shape;
    bend = other.bend;
    cols = other.cols;
    rows = other.rows;
    corners = other.corners;
    mesh = other.mesh;
    content = other.content;
    resource = other.resource;
    text = other.text;
    textColor = other.textColor;
    fontSizePercent = other.fontSizePercent;
    textAlign = other.textAlign;
    textVerticalAlign = other.textVerticalAlign;
    textScroll = other.textScroll;
    textAngle = other.textAngle;
    textFollowShape = other.textFollowShape;
    textBackground = other.textBackground;
    textSpeed = other.textSpeed;
    fit = other.fit;
    contentZoom = other.contentZoom;
    opacity = other.opacity;
    brightness = other.brightness;
    border = other.border;
    borderColor = other.borderColor;
    shadow = other.shadow;
    dimensions = other.dimensions;
    physicalWidth = other.physicalWidth;
    physicalHeight = other.physicalHeight;
    annotationColor = other.annotationColor;
    annotationSize = other.annotationSize;
  }
}

class SceneAnnotation {
  ui.Offset start, end;
  String label;
  ui.Color color;
  double size;
  SceneAnnotation(this.start, this.end, this.label, this.color, this.size);
  SceneAnnotation copy() => SceneAnnotation(start, end, label, color, size);
}

class Scene {
  double width = 1920, height = 1080;
  int? background;
  ui.Color backgroundColor = colorFromHex('#253248');
  String backgroundFit = 'cover';
  double backgroundZoom = 1, backgroundBrightness = 1;
  List<ScreenConfig> screens = [ScreenConfig.create(1)];
  List<SceneAnnotation> annotations = [];

  Scene();

  Scene copy() => Scene()
    ..width = width
    ..height = height
    ..background = background
    ..backgroundColor = backgroundColor
    ..backgroundFit = backgroundFit
    ..backgroundZoom = backgroundZoom
    ..backgroundBrightness = backgroundBrightness
    ..screens = screens.map((s) => s.copy()).toList()
    ..annotations = annotations.map((a) => a.copy()).toList();

  void assignFrom(Scene other) {
    width = other.width;
    height = other.height;
    background = other.background;
    backgroundColor = other.backgroundColor;
    backgroundFit = other.backgroundFit;
    backgroundZoom = other.backgroundZoom;
    backgroundBrightness = other.backgroundBrightness;
    screens = other.screens;
    annotations = other.annotations;
  }
}

// 计算屏幕曲面、四角透视和局部网格变形后的画布坐标。
ui.Offset surfacePoint(ScreenConfig s, double u, double v) {
  var x = u, y = v;
  if (s.shape == 'curve') y += s.bend * (1 - (2 * u - 1) * (2 * u - 1)) * 0.35;
  if (s.shape == 'fold') y += (2 * u - 1).abs() * s.bend * 0.45;
  if (s.shape == 'cylinder') {
    final angle = (u - 0.5) * 3.141592653589793 * (0.25 + s.bend * 0.65);
    final edge = 3.141592653589793 * (0.25 + s.bend * 0.65) / 2;
    x = 0.5 + (math.sin(angle) / math.sin(edge)) / 2;
    y = 0.5 + (v - 0.5) * (0.6 + 0.4 * math.cos(angle));
  }
  // Map the square texture grid to a disk before applying control-point edits.
  final circle = s.shape == 'circle';
  if (circle) {
    final horizontal = 2 * u - 1;
    final vertical = 2 * v - 1;
    x = (1 + horizontal * math.sqrt(1 - vertical * vertical / 2)) / 2;
    y = (1 + vertical * math.sqrt(1 - horizontal * horizontal / 2)) / 2;
  }
  final weights = [(1 - u) * (1 - v), u * (1 - v), u * v, (1 - u) * v];
  for (var i = 0; i < s.corners.length; i++) {
    x += s.corners[i][0] * weights[i];
    y += s.corners[i][1] * weights[i];
  }
  final col = (s.cols - 1) < (u * s.cols).floor() ? (s.cols - 1) : (u * s.cols).floor();
  final row = (s.rows - 1) < (v * s.rows).floor() ? (s.rows - 1) : (v * s.rows).floor();
  final tx = u * s.cols - col, ty = v * s.rows - row;
  for (final item in [
    [0, 0, (1 - tx) * (1 - ty)],
    [1, 0, tx * (1 - ty)],
    [1, 1, tx * ty],
    [0, 1, (1 - tx) * ty],
  ]) {
    final offset = s.mesh['${col + item[0].toInt()},${row + item[1].toInt()}'];
    if (offset != null) {
      final weight = item[2].toDouble();
      x += offset[0] * weight;
      y += offset[1] * weight;
    }
  }
  final radians = s.rotation * 3.141592653589793 / 180;
  final diameter = math.min(s.width, s.height);
  final dx = (x - 0.5) * (circle ? diameter : s.width);
  final dy = (y - 0.5) * (circle ? diameter : s.height);
  return ui.Offset(
    s.x + s.width / 2 + dx * math.cos(radians) - dy * math.sin(radians),
    s.y + s.height / 2 + dx * math.sin(radians) + dy * math.cos(radians),
  );
}

// 屏幕轮廓与点击命中共用曲面边界。
List<ui.Offset> boundary(ScreenConfig s) {
  final points = <ui.Offset>[];
  for (var i = 0; i <= 24; i++) points.add(surfacePoint(s, i / 24, 0));
  for (var i = 1; i <= 12; i++) points.add(surfacePoint(s, 1, i / 12));
  for (var i = 23; i >= 0; i--) points.add(surfacePoint(s, i / 24, 1));
  for (var i = 11; i > 0; i--) points.add(surfacePoint(s, 0, i / 12));
  return points;
}

bool contains(List<ui.Offset> points, ui.Offset point) {
  var inside = false;
  for (var i = 0, j = points.length - 1; i < points.length; j = i++) {
    final a = points[i], b = points[j];
    if ((a.dy > point.dy) != (b.dy > point.dy) &&
        point.dx < (b.dx - a.dx) * (point.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}

// 对拖动位移作反向旋转，保存为屏体局部坐标。
List<double> localDelta(ScreenConfig s, double dx, double dy) {
  final angle = -s.rotation * 3.141592653589793 / 180;
  final diameter = math.min(s.width, s.height);
  return [
    (dx * math.cos(angle) - dy * math.sin(angle)) / (s.shape == 'circle' ? diameter : s.width),
    (dx * math.sin(angle) + dy * math.cos(angle)) / (s.shape == 'circle' ? diameter : s.height),
  ];
}
