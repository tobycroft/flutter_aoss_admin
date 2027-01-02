import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'dns_common.dart';

const _migrationDirections = <String, String>{
  'dnspod_to_cloudflare': 'DNSPod → Cloudflare',
  'cloudflare_to_dnspod': 'Cloudflare → DNSPod',
};

/// DNS 迁移：在 DNSPod 与 Cloudflare 之间通过双方 API 互转域名与解析记录，
/// 执行后由后端自动重新拉取目标记录逐条验证并写入迁移记录。
class DnsMigrateTab extends ConsumerStatefulWidget {
  const DnsMigrateTab({super.key});

  @override
  ConsumerState<DnsMigrateTab> createState() => _DnsMigrateTabState();
}

class _DnsMigrateTabState extends ConsumerState<DnsMigrateTab>
    with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>> _accounts = [];
  String _direction = 'dnspod_to_cloudflare';
  String _sourceAccountId = '';
  String _targetAccountId = '';
  List<Map<String, dynamic>> _sourceDomains = [];
  final Set<String> _selectedDomains = {};
  bool _domainsLoading = false;
  String _conflict = 'skip';
  bool _createDomain = true;

  List<Map<String, dynamic>> _history = [];
  int _historyTotal = 0;
  int _historyPage = 1;
  static const _historyLimit = 15;
  bool _historyLoading = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
    _loadHistory();
  }

  String get _sourceProvider =>
      _direction == 'dnspod_to_cloudflare' ? 'dnspod' : 'cloudflare';
  String get _targetProvider =>
      _direction == 'dnspod_to_cloudflare' ? 'cloudflare' : 'dnspod';

  List<Map<String, dynamic>> _filteredAccounts(String provider) {
    return _accounts
        .where((e) =>
            e['provider']?.toString() == provider &&
            intOf(e['status']) == 1)
        .toList();
  }

  Future<void> _loadAccounts() async {
    try {
      final data = await ref
          .read(apiClientProvider)
          .get<dynamic>('/admin/dns_account/options');
      if (!mounted) return;
      setState(() => _accounts = asMapList(data));
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Future<void> _loadDomains() async {
    setState(() {
      _sourceDomains = [];
      _selectedDomains.clear();
      _domainsLoading = true;
    });
    if (_sourceAccountId.isEmpty) {
      setState(() => _domainsLoading = false);
      return;
    }
    try {
      final data = await ref.read(apiClientProvider).get<dynamic>(
            '/admin/dns_callback/domain_options',
            params: {'account_id': _sourceAccountId},
          );
      if (!mounted) return;
      setState(() {
        _sourceDomains = asMapList(data)
            .where((e) => (e['name']?.toString() ?? '').isNotEmpty)
            .toList();
        _domainsLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _domainsLoading = false);
      showSnack(context, '$e', error: true);
    }
  }

  Future<void> _loadHistory({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _historyLoading = true;
        _error = null;
      });
    }
    try {
      final data = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            '/admin/resource/dns_migrate/list',
            params: {'page': _historyPage, 'limit': _historyLimit},
          );
      if (!mounted) return;
      setState(() {
        _history = asMapList(data['data']);
        _historyTotal = intOf(data['total']) ?? _history.length;
        _historyLoading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _historyLoading = false;
        _error = '$e';
      });
    }
  }

  Map<String, dynamic> _buildBody() {
    return {
      'source_account_id': _sourceAccountId,
      'target_account_id': _targetAccountId,
      'domains': _selectedDomains.join(','),
      'conflict': _conflict,
      'create_domain': _createDomain ? '1' : '0',
    };
  }

  Future<void> _openPreview() async {
    if (_sourceAccountId.isEmpty || _targetAccountId.isEmpty) {
      showSnack(context, '请先选择源账号与目标账号', error: true);
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _MigrationDialog(
        body: _buildBody(),
        directionLabel: _migrationDirections[_direction] ?? _direction,
      ),
    );
    if (mounted) await _loadHistory(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    final totalPages =
        _historyTotal <= 0 ? 1 : ((_historyTotal + _historyLimit - 1) ~/ _historyLimit);
    final hasMore = _historyPage < totalPages;
    final sourceAccounts = _filteredAccounts(_sourceProvider);
    final targetAccounts = _filteredAccounts(_targetProvider);
    return RefreshIndicator(
      onRefresh: () async {
        await _loadAccounts();
        await _loadHistory(silent: true);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        children: [
          Text(
            '通过 DNSPod 与 Cloudflare 的 API 互转域名与全部解析记录，执行后自动拉取目标记录逐条验证。',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: _migrationDirections.entries
                .map((e) => ButtonSegment(value: e.key, label: Text(e.value)))
                .toList(),
            selected: {_direction},
            onSelectionChanged: (value) {
              if (value.isEmpty) return;
              setState(() {
                _direction = value.first;
                _sourceAccountId = '';
                _targetAccountId = '';
                _sourceDomains = [];
                _selectedDomains.clear();
              });
            },
          ),
          const SizedBox(height: 10),
          DnsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DnsSelectField<String>(
                  label: '源账号（${dnsProviderLabel(_sourceProvider)}）',
                  value: _sourceAccountId,
                  hint: '请选择源 DNS 账号',
                  items: sourceAccounts
                      .map((item) => DropdownMenuItem(
                            value: '${item['id']}',
                            child: Text(textOf(item['name']),
                                overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (value) {
                    setState(() => _sourceAccountId = value ?? '');
                    _loadDomains();
                  },
                ),
                if (sourceAccounts.isEmpty)
                  Text('暂无启用的 ${dnsProviderLabel(_sourceProvider)} 账号，请先在「DNS 账号」中新增。',
                      style: TextStyle(fontSize: 12, color: scheme.error)),
                DnsSelectField<String>(
                  label: '目标账号（${dnsProviderLabel(_targetProvider)}）',
                  value: _targetAccountId,
                  hint: '请选择目标 DNS 账号',
                  items: targetAccounts
                      .map((item) => DropdownMenuItem(
                            value: '${item['id']}',
                            child: Text(textOf(item['name']),
                                overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (value) =>
                      setState(() => _targetAccountId = value ?? ''),
                ),
                if (targetAccounts.isEmpty)
                  Text('暂无启用的 ${dnsProviderLabel(_targetProvider)} 账号，请先在「DNS 账号」中新增。',
                      style: TextStyle(fontSize: 12, color: scheme.error))
                else if (_targetProvider == 'cloudflare')
                  Text('目标 Cloudflare 账号如需自动创建 Zone，请在「DNS 账号」中填写 Account ID。',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text('迁移域名（不勾选则迁移源账号全部域名）',
                          style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                    ),
                    if (_sourceDomains.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          setState(() {
                            if (_selectedDomains.length == _sourceDomains.length) {
                              _selectedDomains.clear();
                            } else {
                              _selectedDomains
                                ..clear()
                                ..addAll(_sourceDomains.map((e) => '${e['name']}'));
                            }
                          });
                        },
                        child: Text(_selectedDomains.length == _sourceDomains.length ? '取消全选' : '全选'),
                      ),
                  ],
                ),
                if (_domainsLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_sourceAccountId.isEmpty)
                  Text('请先选择源账号', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))
                else if (_sourceDomains.isEmpty)
                  Text('源账号下没有可用域名', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 150),
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: _sourceDomains.map((item) {
                          final name = '${item['name']}';
                          final selected = _selectedDomains.contains(name);
                          return FilterChip(
                            label: Text(name),
                            selected: selected,
                            onSelected: (_) {
                              setState(() {
                                if (selected) {
                                  _selectedDomains.remove(name);
                                } else {
                                  _selectedDomains.add(name);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                DnsSelectField<String>(
                  label: '目标同名记录冲突策略',
                  value: _conflict,
                  items: const [
                    DropdownMenuItem(value: 'skip', child: Text('跳过：保留目标已有记录')),
                    DropdownMenuItem(value: 'overwrite', child: Text('覆盖：用源记录更新目标')),
                  ],
                  onChanged: (value) => setState(() => _conflict = value ?? 'skip'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('自动在目标账号创建域名 / Zone', style: TextStyle(fontSize: 13)),
                  subtitle: const Text('不会删除目标多出的记录；停用记录、SOA 与根域名 NS 会自动跳过',
                      style: TextStyle(fontSize: 11.5)),
                  value: _createDomain,
                  onChanged: (value) => setState(() => _createDomain = value),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _openPreview,
                    icon: const Icon(Icons.compare_arrows, size: 18),
                    label: const Text('预览迁移'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text('迁移记录',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: scheme.onSurface)),
              ),
              Text('共 $_historyTotal 条', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              IconButton(
                tooltip: '刷新',
                onPressed: _historyLoading ? null : () => _loadHistory(),
                icon: const Icon(Icons.refresh, size: 18),
              ),
            ],
          ),
          if (_historyLoading && _history.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 30),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null && _history.isEmpty)
            ErrorRetry(message: _error!, onRetry: _loadHistory)
          else if (_history.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 30),
              child: EmptyHint('暂无迁移记录'),
            )
          else
            ..._history.map(_buildHistoryCard),
          if (_history.isNotEmpty)
            PagerBar(
              page: _historyPage,
              hasMore: hasMore,
              loading: _historyLoading,
              summary: '共 $_historyTotal 条 · 第 $_historyPage / $totalPages 页',
              onPrev: () {
                if (_historyPage <= 1 || _historyLoading) return;
                setState(() => _historyPage--);
                _loadHistory();
              },
              onNext: () {
                if (!hasMore || _historyLoading) return;
                setState(() => _historyPage++);
                _loadHistory();
              },
            ),
        ],
      ),
    );
  }

  Future<void> _showHistoryLogs(Map<String, dynamic> row) async {
    try {
      final data = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            '/admin/dns_migrate/detail',
            params: {'id': row['id']},
          );
      if (!mounted) return;
      final logs = asMapList(data['logs']);
      final scheme = Theme.of(context).colorScheme;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('迁移日志 #${textOf(data['id'])}'),
          content: SizedBox(
            width: double.maxFinite,
            height: 420,
            child: logs.isEmpty
                ? const Center(child: Text('暂无迁移日志'))
                : ListView.builder(
                    itemCount: logs.length,
                    itemBuilder: (_, index) {
                      final log = logs[index];
                      final level = log['level']?.toString();
                      Color color = scheme.onSurfaceVariant;
                      if (level == 'success') color = Colors.green;
                      if (level == 'error') color = scheme.error;
                      if (level == 'warn') color = Colors.orange;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '${textOf(log['time'], fallback: '')} '
                          '${(log['domain']?.toString() ?? '').isNotEmpty ? '[${log['domain']}] ' : ''}'
                          '${textOf(log['message'], fallback: '')}',
                          style: TextStyle(fontSize: 12, height: 1.4, fontFamily: 'monospace', color: color),
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  Widget _buildHistoryCard(Map<String, dynamic> row) {
    final scheme = Theme.of(context).colorScheme;
    final verified = flagOn(row['verified']);
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _migrationDirections[row['direction']?.toString()] ?? textOf(row['direction']),
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
              TextButton(
                onPressed: () => _showHistoryLogs(row),
                child: const Text('查看日志', style: TextStyle(fontSize: 12)),
              ),
              StatusPill(verified ? '验证通过' : '验证未通过', ok: verified),
              const SizedBox(width: 6),
              Text('#${textOf(row['id'])}',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ],
          ),
          const Divider(height: 16),
          MetaRow(
            '账号',
            '${textOf(row['source_account_name'])}（${dnsProviderLabel(row['source_provider']?.toString() ?? '')}）'
                ' → ${textOf(row['target_account_name'])}（${dnsProviderLabel(row['target_provider']?.toString() ?? '')}）',
          ),
          MetaRow('域名数', textOf(row['domains'])),
          MetaRow(
            '记录统计',
            '新增 ${textOf(row['records_created'], fallback: '0')} / 更新 ${textOf(row['records_updated'], fallback: '0')} / '
                '跳过 ${textOf(row['records_skipped'], fallback: '0')} / 失败 ${textOf(row['records_failed'], fallback: '0')}',
          ),
          if ((row['verification_message']?.toString() ?? '').isNotEmpty)
            MetaRow('验证说明', textOf(row['verification_message'])),
          MetaRow('执行人', textOf(row['created_by'])),
          MetaRow('执行时间', formatDateTime(row['created_at'])),
        ],
      ),
    );
  }
}

class _MigrationDialog extends ConsumerStatefulWidget {
  const _MigrationDialog({required this.body, required this.directionLabel});

  final Map<String, dynamic> body;
  final String directionLabel;

  @override
  ConsumerState<_MigrationDialog> createState() => _MigrationDialogState();
}

class _MigrationDialogState extends ConsumerState<_MigrationDialog> {
  bool _loading = true;
  bool _executing = false;
  String? _error;
  Map<String, dynamic>? _plan;
  Map<String, dynamic>? _result;
  Map<String, dynamic>? _taskState;
  final List<Map<String, dynamic>> _logs = [];
  CancelToken? _taskCancel;
  final ScrollController _logScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void dispose() {
    _taskCancel?.cancel();
    _logScroll.dispose();
    super.dispose();
  }

  void _scrollLogs() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScroll.hasClients) {
        _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _loadPreview() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref
          .read(apiClientProvider)
          .postSlow<Map<String, dynamic>>(
              '/admin/dns_migrate/preview', widget.body);
      if (!mounted) return;
      setState(() {
        _plan = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _execute() async {
    final plan = _plan;
    if (plan == null || _executing) return;
    final changes = (intOf(plan['total_create']) ?? 0) + (intOf(plan['total_update']) ?? 0);
    final domainCount = plan['domains'] is List ? (plan['domains'] as List).length : 0;
    final ok = await confirmAction(
      context,
      title: '确认执行 DNS 迁移',
      message: changes > 0
          ? '将通过 API 迁移 $domainCount 个域名：'
              '新增 ${textOf(plan['total_create'], fallback: '0')} 条、更新 ${textOf(plan['total_update'], fallback: '0')} 条、'
              '跳过 ${textOf(plan['total_skip'], fallback: '0')} 条。完成后会自动验证目标记录，确定继续？'
          : '当前预览没有新增/更新记录，仍要执行并自动验证目标记录吗？',
      danger: changes > 0,
      confirmText: '确认执行',
    );
    if (!ok || !mounted) return;
    setState(() {
      _executing = true;
      _result = null;
      _logs.clear();
      _taskState = {
        'status': 'running',
        'phase': 'preparing',
        'message': '正在创建迁移任务…',
        'total_domains': domainCount,
        'done_domains': 0,
        'total_records': changes,
        'done_records': 0,
        'created': 0,
        'updated': 0,
        'skipped': 0,
        'failed': 0,
      };
    });
    try {
      final data = await ref
          .read(apiClientProvider)
          .postSlow<Map<String, dynamic>>('/admin/dns_migrate/execute', widget.body);
      final taskId = textOf(data['task_id'], fallback: '');
      if (taskId.isEmpty) throw Exception('后端未返回迁移任务 ID');
      if (!mounted) return;
      setState(() {
        _taskState = {
          ...?_taskState,
          'task_id': taskId,
          'history_id': data['history_id'],
        };
      });
      await _connectTaskStream(taskId);
    } catch (e) {
      if (mounted) {
        setState(() => _executing = false);
        showSnack(context, '$e', error: true);
      }
    }
  }

  Future<void> _connectTaskStream(String taskId) async {
    _taskCancel?.cancel();
    final cancel = CancelToken();
    _taskCancel = cancel;
    final buffer = StringBuffer();
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio.get<ResponseBody>(
        '/admin/dns_migrate/stream',
        queryParameters: {'task_id': taskId},
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Accept': 'text/event-stream'},
          receiveTimeout: const Duration(minutes: 5),
        ),
        cancelToken: cancel,
      );
      final body = resp.data;
      if (body == null) throw Exception('迁移进度流为空');
      final lines = body.stream
          .map<List<int>>((chunk) => chunk)
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (!mounted || cancel.isCancelled || _result != null) return;
        if (line.isEmpty) {
          _dispatchTaskSse(buffer.toString());
          buffer.clear();
        } else if (line.startsWith('data:')) {
          buffer.write(line.substring(5).trim());
        }
      }
      if (!mounted || cancel.isCancelled || _result != null) return;
      await _recoverTaskDetail(taskId);
    } catch (e) {
      if (!mounted || cancel.isCancelled) return;
      if (_executing) {
        await _recoverTaskDetail(taskId);
      } else {
        showSnack(context, '$e', error: true);
      }
    }
  }

  void _dispatchTaskSse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return;
    try {
      final payload = jsonDecode(text);
      if (payload is Map) {
        _handleTaskEvent(Map<String, dynamic>.from(payload));
      }
    } catch (_) {
      // 忽略心跳或无法解析的数据块。
    }
  }

  void _handleTaskEvent(Map<String, dynamic> event) {
    switch (event['type']) {
      case 'snapshot':
      case 'state':
        final state = event['state'];
        if (state is Map) {
          final parsed = Map<String, dynamic>.from(state);
          if (!mounted) return;
          setState(() => _taskState = parsed);
          if (parsed['status'] != null && parsed['status'] != 'running' && parsed['result'] is Map) {
            _finishTask(parsed);
          }
        }
        break;
      case 'log':
        final log = event['log'];
        if (log is Map && mounted) {
          setState(() => _logs.add(Map<String, dynamic>.from(log)));
          _scrollLogs();
        }
        break;
      case 'done':
        final state = event['state'];
        if (state is Map) {
          final parsed = Map<String, dynamic>.from(state);
          if (!mounted) return;
          setState(() => _taskState = parsed);
          if (parsed['result'] is Map) {
            _finishTask(parsed);
          } else {
            setState(() => _executing = false);
          }
        }
        break;
      case 'error':
        if (mounted) {
          showSnack(context, textOf(event['message'], fallback: '迁移进度推送失败'), error: true);
        }
        break;
    }
  }

  void _finishTask(Map<String, dynamic> state) {
    if (_result != null) return;
    final rawResult = state['result'];
    if (rawResult is! Map) return;
    final result = Map<String, dynamic>.from(rawResult);
    if ((intOf(result['migration_id']) ?? 0) == 0) {
      result['migration_id'] = state['history_id'] ?? state['task_id'];
    }
    if (!mounted) return;
    setState(() {
      _executing = false;
      _result = result;
      _plan = result;
    });
    _taskCancel?.cancel();
    final verified = flagOn(result['verified']);
    showSnack(
      context,
      verified
          ? '迁移完成且自动验证通过：${textOf(result['verification_message'])}'
          : '迁移完成但自动验证未通过：${textOf(result['verification_message'])}',
      error: !verified,
    );
  }

  Future<void> _recoverTaskDetail(String taskId) async {
    try {
      final data = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            '/admin/dns_migrate/detail',
            params: {'id': taskId},
          );
      if (!mounted) return;
      final logs = asMapList(data['logs']);
      if (logs.isNotEmpty) {
        setState(() {
          _logs
            ..clear()
            ..addAll(logs);
        });
      }
      final status = data['status']?.toString() ?? '';
      final detail = data['detail'];
      if (status.isNotEmpty && status != 'running' && detail is Map && detail.isNotEmpty) {
        final result = Map<String, dynamic>.from(detail);
        result['migration_id'] ??= data['id'];
        _finishTask({
          'history_id': data['id'],
          'task_id': taskId,
          'status': status,
          'result': result,
        });
        return;
      }
    } catch (_) {
      // 回退读取失败时按当前状态结束执行状态。
    }
    if (mounted) setState(() => _executing = false);
  }

  String _phaseLabel(dynamic phase) {
    switch (phase?.toString()) {
      case 'preparing': return '准备迁移计划';
      case 'migrating': return '执行迁移';
      case 'verifying': return '自动验证';
      case 'done': return '已完成';
      default: return phase?.toString() ?? '';
    }
  }

  String _logLevelLabel(dynamic level) {
    switch (level?.toString()) {
      case 'success': return '成功';
      case 'warn': return '提示';
      case 'error': return '错误';
      default: return '信息';
    }
  }

  Color _logLevelColor(BuildContext context, dynamic level) {
    switch (level?.toString()) {
      case 'success': return Colors.green;
      case 'error': return Theme.of(context).colorScheme.error;
      case 'warn': return Colors.orange;
      default: return Theme.of(context).colorScheme.onSurfaceVariant;
    }
  }

  Widget _buildTaskPanel(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = _taskState!;
    final totalDomains = intOf(state['total_domains']) ?? 0;
    final doneDomains = intOf(state['done_domains']) ?? 0;
    final totalRecords = intOf(state['total_records']) ?? 0;
    final doneRecords = intOf(state['done_records']) ?? 0;
    final finished = state['status'] != null && state['status'] != 'running';
    final domainValue = totalDomains <= 0 ? (finished ? 1.0 : 0.0) : (doneDomains / totalDomains).clamp(0.0, 1.0);
    final recordValue = totalRecords <= 0 ? (finished ? 1.0 : 0.0) : (doneRecords / totalRecords).clamp(0.0, 1.0);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_executing ? '迁移进行中' : '迁移已结束'} · ${_phaseLabel(state['phase'])}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              if (_executing) StatusPill('后台执行中', ok: true),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '任务 #${textOf(state['task_id'], fallback: '—')} · ${textOf(state['message'], fallback: '')}',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Text('域名进度 $doneDomains / $totalDomains', style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 3),
          LinearProgressIndicator(value: domainValue.toDouble(), minHeight: 5),
          const SizedBox(height: 8),
          Text(
            '记录进度 $doneRecords / $totalRecords（新增 ${textOf(state['created'], fallback: '0')} / '
            '更新 ${textOf(state['updated'], fallback: '0')} / 跳过 ${textOf(state['skipped'], fallback: '0')} / '
            '失败 ${textOf(state['failed'], fallback: '0')}）',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 3),
          LinearProgressIndicator(value: recordValue.toDouble(), minHeight: 5),
          const SizedBox(height: 8),
          if (_logs.isEmpty)
            Text(_executing ? '等待迁移日志…' : '暂无迁移日志',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  border: Border.all(color: scheme.outlineVariant),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: ListView.builder(
                  controller: _logScroll,
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  itemCount: _logs.length,
                  itemBuilder: (context, index) {
                    final log = _logs[index];
                    final level = log['level'];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '${textOf(log['time'], fallback: '')} [${_logLevelLabel(level)}]'
                        '${(log['domain']?.toString() ?? '').isNotEmpty ? ' [${log['domain']}]' : ''} '
                        '${textOf(log['message'], fallback: '')}',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.4,
                          fontFamily: 'monospace',
                          color: _logLevelColor(context, level),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _actionLabel(dynamic action) {
    switch (action?.toString()) {
      case 'create': return '新增';
      case 'update': return '更新';
      case 'unchanged': return '已一致';
      case 'skip': return '跳过';
      default: return action?.toString() ?? '';
    }
  }

  Color _actionColor(BuildContext context, dynamic action) {
    switch (action?.toString()) {
      case 'create': return Colors.green;
      case 'update': return Colors.orange;
      case 'skip': return Theme.of(context).colorScheme.error;
      default: return Theme.of(context).colorScheme.outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final plan = _plan;
    final result = _result;
    final domains = plan == null ? const <Map<String, dynamic>>[] : asMapList(plan['domains']);
    final errors = plan == null ? const [] : (plan['errors'] is List ? plan['errors'] as List : const []);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 28),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 700),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(result == null ? '迁移预览 · ${widget.directionLabel}' : '迁移结果与自动验证',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        Text('预览不修改远端记录；确认后后台执行，实时显示迁移进度与日志并自动验证',
                            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: _executing ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? ErrorRetry(message: _error!, onRetry: _loadPreview)
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_taskState != null) ...[
                                _buildTaskPanel(context),
                                const SizedBox(height: 10),
                              ],
                              if (result != null) ...[
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: (flagOn(result['verified']) ? Colors.green : scheme.error)
                                        .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${textOf(result['verification_message'])}（记录 #${textOf(result['migration_id'])}，'
                                    '新增 ${textOf(result['created'], fallback: '0')} / 更新 ${textOf(result['updated'], fallback: '0')} / 失败 ${textOf(result['failed'], fallback: '0')}）',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: flagOn(result['verified']) ? Colors.green : scheme.error,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  _statChip('域名', '${domains.length}'),
                                  _statChip('将新增', textOf(plan?['total_create'], fallback: '0')),
                                  _statChip('将更新', textOf(plan?['total_update'], fallback: '0')),
                                  _statChip('跳过', textOf(plan?['total_skip'], fallback: '0')),
                                  _statChip('已一致', textOf(plan?['total_unchanged'], fallback: '0')),
                                ],
                              ),
                              if (errors.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(errors.join('\n'),
                                    style: TextStyle(fontSize: 12, color: scheme.error)),
                              ],
                              if (domains.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 30),
                                  child: Center(
                                    child: Text('没有可迁移的域名',
                                        style: TextStyle(color: scheme.onSurfaceVariant)),
                                  ),
                                )
                              else
                                ...domains.map((domain) => _buildDomainCard(domain)),
                            ],
                          ),
                        ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _executing ? null : () => Navigator.of(context).pop(),
                    child: const Text('关闭'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: scheme.error),
                    onPressed: (_loading || _executing || plan == null || result != null) ? null : _execute,
                    child: Text(_executing ? '迁移并验证中…' : '确认执行并自动验证'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statChip(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text('$label $value', style: const TextStyle(fontSize: 12.5)),
    );
  }

  Widget _buildDomainCard(Map<String, dynamic> domain) {
    final scheme = Theme.of(context).colorScheme;
    final records = asMapList(domain['records']);
    final errors = domain['errors'] is List ? domain['errors'] as List : const [];
    final warnings = domain['warnings'] is List ? domain['warnings'] as List : const [];
    final verification = domain['verification'] is Map ? Map<String, dynamic>.from(domain['verification'] as Map) : null;
    final missing = verification == null ? const [] : asMapList(verification['missing']);
    final mismatched = verification == null ? const [] : asMapList(verification['mismatched']);
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(textOf(domain['domain']), style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 2),
          Text(
            '${domain['domain_action'] == 'create' ? '将自动创建目标域名' : '使用目标已有域名'} · '
            '新增 ${textOf(domain['created'], fallback: '0')} / 更新 ${textOf(domain['updated'], fallback: '0')} / '
            '跳过 ${textOf(domain['skipped'], fallback: '0')} / 已一致 ${textOf(domain['unchanged'], fallback: '0')}',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          if (errors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(errors.join('\n'), style: TextStyle(fontSize: 12, color: scheme.error)),
            ),
          if (warnings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(warnings.join('\n'), style: const TextStyle(fontSize: 12, color: Colors.orange)),
            ),
          if (verification != null) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: (flagOn(verification['verified']) ? Colors.green : scheme.error).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '自动验证：${flagOn(verification['verified']) ? '通过' : '未通过'}（期望 ${textOf(verification['expected'], fallback: '0')} · 匹配 ${textOf(verification['matched'], fallback: '0')}）',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: flagOn(verification['verified']) ? Colors.green : scheme.error,
                    ),
                  ),
                  if ((verification['message']?.toString() ?? '').isNotEmpty)
                    Text(textOf(verification['message']),
                        style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
                  ...missing.map((rec) => Text(
                        '缺失：${textOf(rec['name'])} ${textOf(rec['type'])} ${textOf(rec['value'])}',
                        style: TextStyle(fontSize: 11.5, color: scheme.error),
                      )),
                  ...mismatched.map((rec) => Text(
                        '不一致：${textOf(rec['name'])} ${textOf(rec['type'])} 期望 ${textOf(rec['value'])}（${textOf(rec['message'])}）',
                        style: TextStyle(fontSize: 11.5, color: scheme.error),
                      )),
                ],
              ),
            ),
          ],
          if (records.isNotEmpty) ...[
            const Divider(height: 16),
            ...records.map((rec) {
              final action = rec['action'];
              final priority = intOf(rec['priority']) ?? 0;
              final oldValue = textOf(rec['old_value']);
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: _actionColor(context, action),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(_actionLabel(action),
                          style: const TextStyle(fontSize: 10.5, color: Colors.white)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${textOf(rec['name'])} ${textOf(rec['type'])} '
                        '${action == 'update' && oldValue.isNotEmpty ? '$oldValue → ' : ''}${textOf(rec['value'])}'
                        '${priority > 0 ? ' (优先级 $priority)' : ''}'
                        '${(rec['message']?.toString() ?? '').isNotEmpty ? ' · ${rec['message']}' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
