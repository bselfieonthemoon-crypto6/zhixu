import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'studio_api.dart';

class ToolCoverImage extends StatefulWidget {
  const ToolCoverImage({
    super.key,
    required this.api,
    required this.digest,
    required this.icon,
    this.fit = BoxFit.cover,
  });
  final StudioApi api;
  final String digest;
  final IconData icon;
  final BoxFit fit;
  @override
  State<ToolCoverImage> createState() => _ToolCoverImageState();
}

class _ToolCoverImageState extends State<ToolCoverImage> {
  late final Future<Uint8List> data = widget.api.toolCover(widget.digest);
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: FutureBuilder<Uint8List>(
      future: data,
      builder: (_, s) => s.hasData
          ? Image.memory(s.data!, fit: widget.fit, excludeFromSemantics: true)
          : Icon(widget.icon),
    ),
  );
}
