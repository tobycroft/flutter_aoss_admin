import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

const _extGroups = <MapEntry<String, List<String>>>[
  MapEntry('图片', ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'svg', 'ico', 'heic']),
  MapEntry('视频', ['mp4', 'mov', 'm4v', 'avi', 'mkv', 'webm', 'flv', 'wmv']),
  MapEntry('音频', ['mp3', 'wav', 'flac', 'aac', 'ogg', 'm4a', 'amr']),
  MapEntry('文档', [
    'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'csv', 'md',
    'json', 'xml', 'html', 'htm',
  ]),
  MapEntry('压缩包 / 安装包', [
    'zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'apk', 'ipa', 'exe', 'dmg', 'iso',
  ]),
];

class BucketsPage extends ConsumerStatefulWidget {
  const BucketsPage({super.key});

  @override
  ConsumerState<BucketsPage> createState() => _BucketsPageState();
}

class _BucketsPageState extends ConsumerState<BucketsPage> {
  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  int _total = 0;
  int _page = 1;
  static const _limit = 10;
  String _search = '';
  bool _loading = true;
  String? _error;
  final Set<int> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            '/admin/resource/v3_storage/list',
            params: {'page': _page, 'limit': _limit, 'search': _search},
          );
      final raw = data['data'] ?? data['list'] ?? data['items'];
      final list = raw is List
          ? raw
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _items = list;
        _total = intOf(data['total']) ?? list.length;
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
    _search = _searchController.text.trim();
    _page = 1;
    _load();
  }

  Future<void> _openForm([Map<String, dynamic>? row]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => _BucketFormPage(initial: row)),
    );
    if (saved == true && mounted) {
      showSnack(context, row == null ? 'Bucket 创建成功' : 'Bucket 更新成功');
      await _load(showSpinner: false);
    }
  }

  Future<void> _toggle(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null || _busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await ref
          .read(apiClientProvider)
          .post<dynamic>('/admin/resource/v3_storage/toggle', {'id': id});
      if (mounted) showSnack(context, flagOn(row['status']) ? '已停用该 Bucket' : '已启用该 Bucket');
      await _load(showSpinner: false);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _resetSalt(Map<String, dynamic> row) async {
    final id = intOf(row['id']);
    if (id == null) return;
    final ok = await confirmAction(
      context,
      title: '重置上传盐值',
      message: '重置后该 Bucket 所有已签发但未过期的上传 key 立即失效，调用方需重新申请 upload_url（SDK 无需改配置）。其他 Bucket 不受影响。确定继续？',
      danger: true,
      confirmText: '重置',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(id));
    try {
      final data = await ref.read(apiClientProvider).post<Map<String, dynamic>>(
            '/admin/v3_storage/resetUploadSalt',
            {'id': id},
          );
      if (!mounted) return;
      await showMessageDialog(
        context,
        title: '新上传盐值',
        message: data['upload_salt']?.toString() ?? '',
        copyLabel: '复制',
      );
      await _load(showSpinner: false);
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
      title: '删除 Bucket',
      message: '确定删除「${textOf(row['name'])}」吗？此操作不可撤销。',
      danger: true,
      confirmText: '删除',
    );
    if (!ok || !mounted) return;
    setState(() => _busy.add(id));
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/v3_storage/delete',
            {'id': id},
          );
      if (mounted) showSnack(context, '已删除');
      if (_items.length <= 1 && _page > 1) _page--;
      await _load(showSpinner: false);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalPages = _total <= 0 ? 1 : ((_total + _limit - 1) ~/ _limit);
    final hasMore = _page < totalPages;
    return Scaffold(
      appBar: AppBar(
        title: const Text('存储管理'),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: () => _load(showSpinner: _items.isEmpty),
          ),
          IconButton(
            tooltip: '新建 Bucket',
            icon: const Icon(Icons.add),
            onPressed: () => _openForm(),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '搜索 Bucket 名称',
                      prefixIcon: const Icon(Icons.search, size: 20),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {});
                                _applySearch();
                              },
                            ),
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _applySearch(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _applySearch,
                  child: const Text('查询'),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _items.isEmpty
                    ? ErrorRetry(message: _error!, onRetry: _load)
                    : RefreshIndicator(
                        onRefresh: () => _load(showSpinner: false),
                        child: _items.isEmpty
                            ? ListView(
                                children: const [
                                  SizedBox(height: 100),
                                  EmptyHint('暂无 Bucket'),
                                ],
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.symmetric(vertical: 4),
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
                if (_page <= 1) return;
                setState(() => _page--);
                _load();
              },
              onNext: () {
                if (!hasMore) return;
                setState(() => _page++);
                _load();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(Map<String, dynamic> row) {
    final id = intOf(row['id']) ?? 0;
    final type = row['type']?.toString() ?? '';
    final url = row['url']?.toString() ?? '';
    final ext = row['ext']?.toString() ?? '';
    final salt = row['upload_salt']?.toString() ?? '';
    final remote = row['remote']?.toString() ?? '';
    final fileMaxTtl = intOf(row['file_max_ttl']) ?? 0;
    final fileMaxText = fileMaxTtl > 0
        ? '$fileMaxTtl 秒（${(fileMaxTtl / 3600).toStringAsFixed(2)} 小时）'
        : '24 小时';
    final busy = _busy.contains(id);
    final enabled = flagOn(row['status']);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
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
                        textOf(row['name'], fallback: 'Bucket #$id'),
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          StatusPill(
                            type == 'oss' ? 'OSS 远程' : (type == 'local' ? '本地' : textOf(type)),
                            ok: null,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '#$id${enabled ? '' : ' · 已停用'}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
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
            MetaRow('Path', textOf(row['path'])),
            MetaRow('访问域名', textOf(url)),
            MetaRow('允许后缀', textOf(ext)),
            MetaRow('大小上限', '${textOf(row['size'])} KB'),
            MetaRow('上传有效期', '${textOf(row['upload_ttl'])} 秒'),
            MetaRow('临时地址最长', fileMaxText),
            MetaRow('永久地址', flagOn(row['attachment_permanent']) ? '允许' : '仅临时'),
            MetaRow('上传盐值', textOf(salt), mono: true),
            if (type == 'oss') MetaRow('远程桶', textOf(remote)),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: busy ? null : () => _openForm(row),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('编辑'),
                ),
                TextButton.icon(
                  onPressed: busy ? null : () => _resetSalt(row),
                  icon: const Icon(Icons.key_outlined, size: 16),
                  label: const Text('重置盐值'),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: busy ? null : () => _remove(row),
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text('删除'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BucketFormPage extends ConsumerStatefulWidget {
  const _BucketFormPage({this.initial});

  final Map<String, dynamic>? initial;

  @override
  ConsumerState<_BucketFormPage> createState() => _BucketFormPageState();
}

class _BucketFormPageState extends ConsumerState<_BucketFormPage> {
  late final TextEditingController _name;
  late final TextEditingController _path;
  late final TextEditingController _url;
  late final TextEditingController _size;
  late final TextEditingController _uploadTtl;
  late final TextEditingController _fileMaxTtl;
  late final TextEditingController _salt;
  final _extDraft = TextEditingController();

  String _type = 'local';
  bool _permanent = true;
  String? _ossTag;
  List<String> _exts = [];
  List<Map<String, dynamic>> _credentials = [];
  bool _loadingCreds = false;
  bool _saving = false;

  bool get _isEdit => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final row = widget.initial;
    _name = TextEditingController(text: row?['name']?.toString() ?? '');
    _type = (row?['type']?.toString() ?? 'local') == 'oss' ? 'oss' : 'local';
    _path = TextEditingController(text: row?['path']?.toString() ?? '');
    _url = TextEditingController(text: row?['url']?.toString() ?? '');
    _size = TextEditingController(
        text: row == null ? '16384' : textOf(row['size'], fallback: '16384'));
    _uploadTtl = TextEditingController(
        text: row == null ? '300' : textOf(row['upload_ttl'], fallback: '300'));
    _fileMaxTtl = TextEditingController(
        text: row == null ? '86400' : textOf(row['file_max_ttl'], fallback: '86400'));
    _salt = TextEditingController(text: row?['upload_salt']?.toString() ?? '');
    _permanent = row == null ? true : flagOn(row['attachment_permanent']);
    final tag = row?['oss_tag']?.toString() ?? '';
    _ossTag = tag.isEmpty ? null : tag;
    _exts = (row?['ext']?.toString() ?? '')
        .split(',')
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();
    _loadCredentials();
  }

  @override
  void dispose() {
    _name.dispose();
    _path.dispose();
    _url.dispose();
    _size.dispose();
    _uploadTtl.dispose();
    _fileMaxTtl.dispose();
    _salt.dispose();
    _extDraft.dispose();
    super.dispose();
  }

  Future<void> _loadCredentials() async {
    setState(() => _loadingCreds = true);
    try {
      final data = await ref
          .read(apiClientProvider)
          .get<dynamic>('/admin/v3_storage/credential_options');
      final list = data is List
          ? data
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .where((e) => (e['tag']?.toString() ?? '').isNotEmpty)
              .toList()
          : <Map<String, dynamic>>[];
      if (mounted) setState(() => _credentials = list);
    } catch (_) {
      if (mounted) setState(() => _credentials = []);
    } finally {
      if (mounted) setState(() => _loadingCreds = false);
    }
  }

  void _toggleExt(String ext) {
    setState(() {
      if (_exts.contains(ext)) {
        _exts = [..._exts]..remove(ext);
      } else {
        _exts = [..._exts, ext];
      }
    });
  }

  void _addCustomExt() {
    final value = _extDraft.text.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    if (value.isEmpty) return;
    if (!RegExp(r'^[a-z0-9]{1,16}$').hasMatch(value)) {
      showSnack(context, '后缀只能包含字母和数字，且不超过 16 位', error: true);
      return;
    }
    if (!_exts.contains(value)) {
      setState(() => _exts = [..._exts, value]);
    }
    _extDraft.clear();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      showSnack(context, '请输入 Bucket 名称', error: true);
      return;
    }
    if (name.length > 100) {
      showSnack(context, 'Bucket 名称不得超过 100 字符', error: true);
      return;
    }
    if (_exts.isEmpty) {
      showSnack(context, '请至少选择一个允许的文件后缀', error: true);
      return;
    }
    final url = _url.text.trim();
    if (_type == 'oss' && url.isEmpty) {
      showSnack(context, '远程存储必须填写访问域名（http/https）', error: true);
      return;
    }
    if (_type == 'oss' && (_ossTag == null || _ossTag!.isEmpty)) {
      showSnack(context, '远程存储请选择 OSS 凭据', error: true);
      return;
    }
    final size = int.tryParse(_size.text.trim());
    if (size == null || size < 1) {
      showSnack(context, '大小上限需为正整数（单位 KB）', error: true);
      return;
    }
    final uploadTtl = int.tryParse(_uploadTtl.text.trim());
    if (uploadTtl == null || uploadTtl < 1) {
      showSnack(context, '上传有效期需为正整数（秒）', error: true);
      return;
    }
    final fileMaxTtl = int.tryParse(_fileMaxTtl.text.trim());
    if (fileMaxTtl == null || fileMaxTtl < 1) {
      showSnack(context, '临时地址最长需为正整数（秒）', error: true);
      return;
    }
    final id = widget.initial == null ? null : intOf(widget.initial!['id']);
    final body = <String, dynamic>{
      'id': ?id,
      'name': name,
      'type': _type,
      'path': _path.text.trim(),
      'url': url,
      'ext': _exts.join(','),
      'size': size,
      'upload_ttl': uploadTtl,
      'file_max_ttl': fileMaxTtl,
      'attachment_permanent': _permanent ? 1 : 0,
      'upload_salt': _salt.text.trim(),
      if (_type == 'oss') 'oss_tag': _ossTag,
    };
    setState(() => _saving = true);
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/resource/v3_storage/${_isEdit ? 'update' : 'create'}',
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
    final scheme = Theme.of(context).colorScheme;
    final credentials = [..._credentials];
    if (_ossTag != null &&
        _ossTag!.isNotEmpty &&
        !credentials.any((item) => item['tag']?.toString() == _ossTag)) {
      credentials.add({'tag': _ossTag, 'label': '$_ossTag（当前凭据）'});
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? '编辑 Bucket' : '新建 Bucket'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving ? const Text('保存中…') : const Text('保存'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Bucket 名称 *',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _type,
            decoration: const InputDecoration(
              labelText: '存储类型 *',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'local', child: Text('本地存储（local）')),
              DropdownMenuItem(value: 'oss', child: Text('远程 OSS（oss）')),
            ],
            onChanged: (value) => setState(() => _type = value ?? 'local'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _path,
            decoration: const InputDecoration(
              labelText: 'Path',
              helperText: '相对 upload 根目录的存储目录，可留空',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _url,
            decoration: InputDecoration(
              labelText: _type == 'oss' ? '访问域名 *' : '访问域名',
              helperText: _type == 'oss'
                  ? '远程存储必填，http/https 地址，如 https://cdn.example.com'
                  : '本地存储可留空；如填写需为 http/https 根地址',
              border: const OutlineInputBorder(),
            ),
          ),
          if (_type == 'oss') ...[
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _ossTag != null && credentials.any((e) => e['tag'].toString() == _ossTag)
                  ? _ossTag
                  : null,
              decoration: InputDecoration(
                labelText: 'OSS 凭据 *',
                helperText: _loadingCreds
                    ? '正在加载 OSS 凭据…'
                    : (credentials.isEmpty ? '暂无可用 OSS 凭据，请先在远程存储配置中添加' : null),
                border: const OutlineInputBorder(),
              ),
              items: credentials.map((item) {
                final tag = item['tag'].toString();
                final label = item['label']?.toString() ?? tag;
                return DropdownMenuItem(value: tag, child: Text(label, overflow: TextOverflow.ellipsis));
              }).toList(),
              onChanged: (value) => setState(() => _ossTag = value),
            ),
          ],
          const SizedBox(height: 18),
          Text('允许后缀 *', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          for (final group in _extGroups) ...[
            Text(group.key, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: group.value.map((ext) {
                final selected = _exts.contains(ext);
                return FilterChip(
                  label: Text(ext, style: const TextStyle(fontSize: 12)),
                  selected: selected,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _toggleExt(ext),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _extDraft,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: '其他后缀，如 webp',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _addCustomExt(),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: _addCustomExt, child: const Text('添加')),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '已选：${_exts.isEmpty ? '未选择' : _exts.join('、')}',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _size,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '大小上限（KB）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _uploadTtl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '上传有效期（秒）',
              helperText: '默认 300，范围 30 ~ 86400',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _fileMaxTtl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '临时地址最长（秒）',
              helperText: '默认 86400（24 小时）',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('允许永久地址'),
            subtitle: const Text('attachment_permanent：关闭后仅允许临时地址'),
            value: _permanent,
            onChanged: (value) => setState(() => _permanent = value),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _salt,
            decoration: const InputDecoration(
              labelText: '上传盐值（upload_salt）',
              helperText: '留空自动生成 16 位随机盐值；也可手工填写 8~64 个字符',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_isEdit ? '保存修改' : '创建 Bucket'),
          ),
        ],
      ),
    );
  }
}
