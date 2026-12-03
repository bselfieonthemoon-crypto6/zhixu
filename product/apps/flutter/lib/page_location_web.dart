import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

// The shell owns the hash. Let modal routes continue to use Flutter's Navigator.
void configureStudioPages() {
  ui_web.urlStrategy = null;
}

@JS('history')
external _History get _history;
extension type _History(JSObject _) implements JSObject {
  external JSAny? get state;
  external void back();
  external void pushState(JSAny? state, String title, String url);
  external void replaceState(JSAny? state, String title, String url);
}
@JS('window.addEventListener')
external void _add(String event, JSFunction listener);
@JS('window.removeEventListener')
external void _remove(String event, JSFunction listener);
void publishStudioPage(String page, {bool replace = false}) {
  if (Uri.base.fragment == page) return;
  if (replace) {
    _history.replaceState(_history.state, '', '#$page');
  } else {
    _history.pushState(Uri.base.fragment.toJS, '', '#$page');
  }
}

void returnToStudioPage(String page) {
  final previous = _history.state;
  if (previous != null &&
      previous.isA<JSString>() &&
      (previous as JSString).toDart == page) {
    _history.back();
  } else {
    _history.replaceState(null, '', '#$page');
  }
}

void Function() watchStudioPage(void Function(String) change) {
  final handler = ((JSAny? _) => change(Uri.base.fragment)).toJS;
  _add('popstate', handler);
  _add('hashchange', handler);
  return () {
    _remove('popstate', handler);
    _remove('hashchange', handler);
  };
}

void clearStudioInvite() {
  final location = Uri.base;
  if (!location.queryParameters.containsKey('ref') &&
      !location.queryParameters.containsKey('src'))
    return;
  final query = Map<String, List<String>>.from(location.queryParametersAll)
    ..remove('ref')
    ..remove('src');
  final target = location.replace(queryParameters: query);
  _history.replaceState(_history.state, '', target.toString());
}
