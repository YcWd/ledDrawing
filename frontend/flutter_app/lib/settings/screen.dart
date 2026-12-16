import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../services/browser_login.dart';
import '../services/cloud_projects.dart';
import '../services/window_controls.dart';
import '../widgets/controls.dart';
import 'avatar.dart';

Future<bool> confirmAccountSignOut(BuildContext context) async {
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (context) => AppDialog(
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 360),
      title: const Text('退出登录？'),
      content: const Text('退出后，需要重新登录才能访问账号中的云端记录。'),
      actions: [
        FButton(
          variant: .outline,
          onPress: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FButton(
          variant: .destructive,
          onPress: () => Navigator.pop(context, true),
          child: const Text('退出登录'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

class AccountDialog extends StatefulWidget {
  const AccountDialog({super.key, required this.cloud, this.initialRestore});

  final CloudProjects cloud;
  final Future<void>? initialRestore;

  @override
  State<AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<AccountDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  String? _recoveryStatus;
  bool _busy = false;
  bool _accountLoaded = false;
  String? _accountError;
  BrowserLoginSession? _browserLogin;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_restoreAccount());
    });
  }

  @override
  void dispose() {
    final pending = _browserLogin;
    if (pending != null) unawaited(pending.stop());
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _restoreAccount() => _runAccount(() async {
    if (widget.initialRestore case final restore? when !_accountLoaded) {
      await restore;
    } else if (widget.cloud.userId == null) {
      await widget.cloud.restore();
    }
    _accountLoaded = true;
  });

  Future<void> _runAccount(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _recoveryStatus = null;
      _accountError = null;
    });
    try {
      await action();
      if (mounted) _password.clear();
    } on Exception catch (error) {
      if (!mounted) return;
      _accountError = switch (error) {
        BrowserLoginException(:final message) => message,
        CloudError(code: 'INVALID_CREDENTIALS') => '用户名或密码错误。',
        CloudError(code: 'USERNAME_TAKEN') => '用户名已被使用。',
        CloudError(code: 'INVALID_USERNAME_FORMAT') =>
          '用户名须为 3–32 个字符，可使用中文、其他文字、数字或下划线。',
        CloudError(code: 'INVALID_PASSWORD_FORMAT') =>
          '密码至少 8 个字符，且不超过 256 字节。',
        CloudError(code: 'INVALID_CREDENTIAL_FORMAT') =>
          '用户名需为 3–32 位字母、数字或下划线，密码至少 8 个字符。',
        CloudError(code: 'INVALID_AVATAR') => '无法读取这张图片，请换一张重试。',
        CloudError(code: 'AVATAR_TOO_LARGE') => '请选择小于 10 MB 的图片。',
        CloudError(status: 401) => '登录已过期，请重新登录。',
        CloudError(status: 429) => '尝试次数过多，请稍后再试。',
        _ => '账号操作失败，请重试。',
      };
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    final owner = widget.cloud.userId;
    if (owner == null || !await confirmAccountSignOut(context)) return;
    if (!mounted || owner != widget.cloud.userId) return;
    await _runAccount(widget.cloud.signOut);
  }

  /// 浏览器登录：起本机回调服务并打开登录页，网页登录完成后自动回到本窗口。
  Future<void> _signInWithBrowser() => _runAccount(() async {
    final session = await BrowserLoginSession.start();
    _browserLogin = session;
    try {
      await widget.cloud.acceptBrowserSession(await session.result);
      _accountLoaded = true;
      // 把窗口带回前台，用户无需手动从浏览器切回。
      WindowControls.instance.bringToFront();
    } finally {
      if (identical(_browserLogin, session)) _browserLogin = null;
    }
  });

  void _authenticate({required bool register}) {
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _accountError = '请输入用户名和密码。');
      return;
    }
    if (register && (username.runes.length < 3 || username.runes.length > 32)) {
      setState(() => _accountError = '用户名须为 3–32 个字符。');
      return;
    }
    unawaited(
      _runAccount(() async {
        await widget.cloud.authenticate(username, password, register: register);
        _accountLoaded = true;
      }),
    );
  }

  Future<void> _chooseAvatar() async {
    const categories = ['Lorelei', 'Shapes', 'Personas'];
    final choice = await showAppDialog<({String? asset})>(
      context: context,
      builder: (context) => AppDialog(
        title: const Text('选择头像'),
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 496),
        content: Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in categories)
                for (var index = 1; index <= 12; index++)
                  _avatarOption(context, category, index),
            ],
          ),
        ),
        actions: [
          FButton(
            variant: .outline,
            onPress: () => Navigator.pop(context, (asset: null)),
            child: const Text('上传头像'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    final asset = choice.asset;
    if (asset == null) {
      await _uploadAvatar();
      return;
    }
    await _runAccount(() async {
      final png = await rootBundle.load(asset);
      await widget.cloud.updateAvatar(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
      if (mounted) showAppToast(context, '头像已更新');
    });
  }

  Widget _avatarOption(BuildContext context, String category, int index) {
    final asset = 'assets/avatars/${category.toLowerCase()}-$index.png';
    return IconButton(
      tooltip: '选择 $category 头像 $index',
      onPressed: () => Navigator.pop(context, (asset: asset)),
      icon: ClipOval(
        child: Image.asset(
          asset,
          width: 52,
          height: 52,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
        ),
      ),
    );
  }

  Future<void> _uploadAvatar() => _runAccount(() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: '图片',
          extensions: ['png', 'jpg', 'jpeg', 'webp'],
          uniformTypeIdentifiers: [
            'public.png',
            'public.jpeg',
            'org.webmproject.webp',
          ],
        ),
      ],
    );
    if (file == null) return;
    if (await file.length() >= 10 * 1024 * 1024) {
      throw const CloudError(413, 'AVATAR_TOO_LARGE');
    }
    final source = await file.readAsBytes();
    final buffer = await ui.ImmutableBuffer.fromUint8List(source);
    late final ui.Codec codec;
    try {
      codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          final scale = math.min(1.0, 192 / math.max(width, height));
          return ui.TargetImageSize(
            width: math.max(1, (width * scale).round()),
            height: math.max(1, (height * scale).round()),
          );
        },
      );
    } on Exception {
      throw const CloudError(400, 'INVALID_AVATAR');
    }
    try {
      final frame = await codec.getNextFrame();
      try {
        final png = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (png == null) throw const CloudError(400, 'INVALID_AVATAR');
        await widget.cloud.updateAvatar(
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        );
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
    if (mounted) showAppToast(context, '头像已更新');
  });

  Future<void> _editProfile(_AccountEdit field) async {
    final saved = await showAppDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AccountEditor(field: field, cloud: widget.cloud),
    );
    if (!mounted) return;
    setState(() {});
    if (saved == true) showAppToast(context, '${field.label}已更新');
  }

  String _maskedPhone(String? phone) {
    if (phone == null || phone.isEmpty) return '未设置';
    final hasChinaCode = phone.startsWith('+86') && phone.length == 14;
    final prefix = hasChinaCode
        ? '+86 '
        : phone.startsWith('+')
        ? '+'
        : '';
    final digits = hasChinaCode
        ? phone.substring(3)
        : phone.replaceFirst('+', '');
    final leading = digits.length >= 10 ? digits.substring(0, 3) : '';
    final trailing = digits.length >= 7
        ? digits.substring(digits.length - 4)
        : '';
    return '$prefix$leading****$trailing';
  }

  Widget _profile(String username) {
    final cloud = widget.cloud;
    final name = cloud.nickname ?? username;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Center(
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6, bottom: 6),
                child: AccountAvatar(
                  username: name,
                  bytes: cloud.avatar,
                  size: 84,
                ),
              ),
              PositionedDirectional(
                end: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.theme.colors.card,
                    shape: BoxShape.circle,
                    border: Border.all(color: context.theme.colors.border),
                  ),
                  child: AppIconButton(
                    icon: TablerIcons.pencil,
                    tooltip: '更换头像',
                    size: .sm,
                    onPress: _busy ? null : _chooseAvatar,
                  ),
                ),
              ),
            ],
          ),
        ),
        FTileGroup(
          children: [
            _profileRow(_AccountEdit.nickname, name),
            _profileRow(_AccountEdit.phone, _maskedPhone(cloud.phone)),
            FTile(
              title: const Text('找回手机号'),
              details: Text(_maskedPhone(cloud.recoveryPhone)),
              suffix: const Icon(TablerIcons.chevron_right, size: 16),
              onPress: _busy
                  ? null
                  : () => _openAccountSms(AccountSmsPurpose.bind),
            ),
            _profileRow(_AccountEdit.password),
          ],
        ),
      ],
    );
  }

  Future<void> _openAccountSms(AccountSmsPurpose purpose) async {
    final result = await showAppDialog<bool>(
      context: context,
      builder: (_) => _SmsRecoveryDialog(
        cloud: widget.cloud,
        purpose: purpose,
        username: _username.text.trim(),
      ),
    );
    if (!mounted || result != true) return;
    if (purpose != AccountSmsPurpose.bind) _password.clear();
    setState(() {
      _accountError = null;
      _accountLoaded = true;
      _recoveryStatus = switch (purpose) {
        AccountSmsPurpose.bind => '已绑定找回手机号。',
        AccountSmsPurpose.reset => '密码已重置，请用新密码登录。',
        AccountSmsPurpose.login => null,
      };
    });
  }

  FTile _profileRow(_AccountEdit field, [String? detail]) => FTile(
    title: Text(field.label),
    details: detail == null
        ? null
        : Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
    suffix: const Icon(TablerIcons.chevron_right, size: 16),
    onPress: _busy ? null : () => _editProfile(field),
  );

  @override
  Widget build(BuildContext context) {
    final username = widget.cloud.username;
    return PopScope(
      canPop: !_busy,
      child: AppDialog(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 392),
        title: Text(username == null ? '登录屏构' : '个人中心'),
        canClose: !_busy,
        useAccentForActions: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (username != null)
              _profile(username)
            else ...[
              AppTextField(
                controller: _username,
                enabled: !_busy,
                label: '用户名',
                onEditingComplete: () => FocusScope.of(context).nextFocus(),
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
              Wrap(
                spacing: 8,
                children: [
                  FButton(
                    variant: .ghost,
                    onPress: _busy
                        ? null
                        : () => _openAccountSms(AccountSmsPurpose.login),
                    child: const Text('手机号登录 / 注册'),
                  ),
                  FButton(
                    variant: .ghost,
                    onPress: _busy
                        ? null
                        : () => unawaited(_signInWithBrowser()),
                    suffix: const Icon(TablerIcons.external_link, size: 14),
                    child: const Text('使用浏览器登录'),
                  ),
                  FButton(
                    variant: .ghost,
                    onPress: _busy
                        ? null
                        : () => _openAccountSms(AccountSmsPurpose.reset),
                    child: const Text('忘记密码'),
                  ),
                ],
              ),
              if (!_accountLoaded && _accountError != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FButton(
                    variant: .ghost,
                    onPress: _busy ? null : _restoreAccount,
                    child: const Text('重试读取账号'),
                  ),
                ),
            ],
            if (_busy) const FProgress(),
            if (_recoveryStatus case final message?)
              Semantics(liveRegion: true, child: Text(message)),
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
        actions: [
          if (username != null)
            FButton(
              variant: .outline,
              onPress: _busy ? null : _signOut,
              child: const Text('退出登录'),
            )
          else ...[
            FButton(
              variant: .ghost,
              onPress: _busy ? null : () => _authenticate(register: true),
              child: const Text('注册'),
            ),
            FButton(
              onPress: _busy ? null : () => _authenticate(register: false),
              child: const Text('登录'),
            ),
          ],
        ],
      ),
    );
  }
}

enum _AccountEdit {
  nickname('昵称', '修改昵称'),
  phone('手机号', '修改手机号'),
  password('修改密码', '修改密码');

  const _AccountEdit(this.label, this.title);

  final String label;
  final String title;
}

class _AccountEditor extends StatefulWidget {
  const _AccountEditor({required this.field, required this.cloud});

  final _AccountEdit field;
  final CloudProjects cloud;

  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  late final _value = TextEditingController(
    text: switch (widget.field) {
      _AccountEdit.nickname => widget.cloud.nickname ?? widget.cloud.username,
      _AccountEdit.phone => widget.cloud.phone,
      _AccountEdit.password => null,
    },
  );
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final value = _value.text.trim();
    final next = _next.text;
    final validation = switch (widget.field) {
      _AccountEdit.nickname when value.isEmpty || value.runes.length > 32 =>
        '请输入 1–32 个字符的昵称。',
      _AccountEdit.phone
          when value.isNotEmpty &&
              !RegExp(r'^\+?[0-9]{7,15}$').hasMatch(value) =>
        '请输入 7–15 位数字，可带国际区号。',
      _AccountEdit.password
          when _value.text.isEmpty ||
              next.length < 8 ||
              utf8.encode(next).length > 256 =>
        '请输入当前密码。新密码至少 8 个字符且不超过 256 字节。',
      _AccountEdit.password when next != _confirm.text => '两次输入的新密码不一致。',
      _ => null,
    };
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await switch (widget.field) {
        _AccountEdit.nickname => widget.cloud.updateNickname(value),
        _AccountEdit.phone => widget.cloud.updatePhone(
          value.isEmpty ? null : value,
        ),
        _AccountEdit.password => widget.cloud.changePassword(_value.text, next),
      };
      if (mounted) Navigator.pop(context, true);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error) {
          CloudError(code: 'CURRENT_PASSWORD_INCORRECT') => '当前密码错误。',
          CloudError(status: 401) => '登录已过期，请重新登录。',
          CloudError(status: 429) => '尝试次数过多，请稍后再试。',
          _ => '保存失败，请重试。',
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final password = widget.field == _AccountEdit.password;
    return PopScope(
      canPop: !_busy,
      child: AppDialog(
        title: Text(widget.field.title),
        canClose: !_busy,
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 400),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            AppTextField(
              controller: _value,
              label: password ? '当前密码' : widget.field.label,
              keyboardType: widget.field == _AccountEdit.phone
                  ? TextInputType.phone
                  : null,
              autofocus: true,
              obscureText: password,
              enabled: !_busy,
              onSubmitted: password ? null : (_) => _save(),
            ),
            if (password) ...[
              AppTextField(
                controller: _next,
                label: '新密码',
                obscureText: true,
                enabled: !_busy,
              ),
              AppTextField(
                controller: _confirm,
                label: '确认新密码',
                obscureText: true,
                enabled: !_busy,
                onSubmitted: (_) => _save(),
              ),
            ],
            if (_busy) const FProgress(),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: context.theme.colors.error),
                ),
              ),
          ],
        ),
        actions: [
          FButton(
            variant: .outline,
            onPress: _busy ? null : () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FButton(onPress: _busy ? null : _save, child: const Text('保存')),
        ],
      ),
    );
  }
}

class AppAboutDialog extends StatelessWidget {
  const AppAboutDialog({
    super.key,
    required this.version,
    required this.updateActivity,
    required this.onCheckUpdate,
  });

  final String version;
  final ValueListenable<({bool busy, double? progress})> updateActivity;
  final VoidCallback onCheckUpdate;

  Future<void> _openWebsite(BuildContext context) async {
    const url = 'https://leddraw.com/';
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
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: updateActivity,
    builder: (context, activity, _) {
      Widget layout(BuildContext context, FDialogStyle style) {
        final colors = context.theme.colors;
        return Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '关于屏构',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.mutedForeground,
                          ),
                        ),
                      ),
                      AppIconButton(
                        icon: TablerIcons.x,
                        tooltip: '关闭关于窗口',
                        size: .sm,
                        iconSize: 14,
                        onPress: () => Navigator.maybePop(context),
                      ),
                    ],
                  ),
                ),
                const FDivider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        'assets/images/app-icon.png',
                        width: 58,
                        height: 58,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(height: 12),
                      Semantics(
                        header: true,
                        child: Text('屏构', style: style.titleTextStyle),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '版本 $version',
                        style: style.bodyTextStyle.copyWith(
                          color: colors.mutedForeground,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          FButton(
                            size: .sm,
                            variant: .ghost,
                            onPress: () => _openWebsite(context),
                            suffix: const Icon(
                              TablerIcons.external_link,
                              size: 14,
                            ),
                            child: const Text('官网'),
                          ),
                          FButton(
                            size: .sm,
                            variant: .ghost,
                            onPress: activity.busy ? null : onCheckUpdate,
                            child: Text(
                              activity.busy
                                  ? (activity.progress == null
                                        ? '正在检查更新'
                                        : '正在下载')
                                  : '检查更新',
                            ),
                          ),
                        ],
                      ),
                      if (activity.busy) ...[
                        const SizedBox(height: 8),
                        if (activity.progress case final progress?)
                          FDeterminateProgress(value: progress)
                        else
                          const FProgress(),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }

      return FDialog.adaptive(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 320),
        animation: ModalRoute.of(context)?.animation,
        horizontalBuilder: layout,
        verticalBuilder: layout,
      );
    },
  );
}

class _SmsRecoveryDialog extends StatefulWidget {
  const _SmsRecoveryDialog({
    required this.cloud,
    required this.purpose,
    required this.username,
  });

  final CloudProjects cloud;
  final AccountSmsPurpose purpose;
  final String username;

  @override
  State<_SmsRecoveryDialog> createState() => _SmsRecoveryDialogState();
}

class _SmsRecoveryDialogState extends State<_SmsRecoveryDialog> {
  late final _username = TextEditingController(text: widget.username);
  final _phone = TextEditingController();
  final _currentPassword = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  Map<String, String>? _recipient;
  String? _challenge;
  String? _error;
  bool _busy = false;
  Timer? _timer;
  DateTime? _resendAt;
  bool get _bind => widget.purpose == AccountSmsPurpose.bind;
  bool get _reset => widget.purpose == AccountSmsPurpose.reset;

  @override
  void dispose() {
    _timer?.cancel();
    for (final controller in [
      _username,
      _phone,
      _currentPassword,
      _code,
      _password,
      _confirmation,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Map<String, String> get _fields => {
    'phone': _phone.text.trim(),
    if (_bind) 'currentPassword': _currentPassword.text,
    if (_reset) 'username': _username.text.trim(),
  };

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
    } on Exception catch (error) {
      if (!mounted) return;
      setState(
        () => _error = switch (error) {
          CloudError(code: 'INVALID_USERNAME_FORMAT') => '请输入有效的用户名。',
          CloudError(code: 'INVALID_RECOVERY_PHONE') => '请输入中国大陆手机号。',
          CloudError(code: 'CURRENT_PASSWORD_INCORRECT') => '当前密码错误。',
          CloudError(code: 'RECOVERY_PHONE_IN_USE') => '这个号码已绑定其他账号。',
          CloudError(code: 'INVALID_SMS_CODE') => '验证码无效或已过期，请检查或重新获取。',
          CloudError(code: 'RATE_LIMITED' || 'SMS_SEND_LIMIT') =>
            '操作过于频繁，请稍后再试。',
          CloudError(code: 'SMS_UNAVAILABLE') => '短信验证暂不可用，请稍后再试。',
          CloudError(code: 'UNAUTHENTICATED') => '登录已过期，请重新登录。',
          _ => '操作失败，请重试。',
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _send() {
    final recipient = _fields;
    if (!RegExp(r'^(\+86)?1[3-9]\d{9}$').hasMatch(recipient['phone']!)) {
      setState(() => _error = '请输入中国大陆手机号。');
      return;
    }
    if (recipient.values.any((value) => value.isEmpty)) {
      setState(() => _error = _bind ? '请输入当前密码。' : '请输入用户名。');
      return;
    }
    _run(() async {
      final challenge = await widget.cloud.sendAccountSms(
        recipient,
        purpose: widget.purpose,
      );
      if (!mounted) return;
      setState(() {
        _recipient = recipient;
        _challenge = challenge;
        _code.clear();
        _resendAt = DateTime.now().add(const Duration(seconds: 60));
      });
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!DateTime.now().isBefore(_resendAt!)) timer.cancel();
        if (mounted) setState(() {});
      });
    });
  }

  void _submit() {
    final code = _code.text.trim();
    final password = _password.text;
    final error = switch (_reset) {
      _ when !RegExp(r'^\d{6}$').hasMatch(code) => '请输入 6 位短信验证码。',
      true when password.length < 8 || utf8.encode(password).length > 256 =>
        '新密码至少 8 个字符，且不超过 256 字节。',
      true when password != _confirmation.text => '两次输入的新密码不一致。',
      _ => null,
    };
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    _run(() async {
      await widget.cloud.completeAccountSms({
        ..._recipient!,
        'challengeId': _challenge!,
        'code': code,
        if (_reset) 'newPassword': password,
      }, purpose: widget.purpose);
      if (mounted) Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final sent = _challenge != null;
    final remaining = math.max(
      0,
      ((_resendAt?.difference(DateTime.now()).inMilliseconds ?? 0) / 1000)
          .ceil(),
    );
    return PopScope(
      canPop: !_busy,
      child: AppDialog(
        title: Text(switch (widget.purpose) {
          AccountSmsPurpose.bind => '绑定找回手机号',
          AccountSmsPurpose.reset => '重置密码',
          AccountSmsPurpose.login => '手机号登录 / 注册',
        }),
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 392),
        canClose: !_busy,
        useAccentForActions: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (_reset)
              AppTextField(
                controller: _username,
                label: '用户名',
                enabled: !_busy && !sent,
              ),
            AppTextField(
              controller: _phone,
              label: _reset ? '已绑定的手机号' : '手机号',
              keyboardType: TextInputType.phone,
              enabled: !_busy && !sent,
            ),
            if (_bind)
              AppTextField(
                controller: _currentPassword,
                label: '当前密码',
                obscureText: true,
                enabled: !_busy && !sent,
              ),
            if (sent)
              AppTextField(
                controller: _code,
                label: '短信验证码',
                keyboardType: TextInputType.number,
                enabled: !_busy,
              ),
            FButton(
              variant: .outline,
              onPress: _busy || remaining > 0 ? null : _send,
              child: Text(
                remaining > 0
                    ? '$remaining 秒后重发'
                    : sent
                    ? '重新发送验证码'
                    : '发送验证码',
              ),
            ),
            if (sent && _reset) ...[
              const Text('如果账号与手机号匹配，验证码将发送至该号码。重置后，其他设备需要重新登录。'),
              AppTextField(
                controller: _password,
                label: '新密码',
                obscureText: true,
                enabled: !_busy,
              ),
              AppTextField(
                controller: _confirmation,
                label: '确认新密码',
                obscureText: true,
                enabled: !_busy,
              ),
            ],
            if (_busy) const FProgress(),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: context.theme.colors.error),
                ),
              ),
          ],
        ),
        actions: [
          if (sent)
            FButton(
              variant: .ghost,
              onPress: _busy
                  ? null
                  : () => setState(() {
                      _challenge = null;
                      _recipient = null;
                      _error = null;
                      _code.clear();
                    }),
              child: Text(_reset ? '更改账号信息' : '更改号码'),
            ),
          if (sent)
            FButton(
              onPress: _busy ? null : _submit,
              child: Text(
                _bind
                    ? '确认绑定'
                    : _reset
                    ? '重置密码'
                    : '登录 / 注册',
              ),
            ),
        ],
      ),
    );
  }
}
