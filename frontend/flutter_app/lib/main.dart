import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'drawing/screen.dart';
import 'effect/screen.dart';
import 'quote/screen.dart';
import 'services/cloud_projects.dart';
import 'services/updater.dart';
import 'services/window_controls.dart';
import 'theme.dart';

/// 本地版本号。与 pubspec.yaml 的 version 保持一致，发版时同步更新。
const String kAppVersion = '1.3.1';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  WindowControls.instance.initialize();
  Updater.instance.localVersion = kAppVersion;
  runApp(const LedApp());
}

class LedApp extends StatefulWidget {
  const LedApp({super.key});

  @override
  State<LedApp> createState() => _LedAppState();
}

class _LedAppState extends State<LedApp> {
  int _tool = 0;
  final _cloud = CloudProjects();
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
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      final value = WindowControls.instance.isMaximized;
      if (value != _maximized && mounted) setState(() => _maximized = value);
    });
    _updateSub = Updater.instance.results.listen(_onUpdateResult);
    // 启动后静默检测一次新版本（延迟 2 秒，避免抢占首帧）。
    _updateTimer = Timer(const Duration(seconds: 2), () => _checkUpdate(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _updateTimer?.cancel();
    _updateSub?.cancel();
    Updater.instance.dispose();
    super.dispose();
  }

  void _switch(int index) => setState(() => _tool = index);

  Future<void> _checkUpdate({bool silent = false}) async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final info = await Updater.instance.check();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    // check() 内部会通过 results 流推送 update/latest/error 状态，
    // 这里仅处理“手动检查且已是最新”的场景提示。
    if (!silent && info != null && Updater.instance.latestInfo != null &&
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
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: kPanel,
        title: Text('发现新版本 v${info.version}',
            style: const TextStyle(color: kText, fontSize: 17)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (info.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(info.notes, style: const TextStyle(color: kTextSub, fontSize: 13)),
              ),
            Text('当前版本：v$kAppVersion',
                style: const TextStyle(color: kFaint, fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('暂不更新', style: TextStyle(color: kMuted)),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              _startDownload(info);
            },
            child: const Text('下载并更新', style: TextStyle(color: kBlue)),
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
    final isMac = Platform.isMacOS;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: kPanel,
        title: const Text('安装包已就绪',
            style: TextStyle(color: kText, fontSize: 17)),
        content: Text(isMac
            ? '安装包已下载完成，即将打开磁盘映像。\n\n'
                '请将应用图标拖入「应用程序」文件夹完成更新。'
            : '安装包已下载完成，是否立即启动安装程序？\n\n'
                '安装过程中请勿关闭本程序，安装完成后将覆盖升级到新版本。',
            style: const TextStyle(color: kTextSub, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('稍后再说', style: TextStyle(color: kMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(isMac ? '打开磁盘映像' : '立即安装',
                style: const TextStyle(color: kBlue)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final ok = await Updater.instance.install(packagePath);
      if (ok && mounted) {
        _showMessage('正在安装', isMac
            ? '磁盘映像已打开，请将应用拖入「应用程序」文件夹完成更新。'
            : '安装程序已启动，请按向导完成升级。');
      }
    }
  }

  void _showMessage(String title, String message) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: kPanel,
        title: Text(title, style: const TextStyle(color: kText, fontSize: 16)),
        content: Text(message, style: const TextStyle(color: kTextSub, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了', style: TextStyle(color: kBlue)),
          ),
        ],
      ),
    );
  }

  Widget _windowButton(
    IconData icon,
    String tooltip,
    VoidCallback onPressed, {
    bool close = false,
  }) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: 17),
      style: ButtonStyle(
        fixedSize: const WidgetStatePropertyAll(Size(44, 44)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.hovered) ||
                  states.contains(WidgetState.focused) ||
                  states.contains(WidgetState.pressed)
              ? kText
              : kTextSub;
        }),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) return kBlueDeep;
          if (states.contains(WidgetState.pressed)) {
            return close ? const Color(0xFF9C2424) : kBorderStrong;
          }
          if (states.contains(WidgetState.hovered)) {
            return close ? const Color(0xFFB32929) : kBorder;
          }
          return null;
        }),
      ),
    );
  }

  Widget _titleBar() {
    final window = WindowControls.instance;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: kPanel,
        border: Border(bottom: BorderSide(color: kBorder)),
      ),
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 6),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: window.toggleMaximize,
                  onPanStart: (_) => window.startDrag(),
                  child: Row(
                    children: [
                      Image.asset(
                        'assets/images/app-icon.png',
                        width: 26,
                        height: 26,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 10),
                      const Flexible(
                        child: Text(
                          'LED 钢结构绘图工具',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: kText,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: kInset,
                  border: Border.all(color: kBorder),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final entry in [0, 1, 2])
                      Semantics(
                        selected: _tool == entry,
                        child: TextButton(
                          onPressed: () => _switch(entry),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            backgroundColor:
                                _tool == entry ? kBlueDeep : Colors.transparent,
                            foregroundColor: _tool == entry ? kText : kTextSub,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(5),
                            ),
                            textStyle: const TextStyle(fontSize: 12.5),
                          ),
                          child: Text(const ['绘图工具', '视频工具', '报价'][entry]),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _windowButton(
                _checkingUpdate ? Icons.sync : Icons.system_update_alt,
                _checkingUpdate
                    ? '正在检查更新（${(_downloadProgress * 100).toStringAsFixed(0)}%）'
                    : '检查更新',
                () => _checkUpdate(),
              ),
              const VerticalDivider(width: 13, indent: 15, endIndent: 15),
              _windowButton(Icons.remove, '最小化', window.minimize),
              _windowButton(
                _maximized ? Icons.filter_none : Icons.crop_square,
                _maximized ? '还原' : '最大化',
                window.toggleMaximize,
              ),
              _windowButton(Icons.close, '关闭', window.close, close: true),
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
      theme: appTheme(),
      home: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _titleBar(),
            Expanded(
              child: IndexedStack(
                index: _tool,
                children: [
                  DrawingScreen(key: _drawingKey, cloud: _cloud),
                  EffectScreen(active: _tool == 1),
                  QuoteScreen(
                    active: _tool == 2, cloud: _cloud,
                    drawing: () => _drawingKey.currentState!.quoteDrawing(),
                    openAccount: () => _drawingKey.currentState!.showCloudProjects(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
