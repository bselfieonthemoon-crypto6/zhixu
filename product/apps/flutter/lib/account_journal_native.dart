final _running = <String>{};
Future<T> withAccountLock<T>(String name, Future<T> Function() work) async {
  if (!_running.add(name)) throw StateError('另一个请求正在处理中，请稍后核对状态');
  try {
    return await work();
  } finally {
    _running.remove(name);
  }
}

List<Map<String, dynamic>> legacyAdminIntents(String scope) => [];
void forgetLegacyIntent(String scope, String key) {}
