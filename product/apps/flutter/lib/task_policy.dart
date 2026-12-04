const imageProgressInterval = Duration(seconds: 2);

String? queueWaitLabel(Map row) {
  if (row['status'] != 'queued') return null;
  final queue = row['queue'];
  final seconds = queue is Map ? queue['estimatedWaitSeconds'] : null;
  if (seconds is! num || !seconds.isFinite || seconds < 0) return null;
  final minutes = (seconds / 60).ceil();
  if (minutes == 0) return '预计 1 分钟内开始';
  if (minutes < 60) return '预计等待约 $minutes 分钟';
  final hours = minutes ~/ 60;
  final remainder = minutes % 60;
  return remainder == 0
      ? '预计等待约 $hours 小时'
      : '预计等待约 $hours 小时 $remainder 分钟';
}

const taskStates = {
  'awaiting_upload': '等待上传',
  'ready': '准备执行',
  'queued': '排队中',
  'running': '生成中',
  'delivering': '正在交付',
  'succeeded': '已完成',
  'partial': '部分完成',
  'failed': '失败',
  'cancelled': '已取消',
  'reconciliation_required': '待核对',
  'pending': '待处理',
  'executing': '生成中',
  'reserved': '待执行',
  'acknowledged': '已保存',
  'settled': '已结算',
  'released': '已释放',
  'available': '可用',
  'delivery_uncertain': '执行结果待核对',
  'delivery_review': '交付待核对',
};
const activeStates = {
  'awaiting_upload',
  'ready',
  'queued',
  'running',
  'delivering',
};

const terminalTaskStates = {
  'succeeded',
  'partial',
  'failed',
  'cancelled',
  'reconciliation_required',
};
bool taskAllows(Map row, String action, {required bool fallback}) {
  final actions = row['actions'];
  if (actions is List) return actions.contains(action);
  return fallback;
}

String? taskActionReason(Map row, String action) {
  final reason = row['unavailableActions']?[action];
  return reason is String && reason.isNotEmpty ? reason : null;
}
