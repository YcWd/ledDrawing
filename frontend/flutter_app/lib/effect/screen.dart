import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../cloud/export_pass.dart';
import '../cloud/project_records.dart';
import '../services/cloud_projects.dart';
import '../services/desktop.dart';
import '../settings/shortcuts.dart';
import '../theme.dart';
import '../widgets/controls.dart';
import '../widgets/workbench.dart';
import 'local_media.dart';
import 'model.dart';
import 'project.dart';
import 'render.dart';
import 'resources.dart';
import 'text_layout.dart';
import 'video_export.dart';

class EffectScreen extends StatefulWidget {
  final bool active;
  final CloudProjects? cloud;
  final EditShortcuts? editShortcuts;
  const EffectScreen({
    super.key,
    this.active = true,
    this.cloud,
    this.editShortcuts,
  });

  @override
  State<EffectScreen> createState() => EffectScreenState();
}

class _DragState {
  final ui.Offset start;
  final ScreenConfig screen;
  final Handle? handle;
  final ui.Offset? scaleAnchor;
  bool scaling = false;
  SceneAnnotation? annotation;
  _DragState(this.start, this.screen, this.handle, {this.scaleAnchor});
}

class EffectScreenState extends State<EffectScreen>
    with TickerProviderStateMixin {
  final _workspaceFocus = FocusNode();
  static const _cornerUvs = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)];
  Scene _scene = Scene();
  final Map<int, MediaResource> _resources = {};
  final Map<int, ProjectMedia> _media = {};
  final Map<int, LocalMediaLink> _links = {};
  final _localMedia = const LocalMediaLinks();
  late final _cloud = widget.cloud ?? CloudProjects();
  late final _exportPass = ExportPass(_cloud);
  final _exportDraft = ExportDraft();
  String? _projectOwner, _projectId;
  bool _checkingPass = false;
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
    _workspaceFocus.dispose();
    _ticker?.dispose();
    _screenName.dispose();
    _releaseResources();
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
    if ((key == 'cols' || key == 'rows') && (parsed < 1 || parsed > 200))
      return;
    final s = _current;
    if (s == null) return;
    _beginEdit(key);
    apply(integer ? parsed.round().toDouble() : parsed.toDouble());
    if (key == 'cols' || key == 'rows') s.mesh.clear();
    setState(() {});
  }

  void _releaseResources() {
    for (final resource in _resources.values) {
      unawaited(resource.release());
    }
    _resources.clear();
  }

  Future<({MediaResource resource, LocalMediaLink link})> _decodeMedia(
    ProjectMedia asset,
    LocalMediaLink link,
  ) => _localMedia.withFile(link, (resolved) async {
    final resource = MediaResource(
      id: asset.id,
      name: asset.name,
      kind: asset.kind,
      path: resolved.path,
    );
    try {
      if (asset.kind == 'image') {
        await loadImageResource(resource);
      } else {
        await prepareVideo(resource);
      }
      return (resource: resource, link: resolved);
    } on Object {
      await resource.release();
      rethrow;
    }
  });

  Future<void> _pickAsset({
    required String kind,
    required int? currentId,
    required bool Function() stillCurrent,
    required ValueChanged<int> assign,
  }) async {
    if (_recording || _pngBusy || _loading > 0) return;
    final path = await openMediaDialog(video: kind == 'video');
    if (path == null || !mounted || _loading > 0 || !stillCurrent()) return;
    final missing = _resources[currentId] == null ? _media[currentId] : null;
    final asset =
        missing ??
        (
          id: _nextResource++,
          key: CloudProject.newId(),
          kind: kind,
          name: p.basename(path).replaceAll(RegExp(r'[\\/\x00-\x1f\x7f]'), '_'),
        );
    setState(() => _loading++);
    try {
      final result = await _decodeMedia(asset, await _localMedia.capture(path));
      if (!mounted || !stillCurrent()) {
        await result.resource.release();
        return;
      }
      setState(() {
        _resources[asset.id] = result.resource;
        _media[asset.id] = asset;
        _links[asset.id] = result.link;
        if (missing == null) {
          _checkpoint();
          assign(asset.id);
        }
        _syncControls();
      });
      final owner = _projectOwner;
      final project = _projectId;
      if (missing != null &&
          owner != null &&
          owner == _cloud.userId &&
          project != null) {
        try {
          await _localMedia.write(owner, project, asset.key, result.link);
        } on Exception {
          _notify('素材已加载，本机关联保存失败。', true);
        }
      }
    } on Exception {
      _notify('无法读取素材，请选择其他文件。', true);
    } finally {
      if (mounted) setState(() => _loading--);
    }
  }

  Future<void> _pickBackground() async {
    final scene = _scene;
    final current = scene.background;
    await _pickAsset(
      kind: 'image',
      currentId: current,
      stillCurrent: () =>
          identical(scene, _scene) && scene.background == current,
      assign: (id) => scene.background = id,
    );
  }

  Future<void> _pickMedia() async {
    final s = _current;
    if (s == null) return;
    final kind = s.content;
    if (kind != 'image' && kind != 'video') return;
    final current = s.resource;
    await _pickAsset(
      kind: kind,
      currentId: current,
      stillCurrent: () =>
          _scene.screens.contains(s) &&
          s.content == kind &&
          s.resource == current,
      assign: (id) => s.resource = id,
    );
  }

  ProjectCapture _captureProject() {
    final bytes = VideoProject(
      scene: _scene,
      media: _media,
      exportSize: _exportSize,
      duration: _duration,
      format: _videoFormat,
    ).encode();
    final links = {
      for (final id in sceneMediaIds(_scene))
        if (_links[id] case final link?) _media[id]!.key: link,
    };
    return (
      bytes: bytes,
      saveLocal: (owner, project) async {
        for (final entry in links.entries) {
          await _localMedia.write(owner, project, entry.key, entry.value);
        }
      },
    );
  }

  void _associateProject(String owner, CloudProject project) {
    _projectOwner = owner;
    _projectId = project.id;
    _exportDraft.reset();
  }

  Future<void> _openProject(
    String owner,
    CloudProject record,
    Uint8List bytes,
  ) async {
    final project = VideoProject.decode(bytes);
    _releaseResources();
    setState(() {
      _associateProject(owner, record);
      _renamingScreen = null;
      _scene = project.scene;
      _media
        ..clear()
        ..addAll(project.media);
      _links.clear();
      _exportSize = project.exportSize;
      _duration = project.duration;
      _videoFormat = project.format;
      _selected = _scene.screens.firstOrNull?.id ?? 0;
      _nextId =
          _scene.screens.fold(0, (max, screen) => math.max(max, screen.id)) + 1;
      _nextResource = project.media.keys.fold(0, math.max) + 1;
      _history.clear();
      _future.clear();
      _drag = null;
      _annotationMode = null;
      _editingKey = null;
      _time = 0;
      _loading++;
      _syncControls();
    });
    try {
      for (final asset in project.media.values) {
        if (!mounted || owner != _cloud.userId) return;
        try {
          final link = await _localMedia.read(owner, record.id, asset.key);
          if (link == null) continue;
          final result = await _decodeMedia(asset, link);
          if (!mounted || owner != _cloud.userId) {
            await result.resource.release();
            return;
          }
          setState(() {
            _links[asset.id] = result.link;
            _resources[asset.id] = result.resource;
          });
          if (result.link != link) {
            await _localMedia.write(owner, record.id, asset.key, result.link);
          }
        } on Exception {
          // Unavailable files are shown as missing in the editor.
        }
      }
    } finally {
      if (mounted) setState(() => _loading--);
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

  void _moveLayer(int screenId, int delta) {
    final index = _scene.screens.indexWhere((s) => s.id == screenId);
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
      for (var i = 0; i < _cornerUvs.length; i++) {
        final (u, v) = _cornerUvs[i];
        result.add(Handle(surfacePoint(s, u, v), index: i));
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
    _workspaceFocus.requestFocus();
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
    ui.Offset? anchor;
    if (handle != null) {
      final (double u, double v) = switch (handle.index) {
        final int index => _cornerUvs[index],
        null => _meshUv(s, handle.key!),
      };
      anchor = surfacePoint(s, u < .5 ? 1 : 0, v < .5 ? 1 : 0);
    }
    _drag = _DragState(point, s.copy(), handle, scaleAnchor: anchor);
    setState(() {});
  }

  (double, double) _meshUv(ScreenConfig screen, String key) {
    final parts = key.split(',');
    return (
      int.parse(parts[0]) / screen.cols,
      int.parse(parts[1]) / screen.rows,
    );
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
      final handle = drag.handle;
      if (handle != null) {
        final original = drag.screen;
        final anchor = drag.scaleAnchor!;
        if (HardwareKeyboard.instance.isShiftPressed) {
          if (!drag.scaling) {
            final geometry = original.copy();
            s.corners = geometry.corners;
            s.mesh = geometry.mesh;
          }
          drag.scaling = true;
          final axis = handle.point - anchor;
          final lengthSquared = axis.distanceSquared;
          if (lengthSquared < 1 ||
              original.width <= 0 ||
              original.height <= 0) {
            return;
          }
          final factor = math.max(
            .01,
            1 + (dx * axis.dx + dy * axis.dy) / lengthSquared,
          );
          s.x = anchor.dx + (original.x - anchor.dx) * factor;
          s.y = anchor.dy + (original.y - anchor.dy) * factor;
          s.width = original.width * factor;
          s.height = original.height * factor;
          return;
        }
        if (drag.scaling) {
          drag.scaling = false;
          s.x = original.x;
          s.y = original.y;
          s.width = original.width;
          s.height = original.height;
        }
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
    _syncControls();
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

  bool _assetsReady({String action = '导出'}) {
    if (_loading > 0) {
      _notify('素材正在读取，请稍后$action。');
      return false;
    }
    if (sceneMediaIds(_scene).any((id) => !_resources.containsKey(id))) {
      _notify('请先重新关联或移除缺失素材。', true);
      return false;
    }
    return true;
  }

  Future<void> _previewScene() async {
    if (!_assetsReady(action: '预览')) return;
    await showAppDialog<void>(
      context: context,
      builder: (_) => AppDialog(
        title: const Text('场景预览'),
        constraints: const BoxConstraints(maxWidth: 960),
        content: _ScenePlayback(
          scene: _scene,
          resources: _resources,
          duration: Duration(seconds: int.parse(_duration)),
        ),
      ),
    );
  }

  Future<bool> _authorizeExport(String action) async {
    if (_checkingPass || _recording || _pngBusy || !_assetsReady()) {
      return false;
    }
    setState(() => _checkingPass = true);
    try {
      return await _exportPass.authorize(
        context,
        type: PassRecordType.video,
        recordId: (owner) =>
            (_projectOwner == owner ? _projectId : null) ??
            _exportDraft.idFor(owner),
        isCurrent: () => widget.active && _loading == 0,
        action: action,
        scope: '导出图片和视频',
      );
    } finally {
      if (mounted) setState(() => _checkingPass = false);
    }
  }

  Future<void> _exportPng() async {
    if (!await _authorizeExport('导出 PNG') || !mounted || !_assetsReady()) {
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
    if (!await _authorizeExport('导出视频') || !mounted || !_assetsReady()) {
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
    double spacing = 0,
  }) => WorkbenchSidebar(
    title: title,
    width: width,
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

  Widget _sceneSection(
    String title,
    List<Widget> children, {
    Widget? trailing,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Row(
        children: [
          Expanded(child: SectionHeading(title)),
          ?trailing,
        ],
      ),
      ...children,
    ],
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

  Widget _leftPanel(double width, Widget records) {
    final background = _media[_scene.background];
    final backgroundMissing =
        background != null && !_resources.containsKey(background.id);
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
                  backgroundMissing
                      ? '重新关联背景'
                      : background == null
                      ? '上传背景图片'
                      : '更换背景图片',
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
          if (backgroundMissing) _hint('待关联 · ${background.name}'),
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
        _screenListSection(),
        separator,
        records,
      ],
      width: width,
      spacing: 16,
    );
  }

  Widget _previewToolbar(Widget saveButton) => WorkbenchBar(
    toolbar: WorkbenchToolbar.workspace,
    child: Row(
      spacing: 8,
      children: [
        Expanded(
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
                        _notify(_playing ? '已恢复预览' : '已暂停预览');
                      }),
                prefix: Icon(
                  _playing ? TablerIcons.player_pause : TablerIcons.player_play,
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
        saveButton,
      ],
    ),
  );

  Widget _centerPanel() {
    return Expanded(
      child: Container(
        color: WorkbenchColors.of(context).viewport,
        child: Column(
          children: [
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
                              ClipRect(
                                child: CustomPaint(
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

  final _screenName = TextEditingController();
  ScreenConfig? _renamingScreen;

  void _renameScreen(ScreenConfig screen) {
    if (_recording || _loading > 0) return;
    setState(() {
      _selected = screen.id;
      _renamingScreen = screen;
      _screenName.value = TextEditingValue(
        text: screen.name,
        selection: TextSelection(
          baseOffset: 0,
          extentOffset: screen.name.length,
        ),
      );
      _syncControls();
    });
  }

  void _finishRename({bool cancel = false}) {
    final screen = _renamingScreen;
    if (screen == null) return;
    final name = _screenName.text.trim();
    setState(() {
      if (!cancel &&
          name.isNotEmpty &&
          name != screen.name &&
          _scene.screens.contains(screen)) {
        _checkpoint();
        screen.name = name;
      }
      _renamingScreen = null;
    });
  }

  Widget _screenNameInput(ScreenConfig screen) => Focus(
    canRequestFocus: false,
    onFocusChange: (focused) {
      if (!focused && identical(screen, _renamingScreen)) {
        _finishRename();
      }
    },
    child: Builder(
      builder: (context) => Semantics(
        label: '屏体名称',
        child: TextField(
          controller: _screenName,
          autofocus: true,
          style: DefaultTextStyle.of(context).style,
          decoration: const InputDecoration.collapsed(hintText: ''),
          onSubmitted: (_) => _finishRename(),
        ),
      ),
    ),
  );

  Widget _screenList() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 4,
    children: [
      for (final (index, item) in _scene.screens.indexed)
        Row(
          key: ValueKey(item.id),
          spacing: 4,
          children: [
            Expanded(
              child: Focus(
                canRequestFocus: false,
                onKeyEvent: (_, event) {
                  if (event is! KeyDownEvent ||
                      event.logicalKey != LogicalKeyboardKey.f2)
                    return KeyEventResult.ignored;
                  _renameScreen(item);
                  return KeyEventResult.handled;
                },
                child: FButton.raw(
                  onDoubleTap: identical(item, _renamingScreen)
                      ? null
                      : () => _renameScreen(item),
                  variant: item.id == _selected ? .secondary : .ghost,
                  style: item.id == _selected
                      ? const .context()
                      : .delta(
                          decoration: .delta([
                            .exact({
                              .hovered,
                              .pressed,
                            }, .shapeDelta(color: context.theme.colors.muted)),
                          ]),
                        ),
                  selected: item.id == _selected,
                  onPress: () {
                    if (item.id == _selected) return;
                    setState(() {
                      _selected = item.id;
                      _syncControls();
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      spacing: 8,
                      children: [
                        Icon(TablerIcons.device_desktop, size: 16),
                        Expanded(
                          child: Stack(
                            alignment: AlignmentDirectional.centerStart,
                            clipBehavior: Clip.none,
                            children: [
                              Visibility(
                                visible: !identical(item, _renamingScreen),
                                maintainSize: true,
                                maintainAnimation: true,
                                maintainState: true,
                                child: Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (identical(item, _renamingScreen))
                                PositionedDirectional(
                                  start: 0,
                                  end: 0,
                                  child: _screenNameInput(item),
                                ),
                            ],
                          ),
                        ),
                        if (item.id == _selected)
                          const Icon(TablerIcons.check, size: 16)
                        else
                          const SizedBox(width: 16),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            AppIconButton(
              icon: TablerIcons.arrow_up,
              tooltip: '上移一层',
              size: .xs,
              onPress: index < _scene.screens.length - 1
                  ? () => _moveLayer(item.id, 1)
                  : null,
            ),
            AppIconButton(
              icon: TablerIcons.arrow_down,
              tooltip: '下移一层',
              size: .xs,
              onPress: index > 0 ? () => _moveLayer(item.id, -1) : null,
            ),
          ],
        ),
    ],
  );

  Widget _screenListSection() => _sceneSection(
    '屏体列表',
    [
      _screenList(),
      InlineControls(
        children: [
          SideButton(
            '添加屏体',
            icon: TablerIcons.plus,
            inline: true,
            onPressed: _scene.screens.length >= 8 ? null : _addScreen,
          ),
          SideButton(
            '复制',
            inline: true,
            onPressed: _current == null ? null : _duplicate,
          ),
          SideButton(
            '删除',
            inline: true,
            onPressed: _current == null ? null : _delete,
            destructive: true,
          ),
        ],
      ),
    ],
    trailing: Text(
      '${_scene.screens.length} / 8',
      style: TextStyle(color: context.theme.colors.mutedForeground),
    ),
  );

  Widget _rightPanel(double width) {
    final s = _current;
    final hasMedia =
        s != null && (s.content == 'image' || s.content == 'video');
    final isText = s != null && s.content == 'text';
    final screenSettings = [
      if (s != null) ...[
        _sceneSection('位置与形状', [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 8,
            children: [
              Expanded(
                child: CheckRow(
                  label: '自由变形',
                  value: _mesh,
                  onChanged: (v) => setState(() => _mesh = v ?? false),
                ),
              ),
              Expanded(
                child: CheckRow(
                  label: '显示屏体控制点',
                  value: _guides,
                  onChanged: (v) => setState(() => _guides = v ?? false),
                ),
              ),
            ],
          ),
          SideButton('重置当前屏体变形', onPressed: _resetShape),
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
                  icons: const {
                    'plane': TablerIcons.rectangle,
                    'circle': TablerIcons.circle,
                    'curve': TablerIcons.wave_sine,
                    'fold': TablerIcons.angle,
                    'cylinder': TablerIcons.cylinder,
                    'free': TablerIcons.polygon,
                  },
                  onChanged: (v) {
                    if (v == null) return;
                    _checkpoint();
                    setState(() {
                      s.shape = v;
                      _precomputeArea(s);
                    });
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
                  min: 1,
                  max: 200,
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
                  min: 1,
                  max: 200,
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
        ]),
        _sceneSection('屏内内容', [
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
                      final resource = _media[s.resource];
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
            _screenMediaControls(s),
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
              onChanged: (v) => _setNum('textSpeed', v, (n) => s.textSpeed = n),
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
          ],
        ]),
        _sceneSection('包边与阴影', [
          Row(
            children: [
              Expanded(
                child: NumberField(
                  label: '包边 / px',
                  controller: _c['border']!,
                  onChanged: (v) => _setNum('border', v, (n) => s.border = n),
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
        ]),
      ],
    ];
    final annotationSettings = [
      if (s != null)
        _sceneSection('屏体尺寸标注', [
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
                  onChanged: (v) =>
                      _setNum('annotationSize', v, (n) => s.annotationSize = n),
                  integer: true,
                ),
              ),
            ],
          ),
          _hint('物理尺寸仅用于标注，不改变画面中的屏体大小。'),
        ]),
      _sceneSection('自定义标注', [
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
                  {'horizontal': '横向', 'vertical': '纵向', 'free': '自由'}[mode]!,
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
      ]),
    ];
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.theme.colors.card,
          border: Border(left: BorderSide(color: context.theme.colors.border)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: FTabs(
            expands: true,
            contentPhysics: const NeverScrollableScrollPhysics(),
            children: [
              FTabEntry(
                label: const Text('屏体设置'),
                child: _settingsTab('screen-settings', screenSettings),
              ),
              FTabEntry(
                label: const Text('标注设置'),
                child: _settingsTab('annotation-settings', annotationSettings),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _screenMediaControls(ScreenConfig screen) {
    final asset = _media[screen.resource];
    final missing = asset != null && !_resources.containsKey(asset.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: SideButton(
                missing
                    ? '重新关联素材'
                    : asset == null
                    ? '上传屏内素材'
                    : '更换屏内素材',
                icon: TablerIcons.plus,
                onPressed: _pickMedia,
              ),
            ),
            if (asset != null)
              AppIconButton(
                icon: TablerIcons.x,
                tooltip: '移除屏内素材',
                onPress: () {
                  _checkpoint();
                  setState(() => screen.resource = null);
                },
              ),
          ],
        ),
        if (asset != null) _hint(missing ? '待关联 · ${asset.name}' : asset.name),
      ],
    );
  }

  Widget _settingsTab(String key, List<Widget> sections) =>
      SingleChildScrollView(
        key: PageStorageKey(key),
        primary: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, section) in sections.indexed) ...[
              if (index > 0)
                Divider(height: 1, color: context.theme.colors.border),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: section,
              ),
            ],
          ],
        ),
      );

  Widget _exportBar() => WorkbenchExportBar(
    title: '导出场景',
    actions: [
      Semantics(
        label: '分辨率',
        child: SizedBox(
          width: 132,
          child: SelectField<String>(
            value: _exportSize,
            items: const {
              'scene': '画布原始尺寸',
              '1280': '长边 1280 px',
              '1920': '长边 1920 px',
              '2560': '长边 2560 px',
            },
            onChanged: _recording || _pngBusy
                ? null
                : (v) => setState(() => _exportSize = v ?? '1920'),
          ),
        ),
      ),
      Semantics(
        label: '视频时长',
        child: SizedBox(
          width: 76,
          child: SelectField<String>(
            value: _duration,
            items: const {'5': '5 秒', '10': '10 秒', '15': '15 秒', '30': '30 秒'},
            onChanged: _recording
                ? null
                : (v) => setState(() => _duration = v ?? '15'),
          ),
        ),
      ),
      Semantics(
        label: '视频格式',
        child: SizedBox(
          width: 132,
          child: SelectField<String>(
            value: _videoFormat,
            items: const {'mp4': 'MP4（H.264）', 'webm': 'WebM（VP8）'},
            onChanged: _recording
                ? null
                : (v) => setState(() => _videoFormat = v ?? 'mp4'),
          ),
        ),
      ),
      FButton(
        mainAxisSize: MainAxisSize.min,
        variant: .outline,
        onPress: _recording || _pngBusy ? null : _previewScene,
        prefix: const Icon(TablerIcons.player_play, size: 16),
        child: const Text('预览'),
      ),
      WorkbenchBarButton(
        '导出 PNG',
        icon: TablerIcons.download,
        onPressed: _recording || _pngBusy || _checkingPass ? null : _exportPng,
      ),
      WorkbenchBarButton(
        '导出视频',
        icon: TablerIcons.download,
        onPressed: _recording || _pngBusy || _checkingPass
            ? null
            : _exportVideo,
      ),
    ],
  );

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
    if (!widget.active || _recording || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    if (_renamingScreen != null) {
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        _finishRename(cancel: true);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final bindings = widget.editShortcuts ?? defaultEditShortcuts;
    final key = event.logicalKey;
    if (bindings.undo.accepts(event, keyboard)) {
      _restore(true);
      return KeyEventResult.handled;
    }
    if (bindings.redo.accepts(event, keyboard)) {
      _restore(false);
      return KeyEventResult.handled;
    }
    if ((keyboard.isControlPressed || keyboard.isMetaPressed) &&
        !keyboard.isAltPressed) {
      if (key == LogicalKeyboardKey.keyZ &&
          !keyboard.isShiftPressed &&
          matchesDefaultShortcut(bindings.undo, defaultEditShortcuts.undo)) {
        _restore(true);
        return KeyEventResult.handled;
      }
      if (((key == LogicalKeyboardKey.keyY && !keyboard.isShiftPressed) ||
              (key == LogicalKeyboardKey.keyZ && keyboard.isShiftPressed)) &&
          matchesDefaultShortcut(bindings.redo, defaultEditShortcuts.redo)) {
        _restore(false);
        return KeyEventResult.handled;
      }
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
    return ProjectRecords(
      cloud: _cloud,
      kind: ProjectKind.video,
      active: widget.active,
      enabled: _loading == 0 && !_recording && !_pngBusy && !_checkingPass,
      firstRecordId: _exportDraft.idFor,
      capture: _captureProject,
      open: _openProject,
      onProjectChanged: _associateProject,
      builder: _buildWorkspace,
    );
  }

  Widget _buildWorkspace(Widget records, Widget saveButton) => LayoutBuilder(
    builder: (context, constraints) => Focus(
      focusNode: _workspaceFocus,
      onKeyEvent: _onKey,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _leftPanel(WorkbenchSidebar.widthFor(constraints.maxWidth), records),
          Expanded(
            child: WorkbenchContent(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _previewToolbar(saveButton),
                  Expanded(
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
                  _exportBar(),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ScenePlayback extends StatefulWidget {
  const _ScenePlayback({
    required this.scene,
    required this.resources,
    required this.duration,
  });

  final Scene scene;
  final Map<int, MediaResource> resources;
  final Duration duration;

  @override
  State<_ScenePlayback> createState() => _ScenePlaybackState();
}

class _ScenePlaybackState extends State<_ScenePlayback>
    with SingleTickerProviderStateMixin {
  late final _playback = AnimationController(
    vsync: this,
    duration: widget.duration,
  )..repeat();

  @override
  void dispose() {
    _playback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      child: AspectRatio(
        aspectRatio: widget.scene.width / widget.scene.height,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _playback,
            builder: (context, _) => CustomPaint(
              painter: _ScenePainter(
                scene: widget.scene,
                resources: widget.resources,
                time: _playback.value * widget.duration.inSeconds,
              ),
            ),
          ),
        ),
      ),
    ),
  );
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
