import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'dns_common.dart';

// ---------------------------------------------------------------------------
// DNS 账号
// ---------------------------------------------------------------------------

class DnsAccountsTab extends ConsumerStatefulWidget {
  const DnsAccountsTab({super.key});

  @override
  ConsumerState<DnsAccountsTab> createState() => _DnsAccountsTabState();
}

class _DnsAccountsTabState extends ConsumerState<DnsAccountsTab>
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
            '/admin/resource/dns_account/list',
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
      MaterialPageRoute(builder: (_) => _DnsAccountFormPage(initial: row)),
    );
    if (saved == true && mounted) {
      showSnack(context, row == null ? 'DNS 账号已创建' : 'DNS 账号已更新');
      await _load(silent: true);
    }
  }

  Future<void> _toggle(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null || _busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/dns_account/toggle',
            {'id': id},
          );
      if (mounted) {
        showSnack(context, flagOn(row['status']) ? '已停用该账号' : '已启用该账号');
      }
      await _load(silent: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _syncAccount(Map<String, dynamic> row, {bool test = false}) async {
    final id = intOf(row['id']);
    if (id == null) return;
    final name = textOf(row['name']);
    final ok = await confirmAction(
      context,
      title: test ? '测试 API' : '同步确认',
      message: test
          ? '确认测试「$name」的 API ID / Token 是否可用？'
          : '将立即拉取「$name」下的全部域名与解析记录并覆盖本地缓存，确定继续？',
      confirmText: test ? '测试' : '同步',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(id));
    try {
      if (test) {
        final data = await ref
            .read(apiClientProvider)
            .postSlow<dynamic>('/admin/dns_account/test', {'id': id});
        final message = data is Map ? (data['message']?.toString() ?? '') : '';
        if (mounted) {
          showSnack(context, message.isNotEmpty ? '测试成功：$message' : '测试成功：API 凭据可用');
        }
      } else {
        final data = await ref
            .read(apiClientProvider)
            .postSlow<Map<String, dynamic>>('/admin/dnspod_domain/sync', {'id': id});
        if (!mounted) return;
        final errors = data['errors'];
        final errorList = errors is List ? errors : const [];
        final suffix = errorList.isEmpty
            ? ''
            : '；${errorList.length} 项失败：${errorList.take(3).join('；')}';
        showSnack(
          context,
          '同步完成：域名新增 ${textOf(data['domainInsert'], fallback: '0')}、更新 ${textOf(data['domainUpdate'], fallback: '0')}、删除 ${textOf(data['domainDelete'], fallback: '0')}；'
          '记录新增 ${textOf(data['recordInsert'], fallback: '0')}、更新 ${textOf(data['recordUpdate'], fallback: '0')}、删除 ${textOf(data['recordDelete'], fallback: '0')}$suffix',
          error: errorList.isNotEmpty,
        );
      }
      await _load(silent: true);
    } catch (e) {
      if (mounted) {
        showSnack(context, test ? '测试失败：$e' : '$e', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _remove(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null) return;
    final ok = await confirmAction(
      context,
      title: '删除 DNS 账号',
      message: '确定删除账号「${textOf(row['name'])}」吗？此操作不可撤销，相关域名缓存可能失效。',
      danger: true,
      confirmText: '删除',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(id));
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/dns_account/delete',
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
                  hint: '搜索账号名称 / Access ID',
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
                            EmptyHint('暂无 DNS 账号'),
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
    final provider = row['provider']?.toString() ?? '';
    final enabled = flagOn(row['status']);
    final busy = _busy.contains(id);
    final minTtl = row['min_ttl'];
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      textOf(row['name'], fallback: '账号 #$id'),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        StatusPill(dnsProviderLabel(provider), ok: null),
                        const SizedBox(width: 6),
                        Text('#$id${enabled ? '' : ' · 已停用'}',
                            style: TextStyle(
                                fontSize: 11, color: scheme.onSurfaceVariant)),
                      ],
                    ),
                  ],
                ),
              ),
              Switch(
                value: enabled,
                onChanged: busy ? null : (_) => _toggle(row),
              ),
            ],
          ),
          const Divider(height: 16),
          MetaRow(dnsAccountAccessIdLabel(provider), textOf(row['access_id'])),
          MetaRow(dnsAccountSecretLabel(provider), textOf(row['access_secret']), mono: true),
          MetaRow('同步间隔', '${textOf(row['sync_interval'])} 秒'),
          MetaRow(
            '最低 TTL',
            minTtl == null || minTtl.toString().isEmpty
                ? '按服务商默认'
                : '${textOf(minTtl)} 秒',
          ),
          MetaRow('上次同步', formatDateTime(row['last_sync'])),
          if ((row['remark']?.toString() ?? '').isNotEmpty)
            MetaRow('备注', textOf(row['remark'])),
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: busy ? null : () => _openForm(row),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('编辑'),
              ),
              TextButton.icon(
                onPressed: busy ? null : () => _syncAccount(row),
                icon: const Icon(Icons.sync, size: 16),
                label: const Text('立即同步'),
              ),
              if (['dnspod', 'aliyun', 'cloudflare'].contains(provider))
                TextButton.icon(
                  onPressed: busy ? null : () => _syncAccount(row, test: true),
                  icon: const Icon(Icons.wifi_tethering, size: 16),
                  label: const Text('测试'),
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

class _DnsAccountFormPage extends ConsumerStatefulWidget {
  const _DnsAccountFormPage({this.initial});

  final Map<String, dynamic>? initial;

  @override
  ConsumerState<_DnsAccountFormPage> createState() => _DnsAccountFormPageState();
}

class _DnsAccountFormPageState extends ConsumerState<_DnsAccountFormPage> {
  late final TextEditingController _name;
  late final TextEditingController _accessId;
  late final TextEditingController _accessSecret;
  late final TextEditingController _remark;
  late final TextEditingController _syncInterval;
  late final TextEditingController _minTtl;
  String _provider = 'dnspod';
  String _status = '1';
  bool _obscure = true;
  bool _saving = false;

  bool get _isEdit => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final row = widget.initial;
    _provider = row?['provider']?.toString() ?? 'dnspod';
    if (_provider.isEmpty) _provider = 'dnspod';
    _name = TextEditingController(text: row?['name']?.toString() ?? '');
    _accessId = TextEditingController(text: row?['access_id']?.toString() ?? '');
    _accessSecret =
        TextEditingController(text: row?['access_secret']?.toString() ?? '');
    _remark = TextEditingController(text: row?['remark']?.toString() ?? '');
    _syncInterval = TextEditingController(
        text: row == null ? '600' : textOf(row['sync_interval'], fallback: '600'));
    _minTtl = TextEditingController(
        text: row == null ? '600' : textOf(row['min_ttl'], fallback: ''));
    _status = row == null ? '1' : (flagOn(row['status']) ? '1' : '0');
  }

  @override
  void dispose() {
    _name.dispose();
    _accessId.dispose();
    _accessSecret.dispose();
    _remark.dispose();
    _syncInterval.dispose();
    _minTtl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final secret = _accessSecret.text.trim();
    if (name.isEmpty) {
      showSnack(context, '请填写账号名称', error: true);
      return;
    }
    if (secret.isEmpty) {
      showSnack(context, '请填写密钥 / Token', error: true);
      return;
    }
    final interval = int.tryParse(_syncInterval.text.trim());
    if (interval == null || interval < 1) {
      showSnack(context, '同步间隔需为正整数（秒）', error: true);
      return;
    }
    final ttlRaw = _minTtl.text.trim();
    int? minTtl;
    if (ttlRaw.isNotEmpty) {
      minTtl = int.tryParse(ttlRaw);
      if (minTtl == null || minTtl < 0 || minTtl > 86400) {
        showSnack(context, '最低 TTL 需为 0 ~ 86400 的整数（留空按服务商默认，DNSPod 600）', error: true);
        return;
      }
    }
    final id = widget.initial == null ? null : intOf(widget.initial!['id']);
    final body = <String, dynamic>{
      'id': ?id,
      'provider': _provider,
      'name': name,
      'access_id': _accessId.text.trim(),
      'access_secret': secret,
      'remark': _remark.text.trim(),
      'sync_interval': interval,
      'min_ttl': minTtl ?? '',
      'status': _status,
    };
    setState(() => _saving = true);
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/dns_account/${_isEdit ? 'update' : 'create'}',
            body,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '编辑 DNS 账号' : '新建 DNS 账号'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? '保存中…' : '保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          DnsSelectField<String>(
            label: '服务商',
            value: _provider,
            items: dnsProviders
                .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                .toList(),
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                _provider = value;
                _minTtl.text = '${dnsProviderMinTtl[value] ?? 0}';
              });
            },
          ),
          dnsTextField(label: '账号名称 *', controller: _name),
          dnsTextField(
            label: _provider == 'cloudflare'
                ? 'Cloudflare Account ID（可选）'
                : dnsAccountAccessIdLabel(_provider),
            controller: _accessId,
            helper: _provider == 'cloudflare'
                ? '用于 DNS 迁移时自动创建 Zone，可留空；留空时只能迁移到 Cloudflare 已存在的域名'
                : (_provider == 'aliyun'
                    ? '阿里云 AccessKey ID'
                    : 'DNSPod API ID（数字）'),
          ),
          dnsTextField(
            label: _provider == 'aliyun' ? 'AccessKey Secret *' : 'API Token *',
            controller: _accessSecret,
            obscureText: _obscure,
            helper: _isEdit
                ? '列表中显示为掩码；保持不变或重新填写均可'
                : (_provider == 'cloudflare' ? 'Cloudflare API Token（需 Zone 读取与 DNS 编辑权限）' : null),
            suffixIcon: IconButton(
              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
          dnsTextField(label: '备注', controller: _remark),
          dnsTextField(
            label: '同步间隔（秒）',
            controller: _syncInterval,
            keyboardType: TextInputType.number,
            helper: '定时从服务商刷新域名与解析记录缓存的周期',
          ),
          dnsTextField(
            label: '最低 TTL（秒）',
            controller: _minTtl,
            keyboardType: TextInputType.number,
            helper: '所有写入路径自动按此下限钳制。DNSPod 免费账号最低 600；填 0 表示不限制，留空按服务商默认。',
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
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(_isEdit ? '保存修改' : '创建账号'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 域名管理
// ---------------------------------------------------------------------------

class DnsDomainsTab extends ConsumerStatefulWidget {
  const DnsDomainsTab({super.key, required this.onOpenSubdomains});

  final void Function(int domainId, String name) onOpenSubdomains;

  @override
  ConsumerState<DnsDomainsTab> createState() => _DnsDomainsTabState();
}

class _DnsDomainsTabState extends ConsumerState<DnsDomainsTab>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  String _query = '';
  int _page = 1;
  static const _limit = 20;
  List<Map<String, dynamic>> _items = [];
  int _total = 0;
  bool _loading = true;
  bool _syncing = false;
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
            '/admin/resource/dnspod_domain/list',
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

  Future<void> _syncAll() async {
    if (_syncing) return;
    final ok = await confirmAction(
      context,
      title: '同步确认',
      message: '将拉取所有启用账号（DNSPod / 阿里云 / Cloudflare）下的域名与解析记录并覆盖本地缓存，确定继续？',
      confirmText: '同步',
    );
    if (!ok || !mounted) return;
    setState(() => _syncing = true);
    try {
      final data = await ref
          .read(apiClientProvider)
          .postSlow<Map<String, dynamic>>('/admin/dnspod_domain/sync', {});
      if (!mounted) return;
      final errors = data['errors'];
      final errorList = errors is List ? errors : const [];
      final suffix = errorList.isEmpty
          ? ''
          : '；${errorList.length} 项失败：${errorList.take(3).join('；')}';
      showSnack(
        context,
        '同步完成：域名新增 ${textOf(data['domainInsert'], fallback: '0')}、更新 ${textOf(data['domainUpdate'], fallback: '0')}、删除 ${textOf(data['domainDelete'], fallback: '0')}；'
        '记录新增 ${textOf(data['recordInsert'], fallback: '0')}、更新 ${textOf(data['recordUpdate'], fallback: '0')}、删除 ${textOf(data['recordDelete'], fallback: '0')}$suffix',
        error: errorList.isNotEmpty,
      );
      await _load(silent: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _syncing = false);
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
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DnsSearchBar(
                      controller: _search,
                      hint: '搜索域名 / Punycode',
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
                  Expanded(
                    child: Text(
                      '域名与解析记录来自本地缓存，可手动触发同步全部数据。',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _syncing ? null : _syncAll,
                    icon: const Icon(Icons.sync, size: 16),
                    label: Text(_syncing ? '同步中…' : '同步全部数据'),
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
                            EmptyHint('暂无域名'),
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
    final domainId = intOf(row['domain_id']) ?? 0;
    final name = row['name']?.toString() ?? '';
    final status = row['status'];
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  textOf(row['name']),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
              StatusPill(dnsStatusLabel(status), ok: dnsStatusOk(status)),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              StatusPill(dnsProviderLabel(row['provider']?.toString() ?? ''), ok: null),
              const SizedBox(width: 8),
              Text('域名 ID $domainId',
                  style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
            ],
          ),
          const Divider(height: 16),
          MetaRow('Punycode', textOf(row['punycode'])),
          MetaRow('记录数', textOf(row['records'])),
          MetaRow('套餐', textOf(row['grade'])),
          MetaRow('来源账号 ID', textOf(row['dnspod_id'])),
          MetaRow('最近同步', formatDateTime(row['date'])),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => widget.onOpenSubdomains(domainId, name),
                icon: const Icon(Icons.account_tree_outlined, size: 16),
                label: const Text('子域名'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 子域名
// ---------------------------------------------------------------------------

class DnsSubdomainsTab extends ConsumerStatefulWidget {
  const DnsSubdomainsTab({super.key});

  @override
  ConsumerState<DnsSubdomainsTab> createState() => _DnsSubdomainsTabState();
}

class _DnsSubdomainsTabState extends ConsumerState<DnsSubdomainsTab>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  String _query = '';
  int _page = 1;
  static const _limit = 20;
  List<Map<String, dynamic>> _items = [];
  int _total = 0;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _domainOptions = [];
  DnsSubdomainFilter? _filter;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _filter = ref.read(dnsSubdomainFilterProvider);
    _load();
    _loadDomainOptions();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadDomainOptions() async {
    try {
      final data = await ref
          .read(apiClientProvider)
          .get<dynamic>('/admin/dnspod_record/domain_options');
      if (mounted) setState(() => _domainOptions = asMapList(data));
    } catch (_) {
      if (mounted) setState(() => _domainOptions = []);
    }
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
            '/admin/resource/dnspod_subdomain/list',
            params: {
              'page': _page,
              'limit': _limit,
              'search': _query,
              if (filter != null) 'domain_id': filter.domainId,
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

  void _applyFilter(DnsSubdomainFilter? filter) {
    ref.read(dnsSubdomainFilterProvider.notifier).state = filter;
  }

  void _applySearch() {
    _query = _search.text.trim();
    _page = 1;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<DnsSubdomainFilter?>(dnsSubdomainFilterProvider, (prev, next) {
      if (next?.domainId == _filter?.domainId) return;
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
    final domainItems = <DropdownMenuItem<String>>[
      const DropdownMenuItem(value: '', child: Text('全部域名')),
      ..._domainOptions.map((item) {
        final id = '${item['domain_id']}';
        return DropdownMenuItem(
          value: id,
          child: Text('${item['name']}（ID $id）', overflow: TextOverflow.ellipsis),
        );
      }),
      if (filter != null &&
          !_domainOptions.any((e) => '${e['domain_id']}' == '${filter.domainId}'))
        DropdownMenuItem(
          value: '${filter.domainId}',
          child: Text('${filter.domainName}（ID ${filter.domainId}）',
              overflow: TextOverflow.ellipsis),
        ),
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
          child: Column(
            children: [
              DnsSelectField<String>(
                label: '按主域名过滤',
                value: filter == null ? '' : '${filter.domainId}',
                items: domainItems,
                onChanged: (value) {
                  if (value == null || value.isEmpty) {
                    _applyFilter(null);
                    return;
                  }
                  Map<String, dynamic>? match;
                  for (final item in _domainOptions) {
                    if ('${item['domain_id']}' == value) {
                      match = item;
                      break;
                    }
                  }
                  _applyFilter(DnsSubdomainFilter(
                    int.tryParse(value) ?? 0,
                    match?['name']?.toString() ?? filter?.domainName ?? value,
                  ));
                },
              ),
              if (filter != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '已按域名 ${filter.domainName}（ID ${filter.domainId}）过滤',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _applyFilter(null),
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
                      hint: '搜索子域名 / 主域名',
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
                            EmptyHint('暂无子域名'),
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
    final sub = row['sub_domain']?.toString() ?? '';
    final domain = row['domain_name']?.toString() ?? '';
    final full = row['sub_full']?.toString() ?? (sub == '@' ? domain : '$sub.$domain');
    final types = row['types'];
    final typeText = types is List
        ? types.join(', ')
        : (types?.toString() ?? '');
    final hasEnabled = flagOn(row['has_enabled']);
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  full,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
              StatusPill(hasEnabled ? '有启用记录' : '无启用记录', ok: hasEnabled ? true : null),
            ],
          ),
          const SizedBox(height: 4),
          Text('主机记录：$sub',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const Divider(height: 16),
          MetaRow('主域名', textOf(domain)),
          MetaRow('来源账号', textOf(row['config_name'])),
          MetaRow('记录类型', textOf(typeText)),
          MetaRow('记录数', textOf(row['record_count'])),
          MetaRow('最近同步', formatDateTime(row['date'])),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () => _showRecords(row),
                icon: const Icon(Icons.list_alt_outlined, size: 16),
                label: const Text('展开记录'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showRecords(Map<String, dynamic> row) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _SubdomainRecordsDialog(
        domainId: intOf(row['domain_id']) ?? 0,
        subDomain: row['sub_domain']?.toString() ?? '',
        domainName: row['domain_name']?.toString() ?? '',
      ),
    );
  }
}

class _SubdomainRecordsDialog extends ConsumerStatefulWidget {
  const _SubdomainRecordsDialog({
    required this.domainId,
    required this.subDomain,
    required this.domainName,
  });

  final int domainId;
  final String subDomain;
  final String domainName;

  @override
  ConsumerState<_SubdomainRecordsDialog> createState() =>
      _SubdomainRecordsDialogState();
}

class _SubdomainRecordsDialogState extends ConsumerState<_SubdomainRecordsDialog> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            '/admin/dnspod_subdomain/records',
            params: {'domain_id': widget.domainId, 'name': widget.subDomain},
          );
      if (!mounted) return;
      setState(() {
        _rows = asMapList(data['list']);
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

  @override
  Widget build(BuildContext context) {
    final titleSub = widget.subDomain == '@'
        ? widget.domainName
        : '${widget.subDomain}.${widget.domainName}';
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text('解析记录 - $titleSub',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? ErrorRetry(message: _error!, onRetry: _load)
                      : _rows.isEmpty
                          ? const EmptyHint('暂无解析记录')
                          : ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: _rows.length,
                              itemBuilder: (_, i) {
                                final row = _rows[i];
                                final enabled = flagOn(row['enabled']);
                                return DnsCard(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            textOf(row['name']),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold),
                                          ),
                                          const SizedBox(width: 6),
                                          StatusPill(
                                              textOf(row['type']), ok: null),
                                          const SizedBox(width: 6),
                                          StatusPill(
                                            enabled ? '已启用' : '已禁用',
                                            ok: enabled,
                                          ),
                                          const Spacer(),
                                          Text('#${textOf(row['record_id'])}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              )),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      SelectableText(
                                        textOf(row['value']),
                                        style: const TextStyle(
                                            fontFamily: 'monospace', fontSize: 12.5),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '线路 ${textOf(row['line'])} · TTL ${textOf(row['ttl'])} 秒'
                                        '${(row['remark']?.toString() ?? '').isNotEmpty ? ' · ${row['remark']}' : ''}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 解析记录
// ---------------------------------------------------------------------------

class DnsRecordsTab extends ConsumerStatefulWidget {
  const DnsRecordsTab({super.key});

  @override
  ConsumerState<DnsRecordsTab> createState() => _DnsRecordsTabState();
}

class _DnsRecordsTabState extends ConsumerState<DnsRecordsTab>
    with AutomaticKeepAliveClientMixin {
  final _search = TextEditingController();
  String _query = '';
  String _domainId = '';
  String _type = '';
  String _enabled = '';
  int _page = 1;
  static const _limit = 20;
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _domainOptions = [];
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
    _loadDomainOptions();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadDomainOptions() async {
    try {
      final data = await ref
          .read(apiClientProvider)
          .get<dynamic>('/admin/dnspod_record/domain_options');
      if (mounted) setState(() => _domainOptions = asMapList(data));
    } catch (_) {
      if (mounted) setState(() => _domainOptions = []);
    }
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
            '/admin/resource/dnspod_record/list',
            params: {
              'page': _page,
              'limit': _limit,
              'search': _query,
              if (_domainId.isNotEmpty) 'domain_id': _domainId,
              if (_type.isNotEmpty) 'type': _type,
              if (_enabled.isNotEmpty) 'enabled': _enabled,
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

  Future<void> _openForm({Map<String, dynamic>? initial, Map<String, dynamic>? prefill}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _DnsRecordFormPage(initial: initial, prefill: prefill),
      ),
    );
    if (saved == true && mounted) {
      showSnack(context, initial == null ? '记录已创建' : '记录已更新');
      await _load(silent: true);
      await _loadDomainOptions();
    }
  }

  bool _writable(Map<String, dynamic> row) {
    final provider = row['provider']?.toString() ?? '';
    return provider.isEmpty || provider == 'dnspod';
  }

  Future<void> _toggleStatus(Map<String, dynamic> row, bool enable) async {
    final recordId = intOf(row['record_id']);
    final domainId = intOf(row['domain_id']);
    if (recordId == null || domainId == null || _busy.contains(recordId)) return;
    setState(() => _busy.add(recordId));
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/dnspod_record/status',
            {
              'domain_id': domainId,
              'record_id': recordId,
              'status': enable ? 'enable' : 'disable',
            },
          );
      if (mounted) showSnack(context, enable ? '记录已启用' : '记录已禁用');
      await _load(silent: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(recordId));
    }
  }

  Future<void> _remove(Map<String, dynamic> row) async {
    final recordId = intOf(row['record_id']);
    final domainId = intOf(row['domain_id']);
    if (recordId == null || domainId == null) return;
    final ok = await confirmAction(
      context,
      title: '删除解析记录',
      message: '确定删除记录「${textOf(row['name'])} ${textOf(row['type'])} ${textOf(row['value'])}」吗？此操作不可撤销，且会同步删除远端解析记录。',
      danger: true,
      confirmText: '删除',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(recordId));
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/dnspod_record/delete',
            {'id': recordId, 'domain_id': domainId, 'record_id': recordId},
          );
      if (mounted) showSnack(context, '已删除');
      await _load(silent: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(recordId));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final totalPages = _total <= 0 ? 1 : ((_total + _limit - 1) ~/ _limit);
    final hasMore = _page < totalPages;
    final domainItems = <DropdownMenuItem<String>>[
      const DropdownMenuItem(value: '', child: Text('全部域名')),
      ..._domainOptions.map((item) {
        final id = '${item['domain_id']}';
        return DropdownMenuItem(
          value: id,
          child: Text('${item['name']}（ID $id）', overflow: TextOverflow.ellipsis),
        );
      }),
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DnsSearchBar(
                      controller: _search,
                      hint: '搜索域名 / 主机记录 / 记录值',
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
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DnsSelectField<String>(
                      label: '域名',
                      value: _domainId,
                      items: domainItems,
                      onChanged: _loading
                          ? null
                          : (value) {
                              setState(() => _domainId = value ?? '');
                              _reloadFirst();
                            },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DnsSelectField<String>(
                      label: '记录类型',
                      value: _type,
                      items: [
                        const DropdownMenuItem(value: '', child: Text('全部类型')),
                        ...dnsRecordTypes.map((type) =>
                            DropdownMenuItem(value: type, child: Text(type))),
                      ],
                      onChanged: _loading
                          ? null
                          : (value) {
                              setState(() => _type = value ?? '');
                              _reloadFirst();
                            },
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('全部状态'),
                    selected: _enabled.isEmpty,
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _enabled = '');
                            _reloadFirst();
                          },
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('已启用'),
                    selected: _enabled == '1',
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _enabled = '1');
                            _reloadFirst();
                          },
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('已禁用'),
                    selected: _enabled == '0',
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _enabled = '0');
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
                            EmptyHint('暂无解析记录'),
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
    final recordId = intOf(row['record_id']) ?? 0;
    final enabled = row['enabled']?.toString() == '1';
    final writable = _writable(row);
    final busy = _busy.contains(recordId);
    return DnsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  textOf(row['name']),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 6),
              StatusPill(textOf(row['type']), ok: null),
              const SizedBox(width: 6),
              StatusPill(enabled ? '已启用' : '已禁用', ok: enabled),
              const Spacer(),
              Text('#$recordId',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(
            textOf(row['value']),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
          ),
          const Divider(height: 16),
          MetaRow('主域名', textOf(row['domain_name'])),
          MetaRow('线路', textOf(row['line'])),
          MetaRow('TTL', '${textOf(row['ttl'])} 秒'),
          MetaRow(
            '来源',
            '${dnsProviderLabel(row['provider']?.toString() ?? 'dnspod')} · 账号 #${textOf(row['dnspod_id'])}',
          ),
          if ((row['remark']?.toString() ?? '').isNotEmpty)
            MetaRow('备注', textOf(row['remark'])),
          const SizedBox(height: 4),
          if (writable)
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 2,
              children: [
                TextButton.icon(
                  onPressed: busy ? null : () => _openForm(initial: row),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('编辑'),
                ),
                TextButton.icon(
                  onPressed: busy ? null : () => _openForm(prefill: row),
                  icon: const Icon(Icons.copy_outlined, size: 16),
                  label: const Text('复制'),
                ),
                TextButton.icon(
                  onPressed: busy ? null : () => _toggleStatus(row, !enabled),
                  icon: Icon(enabled ? Icons.pause_circle_outline : Icons.play_circle_outline,
                      size: 16),
                  label: Text(enabled ? '禁用' : '启用'),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: scheme.error),
                  onPressed: busy ? null : () => _remove(row),
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text('删除'),
                ),
              ],
            )
          else
            Text(
              '该记录来自 ${row['provider']}，仅可查看，请到对应服务商控制台维护。',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

class _DnsRecordFormPage extends ConsumerStatefulWidget {
  const _DnsRecordFormPage({this.initial, this.prefill});

  final Map<String, dynamic>? initial;
  final Map<String, dynamic>? prefill;

  @override
  ConsumerState<_DnsRecordFormPage> createState() => _DnsRecordFormPageState();
}

class _DnsRecordFormPageState extends ConsumerState<_DnsRecordFormPage> {
  final _name = TextEditingController();
  final _value = TextEditingController();
  final _line = TextEditingController();
  final _ttl = TextEditingController();
  String _domainId = '';
  String _type = 'A';
  String _domainName = '';
  List<Map<String, dynamic>> _domainOptions = [];
  bool _loading = true;
  bool _saving = false;

  bool get _isEdit => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final source = widget.initial ?? widget.prefill;
    _domainId = source?['domain_id']?.toString() ?? '';
    _domainName = widget.initial?['domain_name']?.toString() ?? '';
    _type = (source?['type']?.toString() ?? 'A').toUpperCase();
    if (!dnsRecordTypes.contains(_type)) _type = dnsRecordTypes.first;
    _name.text = source?['name']?.toString() ?? '';
    _value.text = source?['value']?.toString() ?? '';
    _line.text = (source?['line']?.toString() ?? '').isEmpty
        ? '默认'
        : source!['line'].toString();
    _ttl.text = source == null ? '600' : textOf(source['ttl'], fallback: '600');
    _loadOptions();
  }

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    _line.dispose();
    _ttl.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    try {
      final data = await ref
          .read(apiClientProvider)
          .get<dynamic>('/admin/dnspod_record/domain_options');
      if (!mounted) return;
      setState(() {
        _domainOptions = asMapList(data);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showSnack(context, '$e', error: true);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final domainId = int.tryParse(_domainId);
    if (domainId == null || domainId <= 0) {
      showSnack(context, '请选择要挂载的域名', error: true);
      return;
    }
    final name = _name.text.trim();
    final value = _value.text.trim();
    if (name.isEmpty || value.isEmpty) {
      showSnack(context, '主机记录、记录值不能为空', error: true);
      return;
    }
    final ttl = int.tryParse(_ttl.text.trim());
    if (ttl == null || ttl <= 0) {
      showSnack(context, 'TTL 必须大于 0', error: true);
      return;
    }
    final line = _line.text.trim().isEmpty ? '默认' : _line.text.trim();
    final body = <String, dynamic>{
      'domain_id': domainId,
      'name': name,
      'type': _type,
      'value': value,
      'line': line,
      'ttl': ttl,
      'record_id': ?(widget.initial == null ? null : intOf(widget.initial!['record_id'])),
    };
    setState(() => _saving = true);
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/dnspod_record/${_isEdit ? 'update' : 'create'}',
            body,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final domainItems = <DropdownMenuItem<String>>[
      const DropdownMenuItem(value: '', child: Text('请选择域名')),
      ..._domainOptions.map((item) {
        final id = '${item['domain_id']}';
        return DropdownMenuItem(
          value: id,
          child: Text('${item['name']}（ID $id）', overflow: TextOverflow.ellipsis),
        );
      }),
      if (_domainId.isNotEmpty &&
          !_domainOptions.any((e) => '${e['domain_id']}' == _domainId))
        DropdownMenuItem(
          value: _domainId,
          child: Text(
            _domainName.isEmpty ? '当前域名（ID $_domainId）' : '$_domainName（ID $_domainId）',
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '编辑解析记录' : '新建解析记录'),
        actions: [
          TextButton(
            onPressed: (_saving || _loading) ? null : _save,
            child: Text(_saving ? '保存中…' : '保存'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                DnsSelectField<String>(
                  label: '域名 *',
                  value: _domainId,
                  items: domainItems,
                  onChanged: (value) => setState(() => _domainId = value ?? ''),
                ),
                dnsTextField(
                  label: '主机记录 *',
                  controller: _name,
                  helper: '@ 表示根域名，* 表示泛解析，或填写子域名前缀',
                ),
                DnsSelectField<String>(
                  label: '记录类型 *',
                  value: _type,
                  items: dnsRecordTypes
                      .map((type) => DropdownMenuItem(value: type, child: Text(type)))
                      .toList(),
                  onChanged: (value) => setState(() => _type = value ?? 'A'),
                ),
                dnsTextField(
                  label: '记录值 *',
                  controller: _value,
                  maxLines: 2,
                  helper: 'A 记录填 IPv4，AAAA 填 IPv6，CNAME 填目标域名，TXT 填文本内容',
                ),
                dnsTextField(
                  label: '线路',
                  controller: _line,
                  helper: '默认 / 电信 / 联通 / 移动 等，留空按「默认」',
                ),
                dnsTextField(
                  label: 'TTL（秒）*',
                  controller: _ttl,
                  keyboardType: TextInputType.number,
                  helper: '默认 600，实际写入会按账号最低 TTL 下限钳制',
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: Text(_isEdit ? '保存修改' : '创建记录'),
                ),
              ],
            ),
    );
  }
}
