import 'package:material_ui/material_ui.dart';
import 'task_policy.dart';

class TaskCancelButton extends StatelessWidget {
  const TaskCancelButton(this.job, {super.key, required this.onPressed});
  final Map job;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (!activeStates.contains(job['status']) ||
        job['cancelRequested'] == true ||
        !taskAllows(job, 'cancel', fallback: true)) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: '取消本次任务的未完成项',
      child: FilledButton(
        style: FilledButton.styleFrom(
          foregroundColor: colors.onError,
          backgroundColor: colors.error,
          minimumSize: const Size(52, 32),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        onPressed: onPressed,
        child: const Text('取消'),
      ),
    );
  }
}
