import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:passkeys/authenticator.dart';
import 'package:passkeys/types.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../utils/format.dart';
import '../utils/passkey.dart';

class PasskeyPage extends ConsumerStatefulWidget {
  const PasskeyPage({super.key});

  @override
  ConsumerState<PasskeyPage> createState() => _PasskeyPageState();
}

class _PasskeyPageState extends ConsumerState<PasskeyPage> {
  final _nameController = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  int _maxCount = 10;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  String _messageOf(Object error) {
    if (error is ApiException) return error.message;
    return friendlyPasskeyError(error);
  }

  String _formatTime(dynamic value) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty || text == 'null') return '尚未使用';
    return formatDateTime(value);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final data = await api.get<Map<String, dynamic>>(
        '/admin/profile/passkey',
      );
      if (!mounted) return;
      final rawItems = data['items'];
      setState(() {
        _items = rawItems is List
            ? rawItems
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
            : [];
        final maxCount = data['max_count'];
        if (maxCount is int && maxCount > 0) _maxCount = maxCount;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = _messageOf(e));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addPasskey() async {
    if (_busy) return;
    if (_items.length >= _maxCount) {
      setState(() => _error = '最多可添加 $_maxCount 个通行密钥，请先删除不再使用的密钥');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final begin = await api.postJson<Map<String, dynamic>>(
        '/admin/profile/passkey/register/begin',
        const <String, dynamic>{},
        passkeyOriginHeaders,
      );
      final options = begin['options'];
      final publicKey = options is Map ? options['publicKey'] : null;
      if (publicKey is! Map) {
        throw ApiException('服务端返回的密钥创建参数无效');
      }
      final request = RegisterRequestType.fromJson(
        Map<String, dynamic>.from(publicKey),
      );
      final credential = await PasskeyAuthenticator().register(request);
      await api.postJson<Map<String, dynamic>>(
        '/admin/profile/passkey/register/finish',
        {
          'ceremony_id': begin['ceremony_id'],
          'name': _nameController.text.trim(),
          'credential': credential.toJson(),
        },
        passkeyOriginHeaders,
      );
      _nameController.clear();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('通行密钥已添加')));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() => _error = _messageOf(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renamePasskey(Map<String, dynamic> item) async {
    if (_busy) return;
    var editingName = item['name']?.toString() ?? '';
    final next = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('重命名通行密钥'),
        content: TextFormField(
          initialValue: editingName,
          autofocus: true,
          maxLength: 50,
          decoration: const InputDecoration(
            labelText: '密钥名称',
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => editingName = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, editingName),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (next == null) return;
    final name = next.trim();
    if (name.isEmpty) {
      setState(() => _error = '密钥名称不能为空');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      await api.postJson<Map<String, dynamic>>(
        '/admin/profile/passkey/rename',
        {'id': item['id'], 'name': name},
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('密钥名称已更新')));
      }
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = _messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deletePasskey(Map<String, dynamic> item) async {
    if (_busy) return;
    final name = item['name']?.toString() ?? '通行密钥';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除通行密钥'),
        content: Text('确定删除「$name」吗？删除后该设备将无法再使用此密钥登录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      await api.postJson<Map<String, dynamic>>(
        '/admin/profile/passkey/delete',
        {'id': item['id']},
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('通行密钥已删除')));
      }
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = _messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('密钥配置')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              '添加通行密钥（Passkey）后，可在登录页选择「密钥登录」，使用设备指纹、面容或锁屏密码直接登录。'
              '密钥仅属于当前账号，其他管理员（包括超级管理员）无法查看或修改；修改密码后所有密钥会自动失效。',
              style: TextStyle(fontSize: 13, color: Colors.grey),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              maxLength: 50,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: '密钥名称（可选）',
                hintText: '如：我的手机',
                prefixIcon: Icon(Icons.key_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _addPasskey,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
              ),
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add),
              label: Text(_busy ? '正在处理…' : '添加密钥'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Colors.red[700])),
            ],
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (_items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text('尚未添加通行密钥', style: TextStyle(color: Colors.grey)),
                ),
              )
            else
              for (final item in _items)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.fingerprint),
                    title: Text(item['name']?.toString() ?? '通行密钥'),
                    subtitle: Text(
                      '创建于 ${_formatTime(item['create_time'])} · 最近使用 ${_formatTime(item['last_used_at'])}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '重命名',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _busy ? null : () => _renamePasskey(item),
                        ),
                        IconButton(
                          tooltip: '删除',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: _busy ? null : () => _deletePasskey(item),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
