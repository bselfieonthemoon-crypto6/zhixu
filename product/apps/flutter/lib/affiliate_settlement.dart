import 'account_controls.dart';

String settlementStatus(Json row) => switch (row['status']) {
  'pending' => '待打款',
  'paid' => '已打款',
  'cancelled' => '已取消',
  _ => '状态未知',
};

(String, String) settlementSummary(Json row) => (
  '${settlementStatus(row)}　¥${hundredths(row['amountFen'])}',
  displayValue('createdAt', row['createdAt']),
);

Json settlementDetails(Json row) => {
  '状态': settlementStatus(row),
  '结算金额': '¥${hundredths(row['amountFen'])}',
  '结算单号': row['id'],
  '创建时间': displayValue('createdAt', row['createdAt']),
  if (row['resolvedAt'] != null)
    '处理时间': displayValue('resolvedAt', row['resolvedAt']),
  if (row['reference'] != null) '打款流水号': row['reference'],
  if (row['createdByEmail'] != null) '建单人员': row['createdByEmail'],
  if (row['currentBalanceFen'] != null)
    '当前账面余额': '${hundredths(row['currentBalanceFen'])} 元',
  if (row['createReason'] != null) '建单原因': row['createReason'],
  if (row['resolveReason'] != null) '处理原因': row['resolveReason'],
};
