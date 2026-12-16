import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../services/cloud_projects.dart';
import '../services/record_storage.dart';
import '../settings/screen.dart';
import '../widgets/controls.dart';
import '../widgets/record_list.dart';
import '../widgets/workbench.dart';

typedef ProjectCapture = ({
  Uint8List bytes,
  Future<void> Function(String owner, String project)? saveLocal,
});

class ProjectRecords extends StatefulWidget {
  const ProjectRecords({
    super.key,
    required this.cloud,
    required this.kind,
    required this.active,
    required this.capture,
    required this.open,
    required this.builder,
    this.onProjectChanged,
    this.firstRecordId,
    this.generate,
    this.enabled = true,
  });

  final CloudProjects cloud;
  final ProjectKind kind;
  final bool active;
  final ProjectCapture Function() capture;
  final FutureOr<void> Function(String owner, CloudProject, Uint8List) open;
  final void Function(String owner, CloudProject)? onProjectChanged;
  final String Function(String owner)? firstRecordId;
  final bool enabled;
  final bool Function()? generate;
  final Widget Function(Widget records, Widget saveButton) builder;

  @override
  State<ProjectRecords> createState() => _ProjectRecordsState();
}

class _ProjectRecordsState extends State<ProjectRecords> {
  List<CloudProject> _projects = [];
  CloudProject? _current;
  String? _cursor;
  String? _pendingId;
  Map<String, dynamic>? _pending;
  bool _syncing = false;
  bool _conflict = false;
  Timer? _retry;
  RecordStorage _storage(String owner) =>
      RecordStorage(owner, widget.kind.name);

  Map<String, dynamic> _metadata(CloudProject project) => {
    'id': project.id,
    'name': project.name,
    'formatVersion': project.formatVersion,
    'fileVersion': project.fileVersion,
    'kind': project.kind.name,
    'updatedAt': project.updatedAt,
  };

  Future<void> _cache(String owner) => _storage(owner).write('history', {
    'time': DateTime.now().millisecondsSinceEpoch,
    'rows': _projects.map(_metadata).toList(),
    'cursor': _cursor,
  });

  bool _listing = false;
  bool _busy = false;
  bool _transferring = false;
  bool _failed = false;
  int _listRequest = 0;

  CloudProjects get _cloud => widget.cloud;
  String get _title => switch (widget.kind) {
    ProjectKind.drawing => '绘图记录',
    ProjectKind.video => '视频记录',
  };

  @override
  void initState() {
    super.initState();
    _cloud.owner.addListener(_ownerChanged);
    if (widget.active) _scheduleRefresh();
  }

  @override
  void didUpdateWidget(covariant ProjectRecords oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cloud != widget.cloud) {
      oldWidget.cloud.owner.removeListener(_ownerChanged);
      _cloud.owner.addListener(_ownerChanged);
      _ownerChanged();
    } else if (widget.active && !oldWidget.active) {
      _scheduleRefresh();
    }
  }

  @override
  void dispose() {
    _cloud.owner.removeListener(_ownerChanged);
    _retry?.cancel();
    super.dispose();
  }

  void _ownerChanged() {
    _retry?.cancel();
    setState(() {
      ++_listRequest;
      _projects = [];
      _pending = null;
      _conflict = false;
      _current = null;
      _cursor = null;
      _pendingId = null;
      _failed = false;
      _listing = false;
    });
    if (widget.active && _cloud.userId != null) _scheduleRefresh();
  }

  void _scheduleRefresh() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && widget.active) unawaited(_refresh());
  });

  Future<void> _refresh() async {
    if (_cloud.userId == null) {
      try {
        await _cloud.restore();
      } on Exception {
        return;
      }
      // An accepted session schedules the authenticated load via _ownerChanged.
      return;
    }
    final owner = _cloud.userId!;
    final storage = _storage(owner);
    final cache = await storage.read('history');
    final pending = await storage.read('pending');
    if (!mounted || owner != _cloud.userId) return;
    setState(() {
      if (_projects.isEmpty && cache != null) {
        _projects = (cache['rows'] as List)
            .cast<Map<String, dynamic>>()
            .map(CloudProject.fromJson)
            .toList();
        _cursor = cache['cursor'] as String?;
      }
      _pending = pending;
    });
    if (pending != null) unawaited(_sync(owner));
    if (!RecordStorage.fresh(cache)) await _list();
  }

  Future<void> _list({bool append = false}) async {
    final owner = _cloud.userId;
    if (owner == null || _listing) return;
    final request = ++_listRequest;
    setState(() {
      _listing = true;
      _failed = false;
    });
    try {
      final page = await _cloud.list(
        kind: widget.kind,
        after: append ? _cursor : null,
      );
      if (!mounted || owner != _cloud.userId || request != _listRequest) return;
      final projects = {
        if (append)
          for (final item in _projects) item.id: item,
        for (final item in page.projects)
          if (item.kind == widget.kind) item.id: item,
      };
      setState(() {
        _projects = projects.values.toList();
        _cursor = page.nextCursor;
      });
      unawaited(_cache(owner));
    } on Exception {
      if (mounted && request == _listRequest)
        setState(() => _failed = _projects.isEmpty);
    } finally {
      if (mounted && request == _listRequest) setState(() => _listing = false);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    final message = switch (error) {
      CloudError(code: 'PROJECT_VERSION_CONFLICT') ||
      CloudError(code: 'PROJECT_KIND_CONFLICT') => '云端记录已更新，请重新打开或另存。',
      CloudError(code: 'PROJECT_NOT_FOUND') => '记录已不存在，请刷新后重试。',
      CloudError(code: 'PROJECT_TOO_LARGE') => '记录参数过多，无法保存。',
      CloudError(status: 401) => '会话已失效，请重新登录。',
      FormatException() => error.message,
      SocketException() || TimeoutException() => '网络连接失败，请重试。',
      _ => '云记录操作失败，请重试。',
    };
    showAppToast(context, message, error: true);
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy || !widget.enabled) return;
    setState(() => _busy = true);
    try {
      await operation();
    } on Exception catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() => showAppDialog<void>(
    context: context,
    builder: (_) => AccountDialog(cloud: _cloud),
  );

  Future<T> _transfer<T>(Future<T> Function() operation) async {
    setState(() => _transferring = true);
    try {
      return await operation();
    } finally {
      if (mounted) setState(() => _transferring = false);
    }
  }

  Future<void> _save() => _run(() async {
    if (widget.generate?.call() == false) return;
    if (_cloud.userId == null) await _signIn();
    if (!mounted || !widget.enabled) return;
    final owner = _cloud.userId;
    if (owner == null) return;
    final current = _current;
    final choice = await showAppDialog<({String name, bool copy})>(
      context: context,
      builder: (_) => _ProjectNameDialog(title: _title, current: current),
    );
    if (choice == null ||
        !mounted ||
        owner != _cloud.userId ||
        !widget.enabled) {
      return;
    }
    final capture = widget.capture();
    if (capture.bytes.length > CloudProjects.maxFileBytes) {
      throw const CloudError(413, 'PROJECT_TOO_LARGE');
    }
    final previous = choice.copy ? null : current;
    if (_pending != null || await _storage(owner).read('pending') != null)
      return;
    if (!mounted || owner != _cloud.userId) return;
    final draft = CloudProject(
      previous?.id ??
          (_pendingId ??=
              (current == null ? widget.firstRecordId?.call(owner) : null) ??
              CloudProject.newId()),
      choice.name,
      1,
      previous?.fileVersion ?? 0,
      kind: widget.kind,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await capture.saveLocal?.call(owner, draft.id);
    final entry = {
      'project': _metadata(draft),
      'bytes': base64Encode(capture.bytes),
    };
    await _storage(owner).write('pending', entry);
    if (!mounted || owner != _cloud.userId) return;
    setState(() => _pending = entry);
    unawaited(_sync(owner));
  });

  Future<void> _sync(String owner) async {
    final entry = _pending;
    if (entry == null || _syncing || _conflict || owner != _cloud.userId)
      return;
    setState(() => _syncing = true);
    _retry?.cancel();
    final draft = CloudProject.fromJson(
      entry['project'] as Map<String, dynamic>,
    );
    try {
      final project = await _cloud.save(
        draft,
        base64Decode(entry['bytes'] as String),
      );
      await _storage(owner).clearPending();
      if (!mounted || owner != _cloud.userId) return;
      ++_listRequest;
      setState(() {
        _listing = false;
        _pending = null;
        _current = project;
        _pendingId = null;
        _projects = [project, ..._projects.where((p) => p.id != project.id)];
      });
      widget.onProjectChanged?.call(owner, project);
      unawaited(_cache(owner));
    } on Exception catch (error) {
      if (!mounted || owner != _cloud.userId) return;
      if (error is CloudError && (error.status == 409 || error.status == 404)) {
        setState(() => _conflict = true);
      } else {
        _retry = Timer(const Duration(seconds: 30), () {
          if (mounted) unawaited(_sync(owner));
        });
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _discardPending() => _run(() async {
    final owner = _cloud.userId;
    if (owner == null) return;
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        title: const Text('取消待同步记录？'),
        content: const Text('这份本地记录将被删除。打开的编辑内容仍可另存。'),
        actions: [
          FButton(
            variant: .outline,
            onPress: () => Navigator.pop(context, false),
            child: const Text('保留'),
          ),
          FButton(
            variant: .destructive,
            onPress: () => Navigator.pop(context, true),
            child: const Text('删除本地记录'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || owner != _cloud.userId) return;
    final id = (_pending?['project'] as Map?)?['id'];
    await _storage(owner).clearPending();
    if (!mounted || owner != _cloud.userId) return;
    setState(() {
      _pending = null;
      _conflict = false;
      if (_current?.id == id) _current = null;
      _pendingId = null;
    });
    await _list();
  });

  Future<void> _open(CloudProject record) => _run(() async {
    final owner = _cloud.userId;
    if (owner == null) return;
    final pending = _pending;
    final local = pending?['project'] as Map<String, dynamic>?;
    final result = local?['id'] == record.id
        ? (project: record, bytes: base64Decode(pending!['bytes'] as String))
        : await _transfer(() => _cloud.open(record.id, kind: widget.kind));
    if (!mounted || owner != _cloud.userId || !widget.enabled) return;
    if (result.project.kind != widget.kind ||
        result.project.formatVersion != 1) {
      throw const FormatException('当前版本无法打开此记录。');
    }
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        title: Text('打开「${record.name}」'),
        content: const Text('当前编辑内容将被替换，未保存的改动会丢失。'),
        actions: [
          FButton(
            variant: .secondary,
            onPress: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FButton(
            onPress: () => Navigator.pop(context, true),
            child: const Text('打开'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || owner != _cloud.userId) return;
    if (!widget.enabled) return;
    await _transfer(
      () async => widget.open(owner, result.project, result.bytes),
    );
    if (!mounted || owner != _cloud.userId) return;
    setState(() {
      _current = result.project;
      _pendingId = null;
    });
    widget.onProjectChanged?.call(owner, result.project);
  });

  RecordListRow _record(CloudProject record) => RecordListRow(
    key: ValueKey(record.id),
    name: record.name,
    date: switch (record.updatedAt) {
      final time? => DateTime.fromMillisecondsSinceEpoch(time),
      null => null,
    },
    selected: _current?.id == record.id,
    onOpen: _busy || !widget.enabled ? null : () => _open(record),
  );

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    final draft = pending == null
        ? null
        : CloudProject.fromJson(pending['project'] as Map<String, dynamic>);
    final records = [?draft, ..._projects.where((p) => p.id != draft?.id)];
    return widget.builder(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          SectionHeading(_title),
          if (_cloud.userId == null)
            FButton(
              variant: .outline,
              onPress: _signIn,
              child: const Text('登录查看记录'),
            )
          else ...[
            if (records.isNotEmpty)
              RecordList(maxHeight: 192, rows: records.map(_record).toList()),
            if (draft != null)
              Text(
                _conflict
                    ? '云端已有新版，当前参数保存在本机'
                    : _syncing
                    ? '正在同步'
                    : '待同步',
                style: context.theme.typography.body.sm,
              ),
            if (draft != null && !_syncing)
              FButton(
                variant: .ghost,
                onPress: _conflict
                    ? _discardPending
                    : () => _sync(_cloud.userId!),
                child: Text(_conflict ? '取消同步' : '立即同步'),
              ),
            if ((_listing && records.isEmpty) || _transferring)
              const LinearProgressIndicator(semanticsLabel: '正在处理云记录')
            else if (_failed)
              FButton(
                variant: .outline,
                onPress: _list,
                child: const Text('重试加载记录'),
              )
            else if (records.isEmpty)
              Text('暂无$_title', style: context.theme.typography.body.sm),
            if (_cursor != null && !_listing && !_busy && !_failed)
              FButton(
                variant: .ghost,
                onPress: () => _list(append: true),
                child: const Text('加载更多'),
              ),
          ],
        ],
      ),
      Tooltip(
        message: '保存$_title',
        child: WorkbenchPrimaryAction(
          widget.generate == null ? '保存' : '生成并保存',
          icon: widget.generate == null
              ? TablerIcons.device_floppy
              : TablerIcons.bolt,
          onPressed: _busy || !widget.enabled || draft != null ? null : _save,
        ),
      ),
    );
  }
}

class _ProjectNameDialog extends StatefulWidget {
  const _ProjectNameDialog({required this.title, this.current});

  final String title;
  final CloudProject? current;

  @override
  State<_ProjectNameDialog> createState() => _ProjectNameDialogState();
}

class _ProjectNameDialogState extends State<_ProjectNameDialog> {
  late final _name = TextEditingController(text: widget.current?.name ?? '');
  bool _valid = false;

  @override
  void initState() {
    super.initState();
    _valid = _name.text.trim().isNotEmpty;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit({required bool copy}) {
    if (_valid) Navigator.pop(context, (name: _name.text.trim(), copy: copy));
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: Text('保存${widget.title}'),
    useAccentForActions: true,
    content: FTextField(
      label: const Text('名称'),
      control: .managed(
        controller: _name,
        onChange: (value) =>
            setState(() => _valid = value.text.trim().isNotEmpty),
      ),
      autofocus: true,
      maxLength: 120,
      onSubmit: (_) => _submit(copy: false),
    ),
    actions: [
      FButton(
        variant: .secondary,
        onPress: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      if (widget.current != null)
        FButton(
          onPress: _valid ? () => _submit(copy: true) : null,
          child: const Text('另存为新记录'),
        ),
      FButton(
        onPress: _valid ? () => _submit(copy: false) : null,
        child: const Text('保存'),
      ),
    ],
  );
}
