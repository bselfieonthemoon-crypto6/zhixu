part of 'admin.dart';

const _recordNames = {
  'operators': '管理员账号',
  'users': '用户档案',
  'jobs': '任务详情',
  'orders': '订单详情',
  'refunds': '退款详情',
  'payment-reconciliations': '支付核对详情',
  'delivery-reconciliations': '交付核对详情',
  'prices': '定价版本',
  'packages': '套餐详情',
  'recharge-rules': '充值规则详情',
  'affiliates': '代理档案',
  'affiliates/applications': '入驻申请详情',
  'audit': '审计事件',
  'providers': '模型版本',
  'payments': '商户配置版本',
};
const _fieldNames = {
  'userNumber': '用户 ID',
  'billing':'任务计费依据',
  'billingReason':'最近积分流水原因',
  'priceVersionId':'定价版本',
  'deliveryPolicyVersion':'交付规则版本',
  'maximumUnits':'报价上限（积分）',
  'unavailableActions': '不可用操作',
  'checkPayment': '主动查单',
  'refund': '全额退款',
  'subaccountCode': '后台指定上级',
  'effectiveReferrerCode': '当前直属上级',
  'agentCode': '代理 ID',
  'agentProfileId': '代理档案编号',
  'referrerCode': '注册邀请人',
  'promotionSource': '注册来源',
  'reviewNote': '审核说明',
  'reviewedAt': '审核时间',
  'note': '说明',
  'current': '当前收款版本',
  'appId': '应用 ID',
  'merchantId': '商户号',
  'notifyUrl': '通知地址',
  'configured': '配置状态',
  'publishedAt': '发布时间',
  'transactionId': '交易流水',
  'toolId': '工具',
  'operation': '操作类型',
  'kind': '类型',
  'priorityByRole': '路由优先级',
  'activeRoles': '首选用途',
  'secretStatus': '凭据状态',
  'keyMask': '密钥摘要',
  'failureCode': '失败原因',
  'packageVersionId': '套餐版本',
  'topupRuleVersionId': '充值规则版本',
  'workInstanceId': '工作实例',
  'nextQueryAt': '下次查单时间',
  'checkFailed': '最近查单失败',
  'evidence': '交付证据',
  'attempts': '执行尝试',
  'resolution': '处理结果',
  'ready': '已就绪',
};

Future<String?> _inspectRecord(
  BuildContext context,
  String path,
  Json row,
  List<String> actions, {
  Widget? custom,
}) {
  final name = path == 'users'
      ? adminAccountName(row)
      : row['name'] ??
            row['email'] ??
            row['code'] ??
            row['action'] ??
            row['id'] ??
            row['jobId'];
  return showDialog<String>(
    context: context,
    builder: (c) => Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: MediaQuery.sizeOf(c).width.clamp(0, 540),
        height: double.infinity,
        child: Material(
          color: Colors.white,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 10, 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _recordNames[path] ?? '记录详情',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: consoleInk,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(c),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (name != null) ...[
                        SelectableText(
                          name.toString(),
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: consoleInk,
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],
                      if (custom != null)
                        custom
                      else if (path == 'users' && row['userNumber'] != null)
                        _Properties({...row}..remove('id'))
                      else
                        _Properties(row),
                      if (actions.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        const Divider(),
                        const SizedBox(height: 16),
                        const Text(
                          '可用操作',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _ActionBar(
                          children: [
                            for (final label in actions)
                              OutlinedButton(
                                style: _cautionActions.contains(label)
                                    ? OutlinedButton.styleFrom(
                                        foregroundColor: Theme.of(
                                          c,
                                        ).colorScheme.error,
                                      )
                                    : null,
                                onPressed: () => Navigator.pop(c, label),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(label, maxLines: 1),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

const _cautionActions = {'全额退款', '释放预占', '停用账户', '撤销全部会话', '下架套餐', '删除模型'};

class _Properties extends StatelessWidget {
  const _Properties(this.row, {this.nested = false});
  final Json row;
  final bool nested;
  Widget section(Widget child) => nested ? child : StudioListRow(child: child);
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final e in row.entries.where(
        (e) => e.value != null && e.key != 'checkoutUrl' && e.key != 'actions',
      ))
        if (e.value is Map || e.value is List)
          section(
            ExpansionTile(
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text(
                _fieldNames[e.key] ?? labels[e.key] ?? e.key,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              tilePadding: EdgeInsets.symmetric(horizontal: nested ? 0 : 12),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                if (e.value is Map)
                  _Properties(Json.from(e.value), nested: true)
                else
                  for (final value in e.value)
                    if (value is Map)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _Properties(Json.from(value), nested: true),
                      )
                    else
                      Align(
                        alignment: Alignment.centerLeft,
                        child: SelectableText(value.toString()),
                      ),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: consoleLine)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: Text(
                    _fieldNames[e.key] ?? labels[e.key] ?? e.key,
                    style: const TextStyle(fontSize: 13, color: consoleMuted),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: SelectableText(
                    e.key == 'promotionSource'
                        ? (promotionChannels[e.value] ?? '来源未标记')
                        : e.key == 'status' &&
                              row.containsKey('note') &&
                              const [
                                'pending',
                                'approved',
                                'rejected',
                              ].contains(e.value)
                        ? const {
                            'pending': '待审核',
                            'approved': '已通过',
                            'rejected': '已驳回',
                          }[e.value]!
                        : displayValue(e.key, e.value),
                    style: const TextStyle(fontSize: 14, color: consoleInk),
                  ),
                ),
              ],
            ),
          ),
    ],
  );
}
