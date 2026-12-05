import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../services/desktop.dart';
import '../theme.dart';
import '../widgets/controls.dart';
import '../widgets/workbench.dart';
import 'model.dart';
import 'render.dart';
import 'resources.dart';
import 'text_layout.dart';
import 'video_export.dart';

class EffectScreen extends StatefulWidget {
  final bool active;
  const EffectScreen({super.key, this.active = true});

  @override
  State<EffectScreen> createState() => _EffectScreenState();
}

class _DragState {
  final ui.Offset start;
  final ScreenConfig screen;
  final Handle? handle;
  SceneAnnotation? annotation;
  _DragState(this.start, this.screen, this.handle);
}

class _EffectScreenState extends State<EffectScreen>
    with TickerProviderStateMixin {
  Scene _scene = Scene();
  final Map<int, MediaResource> _resources = {};
  final Map<String, TextEditingController> _c = {};
  int _selected = 1, _nextId = 2, _nextResource = 1, _loading = 0;
  bool _playing = true,
      _mesh = false,
      _guides = true,
      _recording = false,
      _canceled = false,
      _pngBusy = false;
  String _zoom = 'fit';
  double _time = 0, _lastFrame = 0, _progress = 0;
  Ticker? _ticker;
  _DragState? _drag;
  String? _annotationMode;
  final List<Scene> _history = [], _future = [];
  String? _editingKey;
  String _exportSize = '1920', _duration = '15', _videoFormat = 'mp4';
  FToasterEntry? _lastToast;

  static const _keys = [
    'canvasW',
    'canvasH',
    'annotationText',
    'name',
    'x',
    'y',
    'sw',
    'sh',
    'rotation',
    'cols',
    'rows',
    'physicalW',
    'physicalH',
    'border',
    'annotationSize',
    'textSpeed',
    'text',
  ];

  ScreenConfig? get _current => _scene.screens
      .where((s) => s.id == _selected)
      .fold<ScreenConfig?>(
        null,
        (previous, value) => previous ?? (value.id == _selected ? value : null),
      );

  @override
  void initState() {
    super.initState();
    for (final key in _keys) {
      _c[key] = TextEditingController();
    }
    _syncControls();
    _ticker = createTicker(_tick);
  }

  @override
  void didUpdateWidget(covariant EffectScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active) {
      _ticker ??= createTicker(_tick);
      if (!_ticker!.isActive) _ticker!.start();
    } else {
      _ticker?.stop();
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _tick(Duration elapsed) {
    final now = elapsed.inMilliseconds.toDouble();
    if (widget.active && _lastFrame != 0 && now - _lastFrame >= 30) {
      if (_playing && !_recording)
        _time += math.min(0.1, (now - _lastFrame) / 1000);
      _lastFrame = now;
      if (!_recording) setState(() {});
    } else if (_lastFrame == 0) {
      _lastFrame = now;
    }
  }

  void _notify(String message, [bool error = false]) {
    if (!mounted) return;
    _lastToast?.dismiss();
    _lastToast = showAppToast(
      context,
      message,
      error: error,
      duration: const Duration(seconds: 4),
    );
  }

  String _formatOutput(String key, double value) {
    if (key == 'fontSizePercent') return '${value.round()}%';
    if (key == 'textAngle') return '${value.toStringAsFixed(1)}°';
    return '${(value * 100).round()}%';
  }

  void _set(String key, TextEditingController controller, String value) {
    if (controller.text != value && _editingKey != key) controller.text = value;
  }

  void _syncControls() {
    final s = _current;
    _set('canvasW', _c['canvasW']!, _scene.width.toInt().toString());
    _set('canvasH', _c['canvasH']!, _scene.height.toInt().toString());
    _set(
      'annotationText',
      _c['annotationText']!,
      _c['annotationText']!.text.isEmpty ? '尺寸标注' : _c['annotationText']!.text,
    );
    if (s != null) {
      _set('name', _c['name']!, s.name);
      _set('x', _c['x']!, s.x.round().toString());
      _set('y', _c['y']!, s.y.round().toString());
      _set('sw', _c['sw']!, s.width.round().toString());
      _set('sh', _c['sh']!, s.height.round().toString());
      _set('rotation', _c['rotation']!, s.rotation.toInt().toString());
      _set('cols', _c['cols']!, s.cols.toString());
      _set('rows', _c['rows']!, s.rows.toString());
      _set('physicalW', _c['physicalW']!, s.physicalWidth.toInt().toString());
      _set('physicalH', _c['physicalH']!, s.physicalHeight.toInt().toString());
      _set('border', _c['border']!, s.border.toInt().toString());
      _set(
        'annotationSize',
        _c['annotationSize']!,
        s.annotationSize.toInt().toString(),
      );
      _set('textSpeed', _c['textSpeed']!, s.textSpeed.toInt().toString());
      _set('text', _c['text']!, s.text);
    }
    if (s != null && s.content == 'text') {
      _precomputeArea(s);
    }
  }

  void _precomputeArea(ScreenConfig s) {
    if (s.textFollowShape) return;
    computeTextArea(s).then((_) {
      if (mounted) setState(() {});
    });
  }

  void _checkpoint() {
    _history.add(_scene.copy());
    if (_history.length > 60) _history.removeAt(0);
    _future.clear();
  }

  void _restore(bool undo) {
    final from = undo ? _history : _future;
    final to = undo ? _future : _history;
    if (from.isEmpty) return;
    to.add(_scene.copy());
    _scene = from.removeLast();
    if (_current == null) {
      _selected = _scene.screens.isEmpty ? 0 : _scene.screens.last.id;
    }
    _syncControls();
    setState(() {});
  }

  void _beginEdit(String key) {
    if (_editingKey == key) return;
    _checkpoint();
    _editingKey = key;
  }

  void _endEdit() => _editingKey = null;

  void _setNum(
    String key,
    String value,
    void Function(double) apply, {
    bool integer = false,
  }) {
    final parsed = num.tryParse(value.trim());
    if (parsed == null || !parsed.isFinite) return;
    final s = _current;
    if (s == null) return;
    _beginEdit(key);
    apply(integer ? parsed.round().toDouble() : parsed.toDouble());
    if (key == 'cols' || key == 'rows') s.mesh.clear();
    setState(() {});
  }

  Future<MediaResource> _loadResource(String path, String kind) async {
    setState(() => _loading++);
    try {
      final resource = MediaResource(
        id: _nextResource++,
        name: p.basename(path),
        kind: kind,
        path: path,
      );
      if (kind == 'image') {
        await loadImageResource(resource);
      } else {
        await prepareVideo(resource);
      }
      _resources[resource.id] = resource;
      return resource;
    } finally {
      if (mounted) setState(() => _loading--);
    }
  }

  Future<void> _pickBackground() async {
    final path = await openMediaDialog(video: false);
    if (path == null) return;
    final resource = await _loadResource(path, 'image');
    _checkpoint();
    setState(() {
      _scene.background = resource.id;
      _syncControls();
    });
  }

  Future<void> _pickMedia() async {
    final s = _current;
    if (s == null) return;
    final kind = s.content;
    if (kind != 'image' && kind != 'video') return;
    final path = await openMediaDialog(video: kind == 'video');
    if (path == null) return;
    final resource = await _loadResource(path, kind);
    if (_scene.screens.any((item) => item.id == s.id)) {
      _checkpoint();
      setState(() {
        s.resource = resource.id;
        s.content = kind;
        _syncControls();
      });
    }
  }

  void _addScreen() {
    if (_scene.screens.length >= 8) return;
    _checkpoint();
    setState(() {
      final s = ScreenConfig.create(_nextId++);
      s.width = _scene.width * 0.45;
      s.height = _scene.height * 0.25;
      s.x = (_scene.width - s.width) / 2;
      s.y = (_scene.height - s.height) / 2;
      _scene.screens.add(s);
      _selected = s.id;
      _syncControls();
    });
  }

  void _duplicate() {
    final s = _current;
    if (s == null || _scene.screens.length >= 8) return;
    _checkpoint();
    setState(() {
      final copy = s.copy();
      copy.id = _nextId++;
      copy.name = '${copy.name} 副本';
      copy.x += 40;
      copy.y += 40;
      _scene.screens.add(copy);
      _selected = copy.id;
      _syncControls();
    });
  }

  void _delete() {
    final s = _current;
    if (s == null) return;
    _checkpoint();
    setState(() {
      _scene.screens.removeWhere((item) => item.id == s.id);
      _selected = _scene.screens.isEmpty ? 0 : _scene.screens.last.id;
      _syncControls();
    });
  }

  void _moveLayer(int delta) {
    final index = _scene.screens.indexWhere((s) => s.id == _selected);
    final to = index + delta;
    if (index < 0 || to < 0 || to >= _scene.screens.length) return;
    _checkpoint();
    setState(() {
      final tmp = _scene.screens[index];
      _scene.screens[index] = _scene.screens[to];
      _scene.screens[to] = tmp;
    });
  }

  void _applyCanvasSize() {
    final width = int.tryParse(_c['canvasW']!.text) ?? 0;
    final height = int.tryParse(_c['canvasH']!.text) ?? 0;
    if (width < 320 || width > 3840 || height < 240 || height > 3840) {
      _notify('画布宽度应为 320–3840，高度为 240–3840 的整数。', true);
      return;
    }
    _checkpoint();
    setState(() {
      final sx = width / _scene.width, sy = height / _scene.height;
      for (final s in _scene.screens) {
        s.x *= sx;
        s.y *= sy;
        s.width *= sx;
        s.height *= sy;
      }
      for (final a in _scene.annotations) {
        a.start = ui.Offset(a.start.dx * sx, a.start.dy * sy);
        a.end = ui.Offset(a.end.dx * sx, a.end.dy * sy);
      }
      _scene.width = width.toDouble();
      _scene.height = height.toDouble();
      _syncControls();
    });
  }

  void _resetShape() {
    final s = _current;
    if (s == null || _recording) return;
    _checkpoint();
    setState(() {
      s.mesh.clear();
      s.corners = [
        [0, 0],
        [0, 0],
        [0, 0],
        [0, 0],
      ];
      s.rotation = 0;
      s.shape = 'plane';
      _syncControls();
    });
  }

  void _fontStep(double delta) {
    final s = _current;
    if (s == null || _recording) return;
    _checkpoint();
    setState(() {
      s.fontSizePercent = math.max(1, math.min(200, s.fontSizePercent + delta));
    });
  }

  List<Handle> _computeHandles() {
    final s = _current;
    if (s == null || !_guides) return [];
    final result = <Handle>[];
    if (_mesh) {
      for (var r = 0; r <= s.rows; r++) {
        for (var c = 0; c <= s.cols; c++) {
          result.add(
            Handle(surfacePoint(s, c / s.cols, r / s.rows), key: '$c,$r'),
          );
        }
      }
    } else {
      final uv = [
        [0.0, 0.0],
        [1.0, 0.0],
        [1.0, 1.0],
        [0.0, 1.0],
      ];
      for (var i = 0; i < uv.length; i++) {
        result.add(Handle(surfacePoint(s, uv[i][0], uv[i][1]), index: i));
      }
    }
    return result;
  }

  ui.Offset _pointOf(PointerEvent event, BuildContext context, double scale) {
    final box = context.findRenderObject() as RenderBox;
    final local = box.globalToLocal(event.position);
    return ui.Offset(local.dx / scale, local.dy / scale);
  }

  void _pointerDown(PointerEvent event, BuildContext context, double scale) {
    if (_recording || event is! PointerDownEvent || event.buttons != 1) return;
    final point = _pointOf(event, context, scale);
    if (_annotationMode != null) {
      final s = _current;
      final label = _c['annotationText']!.text.isEmpty
          ? '尺寸标注'
          : _c['annotationText']!.text;
      _drag = _DragState(point, s ?? ScreenConfig.create(0), null)
        ..annotation = SceneAnnotation(
          point,
          point,
          label,
          s?.annotationColor ?? colorFromHex('#ff5f5f'),
          s?.annotationSize ?? 24,
        );
      setState(() {});
      return;
    }
    final threshold = 12 / scale;
    Handle? handle;
    for (final h in _computeHandles()) {
      if ((h.point - point).distance < threshold) {
        handle = h;
        break;
      }
    }
    ScreenConfig? hit;
    if (handle == null) {
      for (final s in _scene.screens.reversed) {
        if (contains(boundary(s), point)) {
          hit = s;
          break;
        }
      }
      if (hit != null) _selected = hit.id;
    }
    final s = _current;
    _syncControls();
    if (s == null) {
      setState(() {});
      return;
    }
    _checkpoint();
    _drag = _DragState(point, s.copy(), handle);
    setState(() {});
  }

  void _pointerMove(PointerEvent event, BuildContext context, double scale) {
    final drag = _drag;
    if (drag == null) return;
    final point = _pointOf(event, context, scale);
    if (drag.annotation != null) {
      setState(() {
        drag.annotation!.end = _annotationMode == 'horizontal'
            ? ui.Offset(point.dx, drag.start.dy)
            : _annotationMode == 'vertical'
            ? ui.Offset(drag.start.dx, point.dy)
            : point;
      });
      return;
    }
    final s = _current;
    if (s == null) return;
    final dx = point.dx - drag.start.dx, dy = point.dy - drag.start.dy;
    setState(() {
      if (drag.handle != null) {
        final delta = localDelta(drag.screen, dx, dy);
        if (drag.handle!.key != null) {
          final offset = drag.screen.mesh[drag.handle!.key] ?? [0.0, 0.0];
          s.mesh[drag.handle!.key!] = [
            offset[0] + delta[0],
            offset[1] + delta[1],
          ];
        } else if (drag.handle!.index != null) {
          final i = drag.handle!.index!;
          s.corners[i] = [
            drag.screen.corners[i][0] + delta[0],
            drag.screen.corners[i][1] + delta[1],
          ];
        }
      } else {
        s.x = (drag.screen.x + dx).round().toDouble();
        s.y = (drag.screen.y + dy).round().toDouble();
      }
    });
  }

  void _pointerUp(PointerEvent event) {
    final drag = _drag;
    if (drag == null) return;
    if (drag.annotation != null) {
      final annotation = drag.annotation!;
      if ((annotation.end - annotation.start).distance > 8) {
        _checkpoint();
        _scene.annotations.add(annotation);
      }
    }
    _drag = null;
    _annotationMode = null;
    setState(() {});
  }

  Future<Uint8List?> _scenePngBytes() async {
    final longEdge = _exportSize == 'scene' ? 0 : int.parse(_exportSize);
    final scale = longEdge == 0
        ? 1.0
        : longEdge /
              (_scene.width > _scene.height ? _scene.width : _scene.height);
    final w = math.max(2, ((_scene.width * scale).round() ~/ 2) * 2);
    final h = math.max(2, ((_scene.height * scale).round() ~/ 2) * 2);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    renderScene(
      canvas,
      _scene,
      _resources,
      _time,
      width: w.toDouble(),
      height: h.toDouble(),
    );
    final image = await recorder.endRecording().toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  String get _exportName =>
      'LED效果-${_scene.width.toInt()}x${_scene.height.toInt()}-${DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[:.]'), '-')}';

  Future<void> _exportPng() async {
    if (_loading > 0) {
      _notify('素材正在读取，请稍后导出。');
      return;
    }
    setState(() => _pngBusy = true);
    try {
      final bytes = await _scenePngBytes();
      if (bytes == null) throw Exception('图片编码失败。');
      final path = await saveFileDialog(
        suggestedName: _exportName,
        format: 'png',
        video: false,
        bytes: bytes,
      );
      _notify(path == null ? '已取消保存' : '已保存：$path');
    } catch (e) {
      _notify('导出失败：$e', true);
    } finally {
      if (mounted) setState(() => _pngBusy = false);
    }
  }

  Future<void> _exportVideo() async {
    if (_recording) return;
    if (_loading > 0) {
      _notify('素材正在读取，请稍后导出。');
      return;
    }
    final previousTime = _time;
    _canceled = false;
    setState(() {
      _recording = true;
      _progress = 0;
    });
    final previous = _playing;
    try {
      final result = await exportVideo(
        scene: _scene,
        resources: _resources,
        settings: ExportSettings(
          longEdge: _exportSize == 'scene' ? 0 : int.parse(_exportSize),
          duration: int.parse(_duration),
          format: _videoFormat,
        ),
        onProgress: (value) {
          if (mounted) setState(() => _progress = value);
        },
        canceled: () => _canceled,
      );
      if (_canceled) {
        _notify('已取消视频导出');
      } else {
        final path = await saveFileDialog(
          suggestedName: _exportName,
          format: _videoFormat,
          video: true,
          bytes: result.bytes,
        );
        _notify(path == null ? '已取消保存' : '已保存：$path');
      }
    } catch (e) {
      _notify('视频导出失败：${e.toString().replaceFirst('Exception: ', '')}', true);
    } finally {
      _recording = false;
      _time = previousTime;
      _playing = previous;
      if (mounted) setState(() {});
    }
  }

  void _cancelExport() {
    _canceled = true;
    cancelEncoding();
  }

  Widget _sidebar(
    String title,
    List<Widget> children, {
    required double width,
    bool trailing = false,
    double spacing = 0,
  }) => WorkbenchSidebar(
    title: title,
    width: width,
    trailing: trailing,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: spacing,
      children: children,
    ),
  );

  Widget _hint(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 10,
      color: context.theme.colors.mutedForeground,
      height: 1.8,
    ),
  );

  Widget _sceneSection(String title, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [SectionHeading(title), ...children],
  );

  Widget _backgroundControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      SelectField<String>(
        label: '背景填充',
        value: _scene.backgroundFit,
        items: const {'cover': '等比铺满', 'contain': '完整显示', 'stretch': '拉伸填充'},
        onChanged: (value) {
          if (value == null) return;
          _checkpoint();
          setState(() => _scene.backgroundFit = value);
        },
      ),
      SliderRow(
        label: '背景缩放',
        value: _scene.backgroundZoom,
        min: 0.2,
        max: 3,
        step: 0.01,
        displayed: _formatOutput('backgroundZoom', _scene.backgroundZoom),
        onChanged: (value) {
          _checkpoint();
          setState(() => _scene.backgroundZoom = value);
        },
      ),
      SliderRow(
        label: '背景亮度',
        value: _scene.backgroundBrightness,
        min: 0.1,
        max: 2,
        step: 0.01,
        displayed: _formatOutput(
          'backgroundBrightness',
          _scene.backgroundBrightness,
        ),
        onChanged: (value) {
          _checkpoint();
          setState(() => _scene.backgroundBrightness = value);
        },
      ),
    ],
  );

  Widget _leftPanel(double width) {
    final screen = _current;
    final background = _resources[_scene.background];
    final separator = Divider(height: 1, color: context.theme.colors.border);
    final motionDuration = workbenchMotionDuration(context);
    final imageControls = background == null
        ? const SizedBox(width: double.infinity)
        : _backgroundControls();
    return _sidebar(
      '整体配置',
      [
        _sceneSection('场景背景', [
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: SideButton(
                  background == null ? '上传背景图片' : '更换背景图片',
                  icon: TablerIcons.plus,
                  onPressed: _pickBackground,
                ),
              ),
              if (background != null)
                AppIconButton(
                  icon: TablerIcons.x,
                  tooltip: '移除背景',
                  onPress: () {
                    _checkpoint();
                    setState(() => _scene.background = null);
                  },
                ),
            ],
          ),
          if (background != null)
            Text(
              background.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.theme.typography.body.xs.copyWith(
                color: context.theme.colors.mutedForeground,
              ),
            ),
          ColorField(
            label: '底色',
            value: _scene.backgroundColor,
            onChanged: (color) {
              _checkpoint();
              setState(() => _scene.backgroundColor = color);
            },
          ),
          if (motionDuration == Duration.zero)
            imageControls
          else
            AnimatedSize(
              duration: motionDuration,
              curve: workbenchTransitionCurve,
              alignment: Alignment.topCenter,
              child: imageControls,
            ),
        ]),
        separator,
        _sceneSection('画布尺寸', [
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: NumberField(
                  label: '宽 / px',
                  controller: _c['canvasW']!,
                  onChanged: (_) {},
                  min: 320,
                  max: 3840,
                ),
              ),
              Expanded(
                child: NumberField(
                  label: '高 / px',
                  controller: _c['canvasH']!,
                  onChanged: (_) {},
                  min: 240,
                  max: 3840,
                ),
              ),
            ],
          ),
          SideButton('应用画布尺寸', onPressed: _applyCanvasSize),
        ]),
        separator,
        _sceneSection('编辑选项', [
          CheckRow(
            label: '显示并编辑控制网格',
            value: _mesh,
            onChanged: (v) => setState(() => _mesh = v ?? false),
          ),
          CheckRow(
            label: '显示选中屏体控制点',
            value: _guides,
            onChanged: (v) => setState(() => _guides = v ?? false),
          ),
          SideButton(
            '重置当前屏体变形',
            onPressed: screen == null ? null : _resetShape,
          ),
        ]),
      ],
      width: width,
      spacing: 16,
    );
  }

  Widget _centerPanel() {
    final s = _current;
    return Expanded(
      child: Container(
        color: WorkbenchColors.of(context).viewport,
        child: Column(
          children: [
            WorkbenchBar(
              toolbar: WorkbenchToolbar.editor,
              child: InlineControls(
                children: [
                  FButton(
                    mainAxisSize: MainAxisSize.min,
                    variant: .ghost,
                    onPress: _history.isEmpty || _recording
                        ? null
                        : () => _restore(true),
                    prefix: const Icon(TablerIcons.arrow_back_up, size: 14),
                    child: const Text('撤销', style: TextStyle(fontSize: 11)),
                  ),
                  FButton(
                    mainAxisSize: MainAxisSize.min,
                    variant: .ghost,
                    onPress: _future.isEmpty || _recording
                        ? null
                        : () => _restore(false),
                    prefix: const Icon(TablerIcons.arrow_forward_up, size: 14),
                    child: const Text('重做', style: TextStyle(fontSize: 11)),
                  ),
                  FButton(
                    mainAxisSize: MainAxisSize.min,
                    variant: .ghost,
                    onPress: _recording
                        ? null
                        : () => setState(() {
                            _playing = !_playing;
                            _notify(_playing ? '已暂停预览' : '已恢复预览');
                          }),
                    prefix: Icon(
                      _playing
                          ? TablerIcons.player_pause
                          : TablerIcons.player_play,
                      size: 14,
                    ),
                    child: Text(
                      _playing ? '暂停预览' : '播放预览',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  Text(
                    '${_scene.width.toInt()} × ${_scene.height.toInt()}',
                    style: TextStyle(
                      fontSize: 10,
                      color: context.theme.colors.mutedForeground,
                    ),
                  ),
                  SizedBox(
                    width: 100,
                    child: SelectField<String>(
                      value: _zoom,
                      items: const {
                        'fit': '适应',
                        '50': '50%',
                        '100': '100%',
                        '150': '150%',
                      },
                      onChanged: (v) => setState(() => _zoom = v ?? 'fit'),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final scale = _zoom == 'fit'
                      ? math.min(
                          math.max(1.0, constraints.maxWidth - 32) /
                              _scene.width,
                          math.max(1.0, constraints.maxHeight - 32) /
                              _scene.height,
                        )
                      : double.parse(_zoom) / 100;
                  final stageWidth = _scene.width * scale;
                  final stageHeight = _scene.height * scale;
                  final stage = GestureDetector(
                    onTap: () {},
                    child: Builder(
                      builder: (stageContext) => Listener(
                        onPointerDown: (e) =>
                            _pointerDown(e, stageContext, scale),
                        onPointerMove: (e) =>
                            _pointerMove(e, stageContext, scale),
                        onPointerUp: _pointerUp,
                        onPointerCancel: _pointerUp,
                        child: SizedBox(
                          width: stageWidth,
                          height: stageHeight,
                          child: Stack(
                            children: [
                              CustomPaint(
                                size: Size(stageWidth, stageHeight),
                                painter: _ScenePainter(
                                  scene: _scene,
                                  resources: _resources,
                                  time: _time,
                                ),
                              ),
                              CustomPaint(
                                size: Size(stageWidth, stageHeight),
                                foregroundPainter: _OverlayPainter(
                                  scene: _scene,
                                  selected: _guides ? _selected : null,
                                  mesh: _mesh,
                                  draft: _drag?.annotation,
                                  handles: _computeHandles(),
                                  time: _time,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                  return Center(
                    child: SingleChildScrollView(
                      primary: false,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.all(8),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: context.theme.colors.border,
                            ),
                          ),
                          child: stage,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 38),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: context.theme.colors.card,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 4,
                children: [
                  _hint(
                    s == null
                        ? '暂无屏体，点击右侧添加'
                        : '${s.name} · ${shapeNames[s.shape]} · ${_mesh ? '拖动网格点局部变形' : '拖动四角调整形状'}',
                  ),
                  _hint('选择框与控制点不参与导出'),
                ],
              ),
            ),
            if (_recording)
              Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.theme.colors.card,
                  border: Border.all(color: context.theme.colors.border),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '正在录制 ${(_progress * int.parse(_duration)).toStringAsFixed(1)} / ${_duration} 秒',
                            style: TextStyle(
                              color: context.theme.colors.foreground,
                            ),
                          ),
                        ),
                        SideButton('取消', onPressed: _cancelExport),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FDeterminateProgress(value: _progress),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _screenList() {
    return Wrap(
      spacing: 6,
      children: [
        for (final item in _scene.screens)
          SizedBox(
            child: FButton(
              variant: item.id == _selected ? .secondary : .ghost,
              onPress: () => setState(() {
                _selected = item.id;
                _syncControls();
              }),

              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Text(item.name, overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
      ],
    );
  }

  Widget _rightPanel(double width) {
    final s = _current;
    final hasMedia =
        s != null && (s.content == 'image' || s.content == 'video');
    final isText = s != null && s.content == 'text';
    return _sidebar(
      '屏体配置与导出',
      [
        PanelCard(
          title: '屏体列表',
          trailing: Text(
            '${_scene.screens.length} / 8',
            style: TextStyle(color: context.theme.colors.mutedForeground),
          ),
          children: [
            _screenList(),
            Row(
              children: [
                Expanded(
                  child: SideButton(
                    '添加屏体',
                    icon: TablerIcons.plus,
                    onPressed: _scene.screens.length >= 8 ? null : _addScreen,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: SideButton(
                    '复制',
                    onPressed: s == null ? null : _duplicate,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: SideButton(
                    '删除',
                    onPressed: s == null ? null : _delete,
                    destructive: true,
                  ),
                ),
              ],
            ),
          ],
        ),
        if (s != null) ...[
          PanelCard(
            title: '位置与形状',
            children: [
              FieldLabel(
                '名称',
                AppTextField(
                  controller: _c['name']!,
                  onChanged: (v) {
                    _beginEdit('name');
                    setState(() => s.name = v);
                  },
                  onEditingComplete: _endEdit,
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: NumberField(
                      label: 'X / px',
                      controller: _c['x']!,
                      onChanged: (v) => _setNum('x', v, (n) => s.x = n),
                      integer: true,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NumberField(
                      label: 'Y / px',
                      controller: _c['y']!,
                      onChanged: (v) => _setNum('y', v, (n) => s.y = n),
                      integer: true,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: NumberField(
                      label: '宽 / px',
                      controller: _c['sw']!,
                      onChanged: (v) => _setNum('sw', v, (n) => s.width = n),
                      integer: true,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NumberField(
                      label: '高 / px',
                      controller: _c['sh']!,
                      onChanged: (v) => _setNum('sh', v, (n) => s.height = n),
                      integer: true,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: SelectField<String>(
                      label: '形状',
                      value: s.shape,
                      items: shapeNames,
                      onChanged: (v) {
                        if (v == null) return;
                        _checkpoint();
                        setState(() => s.shape = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NumberField(
                      label: '旋转 / °',
                      controller: _c['rotation']!,
                      onChanged: (v) =>
                          _setNum('rotation', v, (n) => s.rotation = n),
                      integer: true,
                    ),
                  ),
                ],
              ),
              SliderRow(
                label: '弧度 / 折角强度',
                value: s.bend,
                min: 0,
                max: 1,
                step: 0.01,
                displayed: _formatOutput('bend', s.bend),
                onChanged: (v) {
                  _checkpoint();
                  setState(() => s.bend = v);
                },
              ),
              Row(
                children: [
                  Expanded(
                    child: NumberField(
                      label: '网格列数',
                      controller: _c['cols']!,
                      onChanged: (v) => _setNum(
                        'cols',
                        v,
                        (n) => s.cols = n.round(),
                        integer: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NumberField(
                      label: '网格行数',
                      controller: _c['rows']!,
                      onChanged: (v) => _setNum(
                        'rows',
                        v,
                        (n) => s.rows = n.round(),
                        integer: true,
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: SideButton('下移一层', onPressed: () => _moveLayer(-1)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SideButton('上移一层', onPressed: () => _moveLayer(1)),
                  ),
                ],
              ),
            ],
          ),
          PanelCard(
            title: '屏内内容',
            children: [
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final content in ['image', 'video', 'text', 'bars'])
                    FButton(
                      mainAxisSize: MainAxisSize.min,
                      variant: s.content == content ? .secondary : .ghost,
                      onPress: () {
                        _checkpoint();
                        setState(() {
                          s.content = content;
                          final resource = _resources[s.resource ?? -1];
                          if (resource != null && resource.kind != s.content)
                            s.resource = null;
                        });
                      },

                      child: Text(
                        {
                          'image': '图片',
                          'video': '视频',
                          'text': '文字',
                          'bars': '彩条',
                        }[content]!,
                      ),
                    ),
                ],
              ),
              if (hasMedia) ...[
                SideButton(
                  '上传屏内素材',
                  icon: TablerIcons.plus,
                  onPressed: _pickMedia,
                ),
                const SizedBox(height: 8),
                _hint(_resources[s.resource]?.name ?? '尚未上传'),
                SelectField<String>(
                  label: '填充方式',
                  value: s.fit,
                  items: const {
                    'cover': '等比铺满',
                    'contain': '完整显示',
                    'stretch': '拉伸',
                  },
                  onChanged: (v) {
                    if (v == null) return;
                    _checkpoint();
                    setState(() => s.fit = v);
                  },
                ),
              ],
              Row(
                children: [
                  if (isText)
                    Expanded(
                      child: ColorField(
                        label: '文字颜色',
                        value: s.textColor,
                        onChanged: (color) {
                          _checkpoint();
                          setState(() => s.textColor = color);
                        },
                      ),
                    ),
                  Expanded(
                    child: ColorField(
                      label: '背景颜色',
                      value: s.textBackground,
                      onChanged: (color) {
                        _checkpoint();
                        setState(() => s.textBackground = color);
                      },
                    ),
                  ),
                ],
              ),
              if (isText) ...[
                FieldLabel(
                  '显示文字',
                  AppTextField(
                    controller: _c['text']!,
                    maxLines: 3,
                    maxLength: 2000,
                    onChanged: (v) {
                      _beginEdit('text');
                      setState(() => s.text = v);
                      _precomputeArea(s);
                    },
                    onEditingComplete: _endEdit,
                  ),
                ),
                Text(
                  '水平对齐',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.theme.colors.mutedForeground,
                  ),
                ),
                Wrap(
                  children: [
                    for (final align in ['left', 'center', 'right', 'justify'])
                      _choiceButton(
                        s.textAlign == align,
                        {
                          'left': '左对齐',
                          'center': '居中',
                          'right': '右对齐',
                          'justify': '两端对齐',
                        }[align]!,
                        () {
                          _checkpoint();
                          setState(() => s.textAlign = align);
                        },
                      ),
                  ],
                ),
                Text(
                  '垂直对齐',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.theme.colors.mutedForeground,
                  ),
                ),
                Wrap(
                  children: [
                    for (final align in ['top', 'middle', 'bottom'])
                      _choiceButton(
                        s.textVerticalAlign == align,
                        {'top': '顶部', 'middle': '居中', 'bottom': '底部'}[align]!,
                        () {
                          _checkpoint();
                          setState(() => s.textVerticalAlign = align);
                        },
                      ),
                  ],
                ),
                Text(
                  '滚动特效',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.theme.colors.mutedForeground,
                  ),
                ),
                Wrap(
                  children: [
                    for (final scroll in ['fixed', 'forward', 'backward'])
                      _choiceButton(
                        s.textScroll == scroll,
                        {
                          'fixed': '固定',
                          'forward': '向前滚动循环',
                          'backward': '向后滚动循环',
                        }[scroll]!,
                        () {
                          _checkpoint();
                          setState(() => s.textScroll = scroll);
                        },
                      ),
                  ],
                ),
                NumberField(
                  label: '滚动速度 / px·s⁻¹',
                  controller: _c['textSpeed']!,
                  onChanged: (v) =>
                      _setNum('textSpeed', v, (n) => s.textSpeed = n),
                  min: 0,
                  max: 600,
                  enabled: s.textScroll != 'fixed',
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      '字号',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.theme.colors.mutedForeground,
                      ),
                    ),
                    FButton.icon(
                      variant: .ghost,
                      onPress: () => _fontStep(-2),
                      semanticsLabel: '减小字号',
                      child: const Icon(TablerIcons.minus),
                    ),
                    Text(
                      _formatOutput('fontSizePercent', s.fontSizePercent),
                      style: TextStyle(color: context.theme.colors.foreground),
                    ),
                    FButton.icon(
                      variant: .ghost,
                      onPress: () => _fontStep(2),
                      semanticsLabel: '增大字号',
                      child: const Icon(TablerIcons.plus),
                    ),
                  ],
                ),
                ValueSlider(
                  value: s.fontSizePercent,
                  min: 1,
                  max: 200,
                  divisions: 199,
                  onChanged: (v) {
                    _checkpoint();
                    setState(() => s.fontSizePercent = v.roundToDouble());
                  },
                ),
                _hint('字号百分比以屏体高度为基准；文字放不下时自动缩小，多行文字支持换行。'),
                SliderRow(
                  label: '水平角度',
                  value: s.textAngle,
                  min: -180,
                  max: 180,
                  step: 0.5,
                  displayed: _formatOutput('textAngle', s.textAngle),
                  onChanged: (v) {
                    _checkpoint();
                    setState(() => s.textAngle = v);
                  },
                ),
              ],
              SliderRow(
                label: '内容缩放',
                value: s.contentZoom,
                min: 0.2,
                max: 3,
                step: 0.01,
                displayed: _formatOutput('contentZoom', s.contentZoom),
                onChanged: (v) {
                  _checkpoint();
                  setState(() => s.contentZoom = v);
                },
              ),
              SliderRow(
                label: '画面不透明度',
                value: s.opacity,
                min: 0,
                max: 1,
                step: 0.01,
                displayed: _formatOutput('opacity', s.opacity),
                onChanged: (v) {
                  _checkpoint();
                  setState(() => s.opacity = v);
                },
              ),
              SliderRow(
                label: '亮度',
                value: s.brightness,
                min: 0.1,
                max: 2,
                step: 0.01,
                displayed: _formatOutput('brightness', s.brightness),
                onChanged: (v) {
                  _checkpoint();
                  setState(() => s.brightness = v);
                },
              ),
              if (isText) ...[
                CheckRow(
                  label: '画面变形（跟随屏体）',
                  value: s.textFollowShape,
                  onChanged: (v) {
                    _checkpoint();
                    setState(() => s.textFollowShape = v ?? false);
                    _precomputeArea(s);
                  },
                ),
                _hint('开启：文字随曲面、四角及网格变形；关闭：文字保持平面，并自动缩小至屏体轮廓内。滚动文字按所选方向循环进出。'),
              ],
            ],
          ),
          PanelCard(
            title: '包边与阴影',
            children: [
              Row(
                children: [
                  Expanded(
                    child: NumberField(
                      label: '包边 / px',
                      controller: _c['border']!,
                      onChanged: (v) =>
                          _setNum('border', v, (n) => s.border = n),
                      integer: true,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ColorField(
                      label: '包边颜色',
                      value: s.borderColor,
                      onChanged: (color) {
                        _checkpoint();
                        setState(() => s.borderColor = color);
                      },
                    ),
                  ),
                ],
              ),
              CheckRow(
                label: '显示屏体投影',
                value: s.shadow,
                onChanged: (v) {
                  _checkpoint();
                  setState(() => s.shadow = v ?? false);
                },
              ),
            ],
          ),
          PanelCard(
            title: '标注设置  每屏独立',
            children: [
              CheckRow(
                label: '显示屏体尺寸标注',
                value: s.dimensions,
                onChanged: (v) {
                  _checkpoint();
                  setState(() => s.dimensions = v ?? false);
                },
              ),
              Row(
                children: [
                  Expanded(
                    child: NumberField(
                      label: '实际宽 / mm',
                      controller: _c['physicalW']!,
                      onChanged: (v) =>
                          _setNum('physicalW', v, (n) => s.physicalWidth = n),
                      integer: true,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NumberField(
                      label: '实际高 / mm',
                      controller: _c['physicalH']!,
                      onChanged: (v) =>
                          _setNum('physicalH', v, (n) => s.physicalHeight = n),
                      integer: true,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: ColorField(
                      label: '标注颜色',
                      value: s.annotationColor,
                      onChanged: (color) {
                        _checkpoint();
                        setState(() => s.annotationColor = color);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: NumberField(
                      label: '字号 / px',
                      controller: _c['annotationSize']!,
                      onChanged: (v) => _setNum(
                        'annotationSize',
                        v,
                        (n) => s.annotationSize = n,
                      ),
                      integer: true,
                    ),
                  ),
                ],
              ),
              _hint('物理尺寸仅用于标注，不改变画面中的屏体大小。'),
            ],
          ),
        ],
        PanelCard(
          title: '自定义标注',
          children: [
            FieldLabel(
              '标注文字',
              AppTextField(controller: _c['annotationText']!, maxLength: 80),
            ),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final mode in ['horizontal', 'vertical', 'free'])
                  FButton(
                    mainAxisSize: MainAxisSize.min,
                    variant: _annotationMode == mode ? .secondary : .ghost,
                    onPress: () => setState(() => _annotationMode = mode),

                    prefix: const Icon(TablerIcons.plus, size: 14),
                    child: Text(
                      {
                        'horizontal': '横向',
                        'vertical': '纵向',
                        'free': '自由',
                      }[mode]!,
                    ),
                  ),
              ],
            ),
            SideButton(
              '清空自定义标注',
              onPressed: () {
                _checkpoint();
                setState(() => _scene.annotations.clear());
              },
            ),
            _hint(
              _annotationMode == null
                  ? '选择方向后，在画布按住并拖到终点。'
                  : '标注模式：在画布拖动绘制，Esc 取消。',
            ),
          ],
        ),
        PanelCard(
          title: '导出设置',
          children: [
            Row(
              children: [
                Expanded(
                  child: SelectField<String>(
                    label: '分辨率',
                    value: _exportSize,
                    items: const {
                      'scene': '画布原始尺寸',
                      '1280': '长边 1280 px',
                      '1920': '长边 1920 px',
                      '2560': '长边 2560 px',
                    },
                    onChanged: (v) => setState(() => _exportSize = v ?? '1920'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SelectField<String>(
                    label: '视频时长',
                    value: _duration,
                    items: const {
                      '5': '5 秒',
                      '10': '10 秒',
                      '15': '15 秒',
                      '30': '30 秒',
                    },
                    onChanged: (v) => setState(() => _duration = v ?? '15'),
                  ),
                ),
              ],
            ),
            SelectField<String>(
              label: '视频格式',
              value: _videoFormat,
              items: const {'mp4': 'MP4（H.264）', 'webm': 'WebM（VP8）'},
              onChanged: (v) => setState(() => _videoFormat = v ?? 'mp4'),
            ),
            SideButton(
              '导出 PNG',
              icon: TablerIcons.download,
              onPressed: _recording || _pngBusy ? null : _exportPng,
              primary: true,
            ),
            SideButton(
              '导出视频',
              icon: TablerIcons.download,
              onPressed: _recording ? null : _exportVideo,
              primary: true,
            ),
            _hint('视频：MP4 / WebM · 30fps · 无声合成\n按实际时长逐帧合成，导出时请保持程序运行。'),
          ],
        ),
      ],
      width: width,
      trailing: true,
    );
  }

  Widget _choiceButton(bool active, String label, VoidCallback onPressed) =>
      Padding(
        padding: const EdgeInsets.only(right: 8, top: 6),
        child: FButton(
          mainAxisSize: MainAxisSize.min,
          variant: active ? .secondary : .ghost,
          onPress: onPressed,

          child: Text(label),
        ),
      );

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_recording || event is! KeyDownEvent) return KeyEventResult.ignored;
    final ctrl =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final key = event.logicalKey;
    if (ctrl && key == LogicalKeyboardKey.keyZ) {
      _restore(true);
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyY) {
      _restore(false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      _delete();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      setState(() {
        _drag = null;
        _annotationMode = null;
      });
      return KeyEventResult.handled;
    }
    if ([
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
    ].contains(key)) {
      final s = _current;
      if (s == null) return KeyEventResult.ignored;
      _checkpoint();
      final step = HardwareKeyboard.instance.isShiftPressed ? 10.0 : 1.0;
      setState(() {
        s.x += key == LogicalKeyboardKey.arrowLeft
            ? -step
            : key == LogicalKeyboardKey.arrowRight
            ? step
            : 0;
        s.y += key == LogicalKeyboardKey.arrowUp
            ? -step
            : key == LogicalKeyboardKey.arrowDown
            ? step
            : 0;
        _syncControls();
      });
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Focus(
        onKeyEvent: _onKey,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _leftPanel(WorkbenchSidebar.widthFor(constraints.maxWidth)),
            Expanded(
              child: WorkbenchContent(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _centerPanel(),
                    _rightPanel(
                      (constraints.maxWidth * .29).clamp(216.0, 300.0),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  final Scene scene;
  final Map<int, MediaResource> resources;
  final double time;
  const _ScenePainter({
    required this.scene,
    required this.resources,
    required this.time,
  });

  @override
  void paint(Canvas canvas, Size size) {
    renderScene(
      canvas,
      scene,
      resources,
      time,
      width: size.width,
      height: size.height,
    );
  }

  @override
  bool shouldRepaint(covariant _ScenePainter old) => true;
}

class _OverlayPainter extends CustomPainter {
  final Scene scene;
  final int? selected;
  final bool mesh;
  final SceneAnnotation? draft;
  final List<Handle> handles;
  final double time;
  const _OverlayPainter({
    required this.scene,
    required this.selected,
    required this.mesh,
    required this.draft,
    required this.handles,
    required this.time,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / scene.width, size.height / scene.height);
    final s = scene.screens.where((item) => item.id == selected);
    if (s.isNotEmpty) {
      final path = ui.Path();
      final outline = boundary(s.first);
      for (var i = 0; i < outline.length; i++) {
        if (i == 0) {
          path.moveTo(outline[i].dx, outline[i].dy);
        } else {
          path.lineTo(outline[i].dx, outline[i].dy);
        }
      }
      path.close();
      canvas.drawPath(
        path,
        ui.Paint()
          ..color = const ui.Color(0xFF5DB7FF)
          ..strokeWidth = 2
          ..style = ui.PaintingStyle.stroke,
      );
      if (mesh) {
        for (var r = 0; r <= s.first.rows; r++) {
          final grid = ui.Path();
          for (var c = 0; c <= s.first.cols; c++) {
            final p = surfacePoint(s.first, c / s.first.cols, r / s.first.rows);
            if (c == 0) {
              grid.moveTo(p.dx, p.dy);
            } else {
              grid.lineTo(p.dx, p.dy);
            }
          }
          canvas.drawPath(
            grid,
            ui.Paint()
              ..color = const ui.Color(0xAA6FC5FF)
              ..strokeWidth = 1
              ..style = ui.PaintingStyle.stroke,
          );
        }
        for (var c = 0; c <= s.first.cols; c++) {
          final grid = ui.Path();
          for (var r = 0; r <= s.first.rows; r++) {
            final p = surfacePoint(s.first, c / s.first.cols, r / s.first.rows);
            if (r == 0) {
              grid.moveTo(p.dx, p.dy);
            } else {
              grid.lineTo(p.dx, p.dy);
            }
          }
          canvas.drawPath(
            grid,
            ui.Paint()
              ..color = const ui.Color(0xAA6FC5FF)
              ..strokeWidth = 1
              ..style = ui.PaintingStyle.stroke,
          );
        }
      }
    }
    for (final h in handles) {
      canvas.drawCircle(
        h.point,
        7,
        ui.Paint()..color = const ui.Color(0xFF4DA6FF),
      );
      canvas.drawCircle(
        h.point,
        7,
        ui.Paint()
          ..color = const ui.Color(0xFFFFFFFF)
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    if (draft != null) {
      drawAnnotation(
        canvas,
        draft!.start,
        draft!.end,
        draft!.label,
        draft!.color,
        draft!.size,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter old) => true;
}
