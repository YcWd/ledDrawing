import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';

import 'widgets/controls.dart';
import 'widgets/workbench.dart';
import 'drawing/screen.dart';
import 'effect/screen.dart';
import 'quote/screen.dart';
import 'services/cloud_projects.dart';
import 'services/updater.dart';
import 'services/window_controls.dart';
import 'settings/appearance.dart';
import 'settings/screen.dart';
import 'theme.dart';

/// 本地版本号。与 pubspec.yaml 的 version 保持一致，发版时同步更新。
const String kAppVersion = '1.3.1';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  WindowControls.instance.initialize();
  Updater.instance.localVersion = kAppVersion;
  runApp(const LedApp());
}

enum _Tool {
  drawing('绘图工具', FLucideIcons.draftingCompass),
  video('视频工具', FLucideIcons.video),
  quote('报价', FLucideIcons.receiptText),
  settings('设置', FLucideIcons.settings);

  const _Tool(this.label, this.icon);

  final String label;
  final IconData icon;
}

class LedApp extends StatefulWidget {
  const LedApp({super.key});

  @override
  State<LedApp> createState() => _LedAppState();
}

class _LedAppState extends State<LedApp> {
  static const _desktopChannel = MethodChannel('led_structure_studio/desktop');
  static final _lightMaterialTheme = appLightTheme
      .toApproximateMaterialTheme()
      .copyWith(scaffoldBackgroundColor: WorkbenchColors.light.shell);
  static final _darkMaterialTheme = appDarkTheme
      .toApproximateMaterialTheme()
      .copyWith(scaffoldBackgroundColor: WorkbenchColors.dark.shell);

  final _appearance = ValueNotifier(ThemeMode.system);
  final _appearancePreferences = const AppearancePreferences();
  Future<void> _appearanceWrites = Future<void>.value();
  bool _appearanceChanged = false;
  final _toolHistory = [_Tool.drawing];
  int _toolHistoryIndex = 0;
  bool _sidebarCollapsed = false;
  _Tool get _tool => _toolHistory[_toolHistoryIndex];
  _Tool _previousTool = _Tool.drawing;
  bool _restoringAccount = false;
  bool _accountUnavailable = false;
  final _cloud = CloudProjects();
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _drawingKey = GlobalKey<DrawingScreenState>();
  bool _maximized = false;
  bool _checkingUpdate = false;
  double _downloadProgress = 0;
  StreamSubscription<UpdateResult>? _updateSub;
  Timer? _timer;
  Timer? _updateTimer;

  @override
  void initState() {
    super.initState();
    if (Platform.isMacOS) {
      _desktopChannel.setMethodCallHandler((call) async {
        if (call.method == 'openSettings') _openSettings();
      });
    } else {
      _timer = Timer.periodic(const Duration(milliseconds: 400), (_) {
        final value = WindowControls.instance.isMaximized;
        if (value != _maximized && mounted) setState(() => _maximized = value);
      });
    }
    unawaited(_restoreAppearance());
    _updateSub = Updater.instance.results.listen(_onUpdateResult);
    // 启动后静默检测一次新版本（延迟 2 秒，避免抢占首帧）。
    _updateTimer = Timer(
      const Duration(seconds: 2),
      () => _checkUpdate(silent: true),
    );
  }

  @override
  void dispose() {
    if (Platform.isMacOS) _desktopChannel.setMethodCallHandler(null);
    _appearance.dispose();
    _timer?.cancel();
    _updateTimer?.cancel();
    _updateSub?.cancel();
    Updater.instance.dispose();
    super.dispose();
  }

  void _switch(_Tool tool) {
    if (_tool == tool) return;
    setState(() {
      if (tool == _Tool.settings) _previousTool = _tool;
      _toolHistory.removeRange(_toolHistoryIndex + 1, _toolHistory.length);
      _toolHistory.add(tool);
      _toolHistoryIndex++;
    });
    _readAccountForSettings();
  }

  void _moveInHistory(int step) {
    final index = _toolHistoryIndex + step;
    if (index < 0 || index >= _toolHistory.length) return;
    setState(() {
      if (_toolHistory[index] == _Tool.settings) _previousTool = _tool;
      _toolHistoryIndex = index;
    });
    _readAccountForSettings();
  }

  Future<void> _restoreAppearance() async {
    try {
      final mode = await _appearancePreferences.read();
      if (mounted && !_appearanceChanged) {
        setState(() => _appearance.value = mode);
        unawaited(_setNativeAppearance(mode));
      }
    } on Exception catch (error) {
      debugPrint('Could not read appearance: $error');
    }
  }

  void _changeAppearance(ThemeMode mode) {
    if (_appearance.value == mode) return;
    _appearanceChanged = true;
    setState(() => _appearance.value = mode);
    unawaited(_setNativeAppearance(mode));
    _appearanceWrites = _appearanceWrites.then((_) async {
      try {
        await _appearancePreferences.write(mode);
      } on Exception catch (error) {
        debugPrint('Could not save appearance: $error');
        final context = _navigatorKey.currentContext;
        if (context != null && context.mounted && _appearance.value == mode) {
          showAppToast(context, '外观设置未能保存', error: true);
        }
      }
    });
  }

  Future<void> _setNativeAppearance(ThemeMode mode) async {
    if (!Platform.isMacOS) return;
    try {
      await _desktopChannel.invokeMethod<void>('setAppearance', mode.name);
    } on Exception catch (error) {
      debugPrint('Could not set window appearance: $error');
    }
  }

  void _openSettings() => _switch(_Tool.settings);

  void _readAccountForSettings() {
    if (_tool == _Tool.settings &&
        _cloud.username == null &&
        !_restoringAccount) {
      unawaited(_restoreSettingsAccount());
    }
  }

  void _closeSettings() {
    if (_toolHistoryIndex > 0 &&
        _toolHistory[_toolHistoryIndex - 1] == _previousTool) {
      _moveInHistory(-1);
    } else {
      _switch(_previousTool);
    }
  }

  Future<void> _restoreSettingsAccount() async {
    setState(() {
      _restoringAccount = true;
      _accountUnavailable = false;
    });
    try {
      await _cloud.restore();
    } on Exception catch (error) {
      debugPrint('Could not read account: $error');
      _accountUnavailable = true;
    } finally {
      if (mounted) setState(() => _restoringAccount = false);
    }
  }

  String get _accountLabel =>
      _cloud.username ??
      (_restoringAccount
          ? '正在读取…'
          : _accountUnavailable
          ? '无法读取账号'
          : '未登录');

  Future<void> _checkUpdate({bool silent = false}) async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final info = await Updater.instance.check(reportFailure: !silent);
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    // check() 内部会通过 results 流推送 update/latest/error 状态，
    // 这里仅处理“手动检查且已是最新”的场景提示。
    if (!silent &&
        info != null &&
        Updater.instance.latestInfo != null &&
        !_isUpdateAvailable(info)) {
      _showMessage('已是最新版本', '当前 v$kAppVersion 已是最新，无需更新。');
    }
  }

  bool _isUpdateAvailable(UpdateInfo info) =>
      compareVersion(info.version, kAppVersion) > 0;

  void _onUpdateResult(UpdateResult result) {
    if (!mounted) return;
    switch (result.status) {
      case UpdateStatus.update:
        final info = result.info!;
        _showUpdateDialog(info);
      case UpdateStatus.downloaded:
        _confirmInstall(result.message);
      case UpdateStatus.started:
      case UpdateStatus.latest:
        break;
      case UpdateStatus.error:
        if (!_checkingUpdate) {
          _showMessage('更新失败', result.message);
        }
    }
  }

  void _showUpdateDialog(UpdateInfo info) {
    final dialogContext = _navigatorKey.currentContext;
    if (dialogContext == null) return;
    showAppDialog<void>(
      context: dialogContext,
      builder: (context) => AppDialog(
        title: Text('发现新版本 v${info.version}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (info.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(info.notes),
              ),
            Text('当前版本：v$kAppVersion'),
          ],
        ),
        actions: [
          FButton(
            variant: .ghost,
            onPress: () => Navigator.of(context).pop(),
            child: Text('暂不更新'),
          ),
          FButton(
            onPress: () {
              Navigator.of(context).pop();
              _startDownload(info);
            },
            child: Text('下载并更新'),
          ),
        ],
      ),
    );
  }

  Future<void> _startDownload(UpdateInfo info) async {
    setState(() {
      _downloadProgress = 0;
      _checkingUpdate = true;
    });
    Updater.instance.onDownloadProgress = (p) {
      if (mounted) setState(() => _downloadProgress = p);
    };
    final path = await Updater.instance.download();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    if (path == null) {
      _showMessage('下载失败', '安装包下载失败，请稍后重试或前往官网手动下载。');
    }
    // 下载成功后会通过 results 流触发 _confirmInstall。
  }

  Future<void> _confirmInstall(String packagePath) async {
    final dialogContext = _navigatorKey.currentContext;
    if (dialogContext == null) return;
    final isMac = Platform.isMacOS;
    final confirmed = await showAppDialog<bool>(
      context: dialogContext,
      builder: (context) => AppDialog(
        title: Text('安装包已就绪'),
        content: Text(
          isMac
              ? '安装包已下载完成，即将打开磁盘映像。\n\n'
                    '请将应用图标拖入「应用程序」文件夹完成更新。'
              : '安装包已下载完成，是否立即启动安装程序？\n\n'
                    '安装过程中请勿关闭本程序，安装完成后将覆盖升级到新版本。',
        ),
        actions: [
          FButton(
            variant: .ghost,
            onPress: () => Navigator.of(context).pop(false),
            child: Text('稍后再说'),
          ),
          FButton(
            onPress: () => Navigator.of(context).pop(true),
            child: Text(isMac ? '打开磁盘映像' : '立即安装'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final ok = await Updater.instance.install(packagePath);
      if (ok && mounted) {
        _showMessage(
          '正在安装',
          isMac ? '磁盘映像已打开，请将应用拖入「应用程序」文件夹完成更新。' : '安装程序已启动，请按向导完成升级。',
        );
      }
    }
  }

  void _showMessage(String title, String message) {
    final dialogContext = _navigatorKey.currentContext;
    if (dialogContext == null) return;
    showAppDialog<void>(
      context: dialogContext,
      builder: (context) => AppDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          FButton(
            variant: .ghost,
            onPress: () => Navigator.of(context).pop(),
            child: Text('知道了'),
          ),
        ],
      ),
    );
  }

  Widget _windowButton(IconData icon, String tooltip, VoidCallback onPressed) {
    return AppIconButton(onPress: onPressed, tooltip: tooltip, icon: icon);
  }

  Widget _windowButtons() {
    final window = WindowControls.instance;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _windowButton(Icons.remove, '最小化', window.minimize),
        _windowButton(
          _maximized ? Icons.filter_none : Icons.crop_square,
          _maximized ? '还原' : '最大化',
          window.toggleMaximize,
        ),
        _windowButton(Icons.close, '关闭', window.close),
      ],
    );
  }

  Widget _toolRail(BuildContext context) {
    final colors = context.theme.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: WorkbenchColors.of(context).rail,
        border: Border(right: BorderSide(color: colors.border)),
      ),
      child: SizedBox(
        width: 56,
        child: Padding(
          padding: const EdgeInsets.only(
            top: WorkbenchSidebar.logoTop,
            bottom: 12,
          ),
          child: Column(
            spacing: 8,
            children: [
              Image.asset(
                'assets/images/app-icon.png',
                width: WorkbenchSidebar.logoSize,
                height: WorkbenchSidebar.logoSize,
                semanticLabel: 'LED 钢结构绘图工具',
              ),
              const SizedBox(height: 4),
              for (final tool in _Tool.values) ...[
                if (tool == _Tool.settings) const Spacer(),
                AppIconButton(
                  icon: tool.icon,
                  tooltip: tool.label,
                  selected: _tool == tool,
                  onPress: () => _switch(tool),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: _lightMaterialTheme,
      darkTheme: _darkMaterialTheme,
      themeMode: _appearance.value,
      localizationsDelegates: FLocalizations.localizationsDelegates,
      builder: (context, child) => FTheme(
        data: Theme.of(context).brightness == Brightness.dark
            ? appDarkTheme
            : appLightTheme,
        child: FToaster(
          child: CallbackShortcuts(
            bindings: {
              SingleActivator(
                LogicalKeyboardKey.comma,
                meta: Platform.isMacOS,
                control: !Platform.isMacOS,
              ): _openSettings,
              if (_tool == _Tool.settings)
                const SingleActivator(LogicalKeyboardKey.escape):
                    _closeSettings,
            },
            child: child!,
          ),
        ),
      ),
      home: Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Builder(builder: _toolRail),
            Expanded(
              child: WorkbenchChrome(
                windowButtons: Platform.isWindows ? _windowButtons() : null,
                sidebarCollapsed: _sidebarCollapsed,
                onToggleSidebar: () =>
                    setState(() => _sidebarCollapsed = !_sidebarCollapsed),
                onBack: _toolHistoryIndex > 0 ? () => _moveInHistory(-1) : null,
                onForward: _toolHistoryIndex < _toolHistory.length - 1
                    ? () => _moveInHistory(1)
                    : null,
                child: IndexedStack(
                  index: _tool.index,
                  children: [
                    ExcludeFocus(
                      excluding: _tool != _Tool.drawing,
                      child: DrawingScreen(key: _drawingKey, cloud: _cloud),
                    ),
                    ExcludeFocus(
                      excluding: _tool != _Tool.video,
                      child: EffectScreen(active: _tool == _Tool.video),
                    ),
                    ExcludeFocus(
                      excluding: _tool != _Tool.quote,
                      child: QuoteScreen(
                        active: _tool == _Tool.quote,
                        cloud: _cloud,
                        drawing: () => _drawingKey.currentState!.quoteDrawing(),
                        openAccount: () =>
                            _drawingKey.currentState!.showCloudProjects(),
                      ),
                    ),
                    ExcludeFocus(
                      excluding: _tool != _Tool.settings,
                      child: SettingsScreen(
                        appearance: _appearance,
                        onAppearanceChanged: _changeAppearance,
                        account: _accountLabel,
                        version: kAppVersion,
                        checkingUpdate: _checkingUpdate,
                        downloadProgress: _downloadProgress,
                        onCheckUpdate: () => _checkUpdate(),
                        onBack: _closeSettings,
                      ),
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
