part of 'admin.dart';

const _yesNo = {'true': '启用', 'false': '停用'};

extension _Settings on _AdminState {
  List<Widget> toolsForArea() {
    return [
      if (area == 'operators' && has('admins.manage'))
        action('邀请管理员', () => editOperator(null)),
      if (area == 'packages' && has('prices.publish'))
        action(
          '新建套餐',
          () => showCatalogEditor(
            context,
            package: true,
            save: (body) async {
              await mutate('/packages', body);
            },
          ),
        ),
      if (area == 'recharge-rules' && has('prices.publish'))
        action(
          '新建充值规则',
          () => showCatalogEditor(
            context,
            package: false,
            save: (body) async {
              await mutate('/recharge-rules', body);
            },
          ),
        ),
      if (area == 'payments' && has('providers.manage')) ...[
        action('配置微信商户', () => merchant('wechat')),
        action('配置支付宝商户', () => merchant('alipay')),
      ],
      if (area == 'affiliates') ...[
        if (has('billing.adjust')) action('开通代理', () => createAgent(null)),
        action('默认佣金比例', defaultCommission),
      ],
    ];
  }

  Future<void> defaultCommission() async {
    final r = await api.get('/admin/affiliates/settings');
    if (!mounted) return;
    if (!has('prices.publish')) {
      await recordDialog(context, '默认比例', r);
      return;
    }
    await formAction(
      '修改默认比例',
      '/affiliates/settings',
      [
        InputSpec('rate', '默认比例 %', initial: hundredths(r['defaultRateBps'])),
        _reason,
      ],
      body: (v) => {
        'defaultRateBps': int.parse(toUnits(v['rate']!)),
        'expectedRateBps': r['defaultRateBps'],
        'reason': v['reason'],
      },
    );
  }

  List<Widget> settings() => [
    ConsolePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '管理员账号',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          SelectableText(admin!['email']?.toString() ?? ''),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final permission in (admin!['permissions'] as List? ?? []))
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    _permissionNames[permission] ?? permission.toString(),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
    const SizedBox(height: 14),
    _SettingsGroup(
      '身份与安全',
      [
        (
          '重新验证身份',
          '验证密码与第二因素，授权敏感操作。',
          Icons.verified_user_outlined,
          () => factorAction('reauth'),
        ),
        (
          '更换验证器',
          '验证当前身份后绑定新的身份验证器。',
          Icons.phonelink_lock,
          () => factorAction('enroll'),
        ),
        (
          '重新生成恢复码',
          '替换原有恢复码，供无法使用验证器时登录。',
          Icons.key_outlined,
          () => factorAction('recovery-codes'),
        ),
      ],
      busy,
      run,
    ),
    if (has('providers.manage') || has('admins.manage')) ...[
      const SizedBox(height: 14),
      _SettingsGroup(
        '平台配置',
        [
          if (has('providers.manage'))
            ('任务执行限额', '查看今日模型用量，设置并发、队列和预算。', Icons.tune, execution),
          if (has('admins.manage'))
            ('邮件设置', '维护验证与找回密码邮件使用的 SMTP 服务。', Icons.mail_outline, mail),
        ],
        busy,
        run,
      ),
    ],
  ];
  Future<void> factorAction(String type) async {
    final f = await collectFields(
      context,
      type == 'reauth'
          ? '重新验证身份'
          : type == 'enroll'
          ? '更换验证器'
          : '重新生成恢复码',
      [
        const InputSpec('password', '管理员密码', secret: true),
        const InputSpec(
          'mode',
          '验证方式',
          choices: {'totp': '验证码', 'recoveryCode': '恢复码'},
        ),
        const InputSpec('factor', '当前验证码或恢复码', secret: true),
      ],
      note: type == 'recovery-codes' ? '生成后，旧恢复码将失效。' : null,
    );
    if (f == null) return;
    final r = await api.post(
      '/admin/auth/${type == 'reauth' ? type : 'mfa/$type'}',
      {'password': f['password'], f['mode']!: f['factor']},
    );
    if (!mounted) return;
    if (type == 'reauth') {
      announce(context, '身份已确认');
      return;
    }
    dynamic codes = r['recoveryCodes'];
    if (type == 'enroll') {
      final ready = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('在验证器中添加织序'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                QrImageView(
                  data: r['otpauthUri'],
                  size: 200,
                  backgroundColor: Colors.white,
                ),
                const Text('也可以手动输入以下密钥'),
                SelectableText(r['secret']),
              ],
            ),
          ),
          actions: [
            DialogButtons(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('已添加'),
                ),
              ],
            ),
          ],
        ),
      );
      if (ready != true || !mounted) return;
      final proof = await collectFields(context, '验证新身份验证器', [
        const InputSpec('totp', '新验证器的六位验证码', minLength: 6),
      ]);
      if (proof == null) return;
      codes = (await api.post('/admin/auth/mfa/enroll/confirm', {
        'enrollmentId': r['enrollmentId'],
        ...proof,
      }))['recoveryCodes'];
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('保存新的恢复码'),
        content: SelectableText((codes as List).join('\n')),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('已妥善保存'),
          ),
        ],
      ),
    );
  }

  Future<void> mail() async {
    final r = await api.get('/admin/mail-config');
    if (!mounted) return;
    await formAction(
      '保存邮件服务',
      '/mail-config',
      [
        InputSpec(
          'enabled',
          '邮件验证与找回',
          initial: r['enabled'].toString(),
          choices: _yesNo,
        ),
        InputSpec('host', 'SMTP 域名', initial: r['host'] ?? ''),
        InputSpec(
          'port',
          '端口',
          initial: r['port']?.toString() ?? '465',
          choices: {'465': '465 TLS', '587': '587 STARTTLS'},
        ),
        InputSpec('from', '发件邮箱', initial: r['from'] ?? ''),
        InputSpec('username', 'SMTP 用户名', initial: r['username'] ?? ''),
        InputSpec(
          'password',
          '邮件授权码',
          secret: true,
          optional: r['passwordConfigured'] == true,
        ),
        _reason,
      ],
      body: (v) => {
        ...v,
        'enabled': v['enabled'] == 'true',
        'port': int.parse(v['port']!),
      }..removeWhere((k, v) => k == 'password' && v == ''),
    );
  }

  Future<void> execution() async {
    final settings = await api.get('/admin/execution-settings');
    final r = settings['limits'] as Json;
    final usage = settings['usage'] as Json?;
    if (!mounted) return;
    const numeric = {
      'globalConcurrency': '全站并发任务',
      'perUserConcurrency': '每人并发任务',
      'perUserQueued': '每人排队任务',
      'dailyCalls': '每日调用次数',
      'maxAttemptsPerJob': '每个任务最多尝试次数',
    };
    await formAction(
      '保存执行限额',
      '/execution-settings',
      [
        for (final e in numeric.entries)
          InputSpec(
            e.key,
            e.value,
            numeric: true,
            initial: r[e.key].toString(),
          ),
        InputSpec(
          'budget',
          '每日调用预算（元）',
          numeric: true,
          initial: hundredths(r['dailyBudgetFen']),
        ),
        _reason,
      ],
      method: 'PATCH',
      note: usage == null
          ? null
          : '今日模型调用　已用 ${usage['usedCalls']} 次，剩余 ${usage['remainingCalls']} 次\n'
                '今日预估成本　已用 ¥${hundredths(usage['usedEstimatedFen'])}，剩余 ¥${hundredths(usage['remainingBudgetFen'])}\n'
                '统计时间　${displayValue('updatedAt', usage['updatedAt'])}\n'
                '额度重置　${displayValue('resetsAt', usage['resetsAt'])}',
      body: (v) => {
        'limits': {
          for (final k in numeric.keys) k: int.parse(v[k]!),
          'dailyBudgetFen': toUnits(v['budget']!),
        },
        'reason': v['reason'],
      },
    );
  }

  Future<void> merchant(String channel, {Json? previous}) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _MerchantEditor(
        channel: channel,
        previous: previous,
        save: (data) async {
          await mutate('/payments', data);
        },
      ),
    );
  }
}
