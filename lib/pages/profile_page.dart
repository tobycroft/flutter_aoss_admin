import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_file/open_file.dart';

import '../state/auth_state.dart';
import '../state/proxy_state.dart';
import '../state/theme_state.dart';
import '../state/updater.dart';
import 'proxy_page.dart';

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  double _progress = 0;

  String _themeLabel(ThemeMode mode) => switch (mode) {
        ThemeMode.light => '亮色',
        ThemeMode.dark => '暗色',
        _ => '跟随系统',
      };

  String _proxySubtitle(ProxyConfig proxy) {
    if (!proxy.enabled) return '仅用于检查更新与下载更新包';
    if (!proxy.isConfigured) return '已开启，请点击配置代理服务器';
    return '已开启 · ${proxy.kind.label} ${proxy.address}';
  }

  Future<void> _pickThemeMode(WidgetRef ref) async {
    final current = ref.read(themeModeProvider);
    final selected = await showModalBottomSheet<ThemeMode>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in [ThemeMode.system, ThemeMode.light, ThemeMode.dark])
              ListTile(
                title: Text(_themeLabel(mode)),
                trailing: mode == current
                    ? const Icon(Icons.check)
                    : const SizedBox.shrink(),
                onTap: () => Navigator.pop(context, mode),
              ),
          ],
        ),
      ),
    );
    if (selected != null) {
      await ref.read(themeModeProvider.notifier).setMode(selected);
    }
  }

  Future<void> _checkUpdate() async {
    final updater = ref.read(updaterProvider);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(children: [
          SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 16),
          Text('正在检查更新…'),
        ]),
      ),
    );
    try {
      final info = await updater.check();
      if (!mounted) return;
      Navigator.pop(context);
      if (!info.hasUpdate) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已是最新版本')));
        return;
      }
      final yes = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text('发现新版本 ${info.latestVersion}'),
          content: SingleChildScrollView(
            child: Text(info.releaseNotes.isEmpty
                ? '点击确定下载并安装。'
                : info.releaseNotes),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('稍后')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('立即更新')),
          ],
        ),
      );
      if (yes != true || !mounted) return;
      await _downloadAndInstall(updater, info.apkUrl);
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('检查更新失败：$e')));
      }
    }
  }

  Future<void> _downloadAndInstall(Updater updater, String url) async {
    setState(() => _progress = 0);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => StatefulBuilder(
        builder: (_, setS) => AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('正在下载更新包…'),
              const SizedBox(height: 16),
              LinearProgressIndicator(value: _progress <= 0 ? null : _progress),
              const SizedBox(height: 8),
              Text('${(_progress * 100).toStringAsFixed(0)}%'),
            ],
          ),
        ),
      ),
    );
    try {
      final file = await updater.downloadApk(url, (rec, total) {
        if (mounted) setState(() => _progress = total > 0 ? rec / total : 0);
      });
      if (mounted) Navigator.pop(context);
      final result = await OpenFile.open(file.path,
          type: 'application/vnd.android.package-archive');
      if (result.type != ResultType.done && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('无法调起安装器：${result.message}')));
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('下载失败：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authStateProvider);
    final user = auth.user;
    final versionAsync = ref.watch(currentVersionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ListView(
        children: [
          const SizedBox(height: 24),
          Icon(Icons.account_circle, size: 80, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            (user?.nickname.isNotEmpty ?? false)
                ? user!.nickname
                : (user?.username ?? '未登录'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          if (user?.isSuper == true)
            Text('超级管理员',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.primary)),
          const SizedBox(height: 32),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('当前版本'),
            trailing: versionAsync.when(
              data: (v) => Text(v),
              loading: () => const Text('…'),
              error: (_, _) => const Text('未知'),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.system_update),
            title: const Text('检查更新'),
            subtitle: Text(
                appChannel == 'preview' ? '当前通道：测试版（Preview）' : '当前通道：正式版'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _checkUpdate,
          ),
          ListTile(
            leading: const Icon(Icons.route),
            title: const Text('Proxy 模式'),
            subtitle: Text(_proxySubtitle(ref.watch(proxyConfigProvider))),
            trailing: Switch(
              value: ref.watch(proxyConfigProvider).enabled,
              onChanged: (value) =>
                  ref.read(proxyConfigProvider.notifier).setEnabled(value),
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ProxyConfigPage()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.brightness_6_outlined),
            title: const Text('深色模式'),
            subtitle: Text(_themeLabel(ref.watch(themeModeProvider))),
            onTap: () => _pickThemeMode(ref),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('退出登录'),
            onTap: () async {
              await ref.read(authStateProvider.notifier).logout();
            },
          ),
        ],
      ),
    );
  }
}
