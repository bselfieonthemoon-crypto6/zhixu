import 'dart:async';
import 'package:material_ui/material_ui.dart';

import 'studio_theme.dart';

class MaterialCategoryIcon extends StatelessWidget {
  const MaterialCategoryIcon(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (name) {
      '服装' => (Icons.checkroom_outlined, const Color(0xff007b99)),
      '模特' => (Icons.portrait_outlined, const Color(0xff7953b7)),
      '面料' => (Icons.texture, const Color(0xff00866f)),
      '花型' => (Icons.filter_vintage_outlined, const Color(0xffad6200)),
      'Logo' => (Icons.star_border, const Color(0xffbe365e)),
      '场景' => (Icons.landscape_outlined, const Color(0xff298049)),
      _ => (Icons.folder_outlined, StudioStyle.ink),
    };
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }
}

class ManagementEmpty extends StatelessWidget {
  const ManagementEmpty(
    this.title, {
    super.key,
    required this.icon,
    this.embedded = false,
  });
  final bool embedded;
  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: StudioStyle.lilacSoft,
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Icon(icon, color: StudioStyle.ink, size: 24),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ],
    );
    return embedded
        ? SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: content,
            ),
          )
        : StudioPanel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
            child: content,
          );
  }
}

class ManagementLoginFrame extends StatelessWidget {
  const ManagementLoginFrame({
    super.key,
    required this.title,
    required this.child,
    required this.canClose,
  });
  final bool canClose;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: canClose,
    child: Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: IconButton.filled(
              tooltip: '关闭登录页',
              onPressed: canClose
                  ? () => Navigator.of(context).maybePop()
                  : null,
              style: IconButton.styleFrom(
                backgroundColor: StudioStyle.lime,
                foregroundColor: StudioStyle.ink,
                shape: const CircleBorder(),
                minimumSize: const Size.square(44),
              ),
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: StudioStyle.pageInsets(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 448),
              child: StudioPanel(
                padding: EdgeInsets.all(
                  MediaQuery.sizeOf(context).width < 420 ? 16 : 32,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: StudioStyle.lime,
                            borderRadius: BorderRadius.circular(
                              StudioStyle.controlRadius,
                            ),
                          ),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Text(
                              '织序',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 20,
                                color: StudioStyle.ink,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    StudioPageHeading(title),
                    const SizedBox(height: 24),
                    child,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Search the same way from a management page and from its selection dialog.
class ResourceSearchField extends StatefulWidget {
  const ResourceSearchField({
    super.key,
    required this.controller,
    required this.label,
    required this.onSearch,
    this.maxLength,
  });
  final TextEditingController controller;
  final String label;
  final ValueChanged<String> onSearch;
  final int? maxLength;
  @override
  State<ResourceSearchField> createState() => _ResourceSearchFieldState();
}

class _ResourceSearchFieldState extends State<ResourceSearchField> {
  Timer? timer;
  void search(String value, {bool submit = false}) {
    timer?.cancel();
    void apply() {
      if (mounted && widget.controller.text.trim() == value.trim())
        widget.onSearch(value.trim());
    }

    if (submit) {
      apply();
    } else if (widget.controller.value.composing.isCollapsed) {
      timer = Timer(
        value.isEmpty ? Duration.zero : const Duration(milliseconds: 320),
        apply,
      );
    }
  }

  void changed() => search(widget.controller.text);
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(changed);
  }

  @override
  void didUpdateWidget(ResourceSearchField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(changed);
      timer?.cancel();
      widget.controller.addListener(changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(changed);
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    maxLength: widget.maxLength,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      counterText: '',
      labelText: widget.label,
      prefixIcon: const Icon(Icons.search),
      suffixIcon: ValueListenableBuilder<TextEditingValue>(
        valueListenable: widget.controller,
        builder: (context, value, _) => value.text.isEmpty
            ? const SizedBox.shrink()
            : IconButton(
                tooltip: '清除搜索',
                icon: const Icon(Icons.close),
                onPressed: () {
                  widget.controller.clear();
                },
              ),
      ),
    ),

    onSubmitted: (value) => search(value, submit: true),
  );
}
