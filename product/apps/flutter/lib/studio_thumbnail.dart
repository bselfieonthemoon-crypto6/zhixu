import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'studio_theme.dart';
import 'studio_api.dart';

class StudioThumbnail extends StatelessWidget {
  const StudioThumbnail({
    super.key,
    required this.bytes,
    this.compact = false,
    this.cacheWidth,
    this.loading = const Icon(Icons.image_outlined),
    this.onRetry,
  });

  final Future<Uint8List> bytes;
  final bool compact;
  final int? cacheWidth;
  final Widget loading;
  final VoidCallback? onRetry;

  Widget errorView() => onRetry == null
      ? const Icon(Icons.broken_image_outlined)
      : Center(
          child: TextButton(onPressed: onRetry, child: const Text('重载预览')),
        );

  @override
  Widget build(BuildContext context) {
    final preview = AspectRatio(
      aspectRatio: StudioStyle.thumbnailAspect,
      child: ColoredBox(
        color: StudioStyle.paper,
        child: FutureBuilder<Uint8List>(
          key: ObjectKey(bytes),
          future: bytes,
          builder: (_, snapshot) {
            final data = snapshot.data;
            if (data == null) return snapshot.hasError ? errorView() : loading;
            return Image.memory(
              data,
              fit: StudioStyle.thumbnailFit,
              cacheWidth: cacheWidth ?? (compact ? 144 : 480),
              errorBuilder: (_, _, _) => errorView(),
            );
          },
        ),
      ),
    );
    if (!compact) return preview;
    const height = 44.0;
    return SizedBox(
      width: height * StudioStyle.thumbnailAspect,
      height: height,
      child: ClipRRect(borderRadius: BorderRadius.circular(8), child: preview),
    );
  }
}

class CloudResultThumbnail extends StatefulWidget {
  const CloudResultThumbnail({
    super.key,
    required this.api,
    required this.id,
    this.cacheWidth = 480,
    this.loading = const Center(child: CircularProgressIndicator.adaptive()),
  });

  final StudioApi api;
  final String id;
  final int cacheWidth;
  final Widget loading;

  @override
  State<CloudResultThumbnail> createState() => _CloudResultThumbnailState();
}

class _CloudResultThumbnailState extends State<CloudResultThumbnail> {
  Future<Uint8List> load() => widget.api.bytes('/gallery/${widget.id}/preview');
  late Future<Uint8List> bytes = load();

  @override
  void didUpdateWidget(CloudResultThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.api != widget.api) {
      bytes = load();
    }
  }

  @override
  Widget build(BuildContext context) => StudioThumbnail(
    bytes: bytes,
    cacheWidth: widget.cacheWidth,
    loading: widget.loading,
    onRetry: () => setState(() {
      bytes = load();
    }),
  );
}
