import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'generated_image_store_native.dart'
    if (dart.library.js_interop) 'generated_image_store_web.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'image_input.dart' show studioOutputByteLimit;
import 'transport_native.dart'
    if (dart.library.js_interop) 'transport_browser.dart';

part 'generated_image_cache.dart';

class PickedFileData {
  final String name;
  final Uint8List bytes;
  final String mime;
  final String? galleryId, preserveDetails;
  const PickedFileData(
    this.name,
    this.bytes,
    this.mime, {
    this.galleryId,
    this.preserveDetails,
  });
}

class ApiFailure implements Exception {
  final int status;
  final String code, message;
  final int? retryAfterSeconds;
  const ApiFailure(
    this.status,
    this.code,
    this.message, {
    this.retryAfterSeconds,
  });
  @override
  String toString() => message;
}

class StudioApi {
  final bool admin;
  final Uri base;
  final http.Client _client;
  final _storage = const FlutterSecureStorage();
  String _access = '', _refresh = '', _csrf = '';
  int _epoch = 0;
  final _issuedOwners = <String, String>{};
  _GeneratedImageCache? _cache;
  Future<void> _historyCache = Future.value();
  Future<void> get historyCacheReady => _historyCache;
  Future<void> precacheGalleryImage(String itemId) =>
      _cache?.warm(itemId.toLowerCase()) ?? Future.value();
  int _downloads = 0;
  final _waiting = Queue<Completer<void>>();
  Future<bool>? _pendingRefresh;
  VoidCallback? onExpired;
  Future<bool> Function()? onLoginRequired;
  bool get signedIn => _access.isNotEmpty;
  String? get workspaceScope {
    final owner = _cache?.owner;
    return owner == null
        ? null
        : sha256.convert(utf8.encode('$base|$owner')).toString();
  }

  bool _publicAuth(String path, Object? body) {
    final route = path.split('?').first;
    if (route == '/auth/phone-code') {
      return body is Map &&
          const {'reset', 'register'}.contains(body['purpose']);
    }
    return const {
      '/auth/login',
      '/auth/register',
      '/auth/refresh',
      '/auth/password-reset/phone',
      '/auth/email-options',
      '/auth/password-reset/request',
      '/auth/password-reset/confirm',
    }.contains(route);
  }

  bool _protects(String path, Object? body) =>
      !admin &&
      !_publicAuth(path, body) &&
      !path.startsWith('/public/style-reviews/') &&
      !path.startsWith('/catalog') &&
      path != '/support/contact' &&
      path.split('?').first != '/support/contact/qr' &&
      path != '/health';
  StudioApi({this.admin = false, Uri? endpoint, http.Client? client})
    : base = endpoint ?? _endpoint(),
      _client = client ?? createClient();
  static Uri _endpoint() {
    const configured = String.fromEnvironment('ZHIXU_API_BASE');
    final value = configured.isNotEmpty
        ? configured
        : kIsWeb
        ? '${Uri.base.origin}/api/v1'
        : kDebugMode
        ? 'http://127.0.0.1:4180/api/v1'
        : '';
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        !(uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                [
                  'localhost',
                  '127.0.0.1',
                  '10.0.2.2',
                  '::1',
                ].contains(uri.host)))) {
      throw StateError('请通过 ZHIXU_API_BASE 配置应用的 HTTPS API 地址');
    }
    return uri;
  }

  Uri _url(String path) {
    if (!path.startsWith('/') ||
        path.startsWith('//') ||
        path.contains('\\') ||
        path.contains('#')) {
      throw ArgumentError('无效的 API 路径');
    }
    return Uri.parse('${base.toString().replaceFirst(RegExp(r"/$"), "")}$path');
  }

  String get _tokenKey => 'zhixu.refresh.${base.origin}${base.path}';
  Future<void> setTokens(String access, [String? refresh]) async {
    final owner = _issuedOwners.remove(access);
    final previous = _cache;
    if (!admin && previous?.owner != owner) {
      _epoch++;
      _pendingRefresh = null;
      _cache = owner == null ? null : _GeneratedImageCache(this, owner);
    }
    final cleanup = previous != null && !identical(previous, _cache)
        ? previous.clear()
        : null;
    _access = access;
    if (_cache != null && !identical(previous, _cache)) {
      _historyCache = _cache!.syncHistory().catchError((_) {});
    }
    if (refresh != null && !admin && !kIsWeb) {
      _refresh = refresh;
      await _storage.write(key: _tokenKey, value: refresh);
    }
    await cleanup;
  }

  Future<void> clear() async {
    _epoch++;
    _pendingRefresh = null;
    _access = '';
    _csrf = '';
    _refresh = '';
    _issuedOwners.clear();
    final previous = _cache;
    _cache = null;
    final cleanup = previous?.clear();
    if (!kIsWeb && !admin) await _storage.delete(key: _tokenKey);
    await cleanup;
  }

  Future<bool> restore() async {
    if (!kIsWeb) _refresh = await _storage.read(key: _tokenKey) ?? '';
    if (!kIsWeb && _refresh.isEmpty) return false;
    return _renew();
  }

  Future<bool> _renew() async {
    final pending = _pendingRefresh;
    if (pending != null) return pending;
    final next = _renewOnce(_epoch);
    _pendingRefresh = next;
    try {
      return await next;
    } finally {
      if (identical(next, _pendingRefresh)) _pendingRefresh = null;
    }
  }

  Future<void> _expire(int epoch) async {
    if (epoch != _epoch) return;
    final notify = signedIn;
    await clear();
    if (notify && _epoch == epoch + 1 && !signedIn) onExpired?.call();
  }

  Future<bool> _renewOnce(int epoch) async {
    try {
      final json = await request(
        'POST',
        '/auth/refresh',
        body: {if (!kIsWeb) 'refreshToken': _refresh},
      );
      if (epoch != _epoch) return false;
      final previousOwner = _cache?.owner;
      if (previousOwner != null && json['user']?['id'] != previousOwner) {
        // Another tab may have replaced the shared refresh cookie.
        await _expire(epoch);
        return false;
      }
      await setTokens(
        json['accessToken'] as String,
        json['refreshToken'] as String?,
      );
      return true;
    } on ApiFailure catch (e) {
      if (e.status != 401 && e.status != 403) rethrow;
      await _expire(epoch);
      return false;
    }
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
    int? maxBytes,
  }) async {
    final uri = _url(path);
    Future<http.Response> send() async {
      final r = http.Request(method, uri)
        ..headers.addAll({
          if (!admin && _access.isNotEmpty) 'Authorization': 'Bearer $_access',
          if (admin && _csrf.isNotEmpty && method != 'GET')
            'X-CSRF-Token': _csrf,
          ...headers,
        });
      if (body is Uint8List) {
        r.bodyBytes = body;
      } else if (body != null) {
        r.headers['Content-Type'] = 'application/json';
        r.bodyBytes = utf8.encode(jsonEncode(body));
      }
      r.followRedirects = false;
      final response = await _client
          .send(r)
          .timeout(const Duration(seconds: 90));
      if (maxBytes == null)
        return http.Response.fromStream(
          response,
        ).timeout(const Duration(minutes: 3));
      const tooLarge = ApiFailure(413, 'IMAGE_SIZE', '图片超过读取大小限制');
      if ((response.contentLength ?? 0) > maxBytes) {
        await response.stream.listen(null).cancel();
        throw tooLarge;
      }
      final bodyBytes = BytesBuilder(copy: false),
          ready = Completer<Uint8List>();
      late StreamSubscription<List<int>> stream;
      stream = response.stream.listen(
        (chunk) {
          if (ready.isCompleted) return;
          if (bodyBytes.length + chunk.length > maxBytes) {
            ready.completeError(tooLarge);
            unawaited(stream.cancel());
          } else {
            bodyBytes.add(chunk);
          }
        },
        onError: (Object e, StackTrace stack) {
          if (!ready.isCompleted) ready.completeError(e, stack);
        },
        onDone: () {
          if (!ready.isCompleted) ready.complete(bodyBytes.takeBytes());
        },
        cancelOnError: true,
      );
      final received = await ready.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () {
          unawaited(stream.cancel());
          throw TimeoutException('图片读取超时');
        },
      );
      return http.Response.bytes(
        received,
        response.statusCode,
        headers: response.headers,
      );
    }

    if (_protects(path, body) &&
        !signedIn &&
        onLoginRequired != null &&
        !await onLoginRequired!()) {
      throw const ApiFailure(401, 'SIGN_IN', '请登录后继续');
    }
    final previous = _access;
    final startedEpoch = _epoch;
    void ensureSameSession() {
      if (startedEpoch != _epoch)
        throw const ApiFailure(401, 'SESSION_CHANGED', '账户已切换');
    }

    var response = await send();
    ensureSameSession();
    if (response.statusCode == 401 &&
        !admin &&
        previous.isNotEmpty &&
        !_publicAuth(path, body)) {
      if ((_access.isNotEmpty && previous != _access) || await _renew()) {
        ensureSameSession();
        response = await send();
        ensureSameSession();
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      dynamic error;
      try {
        error = jsonDecode(utf8.decode(response.bodyBytes))['error'];
      } catch (_) {}
      if (admin &&
          response.statusCode == 401 &&
          error is Map &&
          error['code'] == 'ADMIN_UNAUTHORIZED')
        onExpired?.call();
      throw ApiFailure(
        response.statusCode,
        error is Map ? error['code']?.toString() ?? 'HTTP_ERROR' : 'HTTP_ERROR',
        error is Map
            ? error['message']?.toString() ?? '请求失败'
            : '服务请求失败（${response.statusCode}）',
        retryAfterSeconds: int.tryParse(
          (error is Map ? error['retryAfterSeconds'] : null)?.toString() ??
              response.headers['retry-after'] ??
              '',
        ),
      );
    }
    return response;
  }

  Future<dynamic> request(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
  }) async {
    final r = await _send(method, path, body: body, headers: headers);
    if (method == 'POST' &&
        path == '/gallery/purge' &&
        body is Map &&
        body['itemIds'] is List) {
      for (final id in (body['itemIds'] as List).whereType<String>()) {
        await _cache?.invalidate(id.toLowerCase(), permanent: true);
      }
    }
    if (r.bodyBytes.isEmpty) return null;
    final data = jsonDecode(utf8.decode(r.bodyBytes));
    if (!admin &&
        method == 'POST' &&
        (path == '/auth/login' || path == '/auth/refresh') &&
        data is Map) {
      final user = data['user'], token = data['accessToken'];
      if (user is Map && user['id'] is String && token is String)
        _issuedOwners[token] = user['id'];
    }
    if (data is Map) _cache?.observeResponse(method, path, data);
    if (admin && data is Map && data['csrfToken'] is String)
      _csrf = data['csrfToken'];
    return data;
  }

  Future<dynamic> get(String path) => request('GET', path);
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, String> headers = const {},
  ]) => request('POST', path, body: body, headers: headers);
  Future<dynamic> patch(String path, [Object? body]) =>
      request('PATCH', path, body: body);
  Future<dynamic> put(String path, [Object? body]) =>
      request('PUT', path, body: body);
  Future<dynamic> delete(String path, [Object? body]) =>
      request('DELETE', path, body: body);
  Future<Uint8List> bytes(String path, {int? maxBytes}) async {
    final file = _galleryFile.firstMatch(path), cache = _cache;
    if (file != null) maxBytes ??= studioOutputByteLimit;
    if (file == null || cache == null || !signedIn)
      return _download(path, maxBytes);
    try {
      return await cache.bytes(file[1]!.toLowerCase(), file[2]!, maxBytes);
    } on ApiFailure catch (e) {
      if (e.status == 404 && identical(cache, _cache))
        await cache.invalidate(file[1]!.toLowerCase(), permanent: true);
      rethrow;
    }
  }

  // Published covers are immutable and the API caps each image at 1 MiB.
  static const _maxRecentCovers = 8;
  final _recentCovers = <String, Uint8List>{};
  final _loadingCovers = <String, Future<Uint8List>>{};

  Future<Uint8List> toolCover(String digest) async {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(digest))
      throw const FormatException('图片版本无效');
    final recent = _recentCovers.remove(digest);
    if (recent != null) {
      _recentCovers[digest] = recent;
      return recent;
    }
    return _loadingCovers.putIfAbsent(digest, () async {
      try {
        final data = (await _readToolCover(digest)).asUnmodifiableView();
        if (_recentCovers.length >= _maxRecentCovers) {
          _recentCovers.remove(_recentCovers.keys.first);
        }
        _recentCovers[digest] = data;
        return data;
      } finally {
        _loadingCovers.remove(digest);
      }
    });
  }

  Future<Uint8List> _readToolCover(String digest) async {
    final store = GeneratedImageStore('tool-covers-v1');
    final cached = await store.read(digest).catchError((_) => null);
    if (cached != null && sha256.convert(cached).toString() == digest)
      return cached;
    final data = await bytes(
      '/catalog/tool-covers/$digest',
      maxBytes: 1024 * 1024,
    );
    if (sha256.convert(data).toString() != digest)
      throw const FormatException('示例图不完整');
    await store.write(digest, data).catchError((_) {});
    return data;
  }

  Future<Uint8List> _download(String path, int? maxBytes) async {
    final epoch = _epoch;
    if (_downloads >= 3) {
      final turn = Completer<void>();
      _waiting.addLast(turn);
      await turn.future;
    } else {
      _downloads++;
    }
    try {
      if (epoch != _epoch)
        throw const ApiFailure(401, 'SESSION_CHANGED', '账户已切换');
      final response = await _send('GET', path, maxBytes: maxBytes);
      if (epoch != _epoch)
        throw const ApiFailure(401, 'SESSION_CHANGED', '账户已切换');
      return response.bodyBytes;
    } finally {
      if (_waiting.isEmpty) {
        _downloads--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  Future<dynamic> putBytes(
    String path,
    Uint8List bytes, {
    required String mime,
    Map<String, String> headers = const {},
  }) async {
    final r = await _send(
      'PUT',
      path,
      body: bytes,
      headers: {'Content-Type': mime, ...headers},
    );
    return r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
  }

  void close() {
    _epoch++;
    _cache = null;
    _client.close();
  }
}
