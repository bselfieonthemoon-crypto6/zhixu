import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'dialog_buttons.dart';
import 'studio_api.dart';
import 'studio_theme.dart';

String _number(String text) => text.trim().replaceFirst(RegExp(r'^\+86'), '');
bool _validPhone(String text) =>
    RegExp(r'^1[3-9]\d{9}$').hasMatch(_number(text));

bool validRecoveryEmail(String value) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim());

class VerificationCodeField extends StatefulWidget {
  const VerificationCodeField({
    super.key,
    required this.api,
    required this.recipient,
    required this.code,
    required this.purpose,
    this.label = '手机验证码',
    this.enabled = true,
  });
  final StudioApi api;
  final TextEditingController recipient, code;
  final String purpose, label;
  final bool enabled;
  @override
  State<VerificationCodeField> createState() => _VerificationCodeFieldState();
}

class _VerificationCodeFieldState extends State<VerificationCodeField> {
  late String destination;
  bool get email => widget.purpose == 'email-reset';
  String get address =>
      email ? widget.recipient.text.trim() : _number(widget.recipient.text);
  String message = '';
  int seconds = 0;
  bool requesting = false;
  int revision = 0;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    destination = address;
    widget.recipient.addListener(recipientChanged);
  }

  void recipientChanged() {
    final next = address;
    if (next == destination) return;
    revision++;
    timer?.cancel();
    widget.code.clear();
    setState(() {
      destination = next;
      seconds = 0;
      message = '';
      requesting = false;
    });
  }

  @override
  void dispose() {
    widget.recipient.removeListener(recipientChanged);
    timer?.cancel();
    super.dispose();
  }

  void startCooldown(int wait) {
    timer?.cancel();
    setState(() => seconds = wait);
    if (wait <= 0) return;
    final deadline = DateTime.now().add(Duration(seconds: wait));
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      final remaining =
          (deadline.difference(DateTime.now()).inMilliseconds / 1000).ceil();
      setState(() => seconds = remaining > 0 ? remaining : 0);
      if (seconds == 0) t.cancel();
    });
  }

  Future<void> request() async {
    if (email ? !validRecoveryEmail(destination) : !_validPhone(destination)) {
      setState(() => message = email ? '请先填写原登录邮箱' : '请先填写有效的 11 位手机号');
      return;
    }
    final attempt = revision;
    setState(() {
      requesting = true;
      message = '';
    });
    try {
      final result = email
          ? await widget.api.post('/auth/password-reset/request', {
              'email': destination,
            })
          : await widget.api.post('/auth/phone-code', {
              'phone': destination,
              'purpose': widget.purpose,
            });
      if (!mounted || revision != attempt) return;
      final testCode = result['testCode'];
      setState(() {
        message =
            result['message'] as String? ??
            (testCode == null ? '验证码已发送' : '测试验证码为 $testCode，5 分钟内有效');
      });
      startCooldown(result['retryAfterSeconds'] as int? ?? 60);
    } catch (e) {
      if (mounted && revision == attempt) {
        setState(() => message = e.toString());
        if (e is ApiFailure && e.retryAfterSeconds != null) {
          startCooldown(e.retryAfterSeconds!);
        }
      }
    } finally {
      if (mounted && revision == attempt) setState(() => requesting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: widget.code,
              enabled: widget.enabled,
              keyboardType: email ? TextInputType.text : TextInputType.number,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                if (!email) FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(email ? 100 : 6),
              ],
              decoration: InputDecoration(labelText: widget.label),
            ),
          ),
          const SizedBox(width: StudioStyle.itemGap),
          FilledButton.tonal(
            onPressed: widget.enabled && !requesting && seconds == 0
                ? request
                : null,
            child: Text(
              requesting
                  ? '获取中…'
                  : seconds > 0
                  ? '${seconds}s 后重试'
                  : '获取验证码',
            ),
          ),
        ],
      ),
      if (message.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Semantics(
            liveRegion: true,
            child: Text(message, style: Theme.of(context).textTheme.bodySmall),
          ),
        ),
    ],
  );
}

class PhoneBindingDialog extends StatefulWidget {
  const PhoneBindingDialog({super.key, required this.api, this.currentPhone});
  final StudioApi api;
  final String? currentPhone;
  @override
  State<PhoneBindingDialog> createState() => _PhoneBindingDialogState();
}

class _PhoneBindingDialogState extends State<PhoneBindingDialog> {
  final phone = TextEditingController(),
      code = TextEditingController(),
      oldCode = TextEditingController(),
      password = TextEditingController();
  late final oldPhone = TextEditingController(text: widget.currentPhone);
  bool saving = false;
  String error = '';
  bool get changing => oldPhone.text.isNotEmpty;
  @override
  void dispose() {
    for (final c in [phone, code, oldPhone, oldCode, password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    final number = _number(phone.text);
    if (!_validPhone(number) || number == oldPhone.text) {
      setState(() => error = '请填写有效的${changing ? '新' : ''}手机号');
      return;
    }
    if (code.text.length != 6 ||
        (changing && oldCode.text.length != 6) ||
        password.text.isEmpty) {
      setState(() => error = '请填完整账号信息及 6 位验证码');
      return;
    }
    setState(() {
      saving = true;
      error = '';
    });
    try {
      final path = changing ? '/me/change-phone' : '/me/bind-phone';
      await widget.api.post(path, {
        'phone': number,
        'code': code.text,
        'currentPassword': password.text,
        if (changing) 'oldCode': oldCode.text,
      });
      if (mounted) Navigator.pop(context, number);
    } catch (e) {
      if (mounted)
        setState(() {
          saving = false;
          error = e.toString();
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = changing ? '换绑手机号' : '绑定手机号';
    return AlertDialog(
      title: Text(title),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: StudioStyle.groupGap,
          children: [
            if (changing) ...[
              Text('当前手机号　${oldPhone.text.replaceRange(3, 7, '****')}'),
              VerificationCodeField(
                api: widget.api,
                recipient: oldPhone,
                code: oldCode,
                purpose: 'old',
                label: '原手机号验证码',
                enabled: !saving,
              ),
            ],
            TextField(
              controller: phone,
              enabled: !saving,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: changing ? '新手机号' : '手机号'),
            ),
            VerificationCodeField(
              api: widget.api,
              recipient: phone,
              code: code,
              purpose: changing ? 'new' : 'bind',
              label: changing ? '新手机号验证码' : '手机验证码',
              enabled: !saving,
            ),
            TextField(
              controller: password,
              enabled: !saving,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: '当前密码'),
            ),
            if (error.isNotEmpty)
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        DialogButtons(
          children: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: saving ? null : submit,
              child: Text(changing ? '确认换绑' : '确认绑定'),
            ),
          ],
        ),
      ],
    );
  }
}
