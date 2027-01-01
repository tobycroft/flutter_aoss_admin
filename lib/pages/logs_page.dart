import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

List<Map<String, dynamic>> _asMapList(dynamic value) {
  if (value is List) {
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  return <Map<String, dynamic>>[];
}

class LogsPage extends StatelessWidget {
  const LogsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('日志中心'),
          bottom: const TabBar(
            tabs: [
              Tab(text: '管理员登录'),
              Tab(text: '操作日志'),
              Tab(text: '门户登录'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _LoginLogTab(portal: false),
            _AdminLogTab(),
            _LoginLogTab(portal: true),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 管理员登录 / 门户登录
// ---------------------------------------------------------------------------

class _LoginLogTab extends ConsumerStatefulWidget {
  const _LoginLogTab({required this.portal});

  final bool portal;

  @override
  ConsumerState<_LoginLogTab> createState() => _LoginLogTabState();
}

class _LoginLogTabState extends ConsumerState<_LoginLogTab> {
  final _search = TextEditingController();
  String _query = '';
  String _result = 'all';
  int _page = 1;
  static const _limit = 20;
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _stats = {};
  int _total = 0;
  bool _loading = false;
  String? _error;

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

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner && _items.isEmpty) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final res = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            widget.portal ? '/admin/portal_login_log' : '/admin/login_log',
            params: {
              'page': _page,
              'limit': _limit,
              'search': _query,
              'result': _result,
            },
          );
      if (!mounted) return;
      setState(() {
        _items = _asMapList(res['data'] ?? res['items'] ?? res['list']);
        _stats = _asMap(res['stats']);
        _total = intOf(res['total']) ?? _items.length;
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

  void _applySearch() {
    _query = _search.text.trim();
    _page = 1;
    _load();
  }

  void _setResult(String value) {
    if (_result == value) return;
    setState(() {
      _result = value;
      _page = 1;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalPages = _total <= 0 ? 1 : ((_total + _limit - 1) ~/ _limit);
    final hasMore = _page < totalPages;
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _load(showSpinner: false),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              children: [
                _buildStats(scheme),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: '搜索账号 / IP',
                          prefixIcon: Icon(Icons.search, size: 20),
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _applySearch(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _loading ? null : _applySearch,
                      child: const Text('查询'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('全部'),
                      selected: _result == 'all',
                      onSelected: _loading ? null : (_) => _setResult('all'),
                    ),
                    ChoiceChip(
                      label: const Text('成功'),
                      selected: _result == 'success',
                      onSelected: _loading ? null : (_) => _setResult('success'),
                    ),
                    ChoiceChip(
                      label: const Text('失败'),
                      selected: _result == 'fail',
                      onSelected: _loading ? null : (_) => _setResult('fail'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_loading && _items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null && _items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: ErrorRetry(message: _error!, onRetry: _load),
                  )
                else if (_items.isEmpty)
                  const EmptyHint('暂无登录记录')
                else
                  ..._items.map(_buildItem),
              ],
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

  Widget _buildStats(ColorScheme scheme) {
    final entries = <MapEntry<String, String>>[
      MapEntry('总记录', textOf(_stats['total'], fallback: '0')),
      MapEntry('成功', textOf(_stats['success'], fallback: '0')),
      MapEntry('失败', textOf(_stats['fail'], fallback: '0')),
      MapEntry('今日', textOf(_stats['today'], fallback: '0')),
      MapEntry('今日失败', textOf(_stats['today_fail'], fallback: '0')),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final width = (constraints.maxWidth - spacing * 2) / 3;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: entries.map((entry) {
            final isFail = entry.key.contains('失败');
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
                    Text(entry.key,
                        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 2),
                    Text(
                      entry.value,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: isFail && entry.value != '0' ? scheme.error : null,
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

  Widget _buildItem(Map<String, dynamic> row) {
    final scheme = Theme.of(context).colorScheme;
    final ok = flagOn(row['success']);
    final reason = row['reason']?.toString() ?? '';
    final ip = row['ip']?.toString() ?? '';
    final uid = row['uid']?.toString() ?? '';
    final timeText = formatDateTime(
      widget.portal ? row['date'] : row['create_time'],
    );
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          row['username']?.toString() ?? '—',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (widget.portal && uid.isNotEmpty && uid != '0')
                        Text(
                          ' #$uid',
                          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                        ),
                      const SizedBox(width: 8),
                      StatusPill(ok ? '成功' : '失败', ok: ok),
                    ],
                  ),
                ),
                Text(
                  timeText,
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('IP：${ip.isEmpty ? '—' : ip}',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            if (reason.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text('说明：$reason', style: const TextStyle(fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 操作日志
// ---------------------------------------------------------------------------

class _AdminLogTab extends ConsumerStatefulWidget {
  const _AdminLogTab();

  @override
  ConsumerState<_AdminLogTab> createState() => _AdminLogTabState();
}

class _AdminLogTabState extends ConsumerState<_AdminLogTab> {
  final _search = TextEditingController();
  String _query = '';
  String _type = '';
  String _module = '';
  String _success = '';
  int _page = 1;
  static const _limit = 20;
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _typeOptions = [];
  List<Map<String, dynamic>> _moduleOptions = [];
  int _total = 0;
  bool _loading = false;
  String? _error;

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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            '/admin/resource/admin_log/list',
            params: {
              'page': _page,
              'limit': _limit,
              'search': _query,
              if (_type.isNotEmpty) 'type': _type,
              if (_module.isNotEmpty) 'module': _module,
              if (_success.isNotEmpty) 'success': _success,
            },
          );
      if (!mounted) return;
      setState(() {
        _items = _asMapList(res['data'] ?? res['items'] ?? res['list']);
        _typeOptions = _asMapList(res['type_options']);
        _moduleOptions = _asMapList(res['module_options']);
        _total = intOf(res['total']) ?? _items.length;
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

  void _reloadFirstPage() {
    _page = 1;
    _load();
  }

  void _applySearch() {
    _query = _search.text.trim();
    _reloadFirstPage();
  }

  void _resetFilters() {
    _search.clear();
    setState(() {
      _query = '';
      _type = '';
      _module = '';
      _success = '';
      _page = 1;
    });
    _load();
  }

  String _pretty(dynamic value) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return '';
    if ((raw.startsWith('{') && raw.endsWith('}')) ||
        (raw.startsWith('[') && raw.endsWith(']'))) {
      try {
        final decoded = jsonDecode(raw);
        return const JsonEncoder.withIndent('  ').convert(decoded);
      } catch (_) {
        return raw;
      }
    }
    return raw;
  }

  Future<void> _openDetail(Map<String, dynamic> row) async {
    final lines = <String>[
      '账号：${textOf(row['username'])}${row['user_id'] != null ? '（用户 #${row['user_id']}）' : ''}',
      '操作类型：${textOf(row['type'])} · 功能模块：${textOf(row['module'])}',
      '操作对象：${textOf(row['target'])}',
      '请求：${textOf(row['method'])} ${textOf(row['path'])}',
      '来源 IP：${textOf(row['ip'])}',
      '结果：${flagOn(row['success']) ? '成功' : '失败'}${row['cost_ms'] != null ? ' · 耗时 ${row['cost_ms']} ms' : ''}',
      '操作时间：${formatDateTime(row['create_time'])}',
      if ((row['ua']?.toString() ?? '').isNotEmpty) 'User-Agent：${row['ua']}',
      if ((row['echo']?.toString() ?? '').isNotEmpty) '\n【响应信息】\n${_pretty(row['echo'])}',
      if ((row['detail']?.toString() ?? '').isNotEmpty) '\n【请求详情】\n${_pretty(row['detail'])}',
    ];
    await showMessageDialog(
      context,
      title: '操作详情 #${textOf(row['id'])}',
      message: lines.join('\n'),
      copyLabel: '复制全部',
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                    child: TextField(
                      controller: _search,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '搜索账号 / 模块 / 对象 / 路径',
                        prefixIcon: Icon(Icons.search, size: 20),
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _applySearch(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _loading ? null : _applySearch,
                    child: const Text('查询'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _type,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: '操作类型',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('全部类型')),
                        ..._typeOptions.map((opt) => DropdownMenuItem(
                              value: opt['value']?.toString() ?? '',
                              child: Text(
                                '${opt['value']} (${opt['count']})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            )),
                      ],
                      onChanged: _loading
                          ? null
                          : (value) {
                              setState(() => _type = value ?? '');
                              _reloadFirstPage();
                            },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _module,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: '功能模块',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('全部模块')),
                        ..._moduleOptions.map((opt) => DropdownMenuItem(
                              value: opt['value']?.toString() ?? '',
                              child: Text(
                                '${opt['value']} (${opt['count']})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            )),
                      ],
                      onChanged: _loading
                          ? null
                          : (value) {
                              setState(() => _module = value ?? '');
                              _reloadFirstPage();
                            },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('全部结果'),
                          selected: _success.isEmpty,
                          onSelected: _loading
                              ? null
                              : (_) {
                                  setState(() => _success = '');
                                  _reloadFirstPage();
                                },
                        ),
                        ChoiceChip(
                          label: const Text('成功'),
                          selected: _success == '1',
                          onSelected: _loading
                              ? null
                              : (_) {
                                  setState(() => _success = '1');
                                  _reloadFirstPage();
                                },
                        ),
                        ChoiceChip(
                          label: const Text('失败'),
                          selected: _success == '0',
                          onSelected: _loading
                              ? null
                              : (_) {
                                  setState(() => _success = '0');
                                  _reloadFirstPage();
                                },
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _loading ? null : _resetFilters,
                    child: const Text('重置'),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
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
                            EmptyHint('暂无操作日志'),
                          ])
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                            itemCount: _items.length,
                            itemBuilder: (_, i) => _buildItem(_items[i]),
                          ),
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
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
        ),
      ],
    );
  }

  Widget _buildItem(Map<String, dynamic> row) {
    final scheme = Theme.of(context).colorScheme;
    final ok = flagOn(row['success']);
    final echo = row['echo']?.toString() ?? '';
    final detail = row['detail']?.toString() ?? '';
    final hasLongText = echo.isNotEmpty || detail.isNotEmpty;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openDetail(row),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            row['username']?.toString() ?? '—',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if ((row['type']?.toString() ?? '').isNotEmpty)
                          StatusPill(row['type'].toString(), ok: null),
                        const SizedBox(width: 6),
                        StatusPill(ok ? '成功' : '失败', ok: ok),
                      ],
                    ),
                  ),
                  Text(
                    formatDateTime(row['create_time']),
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if ((row['module']?.toString() ?? '').isNotEmpty ||
                  (row['target']?.toString() ?? '').isNotEmpty)
                Text(
                  '${row['module'] ?? ''}${(row['target']?.toString() ?? '').isNotEmpty ? ' · ${row['target']}' : ''}',
                  style: const TextStyle(fontSize: 12.5),
                ),
              const SizedBox(height: 2),
              Text(
                '${row['method'] ?? ''} ${row['path'] ?? ''}'.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'IP ${row['ip'] ?? '—'}'
                '${row['cost_ms'] != null ? ' · 耗时 ${row['cost_ms']} ms' : ''}',
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
              if (hasLongText) ...[
                const SizedBox(height: 4),
                Text(
                  truncateText(echo.isNotEmpty ? echo : detail, max: 70),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
