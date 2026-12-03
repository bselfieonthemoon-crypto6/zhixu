import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../dialog_buttons.dart';
import '../studio_theme.dart';
import '../studio_api.dart';
import 'prompt_library.dart';
import 'workbench_actions.dart';

String _promptText(dynamic data) {
  if (data is String) return data.trim();
  if (data is Map) {
    for (final key in ['prompt', 'text', 'description']) {
      final value = data[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
  }
  return '';
}

class InlinePromptResult extends StatefulWidget {
  const InlinePromptResult({
    super.key,
    required this.api,
    required this.jobId,
    required this.itemId,
    this.analysis,
  });
  final StudioApi api;
  final String jobId, itemId;
  final Object? analysis;

  @override
  State<InlinePromptResult> createState() => _InlinePromptResultState();
}

class _InlinePromptResultState extends State<InlinePromptResult> {
  Future<String>? content;

  Future<String> load() async {
    final bytes = await widget.api.bytes(
      '/jobs/${widget.jobId}/items/${widget.itemId}/content',
    );
    final text = _promptText(jsonDecode(utf8.decode(bytes)));
    if (text.isEmpty) throw const FormatException('提示词为空');
    return text;
  }

  @override
  void didUpdateWidget(InlinePromptResult old) {
    super.didUpdateWidget(old);
    if (widget.jobId != old.jobId ||
        widget.itemId != old.itemId ||
        widget.api != old.api)
      content = null;
  }

  @override
  Widget build(BuildContext context) {
    final prompt = _promptText(widget.analysis);
    if (prompt.isNotEmpty) return body(prompt);
    return FutureBuilder<String>(
      future: content ??= load(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done) {
          if (snapshot.hasData) return body(snapshot.requireData);
          return TextButton.icon(
            onPressed: () => setState(() => content = null),
            icon: const Icon(Icons.refresh),
            label: const Text('提示词读取失败，点击重试'),
          );
        }
        return const Text('正在读取提示词…');
      },
    );
  }

  Widget body(String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: StudioStyle.itemGap,
    children: [
      SelectableText(
        text,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.6),
      ),
      WorkbenchActions(
        children: [
          TextButton.icon(
            icon: const Icon(Icons.copy_outlined, size: 18),
            label: const Text('复制提示词'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (mounted)
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('已复制提示词')));
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.bookmark_add_outlined, size: 18),
            label: const Text('存入词库'),
            onPressed: () => saveStudioPrompt(context, widget.api, text),
          ),
        ],
      ),
    ],
  );
}

Future<void> showStudioAnalysisResult(
  BuildContext context,
  StudioApi api,
  String title,
  dynamic analysis,
) {
  final data = analysis is Map ? analysis : const {};
  final colors = [
    for (final key in ['colors', 'suggestions'])
      if (data[key] is List) ...(data[key] as List).whereType<Map>(),
  ];
  final prompt = _promptText(analysis);
  String details(Map item) => [
    if (item['sharePercent'] is num) '取样占比 ${item['sharePercent']}%',
    if (item['rgb'] is List) 'RGB ${(item['rgb'] as List).join(', ')}',
    if (item['cmyk'] is List) 'CMYK ${(item['cmyk'] as List).join(', ')}',
  ].join('　');
  final text = colors.isEmpty
      ? prompt
      : colors
            .map((c) => "${c['label']}  ${c['hex']}  ${details(c)}")
            .join('\n');
  return showDialog<void>(
    context: context,
    builder: (dialog) {
      Future<void> copy(String value) async {
        await Clipboard.setData(ClipboardData(text: value));
        if (dialog.mounted)
          ScaffoldMessenger.of(
            dialog,
          ).showSnackBar(const SnackBar(content: Text('已复制')));
      }

      return AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: colors.isEmpty
                ? SelectableText(prompt)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final item in colors)
                        StudioListRow(
                          child: ListTile(
                            leading: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: Color(
                                  int.tryParse(
                                        item['hex'].toString().replaceFirst(
                                          '#',
                                          'ff',
                                        ),
                                        radix: 16,
                                      ) ??
                                      0xffeeeeee,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            title: Text("${item['label']} · ${item['hex']}"),
                            subtitle: Text(details(item)),
                            trailing: IconButton(
                              icon: const Icon(Icons.copy_outlined),
                              tooltip: '复制色值',
                              onPressed: () => copy(item['hex'].toString()),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        actions: [
          DialogButtons(
            children: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('关闭'),
              ),
              if (colors.isEmpty && prompt.isNotEmpty)
                TextButton(
                  onPressed: () => saveStudioPrompt(dialog, api, prompt),
                  child: const Text('存入词库'),
                ),
              FilledButton.icon(
                onPressed: text.isEmpty ? null : () => copy(text),
                icon: const Icon(Icons.copy_outlined),
                label: Text(colors.isEmpty ? '复制提示词' : '复制色卡'),
              ),
            ],
          ),
        ],
      );
    },
  );
}
