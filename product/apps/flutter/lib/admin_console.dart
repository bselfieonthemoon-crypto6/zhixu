import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

const consoleGreen = Color(0xff0b6a58);
const consoleInk = Color(0xff182d2a);
const consoleMuted = Color(0xff526961);
const consoleLine = Color(0xffd9e3de);
const consoleCanvas = Color(0xfff4f7f6);
const consoleNav = Color(0xff112e2a);

ThemeData consoleTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: consoleGreen).copyWith(
    primary: consoleGreen,
    onPrimary: Colors.white,
    primaryContainer: const Color(0xffd8f4e7),
    secondary: consoleGreen,
    secondaryContainer: const Color(0xffdef2eb),
    onSecondaryContainer: consoleInk,
    surface: Colors.white,
    onSurface: consoleInk,
    onSurfaceVariant: consoleMuted,
    surfaceContainerHighest: const Color(0xffe9efec),
    outlineVariant: consoleLine,
    surfaceTint: Colors.transparent,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: const BorderSide(color: consoleLine),
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: kIsWeb ? 'Studio Sans' : null,
    colorScheme: scheme,
    scaffoldBackgroundColor: consoleCanvas,
    dividerTheme: const DividerThemeData(
      color: consoleLine,
      thickness: 1,
      space: 1,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        minimumSize: const Size(72, 42),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        side: const BorderSide(color: consoleLine),
        minimumSize: const Size(72, 42),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: shape),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(
        borderSide: const BorderSide(color: consoleGreen, width: 1.5),
      ),
    ),
  );
}

class ConsoleBrand extends StatelessWidget {
  const ConsoleBrand({super.key, this.dark = false});
  final bool dark;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: dark ? const Color(0xffa7efc7) : consoleGreen,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          Icons.layers_rounded,
          size: 23,
          color: dark ? consoleNav : Colors.white,
        ),
      ),
      const SizedBox(width: 10),
      Text(
        '织序',
        style: TextStyle(
          fontSize: 23,
          height: 1,
          fontWeight: FontWeight.w800,
          color: dark ? Colors.white : consoleInk,
        ),
      ),
      const SizedBox(width: 9),
      Text(
        '管理控制台',
        style: TextStyle(
          fontSize: 12,
          color: dark ? const Color(0xffc2dbd0) : consoleMuted,
        ),
      ),
    ],
  );
}

class ConsolePanel extends StatelessWidget {
  const ConsolePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });
  final EdgeInsetsGeometry padding;
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: consoleLine),
    ),
    child: Padding(padding: padding, child: child),
  );
}
