import 'package:material_ui/material_ui.dart';
import 'admin.dart';
import 'admin_console.dart';
import 'page_location_native.dart'
    if (dart.library.js_interop) 'page_location_web.dart';
import 'studio_api.dart';

void main() {
  configureStudioPages();
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      title: '织序 · 管理控制台',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: consoleTheme(),
      home: AdminApp(api: StudioApi(admin: true)),
    ),
  );
}
