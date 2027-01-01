import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'dns_common.dart';

class DnsBackupTab extends ConsumerStatefulWidget {
  const DnsBackupTab({super.key});

  @override
  ConsumerState<DnsBackupTab> createState() => _DnsBackupTabState();
}

class _DnsBackupTabState extends ConsumerState<DnsBackupTab>
    with AutomaticKeepAliveClientMixin {
  int _page = 1;
  static const _limit = 15;
  List<Map<String, dynamic>> _items = [];
  int _total = 0;
  bool _loading = true;
  String? _error;
  final Set<int> _busy = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            '/admin/resource/dns_backup/list',
            params: {'page': _page, 'limit': _limit},
          );
      if (!mounted) return;
      setState(() {
        _items = asMapList(data['data']);
        _total = intOf(data['total']) ?? _items.length;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _createBackup() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _BackupCreateDialog(),
    );
    if (result == null || !mounted) return;
    final errors = result['errors'];
    final errorList = errors is List ? errors : const [];
    final summary = '备份已创建：${textOf(result['accounts'], fallback: '0')} 个账号 / '
        '${textOf(result['domains'], fallback: '0')} 个域名 / '
        '${textOf(result['records'], fallback: '0')} 条记录';
    showSnack(
      context,
      errorList.isEmpty ? summary : '$summary，但有 ${errorList.length} 条警告',
    );
    _page = 1;
    await _load(silent: true);
  }

  Future<void> _openPreview(Map<String, dynamic> row) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _BackupPreviewDialog(row: row),
    );
    if (mounted) await _load(silent: true);
  }

  Future<void> _remove(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null || _busy.contains(id)) return;
    final ok = await confirmAction(
      context,
      title: '删除备份',
      message: '确定删除备份「${textOf(row['name'])}」吗？删除后不可恢复，也不会影响线上 DNS 记录。',
      danger: true,
      confirmText: '删除',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(id));
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/dns_backup/delete',
            {'id': id},
          );
      if (mounted) showSnack(context, '备份已删除');
      await _load(silent: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final scheme = Theme.of(context).colorScheme;
    final totalPages = _total <= 0 ? 1 : ((_total + _limit - 1) ~/ _limit);
    final hasMore = _page < totalPages;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '快照全部 DNS 账号配置、域名与解析记录；恢复时调用服务商 API 比对，相同不改、不同按备份恢复。',
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _createBackup,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('新建备份'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _loading ? null : () => _load(),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('刷新'),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _load(silent: true),
            child: _loading && _items.isEmpty
                ? ListView(children: const [
                    SizedBox(height: 120),
                    Center(child: CircularProgressIndicator()),
                  ])
                : _error != null && _items.isEmpty
                    ? ListView(children: [
                        const SizedBox(height: 60),
                        ErrorRetry(message: _error!, onRetry: _load),
                      ])
                    : _items.isEmpty
                        ? ListView(children: const [
                            SizedBox(height: 60),
                            EmptyHint('暂无备份，点击「新建备份」创建第一份快照'),
                          ])
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                            itemCount: _items.length,
                            itemBuilder: (_, i) => _buildCard(_items[i]),
                          ),
          ),
        ),
        SafeArea(
          top: false,
          child: PagerBar(
            page: _page,
            hasMore: hasMore,
            loading: _loading,
            summary: '共 $_total 条 · 第 $_page / $totalPages 页',
            onPrev: () {
              if (_page <= 1 || _loading) return;
              setState(() => _page--);
              _load();
            },
            onNext: () {
              if (!hasMore || _loading) return;
              setState(() => _page++);
              _load();
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCard(Map<String, dynamic> row) {
    final scheme = Theme.of(context).colorScheme;
    final id = intOf(row['id']) ?? 0;
    final errors = row['errors'];
    final errorList = errors is List ? errors : const [];
    final busy = _busy.contains(id);
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  textOf(row['name'], fallback: '备份 #$id'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
              Text('#$id',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ],
          ),
          if ((row['remark']?.toString() ?? '').isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(row['remark'].toString(),
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ],
          if (errorList.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: InkWell(
                onTap: () => showMessageDialog(
                  context,
                  title: '备份警告',
                  message: errorList.join('\n'),
                  copyLabel: '复制全部',
                ),
                child: Text(
                  '有 ${errorList.length} 条备份警告（点击查看）',
                  style: const TextStyle(fontSize: 12, color: Colors.orange),
                ),
              ),
            ),
          const Divider(height: 16),
          MetaRow(
            '内容统计',
            '账号 ${textOf(row['accounts'], fallback: '0')} / 域名 ${textOf(row['domains'], fallback: '0')} / 记录 ${textOf(row['records'], fallback: '0')}',
          ),
          MetaRow('大小', formatBytes(row['size_bytes'])),
          MetaRow('创建人', textOf(row['created_by'])),
          MetaRow('创建时间', formatDateTime(row['created_at'])),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: () => _openPreview(row),
                icon: const Icon(Icons.restore, size: 16),
                label: const Text('预览恢复'),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: scheme.error),
                onPressed: busy ? null : () => _remove(row),
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('删除'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BackupCreateDialog extends ConsumerStatefulWidget {
  const _BackupCreateDialog();

  @override
  ConsumerState<_BackupCreateDialog> createState() => _BackupCreateDialogState();
}

class _BackupCreateDialogState extends ConsumerState<_BackupCreateDialog> {
  final _name = TextEditingController();
  final _remark = TextEditingController();
  bool _creating = false;

  @override
  void dispose() {
    _name.dispose();
    _remark.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      final data = await ref.read(apiClientProvider).postSlow<Map<String, dynamic>>(
            '/admin/dns_backup/create',
            {
              'name': _name.text.trim(),
              'remark': _remark.text.trim(),
            },
          );
      if (mounted) Navigator.of(context).pop(data);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新建 DNS 备份'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('将实时拉取所有启用账号的域名与解析记录，备份过程不会修改线上 DNS。',
                style: TextStyle(fontSize: 12.5)),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              enabled: !_creating,
              decoration: const InputDecoration(
                labelText: '备份名称（可选，留空自动生成）',
                hintText: '例如：迁移前备份',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _remark,
              enabled: !_creating,
              decoration: const InputDecoration(
                labelText: '备注（可选）',
                hintText: '记录本次备份原因',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _creating ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _creating ? null : _submit,
          child: Text(_creating ? '备份中…' : '开始备份'),
        ),
      ],
    );
  }
}

class _BackupPreviewDialog extends ConsumerStatefulWidget {
  const _BackupPreviewDialog({required this.row});

  final Map<String, dynamic> row;

  @override
  ConsumerState<_BackupPreviewDialog> createState() =>
      _BackupPreviewDialogState();
}

class _BackupPreviewDialogState extends ConsumerState<_BackupPreviewDialog> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _plan;
  bool _restoring = false;
  Map<String, dynamic>? _result;

  int get _backupId => intOf(widget.row['id']) ?? 0;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  Future<void> _loadPreview() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final plan = await ref
          .read(apiClientProvider)
          .postSlow<Map<String, dynamic>>('/admin/dns_backup/preview', {'id': _backupId});
      if (!mounted) return;
      setState(() {
        _plan = plan;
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

  int _totalChanges() {
    final plan = _plan;
    if (plan == null) return 0;
    return (intOf(plan['total_create']) ?? 0) +
        (intOf(plan['total_update']) ?? 0) +
        (intOf(plan['total_delete']) ?? 0);
  }

  Future<void> _restore() async {
    final plan = _plan;
    if (plan == null || _restoring) return;
    if (_totalChanges() == 0) {
      showSnack(context, '远端记录与备份完全一致，无需恢复');
      return;
    }
    final ok = await confirmAction(
      context,
      title: '确认恢复 DNS 备份',
      message: '将按备份「${textOf(widget.row['name'])}」调用服务商 API 恢复远端解析记录：'
          '新建 ${textOf(plan['total_create'], fallback: '0')} 条、更新 ${textOf(plan['total_update'], fallback: '0')} 条、删除 ${textOf(plan['total_delete'], fallback: '0')} 条。'
          '此操作会直接修改线上 DNS，确定继续？',
      danger: true,
      confirmText: '确认恢复',
    );
    if (!ok || !mounted) return;
    setState(() => _restoring = true);
    try {
      final result = await ref
          .read(apiClientProvider)
          .postSlow<Map<String, dynamic>>('/admin/dns_backup/restore', {'id': _backupId});
      if (!mounted) return;
      final errors = result['errors'];
      final errorList = errors is List ? errors : const [];
      final summary = '恢复完成：新建 ${textOf(result['created'], fallback: '0')} / 更新 ${textOf(result['updated'], fallback: '0')} / 删除 ${textOf(result['deleted'], fallback: '0')}'
          '${errorList.isEmpty ? '' : '，存在 ${errorList.length} 条错误'}';
      showSnack(context, summary, error: errorList.isNotEmpty);
      setState(() => _result = result);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final plan = _plan;
    final changes = _totalChanges();
    final result = _result;
    final topErrors = (plan?['errors'] is List) ? (plan!['errors'] as List) : const [];
    final domains = asMapList(plan?['domains']).where((domain) {
      final create = asMapList(domain['to_create']);
      final update = asMapList(domain['to_update']);
      final deletes = asMapList(domain['to_delete']);
      final errors = domain['errors'];
      final errList = errors is List ? errors : const [];
      return create.isNotEmpty || update.isNotEmpty || deletes.isNotEmpty || errList.isNotEmpty;
    }).toList();
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 760),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('恢复预览 · ${textOf(widget.row['name'])}',
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text('仅比对不修改；确认后才会调用服务商 API 执行恢复',
                            style: TextStyle(
                                fontSize: 11.5, color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: _restoring ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('正在拉取远端记录并比对差异…'),
                        ],
                      ),
                    )
                  : _error != null
                      ? ErrorRetry(message: _error!, onRetry: _loadPreview)
                      : plan == null
                          ? const EmptyHint('暂无恢复计划')
                          : ListView(
                              padding: const EdgeInsets.all(12),
                              children: [
                                _buildSummary(scheme, plan),
                                if (result != null) ...[
                                  const SizedBox(height: 12),
                                  _buildResultBox(scheme, result),
                                ],
                                if (topErrors.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  for (final err in topErrors)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Text('• $err',
                                          style: TextStyle(
                                              fontSize: 12, color: scheme.error)),
                                    ),
                                ],
                                const SizedBox(height: 12),
                                if (domains.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 24),
                                    child: Center(
                                      child: Text(
                                        '远端记录与备份完全一致，无需恢复。',
                                        style: TextStyle(
                                            fontSize: 13,
                                            color: scheme.onSurfaceVariant),
                                      ),
                                    ),
                                  )
                                else
                                  ...domains.map(_buildDomainCard),
                              ],
                            ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _restoring ? null : () => Navigator.of(context).pop(),
                      child: const Text('关闭'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: scheme.error),
                      onPressed: (_loading ||
                              _restoring ||
                              plan == null ||
                              result != null ||
                              changes == 0)
                          ? null
                          : _restore,
                      child: Text(_restoring ? '恢复中…' : '确认恢复'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummary(ColorScheme scheme, Map<String, dynamic> plan) {
    final stats = [
      ('将新建', textOf(plan['total_create'], fallback: '0'), Colors.green),
      ('将更新', textOf(plan['total_update'], fallback: '0'), Colors.orange),
      ('将删除', textOf(plan['total_delete'], fallback: '0'), scheme.error),
      ('已一致', textOf(plan['total_unchanged'], fallback: '0'), null),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final width = (constraints.maxWidth - spacing) / 2;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: stats.map((stat) {
            return SizedBox(
              width: width,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(stat.$1,
                        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 2),
                    Text(
                      stat.$2,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: stat.$3,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildResultBox(ColorScheme scheme, Map<String, dynamic> result) {
    final errors = result['errors'];
    final errorList = errors is List ? errors : const [];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.green.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.check_circle_outline, size: 16, color: Colors.green),
              SizedBox(width: 6),
              Text('恢复执行结果',
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '新建 ${textOf(result['created'], fallback: '0')} 条 · '
            '更新 ${textOf(result['updated'], fallback: '0')} 条 · '
            '删除 ${textOf(result['deleted'], fallback: '0')} 条 · '
            '已一致 ${textOf(result['unchanged'], fallback: '0')} 条',
            style: const TextStyle(fontSize: 12.5),
          ),
          for (final err in errorList)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• $err',
                  style: TextStyle(fontSize: 12, color: scheme.error)),
            ),
        ],
      ),
    );
  }

  Widget _buildDomainCard(Map<String, dynamic> domain) {
    final scheme = Theme.of(context).colorScheme;
    final errors = domain['errors'];
    final errorList = errors is List ? errors : const [];
    final creates = asMapList(domain['to_create']);
    final updates = asMapList(domain['to_update']);
    final deletes = asMapList(domain['to_delete']);
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            textOf(domain['domain']),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 2),
          Text(
            '${textOf(domain['account_name'])}（${textOf(domain['provider'])}） · 已一致 ${textOf(domain['unchanged'], fallback: '0')} 条',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          if (errorList.isNotEmpty) ...[
            const SizedBox(height: 4),
            for (final err in errorList)
              Text('• $err', style: TextStyle(fontSize: 12, color: scheme.error)),
          ],
          const SizedBox(height: 8),
          for (final change in creates) _changeTile('新增', Colors.green, change),
          for (final change in updates) _changeTile('更新', Colors.orange, change),
          for (final change in deletes) _changeTile('删除', scheme.error, change),
        ],
      ),
    );
  }

  Widget _changeTile(String tag, Color color, Map<String, dynamic> change) {
    final scheme = Theme.of(context).colorScheme;
    final oldValue = change['old_value']?.toString() ?? '';
    final value = change['value']?.toString() ?? '';
    final oldTtl = intOf(change['old_ttl']);
    final ttl = intOf(change['ttl']);
    final oldEnabled = change['old_enabled']?.toString();
    final enabled = change['enabled']?.toString();
    String enabledText(dynamic v) => v?.toString() == '0' ? '停用' : '启用';
    final extras = <String>[];
    if (tag == '更新') {
      if (oldTtl != null && oldTtl != ttl) extras.add('TTL $oldTtl → $ttl');
      if (oldEnabled != null && enabledText(oldEnabled) != enabledText(enabled)) {
        extras.add('${enabledText(oldEnabled)} → ${enabledText(enabled)}');
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(tag,
                    style: const TextStyle(fontSize: 10, color: Colors.white)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${textOf(change['name'])} ${textOf(change['type'])}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          SelectableText(
            tag == '更新' && oldValue.isNotEmpty ? '$oldValue → $value' : value,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
          ),
          Text(
            'TTL ${ttl ?? '—'} · 线路 ${textOf(change['line'], fallback: '默认')} · ${enabledText(enabled)}'
            '${extras.isEmpty ? '' : ' · ${extras.join(' · ')}'}',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
