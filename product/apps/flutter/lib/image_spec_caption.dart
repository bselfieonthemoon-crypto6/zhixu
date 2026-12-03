import 'package:material_ui/material_ui.dart';

class ImageSpecCaption extends StatelessWidget {
  const ImageSpecCaption(this.spec, {super.key});

  final Map spec;

  @override
  Widget build(BuildContext context) {
    final size = '${spec['width']} × ${spec['height']}';
    final notice = spec['mismatch'] == true ? ' · 与所选规格有偏差，未扣积分' : '';
    return Text('$size$notice', style: Theme.of(context).textTheme.bodySmall);
  }
}
