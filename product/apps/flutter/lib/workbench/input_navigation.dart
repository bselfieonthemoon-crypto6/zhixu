import 'package:material_ui/material_ui.dart';
import 'detail_reference_input.dart';
import 'managed_image_input.dart';

/// The visible draft owns its input focus and expander state.
class WorkInputNavigation {
  final String draftId;
  WorkInputNavigation(this.draftId);

  final _fields = <String, FocusNode>{};
  final _chapters = <String, ExpansibleController>{};
  final _menus = <String, GlobalKey<PopupMenuButtonState<String>>>{};
  final _multi = <String, GlobalKey<ManagedImageInputState>>{};
  GlobalKey<ManagedImageInputState> multiple(String role) =>
      _multi.putIfAbsent(role, GlobalKey<ManagedImageInputState>.new);
  GlobalKey<ManagedImageInputState> get yarns => multiple('yarns');
  final details = GlobalKey<DetailReferenceInputState>();
  final elements = GlobalKey<DetailReferenceInputState>();

  FocusNode field(String id) =>
      _fields.putIfAbsent(id, () => FocusNode(debugLabel: id));
  ExpansibleController chapter(String name) =>
      _chapters.putIfAbsent(name, ExpansibleController.new);
  GlobalKey<PopupMenuButtonState<String>> menu(String role) =>
      _menus.putIfAbsent(role, GlobalKey<PopupMenuButtonState<String>>.new);

  void dispose() {
    for (final node in _fields.values) {
      node.dispose();
    }
    for (final controller in _chapters.values) {
      controller.dispose();
    }
  }
}
