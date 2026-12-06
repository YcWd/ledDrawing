import 'dart:io';

import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../widgets/controls.dart';

typedef EditShortcuts = ({SingleActivator undo, SingleActivator redo});

final defaultEditShortcuts = (
  undo: SingleActivator(
    LogicalKeyboardKey.keyZ,
    meta: Platform.isMacOS,
    control: !Platform.isMacOS,
    includeRepeats: false,
  ),
  redo: SingleActivator(
    Platform.isMacOS ? LogicalKeyboardKey.keyZ : LogicalKeyboardKey.keyY,
    meta: Platform.isMacOS,
    control: !Platform.isMacOS,
    shift: Platform.isMacOS,
    includeRepeats: false,
  ),
);

String _encode(SingleActivator key) => [
  key.trigger.keyId,
  key.control ? 1 : 0,
  key.meta ? 1 : 0,
  key.alt ? 1 : 0,
  key.shift ? 1 : 0,
].join(',');

bool matchesDefaultShortcut(
  SingleActivator binding,
  SingleActivator fallback,
) => _encode(binding) == _encode(fallback);

SingleActivator? _decode(String line) {
  final parts = line.split(',').map(int.tryParse).toList();
  if (parts.length != 5 || parts.skip(1).any((n) => n != 0 && n != 1)) {
    return null;
  }
  final id = parts.first;
  final key = id == null ? null : LogicalKeyboardKey.findKeyByKeyId(id);
  if (key == null ||
      key.synonyms.isNotEmpty ||
      !parts.skip(1).take(3).contains(1)) {
    return null;
  }
  return SingleActivator(
    key,
    control: parts[1] == 1,
    meta: parts[2] == 1,
    alt: parts[3] == 1,
    shift: parts[4] == 1,
    includeRepeats: false,
  );
}

class EditShortcutPreferences {
  const EditShortcutPreferences();

  Future<File> _file() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}${Platform.pathSeparator}edit-shortcuts');
  }

  Future<EditShortcuts> read() async {
    final file = await _file();
    if (!await file.exists()) return defaultEditShortcuts;
    final lines = await file.readAsLines();
    if (lines.length != 2) return defaultEditShortcuts;
    final undo = _decode(lines[0]);
    final redo = _decode(lines[1]);
    if (undo == null || redo == null || _encode(undo) == _encode(redo)) {
      return defaultEditShortcuts;
    }
    return (undo: undo, redo: redo);
  }

  Future<void> write(EditShortcuts value) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('shortcuts-');
    try {
      final pending = File('${staging.path}${Platform.pathSeparator}bindings');
      await pending.writeAsString(
        '${_encode(value.undo)}\n${_encode(value.redo)}',
        flush: true,
      );
      await pending.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}

class EditShortcutsDialog extends StatefulWidget {
  const EditShortcutsDialog({
    super.key,
    required this.value,
    required this.save,
  });

  final EditShortcuts value;
  final Future<void> Function(EditShortcuts) save;

  @override
  State<EditShortcutsDialog> createState() => _EditShortcutsDialogState();
}

class _EditShortcutsDialogState extends State<EditShortcutsDialog> {
  late var _value = widget.value;
  bool? _recordUndo;
  bool _saving = false;
  String? _error;
  final _captureFocus = FocusNode();

  @override
  void dispose() {
    _captureFocus.dispose();
    super.dispose();
  }

  KeyEventResult _capture(FocusNode node, KeyEvent event) {
    final undo = _recordUndo;
    if (undo == null) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      setState(() => _recordUndo = null);
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    if (key.synonyms.isNotEmpty) return KeyEventResult.handled;
    final control = keyboard.isControlPressed;
    final meta = keyboard.isMetaPressed;
    final alt = keyboard.isAltPressed;
    final shift = keyboard.isShiftPressed;
    if (!control && !meta && !alt) {
      setState(() => _error = '请同时按住 Ctrl、Command 或 Alt。');
      return KeyEventResult.handled;
    }
    final binding = SingleActivator(
      key,
      control: control,
      meta: meta,
      alt: alt,
      shift: shift,
      includeRepeats: false,
    );
    final other = undo ? _value.redo : _value.undo;
    if (_encode(binding) == _encode(other) ||
        (key == LogicalKeyboardKey.comma &&
            !alt &&
            !shift &&
            control == !Platform.isMacOS &&
            meta == Platform.isMacOS)) {
      setState(() => _error = '这个快捷键已被占用。');
      return KeyEventResult.handled;
    }
    setState(() {
      _value = undo
          ? (undo: binding, redo: other)
          : (undo: other, redo: binding);
      _recordUndo = null;
      _error = null;
    });
    return KeyEventResult.handled;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(_value);
      if (mounted) Navigator.pop(context);
    } on Exception {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '快捷键保存失败，请重试。';
      });
    }
  }

  FTile _row(bool undo, String label, SingleActivator binding) => FTile(
    title: Text(label),
    details: Text(
      _recordUndo == undo
          ? '请按下快捷键'
          : [
              if (binding.control) 'Ctrl',
              if (binding.meta) '⌘',
              if (binding.alt) Platform.isMacOS ? 'Option' : 'Alt',
              if (binding.shift) 'Shift',
              binding.trigger.keyLabel,
            ].join(' + '),
    ),
    onPress: _saving
        ? null
        : () {
            setState(() {
              _recordUndo = undo;
              _error = null;
            });
            _captureFocus.requestFocus();
          },
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Focus(
      focusNode: _captureFocus,
      onKeyEvent: _capture,
      child: AppDialog(
        title: const Text('快捷键设置'),
        canClose: !_saving,
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 400),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            FTileGroup(
              children: [
                _row(true, '撤回', _value.undo),
                _row(false, '重做', _value.redo),
              ],
            ),
            if (_error case final message?)
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: TextStyle(color: context.theme.colors.error),
                ),
              ),
          ],
        ),
        actions: [
          FButton(
            variant: .outline,
            onPress: _saving
                ? null
                : () => setState(() {
                    _value = defaultEditShortcuts;
                    _recordUndo = null;
                    _error = null;
                  }),
            child: const Text('恢复默认'),
          ),
          FButton(
            onPress: _saving || _recordUndo != null ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
}
