import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 在线升级服务（方案 C：版本检测 + 自动下载安装包 + 拉起安装程序）。
///
/// 工作流程：
/// 1. 启动后异步请求 `https://led.dazit.top/latest.json` 获取最新版本信息；
/// 2. 与本地版本（pubspec.yaml 的 `version`）比对；
/// 3. 发现新版本后由界面弹窗确认；
/// 4. 确认后按平台下载安装包（Windows exe / macOS dmg）到临时目录；
/// 5. 下载完成自动拉起安装程序覆盖升级。
///
/// 仅使用 `dart:io` 的 HttpClient，不引入任何第三方网络依赖，
/// 因此无需修改 pubspec.yaml。Windows 拉起 Inno Setup，macOS 挂载 DMG。
class Updater {
  Updater._();

  static final Updater instance = Updater._();

  /// 升级元数据接口地址。部署时由 Cloudflare Pages 托管 latest.json。
  static const String updateUrl = 'https://led.dazit.top/latest.json';

  /// 本地版本号。由应用启动时通过 package 信息注入，避免硬编码。
  String localVersion = '';

  /// 是否正在执行一次检查/下载，防止重复触发。
  bool _busy = false;

  bool get isBusy => _busy;

  /// 最新版本信息（检查成功后填充）。
  UpdateInfo? get latestInfo => _latestInfo;
  UpdateInfo? _latestInfo;

  /// 下载进度回调（0.0 ~ 1.0），用于界面展示进度。
  void Function(double progress)? onDownloadProgress;

  /// 升级结果。
  /// [status]：latest=已是最新 / update=发现新版 / downloaded=已下载待安装
  ///          / started=已拉起安装程序 / error=出错
  /// [message]：给用户看的文案。
  /// [info]：远端版本信息（status != error 时可用）。
  final StreamController<UpdateResult> _results =
      StreamController<UpdateResult>.broadcast();

  Stream<UpdateResult> get results => _results.stream;

  /// 检查是否有新版本。返回远端信息；无新版本时返回 null。
  Future<UpdateInfo?> check({bool reportFailure = true}) async {
    if (_busy) return _latestInfo;
    _busy = true;
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15);
      try {
        final request = await client.getUrl(Uri.parse(updateUrl));
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException('升级接口返回 ${response.statusCode}');
        }
        final body = await response.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        _latestInfo = UpdateInfo.fromJson(data);
        _results.add(UpdateResult(
          status: _hasUpdate ? UpdateStatus.update : UpdateStatus.latest,
          info: _latestInfo,
        ));
        return _latestInfo;
      } finally {
        client.close(force: true);
      }
    } catch (error) {
      // 网络失败、JSON 解析失败等：静默降级，不打断用户使用。
      stderr.writeln('[updater] check failed: $error');
      if (reportFailure) {
        _results.add(UpdateResult(
          status: UpdateStatus.error,
          message: '检查更新失败：$error',
        ));
      }
      return null;
    } finally {
      _busy = false;
    }
  }

  /// 是否存在比本地更高的版本。
  bool get _hasUpdate {
    final info = _latestInfo;
    if (info == null) return false;
    return compareVersion(info.version, localVersion) > 0;
  }

  /// 下载安装包到临时目录，返回本地文件路径。
  /// 不自动拉起安装程序——由调用方在用户确认后决定是否安装。
  Future<String?> download() async {
    final info = _latestInfo;
    if (info == null) return null;
    if (_busy) return null;
    _busy = true;
    try {
      final dir = Directory.systemTemp.createTempSync('led-update-');
      final file = File('${dir.path}${Platform.pathSeparator}'
          'LED-Structure-Setup-${info.version}.${info.fileExt}');

      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20);
      try {
        final request = await client.getUrl(Uri.parse(info.downloadUrl));
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException('下载失败：HTTP ${response.statusCode}');
        }
        final total = response.contentLength;
        var received = 0;
        final sink = file.openWrite();
        await for (final chunk in response) {
          received += chunk.length;
          sink.add(chunk);
          if (total > 0) {
            onDownloadProgress?.call(received / total);
          }
        }
        await sink.close();
      } finally {
        client.close(force: true);
      }

      _results.add(UpdateResult(
        status: UpdateStatus.downloaded,
        info: info,
        message: file.path,
      ));
      return file.path;
    } catch (error) {
      stderr.writeln('[updater] download failed: $error');
      _results.add(UpdateResult(
        status: UpdateStatus.error,
        message: '下载安装包失败：$error',
      ));
      return null;
    } finally {
      _busy = false;
    }
  }

  /// 拉起安装程序。
  /// Windows：运行 exe（Inno Setup），与现有安装目录覆盖升级。
  /// macOS：挂载 DMG 并打开其中的 .app，由用户拖入「应用程序」目录。
  /// 其他平台恒返回 false。
  Future<bool> install(String packagePath) async {
    try {
      if (Platform.isWindows) {
        // 与现有安装使用同一个安装目录，覆盖升级。Inno Setup 的 /SILENT
        // 会静默安装；这里保持交互式，让用户看到安装向导确认路径。
        await Process.start(
          packagePath,
          const [],
          mode: ProcessStartMode.detached,
        );
      } else if (Platform.isMacOS) {
        // 挂载 DMG，等待 Finder 完成挂载后打开挂载卷。
        await Process.run('hdiutil', ['attach', packagePath]);
        final app = await _findAppInMountedVolume(packagePath);
        if (app != null) {
          await Process.run('open', [app]);
        } else {
          // 找不到 .app 时，直接打开挂载卷目录让用户手动拖拽。
          final volumePath = await _mountedVolumePath(packagePath);
          if (volumePath != null) {
            await Process.run('open', [volumePath]);
          }
        }
      } else {
        return false;
      }
      _results.add(UpdateResult(
        status: UpdateStatus.started,
        info: _latestInfo,
      ));
      return true;
    } catch (error) {
      stderr.writeln('[updater] launch installer failed: $error');
      _results.add(UpdateResult(
        status: UpdateStatus.error,
        message: '启动安装程序失败：$error',
      ));
      return false;
    }
  }

  /// 在挂载的 DMG 卷中查找 .app 主程序。
  Future<String?> _findAppInMountedVolume(String dmgPath) async {
    final volume = await _mountedVolumePath(dmgPath);
    if (volume == null) return null;
    final dir = Directory(volume);
    if (!await dir.exists()) return null;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity.path.endsWith('.app')) return entity.path;
    }
    return null;
  }

  /// 获取 DMG 挂载后的卷路径（形如 /Volumes/ScreenFrame）。
  Future<String?> _mountedVolumePath(String dmgPath) async {
    // hdiutil info -plist 返回已挂载卷信息，反查源 DMG 对应的挂载点。
    final result = await Process.run('hdiutil', ['info', '-plist']);
    if (result.exitCode != 0) return null;
    final plist = result.stdout as String;
    // 简单解析：匹配 image-path 与 mount-point。避免引入 plist 依赖，
    // 用正则从 XML 中提取相邻的 image-path 与 mount-point。
    final imageMatch = RegExp(
      '<key>image-path</key>\\s*<string>([^<]*)</string>',
    );
    final mountMatch = RegExp(
      '<key>mount-point</key>\\s*<string>([^<]*)</string>',
    );
    final images = imageMatch.allMatches(plist).map((m) => m.group(1)).toList();
    final mounts = mountMatch.allMatches(plist).map((m) => m.group(1)).toList();
    for (var i = 0; i < images.length && i < mounts.length; i++) {
      if (images[i] == dmgPath) return mounts[i];
    }
    // 兜底：hdiutil attach 刚完成，直接找最新挂载的卷。
    if (mounts.isNotEmpty) return mounts.last;
    return null;
  }

  void dispose() {
    _results.close();
  }
}

/// 版本比较。返回 >0 表示 a 比 b 新，<0 表示更旧，0 表示相同。
/// 支持 `x.y.z` 语义化版本，也容忍 `x.y.z+build` 的 Flutter 写法。
int compareVersion(String a, String b) {
  final va = _parseVersion(a);
  final vb = _parseVersion(b);
  for (var i = 0; i < 3; i++) {
    final diff = va[i] - vb[i];
    if (diff != 0) return diff;
  }
  return 0;
}

List<int> _parseVersion(String v) {
  // 去掉 +build 等后缀，只保留数字点段。
  final core = v.split('+').first.split('-').first;
  final parts = core.split('.');
  final out = <int>[0, 0, 0];
  for (var i = 0; i < parts.length && i < 3; i++) {
    out[i] = int.tryParse(parts[i]) ?? 0;
  }
  return out;
}

/// 升级元数据模型。
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.windowsUrl,
    required this.macosUrl,
    this.notes = '',
    this.publishedAt = '',
  });

  factory UpdateInfo.fromJson(Map<String, dynamic> json) {
    final win = json['windows'] as Map<String, dynamic>?;
    final mac = json['macos'] as Map<String, dynamic>?;
    return UpdateInfo(
      version: (json['version'] as String?) ?? '',
      windowsUrl: (win?['downloadUrl'] as String?) ?? '',
      macosUrl: (mac?['downloadUrl'] as String?) ?? '',
      notes: (json['notes'] as String?) ?? '',
      publishedAt: (json['publishedAt'] as String?) ?? '',
    );
  }

  final String version;
  final String windowsUrl;
  final String macosUrl;
  final String notes;
  final String publishedAt;

  /// 当前平台对应的下载地址。
  String get downloadUrl => Platform.isMacOS ? macosUrl : windowsUrl;

  /// 当前平台安装包的文件扩展名（exe / dmg）。
  String get fileExt => Platform.isMacOS ? 'dmg' : 'exe';
}

enum UpdateStatus { latest, update, downloaded, started, error }

class UpdateResult {
  const UpdateResult({
    required this.status,
    this.info,
    this.message = '',
  });

  final UpdateStatus status;
  final UpdateInfo? info;
  final String message;
}
