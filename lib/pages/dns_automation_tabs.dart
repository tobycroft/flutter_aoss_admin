import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'dns_common.dart';

String _syncStatusLabel(dynamic status) {
  final text = status?.toString().toLowerCase() ?? '';
  if (text == 'success' || text == 'ok' || text == '1') return '成功';
  if (text.isEmpty) return '未执行';
  return '失败';
}

bool? _syncStatusOk(dynamic status) {
  final text = status?.toString().toLowerCase() ?? '';
  if (text.isEmpty) return null;
  return text == 'success' || text == 'ok' || text == '1';
}

// ---------------------------------------------------------------------------
// 自动同步任务
// ---------------------------------------------------------------------------

class DnsSyncTab extends ConsumerStatefulWidget {
  const DnsSyncTab({super.key, required this.onOpenLogs});

  final void Function(int syncId, String name) onOpenLogs;

  @override
  ConsumerState<DnsSyncTab> createState() => _DnsSyncTabState();
}

class _DnsSyncTabState extends ConsumerState<DnsSyncTab>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  String _query = '';
  int _page = 1;
  static const _limit = 20;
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

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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
            '/admin/resource/dns_sync/list',
            params: {'page': _page, 'limit': _limit, 'search': _query},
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

  void _applySearch() {
    _query = _search.text.trim();
    _page = 1;
    _load();
  }

  Future<void> _openForm([Map<String, dynamic>? row]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => _DnsSyncFormPage(initial: row)),
    );
    if (saved == true && mounted) {
      showSnack(context, row == null ? '同步任务已创建' : '同步任务已更新');
      await _load(silent: true);
    }
  }

  Future<void> _toggle(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null || _busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/dns_sync/toggle',
            {'id': id},
          );
      if (mounted) showSnack(context, flagOn(row['status']) ? '已停用该任务' : '已启用该任务');
      await _load(silent: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _runNow(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null || _busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await ref
          .read(apiClientProvider)
          .postSlow<dynamic>('/admin/dns_sync/run', {'id': id});
      if (mounted) showSnack(context, '同步完成');
      await _load(silent: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
      await _load(silent: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _remove(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null) return;
    final ok = await confirmAction(
      context,
      title: '删除同步任务',
      message: '确定删除同步任务「${textOf(row['name'])}」吗？此操作不可撤销。',
      danger: true,
      confirmText: '删除',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(id));
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/dns_sync/delete',
            {'id': id},
          );
      if (mounted) showSnack(context, '已删除');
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
    final totalPages = _total <= 0 ? 1 : ((_total + _limit - 1) ~/ _limit);
    final hasMore = _page < totalPages;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: DnsSearchBar(
                  controller: _search,
                  hint: '搜索任务名称 / 域名 / 主机记录',
                  loading: _loading,
                  onSubmit: _applySearch,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: '刷新',
                onPressed: _loading ? null : () => _load(),
                icon: const Icon(Icons.refresh),
              ),
              FilledButton.tonal(
                onPressed: () => _openForm(),
                child: const Text('新建'),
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
                            EmptyHint('暂无同步任务'),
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
    final enabled = flagOn(row['status']);
    final busy = _busy.contains(id);
    final lastError = row['last_error']?.toString() ?? '';
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  textOf(row['name'], fallback: '任务 #$id'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
              Switch(
                value: enabled,
                onChanged: busy ? null : (_) => _toggle(row),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusPill(textOf(row['record_type']), ok: null),
              StatusPill(enabled ? '启用' : '停用', ok: enabled),
              StatusPill(
                _syncStatusLabel(row['last_status']),
                ok: _syncStatusOk(row['last_status']),
              ),
              Text('#$id',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ],
          ),
          const Divider(height: 16),
          MetaRow(
            '源记录',
            '${textOf(row['src_account_name'])} · ${textOf(row['src_domain'])} · ${textOf(row['src_record'])}',
          ),
          MetaRow(
            '目标记录',
            '${textOf(row['dst_account_name'])} · ${textOf(row['dst_domain'])} · ${textOf(row['dst_record'])}',
          ),
          MetaRow('同步间隔', '${textOf(row['interval_sec'])} 秒'),
          MetaRow('上次执行', formatDateTime(row['last_run'])),
          MetaRow('当前值', textOf(row['last_value']), mono: true),
          if (lastError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 96,
                    child: Text('上次错误',
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                  ),
                  Expanded(
                    child: Text(
                      lastError,
                      style: TextStyle(fontSize: 12, color: scheme.error),
                    ),
                  ),
                ],
              ),
            ),
          if ((row['remark']?.toString() ?? '').isNotEmpty)
            MetaRow('备注', textOf(row['remark'])),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 2,
            children: [
              TextButton.icon(
                onPressed: busy ? null : () => _runNow(row),
                icon: const Icon(Icons.play_arrow, size: 16),
                label: const Text('立即同步'),
              ),
              TextButton.icon(
                onPressed: () => widget.onOpenLogs(id, textOf(row['name'])),
                icon: const Icon(Icons.list_alt_outlined, size: 16),
                label: const Text('查看日志'),
              ),
              TextButton.icon(
                onPressed: busy ? null : () => _openForm(row),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('编辑'),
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

class _DnsSyncFormPage extends ConsumerStatefulWidget {
  const _DnsSyncFormPage({this.initial});

  final Map<String, dynamic>? initial;

  @override
  ConsumerState<_DnsSyncFormPage> createState() => _DnsSyncFormPageState();
}

class _DnsSyncFormPageState extends ConsumerState<_DnsSyncFormPage> {
  final _name = TextEditingController();
  final _srcAccountId = TextEditingController();
  final _dstAccountId = TextEditingController();
  final _srcDomain = TextEditingController();
  final _dstDomain = TextEditingController();
  final _srcRecord = TextEditingController();
  final _dstRecord = TextEditingController();
  final _interval = TextEditingController();
  final _remark = TextEditingController();

  String _recordType = 'A';
  String _status = '1';
  bool _saving = false;
  bool _initializing = true;
  List<Map<String, dynamic>> _accounts = [];
  final Map<String, List<Map<String, dynamic>>> _domainOptions = {'src': [], 'dst': []};
  final Map<String, List<String>> _recordOptions = {'src': [], 'dst': []};
  final Map<String, bool> _domainManual = {'src': false, 'dst': false};

  bool get _isEdit => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final row = widget.initial;
    _name.text = row?['name']?.toString() ?? '';
    _srcAccountId.text = row?['src_account_id']?.toString() ?? '';
    _dstAccountId.text = row?['dst_account_id']?.toString() ?? '';
    _srcDomain.text = row?['src_domain']?.toString() ?? '';
    _dstDomain.text = row?['dst_domain']?.toString() ?? '';
    _srcRecord.text = row?['src_record']?.toString() ?? '';
    _dstRecord.text = row?['dst_record']?.toString() ?? '';
    _recordType = (row?['record_type']?.toString() ?? 'A').toUpperCase();
    if (_recordType != 'A' && _recordType != 'AAAA') _recordType = 'A';
    _interval.text = row == null
        ? '300'
        : textOf(row['interval_sec'], fallback: '300');
    _remark.text = row?['remark']?.toString() ?? '';
    _status = row == null ? '1' : (flagOn(row['status']) ? '1' : '0');
    _init();
  }

  Future<void> _init() async {
    await _loadAccounts();
    for (final side in ['src', 'dst']) {
      if (_accountController(side).text.isNotEmpty) {
        await _loadDomains(side);
      }
    }
    if (mounted) setState(() => _initializing = false);
  }

  TextEditingController _accountController(String side) =>
      side == 'src' ? _srcAccountId : _dstAccountId;

  TextEditingController _domainController(String side) =>
      side == 'src' ? _srcDomain : _dstDomain;

  TextEditingController _recordController(String side) =>
      side == 'src' ? _srcRecord : _dstRecord;

  @override
  void dispose() {
    _name.dispose();
    _srcAccountId.dispose();
    _dstAccountId.dispose();
    _srcDomain.dispose();
    _dstDomain.dispose();
    _srcRecord.dispose();
    _dstRecord.dispose();
    _interval.dispose();
    _remark.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    try {
      final data = await ref
          .read(apiClientProvider)
          .get<dynamic>('/admin/dns_account/options');
      if (mounted) setState(() => _accounts = asMapList(data));
    } catch (_) {
      if (mounted) setState(() => _accounts = []);
    }
  }

  Future<void> _loadDomains(String side) async {
    final accountId = _accountController(side).text.trim();
    _domainOptions[side] = [];
    _recordOptions[side] = [];
    _domainManual[side] = false;
    if (accountId.isEmpty) {
      if (mounted) setState(() {});
      return;
    }
    try {
      final data = await ref.read(apiClientProvider).get<dynamic>(
            '/admin/dns_sync/domain_options',
            params: {'account_id': accountId},
          );
      if (!mounted) return;
      final list = asMapList(data)
          .where((item) => (item['name']?.toString() ?? '').isNotEmpty)
          .toList();
      setState(() {
        _domainOptions[side] = list;
        final current = _domainController(side).text.trim();
        if (current.isNotEmpty &&
            !list.any((item) => item['name']?.toString() == current)) {
          _domainManual[side] = true;
        }
      });
      if (_domainController(side).text.trim().isNotEmpty) {
        await _loadRecords(side);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _domainOptions[side] = [];
        _domainManual[side] = _domainController(side).text.trim().isNotEmpty;
      });
    }
  }

  Future<void> _loadRecords(String side) async {
    final accountId = _accountController(side).text.trim();
    final domain = _domainController(side).text.trim();
    _recordOptions[side] = [];
    if (accountId.isEmpty || domain.isEmpty) {
      if (mounted) setState(() {});
      return;
    }
    try {
      final data = await ref.read(apiClientProvider).get<dynamic>(
            '/admin/dns_sync/record_options',
            params: {'account_id': accountId, 'domain': domain, 'type': _recordType},
          );
      if (!mounted) return;
      final names = <String>{};
      for (final item in asMapList(data)) {
        final name = item['name']?.toString() ?? '';
        if (name.isNotEmpty) names.add(name);
      }
      setState(() => _recordOptions[side] = names.toList());
    } catch (_) {
      if (mounted) setState(() => _recordOptions[side] = []);
    }
  }

  void _onAccountChanged(String side, String? value) {
    setState(() {
      _accountController(side).text = value ?? '';
      _domainController(side).text = '';
      _recordController(side).text = '';
      _domainManual[side] = false;
      _recordOptions[side] = [];
    });
    _loadDomains(side);
  }

  void _onDomainPicked(String side, String? value) {
    if (value == '__manual__') {
      setState(() {
        _domainManual[side] = true;
        _domainController(side).text = '';
        _recordOptions[side] = [];
      });
      return;
    }
    setState(() {
      _domainManual[side] = false;
      _domainController(side).text = value ?? '';
    });
    _loadRecords(side);
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      showSnack(context, '请填写任务名称', error: true);
      return;
    }
    final srcAccount = int.tryParse(_srcAccountId.text.trim());
    final dstAccount = int.tryParse(_dstAccountId.text.trim());
    final srcDomain = _srcDomain.text.trim();
    final dstDomain = _dstDomain.text.trim();
    final srcRecord = _srcRecord.text.trim();
    final dstRecord = _dstRecord.text.trim();
    final interval = int.tryParse(_interval.text.trim());
    if (srcAccount == null || srcAccount <= 0) {
      showSnack(context, '请选择源账号', error: true);
      return;
    }
    if (srcDomain.isEmpty) {
      showSnack(context, '请填写源域名', error: true);
      return;
    }
    if (srcRecord.isEmpty) {
      showSnack(context, '请填写源主机记录', error: true);
      return;
    }
    if (dstAccount == null || dstAccount <= 0) {
      showSnack(context, '请选择目标账号', error: true);
      return;
    }
    if (dstDomain.isEmpty) {
      showSnack(context, '请填写目标域名', error: true);
      return;
    }
    if (dstRecord.isEmpty) {
      showSnack(context, '请填写目标主机记录', error: true);
      return;
    }
    if (interval == null || interval < 30) {
      showSnack(context, '同步间隔需为不小于 30 的整数（秒）', error: true);
      return;
    }
    final id = widget.initial == null ? null : intOf(widget.initial!['id']);
    final body = <String, dynamic>{
      'id': ?id,
      'name': name,
      'record_type': _recordType,
      'src_account_id': srcAccount,
      'src_domain': srcDomain,
      'src_record': srcRecord,
      'dst_account_id': dstAccount,
      'dst_domain': dstDomain,
      'dst_record': dstRecord,
      'interval_sec': interval,
      'status': _status,
      'remark': _remark.text.trim(),
    };
    setState(() => _saving = true);
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/dns_sync/${_isEdit ? 'update' : 'create'}',
            body,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<DropdownMenuItem<String>> _accountItems() {
    return _accounts.map((item) {
      final id = '${item['id']}';
      return DropdownMenuItem(
        value: id,
        child: Text(
          '${item['name']}（${dnsProviderLabel(item['provider']?.toString() ?? '')}）',
          overflow: TextOverflow.ellipsis,
        ),
      );
    }).toList();
  }

  Widget _buildSide(String side, String label, String hint) {
    final account = _accountController(side).text.trim();
    final manual = _domainManual[side] ?? false;
    final options = _domainOptions[side] ?? const <Map<String, dynamic>>[];
    final domain = _domainController(side).text.trim();
    final accountItems = _accountItems();
    if (account.isNotEmpty &&
        !_accounts.any((item) => '${item['id']}' == account)) {
      accountItems.add(DropdownMenuItem(
        value: account,
        child: Text('当前账号 #$account', overflow: TextOverflow.ellipsis),
      ));
    }
    final domainItems = <DropdownMenuItem<String>>[
      DropdownMenuItem(
        value: '',
        child: Text(options.isEmpty ? '请先选择 DNS 账号' : '请选择域名',
            overflow: TextOverflow.ellipsis),
      ),
      ...options.map((item) => DropdownMenuItem(
            value: item['name']?.toString() ?? '',
            child: Text(
              '${item['name']}（${item['records'] ?? '—'} 条记录）',
              overflow: TextOverflow.ellipsis,
            ),
          )),
      const DropdownMenuItem(value: '__manual__', child: Text('手动输入域名…')),
    ];
    final suggestions = _recordOptions[side] ?? const <String>[];
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            DnsSelectField<String>(
              label: '账号 *',
              value: account.isEmpty ? null : account,
              items: accountItems,
              hint: '请选择 DNS 账号',
              onChanged: (value) => _onAccountChanged(side, value),
            ),
            if (!manual)
              DnsSelectField<String>(
                label: '域名 *',
                value: domain.isEmpty ? '' : domain,
                items: domainItems,
                onChanged: (value) => _onDomainPicked(side, value),
              )
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: dnsTextField(
                      label: '域名 *',
                      controller: _domainController(side),
                      helper: '输入完整域名后回车，可加载主机记录建议',
                      onSubmitted: (_) => _loadRecords(side),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 6, top: 4),
                    child: TextButton(
                      onPressed: () {
                        setState(() {
                          _domainManual[side] = false;
                          _domainController(side).text = '';
                          _recordOptions[side] = [];
                        });
                      },
                      child: const Text('返回选择'),
                    ),
                  ),
                ],
              ),
            ],
            dnsTextField(
              label: '$hint主机记录 *',
              controller: _recordController(side),
              helper: '@ 根记录 / 自定义主机头',
            ),
            if (suggestions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Text('已有记录：',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        )),
                    ...suggestions.take(20).map((name) => ActionChip(
                          label: Text(name, style: const TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            _recordController(side).text = name;
                            setState(() {});
                          },
                        )),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '编辑同步任务' : '新建同步任务'),
        actions: [
          TextButton(
            onPressed: (_saving || _initializing) ? null : _save,
            child: Text(_saving ? '保存中…' : '保存'),
          ),
        ],
      ),
      body: _initializing
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                dnsTextField(label: '任务名称 *', controller: _name),
                DnsSelectField<String>(
                  label: '记录类型 *',
                  value: _recordType,
                  items: const [
                    DropdownMenuItem(value: 'A', child: Text('A')),
                    DropdownMenuItem(value: 'AAAA', child: Text('AAAA')),
                  ],
                  onChanged: (value) {
                    setState(() => _recordType = value ?? 'A');
                    for (final side in ['src', 'dst']) {
                      if (_domainController(side).text.trim().isNotEmpty) {
                        _loadRecords(side);
                      }
                    }
                  },
                ),
                dnsTextField(
                  label: '同步间隔（秒）*',
                  controller: _interval,
                  keyboardType: TextInputType.number,
                  helper: '最小 30 秒，默认 300',
                ),
                DnsSelectField<String>(
                  label: '状态',
                  value: _status,
                  items: const [
                    DropdownMenuItem(value: '1', child: Text('启用')),
                    DropdownMenuItem(value: '0', child: Text('停用')),
                  ],
                  onChanged: (value) => setState(() => _status = value ?? '1'),
                ),
                dnsTextField(label: '备注', controller: _remark),
                const SizedBox(height: 8),
                _buildSide('src', '源记录', '源'),
                _buildSide('dst', '目标记录', '目标'),
                const SizedBox(height: 4),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: Text(_isEdit ? '保存修改' : '创建任务'),
                ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// 同步日志
// ---------------------------------------------------------------------------

class DnsSyncLogTab extends ConsumerStatefulWidget {
  const DnsSyncLogTab({super.key});

  @override
  ConsumerState<DnsSyncLogTab> createState() => _DnsSyncLogTabState();
}

class _DnsSyncLogTabState extends ConsumerState<DnsSyncLogTab>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  String _query = '';
  String _success = '';
  int _page = 1;
  static const _limit = 20;
  List<Map<String, dynamic>> _items = [];
  int _total = 0;
  bool _loading = true;
  String? _error;
  DnsSyncLogFilter? _filter;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _filter = ref.read(dnsSyncLogFilterProvider);
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final filter = _filter;
      final data = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            '/admin/resource/dns_sync_log/list',
            params: {
              'page': _page,
              'limit': _limit,
              'search': _query,
              if (_success.isNotEmpty) 'success': _success,
              if (filter != null) 'sync_id': filter.syncId,
            },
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

  void _reloadFirst() {
    _page = 1;
    _load();
  }

  void _applySearch() {
    _query = _search.text.trim();
    _reloadFirst();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<DnsSyncLogFilter?>(dnsSyncLogFilterProvider, (prev, next) {
      if (next?.syncId == _filter?.syncId) return;
      _filter = next;
      _page = 1;
      Future.microtask(() {
        if (mounted) _load();
      });
    });
    final scheme = Theme.of(context).colorScheme;
    final totalPages = _total <= 0 ? 1 : ((_total + _limit - 1) ~/ _limit);
    final hasMore = _page < totalPages;
    final filter = _filter;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
          child: Column(
            children: [
              if (filter != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '已按任务 ${filter.name}（ID ${filter.syncId}）过滤',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ),
                      TextButton(
                        onPressed: () => ref
                            .read(dnsSyncLogFilterProvider.notifier)
                            .state = null,
                        child: const Text('显示全部'),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: DnsSearchBar(
                      controller: _search,
                      hint: '搜索源值 / 目标值 / 说明',
                      loading: _loading,
                      onSubmit: _applySearch,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: '刷新',
                    onPressed: _loading ? null : () => _load(),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('全部结果'),
                    selected: _success.isEmpty,
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _success = '');
                            _reloadFirst();
                          },
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('成功'),
                    selected: _success == '1',
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _success = '1');
                            _reloadFirst();
                          },
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('失败'),
                    selected: _success == '0',
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _success = '0');
                            _reloadFirst();
                          },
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
                            EmptyHint('暂无同步日志'),
                          ])
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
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
    final ok = flagOn(row['success']);
    final message = row['message']?.toString() ?? '';
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('#${textOf(row['id'])}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(width: 8),
              Text('任务 #${textOf(row['sync_id'])}', style: const TextStyle(fontSize: 12)),
              const SizedBox(width: 8),
              StatusPill(ok ? '成功' : '失败', ok: ok),
              const Spacer(),
              Text(formatDateTime(row['create_time']),
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 6),
          MetaRow('源记录值', textOf(row['source_value']), mono: true),
          MetaRow('目标记录值', textOf(row['target_value']), mono: true),
          if (message.isNotEmpty)
            MetaRow('说明', message),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Callback 设定
// ---------------------------------------------------------------------------

class DnsCallbackTab extends ConsumerStatefulWidget {
  const DnsCallbackTab({super.key});

  @override
  ConsumerState<DnsCallbackTab> createState() => _DnsCallbackTabState();
}

class _DnsCallbackTabState extends ConsumerState<DnsCallbackTab>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  String _query = '';
  int _page = 1;
  static const _limit = 20;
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

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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
            '/admin/resource/dns_callback/list',
            params: {'page': _page, 'limit': _limit, 'search': _query},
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

  void _applySearch() {
    _query = _search.text.trim();
    _page = 1;
    _load();
  }

  Future<void> _openForm([Map<String, dynamic>? row]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => _DnsCallbackFormPage(initial: row)),
    );
    if (saved == true && mounted) {
      showSnack(context, row == null ? 'Callback 设定已创建' : 'Callback 设定已更新');
      await _load(silent: true);
    }
  }

  Future<void> _toggle(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null || _busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/dns_callback/toggle',
            {'id': id},
          );
      if (mounted) showSnack(context, flagOn(row['status']) ? '已停用该设定' : '已启用该设定');
      await _load(silent: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _regenerate(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null || _busy.contains(id)) return;
    final ok = await confirmAction(
      context,
      title: '重新生成 Token',
      message: '旧 token 会立即失效，所有使用该 token 的 ddns-go 配置都需要同步更新。确定继续吗？',
      danger: true,
      confirmText: '重新生成',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(id));
    try {
      final data = await ref.read(apiClientProvider).post<Map<String, dynamic>>(
            '/admin/dns_callback/regenerate',
            {'id': id},
          );
      if (!mounted) return;
      await showMessageDialog(
        context,
        title: '新 Callback Token',
        hint: '旧令牌已立即失效，请同步更新 ddns-go 的 Callback URL。',
        message: data['token']?.toString() ?? '',
        copyLabel: '复制 Token',
      );
      await _load(silent: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _remove(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null) return;
    final ok = await confirmAction(
      context,
      title: '删除 Callback 设定',
      message: '确定删除设定「${textOf(row['name'])}」吗？删除后使用该 token 的 ddns-go 回调将全部失败。',
      danger: true,
      confirmText: '删除',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(id));
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/dns_callback/delete',
            {'id': id},
          );
      if (mounted) showSnack(context, '已删除');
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
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Column(
            children: [
              DnsCard(
                margin: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text('ddns-go Callback 接入说明',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        TextButton(
                          onPressed: () => showMessageDialog(
                            context,
                            title: 'ddns-go Callback 接入说明',
                            message: buildCallbackGuide(null),
                            copyLabel: '复制全部',
                          ),
                          child: const Text('复制接入说明'),
                        ),
                      ],
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        callbackUrlFor('<token>'),
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'ddns-go「DNS 服务商」选择 Callback，Callback URL 填上方地址，RequestBody 留空（GET）。'
                      '在列表中点击「接入说明」可复制含真实 token 的完整版本。',
                      style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: DnsSearchBar(
                      controller: _search,
                      hint: '搜索设定名称 / 关联域名',
                      loading: _loading,
                      onSubmit: _applySearch,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: '刷新',
                    onPressed: _loading ? null : () => _load(),
                    icon: const Icon(Icons.refresh),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _openForm(),
                    child: const Text('新建'),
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
                            EmptyHint('暂无 Callback 设定'),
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
    final enabled = flagOn(row['status']);
    final busy = _busy.contains(id);
    final token = row['token']?.toString() ?? '';
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  textOf(row['name'], fallback: '设定 #$id'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
              StatusPill(enabled ? '启用' : '停用', ok: enabled),
              const SizedBox(width: 4),
              Switch(
                value: enabled,
                onChanged: busy ? null : (_) => _toggle(row),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text('#$id',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
          const Divider(height: 16),
          MetaRow(
            '目标账号',
            '${textOf(row['account_name'])}（#${textOf(row['account_id'])}）',
          ),
          MetaRow('主域名', textOf(row['domain'])),
          MetaRow('主机记录', textOf(row['record'])),
          const SizedBox(height: 4),
          Text('Callback Token',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 2),
          SelectableText(
            token.isEmpty ? '—' : token,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
          const SizedBox(height: 8),
          MetaRow('最近来源 IP', textOf(row['last_ip'])),
          MetaRow('最近写入值', textOf(row['last_value']), mono: true),
          MetaRow('最近回调', formatDateTime(row['last_time'])),
          if ((row['remark']?.toString() ?? '').isNotEmpty)
            MetaRow('备注', textOf(row['remark'])),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 0,
            children: [
              TextButton(
                onPressed: () => showMessageDialog(
                  context,
                  title: 'ddns-go Callback 接入说明',
                  message: buildCallbackGuide(row),
                  copyLabel: '复制全部',
                ),
                child: const Text('接入说明'),
              ),
              TextButton(
                onPressed: token.isEmpty
                    ? null
                    : () => dnsCopyText(context, token, message: '已复制 Callback Token'),
                child: const Text('复制 Token'),
              ),
              TextButton(
                onPressed: busy ? null : () => _regenerate(row),
                child: const Text('重置 Token'),
              ),
              TextButton(
                onPressed: busy ? null : () => _openForm(row),
                child: const Text('编辑'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: scheme.error),
                onPressed: busy ? null : () => _remove(row),
                child: const Text('删除'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DnsCallbackFormPage extends ConsumerStatefulWidget {
  const _DnsCallbackFormPage({this.initial});

  final Map<String, dynamic>? initial;

  @override
  ConsumerState<_DnsCallbackFormPage> createState() =>
      _DnsCallbackFormPageState();
}

class _DnsCallbackFormPageState extends ConsumerState<_DnsCallbackFormPage> {
  final _name = TextEditingController();
  final _accountId = TextEditingController();
  final _domain = TextEditingController();
  final _record = TextEditingController();
  final _remark = TextEditingController();
  String _status = '1';
  bool _saving = false;
  bool _initializing = true;
  bool _domainManual = false;
  List<Map<String, dynamic>> _accounts = [];
  List<Map<String, dynamic>> _domainOptions = [];
  List<String> _recordOptions = [];

  bool get _isEdit => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final row = widget.initial;
    _name.text = row?['name']?.toString() ?? '';
    _accountId.text = row?['account_id']?.toString() ?? '';
    _domain.text = row?['domain']?.toString() ?? '';
    _record.text = (row?['record']?.toString() ?? '').isEmpty
        ? '@'
        : row!['record'].toString();
    _remark.text = row?['remark']?.toString() ?? '';
    _status = row == null ? '1' : (flagOn(row['status']) ? '1' : '0');
    _init();
  }

  Future<void> _init() async {
    await _loadAccounts();
    if (_accountId.text.trim().isNotEmpty) {
      await _loadDomains();
      if (_domain.text.trim().isNotEmpty) {
        await _loadRecords();
      }
    }
    if (mounted) setState(() => _initializing = false);
  }

  @override
  void dispose() {
    _name.dispose();
    _accountId.dispose();
    _domain.dispose();
    _record.dispose();
    _remark.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    try {
      final data = await ref
          .read(apiClientProvider)
          .get<dynamic>('/admin/dns_account/options');
      if (mounted) setState(() => _accounts = asMapList(data));
    } catch (_) {
      if (mounted) setState(() => _accounts = []);
    }
  }

  Future<void> _loadDomains() async {
    final accountId = _accountId.text.trim();
    _domainOptions = [];
    _recordOptions = [];
    _domainManual = false;
    if (accountId.isEmpty) {
      if (mounted) setState(() {});
      return;
    }
    try {
      final data = await ref.read(apiClientProvider).get<dynamic>(
            '/admin/dns_callback/domain_options',
            params: {'account_id': accountId},
          );
      if (!mounted) return;
      final list = asMapList(data)
          .where((item) => (item['name']?.toString() ?? '').isNotEmpty)
          .toList();
      setState(() {
        _domainOptions = list;
        final current = _domain.text.trim();
        if (current.isNotEmpty &&
            !list.any((item) => item['name']?.toString() == current)) {
          _domainManual = true;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _domainOptions = [];
        _domainManual = _domain.text.trim().isNotEmpty;
      });
    }
  }

  Future<void> _loadRecords() async {
    final accountId = _accountId.text.trim();
    final domain = _domain.text.trim();
    _recordOptions = [];
    if (accountId.isEmpty || domain.isEmpty) {
      if (mounted) setState(() {});
      return;
    }
    try {
      final data = await ref.read(apiClientProvider).get<dynamic>(
            '/admin/dns_callback/record_options',
            params: {'account_id': accountId, 'domain': domain},
          );
      if (!mounted) return;
      final names = <String>{};
      for (final item in asMapList(data)) {
        final name = item['name']?.toString() ?? '';
        if (name.isNotEmpty) names.add(name);
      }
      setState(() => _recordOptions = names.toList());
    } catch (_) {
      if (mounted) setState(() => _recordOptions = []);
    }
  }

  void _onAccountChanged(String? value) {
    setState(() {
      _accountId.text = value ?? '';
      _domain.text = '';
      _domainManual = false;
      _domainOptions = [];
      _recordOptions = [];
    });
    _loadDomains();
  }

  void _onDomainPicked(String? value) {
    if (value == '__manual__') {
      setState(() {
        _domainManual = true;
        _domain.text = '';
        _recordOptions = [];
      });
      return;
    }
    setState(() {
      _domainManual = false;
      _domain.text = value ?? '';
    });
    _loadRecords();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final accountId = int.tryParse(_accountId.text.trim());
    final domain = _domain.text.trim();
    final record = _record.text.trim();
    if (name.isEmpty) {
      showSnack(context, '请填写设定名称', error: true);
      return;
    }
    if (accountId == null || accountId <= 0) {
      showSnack(context, '请选择目标账号', error: true);
      return;
    }
    if (domain.isEmpty) {
      showSnack(context, '请填写主域名', error: true);
      return;
    }
    if (record.isEmpty) {
      showSnack(context, '请填写主机记录', error: true);
      return;
    }
    final id = widget.initial == null ? null : intOf(widget.initial!['id']);
    final body = <String, dynamic>{
      'id': ?id,
      'name': name,
      'account_id': accountId,
      'domain': domain,
      'record': record,
      'status': _status,
      'remark': _remark.text.trim(),
    };
    setState(() => _saving = true);
    try {
      final data = await ref.read(apiClientProvider).post<Map<String, dynamic>>(
            '/admin/resource/dns_callback/${_isEdit ? 'update' : 'create'}',
            body,
          );
      if (!mounted) return;
      final token = data['token']?.toString() ?? '';
      if (!_isEdit && token.isNotEmpty) {
        await showMessageDialog(
          context,
          title: 'Callback Token',
          hint: '请立即复制到 ddns-go 的 Callback URL（token= 参数）；列表中可随时复制，泄露时可重新生成。',
          message: token,
          copyLabel: '复制 Token',
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final account = _accountId.text.trim();
    final accountItems = _accounts.map((item) {
      final id = '${item['id']}';
      return DropdownMenuItem(
        value: id,
        child: Text(
          '${item['name']}（${dnsProviderLabel(item['provider']?.toString() ?? '')}）',
          overflow: TextOverflow.ellipsis,
        ),
      );
    }).toList();
    if (account.isNotEmpty &&
        !_accounts.any((item) => '${item['id']}' == account)) {
      accountItems.add(DropdownMenuItem(
        value: account,
        child: Text('当前账号 #$account', overflow: TextOverflow.ellipsis),
      ));
    }
    final domain = _domain.text.trim();
    final domainItems = <DropdownMenuItem<String>>[
      DropdownMenuItem(
        value: '',
        child: Text(_domainOptions.isEmpty ? '请先选择 DNS 账号' : '请选择主域名',
            overflow: TextOverflow.ellipsis),
      ),
      ..._domainOptions.map((item) => DropdownMenuItem(
            value: item['name']?.toString() ?? '',
            child: Text(
              '${item['name']}（${item['records'] ?? '—'} 条记录）',
              overflow: TextOverflow.ellipsis,
            ),
          )),
      const DropdownMenuItem(value: '__manual__', child: Text('手动输入域名…')),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '编辑 Callback 设定' : '新建 Callback 设定'),
        actions: [
          TextButton(
            onPressed: (_saving || _initializing) ? null : _save,
            child: Text(_saving ? '保存中…' : '保存'),
          ),
        ],
      ),
      body: _initializing
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                dnsTextField(label: '设定名称 *', controller: _name),
                DnsSelectField<String>(
                  label: '目标账号 *',
                  value: account.isEmpty ? null : account,
                  items: accountItems,
                  hint: '请选择 DNS 账号',
                  onChanged: _onAccountChanged,
                ),
                if (!_domainManual)
                  DnsSelectField<String>(
                    label: '主域名 *',
                    value: domain.isEmpty ? '' : domain,
                    items: domainItems,
                    onChanged: _onDomainPicked,
                  )
                else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: dnsTextField(
                          label: '主域名 *',
                          controller: _domain,
                          helper: '输入完整域名后回车加载主机记录建议',
                          onSubmitted: (_) => _loadRecords(),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 6, top: 4),
                        child: TextButton(
                          onPressed: () {
                            setState(() {
                              _domainManual = false;
                              _domain.text = '';
                              _recordOptions = [];
                            });
                          },
                          child: const Text('返回选择'),
                        ),
                      ),
                    ],
                  ),
                ],
                dnsTextField(
                  label: '主机记录 *',
                  controller: _record,
                  helper: '只填主机头（如 home）；@ 为根域名，* 允许该域名下任意主机头；回调写入时记录不存在会自动创建。',
                ),
                if (_recordOptions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text('已有记录：',
                            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
                        ..._recordOptions.take(20).map((name) => ActionChip(
                              label: Text(name, style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                _record.text = name;
                                setState(() {});
                              },
                            )),
                      ],
                    ),
                  ),
                DnsSelectField<String>(
                  label: '状态',
                  value: _status,
                  items: const [
                    DropdownMenuItem(value: '1', child: Text('启用')),
                    DropdownMenuItem(value: '0', child: Text('停用')),
                  ],
                  onChanged: (value) => setState(() => _status = value ?? '1'),
                ),
                dnsTextField(label: '备注', controller: _remark),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: Text(_isEdit ? '保存修改' : '创建设定'),
                ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Callback 日志
// ---------------------------------------------------------------------------

class DnsCallbackLogTab extends ConsumerStatefulWidget {
  const DnsCallbackLogTab({super.key});

  @override
  ConsumerState<DnsCallbackLogTab> createState() => _DnsCallbackLogTabState();
}

class _DnsCallbackLogTabState extends ConsumerState<DnsCallbackLogTab>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  String _query = '';
  String _success = '';
  int _page = 1;
  static const _limit = 20;
  List<Map<String, dynamic>> _items = [];
  int _total = 0;
  bool _loading = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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
            '/admin/resource/dns_callback_log/list',
            params: {
              'page': _page,
              'limit': _limit,
              'search': _query,
              if (_success.isNotEmpty) 'success': _success,
            },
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

  void _reloadFirst() {
    _page = 1;
    _load();
  }

  void _applySearch() {
    _query = _search.text.trim();
    _reloadFirst();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final totalPages = _total <= 0 ? 1 : ((_total + _limit - 1) ~/ _limit);
    final hasMore = _page < totalPages;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DnsSearchBar(
                      controller: _search,
                      hint: '搜索来源 IP / 域名 / 说明',
                      loading: _loading,
                      onSubmit: _applySearch,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: '刷新',
                    onPressed: _loading ? null : () => _load(),
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('全部结果'),
                    selected: _success.isEmpty,
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _success = '');
                            _reloadFirst();
                          },
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('成功'),
                    selected: _success == '1',
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _success = '1');
                            _reloadFirst();
                          },
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('失败'),
                    selected: _success == '0',
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _success = '0');
                            _reloadFirst();
                          },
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
                            EmptyHint('暂无 Callback 日志'),
                          ])
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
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
    final ok = flagOn(row['success']);
    final message = row['message']?.toString() ?? '';
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('#${textOf(row['id'])}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(width: 8),
              Text('设定 #${textOf(row['callback_id'])}',
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(width: 8),
              StatusPill(ok ? '成功' : '失败', ok: ok),
              const Spacer(),
              Text(formatDateTime(row['create_time']),
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 6),
          MetaRow('来源 IP', textOf(row['ip'])),
          MetaRow('域名', textOf(row['domain'])),
          MetaRow('主机记录', textOf(row['record'])),
          MetaRow('记录类型', textOf(row['type'])),
          MetaRow('写入值', textOf(row['value']), mono: true),
          MetaRow('TTL', '${textOf(row['ttl'])} 秒'),
          if (message.isNotEmpty) MetaRow('说明', message),
        ],
      ),
    );
  }
}
