import 'dialog_buttons.dart';
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'record_pager.dart';
import 'studio_api.dart';
import 'studio_theme.dart';
import 'tasks_page.dart' show shortTaskDate;

Future<void> contactAbout(
  BuildContext context,
  StudioApi api,
  String type,
  String id,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('联系客服')),
      body: CustomerSupport(
        api: api,
        subject: {'type': type, 'id': id},
        onSignIn: () => api.onLoginRequired?.call(),
      ),
    ),
  ),
);

String _subjectName(Map subject) =>
    "${subject['type'] == 'order' ? '订单' : '任务'} · ${subject['id']}";

Future<void> openSupportReply(
  BuildContext context,
  StudioApi api,
  String id,
) async {
  final row = await api.post('/support/messages/$id/read', {});
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('客服回复'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (row['subject'] case final Map subject)
              Text(_subjectName(subject)),
            Text(row['message']),
            const Divider(),
            Text(shortTaskDate(row['repliedAt'])),
            SelectableText(row['reply']),
          ],
        ),
      ),
      actions: [
        DialogButtons(
          children: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
          ],
        ),
      ],
    ),
  );
}

class CustomerSupport extends StatefulWidget {
  const CustomerSupport({
    super.key,
    required this.api,
    required this.onSignIn,
    this.subject,
  });
  final Map<String, String>? subject;
  final StudioApi api;
  final VoidCallback onSignIn;
  @override
  State<CustomerSupport> createState() => _CustomerSupportState();
}

class _CustomerSupportState extends State<CustomerSupport> {
  final draft = TextEditingController();
  late Future<dynamic> contact;
  final pages = RecordCursor();
  List<Map<String, dynamic>> messages = [];
  int request = 0, retryPage = 0;
  bool loading = false, sending = false;
  String? loadError, sendError, lastBody, clientId;
  Timer? refresh;

  @override
  void initState() {
    super.initState();
    contact = widget.api.get('/support/contact');
    if (widget.api.signedIn) load(0);
  }

  @override
  void dispose() {
    refresh?.cancel();
    draft.dispose();
    super.dispose();
  }

  Future<void> load(int page, {bool quietly = false}) async {
    final seq = ++request;
    refresh?.cancel();
    setState(() {
      retryPage = page;
      loading = !quietly;
      loadError = null;
    });
    try {
      final uri = Uri(
        path: '/support/messages',
        queryParameters: {
          'limit': '$recordPageSize',
          if (pages.start(page) case final cursor?) 'cursor': cursor,
        },
      );
      final data = await widget.api.get(uri.toString());
      if (!mounted || seq != request) return;
      setState(() {
        messages = (data['items'] as List).cast<Map<String, dynamic>>();
        pages.accept(page, data['nextCursor']);
      });
      if (messages.any((row) => row['reply'] == null)) {
        refresh = Timer(
          const Duration(seconds: 30),
          () => load(page, quietly: true),
        );
      }
    } catch (error) {
      if (mounted && seq == request)
        setState(() => loadError = error.toString());
    } finally {
      if (mounted && seq == request) setState(() => loading = false);
    }
  }

  Future<void> send() async {
    final body = draft.text.trim();
    if (sending || body.isEmpty) return;
    setState(() {
      sending = true;
      sendError = null;
      if (clientId == null || lastBody != body) clientId = const Uuid().v4();
      lastBody = body;
    });
    try {
      await widget.api.post('/support/messages', {
        'message': body,
        'clientId': clientId,
        if (widget.subject != null) 'subject': widget.subject,
      });
      if (!mounted) return;
      draft.clear();
      clientId = null;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('留言已发送')));
      await load(0);
    } catch (error) {
      if (mounted) setState(() => sendError = error.toString());
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> showQr(String path) async {
    Future<Uint8List> read() =>
        widget.api.bytes(path, maxBytes: 8 * 1024 * 1024);
    var image = read();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('客服微信二维码'),
          content: SizedBox.square(
            dimension: 256,
            child: FutureBuilder<Uint8List>(
              future: image,
              builder: (ctx, snap) {
                if (snap.hasError)
                  return Center(
                    child: TextButton(
                      onPressed: () => update(() => image = read()),
                      child: const Text('二维码加载失败，重试'),
                    ),
                  );
                if (!snap.hasData)
                  return const Center(
                    child: CircularProgressIndicator.adaptive(),
                  );
                return Image.memory(
                  snap.data!,
                  fit: BoxFit.contain,
                  semanticLabel: '客服微信二维码',
                );
              },
            ),
          ),
          actions: [
            DialogButtons(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('关闭'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget contactPanel() => StudioPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('微信客服', style: StudioStyle.sectionTitle(context)),
        const SizedBox(height: 12),
        FutureBuilder<dynamic>(
          future: contact,
          builder: (ctx, snap) {
            if (snap.hasError)
              return TextButton(
                onPressed: () => setState(
                  () => contact = widget.api.get('/support/contact'),
                ),
                child: const Text('联系方式加载失败，重试'),
              );
            if (!snap.hasData) return const LinearProgressIndicator();
            final wechat = snap.data['wechat'] as String? ?? '',
                qr = snap.data['qrUrl'] as String?;
            if (wechat.isEmpty && qr == null)
              return const Text('客服微信暂未公布，可在下方留言。');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (wechat.isNotEmpty)
                  Row(
                    children: [
                      Expanded(child: Text(wechat)),
                      TextButton.icon(
                        icon: const Icon(Icons.copy, size: 17),
                        label: const Text('复制微信号'),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: wechat));
                          if (mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('微信号已复制')),
                            );
                        },
                      ),
                    ],
                  ),
                if (qr != null)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.qr_code),
                    label: const Text('查看二维码'),
                    onPressed: () => showQr(qr),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget messageRow(Map<String, dynamic> row) {
    final reply = row['reply'] as String?;
    return StudioPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  shortTaskDate(row['createdAt']),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: StudioStyle.muted),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: reply == null
                      ? StudioStyle.rowFill
                      : StudioStyle.lilacSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: Text(
                    reply == null ? '待回复' : '已回复',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (row['subject'] case final Map subject)
            Text(_subjectName(subject)),
          SelectionArea(child: Text(row['message'] as String)),
          if (reply != null &&
              row.containsKey('readAt') &&
              row['readAt'] == null)
            TextButton(
              onPressed: () async {
                try {
                  await openSupportReply(context, widget.api, row['id']);
                  if (mounted) await load(pages.page);
                } catch (e) {
                  if (mounted)
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(e.toString())));
                }
              },
              child: const Text('查看未读回复'),
            )
          else if (reply != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: StudioStyle.rowFill,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '客服回复 · ${shortTaskDate(row['repliedAt'])}',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: StudioStyle.muted),
                  ),
                  const SizedBox(height: 4),
                  SelectionArea(child: Text(reply)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: StudioStyle.pageInsets(context),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const StudioPageHeading('在线客服'),
              contactPanel(),
              StudioPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    Text('给客服留言', style: StudioStyle.sectionTitle(context)),
                    if (widget.subject case final Map subject)
                      SelectableText(_subjectName(subject)),
                    if (!widget.api.signedIn)
                      FilledButton(
                        onPressed: widget.onSignIn,
                        child: const Text('登录后留言'),
                      )
                    else ...[
                      TextField(
                        controller: draft,
                        minLines: 3,
                        maxLines: 6,
                        maxLength: 2000,
                        readOnly: sending,
                        decoration: const InputDecoration(
                          hintText: '描述遇到的问题，方便客服协助处理',
                        ),
                      ),
                      if (sendError != null)
                        Text(
                          sendError!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: draft,
                          builder: (_, value, _) => FilledButton(
                            onPressed: sending || value.text.trim().isEmpty
                                ? null
                                : send,
                            child: Text(sending ? '正在发送…' : '发送留言'),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.api.signedIn) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '我的留言',
                        style: StudioStyle.sectionTitle(context),
                      ),
                    ),
                    IconButton(
                      tooltip: '刷新留言',
                      onPressed: loading ? null : () => load(pages.page),
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                if (loading) const LinearProgressIndicator(),
                if (loadError != null)
                  TextButton(
                    onPressed: () => load(retryPage),
                    child: Text('留言加载失败，重试 · $loadError'),
                  ),
                if (!loading && loadError == null && messages.isEmpty)
                  const StudioPanel(child: Text('暂无留言')),
                for (final message in messages) messageRow(message),
                pages.controls(loading, load),
              ],
            ],
          ),
        ),
      ),
    ],
  );
}
