import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';
import 'package:flutter_pas_tabler_icons/flutter_pas_tabler_icons.dart';

import 'widgets/controls.dart';
import 'widgets/workbench.dart';
import 'drawing/screen.dart';
import 'effect/screen.dart';
import 'quote/screen.dart';
import 'services/cloud_projects.dart';
import 'services/updater.dart';
import 'services/window_controls.dart';
import 'settings/appearance.dart';
import 'settings/appearance_dialog.dart';
import 'settings/quote_catalog_dialog.dart';
import 'quote/custom_catalog.dart';
import 'settings/menu.dart';
import 'settings/screen.dart';
import 'settings/shortcuts.dart';
import 'theme.dart';

/// 本地版本号。与 pubspec.yaml 的 version 保持一致，发版时同步更新。
const String kAppVersion = '1.3.7';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  WindowControls.instance.initialize();
  Updater.instance.localVersion = kAppVersion;
  runApp(const LedApp());
}

enum _Tool {
  drawing('绘图工具', TablerIcons.pencil, TablerIcons.pencil_filled),
  video('视频工具', TablerIcons.video_plus, TablerIcons.video_plus_filled),
  quote('报价', TablerIcons.receipt, TablerIcons.receipt_filled);

  const _Tool(this.label, this.icon, [this.selectedIcon]);

  final String label;
  final IconData icon;
  final IconData? selectedIcon;
}

class LedApp extends StatefulWidget {
  const LedApp({super.key, this.cloud});

  final CloudProjects? cloud;

  @override
  State<LedApp> createState() => _LedAppState();
}

class _LedAppState extends State<LedApp> with SingleTickerProviderStateMixin {
  static const _desktopChannel = MethodChannel('led_structure_studio/desktop');
  static const _toolRailWidth = 52.0;
  var _lightTheme = appLightTheme;
  var _flatTheme = flatWorkbenchTheme;
  var _darkTheme = appDarkTheme;
  late var _lightMaterialTheme = _materialTheme(
    _lightTheme,
    WorkbenchColors.light,
  );
  late var _flatMaterialTheme = _materialTheme(
    _flatTheme,
    WorkbenchColors.flat,
  );
  late var _darkMaterialTheme = _materialTheme(
    _darkTheme,
    WorkbenchColors.dark,
  );

  static ThemeData _materialTheme(FThemeData theme, WorkbenchColors colors) =>
      theme.toApproximateMaterialTheme().copyWith(
        scaffoldBackgroundColor: colors.shell,
        extensions: [colors],
      );

  final _appearance = ValueNotifier<AppearanceSettings>((
    mode: ThemeMode.system,
    accent: null,
  ));
  late final _toolTransition = AnimationController(
    vsync: this,
    duration: workbenchTransitionDuration,
    value: 1,
  );
  late final _toolOpacity = Tween(
    begin: .65,
    end: 1.0,
  ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_toolTransition);
  var _customQuoteCatalog = const CustomQuoteCatalog();
  int _customCatalogRequest = 0;
  final _appearancePreferences = const AppearancePreferences();
  Future<void> _appearanceWrites = Future<void>.value();
  bool _appearanceChanged = false;
  final _shortcutPreferences = const EditShortcutPreferences();
  EditShortcuts _editShortcuts = defaultEditShortcuts;
  bool _shortcutsChanged = false;
  final _toolHistory = [_Tool.drawing];
  int _toolHistoryIndex = 0;
  bool _sidebarCollapsed = false;
  _Tool get _tool => _toolHistory[_toolHistoryIndex];
  bool get _useFlatWorkspace => _sidebarCollapsed && !_settingsOpen;
  bool _settingsOpen = false;
  bool _settingsMenuOpen = false;
  Future<void>? _accountRestore;
  late final _cloud = widget.cloud ?? CloudProjects();
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _drawingKey = GlobalKey<DrawingScreenState>();
  bool _maximized = false;
  final _updateActivity = ValueNotifier<({bool busy, double? progress})>((
    busy: false,
    progress: null,
  ));
  StreamSubscription<UpdateResult>? _updateSub;
  Timer? _timer;
  Timer? _updateTimer;

  @override
  void initState() {
    super.initState();
    _cloud.owner.addListener(_onAccountChanged);
    if (Platform.isMacOS) {
      _accountRestore = _restoreCloudAccount();
      _desktopChannel.setMethodCallHandler((call) async {
        if (call.method == 'openSettings') _openSettings();
      });
    } else {
      _timer = Timer.periodic(const Duration(milliseconds: 400), (_) {
        final value = WindowControls.instance.isMaximized;
        if (value != _maximized && mounted) setState(() => _maximized = value);
      });
    }
    unawaited(_refreshCustomQuoteCatalog());
    unawaited(_restoreAppearance());
    unawaited(_restoreEditShortcuts());
    _updateSub = Updater.instance.results.listen(_onUpdateResult);
    // 启动后静默检测一次新版本（延迟 2 秒，避免抢占首帧）。
    _updateTimer = Timer(
      const Duration(seconds: 2),
      () => _checkUpdate(silent: true),
    );
  }

  @override
  void dispose() {
    _cloud.owner.removeListener(_onAccountChanged);
    if (Platform.isMacOS) _desktopChannel.setMethodCallHandler(null);
    _toolTransition.dispose();
    _appearance.dispose();
    _updateActivity.dispose();
    _timer?.cancel();
    _updateTimer?.cancel();
    _updateSub?.cancel();
    Updater.instance.dispose();
    super.dispose();
  }

  void _switch(_Tool tool) {
    if (_tool == tool) return;
    setState(() {
      _toolHistory.removeRange(_toolHistoryIndex + 1, _toolHistory.length);
      _toolHistory.add(tool);
      _toolHistoryIndex++;
    });
    _animateToolSwitch();
  }

  void _moveInHistory(int step) {
    final index = _toolHistoryIndex + step;
    if (index < 0 || index >= _toolHistory.length) return;
    setState(() {
      _toolHistoryIndex = index;
    });
    _animateToolSwitch();
  }

  void _animateToolSwitch() {
    if (workbenchMotionDuration(context) == Duration.zero) {
      _toolTransition.value = 1;
    } else {
      _toolTransition.forward(from: 0);
    }
  }

  Future<CustomQuoteCatalog> _readLocalCustomCatalog() async {
    try {
      return await CustomQuoteCatalog.read();
    } on Exception catch (error) {
      debugPrint('Could not read custom quote catalog: $error');
      return const CustomQuoteCatalog();
    }
  }

  Future<void> _refreshCustomQuoteCatalog() async {
    final owner = _cloud.userId;
    final request = ++_customCatalogRequest;
    try {
      final personal = owner == null
          ? null
          : await _cloud.personalQuoteCatalog(owner);
      final catalog = personal == null
          ? await _readLocalCustomCatalog()
          : CustomQuoteCatalog(personal['catalog'] as CatalogRow);
      if (mounted &&
          request == _customCatalogRequest &&
          owner == _cloud.userId) {
        setState(() => _customQuoteCatalog = catalog);
      }
    } on Exception catch (error) {
      debugPrint('Could not sync custom quote catalog: $error');
    }
  }

  Future<void> _openCustomQuoteCatalog() async {
    final owner = _cloud.userId;
    final local = await _readLocalCustomCatalog();
    if (!mounted || owner != _cloud.userId) return;

    try {
      final response = owner == null
          ? null
          : await _cloud.personalQuoteCatalog(owner);
      if (!mounted || owner != _cloud.userId) return;
      final catalog = response == null
          ? local
          : CustomQuoteCatalog(response['catalog'] as CatalogRow);
      var revision = response?['revision'] as int? ?? 0;
      ++_customCatalogRequest;
      setState(() => _customQuoteCatalog = catalog);
      await _showSettingsDialog(
        (_) => QuoteCatalogDialog(
          catalog: catalog,
          localCatalog: owner != null && !local.isEmpty ? local : null,
          save: (value) async {
            if (owner != _cloud.userId) {
              throw const CloudError(409, 'CUSTOM_CATALOG_ACCOUNT_CHANGED');
            }
            final CustomQuoteCatalog saved;
            if (owner == null) {
              await value.save();
              saved = value;
            } else {
              final result = await _cloud.personalQuoteCatalog(
                owner,
                catalog: value.writableData,
                revision: revision,
              );
              revision = result['revision'] as int;
              saved = CustomQuoteCatalog(result['catalog'] as CatalogRow);
            }
            if (mounted && owner == _cloud.userId) {
              ++_customCatalogRequest;
              setState(() => _customQuoteCatalog = saved);
            }
            return saved;
          },
        ),
      );
    } on Exception {
      final context = _navigatorKey.currentContext;
      if (mounted &&
          context != null &&
          context.mounted &&
          owner == _cloud.userId) {
        showAppToast(context, '无法读取账号自定义配置，请稍后重试。', error: true);
      }
    }
  }

  Future<void> _restoreAppearance() async {
    try {
      final value = await _appearancePreferences.read();
      if (mounted && !_appearanceChanged) {
        _applyAppearance(value);
        unawaited(_setNativeAppearance(value.mode));
      }
    } on Exception catch (error) {
      debugPrint('Could not read appearance: $error');
    }
  }

  void _applyAppearance(AppearanceSettings value) {
    setState(() {
      if (_appearance.value.accent != value.accent) {
        _lightTheme = themeWithAccent(appLightTheme, value.accent);
        _flatTheme = themeWithAccent(flatWorkbenchTheme, value.accent);
        _darkTheme = themeWithAccent(appDarkTheme, value.accent);
        _lightMaterialTheme = _materialTheme(
          _lightTheme,
          WorkbenchColors.light,
        );
        _flatMaterialTheme = _materialTheme(_flatTheme, WorkbenchColors.flat);
        _darkMaterialTheme = _materialTheme(_darkTheme, WorkbenchColors.dark);
      }
      _appearance.value = value;
    });
  }

  void _changeAppearance(AppearanceSettings value) {
    if (_appearance.value == value) return;
    final modeChanged = _appearance.value.mode != value.mode;
    _appearanceChanged = true;
    _applyAppearance(value);
    if (modeChanged) unawaited(_setNativeAppearance(value.mode));
    _appearanceWrites = _appearanceWrites.then((_) async {
      try {
        await _appearancePreferences.write(value);
      } on Exception catch (error) {
        debugPrint('Could not save appearance: $error');
        final context = _navigatorKey.currentContext;
        if (context != null && context.mounted && _appearance.value == value) {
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

  Future<void> _restoreEditShortcuts() async {
    try {
      final value = await _shortcutPreferences.read();
      if (mounted && !_shortcutsChanged) setState(() => _editShortcuts = value);
    } on Exception catch (error) {
      debugPrint('Could not read shortcuts: $error');
    }
  }

  Future<void> _saveEditShortcuts(EditShortcuts value) async {
    await _shortcutPreferences.write(value);
    if (!mounted) return;
    setState(() {
      _shortcutsChanged = true;
      _editShortcuts = value;
    });
  }

  void _openSettings() => _setSettingsMenuOpen(!_settingsMenuOpen);

  void _onAccountChanged() {
    if (!mounted) return;
    setState(() => _customQuoteCatalog = const CustomQuoteCatalog());
    unawaited(_refreshCustomQuoteCatalog());
  }

  void _setSettingsMenuOpen(bool open) {
    if (_settingsOpen || open == _settingsMenuOpen) return;
    setState(() => _settingsMenuOpen = open);
    if (open && _cloud.userId == null && _accountRestore == null) {
      _accountRestore = _restoreCloudAccount();
    }
  }

  Future<void> _restoreCloudAccount() async {
    try {
      await _cloud.restore();
    } on Exception catch (error) {
      debugPrint('Could not restore cloud account: $error');
    } finally {
      _accountRestore = null;
      if (mounted) setState(() {});
    }
  }

  Future<void> _showSettingsDialog(WidgetBuilder builder) async {
    final dialogContext = _navigatorKey.currentContext;
    if (dialogContext == null || _settingsOpen) return;
    setState(() {
      _settingsMenuOpen = false;
      _settingsOpen = true;
    });
    try {
      await showAppDialog<void>(
        context: dialogContext,
        barrierDismissible: false,
        builder: builder,
      );
    } finally {
      if (mounted) setState(() => _settingsOpen = false);
    }
  }

  Future<void> _signOutFromMenu() async {
    final owner = _cloud.userId;
    final context = _navigatorKey.currentContext;
    _setSettingsMenuOpen(false);
    if (owner == null ||
        context == null ||
        !await confirmAccountSignOut(context)) {
      return;
    }
    if (!mounted || owner != _cloud.userId) return;
    try {
      await _cloud.signOut();
    } on Exception {
      if (context.mounted) {
        showAppToast(context, '退出登录失败', error: true);
      }
    } finally {
      if (mounted) setState(() {});
    }
  }

  Future<void> _checkUpdate({bool silent = false}) async {
    if (_updateActivity.value.busy) return;
    _updateActivity.value = (busy: true, progress: null);
    final info = await Updater.instance.check(reportFailure: !silent);
    if (!mounted) return;
    _updateActivity.value = (busy: false, progress: null);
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
        if (!_updateActivity.value.busy) {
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
            variant: .secondary,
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
    _updateActivity.value = (busy: true, progress: 0.0);
    Updater.instance.onDownloadProgress = (p) {
      if (mounted) _updateActivity.value = (busy: true, progress: p);
    };
    final path = await Updater.instance.download();
    if (!mounted) return;
    _updateActivity.value = (busy: false, progress: null);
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
            variant: .secondary,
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
            onPress: () => Navigator.of(context).pop(),
            child: Text('知道了'),
          ),
        ],
      ),
    );
  }

  Widget _windowButton(IconData icon, String tooltip, VoidCallback onPressed) {
    return AppIconButton(
      onPress: onPressed,
      tooltip: tooltip,
      icon: icon,
      size: .sm,
    );
  }

  Widget _windowButtons() {
    final window = WindowControls.instance;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _windowButton(TablerIcons.minus, '最小化', window.minimize),
        _windowButton(
          _maximized ? TablerIcons.squares : TablerIcons.square,
          _maximized ? '还原' : '最大化',
          window.toggleMaximize,
        ),
        _windowButton(TablerIcons.x, '关闭', window.close),
      ],
    );
  }

  Widget _toolRail(BuildContext context) {
    final colors = context.theme.colors;
    return ColoredBox(
      color: WorkbenchColors.of(context).shell,
      child: SizedBox(
        width: _toolRailWidth,
        child: Padding(
          padding: const EdgeInsets.only(top: WorkbenchTitleBar.height),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(right: BorderSide(color: colors.border)),
            ),
            child: Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 12),
              child: Column(
                spacing: 4,
                children: [
                  for (final tool in _Tool.values)
                    AppIconButton(
                      icon: _tool == tool
                          ? tool.selectedIcon ?? tool.icon
                          : tool.icon,
                      tooltip: tool.label,
                      size: tool.selectedIcon == null ? .md : .lg,
                      iconSize: tool.selectedIcon == null ? null : 24,
                      selected: _tool == tool,
                      onPress: () => _switch(tool),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _settingsEntry() => SizedBox(
    width: 44,
    child: SettingsMenu(
      username: _cloud.username,
      avatar: _cloud.avatar,
      version: kAppVersion,
      open: _settingsMenuOpen,
      onOpenChange: _setSettingsMenuOpen,
      onAccount: () => _showSettingsDialog(
        (_) => AccountDialog(cloud: _cloud, initialRestore: _accountRestore),
      ),
      onAppearance: () => _showSettingsDialog(
        (_) => AppearanceDialog(
          appearance: _appearance,
          onChanged: _changeAppearance,
        ),
      ),
      onQuoteCatalog: _openCustomQuoteCatalog,
      onShortcuts: () => _showSettingsDialog(
        (_) => EditShortcutsDialog(
          value: _editShortcuts,
          save: _saveEditShortcuts,
        ),
      ),
      onAbout: () => _showSettingsDialog(
        (_) => AppAboutDialog(
          version: kAppVersion,
          updateActivity: _updateActivity,
          onCheckUpdate: _checkUpdate,
        ),
      ),
      onCheckUpdate: () {
        _setSettingsMenuOpen(false);
        unawaited(_checkUpdate());
      },
      onSignOut: _cloud.userId == null ? null : _signOutFromMenu,
    ),
  );

  Widget _buildWorkspace(BuildContext context, BoxConstraints constraints) {
    final availableWidth = constraints.maxWidth - _toolRailWidth;
    final sidebarWidth = switch (_tool) {
      _Tool.video => WorkbenchSidebar.widthFor(availableWidth),
      _Tool.drawing || _Tool.quote
          when WorkbenchSidebar.canSplit(availableWidth) =>
        WorkbenchSidebar.widthFor(availableWidth),
      _ => 0.0,
    };
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _sidebarCollapsed ? 0 : 1),
      duration: workbenchMotionDuration(context),
      curve: workbenchTransitionCurve,
      builder: (context, sidebarProgress, child) => WorkbenchChrome(
        railWidth: _toolRailWidth,
        sidebarWidth: sidebarWidth,
        sidebarProgress: sidebarProgress,
        windowButtons: Platform.isWindows ? _windowButtons() : null,
        sidebarCollapsed: _sidebarCollapsed,
        onToggleSidebar: () =>
            setState(() => _sidebarCollapsed = !_sidebarCollapsed),
        onBack: _toolHistoryIndex > 0 ? () => _moveInHistory(-1) : null,
        onForward: _toolHistoryIndex < _toolHistory.length - 1
            ? () => _moveInHistory(1)
            : null,
        child: child!,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _toolRail(context),
              Expanded(
                child: FadeTransition(
                  opacity: _toolOpacity,
                  child: IndexedStack(
                    index: _tool.index,
                    children: [
                      ExcludeFocus(
                        excluding: _tool != _Tool.drawing,
                        child: DrawingScreen(
                          key: _drawingKey,
                          active: _tool == _Tool.drawing,
                          cloud: _cloud,
                        ),
                      ),
                      ExcludeFocus(
                        excluding: _tool != _Tool.video,
                        child: EffectScreen(
                          active: _tool == _Tool.video,
                          editShortcuts: _editShortcuts,
                          cloud: _cloud,
                        ),
                      ),
                      ExcludeFocus(
                        excluding: _tool != _Tool.quote,
                        child: QuoteScreen(
                          active: _tool == _Tool.quote,
                          customCatalog: _customQuoteCatalog,
                          cloud: _cloud,
                          drawing: () =>
                              _drawingKey.currentState!.quoteDrawing(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          PositionedDirectional(
            start: (_toolRailWidth - 44) / 2,
            bottom: 6,
            child: _settingsEntry(),
          ),
          const Positioned(
            left: 0,
            top: 0,
            right: 0,
            height: WorkbenchTitleBar.height,
            child: WorkbenchTitleBar(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final flatWorkspace = _useFlatWorkspace;
    final themeMode = _appearance.value.mode;
    final motionDuration = workbenchMotionDuration(context);
    return MaterialApp(
      title: '屏构',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: flatWorkspace ? _flatMaterialTheme : _lightMaterialTheme,
      darkTheme: _darkMaterialTheme,
      themeMode: themeMode,
      themeAnimationDuration: motionDuration,
      themeAnimationCurve: workbenchTransitionCurve,
      localizationsDelegates: FLocalizations.localizationsDelegates,
      builder: (context, child) => FTheme(
        motion: FThemeMotion(
          duration: motionDuration,
          curve: workbenchTransitionCurve,
        ),
        data:
            (themeMode == ThemeMode.dark ||
                (themeMode == ThemeMode.system &&
                    MediaQuery.platformBrightnessOf(context) ==
                        Brightness.dark))
            ? _darkTheme
            : flatWorkspace
            ? _flatTheme
            : _lightTheme,
        child: FToaster(
          child: CallbackShortcuts(
            bindings: {
              SingleActivator(
                LogicalKeyboardKey.comma,
                meta: Platform.isMacOS,
                control: !Platform.isMacOS,
              ): _openSettings,
            },
            child: child!,
          ),
        ),
      ),
      home: Scaffold(body: LayoutBuilder(builder: _buildWorkspace)),
    );
  }
}
