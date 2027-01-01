import 'package:flutter/material.dart';
import 'package:open_file/open_file.dart';

import '../state/updater.dart';

/// 显示新版本提示，用户确认后下载 APK 并调起系统安装器。
/// [allowSkip] 为 true 时显示「跳过此版本」，并把跳过动作交给 [onSkip]。
Future<void> showUpdateDialog({
  required BuildContext context,
  required UpdateInfo info,
  required Updater updater,
  bool allowSkip = false,
  void Function()? onDismiss,
  void Function()? onSkip,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      title: Text('发现新版本 ${info.latestVersion}'),
      content: SingleChildScrollView(
        child: Text(
          info.releaseNotes.isEmpty ? '点击确定下载并安装。' : info.releaseNotes,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            if (allowSkip) {
              onSkip?.call();
            } else {
              onDismiss?.call();
            }
            Navigator.pop(dialogContext, false);
          },
          child: Text(allowSkip ? '跳过此版本' : '稍后'),
        ),
        FilledButton(
          onPressed: () {
            onDismiss?.call();
            Navigator.pop(dialogContext, true);
          },
          child: const Text('立即更新'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final progress = ValueNotifier<double>(0);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ValueListenableBuilder<double>(
      valueListenable: progress,
      builder: (_, value, _) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('正在下载更新包…'),
            const SizedBox(height: 16),
            LinearProgressIndicator(value: value <= 0 ? null : value),
            const SizedBox(height: 8),
            Text('${(value * 100).toStringAsFixed(0)}%'),
          ],
        ),
      ),
    ),
  );
  try {
    final file = await updater.downloadApk(info.apkUrl, (received, total) {
      progress.value = total > 0 ? received / total : 0;
    });
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    final result = await OpenFile.open(
      file.path,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('无法调起安装器：${result.message}')),
      );
    }
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('下载失败：$e')),
      );
    }
  } finally {
    progress.dispose();
  }
}
