import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'dns_common.dart';

const _toolLabels = <String, String>{
  'dns_list_accounts': '查询 DNS 账号',
  'dns_list_domains': '查询域名',
  'dns_list_records': '查询解析记录',
  'dns_create_record': '新增解析记录',
  'dns_update_record': '修改解析记录',
  'dns_delete_record': '删除解析记录',
  'dns_sync_cache': '同步 DNS 缓存',
  'dns_list_sync_tasks': '查询同步任务',
  'dns_sync_task_create': '创建同步任务',
  'dns_sync_task_run': '执行同步任务',
};

const _examples = <String>[
  '查看所有 DNS 账号和域名',
  '查询 example.com 的解析记录',
  '给 example.com 新增一条 A 记录 test 指向 1.2.3.4',
  '把 example.com 的 test 记录改成 5.6.7.8',
  '删除 example.com 的 test 记录',
  '同步全部 DNS 缓存',
];

class _DisplayItem {
  _DisplayItem.user(this.content)
      : kind = 'user',
        toolLabel = '',
        toolArgs = '',
        toolOk = null,
        toolMessage = '';
  _DisplayItem.assistant(this.content)
      : kind = 'assistant',
        toolLabel = '',
        toolArgs = '',
        toolOk = null,
        toolMessage = '';
  _DisplayItem.tool({
    required this.toolLabel,
    required this.toolArgs,
    required this.toolOk,
    required this.toolMessage,
  })  : kind = 'tool',
        content = '';

  final String kind;
  final String content;
  final String toolLabel;
  final String toolArgs;
  final bool? toolOk;
  final String toolMessage;
}

class DnsAiTab extends ConsumerStatefulWidget {
  const DnsAiTab({super.key});

  @override
  ConsumerState<DnsAiTab> createState() => _DnsAiTabState();
}

class _DnsAiTabState extends ConsumerState<DnsAiTab>
    with AutomaticKeepAliveClientMixin {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<dynamic> _history = [];
  Map<String, dynamic>? _pending;
  Map<String, dynamic>? _info;
  bool _sending = false;
  bool _clearing = false;
  bool _remoteGenerating = false;
  Timer? _pollTimer;
  bool _loaded = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _input.addListener(() {
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadInfo();
      _loadConversation();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadInfo() async {
    try {
      final data = await ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>('/admin/dns_ai/info');
      if (mounted) setState(() => _info = data);
    } catch (_) {
      if (mounted) setState(() => _info = null);
    }
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void _startPolling() {
    _stopPolling();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        final data = await ref
            .read(apiClientProvider)
            .get<Map<String, dynamic>>('/admin/dns_ai/conversation');
        if (data['generating'] == true) return;
        if (!mounted) return;
        setState(() {
          final list = data['messages'];
          _history
            ..clear()
            ..addAll(list is List ? list : const []);
          final pending = data['pending'];
          _pending = pending is Map ? Map<String, dynamic>.from(pending) : null;
          _remoteGenerating = false;
        });
        _stopPolling();
        _scrollToBottom();
      } catch (_) {
        // 网络波动时继续下一轮轮询
      }
    });
  }

  Future<void> _loadConversation() async {
    try {
      final data = await ref
          .read(apiClientProvider)
          .get<Map<String, dynamic>>('/admin/dns_ai/conversation');
      if (!mounted) return;
      final list = data['messages'];
      final pending = data['pending'];
      final generating = data['generating'] == true;
      setState(() {
        _loaded = true;
        _history
          ..clear()
          ..addAll(list is List ? list : const []);
        _pending = pending is Map ? Map<String, dynamic>.from(pending) : null;
        _remoteGenerating = generating;
      });
      if (generating) _startPolling();
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _remoteGenerating = false;
      });
      showSnack(context, '会话历史加载失败：$e', error: true);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent + 240,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _callChat({String? confirmToken, String? decision}) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final body = <String, dynamic>{'messages': jsonEncode(_history)};
      if (confirmToken != null && confirmToken.isNotEmpty) {
        body['confirm_token'] = confirmToken;
        body['decision'] = decision ?? '';
      }
      final data = await ref
          .read(apiClientProvider)
          .postSlow<Map<String, dynamic>>('/admin/dns_ai/chat', body);
      if (!mounted) return;
      final list = data['messages'];
      final pending = data['pending'];
      setState(() {
        if (list is List) {
          _history
            ..clear()
            ..addAll(list);
        }
        _pending = data['status'] == 'confirm_required' && pending is Map
            ? Map<String, dynamic>.from(pending)
            : null;
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      showSnack(context, '$e', error: true);
      await _loadConversation();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending || _remoteGenerating) return;
    if (_pending != null) {
      showSnack(context, '请先处理待确认的删除操作', error: true);
      return;
    }
    setState(() {
      _history.add({'role': 'user', 'content': text});
      _input.clear();
    });
    _scrollToBottom();
    await _callChat();
  }

  Future<void> _clearChat() async {
    if (_sending || _clearing || _remoteGenerating) return;
    final ok = await confirmAction(
      context,
      title: '清空对话',
      message: '确定清空当前 DNS AI 对话记录吗？此操作不可恢复。',
      danger: true,
      confirmText: '清空',
    );
    if (!ok || !mounted) return;
    setState(() => _clearing = true);
    try {
      await ref
          .read(apiClientProvider)
          .post<dynamic>('/admin/dns_ai/conversation/clear');
      if (!mounted) return;
      _stopPolling();
      setState(() {
        _history.clear();
        _pending = null;
        _input.clear();
      });
      showSnack(context, '对话已清空');
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _resolveDelete(String decision) async {
    final current = _pending;
    if (current == null || _sending) return;
    await _callChat(
      confirmToken: current['token']?.toString() ?? '',
      decision: decision,
    );
  }

  List<_DisplayItem> _displayItems() {
    final callMap = <String, Map<String, dynamic>>{};
    for (final message in _history) {
      if (message is! Map) continue;
      if (message['role'] != 'assistant') continue;
      final calls = message['tool_calls'];
      if (calls is List) {
        for (final call in calls) {
          if (call is! Map) continue;
          final id = call['id']?.toString() ?? '';
          if (id.isEmpty) continue;
          callMap[id] = Map<String, dynamic>.from(call);
        }
      }
    }
    final items = <_DisplayItem>[];
    for (final message in _history) {
      if (message is! Map) continue;
      final role = message['role']?.toString() ?? '';
      if (role == 'user') {
        items.add(_DisplayItem.user(message['content']?.toString() ?? ''));
      } else if (role == 'assistant') {
        final text = (message['content']?.toString() ?? '').trim();
        if (text.isNotEmpty) items.add(_DisplayItem.assistant(text));
      } else if (role == 'tool') {
        final callId = message['tool_call_id']?.toString() ?? '';
        final call = callMap[callId];
        final function = call == null ? null : asMap(call['function']);
        final name = function == null ? '' : (function['name']?.toString() ?? '');
        final args = function == null ? '' : (function['arguments']?.toString() ?? '');
        final raw = message['content']?.toString() ?? '';
        var ok = true;
        var text = raw;
        try {
          final parsed = jsonDecode(raw);
          if (parsed is Map) {
            ok = parsed['ok'] != false;
            text = parsed['message']?.toString() ?? '';
          }
        } catch (_) {
          text = raw;
        }
        items.add(_DisplayItem.tool(
          toolLabel: _toolLabels[name] ?? (name.isEmpty ? '工具调用' : name),
          toolArgs: args,
          toolOk: ok,
          toolMessage: text,
        ));
      }
    }
    return items;
  }

  Future<void> _showToolDetail(_DisplayItem item) async {
    String argsText = item.toolArgs;
    if (argsText.startsWith('{') || argsText.startsWith('[')) {
      try {
        argsText = const JsonEncoder.withIndent('  ')
            .convert(jsonDecode(argsText));
      } catch (_) {}
    }
    await showMessageDialog(
      context,
      title: item.toolLabel,
      message: [
        if (argsText.isNotEmpty) '参数：\n$argsText',
        if (item.toolMessage.isNotEmpty) '结果：\n${item.toolMessage}',
      ].join('\n\n'),
      copyLabel: '复制',
    );
  }

  String _pendingValue(String key) {
    final value = _pending?['display'];
    if (value is! Map) return '—';
    final raw = value[key];
    return raw == null || raw.toString().isEmpty ? '—' : raw.toString();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    final info = _info;
    final available = info == null ? true : info['available'] == true;
    final modelLabel = info == null
        ? 'DNS 专用 Agent：查询、新增、修改、删除解析记录与同步任务'
        : (available
            ? 'DNS 专用 Agent：查询、新增、修改、删除解析记录与同步任务'
                '${(info['agnes_name']?.toString() ?? '').isNotEmpty ? ' · ${info['agnes_name']}' : ''}'
                '${(info['model']?.toString() ?? '').isNotEmpty ? ' · ${info['model']}' : ''}'
            : '未配置启用的 Agnes API');
    final items = _displayItems();
    final busy = _sending || _remoteGenerating;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  modelLabel,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ),
              TextButton.icon(
                onPressed: (_sending ||
                        _clearing ||
                        _remoteGenerating ||
                        _history.isEmpty)
                    ? null
                    : _clearChat,
                icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                label: Text(_clearing ? '清空中…' : '清空对话'),
              ),
            ],
          ),
        ),
        if (!available)
          const Padding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: DnsNotice(
              '尚未配置启用的 Agnes API，请先在「AI 管理 → Agnes API」中新增并启用。',
              color: Colors.orange,
            ),
          ),
        Expanded(
          child: !_loaded
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  children: [
                    if (items.isEmpty && !busy) _buildEmpty(scheme),
                    for (final item in items) _buildItem(item),
                    if (_sending || _remoteGenerating)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            _avatar(scheme),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _sending ? '思考中…' : 'AI 正在回复中…',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        if (_pending != null) _buildPending(scheme),
        _buildComposer(scheme, busy),
      ],
    );
  }

  Widget _avatar(ColorScheme scheme) {
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: Icon(Icons.auto_awesome, size: 14, color: scheme.primary),
    );
  }

  Widget _buildEmpty(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 36),
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.auto_awesome, size: 26, color: scheme.primary),
          ),
          const SizedBox(height: 12),
          const Text('告诉我你想对 DNS 做什么',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            '例如查询域名记录、新增或修改主机头、删除记录（会先跟你确认）、刷新缓存或执行自动同步。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: _examples
                .map((example) => ActionChip(
                      label: Text(example, style: const TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        _input.text = example;
                        _input.selection = TextSelection.collapsed(
                            offset: _input.text.length);
                      },
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildItem(_DisplayItem item) {
    final scheme = Theme.of(context).colorScheme;
    if (item.kind == 'user') {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.82,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              item.content,
              style: TextStyle(color: scheme.onPrimary, fontSize: 13.5, height: 1.5),
            ),
          ),
        ),
      );
    }
    if (item.kind == 'assistant') {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _avatar(scheme),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SelectableText(
                  item.content,
                  style: const TextStyle(fontSize: 13.5, height: 1.55),
                ),
              ),
            ),
          ],
        ),
      );
    }
    final failed = item.toolOk == false;
    final color = failed ? scheme.error : scheme.onSurfaceVariant;
    return InkWell(
      onTap: () => _showToolDetail(item),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(34, 6, 0, 2),
        child: Row(
          children: [
            Icon(failed ? Icons.error_outline : Icons.check_circle_outline,
                size: 14, color: color),
            const SizedBox(width: 6),
            Text(item.toolLabel,
                style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
            if (item.toolMessage.isNotEmpty) ...[
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.toolMessage,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: color),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPending(ColorScheme scheme) {
    final pending = _pending!;
    final expires = pending['expires_at']?.toString() ?? '';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: Colors.orange),
              SizedBox(width: 6),
              Text('确认删除解析记录',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'AI 请求删除以下解析记录，确认后才会调用服务商 API 真正删除，取消则不做任何修改。',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          MetaRow('DNS 账号',
              '${_pendingValue('account_name')}（#${_pendingValue('account_id')} · ${_pendingValue('provider')}）'),
          MetaRow('域名', _pendingValue('domain')),
          MetaRow('主机记录', _pendingValue('name')),
          MetaRow('记录类型', _pendingValue('type')),
          MetaRow('记录值', _pendingValue('value'), mono: true),
          MetaRow('线路 / TTL',
              '${_pendingValue('line')} / ${_pendingValue('ttl')}s'),
          MetaRow('记录 ID', _pendingValue('record_id')),
          if (expires.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('确认有效期至 ${formatDateTime(expires)}，过期后需重新发起删除。',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                onPressed: _sending ? null : () => _resolveDelete('cancel'),
                child: const Text('取消'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: scheme.error),
                onPressed: _sending ? null : () => _resolveDelete('confirm'),
                child: Text(_sending ? '处理中…' : '确认删除'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildComposer(ColorScheme scheme, bool busy) {
    final canSend = !busy && _input.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: '输入指令，例如：查询 example.com 的解析记录',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: canSend ? _send : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size(64, 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: Text(busy ? '处理中…' : '发送'),
            ),
          ],
        ),
      ),
    );
  }
}
