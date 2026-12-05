import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';

import '../widgets/controls.dart';

import '../services/cloud_projects.dart';

class ProjectDialog extends StatefulWidget {
  const ProjectDialog({
    super.key,
    required this.cloud,
    required this.capture,
    required this.openDrawing,
    required this.onSaved,
    required this.current,
    required this.newProjectId,
  });

  final CloudProjects cloud;
  final Uint8List Function() capture;
  final void Function(CloudProject, Uint8List) openDrawing;
  final ValueChanged<CloudProject> onSaved;
  final CloudProject? Function() current;
  final String Function({bool replace}) newProjectId;

  @override
  State<ProjectDialog> createState() => _ProjectDialogState();
}

class _ProjectDialogState extends State<ProjectDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  List<CloudProject> _projects = [];
  String? _cursor;
  String? _message;
  bool _busy = true;
  bool _ready = false;
  bool _error = false;
  bool _conflict = false;

  CloudProjects get _cloud => widget.cloud;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_run(_load));
    });
  }

  Future<void> _load() async {
    await _cloud.restore();
    if (!mounted) return;
    _name.text = widget.current()?.name ?? '';
    setState(() => _ready = true);
    if (_cloud.userId != null) await _list();
  }

  Future<void> _list({bool append = false}) async {
    final page = await _cloud.list(after: append ? _cursor : null);
    if (!mounted) return;
    setState(() {
      _projects = append ? [..._projects, ...page.projects] : page.projects;
      _cursor = page.nextCursor;
    });
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() operation) async {
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      await operation();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = true;
        _conflict =
            error is CloudError && error.code == 'PROJECT_VERSION_CONFLICT';
        _message = switch (error) {
          CloudError(code: 'INVALID_CREDENTIAL_FORMAT') =>
            '用户名需为 3–32 位字母、数字或下划线，密码至少 12 个字符。',
          CloudError(code: 'INVALID_CREDENTIALS') => '用户名或密码错误。',
          CloudError(code: 'USERNAME_TAKEN') => '用户名已被使用。',
          CloudError(code: 'PROJECT_VERSION_CONFLICT') =>
            '云端已有新版本。请打开最新版本，或另存当前图纸。',
          CloudError(code: 'PROJECT_TOO_LARGE') => '项目文件超过 8 MiB。',
          CloudError(status: 401) => '会话已失效，请重新登录。',
          CloudError(status: 429) => '尝试次数过多，请稍后再试。',
          FormatException() => error.message.toString(),
          SocketException() || TimeoutException() => '网络连接失败，请重试。',
          _ => '操作失败，请重试。',
        };
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _authenticate(bool register) => unawaited(
    _run(() async {
      await _cloud.authenticate(
        _username.text,
        _password.text,
        register: register,
      );
      if (!mounted) return;
      _password.clear();
      _name.text = widget.current()?.name ?? '';
      _projects = [];
      _cursor = null;
      await _list();
    }),
  );

  void _save({bool copy = false}) => unawaited(
    _run(() async {
      final name = _name.text.trim();
      if (name.isEmpty || name.runes.length > 120) {
        throw const FormatException('请输入 1–120 字符的项目名称。');
      }
      final current = copy ? null : widget.current();
      final project = await _cloud.save(
        CloudProject(
          current?.id ?? widget.newProjectId(replace: copy && _conflict),
          name,
          1,
          current?.fileVersion ?? 0,
        ),
        widget.capture(),
      );
      if (!mounted) return;
      widget.onSaved(project);
      setState(() {
        _projects = [
          project,
          ..._projects.where((item) => item.id != project.id),
        ];
        _conflict = false;
        _message = '已保存到云端';
      });
    }),
  );

  Future<void> _open(CloudProject project) async {
    final open = await showAppDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        title: Text('打开「${project.name}」'),
        content: const Text('当前绘图参数将被替换，未保存的改动会丢失。'),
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
    if (open != true || !mounted) return;
    await _run(() async {
      final opened = await _cloud.open(project.id);
      if (!mounted) return;
      if (opened.project.formatVersion != 1) {
        throw const FormatException('当前版本无法打开此项目格式。');
      }
      widget.openDrawing(opened.project, opened.bytes);
      Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = _cloud.userId != null;
    return PopScope(
      canPop: !_busy,
      child: AppDialog(
        canClose: !_busy,
        title: Text(signedIn ? '云项目 · ${_cloud.username}' : '云项目'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_ready && !_busy)
                  FButton(
                    variant: .outline,
                    onPress: () => _run(_load),
                    child: const Text('重试'),
                  ),
                if (_ready && !signedIn) ...[
                  AppTextField(
                    controller: _username,
                    enabled: !_busy,
                    autofocus: true,
                    label: '用户名',
                  ),
                  const SizedBox(height: 8),
                  AppTextField(
                    controller: _password,
                    enabled: !_busy,
                    obscureText: true,
                    onSubmitted: (_) => _authenticate(false),
                    label: '密码',
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      FButton(
                        variant: .ghost,
                        onPress: _busy ? null : () => _authenticate(true),
                        child: const Text('注册'),
                      ),
                      FButton(
                        onPress: _busy ? null : () => _authenticate(false),
                        child: const Text('登录'),
                      ),
                    ],
                  ),
                ],
                if (_ready && signedIn) ...[
                  AppTextField(
                    controller: _name,
                    enabled: !_busy,
                    label: '项目名称',
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      if (widget.current() != null || _conflict)
                        FButton(
                          variant: .outline,
                          onPress: _busy ? null : () => _save(copy: true),
                          child: const Text('另存'),
                        ),
                      FButton(
                        onPress: _busy ? null : _save,
                        child: const Text('保存当前绘图'),
                      ),
                    ],
                  ),
                  const FDivider(),
                  if (_projects.isEmpty && !_busy) const Text('暂无云项目'),
                  for (final project in _projects)
                    FTile(
                      title: Text(
                        project.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      suffix: const Icon(TablerIcons.folder_open),
                      enabled: !_busy,
                      onPress: _busy ? null : () => _open(project),
                    ),
                  if (_cursor != null)
                    FButton(
                      variant: .ghost,
                      onPress: _busy
                          ? null
                          : () => _run(() => _list(append: true)),
                      child: const Text('加载更多'),
                    ),
                ],
                if (_busy) const FProgress(),
                if (_message case final message?)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        message,
                        style: TextStyle(
                          color: _error
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          if (signedIn) ...[
            FButton(
              variant: .ghost,
              onPress: _busy ? null : () => _run(_list),
              child: const Text('刷新列表'),
            ),
            FButton(
              variant: .ghost,
              onPress: _busy ? null : () => _run(_cloud.signOut),
              child: const Text('退出账号'),
            ),
          ],
          FButton(
            onPress: _busy ? null : () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}
