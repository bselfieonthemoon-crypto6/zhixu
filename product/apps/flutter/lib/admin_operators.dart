part of 'admin.dart';

extension _Operators on _AdminState {
  Future<void> bindDownline(Json parent) async {
    final code = parent['agentCode'] as String;
    final child = await showDialog<Json>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('选择要绑定的直属下线'),
        content: SizedBox(
          width: 800,
          child: SingleChildScrollView(
            child: AdminRecords(
              api: api,
              path: 'users',
              version: version,
              initialStatus: 'active',
              canSelect: (user) =>
                  user['status'] == 'active' && user['id'] != parent['id'],
              onTap: (user) => Navigator.pop(c, user),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (child == null || !mounted) return;
    final path = '/users/${child['id']}/affiliate-subaccount';
    final relationship = await api.get('/admin$path');
    if (!mounted) return;
    if (relationship['effectiveCode'] == code) {
      announce(context, '该用户已是此代理的直属下线');
      return;
    }
    await formAction(
      '确认绑定直属下线',
      path,
      [_reason],
      method: 'PUT',
      note: [
        '下线用户 · ${adminAccountName(child)}（${adminAccountIdentifier(child)}）',
        if (child['userNumber'] != null) '用户 ID · ${child['userNumber']}',
        '当前直属上级 · ${relationship['effectiveCode'] ?? '无'}',
        '绑定后的直属上级 · ${adminAccountName(parent)}（$code）',
        '该用户新建的充值和套餐订单将按新上级计算佣金。已创建的订单沿用原归属。',
      ].join('\n'),
      body: (v) => {
        'assignment': {'code': code},
        'expectedRevision': relationship['assignment']?['revision'],
        'reason': v['reason'],
      },
    );
  }

  Future<void> editSubaccount(Json user) async {
    final path = '/users/${user['id']}/affiliate-subaccount';
    final relationship = await api.get('/admin$path');
    final current = relationship['assignment'];
    final registered = relationship['registeredCode'];
    final effective = relationship['effectiveCode'];
    if (!mounted) return;
    await formAction(
      '设置直属上级',
      path,
      [
        InputSpec(
          'code',
          '后台指定上级的代理 ID',
          initial: current?['code'] ?? '',
          optional: current != null,
        ),
        _reason,
      ],
      method: 'PUT',
      note: [
        '用户 · ${adminAccountIdentifier(user)}',
        '注册邀请人 · ${registered ?? '无'}',
        '当前直属上级 · ${effective ?? '无'}',
        '',
        '指定代理后，该用户归入其直属下线，新建订单按此归属计算佣金。',
        if (current?['active'] == false) '框内是未生效的旧设置，保存后生效。',
        if (current != null)
          registered == null
              ? '清空并保存后，该用户将没有直属上级。'
              : '清空并保存后，直属上级恢复为 $registered。',
      ].join('\n'),
      body: (v) => {
        'assignment': v['code']!.isEmpty ? null : {'code': v['code']},
        'expectedRevision': current?['revision'],
        'reason': v['reason'],
      },
    );
  }

  void operatorActions(Json row, Map<String, Future<void> Function()> actions) {
    if (row['id'] == admin?['id'] ||
        !(row['permissions'] as List).every(
          (p) => has(p) || p == 'support.manage',
        ))
      return;
    actions['设置权限'] = () => editOperator(row);
    final invited = row['status'] == 'invited',
        disabled = row['status'] == 'disabled';
    for (final entry in {
      if (invited) 'reinvite': '重新生成邀请码',
      if (disabled) 'enable': '启用管理员' else 'disable': '停用管理员',
    }.entries) {
      actions[entry.value] = () async {
        final value = await collectFields(context, entry.value, [
          _reason,
        ], note: row['email']);
        if (value == null) return;
        final result = await mutate('/operators/${row['id']}', {
          ...value,
          'expectedRevision': row['revision'],
          'action': entry.key,
        });
        if (mounted && result['invitation'] is String) {
          await showInvitation(result);
        }
      };
    }
  }

  Future<void> editOperator(Json? row) async {
    final choices = {
      for (final p in _permissionNames.entries)
        if (p.key != '*' &&
            (has(p.key) || p.key == 'support.manage') &&
            (!p.key.startsWith('prompts.') ||
                (row?['permissions'] as List? ?? []).contains(p.key)))
          p.key: p.value,
    };
    final body = await showDialog<Json>(
      context: context,
      builder: (_) => _OperatorForm(row, choices),
    );
    if (body == null || !mounted) return;
    final result = await mutate(
      row == null ? '/operators' : '/operators/${row['id']}',
      {
        ...body,
        if (row != null) ...{
          'action': 'permissions',
          'expectedRevision': row['revision'],
        },
      },
    );
    if (row == null && mounted) await showInvitation(result);
  }

  Future<void> showInvitation(dynamic result) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('管理员邀请码'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '请将邀请码交给对应管理员，在后台登录页激活。有效期至 ${displayValue('expiresAt', result['expiresAt'])}。',
            ),
            const SizedBox(height: 12),
            SelectableText(result['invitation']),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('完成')),
      ],
    ),
  );

  Future<void> activateInvitation() async {
    final entry = await collectFields(context, '激活管理员账号', [
      const InputSpec('invitation', '邀请码'),
    ], submit: '继续');
    if (entry == null) return;
    final setup = await api.post('/admin/auth/invitation', entry);
    if (!mounted) return;
    final value = await collectFields(
      context,
      '设置密码并绑定验证器',
      [
        const InputSpec(
          'password',
          '新密码（至少 14 位）',
          secret: true,
          minLength: 14,
        ),
        const InputSpec('totp', '验证器的六位验证码', minLength: 6),
      ],
      note: "${setup['email']}\n在身份验证器中添加基于时间的账号，输入下方密钥。",
      submit: '激活账号',
      selectableNote: setup['secret'],
    );
    if (value == null) return;
    final result = await api.post('/admin/auth/invitation/activate', {
      ...entry,
      ...value,
    });
    if (!mounted) return;
    email.text = setup['email'];
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('账号已激活，请保存恢复码'),
        content: SingleChildScrollView(
          child: SelectableText(
            "${(result['recoveryCodes'] as List).join('\n')}\n\n登录时请输入验证器的下一组验证码。",
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('已保存，返回登录'),
          ),
        ],
      ),
    );
  }
}

class _OperatorForm extends StatefulWidget {
  const _OperatorForm(this.row, this.choices);
  final Json? row;
  final Map<String, String> choices;
  @override
  State<_OperatorForm> createState() => _OperatorFormState();
}

class _OperatorFormState extends State<_OperatorForm> {
  final form = GlobalKey<FormState>();
  late final grants = Set<String>.from(widget.row?['permissions'] ?? []);
  String email = '', reason = '';
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.row == null ? '邀请管理员' : '设置管理员权限'),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.row == null)
                TextFormField(
                  decoration: const InputDecoration(labelText: '管理员邮箱'),
                  keyboardType: TextInputType.emailAddress,
                  onChanged: (v) => email = v.trim(),
                  validator: (_) =>
                      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)
                      ? null
                      : '请输入有效邮箱',
                )
              else
                Text(widget.row!['email']),
              const SizedBox(height: 12),
              const Text('可用权限'),
              for (final p in widget.choices.entries)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.value),
                  value: grants.contains(p.key),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      grants.add(p.key);
                    } else {
                      grants.remove(p.key);
                    }
                  }),
                ),
              TextFormField(
                decoration: const InputDecoration(labelText: '操作原因'),
                maxLength: 500,
                onChanged: (v) => reason = v.trim(),
                validator: (_) => reason.length < 3 ? '请输入至少 3 个字的原因' : null,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      DialogButtons(
        children: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: grants.isEmpty
                ? null
                : () {
                    if (form.currentState!.validate())
                      Navigator.pop(context, {
                        if (widget.row == null) 'email': email,
                        'permissions': grants.toList(),
                        'reason': reason,
                      });
                  },
            child: Text(widget.row == null ? '生成邀请码' : '保存权限'),
          ),
        ],
      ),
    ],
  );
}
