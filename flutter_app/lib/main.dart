import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'drawing/screen.dart';
import 'effect/screen.dart';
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

  Widget _windowButton(IconData icon, String tooltip, VoidCallback onPressed) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          width: 46,
          height: 32,
          child: Icon(icon, size: 15, color: kMuted),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final effect = _tool == 1;
    final compact = MediaQuery.of(context).size.width < 1150;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 64,
              padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 24),
              decoration: BoxDecoration(
                color: kBg,
                border: Border(bottom: BorderSide(color: kBorder)),
              ),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onDoubleTap: () => WindowControls.instance.toggleMaximize(),
                onPanStart: (_) => WindowControls.instance.startDrag(),
                child: Row(
                  children: [
                    Image.asset('assets/images/app-icon.png', width: 34, height: 34),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        RichText(
                          text: TextSpan(
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: kBlue, letterSpacing: 0.4),
                            children: [
                              const TextSpan(text: 'LED '),
                              TextSpan(text: effect ? '效果图视频工具' : '钢结构绘图工具', style: const TextStyle(color: kText)),
                            ],
                          ),
                        ),
                        if (!compact)
                          Text(effect ? '场景合成 · 多屏编辑 · 本地导出' : '参数化绘图 · 本地图片导出',
                              style: const TextStyle(fontSize: 10.5, color: kFaint, letterSpacing: 1.2)),
                      ],
                    ),
                    const Spacer(),
                    Container(
                      height: 40,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(color: kInset, border: Border.all(color: kBorder), borderRadius: BorderRadius.circular(9)),
                      child: Row(
                        children: [
                          for (final entry in [0, 1])
                            TextButton(
                              onPressed: () => _switch(entry),
                              style: TextButton.styleFrom(
                                backgroundColor: _tool == entry ? kBlueDeep : Colors.transparent,
                                foregroundColor: _tool == entry ? const Color(0xFFD6E9FF) : kMuted,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                textStyle: const TextStyle(fontSize: 12.5),
                              ),
                              child: Text(entry == 0 ? '绘图工具' : '效果图视频工具'),
                            ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (!compact)
                      Row(
                        children: [
                          const Icon(Icons.circle, size: 6, color: kGreen),
                          const SizedBox(width: 8),
                          const Text('离线工作台 ', style: TextStyle(fontSize: 11.5, color: kMuted)),
                          Text('v$kAppVersion', style: const TextStyle(fontSize: 11.5, color: kFaint)),
                        ],
                      ),
                    SizedBox(width: compact ? 4 : 12),
                    _windowButton(
                      _checkingUpdate
                          ? Icons.sync
                          : Icons.system_update_alt,
                      _checkingUpdate
                          ? '正在检查更新（${(_downloadProgress * 100).toStringAsFixed(0)}%）'
                          : '检查更新',
                      () => _checkUpdate(),
                    ),
                    SizedBox(width: compact ? 4 : 20),
                    Row(
                      children: [
                        _windowButton(Icons.remove, '最小化', WindowControls.instance.minimize),
                        _windowButton(_maximized ? Icons.filter_none : Icons.crop_square, _maximized ? '向下还原' : '最大化',
                            WindowControls.instance.toggleMaximize),
                        _windowButton(Icons.close, '关闭', WindowControls.instance.close),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _tool,
                children: [
                  const DrawingScreen(),
                  EffectScreen(active: _tool == 1),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
