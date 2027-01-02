import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

const _mib = 1024 * 1024;
const _gib = 1024 * _mib;

final coldConfigProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final api = ref.watch(apiClientProvider);
  return api.get<Map<String, dynamic>>('/admin/cold_tier/config');
});

final coldUpcomingProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, int>((ref, page) async {
  final api = ref.watch(apiClientProvider);
  return api.get<Map<String, dynamic>>('/admin/cold_tier/upcoming',
      params: {'page': page, 'limit': 10});
});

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

String _str(Map<String, dynamic> map, String key, [String fallback = '']) {
  final value = map[key];
  if (value == null) return fallback;
  final text = value.toString();
  return text.isEmpty ? fallback : text;
}

class ColdStoragePage extends ConsumerWidget {
  const ColdStoragePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 8,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('冷热存储'),
          actions: [
            IconButton(
              tooltip: '刷新配置',
              icon: const Icon(Icons.refresh),
              onPressed: () => ref.invalidate(coldConfigProvider),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: '状态概览'),
              Tab(text: '全局配置'),
              Tab(text: 'Bucket 策略'),
              Tab(text: '手动主任务'),
              Tab(text: '强行启动'),
              Tab(text: '手动投递'),
              Tab(text: '迁移记录'),
              Tab(text: '丢失文件'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _OverviewTab(),
            _ConfigTab(),
            _BucketsTab(),
            _RunTab(force: false),
            _RunTab(force: true),
            _EnqueueTab(),
            _MigrationsTab(),
            _MissingTab(),
          ],
        ),
      ),
    );
  }
}

/// 通用说明卡片 + 内容卡片。
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child, this.title, this.desc});

  final String? title;
  final String? desc;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Text(title!,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            if (desc != null) ...[
              const SizedBox(height: 4),
              Text(desc!,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
            if (title != null || desc != null) const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _WarningBox extends StatelessWidget {
  const _WarningBox(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(fontSize: 12, color: scheme.onSurface)),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. 状态概览
// ---------------------------------------------------------------------------

class _OverviewTab extends ConsumerStatefulWidget {
  const _OverviewTab();

  @override
  ConsumerState<_OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends ConsumerState<_OverviewTab> {
  int _page = 1;

  Future<void> _refresh() async {
    ref.invalidate(coldConfigProvider);
    ref.invalidate(coldUpcomingProvider);
    await ref.read(coldConfigProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(coldConfigProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorRetry(
        message: '$e',
        onRetry: () => ref.invalidate(coldConfigProvider),
      ),
      data: (data) => RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            _buildStats(data),
            const SizedBox(height: 12),
            _buildUpcoming(),
          ],
        ),
      ),
    );
  }

  Widget _buildStats(Map<String, dynamic> data) {
    final global = _asMap(data['global']);
    final disk = _asMap(data['disk']);
    final hotDisk = _asMap(data['hot_disk']);
    final stream = _asMap(data['stream']);
    final manual = _asMap(data['manual']);
    final tierCounts = _asMap(data['tier_counts']);
    final manualActive = (intOf(manual['quota']) ?? 0) > 0;
    final tierEntries = tierCounts.entries.toList();
    final enabled = flagOn(global['cold_enabled']);

    final cards = <Widget>[
      _diskCard(
        '热盘可用空间',
        hotDisk,
        cold: false,
        unavailableLabel: '热盘不可用',
      ),
      _diskCard(
        '冷盘可用空间',
        disk,
        cold: true,
        unavailableLabel: '冷盘挂载点不存在',
      ),
      _simpleStat(
        '全局开关',
        enabled ? '启用' : '停用',
        '窗口 ${_str(global, 'cold_scan_start', '02:00')} - '
            '${_str(global, 'cold_scan_end', '05:00')} · '
            '容差 ${_str(global, 'cold_scan_tolerance_min', '30')} 分',
      ),
      _simpleStat(
        'Stream 队列',
        '${textOf(stream['length'], fallback: '0')} / ${textOf(stream['pending'], fallback: '0')}',
        '长度 / 待认领${_errSuffix(stream['error'])}',
      ),
      _simpleStat(
        '手动模式',
        manualActive ? '剩余 ${textOf(manual['quota'], fallback: '0')}' : '未启动',
        manualActive
            ? '有效期 ${textOf(manual['ttl_sec'], fallback: '0')} 秒 · 绕过窗口${_errSuffix(manual['error'])}'
            : '可在下方「手动主任务」启动一轮${_errSuffix(manual['error'])}',
      ),
      _simpleStat(
        '附件分层分布',
        '${tierEntries.length} 类',
        tierEntries.isEmpty
            ? '暂无分层计数'
            : tierEntries.map((e) => '${e.key}: ${e.value}').join(' · '),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final width = (constraints.maxWidth - spacing) / 2;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards
              .map((card) => SizedBox(width: width, child: card))
              .toList(),
        );
      },
    );
  }

  String _errSuffix(dynamic error) {
    final text = error?.toString() ?? '';
    return text.isEmpty ? '' : ' · $text';
  }

  Widget _diskCard(
    String label,
    Map<String, dynamic> disk, {
    required bool cold,
    required String unavailableLabel,
  }) {
    final exists = disk['mount_exists'] == true;
    final error = _str(disk, 'error');
    final total = doubleOf(disk['total_bytes']) ?? 0;
    final used = doubleOf(disk['used_bytes']) ?? 0;
    final percent = total > 0 ? (used / total).clamp(0.0, 1.0) : 0.0;
    final path = _str(disk, cold ? 'cold_path' : 'path');
    final freeText = exists
        ? formatBytes(disk['free_bytes'])
        : (error.isNotEmpty ? error : '未知');
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(
              freeText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: percent.toDouble(),
                minHeight: 5,
                color: cold ? Colors.lightBlue : scheme.primary,
                backgroundColor: scheme.surface,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              exists
                  ? '已用 ${formatBytes(used)} / 总计 ${formatBytes(total)}'
                      '${path.isNotEmpty ? ' · $path' : ''}'
                  : '$unavailableLabel${error.isNotEmpty ? ' · $error' : ''}',
              style: TextStyle(
                fontSize: 10.5,
                height: 1.35,
                color: exists ? scheme.onSurfaceVariant : scheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _simpleStat(String label, String value, String small) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              small,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.35,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUpcoming() {
    final upcoming = ref.watch(coldUpcomingProvider(_page));
    final data = upcoming.asData?.value;
    final items = _asMapList(data?['items']);
    final hasMore = data?['has_more'] == true;
    return _SectionCard(
      title: '即将纳入冷存储的候选',
      desc: '按最老优先列出已启用 Bucket 中未超过单文件上限的热文件；达到判冷天数后将被自动扫描或手动启动纳入搬迁队列。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (upcoming.isLoading && data == null)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (upcoming.hasError)
            Text('候选加载失败：${upcoming.error}',
                style: TextStyle(color: Theme.of(context).colorScheme.error))
          else if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: Text('暂无符合条件的热文件候选')),
            )
          else
            ...items.map(_candidateCard),
          const SizedBox(height: 4),
          PagerBar(
            page: _page,
            hasMore: hasMore,
            loading: upcoming.isLoading,
            summary: '第 $_page 页${upcoming.isLoading ? ' · 加载中…' : ''}',
            onPrev: () {
              if (_page <= 1) return;
              setState(() => _page--);
            },
            onNext: () {
              if (!hasMore) return;
              setState(() => _page++);
            },
          ),
        ],
      ),
    );
  }

  Widget _candidateCard(Map<String, dynamic> item) {
    final eligible = item['eligible'] == true;
    final scheme = Theme.of(context).colorScheme;
    final baseline = formatDateTime(item['baseline_time']);
    final lastAccess = _str(item, 'last_access_time');
    final bucketId = textOf(item['bucket_id']);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('#${textOf(item['id'])}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  textOf(item['path']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${textOf(item['bucket_name'])} #$bucketId',
                  style: const TextStyle(fontSize: 12)),
              Text(formatBytes(item['size']),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              StatusPill(
                eligible ? '已达判冷条件' : '还需 ${textOf(item['days_until_eligible'], fallback: '0')} 天',
                ok: eligible ? true : null,
              ),
              Text('目标 ${textOf(item['target_tier'])}',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '判冷基准 $baseline · ${lastAccess.isNotEmpty ? '按最近访问' : '按创建时间'} · 已 ${textOf(item['age_days'], fallback: '0')} 天',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. 全局配置
// ---------------------------------------------------------------------------

class _ConfigTab extends ConsumerWidget {
  const _ConfigTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(coldConfigProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorRetry(
        message: '$e',
        onRetry: () => ref.invalidate(coldConfigProvider),
      ),
      data: (data) {
        final global = _asMap(data['global']);
        final sig = (global.entries.toList()
              ..sort((a, b) => a.key.compareTo(b.key)))
            .map((e) => '${e.key}=${e.value}')
            .join('|');
        return _ConfigForm(key: ValueKey(sig), global: global);
      },
    );
  }
}

class _ConfigForm extends ConsumerStatefulWidget {
  const _ConfigForm({super.key, required this.global});

  final Map<String, dynamic> global;

  @override
  ConsumerState<_ConfigForm> createState() => _ConfigFormState();
}

class _ConfigFormState extends ConsumerState<_ConfigForm> {
  late String _enabled;
  final _path = TextEditingController();
  final _start = TextEditingController();
  final _end = TextEditingController();
  final _tolerance = TextEditingController();
  final _interval = TextEditingController();
  final _batch = TextEditingController();
  final _maxTasks = TextEditingController();
  final _scanMaxGib = TextEditingController();
  final _maxFileMib = TextEditingController();
  final _maxQueue = TextEditingController();
  final _moveBatch = TextEditingController();
  final _movePauseMs = TextEditingController();
  final _minFreeGib = TextEditingController();
  final _freeRatio = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final g = widget.global;
    String gv(String key, String fallback) => _str(g, key, fallback);
    _enabled = flagOn(g['cold_enabled']) ? '1' : '0';
    _path.text = gv('cold_path', 'aoss_upload_cold');
    _start.text = gv('cold_scan_start', '02:00');
    _end.text = gv('cold_scan_end', '05:00');
    _tolerance.text = gv('cold_scan_tolerance_min', '30');
    _interval.text = gv('cold_scan_interval_sec', '600');
    _batch.text = gv('cold_scan_batch', '50');
    _maxTasks.text = gv('cold_scan_max_tasks', '100');
    _scanMaxGib.text = g.containsKey('cold_scan_max_bytes')
        ? ((doubleOf(g['cold_scan_max_bytes']) ?? 0) / _gib).round().toString()
        : '1';
    _maxFileMib.text = g.containsKey('cold_max_file_bytes')
        ? ((doubleOf(g['cold_max_file_bytes']) ?? 0) / _mib).round().toString()
        : '256';
    _maxQueue.text = gv('cold_max_queue', '100');
    _moveBatch.text = gv('cold_move_batch', '20');
    _movePauseMs.text = gv('cold_move_pause_ms', '1000');
    _minFreeGib.text = g.containsKey('cold_min_free_bytes')
        ? ((doubleOf(g['cold_min_free_bytes']) ?? 0) / _gib).round().toString()
        : '20';
    _freeRatio.text = gv('cold_free_ratio', '120');
  }

  @override
  void dispose() {
    for (final controller in [
      _path, _start, _end, _tolerance, _interval, _batch, _maxTasks,
      _scanMaxGib, _maxFileMib, _maxQueue, _moveBatch, _movePauseMs,
      _minFreeGib, _freeRatio,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final gib = double.tryParse(_minFreeGib.text.trim());
    final scanGiB = double.tryParse(_scanMaxGib.text.trim());
    final fileMiB = double.tryParse(_maxFileMib.text.trim());
    if (gib == null || scanGiB == null || fileMiB == null ||
        gib <= 0 || scanGiB <= 0 || fileMiB <= 0) {
      showSnack(context, '空间限额需为正数字', error: true);
      return;
    }
    final hhmm = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    if (!hhmm.hasMatch(_start.text.trim()) || !hhmm.hasMatch(_end.text.trim())) {
      showSnack(context, '检查窗口时间需为 HH:MM 格式', error: true);
      return;
    }
    final ok = await confirmAction(
      context,
      title: '保存冷热全局配置',
      message: '修改冷路径名前需确保对应目录已挂载；变更会立即影响后续搬迁与交付路径解析。确定保存吗？',
      confirmText: '保存',
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      final body = <String, dynamic>{
        'cold_enabled': _enabled,
        'cold_path': _path.text.trim(),
        'cold_scan_start': _start.text.trim(),
        'cold_scan_end': _end.text.trim(),
        'cold_scan_tolerance_min': _tolerance.text.trim(),
        'cold_scan_interval_sec': _interval.text.trim(),
        'cold_scan_batch': _batch.text.trim(),
        'cold_scan_max_tasks': _maxTasks.text.trim(),
        'cold_scan_max_bytes': (scanGiB * _gib).round().toString(),
        'cold_max_file_bytes': (fileMiB * _mib).round().toString(),
        'cold_max_queue': _maxQueue.text.trim(),
        'cold_move_batch': _moveBatch.text.trim(),
        'cold_move_pause_ms': _movePauseMs.text.trim(),
        'cold_min_free_bytes': (gib * _gib).round().toString(),
        'cold_free_ratio': _freeRatio.text.trim(),
      };
      await ref.read(apiClientProvider).post<dynamic>('/admin/cold_tier/config', body);
      if (!mounted) return;
      showSnack(context, '全局配置已保存');
      ref.invalidate(coldConfigProvider);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    String? helper,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        _SectionCard(
          title: '基础与路径',
          desc: '控制冷热分层总开关与冷盘在 upload 根目录下的相对路径。',
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                initialValue: _enabled,
                decoration: const InputDecoration(
                  labelText: '总开关 cold_enabled',
                  helperText: '停用后自动扫描与消费均不会开启，手动启动仍可绕过。',
                  helperMaxLines: 2,
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: '0', child: Text('停用')),
                  DropdownMenuItem(value: '1', child: Text('启用')),
                ],
                onChanged: (value) => setState(() => _enabled = value ?? '0'),
              ),
              const SizedBox(height: 12),
              _field(
                '冷存储路径名 cold_path（upload 根目录下）',
                _path,
                helper: '修改前需确保对应目录已挂载，保存后立即影响后续搬迁与交付路径解析。',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: '扫描窗口与调度',
          desc: '消费端只在检查窗口内运行；窗口支持跨午夜，容差用于避免必须卡在整点整分执行。',
          child: Column(
            children: [
              _field('检查窗口开始', _start, helper: 'HH:MM，例如 02:00'),
              _field('检查窗口结束', _end, helper: 'HH:MM，例如 05:00'),
              _field('窗口容差（分钟）', _tolerance, keyboardType: TextInputType.number),
              _field('扫描间隔（秒）', _interval,
                  helper: '每次扫描后会叠加随机抖动，避免多实例同时启动。',
                  keyboardType: TextInputType.number),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: '扫描与队列限额',
          desc: '控制单轮扫描入队的数量、字节与单文件大小，避免一次搬迁量过大。',
          child: Column(
            children: [
              _field('单批候选数（硬顶 100）', _batch, keyboardType: TextInputType.number),
              _field('单轮最多入队（硬顶 200）', _maxTasks, keyboardType: TextInputType.number),
              _field('单轮入队上限（GiB，硬顶 4）', _scanMaxGib,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true)),
              _field('单文件入冷上限（MiB，硬顶 1024）', _maxFileMib,
                  keyboardType: TextInputType.number),
              _field('队列积压上限（硬顶 500）', _maxQueue, keyboardType: TextInputType.number),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: '消费与水位保护',
          desc: '冷盘可用空间低于水位或队列积压超限时会 hold，不会继续开启搬迁任务。',
          child: Column(
            children: [
              _field('单轮消费条数（硬顶 50）', _moveBatch, keyboardType: TextInputType.number),
              _field('单轮喘息（毫秒）', _movePauseMs,
                  helper: '单轮处理完成后强制暂停，避免持续打满机械盘 IO。',
                  keyboardType: TextInputType.number),
              _field('最低保留空间（GiB）', _minFreeGib,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true)),
              _field('空间水位倍数（%）', _freeRatio,
                  helper: '目标剩余空间需不低于待搬迁字节数 × 该比例。',
                  keyboardType: TextInputType.number),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _saving ? null : _save,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: _saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('保存全局配置'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Bucket 级策略
// ---------------------------------------------------------------------------

class _BucketsTab extends ConsumerWidget {
  const _BucketsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(coldConfigProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => ErrorRetry(
        message: '$e',
        onRetry: () => ref.invalidate(coldConfigProvider),
      ),
      data: (data) {
        final buckets = _asMapList(data['buckets']);
        final sig = buckets
            .map((b) =>
                '${b['id']}:${b['cold_enabled']}:${b['cold_age_days']}:${b['cold_promote_hits']}:${b['cold_promote_window_days']}')
            .join('|');
        return _BucketsForm(key: ValueKey(sig), buckets: buckets);
      },
    );
  }
}

class _BucketDraft {
  _BucketDraft(this.bucket)
      : enabled = flagOn(bucket['cold_enabled']),
        age = TextEditingController(
            text: textOf(bucket['cold_age_days'], fallback: '90')),
        hits = TextEditingController(
            text: textOf(bucket['cold_promote_hits'], fallback: '0')),
        window = TextEditingController(
            text: textOf(bucket['cold_promote_window_days'], fallback: '0'));

  final Map<String, dynamic> bucket;
  bool enabled;
  final TextEditingController age;
  final TextEditingController hits;
  final TextEditingController window;

  int get id => intOf(bucket['id']) ?? 0;
  String get name => textOf(bucket['name'], fallback: 'Bucket #$id');

  void dispose() {
    age.dispose();
    hits.dispose();
    window.dispose();
  }
}

class _BucketsForm extends ConsumerStatefulWidget {
  const _BucketsForm({super.key, required this.buckets});

  final List<Map<String, dynamic>> buckets;

  @override
  ConsumerState<_BucketsForm> createState() => _BucketsFormState();
}

class _BucketsFormState extends ConsumerState<_BucketsForm> {
  late final List<_BucketDraft> _drafts;
  final _bulkAge = TextEditingController(text: '90');
  final _bulkHits = TextEditingController(text: '3');
  final _bulkWindow = TextEditingController(text: '7');
  bool _bulkEnabled = true;
  int _savingId = 0;
  bool _bulkSaving = false;

  @override
  void initState() {
    super.initState();
    _drafts = widget.buckets.map(_BucketDraft.new).toList();
  }

  @override
  void dispose() {
    for (final draft in _drafts) {
      draft.dispose();
    }
    _bulkAge.dispose();
    _bulkHits.dispose();
    _bulkWindow.dispose();
    super.dispose();
  }

  int? _parseRange(String raw, int min, int max) {
    final value = int.tryParse(raw.trim());
    if (value == null || value < min || value > max) return null;
    return value;
  }

  bool _validateBulk() {
    final age = _parseRange(_bulkAge.text, 1, 3650);
    final hits = _parseRange(_bulkHits.text, 0, 3650);
    final window = _parseRange(_bulkWindow.text, 0, 3650);
    if (age == null) {
      showSnack(context, '判冷天数需为 1-3650 的整数', error: true);
      return false;
    }
    if (hits == null) {
      showSnack(context, '回热次数需为 0-3650 的整数', error: true);
      return false;
    }
    if (window == null) {
      showSnack(context, '统计窗口需为 0-3650 的整数', error: true);
      return false;
    }
    return true;
  }

  Future<void> _saveBucket(_BucketDraft draft) async {
    if (_savingId == draft.id) return;
    final age = _parseRange(draft.age.text, 1, 3650);
    final hits = _parseRange(draft.hits.text, 0, 3650);
    final window = _parseRange(draft.window.text, 0, 3650);
    if (age == null) {
      showSnack(context, '判冷天数需为 1-3650 的整数', error: true);
      return;
    }
    if (hits == null) {
      showSnack(context, '回热次数需为 0-3650 的整数', error: true);
      return;
    }
    if (window == null) {
      showSnack(context, '统计窗口需为 0-3650 的整数', error: true);
      return;
    }
    setState(() => _savingId = draft.id);
    try {
      await ref.read(apiClientProvider).post<dynamic>('/admin/cold_tier/bucket', {
        'id': draft.id,
        'cold_enabled': draft.enabled ? '1' : '0',
        'cold_age_days': '$age',
        'cold_tier': 'cold',
        'cold_promote_hits': '$hits',
        'cold_promote_window_days': '$window',
      });
      if (!mounted) return;
      showSnack(context, '${draft.name} 策略已保存');
      ref.invalidate(coldConfigProvider);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _savingId = 0);
    }
  }

  void _fillAll() {
    if (!_validateBulk()) return;
    final age = _bulkAge.text.trim();
    final hits = _bulkHits.text.trim();
    final window = _bulkWindow.text.trim();
    if (_drafts.isEmpty) {
      showSnack(context, '没有可配置的 Bucket', error: true);
      return;
    }
    for (final draft in _drafts) {
      draft.enabled = _bulkEnabled;
      draft.age.text = age;
      draft.hits.text = hits;
      draft.window.text = window;
    }
    setState(() {});
    showSnack(context, '已填入 ${_drafts.length} 个 Bucket，可检查后逐个保存');
  }

  Future<void> _applyAll() async {
    if (!_validateBulk()) return;
    if (_drafts.isEmpty) {
      showSnack(context, '没有可配置的 Bucket', error: true);
      return;
    }
    final ok = await confirmAction(
      context,
      title: '一键配置所有 Bucket',
      message: '将把当前一键配置应用到全部 ${_drafts.length} 个 Bucket 并立即保存，确定吗？',
      confirmText: '应用并保存',
    );
    if (!ok || !mounted) return;
    final age = _bulkAge.text.trim();
    final hits = _bulkHits.text.trim();
    final window = _bulkWindow.text.trim();
    for (final draft in _drafts) {
      draft.enabled = _bulkEnabled;
      draft.age.text = age;
      draft.hits.text = hits;
      draft.window.text = window;
    }
    setState(() => _bulkSaving = true);
    var saved = 0;
    final errors = <String>[];
    for (final draft in _drafts) {
      try {
        await ref.read(apiClientProvider).post<dynamic>('/admin/cold_tier/bucket', {
          'id': draft.id,
          'cold_enabled': draft.enabled ? '1' : '0',
          'cold_age_days': age,
          'cold_tier': 'cold',
          'cold_promote_hits': hits,
          'cold_promote_window_days': window,
        });
        saved++;
      } catch (e) {
        errors.add('${draft.name}: $e');
      }
    }
    if (!mounted) return;
    if (errors.isEmpty) {
      showSnack(context, '已应用到全部 $saved 个 Bucket');
    } else {
      showSnack(context, '已保存 $saved 个，${errors.length} 个失败：${errors.first}', error: true);
    }
    setState(() => _bulkSaving = false);
    ref.invalidate(coldConfigProvider);
  }

  Widget _draftField(String label, TextEditingController controller) {
    return Expanded(
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        _SectionCard(
          title: '一键配置',
          desc: '设定一组策略后，可一键填入下方全部 Bucket 草稿，或直接应用并保存到全部 Bucket。',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('启用状态'),
                subtitle: Text(_bulkEnabled ? '启用' : '停用'),
                value: _bulkEnabled,
                onChanged: _bulkSaving
                    ? null
                    : (value) => setState(() => _bulkEnabled = value),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  _draftField('判冷天数', _bulkAge),
                  const SizedBox(width: 8),
                  _draftField('回热次数', _bulkHits),
                  const SizedBox(width: 8),
                  _draftField('统计窗口（天）', _bulkWindow),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _bulkSaving ? null : _fillAll,
                      child: const Text('填入全部'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: _bulkSaving ? null : _applyAll,
                      child: Text(_bulkSaving ? '保存中…' : '应用并保存到全部'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_drafts.isEmpty)
          const _SectionCard(child: EmptyHint('没有可配置的 Bucket'))
        else
          ..._drafts.map(_buildBucketCard),
      ],
    );
  }

  Widget _buildBucketCard(_BucketDraft draft) {
    final scheme = Theme.of(context).colorScheme;
    final saving = _savingId == draft.id;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              draft.name,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 2),
            Text(
              '${textOf(draft.bucket['path'])} · ${textOf(draft.bucket['type'])} · #${draft.id}',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('启用冷热分层'),
              value: draft.enabled,
              onChanged: saving || _bulkSaving
                  ? null
                  : (value) => setState(() => draft.enabled = value),
            ),
            Row(
              children: [
                _draftField('判冷天数', draft.age),
                const SizedBox(width: 8),
                _draftField('回热次数', draft.hits),
                const SizedBox(width: 8),
                _draftField('统计窗口（天）', draft.window),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text('冷分层键：cold',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ),
                FilledButton.tonal(
                  onPressed: saving || _bulkSaving ? null : () => _saveBucket(draft),
                  child: Text(saving ? '保存中…' : '保存'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4/5. 手动启动主任务 & 强行启动一轮
// ---------------------------------------------------------------------------

class _RunTab extends ConsumerStatefulWidget {
  const _RunTab({required this.force});

  final bool force;

  @override
  ConsumerState<_RunTab> createState() => _RunTabState();
}

class _RunTabState extends ConsumerState<_RunTab> {
  final _limit = TextEditingController(text: '10');
  String _bucketId = '';
  Map<String, dynamic>? _preview;
  int _previewPage = 1;
  bool _previewLoading = false;
  bool _runBusy = false;
  bool _stopBusy = false;
  Timer? _debounce;

  bool get _force => widget.force;
  int get _maxLimit => _force ? 10000 : 200;
  List<int> get _quickLimits =>
      _force ? const [10, 50, 100, 200, 500, 1000, 2000, 5000, 10000] : const [10, 50, 100];
  String get _mode => _force ? 'force' : 'manual';
  String get _title => _force ? '强行启动一轮（V3 文件）' : '手动启动主任务';
  String get _desc => _force
      ? '额外忽略桶级开关与判冷天数，按创建时间升序（最老优先）挑选 V3 热文件，不处理 V1/V2 历史数据；队列已有积压任务时优先直接启动执行，剩余数量再挑选新候选入队；仍受磁盘水位、单文件上限与逐文件 MD5 校验保护，单次最多 10000 个。'
      : '绕过全局开关与检查窗口，仅本次按指定数量执行；队列已有积压任务时优先直接启动执行，剩余数量再扫描入队；仍受磁盘水位与单文件上限保护，跑完自动恢复自动模式。';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadPreview();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _limit.dispose();
    super.dispose();
  }

  bool get _previewSkipped {
    if (!_force) return false;
    final limit = int.tryParse(_limit.text.trim()) ?? 0;
    return limit > 1000;
  }

  void _schedulePreview({bool resetPage = false}) {
    if (resetPage) _previewPage = 1;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _loadPreview();
    });
  }

  Map<String, dynamic> _previewParams(int limit, int page) {
    return {
      'mode': _mode,
      'limit': limit,
      'page': page,
      if (_bucketId.isNotEmpty) 'bucket_id': int.tryParse(_bucketId),
    };
  }

  Future<void> _loadPreview() async {
    final limit = int.tryParse(_limit.text.trim());
    if (limit == null || limit < 1 || limit > _maxLimit || (_force && limit > 1000)) {
      if (mounted) {
        setState(() {
          _preview = null;
          _previewLoading = false;
        });
      }
      return;
    }
    setState(() => _previewLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      var res = await api.get<Map<String, dynamic>>(
        '/admin/cold_tier/preview',
        params: _previewParams(limit, _previewPage),
      );
      if (_previewPage > 1 &&
          _asMapList(res['items']).isEmpty &&
          (intOf(res['count']) ?? 0) > 0) {
        _previewPage = 1;
        res = await api.get<Map<String, dynamic>>(
          '/admin/cold_tier/preview',
          params: _previewParams(limit, 1),
        );
      }
      if (!mounted) return;
      setState(() {
        _preview = res;
        _previewLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _previewLoading = false);
      showSnack(context, '加载预览失败：$e', error: true);
    }
  }

  void _setLimit(int value) {
    _limit.text = '$value';
    setState(() {});
    _schedulePreview(resetPage: true);
  }

  Future<void> _start() async {
    if (_runBusy) return;
    final limit = int.tryParse(_limit.text.trim());
    if (limit == null || limit < 1 || limit > _maxLimit) {
      showSnack(context, '单次数量需为 1 - $_maxLimit 的整数', error: true);
      return;
    }
    setState(() => _runBusy = true);
    try {
      final body = <String, dynamic>{
        if (!_force) 'action': 'start',
        'limit': limit,
        if (_bucketId.isNotEmpty) 'bucket_id': int.tryParse(_bucketId),
      };
      final res = await ref
          .read(apiClientProvider)
          .post<Map<String, dynamic>>(
            _force ? '/admin/cold_tier/force_run' : '/admin/cold_tier/run',
            body,
          );
      if (!mounted) return;
      final hold = flagOn(res['hold']);
      final enqueued = intOf(res['enqueued']) ?? 0;
      final quota = intOf(res['quota']) ?? 0;
      final resumed = intOf(res['resumed']) ?? 0;
      final queue = intOf(res['queue']) ?? 0;
      final reason = _str(res, 'reason');
      if (hold || quota <= 0) {
        final prefix = _force ? '强行启动未开启' : '手动任务未开启';
        final fallback = _force ? '无符合条件的 V3 候选' : '无符合条件的候选';
        showSnack(context, '$prefix：${reason.isEmpty ? fallback : reason}', error: true);
      } else if (resumed > 0) {
        final prefix = _force ? '已强行启动' : '已手动启动';
        final extra = enqueued > 0 ? '，另入队 $enqueued 个新文件' : '';
        showSnack(
          context,
          '$prefix：立即执行队列中已积压的 $resumed 个任务$extra，本次最多搬迁 $quota 个（队列共 $queue 个）',
        );
      } else {
        final msg = _force
            ? '已强行启动：入队 $enqueued 个 V3 文件，本次最多搬迁 $quota 个'
            : '已手动启动：入队 $enqueued 个，本次最多搬迁 $quota 个';
        showSnack(context, msg);
      }
      ref.invalidate(coldConfigProvider);
      _previewPage = 1;
      await _loadPreview();
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _runBusy = false);
    }
  }

  Future<void> _stop() async {
    if (_stopBusy) return;
    setState(() => _stopBusy = true);
    try {
      await ref
          .read(apiClientProvider)
          .post<dynamic>('/admin/cold_tier/run', {'action': 'stop'});
      if (mounted) showSnack(context, '已停止手动模式，队列内剩余任务将按自动窗口执行');
      ref.invalidate(coldConfigProvider);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _stopBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(coldConfigProvider);
    final data = async.asData?.value;
    if (data == null) {
      if (async.hasError) {
        return ErrorRetry(
          message: '${async.error}',
          onRetry: () => ref.invalidate(coldConfigProvider),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }
    final buckets = _asMapList(data['buckets']);
    final manual = _asMap(data['manual']);
    final manualActive = (intOf(manual['quota']) ?? 0) > 0;
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        _SectionCard(
          title: _title,
          desc: _desc,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _limit,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: '本次数量（1-$_maxLimit）',
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _schedulePreview(resetPage: true)),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: _quickLimits.map((n) {
                  return ActionChip(
                    label: Text('$n', style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    onPressed: _runBusy ? null : () => _setLimit(n),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _bucketId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: '目标 Bucket',
                  border: OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(
                      _force ? '所有 V3 Bucket（含未启用）' : '所有已启用 Bucket',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ...buckets.map((b) {
                    final id = '${b['id']}';
                    return DropdownMenuItem(
                      value: id,
                      child: Text(
                        '${textOf(b['name'])} (#$id)${flagOn(b['cold_enabled']) ? '' : ' · 未启用'}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }),
                ],
                onChanged: (value) {
                  setState(() => _bucketId = value ?? '');
                  _schedulePreview(resetPage: true);
                },
              ),
              if (!_force && manualActive) ...[
                const SizedBox(height: 10),
                Text(
                  '手动模式进行中：剩余额度 ${textOf(manual['quota'], fallback: '0')}，有效期 ${textOf(manual['ttl_sec'], fallback: '0')} 秒。',
                  style: TextStyle(fontSize: 12, color: scheme.primary),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _runBusy ? null : _start,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                      child: Text(
                        _runBusy ? '启动中…' : (_force ? '强行启动一轮' : '立即启动一轮'),
                      ),
                    ),
                  ),
                  if (!_force) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: (_stopBusy || !manualActive) ? null : _stop,
                        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                        child: Text(_stopBusy ? '停止中…' : '停止手动模式'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_previewSkipped)
          _SectionCard(
            child: _WarningBox(
              '本次数量超过 1000，已跳过预览计算，避免生成过大的预览列表；启动时会按相同规则挑选前 ${_limit.text.trim()} 个文件。',
            ),
          )
        else
          _buildPreview(),
      ],
    );
  }

  Widget _buildPreview() {
    final preview = _preview ?? const <String, dynamic>{};
    final items = _asMapList(preview['items']);
    final count = intOf(preview['count']) ?? 0;
    final totalBytes = preview['total_bytes'];
    final pageSize = intOf(preview['page_size']) ?? 100;
    final hasMore = preview['has_more'] == true;
    final hold = flagOn(preview['hold']);
    final reason = _str(preview, 'reason');
    final resume = intOf(preview['resume']) ?? 0;
    final queue = intOf(preview['queue']) ?? 0;
    final scheme = Theme.of(context).colorScheme;
    final showPager = pageSize < count || hasMore;

    return _SectionCard(
      title: resume > 0 ? '本次预计执行（优先队列中已有任务）' : '本次预计执行',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (resume > 0) ...[
            Text(
              '队列中已有 $queue 个待执行任务，本次将优先直接执行其中 $resume 个；下方为剩余数量可新入队的候选。',
              style: TextStyle(fontSize: 12, color: scheme.primary),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  '${resume > 0 ? '剩余数量可新入队' : '本次预计执行'} $count 个文件，共 ${formatBytes(totalBytes)}'
                  '${pageSize < count ? ' · 第 $_previewPage 页' : ''}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              if (_previewLoading)
                Text('正在计算…',
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
          ),
          if (hold) ...[
            const SizedBox(height: 8),
            _WarningBox('当前会被拦截：${reason.isEmpty ? '不满足启动条件' : reason}'),
          ],
          const SizedBox(height: 10),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  _previewLoading
                      ? '正在计算…'
                      : (resume > 0
                          ? '剩余数量没有可新入队的候选，将直接执行队列中已有任务'
                          : '当前条件下没有会被执行的文件'),
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ),
            )
          else
            ...items.map(_previewItem),
          if (showPager) ...[
            const SizedBox(height: 6),
            Text('每页最多 $pageSize 条',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            PagerBar(
              page: _previewPage,
              hasMore: hasMore,
              loading: _previewLoading,
              onPrev: () {
                if (_previewPage <= 1 || _previewLoading) return;
                setState(() => _previewPage--);
                _loadPreview();
              },
              onNext: () {
                if (!hasMore || _previewLoading) return;
                setState(() => _previewPage++);
                _loadPreview();
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _previewItem(Map<String, dynamic> item) {
    final scheme = Theme.of(context).colorScheme;
    final lastAccess = _str(item, 'last_access_time');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('#${textOf(item['id'])}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  textOf(item['path']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              Text('${textOf(item['bucket_name'])} #${textOf(item['bucket_id'])}',
                  style: const TextStyle(fontSize: 12)),
              Text(formatBytes(item['size']),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              Text('目标 ${textOf(item['target_tier'])}',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${formatDateTime(item['create_time'])} · '
            '${lastAccess.isNotEmpty ? '最近访问 ${formatDateTime(lastAccess)}' : '无访问记录'}'
            ' · 已 ${textOf(item['age_days'], fallback: '0')} 天',
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 6. 手动投递搬迁任务
// ---------------------------------------------------------------------------

class _EnqueueTab extends ConsumerStatefulWidget {
  const _EnqueueTab();

  @override
  ConsumerState<_EnqueueTab> createState() => _EnqueueTabState();
}

class _EnqueueTabState extends ConsumerState<_EnqueueTab> {
  String _action = 'to_cold';
  final _id = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final id = int.tryParse(_id.text.trim());
    if (id == null || id <= 0) {
      showSnack(context, '请输入有效的附件 ID', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(apiClientProvider).post<dynamic>(
            '/admin/cold_tier/enqueue',
            {'action': _action, 'id': id},
          );
      if (!mounted) return;
      showSnack(context, '已投递 $_action 任务：#$id');
      _id.clear();
      ref.invalidate(coldConfigProvider);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        _SectionCard(
          title: '手动投递搬迁任务',
          desc: '用于灰度验证或故障修复，任务经 Redis Stream 异步执行并校验源文件已移除。',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _action,
                decoration: const InputDecoration(
                  labelText: '搬迁方向',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'to_cold', child: Text('热 → 冷 (to_cold)')),
                  DropdownMenuItem(value: 'to_hot', child: Text('冷 → 热 (to_hot)')),
                ],
                onChanged: (value) => setState(() => _action = value ?? 'to_cold'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _id,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '附件 ID',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _submit,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                child: Text(_busy ? '投递中…' : '投递任务'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 7. 迁移记录
// ---------------------------------------------------------------------------

const _triggerLabels = <String, String>{
  'cold_manual': '手动启动',
  'cold_force': '强行启动',
  'auto': '自动扫描',
  'enqueue': '单文件投递',
  'promote': '访问回热',
};

const _statusLabels = <String, String>{
  'started': '已入队',
  'hold': '已拦截',
  'empty': '无候选',
  'success': '成功',
  'failed': '失败',
  'skipped': '跳过',
  'missing': '丢失',
};

class _MigrationsTab extends ConsumerStatefulWidget {
  const _MigrationsTab();

  @override
  ConsumerState<_MigrationsTab> createState() => _MigrationsTabState();
}

class _MigrationsTabState extends ConsumerState<_MigrationsTab> {
  final _runId = TextEditingController();
  String _trigger = '';
  int _limit = 50;
  int _offset = 0;
  List<Map<String, dynamic>> _items = [];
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
    _runId.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            '/admin/cold_tier/migrations',
            params: {
              'limit': _limit,
              'offset': _offset,
              if (_runId.text.trim().isNotEmpty) 'run_id': _runId.text.trim(),
              if (_trigger.isNotEmpty) 'trigger_type': _trigger,
            },
          );
      if (!mounted) return;
      setState(() {
        _items = _asMapList(res['items']);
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

  void _applyFilter() {
    _offset = 0;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalPages = _total <= 0 ? 1 : ((_total + _limit - 1) ~/ _limit);
    final currentPage = _offset ~/ _limit + 1;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _trigger,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: '来源',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('全部来源')),
                        ..._triggerLabels.entries.map((e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            )),
                      ],
                      onChanged: (value) {
                        setState(() => _trigger = value ?? '');
                        _applyFilter();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: '刷新记录',
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _runId,
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '按 run_id 过滤',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _applyFilter(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _loading ? null : _applyFilter,
                    child: const Text('筛选'),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading && _items.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _items.isEmpty
                  ? ErrorRetry(message: _error!, onRetry: _load)
                  : _items.isEmpty
                      ? ListView(children: const [
                          SizedBox(height: 80),
                          EmptyHint('暂无迁移记录'),
                        ])
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                            itemCount: _items.length,
                            itemBuilder: (_, i) => _buildRecord(_items[i]),
                          ),
                        ),
        ),
        SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '共 $_total 条 · 第 $currentPage / $totalPages 页 · 排序 id DESC',
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ),
                      DropdownButton<int>(
                        value: _limit,
                        underline: const SizedBox.shrink(),
                        isDense: true,
                        items: const [20, 50, 100, 200, 500]
                            .map((n) => DropdownMenuItem(
                                  value: n,
                                  child: Text('$n 条', style: const TextStyle(fontSize: 12)),
                                ))
                            .toList(),
                        onChanged: _loading
                            ? null
                            : (value) {
                                if (value == null) return;
                                setState(() {
                                  _limit = value;
                                  _offset = 0;
                                });
                                _load();
                              },
                      ),
                    ],
                  ),
                ),
                PagerBar(
                  page: currentPage,
                  hasMore: currentPage < totalPages,
                  loading: _loading,
                  summary: '',
                  onPrev: () {
                    if (currentPage <= 1 || _loading) return;
                    _offset = (currentPage - 2) * _limit;
                    _load();
                  },
                  onNext: () {
                    if (currentPage >= totalPages || _loading) return;
                    _offset = currentPage * _limit;
                    _load();
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  bool? _statusOk(String status) {
    if (status == 'success' || status == 'started') return true;
    if (status == 'failed' || status == 'hold' || status == 'missing') return false;
    return null;
  }

  Widget _buildRecord(Map<String, dynamic> row) {
    final scheme = Theme.of(context).colorScheme;
    final recordType = _str(row, 'record_type');
    final isRun = recordType == 'run';
    final trigger = _str(row, 'trigger_type');
    final status = _str(row, 'status');
    final error = _str(row, 'error_msg');
    final durationMs = intOf(row['duration_ms']) ?? 0;
    final bucketId = intOf(row['bucket_id']) ?? 0;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: isRun ? scheme.surfaceContainerHighest.withValues(alpha: 0.6) : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('#${textOf(row['id'])}',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(width: 8),
                Text(_triggerLabels[trigger] ?? (trigger.isEmpty ? '—' : trigger),
                    style: const TextStyle(fontSize: 12)),
                const SizedBox(width: 6),
                StatusPill(_statusLabels[status] ?? (status.isEmpty ? '—' : status),
                    ok: _statusOk(status)),
                const Spacer(),
                Text(
                  formatDateTime(row['created_at']),
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (isRun) ...[
              MetaRow('轮次', textOf(row['run_id']), mono: true),
              MetaRow(
                '数量 / 入队',
                '数量 ${textOf(row['limit_count'], fallback: '0')} · 入队 ${textOf(row['enqueued'], fallback: '0')}',
              ),
              MetaRow('Bucket', 'bucket #${bucketId > 0 ? bucketId : '全部'}'),
            ] else ...[
              MetaRow('附件', '#${textOf(row['attachment_id'])}'),
              MetaRow('路径', textOf(row['path']), mono: true),
              MetaRow(
                '大小 / 轮次',
                '${formatBytes(row['size'])}${_str(row, 'run_id').isNotEmpty ? ' · ${_str(row, 'run_id')}' : ''}',
              ),
              MetaRow('方向', '${textOf(row['from_tier'])} → ${textOf(row['to_tier'])}'),
              if (durationMs > 0) MetaRow('耗时', '$durationMs ms'),
            ],
            if (error.isNotEmpty) ...[
              const SizedBox(height: 4),
              InkWell(
                onTap: () => showMessageDialog(
                  context,
                  title: '迁移错误详情 #${textOf(row['id'])}',
                  message: error,
                  copyLabel: '复制错误信息',
                ),
                child: Text(
                  error,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: scheme.error),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 8. 丢失文件
// ---------------------------------------------------------------------------

class _MissingTab extends ConsumerStatefulWidget {
  const _MissingTab();

  @override
  ConsumerState<_MissingTab> createState() => _MissingTabState();
}

class _MissingTabState extends ConsumerState<_MissingTab> {
  static const _limit = 50;
  List<Map<String, dynamic>> _items = [];
  int _page = 1;
  bool _hasMore = false;
  final Set<int> _selected = {};
  bool _loading = false;
  bool _deleting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
            '/admin/cold_tier/missing',
            params: {'page': _page, 'limit': _limit},
          );
      if (!mounted) return;
      final items = _asMapList(res['items']);
      final ids = items.map((row) => intOf(row['id'])).whereType<int>().toSet();
      setState(() {
        _items = items;
        _hasMore = res['has_more'] == true;
        _selected.removeWhere((id) => !ids.contains(id));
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

  bool get _allChecked =>
      _items.isNotEmpty &&
      _items.every((row) => _selected.contains(intOf(row['id'])));

  void _toggleAll(bool? checked) {
    setState(() {
      if (checked == true) {
        _selected.addAll(_items.map((row) => intOf(row['id'])).whereType<int>());
      } else {
        _selected.clear();
      }
    });
  }

  void _toggleOne(int id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
    });
  }

  Future<void> _deleteSelected() async {
    if (_deleting || _selected.isEmpty) return;
    final ids = _selected.toList();
    final ok = await confirmAction(
      context,
      title: '彻底删除丢失文件',
      message: '将直接从数据库 DELETE 删除 ${ids.length} 条 missing 附件记录，无法恢复；后续同 MD5 文件重新上传会创建新记录。确认继续？',
      danger: true,
      confirmText: '彻底删除',
    );
    if (!ok || !mounted) return;
    setState(() => _deleting = true);
    try {
      final res = await ref.read(apiClientProvider).postJson<Map<String, dynamic>>(
            '/admin/cold_tier/missing/delete',
            {'ids': ids},
          );
      if (!mounted) return;
      showSnack(context, '已彻底删除 ${textOf(res['deleted'], fallback: '${ids.length}')} 条丢失附件记录');
      _selected.clear();
      if (_items.length <= ids.length && _page > 1) _page--;
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '热盘与冷盘均找不到有效文件的附件会标记 is_missing=1；批量删除会直接 DELETE 记录，不再保留软删除。',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                      ),
                      onPressed: (_selected.isEmpty || _deleting) ? null : _deleteSelected,
                      icon: const Icon(Icons.delete_forever_outlined, size: 18),
                      label: Text(
                        _deleting ? '删除中…' : '彻底删除已选 (${_selected.length})',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _loading ? null : _load,
                    child: const Text('刷新'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Checkbox(
                    value: _allChecked,
                    onChanged: _items.isEmpty ? null : _toggleAll,
                  ),
                  Text('全选本页', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading && _items.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _items.isEmpty
                  ? ErrorRetry(message: _error!, onRetry: _load)
                  : _items.isEmpty
                      ? ListView(children: const [
                          SizedBox(height: 60),
                          EmptyHint('暂无丢失文件'),
                        ])
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                            itemCount: _items.length,
                            itemBuilder: (_, i) => _buildItem(_items[i]),
                          ),
                        ),
        ),
        SafeArea(
          top: false,
          child: PagerBar(
            page: _page,
            hasMore: _hasMore,
            loading: _loading,
            onPrev: () {
              if (_page <= 1 || _loading) return;
              setState(() => _page--);
              _load();
            },
            onNext: () {
              if (!_hasMore || _loading) return;
              setState(() => _page++);
              _load();
            },
          ),
        ),
      ],
    );
  }

  Widget _buildItem(Map<String, dynamic> row) {
    final scheme = Theme.of(context).colorScheme;
    final id = intOf(row['id']) ?? 0;
    final checked = _selected.contains(id);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: checked
          ? scheme.primaryContainer.withValues(alpha: 0.35)
          : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _toggleOne(id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: checked,
                onChanged: (_) => _toggleOne(id),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('#$id',
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(width: 8),
                        Text(formatBytes(row['size']),
                            style: const TextStyle(fontSize: 12)),
                        const SizedBox(width: 8),
                        StatusPill(
                          textOf(row['storage_tier'], fallback: '未知分层'),
                          ok: null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      textOf(row['path']),
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                    if (_str(row, 'token').isNotEmpty)
                      Text(
                        _str(row, 'token'),
                        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      '创建 ${formatDateTime(row['create_time'])} · '
                      '丢失 ${formatDateTime(row['missing_at'])}',
                      style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                    ),
                    if (_str(row, 'md5').isNotEmpty)
                      Text(
                        'MD5 ${_str(row, 'md5')}',
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
