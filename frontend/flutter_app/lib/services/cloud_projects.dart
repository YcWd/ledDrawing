import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'mac_session_file.dart';

class CloudError implements Exception {
  const CloudError(this.status, this.code);
  final int status;
  final String code;
}

enum ProjectKind { drawing, video }

enum PassRecordType { drawing, video, quote }

typedef PassAccess = ({
  int balance,
  bool canClaimGift,
  int remainingMilliseconds,
});

class CloudProject {
  const CloudProject(
    this.id,
    this.name,
    this.formatVersion,
    this.fileVersion, {
    this.kind = ProjectKind.drawing,
    this.updatedAt,
  });
  factory CloudProject.fromJson(Map<String, dynamic> data) => CloudProject(
    data['id'] as String,
    data['name'] as String,
    data['formatVersion'] as int,
    data['fileVersion'] as int,
    kind: ProjectKind.values.byName(data['kind'] as String? ?? 'drawing'),
    updatedAt: data['updatedAt'] as int?,
  );

  final String id;
  final String name;
  final int formatVersion;
  final int fileVersion;
  final ProjectKind kind;
  final int? updatedAt;

  static String newId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}

enum AccountSmsPurpose {
  bind('me/recovery-phone/sms', 'me/recovery-phone'),
  reset('auth/password-reset/sms', 'auth/password-reset'),
  login('auth/login/sms', 'auth/login/sms/verify');

  const AccountSmsPurpose(this.sendPath, this.verifyPath);

  final String sendPath;
  final String verifyPath;
}

class CloudProjects {
  CloudProjects({Uri? base, FlutterSecureStorage? storage})
    : _base = base ?? Uri.parse('https://leddraw.com/api/v1/'),
      _storage = storage ?? const FlutterSecureStorage(),
      _macSession = storage == null && Platform.isMacOS
          ? const MacSessionFile()
          : null;

  static const _sessionKey = 'led-drawing.cloud.session.v1';
  static const maxFileBytes = 8 * 1024 * 1024;
  final Uri _base;
  final FlutterSecureStorage _storage;
  final MacSessionFile? _macSession;
  String? _token;
  int _expiry = 0;
  String? username;
  final _owner = ValueNotifier<String?>(null);
  ValueListenable<String?> get owner => _owner;
  String? get userId => _owner.value;
  set userId(String? value) => _owner.value = value;
  Future<void>? _restoreRequest;
  Future<void>? _refreshRequest;
  bool _atAbsoluteExpiry = false;
  String? phone;
  String? recoveryPhone;
  String? nickname;
  Uint8List? avatar;

  Future<({Uint8List bytes, Map<String, String> headers})> _request(
    String path, {
    String method = 'GET',
    List<int>? body,
    Map<String, String> headers = const {},
    bool authenticated = true,
    String? expectedOwner,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      return await (() async {
        final request = await client.openUrl(method, _base.resolve(path));
        request.followRedirects = false;
        if (authenticated) {
          if (expectedOwner != null && expectedOwner != userId) {
            throw const CloudError(409, 'PASS_ACCOUNT_CHANGED');
          }
          final token = _token;
          if (token == null) throw const CloudError(401, 'UNAUTHENTICATED');
          request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        }
        headers.forEach(request.headers.set);
        if (body != null) {
          request.contentLength = body.length;
          request.add(body);
        }
        final response = await request.close();
        final buffer = BytesBuilder(copy: false);
        await for (final chunk in response) {
          if (buffer.length + chunk.length > maxFileBytes) {
            throw const CloudError(413, 'PROJECT_TOO_LARGE');
          }
          buffer.add(chunk);
        }
        final bytes = buffer.takeBytes();
        if (expectedOwner != null && expectedOwner != userId) {
          throw const CloudError(409, 'PASS_ACCOUNT_CHANGED');
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          String code = 'REQUEST_FAILED';
          try {
            code = _json(bytes)['error']['code'] as String;
          } on Object {
            // An upstream error can have a non-JSON body.
          }
          throw CloudError(response.statusCode, code);
        }
        final responseHeaders = <String, String>{};
        response.headers.forEach(
          (name, values) => responseHeaders[name] = values.join(','),
        );
        return (bytes: bytes, headers: responseHeaders);
      })().timeout(const Duration(seconds: 25));
    } finally {
      client.close(force: true);
    }
  }

  static Map<String, dynamic> _json(List<int> body) =>
      jsonDecode(utf8.decode(body)) as Map<String, dynamic>;

  void _setUser(Map<String, dynamic> data) {
    username = data['username'] as String;
    phone = data['phone'] as String?;
    recoveryPhone = data['recoveryPhone'] as String?;
    nickname = data['nickname'] as String?;
    final encoded = data['avatar'] as String?;
    if (encoded == null) {
      avatar = null;
    } else {
      try {
        avatar = base64Decode(encoded);
      } on FormatException {
        avatar = null;
      }
    }
    userId = data['id'] as String;
  }

  Future<void> _persistSession(String token, int expiry) {
    final value = jsonEncode([token, expiry]);
    return _macSession?.write(value) ??
        _storage.write(key: _sessionKey, value: value);
  }

  Future<void> _acceptSession(Map<String, dynamic> data) async {
    final token = data['token'] as String;
    final expiry = data['expiresAt'] as int;
    await _persistSession(token, expiry);
    _token = token;
    _expiry = expiry;
    _atAbsoluteExpiry = false;
  }

  Future<void> restore() => _restoreRequest ??= _restore().whenComplete(() {
    _restoreRequest = null;
  });

  Future<void> _restore() async {
    if (userId != null) return;
    final encoded =
        await (_macSession?.read() ?? _storage.read(key: _sessionKey));
    if (encoded == null) return;
    final data = jsonDecode(encoded) as List<dynamic>;
    _token = data[0] as String;
    _expiry = data[1] as int;
    _atAbsoluteExpiry = false;
    try {
      await _refreshIfNeeded();
      _setUser(
        _json((await _request('me')).bytes)['user'] as Map<String, dynamic>,
      );
    } on CloudError catch (error) {
      if (error.status != 401) rethrow;
      await _clearSession();
    }
  }

  Future<void> authenticate(
    String username,
    String password, {
    required bool register,
  }) async {
    final data = await _accountPost(register ? 'auth/register' : 'auth/login', {
      'username': username,
      'password': password,
    }, authenticated: false);
    await _startSession(data);
  }

  /// 浏览器登录：网页端换发的独立会话（{user, token, expiresAt}），直接进入登录态。
  Future<void> acceptBrowserSession(Map<String, dynamic> data) =>
      _startSession(data);

  Future<void> _startSession(Map<String, dynamic> data) async {
    await _acceptSession(data);
    _setUser(data['user'] as Map<String, dynamic>);
  }

  Future<void> _clearSession() async {
    try {
      await (_macSession?.delete() ?? _storage.delete(key: _sessionKey));
    } finally {
      _token = null;
      _expiry = 0;
      _atAbsoluteExpiry = false;
      username = null;
      phone = null;
      recoveryPhone = null;
      nickname = null;
      avatar = null;
      userId = null;
    }
  }

  Future<void> signOut() async {
    try {
      await _request('auth/logout', method: 'POST');
    } on CloudError catch (error) {
      if (error.status != 401) rethrow;
    } finally {
      await _clearSession();
    }
  }

  Future<void> _refreshIfNeeded() async {
    if (_refreshRequest case final pending?) return pending;
    final remaining = _expiry - DateTime.now().millisecondsSinceEpoch;
    if (remaining <= 0) throw const CloudError(401, 'UNAUTHENTICATED');
    if (_atAbsoluteExpiry ||
        remaining > const Duration(minutes: 5).inMilliseconds) {
      return;
    }
    await (_refreshRequest = _renewSession().whenComplete(() {
      _refreshRequest = null;
    }));
  }

  Future<void> _renewSession() async {
    final previousToken = _token;
    final previousExpiry = _expiry;
    final data = _json((await _request('auth/refresh', method: 'POST')).bytes);
    if (_token != previousToken) return;

    final token = data['token'] as String;
    final expiry = data['expiresAt'] as int;
    // The server has already invalidated the previous token.
    _token = token;
    _expiry = expiry;
    _atAbsoluteExpiry = expiry <= previousExpiry;
    try {
      await _persistSession(token, expiry);
    } on PlatformException {
      // The rotated token remains usable in memory.
    } on FileSystemException {
      // The rotated token remains usable in memory.
    }
  }

  Future<T> _withSession<T>(Future<T> Function() operation) async {
    try {
      await _refreshIfNeeded();
      return await operation();
    } on CloudError catch (error) {
      if (error.status == 401) await _clearSession();
      rethrow;
    }
  }

  Future<void> updateNickname(String value) =>
      _updateProfile({'nickname': value});

  Future<void> updatePhone(String? value) => _updateProfile({'phone': value});

  Future<void> updateAvatar(Uint8List bytes) =>
      _updateProfile({'avatar': base64Encode(bytes)});

  Future<void> _updateProfile(Map<String, dynamic> fields) =>
      _withSession(() async {
        final response = await _request(
          'me/profile',
          method: 'PATCH',
          body: utf8.encode(jsonEncode(fields)),
          headers: {'Content-Type': 'application/json'},
        );
        _setUser(_json(response.bytes)['user'] as Map<String, dynamic>);
      });

  Future<Map<String, dynamic>> _accountPost(
    String path,
    Map<String, String> fields, {
    required bool authenticated,
  }) async {
    final response = await _request(
      path,
      method: 'POST',
      body: utf8.encode(jsonEncode(fields)),
      headers: {'Content-Type': 'application/json'},
      authenticated: authenticated,
    );
    return _json(response.bytes);
  }

  Future<String> sendAccountSms(
    Map<String, String> fields, {
    required AccountSmsPurpose purpose,
  }) async {
    final bind = purpose == AccountSmsPurpose.bind;
    Future<Map<String, dynamic>> send() =>
        _accountPost(purpose.sendPath, fields, authenticated: bind);
    final result = bind ? await _withSession(send) : await send();
    return result['challengeId'] as String;
  }

  Future<void> completeAccountSms(
    Map<String, String> fields, {
    required AccountSmsPurpose purpose,
  }) async {
    if (purpose != AccountSmsPurpose.bind) {
      final data = await _accountPost(
        purpose.verifyPath,
        fields,
        authenticated: false,
      );
      if (purpose == AccountSmsPurpose.login) await _startSession(data);
      return;
    }
    await _withSession(() async {
      final result = await _accountPost(
        purpose.verifyPath,
        fields,
        authenticated: true,
      );
      recoveryPhone = result['recoveryPhone'] as String;
    });
  }

  Future<void> changePassword(String currentPassword, String newPassword) =>
      _withSession(() async {
        await _request(
          'me/password',
          method: 'POST',
          body: utf8.encode(
            jsonEncode({
              'currentPassword': currentPassword,
              'newPassword': newPassword,
            }),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      });

  Future<({List<CloudProject> projects, String? nextCursor})> list({
    String? after,
    ProjectKind? kind,
  }) => _withSession(() async {
    final query = Uri(
      path: kind == ProjectKind.video ? 'projects/video' : 'projects',
      queryParameters: {
        if (after != null) 'after': after,
        if (kind == ProjectKind.drawing) 'kind': ProjectKind.drawing.name,
      },
    );
    final data = _json((await _request(query.toString())).bytes);
    return (
      projects: (data['projects'] as List)
          .cast<Map<String, dynamic>>()
          .map(CloudProject.fromJson)
          .toList(),
      nextCursor: data['nextCursor'] as String?,
    );
  });

  Future<({CloudProject project, Uint8List bytes})> open(
    String id, {
    ProjectKind kind = ProjectKind.drawing,
  }) => _withSession(() async {
    final path = kind == ProjectKind.video ? 'projects/video' : 'projects';
    final result = await _request('$path/${Uri.encodeComponent(id)}');
    final h = result.headers;
    return (
      project: CloudProject(
        id,
        Uri.decodeComponent(h['x-project-name']!),
        int.parse(h['x-project-format']!),
        int.parse(h['x-project-file-version']!),
        kind: ProjectKind.values.byName(h['x-project-kind'] ?? 'drawing'),
        updatedAt: int.tryParse(h['x-project-updated-at'] ?? ''),
      ),
      bytes: result.bytes,
    );
  });

  Future<CloudProject> save(CloudProject draft, Uint8List bytes) {
    final owner = userId;
    return _withSession(() async {
      if (owner == null || owner != userId) {
        throw const CloudError(409, 'PROJECT_ACCOUNT_CHANGED');
      }
      if (bytes.length > maxFileBytes) {
        throw const CloudError(413, 'PROJECT_TOO_LARGE');
      }
      final path = draft.kind == ProjectKind.video
          ? 'projects/video'
          : 'projects';
      final result = await _request(
        '$path/${Uri.encodeComponent(draft.id)}',
        method: 'PUT',
        headers: {
          'Content-Type': 'application/octet-stream',
          'X-Project-Name': Uri.encodeComponent(draft.name),
          'X-Project-Format': '${draft.formatVersion}',
          'X-Project-Base-Version': '${draft.fileVersion}',
        },
        body: bytes,
      );
      return CloudProject.fromJson(
        _json(result.bytes)['project'] as Map<String, dynamic>,
      );
    });
  }

  static const quoteChannel = String.fromEnvironment(
    'QUOTE_CHANNEL',
    defaultValue: 'production',
  );

  Future<Map<String, dynamic>> quoteJson(
    String path, {
    Map<String, String> query = const {},
    Map<String, dynamic>? body,
    String? idempotencyKey,
    bool useSession = false,
    bool requireSession = false,
  }) async {
    final uri = Uri(
      path: 'quote/$path',
      queryParameters: {...query, 'channel': quoteChannel},
    );
    final authorized = requireSession || (useSession && _token != null);
    Future<Map<String, dynamic>> load() async => _json(
      (await _request(
        uri.toString(),
        method: body == null ? 'GET' : 'POST',
        body: body == null ? null : utf8.encode(jsonEncode(body)),
        headers: {
          if (body != null) 'Content-Type': 'application/json',
          if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
        },
        authenticated: authorized,
      )).bytes,
    );
    return authorized ? _withSession(load) : load();
  }

  Future<Map<String, dynamic>> personalQuoteCatalog(
    String owner, {
    Map<String, dynamic>? catalog,
    int? revision,
  }) => _withSession(() async {
    if (owner != userId) {
      throw const CloudError(409, 'CUSTOM_CATALOG_ACCOUNT_CHANGED');
    }
    final response = await _request(
      'quote/personal-catalog',
      method: catalog == null ? 'GET' : 'PUT',
      headers: {if (catalog != null) 'Content-Type': 'application/json'},
      body: catalog == null
          ? null
          : utf8.encode(jsonEncode({'revision': revision, 'catalog': catalog})),
    );
    return _json(response.bytes);
  });

  PassAccess _passAccess(Map<String, dynamic> data) {
    final window = data['window'] as Map<String, dynamic>?;
    return (
      balance: data['balance'] as int,
      canClaimGift: data['gift'] != null,
      remainingMilliseconds: window?['active'] == true
          ? (window!['expiresAt'] as int) - (data['serverTime'] as int)
          : 0,
    );
  }

  Future<T> _withExportOwner<T>(Future<T> Function(String owner) operation) {
    final owner = userId;
    if (owner == null) {
      return Future.error(const CloudError(401, 'UNAUTHENTICATED'));
    }
    return _withSession(() => operation(owner));
  }

  Future<PassAccess> passAccess(
    PassRecordType type,
    String id, {
    String? sourceProjectId,
  }) => _withExportOwner((owner) async {
    final uri = Uri(
      pathSegments: ['pass', 'records', type.name, id],
      queryParameters: sourceProjectId == null
          ? null
          : {'source': sourceProjectId},
    );
    final response = await _request(uri.toString(), expectedOwner: owner);
    return _passAccess(_json(response.bytes));
  });

  Future<PassAccess> activatePass(
    PassRecordType type,
    String id, {
    required String requestKey,
    required bool allowCharge,
    String? sourceProjectId,
  }) => _withExportOwner((owner) async {
    final uri = Uri(
      pathSegments: ['pass', 'records', type.name, id, 'activate'],
    );
    final result = await _request(
      uri.toString(),
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      expectedOwner: owner,
      body: utf8.encode(
        jsonEncode({
          'requestKey': requestKey,
          'allowCharge': allowCharge,
          'sourceProjectId': ?sourceProjectId,
        }),
      ),
    );
    return _passAccess(_json(result.bytes));
  });

  Future<Uint8List> exportQuote(String id) => _withExportOwner(
    (owner) async => (await _request(
      'quote/quotes/${Uri.encodeComponent(id)}/export?format=xlsx',
      headers: {'X-LED-Client': 'desktop'},
      expectedOwner: owner,
    )).bytes,
  );
}
