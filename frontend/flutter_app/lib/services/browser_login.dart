import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// 浏览器登录流程中可直接展示给用户的错误（文案已面向用户）。
class BrowserLoginException implements Exception {
  const BrowserLoginException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 桌面端浏览器登录的本机回调：临时端口收一次网页端换发的会话。
///
/// 桌面端在本机起一个只收一次的服务，带随机 state 打开网页登录页；网页
/// 登录成功后把为桌面端换发的独立会话 POST 回来。state 配对防止本机其他
/// 进程伪造回传，5 分钟无人回传自动作废。
class BrowserLoginSession {
  BrowserLoginSession._(this._server, this.state) : port = _server.port {
    _subscription = _server.listen(_handle, onError: (_) {});
  }

  final HttpServer _server;
  final String state;
  final int port;
  final Completer<Map<String, dynamic>> _completer = Completer();
  late final StreamSubscription<HttpRequest> _subscription;
  Timer? _timeout;

  static const _timeoutDuration = Duration(minutes: 5);
  static const _loginUrl = 'https://web.leddraw.com/#/login';

  /// 只启动回调服务（测试或自定义打开方式时用）。
  static Future<BrowserLoginSession> bind() async {
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    } catch (_) {
      throw const BrowserLoginException('无法开启本机登录端口，请重试。');
    }
    final state =
        List.generate(32, (_) => Random.secure().nextInt(16).toRadixString(16))
            .join();
    final session = BrowserLoginSession._(server, state);
    session._timeout = Timer(_timeoutDuration, session._expire);
    return session;
  }

  /// 启动回调服务并用系统浏览器打开登录页。
  static Future<BrowserLoginSession> start() async {
    final session = await bind();
    final url =
        '$_loginUrl?desktop=1&port=${session.port}&state=${session.state}';
    try {
      if (Platform.isWindows) {
        await Process.run('rundll32.exe', ['url.dll,FileProtocolHandler', url]);
      } else {
        await Process.run(Platform.isMacOS ? 'open' : 'xdg-open', [url]);
      }
    } catch (_) {
      await session.stop();
      throw const BrowserLoginException('无法打开浏览器，请重试。');
    }
    return session;
  }

  /// 网页端回传的会话（含 user、token、expiresAt）。取消或超时抛 [BrowserLoginException]。
  Future<Map<String, dynamic>> get result => _completer.future;

  /// 关闭回调服务；尚未收到回传时以「已取消」结束等待。
  Future<void> stop() async {
    _timeout?.cancel();
    if (!_completer.isCompleted) {
      _completer.completeError(const BrowserLoginException('登录已取消。'));
    }
    await _server.close(force: true);
    await _subscription.cancel();
  }

  void _expire() {
    if (!_completer.isCompleted) {
      _completer.completeError(const BrowserLoginException('登录超时，请重试。'));
    }
    unawaited(stop());
  }

  Future<void> _handle(HttpRequest request) async {
    Future<void> respond(int status) async {
      request.response.statusCode = status;
      request.response.headers
          .set('Access-Control-Allow-Origin', 'https://web.leddraw.com');
      await request.response.close();
    }

    try {
      final body = await utf8.decoder.bind(request).join();
      final data = jsonDecode(body);
      if (_completer.isCompleted ||
          request.method != 'POST' ||
          request.uri.path != '/callback' ||
          data is! Map<String, dynamic> ||
          data['state'] != state ||
          data['token'] is! String ||
          data['expiresAt'] is! int ||
          data['user'] is! Map<String, dynamic>) {
        return respond(403);
      }
      _timeout?.cancel();
      _completer.complete(data);
      await respond(200);
      await _server.close(force: true);
      await _subscription.cancel();
    } on Object {
      if (!_completer.isCompleted) await respond(400);
    }
  }
}
