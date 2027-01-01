import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/proxy_state.dart';
import '../widgets/common.dart';

/// Proxy 模式二级配置页：配置更新专用的 HTTP / SOCKS5 代理。
class ProxyConfigPage extends ConsumerStatefulWidget {
  const ProxyConfigPage({super.key});

  @override
  ConsumerState<ProxyConfigPage> createState() => _ProxyConfigPageState();
}

class _ProxyConfigPageState extends ConsumerState<ProxyConfigPage> {
  final _host = TextEditingController();
  final _port = TextEditingController();
  ProxyKind _kind = ProxyKind.http;
  String? _hostError;
  String? _portError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final config = ref.read(proxyConfigProvider);
    _kind = config.kind;
    _host.text = config.host;
    _port.text = config.port > 0 ? '${config.port}' : '';
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final host = _host.text.trim();
    final port = int.tryParse(_port.text.trim());
    setState(() {
      _hostError = host.isEmpty ? '请输入代理服务器地址' : null;
      _portError = (port == null || port <= 0 || port > 65535)
          ? '请输入 1-65535 之间的端口'
          : null;
    });
    if (_hostError != null || _portError != null) return;
    setState(() => _saving = true);
    await ref
        .read(proxyConfigProvider.notifier)
        .saveConfig(kind: _kind, host: host, port: port!);
    if (!mounted) return;
    setState(() => _saving = false);
    showSnack(context, 'Proxy 配置已保存');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Proxy 模式')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Proxy 模式仅用于「检查更新」与下载更新包，其他接口请求不受影响。',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 16),
          Text('代理类型', style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          SegmentedButton<ProxyKind>(
            segments: [
              for (final kind in ProxyKind.values)
                ButtonSegment(value: kind, label: Text(kind.label)),
            ],
            selected: {_kind},
            onSelectionChanged: (selected) {
              setState(() => _kind = selected.first);
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _host,
            decoration: InputDecoration(
              labelText: '代理服务器地址',
              hintText: '例如 127.0.0.1 或 proxy.example.com',
              prefixIcon: const Icon(Icons.dns_outlined),
              border: const OutlineInputBorder(),
              errorText: _hostError,
            ),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _port,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: '代理端口',
              hintText: _kind == ProxyKind.http ? '例如 7890' : '例如 1080',
              prefixIcon: const Icon(Icons.numbers),
              border: const OutlineInputBorder(),
              errorText: _portError,
            ),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(_saving ? '保存中…' : '保存'),
          ),
        ],
      ),
    );
  }
}
