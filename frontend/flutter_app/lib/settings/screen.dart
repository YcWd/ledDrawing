import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../services/cloud_projects.dart';
import '../widgets/controls.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.appearance,
    required this.onAppearanceChanged,
    required this.cloud,
    required this.version,
    required this.updateActivity,
    required this.onCheckUpdate,
  });

  final ValueListenable<ThemeMode> appearance;
  final ValueChanged<ThemeMode> onAppearanceChanged;
  final CloudProjects cloud;
  final String version;
  final ValueListenable<({bool busy, double? progress})> updateActivity;
  final VoidCallback onCheckUpdate;

  @override
  Widget build(BuildContext context) => AppDialog(
    title: const Text('设置'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        ValueListenableBuilder(
          valueListenable: appearance,
          builder: (context, mode, _) => PanelCard(
            title: '颜色模式',
            children: [
              InlineControls(
                children: [
                  for (final (value, label) in const [
                    (ThemeMode.system, '跟随系统'),
                    (ThemeMode.light, '浅色'),
                    (ThemeMode.dark, '深色'),
                  ])
                    FRadio(
                      label: Text(label),
                      value: mode == value,
                      onChange: (_) => onAppearanceChanged(value),
                    ),
                ],
              ),
            ],
          ),
        ),
        FButton(
          variant: .outline,
          onPress: () => showAppDialog<void>(
            context: context,
            builder: (_) => AccountDialog(cloud: cloud),
          ),
          child: const Text('用户中心'),
        ),
        FButton(
          variant: .outline,
          onPress: () => showAppDialog<void>(
            context: context,
            builder: (_) => AboutDialog(
              version: version,
              updateActivity: updateActivity,
              onCheckUpdate: onCheckUpdate,
            ),
          ),
          child: const Text('关于屏构'),
        ),
      ],
    ),
  );
}

class AccountDialog extends StatefulWidget {
  const AccountDialog({super.key, required this.cloud});

  final CloudProjects cloud;

  @override
  State<AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<AccountDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _accountLoaded = false;
  String? _accountError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_restoreAccount());
    });
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _restoreAccount() => _runAccount(() async {
    if (widget.cloud.userId == null) await widget.cloud.restore();
    _accountLoaded = true;
  });

  Future<void> _runAccount(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _accountError = null;
    });
    try {
      await action();
      if (mounted) _password.clear();
    } on Exception catch (error) {
      _accountError = switch (error) {
        CloudError(code: 'INVALID_CREDENTIALS') => '用户名或密码错误。',
        CloudError(code: 'USERNAME_TAKEN') => '用户名已被使用。',
        CloudError(code: 'INVALID_CREDENTIAL_FORMAT') =>
          '用户名需为 3–32 位字母、数字或下划线，密码至少 12 个字符。',
        CloudError(status: 429) => '尝试次数过多，请稍后再试。',
        _ => '账号操作失败，请重试。',
      };
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _authenticate({required bool register}) {
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _accountError = '请输入用户名和密码。');
      return;
    }
    unawaited(
      _runAccount(() async {
        await widget.cloud.authenticate(username, password, register: register);
        _accountLoaded = true;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final username = widget.cloud.username;
    return PopScope(
      canPop: !_busy,
      child: AppDialog(
        title: const Text('个人中心'),
        canClose: !_busy,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (username != null) ...[
              FTile(title: const Text('用户名'), details: Text(username)),
              FButton(
                variant: .outline,
                onPress: _busy ? null : () => _runAccount(widget.cloud.signOut),
                child: const Text('退出登录'),
              ),
            ] else ...[
              AppTextField(
                controller: _username,
                enabled: !_busy,
                label: '用户名',
              ),
              AppTextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                label: '密码',
                onSubmitted: (_) {
                  if (!_busy) _authenticate(register: false);
                },
              ),
              InlineControls(
                children: [
                  FButton(
                    variant: .outline,
                    onPress: _busy ? null : () => _authenticate(register: true),
                    child: const Text('注册'),
                  ),
                  FButton(
                    onPress: _busy
                        ? null
                        : () => _authenticate(register: false),
                    child: const Text('登录'),
                  ),
                  if (!_accountLoaded && _accountError != null)
                    FButton(
                      variant: .ghost,
                      onPress: _busy ? null : _restoreAccount,
                      child: const Text('重试读取账号'),
                    ),
                ],
              ),
            ],
            if (_busy) const FProgress(),
            if (_accountError case final message?)
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: TextStyle(color: context.theme.colors.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class AboutDialog extends StatelessWidget {
  const AboutDialog({
    super.key,
    required this.version,
    required this.updateActivity,
    required this.onCheckUpdate,
  });

  final String version;
  final ValueListenable<({bool busy, double? progress})> updateActivity;
  final VoidCallback onCheckUpdate;

  Future<void> _openWebsite(BuildContext context) async {
    const url = 'https://led.dazit.top/';
    try {
      final result = Platform.isWindows
          ? await Process.run('rundll32.exe', [
              'url.dll,FileProtocolHandler',
              url,
            ])
          : await Process.run(Platform.isMacOS ? 'open' : 'xdg-open', [url]);
      if (result.exitCode == 0) return;
    } on ProcessException {
      // The system may have no configured browser.
    }
    if (context.mounted) showAppToast(context, '无法打开官网', error: true);
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: const Text('关于屏构'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        FTile(title: const Text('当前版本'), details: Text('v${version}')),
        ValueListenableBuilder(
          valueListenable: updateActivity,
          builder: (context, activity, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              InlineControls(
                children: [
                  FButton(
                    variant: .outline,
                    onPress: activity.busy ? null : onCheckUpdate,
                    child: Text(
                      activity.busy
                          ? (activity.progress == null ? '正在检查更新' : '正在下载')
                          : '检查更新',
                    ),
                  ),
                  FButton(
                    variant: .ghost,
                    onPress: () => _openWebsite(context),
                    suffix: const Icon(TablerIcons.external_link, size: 16),
                    child: const Text('前往官网'),
                  ),
                ],
              ),
              if (activity.progress case final progress?)
                FDeterminateProgress(value: progress),
            ],
          ),
        ),
      ],
    ),
  );
}
