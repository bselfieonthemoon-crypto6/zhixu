import 'package:material_ui/material_ui.dart';

abstract final class StudioStyle {
  static const thumbnailFit = BoxFit.cover;
  static const double thumbnailAspect = 3 / 4;
  static const ink = Color(0xff282b25);
  static const muted = Color(0xff596055);
  static const canvas = Color(0xfff4f3ee);
  static const surface = Color(0xffffffff);
  static const line = Color(0xffd9dbd1);
  static const lime = Color(0xffd3f458);
  static const lilac = Color(0xffd7c9f4);
  static const lilacSoft = Color(0xfff0eaf9);
  static const controlFill = Color(0xffedf0f1);
  static const rowFill = Color(0xfff0f2f4);
  static const sheetShadow = Color(0x24353744);
  static bool isClient(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ClientSurfaceScope>() != null;
  static const paper = Color(0xfffaf9f5);
  static const navDark = Color(0xff242720);
  static const onDark = Color(0xfffbfcf6);
  static const onDarkMuted = Color(0xffbbc1b1);

  static const double controlRadius = 12, panelRadius = 18, controlHeight = 48;
  static const double itemGap = 8, groupGap = 12;

  static final shortcutButton = OutlinedButton.styleFrom(
    backgroundColor: surface,
    foregroundColor: ink,
    disabledBackgroundColor: rowFill,
    disabledForegroundColor: muted,
    side: BorderSide.none,
  );

  static bool usesSidebar(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 900;

  static double pageGutter(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return width < 600
        ? 16
        : width < 1100
        ? 24
        : 32;
  }

  static EdgeInsets pageInsets(BuildContext context) {
    final gutter = pageGutter(context);
    return EdgeInsets.fromLTRB(gutter, gutter, gutter, gutter + 16);
  }

  static TextStyle pageTitle(BuildContext context) => isClient(context)
      ? Theme.of(context).textTheme.titleLarge!
      : Theme.of(context).textTheme.headlineMedium!.copyWith(
          fontSize: MediaQuery.sizeOf(context).width < 600 ? 26 : 32,
          fontWeight: FontWeight.w800,
          height: 1.22,
          letterSpacing: -0.8,
          color: ink,
        );

  static TextStyle primaryPageTitle(BuildContext context) => isClient(context)
      ? pageTitle(context)
      : sectionTitle(context).copyWith(fontSize: 22);

  static TextStyle sectionTitle(BuildContext context) => isClient(context)
      ? Theme.of(context).textTheme.titleMedium!
      : Theme.of(context).textTheme.titleMedium!.copyWith(
          fontSize: MediaQuery.sizeOf(context).width < 600 ? 17 : 18,
          fontWeight: FontWeight.w700,
          height: 1.35,
          letterSpacing: -0.3,
          color: ink,
        );
}

const ink = StudioStyle.ink,
    lime = StudioStyle.lime,
    lavender = StudioStyle.lilac,
    line = StudioStyle.line;

class StudioPageHeading extends StatelessWidget {
  const StudioPageHeading(
    this.title, {
    super.key,
    this.subtitle,
    this.primary = false,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final bool primary;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          header: true,
          child: Text(
            title,
            style: primary
                ? StudioStyle.primaryPageTitle(context)
                : StudioStyle.pageTitle(context),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(
            subtitle!,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: StudioStyle.muted),
          ),
        ],
      ],
    );
    if (trailing == null) return heading;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1) <
            220) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [heading, const SizedBox(height: 12), trailing!],
          );
        }
        return Row(
          children: [
            Expanded(child: heading),
            const SizedBox(width: 12),
            trailing!,
          ],
        );
      },
    );
  }
}

class StudioPanel extends StatelessWidget {
  const StudioPanel({super.key, required this.child, this.padding, this.color});
  final Color? color;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Material(
    clipBehavior: Clip.antiAlias,
    color: color ?? StudioStyle.surface,
    elevation: StudioStyle.isClient(context) && color == null ? 1.5 : 0,
    surfaceTintColor: Colors.transparent,
    shadowColor: StudioStyle.sheetShadow,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(StudioStyle.panelRadius),
      side: StudioStyle.isClient(context)
          ? BorderSide.none
          : const BorderSide(color: StudioStyle.line),
    ),
    child: Padding(
      padding:
          padding ??
          EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 20),
      child: child,
    ),
  );
}

/// One surface per record, with the same spacing as a workbench option.
class StudioListRow extends StatelessWidget {
  const StudioListRow({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: StudioStyle.itemGap),
    child: StudioPanel(
      color:
          StudioStyle.isClient(context) &&
              context.findAncestorWidgetOfExactType<StudioPanel>() != null
          ? StudioStyle.rowFill
          : null,
      padding: EdgeInsets.zero,
      child: child,
    ),
  );
}

class StudioMenuItem<T> extends PopupMenuItem<T> {
  const StudioMenuItem({
    super.key,
    super.value,
    super.enabled,
    required super.child,
    this.icon,
    this.iconFill = StudioStyle.lilacSoft,
  }) : super(padding: const EdgeInsets.symmetric(horizontal: 12));

  final IconData? icon;
  final Color iconFill;

  @override
  PopupMenuItemState<T, StudioMenuItem<T>> createState() =>
      _StudioMenuItemState<T>();
}

class _StudioMenuItemState<T> extends PopupMenuItemState<T, StudioMenuItem<T>> {
  @override
  Widget? buildChild() {
    if (widget.icon == null) return widget.child;
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: widget.iconFill,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(widget.icon, size: 19),
        ),
        const SizedBox(width: 10),
        Expanded(child: widget.child!),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Material(
      color: StudioStyle.rowFill,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
      child: Theme(
        data: Theme.of(context).copyWith(
          hoverColor: StudioStyle.lime.withValues(alpha: 0.22),
          focusColor: StudioStyle.lime.withValues(alpha: 0.45),
        ),
        child: super.build(context),
      ),
    ),
  );
}

class _ClientSurfaceScope extends InheritedWidget {
  const _ClientSurfaceScope({required super.child});
  @override
  bool updateShouldNotify(_ClientSurfaceScope oldWidget) => false;
}

class StudioApp extends StatelessWidget {
  final Widget home;
  final String title;
  const StudioApp({super.key, required this.home, this.title = '织序 · 创作台'});
  @override
  Widget build(BuildContext context) {
    final palette = ColorScheme.fromSeed(seedColor: StudioStyle.lilac).copyWith(
      primary: ink,
      onPrimary: Colors.white,
      primaryContainer: lime,
      onPrimaryContainer: ink,
      secondary: const Color(0xff615176),
      onSecondary: Colors.white,
      secondaryContainer: StudioStyle.lilacSoft,
      onSecondaryContainer: ink,
      surface: StudioStyle.surface,
      onSurface: ink,
      onSurfaceVariant: StudioStyle.muted,
      surfaceContainerLowest: StudioStyle.surface,
      surfaceContainerLow: StudioStyle.paper,
      surfaceContainer: StudioStyle.canvas,
      surfaceContainerHigh: const Color(0xffeaeae3),
      surfaceContainerHighest: const Color(0xffe5e5dc),
      outlineVariant: line,
      outline: const Color(0xff808679),
      surfaceTint: Colors.transparent,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: palette,
      fontFamily: 'Gen Jyuu Gothic',
      fontFamilyFallback: const ['Rounded SC Supplement', 'Studio Sans'],
    );
    final control = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
    );
    final panel = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(StudioStyle.panelRadius),
    );
    // Keep floating labels inside the fill, even at a scroll or expansion clip.
    final field = UnderlineInputBorder(
      borderRadius: BorderRadius.circular(StudioStyle.controlRadius),
      borderSide: BorderSide.none,
    );
    TextStyle role(double size, FontWeight weight, double height) =>
        base.textTheme.bodyMedium!.copyWith(
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: 0,
        );
    final type = base.textTheme.copyWith(
      headlineLarge: role(32, FontWeight.w700, 1.25),
      headlineMedium: role(28, FontWeight.w700, 1.25),
      headlineSmall: role(20, FontWeight.w700, 1.3),
      titleLarge: role(22, FontWeight.w700, 1.3),
      titleMedium: role(16, FontWeight.w600, 1.4),
      titleSmall: role(14, FontWeight.w600, 1.4),
      bodyLarge: role(16, FontWeight.w400, 1.5),
      bodyMedium: role(14, FontWeight.w400, 1.5),
      bodySmall: role(12, FontWeight.w400, 1.45),
      labelLarge: role(14, FontWeight.w600, 1.35),
      labelMedium: role(12, FontWeight.w500, 1.35),
      labelSmall: role(12, FontWeight.w400, 1.35),
    );
    final label = type.labelLarge!;
    const minSize = Size(48, StudioStyle.controlHeight);
    const insets = EdgeInsets.symmetric(horizontal: 16, vertical: 10);
    return _ClientSurfaceScope(
      child: MaterialApp(
        title: title,
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: base.copyWith(
          scaffoldBackgroundColor: const Color(0xfff2f4f5),
          textTheme: type,
          listTileTheme: ListTileThemeData(
            titleTextStyle: type.titleSmall,
            subtitleTextStyle: type.bodySmall!.copyWith(
              color: StudioStyle.muted,
            ),
          ),
          appBarTheme: AppBarThemeData(
            backgroundColor: StudioStyle.surface,
            foregroundColor: ink,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            centerTitle: false,
            titleTextStyle: type.titleLarge!.copyWith(color: ink),
          ),
          dividerTheme: const DividerThemeData(
            color: line,
            thickness: 1,
            space: 1,
          ),
          cardTheme: CardThemeData(
            elevation: 1.5,
            shadowColor: StudioStyle.sheetShadow,
            surfaceTintColor: Colors.transparent,
            color: StudioStyle.surface,
            margin: EdgeInsets.zero,
            shape: panel,
          ),
          popupMenuTheme: PopupMenuThemeData(
            color: StudioStyle.surface,
            surfaceTintColor: Colors.transparent,
            shape: panel,
            shadowColor: const Color(0x55353744),
            elevation: 6,
            menuPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            position: PopupMenuPosition.under,
            labelTextStyle: WidgetStateProperty.resolveWith(
              (states) => type.bodyMedium!.copyWith(
                color: states.contains(WidgetState.disabled)
                    ? base.disabledColor
                    : ink,
              ),
            ),
          ),
          dialogTheme: DialogThemeData(
            titleTextStyle: type.titleLarge!.copyWith(color: ink),
            contentTextStyle: type.bodyMedium!.copyWith(color: ink),
            backgroundColor: StudioStyle.surface,
            surfaceTintColor: Colors.transparent,
            elevation: 5,
            shadowColor: StudioStyle.sheetShadow,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 24,
            ),
            actionsPadding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
          ),
          bottomSheetTheme: BottomSheetThemeData(
            backgroundColor: StudioStyle.surface,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(StudioStyle.panelRadius),
              ),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: lime,
              foregroundColor: ink,
              textStyle: label,
              minimumSize: minSize,
              padding: insets,
              shape: control,
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              foregroundColor: ink,
              backgroundColor: StudioStyle.controlFill,
              disabledBackgroundColor: StudioStyle.rowFill,
              side: BorderSide.none,
              textStyle: label,
              minimumSize: minSize,
              padding: insets,
              shape: control,
            ),
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(
              foregroundColor: ink,
              textStyle: label,
              shape: control,
              minimumSize: minSize,
              padding: insets,
            ),
          ),
          inputDecorationTheme: InputDecorationThemeData(
            filled: true,
            fillColor: WidgetStateColor.resolveWith((states) {
              if (states.contains(WidgetState.error))
                return palette.errorContainer;
              if (states.contains(WidgetState.focused))
                return StudioStyle.lilacSoft;
              return StudioStyle.controlFill;
            }),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 8,
            ),
            border: field,
            enabledBorder: field,
            focusedBorder: field,
            errorBorder: field,
            focusedErrorBorder: field,
            disabledBorder: field,
            hintStyle: type.bodyLarge!.copyWith(color: StudioStyle.muted),
          ),
          chipTheme: ChipThemeData(
            selectedColor: StudioStyle.lilacSoft,
            backgroundColor: StudioStyle.controlFill,
            side: BorderSide.none,
            shape: control,
            labelStyle: label,
          ),
          segmentedButtonTheme: SegmentedButtonThemeData(
            style: SegmentedButton.styleFrom(
              backgroundColor: StudioStyle.controlFill,
              foregroundColor: ink,
              selectedBackgroundColor: StudioStyle.lilacSoft,
              selectedForegroundColor: ink,
              minimumSize: const Size(0, 44),
              textStyle: label,
              shape: control,
              side: BorderSide.none,
            ),
          ),
          expansionTileTheme: const ExpansionTileThemeData(
            shape: Border(),
            collapsedShape: Border(),
          ),
          checkboxTheme: CheckboxThemeData(
            side: BorderSide.none,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
            fillColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled))
                return StudioStyle.controlFill;
              return states.contains(WidgetState.selected)
                  ? ink
                  : const Color(0xffcbd1d5);
            }),
            checkColor: const WidgetStatePropertyAll(Colors.white),
          ),
          switchTheme: const SwitchThemeData(
            trackOutlineWidth: WidgetStatePropertyAll(0),
          ),
          navigationBarTheme: NavigationBarThemeData(
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return type.labelMedium!.copyWith(
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? ink : StudioStyle.muted,
              );
            }),
            backgroundColor: StudioStyle.surface,
            indicatorColor: lime,
            elevation: 0,
          ),
          snackBarTheme: SnackBarThemeData(
            backgroundColor: StudioStyle.navDark,
            actionTextColor: lime,
            contentTextStyle: type.bodyMedium!.copyWith(
              color: StudioStyle.onDark,
            ),
          ),
        ),
        home: home,
      ),
    );
  }
}
