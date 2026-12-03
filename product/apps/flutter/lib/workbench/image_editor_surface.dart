import 'dart:math' as math;
import '../module_buttons.dart';
import '../dialog_buttons.dart';
import 'package:material_ui/material_ui.dart';

/// Give image tools finite bounds. Some Flutter image and gesture widgets
/// cannot answer the intrinsic dimension queries made by AlertDialog.
Future<T?> showImageEditor<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  if (MediaQuery.sizeOf(context).width < 640) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      useSafeArea: true,
      backgroundColor: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (route) {
        final keyboard = MediaQuery.viewInsetsOf(route).bottom;
        final size = MediaQuery.sizeOf(route);
        return Padding(
          padding: EdgeInsets.only(bottom: keyboard),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: math.min(
                size.height * .86,
                math.max(0.0, size.height - keyboard - 48),
              ),
              width: double.infinity,
              child: builder(route),
            ),
          ),
        );
      },
    );
  }
  return showDialog<T>(
    context: context,
    builder: (route) {
      final s = MediaQuery.sizeOf(route);
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        backgroundColor: Colors.white,
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: math.min(s.width - 48, 680),
          height: math.min(s.height - 48, 780),
          child: builder(route),
        ),
      );
    },
  );
}

class ImageEditorPanel extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;
  const ImageEditorPanel({
    required this.title,
    required this.child,
    this.actions = const [],
    super.key,
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            CloseButton(onPressed: () => Navigator.pop(context)),
          ],
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: child,
        ),
      ),
      if (actions.isNotEmpty)
        DialogActionTheme(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: ModuleButtons(minWidth: 100, children: actions),
          ),
        ),
    ],
  );
}
