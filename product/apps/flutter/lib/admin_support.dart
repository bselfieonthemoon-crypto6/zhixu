import 'dart:convert';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'account_controls.dart' show Json, announce, displayValue, recordDialog;
import 'admin_console.dart';
import 'dialog_buttons.dart';
import 'record_pager.dart';
import 'studio_api.dart';

const _messages = '/admin/support/messages';
const _contact = '/admin/support/contact';
const _statuses = {'pending': '待回复', 'replied': '已回复', 'all': '全部'};
typedef OpenSupportRecord = Future<bool> Function(String type, String id);
const _qrLimit = 2 * 1024 * 1024;

class AdminSupportPage extends StatelessWidget {
  const AdminSupportPage({
    super.key,
    required this.api,
    required this.version,
    required this.canReply,
    required this.canConfigure,
    required this.contactSelected,
    required this.selectContact,
    this.openRecord,
  });
  final StudioApi api;
  final int version;
  final bool canReply, canConfigure, contactSelected;
  final ValueChanged<bool> selectContact;
  final OpenSupportRecord? openRecord;

  @override
  Widget build(BuildContext context) {
    final contact = canConfigure && contactSelected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canConfigure) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('留言收件箱')),
                ButtonSegment(value: true, label: Text('联系方式')),
              ],
              selected: {contact},
              showSelectedIcon: false,
              onSelectionChanged: (v) => selectContact(v.first),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (contact)
          _ContactPanel(api: api, version: version)
        else
          _MessageInbox(
            api: api,
            version: version,
            canReply: canReply,
            openRecord: openRecord,
          ),
      ],
    );
  }
}

class _MessageInbox extends StatefulWidget {
  const _MessageInbox({
    required this.api,
    required this.version,
    required this.canReply,
    this.openRecord,
  });
  final StudioApi api;
  final int version;
  final bool canReply;
  final OpenSupportRecord? openRecord;
  @override
  State<_MessageInbox> createState() => _InboxState();
}

class _InboxState extends State<_MessageInbox> {
  final pages = RecordCursor();
  String status = 'pending';
  List<Json> rows = [];
  String? error;
  int revision = 0, retryPage = 0;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    load(0);
  }

  @override
  void didUpdateWidget(_MessageInbox old) {
    super.didUpdateWidget(old);
    if (widget.version != old.version) load(pages.page);
  }

  Future<void> load(int page) async {
    final token = ++revision;
    setState(() {
      loading = true;
      error = null;
      retryPage = page;
    });
    try {
      while (mounted && token == revision) {
        final start = pages.start(page);
        final query = Uri(
          queryParameters: {
            'status': status,
            'limit': '$recordPageSize',
            if (start != null) 'cursor': start,
          },
        ).query;
        final response = await widget.api.get('$_messages?$query');
        if (!mounted || token != revision) return;
        final items = (response['items'] as List).cast<Json>();
        if (items.isEmpty && page > 0) {
          page--;
          continue;
        }
        setState(() {
          rows = items;
          pages.accept(page, response['nextCursor'] as String?);
        });
        return;
      }
    } catch (e) {
      if (mounted && token == revision) setState(() => error = e.toString());
    } finally {
      if (mounted && token == revision) setState(() => loading = false);
    }
  }

  Future<void> open(Json row) async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReplyDialog(
        api: widget.api,
        row: row,
        canReply: widget.canReply,
        openRecord: widget.openRecord,
      ),
    );
    if (mounted && changed == true) await load(pages.page);
  }

  @override
  Widget build(BuildContext context) => ConsolePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final entry in _statuses.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: status == entry.key,
                showCheckmark: false,
                onSelected: (_) {
                  if (status == entry.key) return;
                  setState(() {
                    status = entry.key;
                    rows = [];
                    pages.reset();
                  });
                  load(0);
                },
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (loading) const LinearProgressIndicator(semanticsLabel: '正在读取留言'),
        if (error != null)
          _Retry(message: error!, retry: () => load(retryPage)),
        if (!loading && error == null && rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(switch (status) {
                'pending' => '暂无待回复留言',
                'replied' => '暂无已回复留言',
                _ => '暂时没有用户留言',
              }),
            ),
          ),
        for (final row in rows)
          Card(
            clipBehavior: Clip.antiAlias,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 8),
            color: consoleCanvas,
            child: ListTile(
              key: ValueKey('support-message:${row['id']}'),
              title: Text(
                row['message'] as String,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  [
                    _customerName(row),
                    if (row['subject'] case final Map subject)
                      '${subject['type'] == 'order' ? '订单' : '任务'} · ${displayValue('status', subject['status'])}',
                    displayValue('createdAt', row['createdAt']),
                    row['reply'] == null ? '待回复' : '已回复',
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: loading ? null : () => open(row),
            ),
          ),
        if (pages.page > 0 || pages.hasNext)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: '上一页',
                onPressed: loading || pages.page == 0
                    ? null
                    : () => load(pages.page - 1),
                icon: const Icon(Icons.chevron_left),
              ),
              Semantics(liveRegion: true, child: Text('第 ${pages.page + 1} 页')),
              IconButton(
                tooltip: '下一页',
                onPressed: loading || !pages.hasNext
                    ? null
                    : () => load(pages.page + 1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    ),
  );
}

String _customerName(Json row) {
  final user = row['user'] as Map;
  for (final key in ['name', 'email', 'id']) {
    final value = user[key]?.toString().trim();
    if (value != null && value.isNotEmpty) return value;
  }
  return '用户';
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.retry});
  final String message;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
      TextButton(onPressed: retry, child: const Text('重新加载')),
    ],
  );
}

class _ReplyDialog extends StatefulWidget {
  const _ReplyDialog({
    required this.api,
    required this.row,
    required this.canReply,
    this.openRecord,
  });
  final StudioApi api;
  final Json row;
  final bool canReply;
  final OpenSupportRecord? openRecord;
  @override
  State<_ReplyDialog> createState() => _ReplyState();
}

class _ReplyState extends State<_ReplyDialog> {
  final text = TextEditingController();
  bool saving = false, conflict = false;
  String? error;
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final reply = text.text.trim();
    if (saving || conflict || reply.isEmpty) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.post('$_messages/${widget.row['id']}/reply', {
        'reply': reply,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          conflict = e is ApiFailure && e.status == 409;
          error = conflict ? '这条留言已有回复，请返回收件箱查看。' : e.toString();
          saving = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row,
        user = row['user'] as Map,
        reply = row['reply'] as String?;
    final writing = reply == null && widget.canReply && !conflict;
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: const Text('留言详情'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _customerName(row),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  [
                    if (user['email'] != null &&
                        user['email'] != _customerName(row))
                      user['email'],
                    displayValue('createdAt', row['createdAt']),
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                if (row['subject'] case final Map subject) ...[
                  SelectableText(
                    '${subject['type'] == 'order' ? '关联订单' : '关联任务'} · ${subject['id']}',
                  ),
                  TextButton(
                    onPressed: () async {
                      try {
                        if (await widget.openRecord?.call(
                              subject['type'],
                              subject['id'],
                            ) ==
                            true)
                          return;
                        if (!context.mounted) return;
                        final data = await widget.api.get(
                          '$_messages/${row['id']}/subject',
                        );
                        if (context.mounted)
                          await recordDialog(
                            context,
                            subject['type'] == 'order' ? '关联订单详情' : '关联任务详情',
                            Map<String, dynamic>.from(data)
                              ..removeWhere((k, v) => v == null || k == 'type'),
                          );
                      } catch (e) {
                        if (context.mounted) announce(context, e.toString());
                      }
                    },
                    child: const Text('打开关联记录'),
                  ),
                ],
                SelectableText(row['message'] as String),
                const Divider(height: 30),
                if (reply != null) ...[
                  Text('客服回复', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  SelectableText(reply),
                  const SizedBox(height: 6),
                  Text(
                    displayValue('repliedAt', row['repliedAt']),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ] else if (writing)
                  TextField(
                    controller: text,
                    enabled: !saving,
                    maxLength: 2000,
                    minLines: 3,
                    maxLines: 7,
                    decoration: const InputDecoration(labelText: '回复内容'),
                    onChanged: (_) => setState(() {}),
                  )
                else if (!conflict)
                  const Text('待回复'),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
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
                onPressed: saving
                    ? null
                    : () => Navigator.pop(context, conflict),
                child: Text(conflict ? '返回收件箱' : '关闭'),
              ),
              if (writing)
                FilledButton(
                  onPressed: saving || text.text.trim().isEmpty ? null : submit,
                  child: Text(saving ? '发送中' : '发送回复'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ContactPanel extends StatefulWidget {
  const _ContactPanel({required this.api, required this.version});
  final StudioApi api;
  final int version;
  @override
  State<_ContactPanel> createState() => _ContactState();
}

class _ContactState extends State<_ContactPanel> {
  Json? contact;
  String? error;
  int revision = 0, editorVersion = 0;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(_ContactPanel old) {
    super.didUpdateWidget(old);
    if (widget.version != old.version) load();
  }

  Future<void> load({bool discardDraft = false}) async {
    final token = ++revision;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.api.get(_contact);
      if (mounted && token == revision) {
        setState(() {
          contact = Json.from(result as Map);
          if (discardDraft) editorVersion++;
        });
      }
    } catch (e) {
      if (mounted && token == revision) setState(() => error = e.toString());
    } finally {
      if (mounted && token == revision) setState(() => loading = false);
    }
  }

  void saved(Json result) {
    setState(() {
      revision++;
      editorVersion++;
      loading = false;
      error = null;
      contact = result;
    });
    announce(context, '客服联系方式已保存');
  }

  @override
  Widget build(BuildContext context) => ConsolePanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('客服微信', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 14),
        if (loading) const LinearProgressIndicator(semanticsLabel: '正在读取联系方式'),
        if (error != null) _Retry(message: error!, retry: load),
        if (contact != null)
          _EditContact(
            key: ValueKey(editorVersion),
            api: widget.api,
            contact: contact!,
            onSaved: saved,
            reload: () => load(discardDraft: true),
          ),
      ],
    ),
  );
}

class _RemoteQr extends StatefulWidget {
  const _RemoteQr({required this.api, required this.url});
  final StudioApi api;
  final String url;
  @override
  State<_RemoteQr> createState() => _QrState();
}

class _QrState extends State<_RemoteQr> {
  late Future<Uint8List> content = read();
  Future<Uint8List> read() =>
      widget.api.bytes(widget.url, maxBytes: 4 * 1024 * 1024);
  @override
  void didUpdateWidget(_RemoteQr old) {
    super.didUpdateWidget(old);
    if (widget.url != old.url || widget.api != old.api) content = read();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: content,
    builder: (_, snapshot) {
      if (snapshot.connectionState != ConnectionState.done)
        return const SizedBox.square(
          dimension: 32,
          child: CircularProgressIndicator(),
        );
      if (snapshot.hasError)
        return _Retry(
          message: '二维码读取失败',
          retry: () => setState(() => content = read()),
        );
      return _qrImage(snapshot.requireData);
    },
  );
}

Widget _qrImage(Uint8List bytes) => Image.memory(
  bytes,
  width: 150,
  height: 150,
  fit: BoxFit.contain,
  semanticLabel: '客服微信二维码',
  errorBuilder: (_, __, ___) => const Text('无法显示二维码图片'),
);

class _EditContact extends StatefulWidget {
  const _EditContact({
    super.key,
    required this.api,
    required this.contact,
    required this.onSaved,
    required this.reload,
  });
  final ValueChanged<Json> onSaved;
  final Future<void> Function() reload;
  final StudioApi api;
  final Json contact;
  @override
  State<_EditContact> createState() => _EditContactState();
}

class _EditContactState extends State<_EditContact> {
  late final wechat = TextEditingController(
    text: widget.contact['wechat'] as String? ?? '',
  );
  String? get originalQr => widget.contact['qrUrl'] as String?;
  PickedFileData? uploaded;
  bool cleared = false, busy = false, stale = false;
  String? error;
  bool get modified =>
      wechat.text.trim() != (widget.contact['wechat'] ?? '') ||
      uploaded != null ||
      cleared;
  @override
  void dispose() {
    wechat.dispose();
    super.dispose();
  }

  Future<void> choose() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: '二维码图片',
            extensions: ['png', 'jpg', 'jpeg', 'webp'],
            mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
            uniformTypeIdentifiers: [
              'public.png',
              'public.jpeg',
              'org.webmproject.webp',
            ],
          ),
        ],
      );
      if (file == null || !mounted) return;
      if (await file.length() > _qrLimit)
        throw const FormatException('二维码图片请小于或等于 2 MB');
      final bytes = await file.readAsBytes();
      if (bytes.length > _qrLimit)
        throw const FormatException('二维码图片请小于或等于 2 MB');
      final mime = lookupMimeType('', headerBytes: bytes);
      if (!const ['image/png', 'image/jpeg', 'image/webp'].contains(mime))
        throw const FormatException('请选择 PNG、JPG 或 WebP 图片');
      if (mounted)
        setState(() {
          uploaded = PickedFileData(file.name, bytes, mime!);
          cleared = false;
        });
    } catch (e) {
      if (mounted)
        setState(() => error = e is FormatException ? e.message : e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (busy || stale || !modified) return;
    final id = wechat.text.trim(), image = uploaded;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.api.put(_contact, {
        'wechat': id,
        'expected': {'wechat': widget.contact['wechat'], 'qrUrl': originalQr},
        if (image != null)
          'qr': {'mime': image.mime, 'base64': base64Encode(image.bytes)}
        else if (cleared)
          'qr': null,
      });
      if (!mounted) return;
      widget.onSaved(Json.from(data as Map));
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          stale = e is ApiFailure && e.code == 'CONTACT_CHANGED';
          busy = false;
        });
    }
  }

  @override
  void didUpdateWidget(_EditContact old) {
    super.didUpdateWidget(old);
    if (old.contact['wechat'] == widget.contact['wechat'] &&
        old.contact['qrUrl'] == originalQr)
      return;
    if (wechat.text.trim() != (old.contact['wechat'] ?? '') ||
        uploaded != null ||
        cleared) {
      stale = true;
      error = '客服联系方式已由其他管理员修改，请载入最新设置后再编辑';
    } else {
      wechat.text = widget.contact['wechat'] as String? ?? '';
    }
  }

  void revert() => setState(() {
    wechat.text = widget.contact['wechat'] as String? ?? '';
    error = null;
    cleared = false;
    uploaded = null;
  });
  @override
  Widget build(BuildContext context) {
    final image = uploaded,
        url = cleared ? null : originalQr,
        hasQr = image != null || url != null;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: wechat,
            enabled: !busy,
            maxLength: 100,
            decoration: const InputDecoration(labelText: '客服微信号'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          if (image != null)
            _qrImage(image.bytes)
          else if (url != null)
            _RemoteQr(api: widget.api, url: url)
          else
            const Text('尚未设置二维码'),
          const SizedBox(height: 8),
          const Text('PNG、JPG 或 WebP，最大 2 MB'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : choose,
                icon: const Icon(Icons.file_upload_outlined),
                label: Text(hasQr ? '更换二维码' : '上传二维码'),
              ),
              if (hasQr)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          uploaded = null;
                          cleared = originalQr != null;
                          error = null;
                        }),
                  child: const Text('清除二维码'),
                ),
            ],
          ),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const Divider(height: 28),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilledButton(
                onPressed: busy || stale || !modified ? null : save,
                child: const Text('保存联系方式'),
              ),
              if (stale)
                TextButton(
                  onPressed: busy ? null : widget.reload,
                  child: const Text('放弃草稿并载入最新设置'),
                )
              else if (modified)
                TextButton(
                  onPressed: busy ? null : revert,
                  child: const Text('撤销更改'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
