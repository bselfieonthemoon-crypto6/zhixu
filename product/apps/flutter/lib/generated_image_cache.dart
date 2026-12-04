part of 'studio_api.dart';

final _galleryFile = RegExp(
  r'^/gallery/([0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12})/(preview|content)$',
);
final _galleryId = RegExp(
  r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
);

class _GeneratedImageCache {
  _GeneratedImageCache(this.api, this.owner)
    : store = GeneratedImageStore(
        sha256.convert(utf8.encode('${api.base}|$owner')).toString(),
      );
  final StudioApi api;
  final String owner;
  final GeneratedImageStore store;
  final _reading = <(String, int?, int), Future<Uint8List>>{};
  final _revision = <String, int>{};
  final _trashed = <String>{}, _purged = <String>{};
  final _active = <String, DateTime>{};
  final _presentOriginals = <String>{};
  int _historyWarmRemaining = 12;
  int _historyWarmBytes = 32 * 1024 * 1024;
  final _warming = <String, Future<void>>{};
  Future<void> _warmTail = Future.value(), _io = Future.value();
  bool get current => identical(api._cache, this);

  // Queue even the cleanup after sign-out behind writes already on the device.
  Future<T> _disk<T>(Future<T> Function() action) {
    final next = _io.then((_) => action());
    _io = next.then<void>((_) {}, onError: (_, _) {});
    return next;
  }

  Future<void> clear() => _disk(store.clear).onError((_, _) {});
  void ensureCurrent() {
    if (!current) throw const ApiFailure(401, 'SESSION_CHANGED', '账户已切换');
  }

  void ensureItem(String id, int version) {
    ensureCurrent();
    if (_purged.contains(id) || (_revision[id] ?? 0) != version) {
      throw const ApiFailure(410, 'IMAGE_REMOVED', '图片状态已变化，请重新打开');
    }
  }

  void observeResponse(String method, String path, Map data) {
    final route = path.split('?').first;
    final items = data['items'];
    if (route == '/task-center' || RegExp(r'^/jobs/[^/]+$').hasMatch(route)) {
      if (items is! List) return;
      final jobs = route == '/task-center' ? items.whereType<Map>() : [data];
      for (final job in jobs) {
        final outputs = job['items'];
        if (outputs is! List) continue;
        for (final item in outputs.whereType<Map>()) {
          observe(item);
          if (item['kind'] == 'image' &&
              item['output'] is Map &&
              (item['status'] == 'settled' ||
                  item['status'] == 'acknowledged') &&
              item['galleryState'] == 'active' &&
              item['id'] is String) {
            warm(item['id']).ignore();
          }
        }
      }
    } else if (route == '/gallery' || route.startsWith('/gallery/')) {
      observe(data);
      if (items is! List) return;
      for (final row in items.whereType<Map>()) {
        observe(row);
        if (method == 'GET' &&
            route == '/gallery' &&
            row['trashed'] == false &&
            row['id'] is String) {
          warmHistory(row['id'], row['bytes']).ignore();
        }
      }
    }
  }

  void observe(Map row) {
    final id = row['id'];
    if (id is! String || !_galleryId.hasMatch(id)) return;
    if (row['galleryState'] == 'purged') {
      invalidate(id, permanent: true).ignore();
    } else if (row['trashed'] == true || row['galleryState'] == 'trashed') {
      invalidate(id).ignore();
    } else if (row['trashed'] == false || row['galleryState'] == 'active') {
      _trashed.remove(id);
      _active[id] = DateTime.now();
    }
  }

  Future<void> invalidate(String id, {bool permanent = false}) async {
    if (!_galleryId.hasMatch(id)) return;
    if (permanent ? !_purged.add(id) : !_trashed.add(id)) return;
    _revision[id] = (_revision[id] ?? 0) + 1;
    _active.remove(id);
    _presentOriginals.remove(id);
    await _disk(() async {
      try {
        if (permanent) await store.write('$id.purged', Uint8List(0));
      } finally {
        await Future.wait([
          store.remove('$id.content'),
          store.remove('$id.preview'),
        ]);
      }
    }).onError((_, _) {});
  }

  Future<Uint8List> bytes(String id, String kind, int? limit) {
    final version = _revision[id] ?? 0, key = '$id.$kind';
    final slot = (key, limit, version);
    return _reading[slot] ??= _read(id, kind, limit, version).whenComplete(() {
      _reading.remove(slot);
    });
  }

  Future<Uint8List> _read(
    String id,
    String kind,
    int? limit,
    int version,
  ) async {
    ensureItem(id, version);
    final key = '$id.$kind';
    Uint8List? cached;
    if (!_trashed.contains(id)) {
      try {
        cached = await _disk(() async {
          if (await store.contains('$id.purged')) {
            _purged.add(id);
            return null;
          }
          final bytes = await store.read(key);
          if (bytes != null && await store.contains('$id.purged')) {
            _purged.add(id);
            return null;
          }
          return bytes;
        });
      } catch (_) {
        // A full or unavailable device cache never prevents viewing the server file.
      }
      ensureItem(id, version);
    }
    if (cached != null) {
      final checked = _active[id];
      // Old workspace references may point to images purged on another device.
      // Validate availability without downloading image bytes a second time.
      if (checked == null ||
          DateTime.now().difference(checked) > const Duration(minutes: 5)) {
        final summary = await api.get('/gallery/$id/summary');
        if (summary is! Map || summary['id'] != id) {
          throw const ApiFailure(404, 'NOT_FOUND', '图片已无法访问');
        }
        ensureItem(id, version);
      }
      if (limit != null && cached.length > limit) {
        throw const ApiFailure(413, 'IMAGE_SIZE', '图片超过读取大小限制');
      }
      return cached;
    }

    final data = await api._download('/gallery/$id/$kind', limit);
    ensureItem(id, version);
    if (!_trashed.contains(id)) {
      _active[id] = DateTime.now();
      await _disk(() async {
        if (!current || _revision[id] != null && _revision[id] != version)
          return;
        if (await store.contains('$id.purged')) {
          _purged.add(id);
          return;
        }
        await store.write(key, data);
        // A purge in another tab or app instance can commit while the write runs.
        if (await store.contains('$id.purged')) {
          _purged.add(id);
          await store.remove(key);
        } else if (kind == 'content') {
          _presentOriginals.add(id);
        }
      }).onError((_, _) {});
      ensureItem(id, version);
    }
    return data;
  }

  Future<void> warm(String id) {
    if (!current ||
        _presentOriginals.contains(id) ||
        !_galleryId.hasMatch(id) ||
        _purged.contains(id) ||
        _trashed.contains(id)) {
      return Future.value();
    }
    final pending = _warming[id];
    if (pending != null) return pending;
    final next = _warmTail
        .then((_) async {
          if (!current || _purged.contains(id) || _trashed.contains(id)) return;
          if (!await _disk(() => store.contains('$id.content'))) {
            await bytes(id, 'content', studioOutputByteLimit);
          }
        })
        .catchError((_) {});
    _warmTail = next;
    return _warming[id] = next.whenComplete(() {
      _warming.remove(id);
    });
  }

  Future<void> warmHistory(String id, Object? length) {
    final bytes = length is int && length > 0 ? length : 2 * 1024 * 1024;
    if (_historyWarmRemaining <= 0 ||
        bytes > _historyWarmBytes ||
        _presentOriginals.contains(id) ||
        _warming.containsKey(id) ||
        _purged.contains(id) ||
        _trashed.contains(id) ||
        !_galleryId.hasMatch(id)) {
      return Future.value();
    }
    _historyWarmRemaining--;
    _historyWarmBytes -= bytes;
    return warm(id);
  }

  Future<void> syncHistory() async {
    final stale = await _disk(store.keys);
    String? cursor;
    final cursors = <String>{};
    do {
      if (!current) return;
      final query = Uri(
        queryParameters: {
          'trashed': 'false',
          'limit': '100',
          if (cursor != null) 'cursor': cursor,
        },
      );
      final response = await api._send('GET', '/gallery?${query.query}');
      if (!current) return;
      final page = jsonDecode(utf8.decode(response.bodyBytes));
      if (page is! Map || page['items'] is! List) return;
      for (final row in (page['items'] as List).whereType<Map>()) {
        if (!current) return;
        observe(row);
        final id = row['id'];
        if (id is! String || !_galleryId.hasMatch(id) || row['trashed'] == true)
          continue;
        final existed = stale.remove('$id.content');
        stale.remove('$id.preview');
        if (existed) {
          _presentOriginals.add(id);
        } else {
          await warmHistory(id, row['bytes']);
        }
      }
      cursor = page['nextCursor'] as String?;
      if (cursor != null && !cursors.add(cursor)) return;
    } while (cursor != null);
    if (!current) return;
    // Bootstrap only from the active gallery. Recycle-bin previews stay transient.
    for (final key in stale.where(
      (k) => k.endsWith('.preview') || k.endsWith('.content'),
    )) {
      if (!current) return;
      await _disk(() => store.remove(key));
    }
  }
}
