import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'account_controls.dart' show InputSpec, collectFields, announce;
import 'studio_api.dart';
import 'studio_theme.dart';
import 'workbench/draft.dart' show Json;

/// The markers and pointer coordinates both use the displayed image bounds.
class ReviewImage extends StatefulWidget {
  const ReviewImage(
    this.api,
    this.path, {
    super.key,
    this.notes = const [],
    this.onPoint,
  });
  final StudioApi api;
  final String path;
  final List<Json> notes;
  final void Function(double, double)? onPoint;
  @override
  State<ReviewImage> createState() => _ReviewImageState();
}

class _ReviewImageState extends State<ReviewImage> {
  late Future<Uint8List> bytes = widget.api.bytes(widget.path);
  @override
  void didUpdateWidget(ReviewImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) bytes = widget.api.bytes(widget.path);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: bytes,
    builder: (c, s) {
      if (s.hasError)
        return TextButton(
          onPressed: () =>
              setState(() => bytes = widget.api.bytes(widget.path)),
          child: const Text('图片加载失败 · 重试'),
        );
      if (!s.hasData)
        return const AspectRatio(
          aspectRatio: 3 / 4,
          child: Center(child: CircularProgressIndicator.adaptive()),
        );
      return Stack(
        children: [
          Image.memory(s.data!, width: double.infinity, fit: BoxFit.fitWidth),
          Positioned.fill(
            child: LayoutBuilder(
              builder: (c, b) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: widget.onPoint == null
                    ? null
                    : (v) => widget.onPoint!(
                        v.localPosition.dx / b.maxWidth,
                        v.localPosition.dy / b.maxHeight,
                      ),
                child: Stack(
                  children: [
                    for (final (i, n) in widget.notes.indexed)
                      Positioned(
                        left: ((n['x'] as num) * b.maxWidth - 10)
                            .clamp(
                              0.0,
                              (b.maxWidth - 20).clamp(0.0, double.infinity),
                            )
                            .toDouble(),
                        top: ((n['y'] as num) * b.maxHeight - 10)
                            .clamp(
                              0.0,
                              (b.maxHeight - 20).clamp(0.0, double.infinity),
                            )
                            .toDouble(),
                        child: CircleAvatar(
                          radius: 10,
                          backgroundColor: StudioStyle.ink,
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class CustomerReviewPage extends StatefulWidget {
  const CustomerReviewPage(this.api, this.token, {super.key});
  final StudioApi api;
  final String token;
  @override
  State<CustomerReviewPage> createState() => _CustomerReviewState();
}

class _CustomerReviewState extends State<CustomerReviewPage> {
  String get path => '/public/style-reviews/${widget.token}';
  late Future<dynamic> data = widget.api.get(path);
  final notes = <Json>[], name = TextEditingController();
  String? choice;
  final requestId = const Uuid().v4();
  bool sending = false, done = false;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> add(String id, double x, double y) async {
    if (notes.length >= 16) {
      announce(context, '最多可添加 16 条意见');
      return;
    }
    final fields = await collectFields(context, '在这里标注意见', [
      const InputSpec('text', '修改意见', multiline: true),
    ]);
    if (!mounted || fields == null) return;
    final text = fields['text']!.trim();
    if (text.isEmpty || text.length > 500) {
      announce(context, '意见请填写 1 至 500 字');
      return;
    }
    setState(
      () => notes.add({
        'image': id,
        'x': x.clamp(0, 1),
        'y': y.clamp(0, 1),
        'text': text,
      }),
    );
  }

  Future<void> submit() async {
    if (choice == null || sending) return;
    setState(() => sending = true);
    try {
      await widget.api.post('$path/responses', {
        'requestId': requestId,
        'choice': choice,
        'reviewer': name.text.trim(),
        'annotations': notes,
      });
      if (mounted) setState(() => done = true);
    } catch (e) {
      if (mounted) announce(context, e.toString());
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('客户选款')),
    body: SafeArea(
      child: done
          ? const Center(child: Text('选款意见已提交给设计师'))
          : FutureBuilder(
              future: data,
              builder: (c, s) {
                if (s.hasError)
                  return Center(
                    child: TextButton(
                      onPressed: () =>
                          setState(() => data = widget.api.get(path)),
                      child: Text('${s.error} · 重试'),
                    ),
                  );
                if (!s.hasData)
                  return const Center(
                    child: CircularProgressIndicator.adaptive(),
                  );
                final ids = List<String>.from(s.data['candidates']);
                return ListView(
                  padding: StudioStyle.pageInsets(c),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 600),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '${s.data['name']} · 第 ${s.data['version']} 版',
                              style: Theme.of(c).textTheme.titleLarge,
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Text('选一款喜欢的方案，也可以点击图片上的具体位置写意见。'),
                            ),
                            for (final (i, id) in ids.indexed)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: StudioPanel(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      ReviewImage(
                                        widget.api,
                                        '$path/images/$id',
                                        notes: notes
                                            .where((n) => n['image'] == id)
                                            .toList(),
                                        onPoint: sending
                                            ? null
                                            : (x, y) => add(id, x, y),
                                      ),
                                      for (final (index, n)
                                          in notes
                                              .where((n) => n['image'] == id)
                                              .indexed)
                                        ListTile(
                                          title: Text(
                                            '${index + 1}. ${n['text']}',
                                          ),
                                          trailing: IconButton(
                                            tooltip: '移除意见',
                                            icon: const Icon(Icons.close),
                                            onPressed: sending
                                                ? null
                                                : () => setState(
                                                    () => notes.remove(n),
                                                  ),
                                          ),
                                        ),
                                      ChoiceChip(
                                        label: Text('选择方案 ${i + 1}'),
                                        selected: choice == id,
                                        onSelected: sending
                                            ? null
                                            : (_) =>
                                                  setState(() => choice = id),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            TextField(
                              controller: name,
                              maxLength: 60,
                              enabled: !sending,
                              decoration: const InputDecoration(
                                labelText: '你的称呼（选填）',
                              ),
                            ),
                            FilledButton(
                              onPressed: sending || choice == null
                                  ? null
                                  : submit,
                              child: Text(sending ? '正在提交' : '提交选款意见'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
    ),
  );
}
