part of 'admin.dart';

class _MerchantEditor extends StatefulWidget {
  const _MerchantEditor({
    required this.channel,
    required this.previous,
    required this.save,
  });
  final String channel;
  final Json? previous;
  final Future<void> Function(Json) save;
  @override
  State<_MerchantEditor> createState() => _MerchantEditorState();
}

class _MerchantEditorState extends State<_MerchantEditor> {
  final form = GlobalKey<FormState>();
  late final values = <String, TextEditingController>{
    for (final key in [
      'appId',
      'merchantId',
      'notifyUrl',
      'privateKey',
      'apiV3Key',
      'certificateSerial',
      'platformSerial',
      'platformPublicKey',
      'alipayPublicKey',
    ])
      key: TextEditingController(
        text: const ['appId', 'merchantId', 'notifyUrl'].contains(key)
            ? (widget.previous ?? const {})[key]?.toString()
            : null,
      ),
  };
  bool enabled = false, review = false, saving = false;
  String error = '';
  bool get wechat => widget.channel == 'wechat';
  String get channelName => wechat ? '微信支付' : '支付宝';
  @override
  void dispose() {
    for (final value in values.values) {
      value.dispose();
    }
    super.dispose();
  }

  Widget field(
    String key,
    String name, {
    bool secret = false,
    bool pem = false,
    int min = 3,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: values[key],
      obscureText: secret,
      maxLines: pem && !secret ? 3 : 1,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: name),
      validator: (text) {
        final value = text?.trim() ?? '';
        if (value.length < min) return '请填写完整的$name';
        if (key == 'notifyUrl') {
          final uri = Uri.tryParse(value);
          if (uri == null || uri.scheme != 'https' || uri.host.isEmpty)
            return '请填写完整的 HTTPS 地址';
        }
        if (key == 'apiV3Key' &&
            (value.length != 32 || RegExp(r'[^A-Za-z0-9]').hasMatch(value))) {
          return 'APIv3 密钥须为 32 位半角数字或英文字母';
        }
        if (pem &&
            (!value.startsWith('-----BEGIN ') || !value.contains('-----END ')))
          return '请粘贴完整的 PEM 文件内容';
        return null;
      },
    ),
  );

  // A masked single-line field may strip the line breaks of a pasted PEM.
  String privatePem() {
    final text = values['privateKey']!.text.trim();
    final match = RegExp(
      r'^-----BEGIN ([A-Z ]+KEY)-----([A-Za-z0-9+/=\s]+)-----END \1-----$',
    ).firstMatch(text);
    if (match == null) return text;
    final body = match[2]!.replaceAll(RegExp(r'\s+'), '');
    final lines = RegExp('.{1,64}').allMatches(body).map((m) => m[0]!);
    return [
      '-----BEGIN ${match[1]}-----',
      ...lines,
      '-----END ${match[1]}-----',
    ].join('\n');
  }

  Future<void> submit() async {
    if (!review) {
      if (form.currentState!.validate()) setState(() => review = true);
      return;
    }
    setState(() {
      saving = true;
      error = '';
    });
    try {
      await widget.save({
        'channel': widget.channel,
        'enabled': enabled,
        for (final key in [
          'appId',
          'merchantId',
          'notifyUrl',
          'privateKey',
          if (wechat) ...[
            'certificateSerial',
            'platformSerial',
            'platformPublicKey',
            'apiV3Key',
          ] else
            'alipayPublicKey',
        ])
          key: key == 'privateKey' ? privatePem() : values[key]!.text.trim(),
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          saving = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text(review ? '核对商户版本' : '配置$channelName'),
      content: SizedBox(
        width: 510,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (review) ...[
                  _Properties({
                    'channel': widget.channel,
                    'appId': values['appId']!.text,
                    'merchantId': values['merchantId']!.text,
                    'notifyUrl': values['notifyUrl']!.text,
                  }),
                  const SizedBox(height: 12),
                  Text(
                    enabled
                        ? '将使用此版本接收新的$channelName订单。'
                        : '此版本保存后不参与收款。现有收款版本继续使用。',
                  ),
                ] else ...[
                  const Text(
                    '商户信息',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 14),
                  field('appId', '应用 ID'),
                  field('merchantId', '商户 ID'),
                  field('notifyUrl', 'HTTPS 回调地址'),
                  const SizedBox(height: 6),
                  const Text(
                    '签名与验签',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '新版本需重新提供密钥。私钥只写入服务器。',
                    style: TextStyle(color: consoleMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  field(
                    'privateKey',
                    '商户私钥（PEM）',
                    secret: true,
                    pem: true,
                    min: 100,
                  ),
                  if (wechat) ...[
                    field('certificateSerial', '商户证书序列号', min: 10),
                    field('platformSerial', '平台证书序列号或公钥 ID', min: 10),
                    field(
                      'platformPublicKey',
                      '平台公钥（PEM）',
                      pem: true,
                      min: 100,
                    ),
                    field('apiV3Key', 'APIv3 密钥', secret: true),
                  ] else
                    field('alipayPublicKey', '支付宝公钥（PEM）', pem: true, min: 100),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('用于新订单收款'),
                    subtitle: Text(enabled ? '保存后切换该渠道的收款版本。' : '仅保存配置版本。'),
                    value: enabled,
                    onChanged: (v) => setState(() => enabled = v),
                  ),
                ],
                if (error.isNotEmpty)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving
              ? null
              : () {
                  if (review) {
                    setState(() => review = false);
                  } else {
                    Navigator.pop(context);
                  }
                },
          child: Text(review ? '返回编辑' : '取消'),
        ),
        FilledButton(
          onPressed: saving ? null : submit,
          child: Text(
            saving
                ? '保存中…'
                : review
                ? '保存商户版本'
                : '核对配置',
          ),
        ),
      ],
    ),
  );
}
