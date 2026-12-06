import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'model.dart';

typedef ProjectMedia = ({int id, String key, String name, String kind});

Set<int> sceneMediaIds(Scene scene) => {
  if (scene.background case final id?) id,
  for (final screen in scene.screens)
    if ((screen.content == 'image' || screen.content == 'video') &&
        screen.resource != null)
      screen.resource!,
};

class VideoProject {
  const VideoProject({
    required this.scene,
    required this.media,
    required this.exportSize,
    required this.duration,
    required this.format,
  });

  final Scene scene;
  final Map<int, ProjectMedia> media;
  final String exportSize;
  final String duration;
  final String format;

  Uint8List encode() => utf8.encode(
    jsonEncode({
      'kind': 'led-video',
      'scene': {
        'width': scene.width,
        'height': scene.height,
        'background': scene.background,
        'backgroundColor': scene.backgroundColor.toARGB32(),
        'backgroundFit': scene.backgroundFit,
        'backgroundZoom': scene.backgroundZoom,
        'backgroundBrightness': scene.backgroundBrightness,
        'screens': scene.screens.map(_encodeScreen).toList(),
        'annotations': [
          for (final a in scene.annotations)
            {
              'start': [a.start.dx, a.start.dy],
              'end': [a.end.dx, a.end.dy],
              'label': a.label,
              'color': a.color.toARGB32(),
              'size': a.size,
            },
        ],
      },
      'media': [
        for (final id in sceneMediaIds(scene))
          if (media[id] case final asset?)
            {
              'id': id,
              'key': asset.key,
              'name': asset.name,
              'kind': asset.kind,
            },
      ],
      'export': {'size': exportSize, 'duration': duration, 'format': format},
    }),
  );

  factory VideoProject.decode(Uint8List bytes) {
    try {
      final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (data['kind'] != 'led-video') throw const FormatException();
      final fields = data['scene'] as Map<String, dynamic>;
      final scene = Scene()
        ..width = _number(fields['width'])
        ..height = _number(fields['height'])
        ..background = fields['background'] as int?
        ..backgroundColor = _color(fields['backgroundColor'])
        ..backgroundFit = _choice(fields['backgroundFit'], _fitOptions)
        ..backgroundZoom = _number(fields['backgroundZoom'])
        ..backgroundBrightness = _number(fields['backgroundBrightness'])
        ..screens = [
          for (final s in fields['screens'] as List) _decodeScreen(s),
        ]
        ..annotations = [
          for (final a in fields['annotations'] as List) _decodeAnnotation(a),
        ];
      if (scene.width < 320 ||
          scene.width > 3840 ||
          scene.height < 240 ||
          scene.height > 3840 ||
          scene.screens.length > 8 ||
          scene.screens.map((s) => s.id).toSet().length !=
              scene.screens.length) {
        throw const FormatException();
      }

      final media = <int, ProjectMedia>{};
      final keys = <String>{};
      for (final asset in data['media'] as List) {
        final id = _positiveInt(asset['id']);
        final key = asset['key'] as String;
        final name = asset['name'] as String;
        if (media.containsKey(id) ||
            !keys.add(key) ||
            !_uuid.hasMatch(key) ||
            name.isEmpty ||
            name.length > 255 ||
            _invalidFileName.hasMatch(name)) {
          throw const FormatException();
        }
        media[id] = (
          id: id,
          key: key,
          name: name,
          kind: _choice(asset['kind'], const {'image', 'video'}),
        );
      }
      if (media.length != sceneMediaIds(scene).length ||
          (scene.background != null &&
              media[scene.background]?.kind != 'image') ||
          scene.screens.any(
            (screen) =>
                screen.resource != null &&
                media[screen.resource]?.kind != screen.content,
          )) {
        throw const FormatException();
      }
      final export = data['export'] as Map<String, dynamic>;
      return VideoProject(
        scene: scene,
        media: media,
        exportSize: _choice(export['size'], const {
          'scene',
          '1280',
          '1920',
          '2560',
        }),
        duration: _choice(export['duration'], const {'5', '10', '15', '30'}),
        format: _choice(export['format'], const {'mp4', 'webm'}),
      );
    } on FormatException {
      throw const FormatException('视频记录格式无效。');
    } on TypeError {
      throw const FormatException('视频记录格式无效。');
    } on NoSuchMethodError {
      throw const FormatException('视频记录格式无效。');
    }
  }
}

final _uuid = RegExp(r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$');
final _invalidFileName = RegExp(r'[\\/\x00-\x1f\x7f]');
const _fitOptions = {'cover', 'contain', 'stretch'};

Map<String, Object?> _encodeScreen(ScreenConfig s) => {
  'id': s.id,
  'name': s.name,
  'x': s.x,
  'y': s.y,
  'width': s.width,
  'height': s.height,
  'rotation': s.rotation,
  'shape': s.shape,
  'bend': s.bend,
  'cols': s.cols,
  'rows': s.rows,
  'corners': s.corners,
  'mesh': s.mesh,
  'content': s.content,
  'resource': s.content == 'image' || s.content == 'video' ? s.resource : null,
  'text': s.text,
  'textColor': s.textColor.toARGB32(),
  'fontSizePercent': s.fontSizePercent,
  'textAlign': s.textAlign,
  'textVerticalAlign': s.textVerticalAlign,
  'textScroll': s.textScroll,
  'textAngle': s.textAngle,
  'textFollowShape': s.textFollowShape,
  'textBackground': s.textBackground.toARGB32(),
  'textSpeed': s.textSpeed,
  'fit': s.fit,
  'contentZoom': s.contentZoom,
  'opacity': s.opacity,
  'brightness': s.brightness,
  'border': s.border,
  'borderColor': s.borderColor.toARGB32(),
  'shadow': s.shadow,
  'dimensions': s.dimensions,
  'physicalWidth': s.physicalWidth,
  'physicalHeight': s.physicalHeight,
  'annotationColor': s.annotationColor.toARGB32(),
  'annotationSize': s.annotationSize,
};

ScreenConfig _decodeScreen(Map<String, dynamic> s) {
  final cols = _positiveInt(s['cols'], max: 200);
  final rows = _positiveInt(s['rows'], max: 200);
  final corners = (s['corners'] as List).map(_point).toList();
  if (corners.length != 4) throw const FormatException();
  final mesh = <String, List<double>>{};
  for (final entry in (s['mesh'] as Map<String, dynamic>).entries) {
    final parts = entry.key.split(',').map(int.tryParse).toList();
    if (parts.length != 2 ||
        parts[0] == null ||
        parts[1] == null ||
        parts[0]! < 0 ||
        parts[0]! > cols ||
        parts[1]! < 0 ||
        parts[1]! > rows) {
      throw const FormatException();
    }
    mesh[entry.key] = _point(entry.value);
  }
  return ScreenConfig(
    id: _positiveInt(s['id']),
    name: s['name'] as String,
    x: _number(s['x']),
    y: _number(s['y']),
    width: _number(s['width']),
    height: _number(s['height']),
    rotation: _number(s['rotation']),
    shape: _choice(s['shape'], shapeNames.keys),
    bend: _number(s['bend']),
    cols: cols,
    rows: rows,
    corners: corners,
    mesh: mesh,
    content: _choice(s['content'], const {'text', 'image', 'video', 'bars'}),
    resource: s['resource'] as int?,
    text: s['text'] as String,
    textColor: _color(s['textColor']),
    fontSizePercent: _number(s['fontSizePercent']),
    textAlign: _choice(s['textAlign'], const {
      'left',
      'center',
      'right',
      'justify',
    }),
    textVerticalAlign: _choice(s['textVerticalAlign'], const {
      'top',
      'middle',
      'bottom',
    }),
    textScroll: _choice(s['textScroll'], const {
      'fixed',
      'forward',
      'backward',
    }),
    textAngle: _number(s['textAngle']),
    textFollowShape: s['textFollowShape'] as bool,
    textBackground: _color(s['textBackground']),
    textSpeed: _number(s['textSpeed']),
    fit: _choice(s['fit'], _fitOptions),
    contentZoom: _number(s['contentZoom']),
    opacity: _number(s['opacity']),
    brightness: _number(s['brightness']),
    border: _number(s['border']),
    borderColor: _color(s['borderColor']),
    shadow: s['shadow'] as bool,
    dimensions: s['dimensions'] as bool,
    physicalWidth: _number(s['physicalWidth']),
    physicalHeight: _number(s['physicalHeight']),
    annotationColor: _color(s['annotationColor']),
    annotationSize: _number(s['annotationSize']),
  );
}

SceneAnnotation _decodeAnnotation(Map<String, dynamic> a) => SceneAnnotation(
  _offset(a['start']),
  _offset(a['end']),
  a['label'] as String,
  _color(a['color']),
  _number(a['size']),
);

ui.Offset _offset(Object? value) {
  final point = _point(value);
  return ui.Offset(point[0], point[1]);
}

List<double> _point(Object? value) {
  if (value is! List || value.length != 2) throw const FormatException();
  return [_number(value[0]), _number(value[1])];
}

double _number(Object? value) {
  if (value is! num || !value.isFinite) throw const FormatException();
  return value.toDouble();
}

int _positiveInt(Object? value, {int max = 0x7fffffff}) {
  if (value is! int || value < 1 || value > max) throw const FormatException();
  return value;
}

ui.Color _color(Object? value) {
  if (value is! int || value < 0 || value > 0xffffffff)
    throw const FormatException();
  return ui.Color(value);
}

String _choice(Object? value, Iterable<String> choices) {
  if (value is! String || !choices.contains(value))
    throw const FormatException();
  return value;
}
