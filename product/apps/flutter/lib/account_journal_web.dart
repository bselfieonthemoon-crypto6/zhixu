import 'dart:convert';
import 'dart:js_interop';

@JS('navigator.locks')
external _Locks? get _locks;
extension type _Locks(JSObject _) implements JSObject {
  external JSPromise<JSAny?> request(
    String name,
    JSObject options,
    JSFunction callback,
  );
}
@JS('localStorage')
external _Storage get _local;
@JS('sessionStorage')
external _Storage get _session;
extension type _Storage(JSObject _) implements JSObject {
  external String? getItem(String key);
  external void setItem(String key, String value);
}

Future<T> withAccountLock<T>(String name, Future<T> Function() work) async {
  final locks = _locks;
  if (locks == null) throw StateError('财务操作需要支持 Web Locks 的安全浏览器环境');
  late T result;
  Object? error;
  StackTrace? stack;
  Future<JSAny?> enter(JSAny? lock) async {
    try {
      if (lock == null) throw StateError('另一个标签页正在处理此账户的请求，请稍后核对状态');
      result = await work();
    } catch (e, s) {
      error = e;
      stack = s;
    }
    return null;
  }

  await locks
      .request(
        name,
        {'mode': 'exclusive', 'ifAvailable': true}.jsify() as JSObject,
        ((JSAny? lock) => enter(lock).toJS).toJS,
      )
      .toDart;
  if (error != null) Error.throwWithStackTrace(error!, stack!);
  return result;
}

List<Map<String, dynamic>> legacyAdminIntents(String scope) {
  final result = <Map<String, dynamic>>[];
  for (final storage in [_local, _session]) {
    final raw = storage.getItem(scope);
    if (raw == null) continue;
    for (final row in jsonDecode(raw) as List) {
      result.add({
        'key': row['key'],
        'path': '/admin${row['path']}',
        'body': row['body'],
      });
    }
  }
  return result;
}

void forgetLegacyIntent(String scope, String key) {
  for (final storage in [_local, _session]) {
    final raw = storage.getItem(scope);
    if (raw == null) continue;
    final list = jsonDecode(raw) as List;
    list.removeWhere((i) => i['key'] == key);
    storage.setItem(scope, jsonEncode(list));
  }
}
