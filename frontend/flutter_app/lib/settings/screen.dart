import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../services/cloud_projects.dart';
import '../theme.dart';
import '../widgets/controls.dart';

enum _SettingsPage {
  appearance('外观', TablerIcons.palette),
  account('用户中心', TablerIcons.user_circle),
  about('关于', TablerIcons.info_circle);

  const _SettingsPage(this.label, this.icon);

  final String label;
  final IconData icon;
}

class SettingsScreen extends StatefulWidget {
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
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  _SettingsPage _page = _SettingsPage.appearance;
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _accountLoaded = false;
  String? _accountError;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _select(_SettingsPage page) {
    if (page == _page) return;
    setState(() => _page = page);
    if (page == _SettingsPage.account && !_accountLoaded && !_busy) {
      unawaited(_restoreAccount());
    }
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

  Future<void> _openWebsite() async {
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
    if (mounted) showAppToast(context, '无法打开官网', error: true);
  }

  Widget _appearancePage() => ValueListenableBuilder(
    valueListenable: widget.appearance,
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
                onChange: (_) => widget.onAppearanceChanged(value),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _accountPage() {
    final username = widget.cloud.username;
    return PanelCard(
      title: '账号',
      children: [
        if (username != null) ...[
          FTile(title: const Text('用户名'), details: Text(username)),
          FButton(
            variant: .outline,
            onPress: _busy ? null : () => _runAccount(widget.cloud.signOut),
            child: const Text('退出登录'),
          ),
        ] else ...[
          AppTextField(controller: _username, enabled: !_busy, label: '用户名'),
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
                onPress: _busy ? null : () => _authenticate(register: false),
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
    );
  }

  Widget _aboutPage() => PanelCard(
    title: 'LED 钢结构绘图工具',
    children: [
      FTile(title: const Text('当前版本'), details: Text('v${widget.version}')),
      ValueListenableBuilder(
        valueListenable: widget.updateActivity,
        builder: (context, activity, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            InlineControls(
              children: [
                FButton(
                  variant: .outline,
                  onPress: activity.busy ? null : widget.onCheckUpdate,
                  child: Text(
                    activity.busy
                        ? (activity.progress == null ? '正在检查更新' : '正在下载')
                        : '检查更新',
                  ),
                ),
                FButton(
                  variant: .ghost,
                  onPress: _openWebsite,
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
  );

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final colors = context.theme.colors;
    final compact = viewport.width < 540;
    return PopScope(
      canPop: !_busy,
      child: FDialog(
        animation: ModalRoute.of(context)?.animation,
        clipBehavior: Clip.antiAlias,
        semanticsLabel: '设置',
        constraints: const BoxConstraints(maxWidth: 800),
        builder: (context, _) => SizedBox(
          width: 760,
          height: (viewport.height - 64).clamp(200.0, 520.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: compact ? 112 : 168,
                child: ColoredBox(
                  color: WorkbenchColors.of(context).viewport,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      spacing: 6,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Padding(
                          padding: EdgeInsets.fromLTRB(8, 8, 8, 14),
                          child: SectionHeading('设置'),
                        ),
                        for (final page in _SettingsPage.values)
                          FButton.raw(
                            variant: page == _page ? .secondary : .ghost,
                            selected: page == _page,
                            onPress: () => _select(page),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 10,
                              ),
                              child: Row(
                                spacing: 8,
                                children: [
                                  Icon(page.icon, size: 18),
                                  Expanded(child: Text(page.label)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              VerticalDivider(width: 1, color: colors.border),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                      child: Row(
                        children: [
                          Expanded(child: SectionHeading(_page.label)),
                          AppIconButton(
                            icon: TablerIcons.x,
                            tooltip: '关闭设置',
                            onPress: _busy
                                ? null
                                : () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        key: ValueKey(_page),
                        padding: EdgeInsets.fromLTRB(
                          math.min(18, viewport.width * .04),
                          8,
                          18,
                          18,
                        ),
                        child: switch (_page) {
                          _SettingsPage.appearance => _appearancePage(),
                          _SettingsPage.account => _accountPage(),
                          _SettingsPage.about => _aboutPage(),
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
