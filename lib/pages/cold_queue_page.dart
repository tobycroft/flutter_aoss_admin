import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../state/auth_state.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

// 正在执行的迁移队列：SSE 实时同步「正在执行 / 待执行」任务，
// 完成一个即从列表移除，并支持暂停、恢复、停止并清空队列。

class ColdQueuePage extends ConsumerStatefulWidget {
  const ColdQueuePage({super.key});

  @override
  ConsumerState<ColdQueuePage> createState() => _ColdQueuePageState();
}

class _ColdQueuePageState extends ConsumerState<ColdQueuePage> {
  Map<String, dynamic> _stats = <String, dynamic>{};
  final List<Map<String, dynamic>> _executing = [];
  final List<Map<String, dynamic>> _pending = [];
  int _pendingTotal = 0;
  bool _loading = true;
  bool _connected = false;
  bool _disposed = false;
  String _busyAction = '';
  CancelToken? _cancelToken;
  Timer? _reconnectTimer;
  int _reconnectDelay = 1000;
  final StringBuffer _dataBuffer = StringBuffer();

  @override
  void initState() {
    super.initState();
    unawaited(_loadStatus());
    unawaited(_connectStream());
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelToken?.cancel();
    _reconnectTimer?.cancel();
    super.dispose();
  }

  bool _flag(dynamic value) => flagOn(value);

  String _str(dynamic value, {String fallback = ''}) => textOf(value, fallback: fallback);

  String _actionText(Map<String, dynamic> task) {
    return _str(task['action']) == 'to_hot' ? '冷 → 热（回热）' : '热 → 冷';
  }

  String _triggerText(Map<String, dynamic> task) {
    switch (_str(task['trigger_type'])) {
      case 'cold_force':
        return '强行启动';
      case 'cold_manual':
        return '手动启动';
      case 'auto':
        return '自动扫描';
      case 'enqueue':
        return '手动投递';
      case 'promote':
        return '访问回热';
      default:
        return _str(task['trigger_type']);
    }
  }

  String _formatDuration(num ms) {
    final sec = (ms / 1000).round().clamp(0, 1 << 30);
    if (sec < 60) return '$sec 秒';
    final min = sec ~/ 60;
    final rest = sec % 60;
    if (min < 60) return '$min 分 $rest 秒';
    return '${min ~/ 60} 时 ${min % 60} 分';
  }

  String _formatTtl(num sec) {
    final s = sec.round();
    if (s <= 0) return '—';
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final r = s % 60;
    if (h > 0) return '$h 时 $m 分';
    if (m > 0) return '$m 分 $r 秒';
    return '$r 秒';
  }

  void _applySnapshot(dynamic raw) {
    final map = asMap(raw);
    final stats = asMap(map['stats']);
    final executing = asMapList(map['executing']);
    final pending = asMapList(map['pending']);
    setState(() {
      _stats = stats;
      _executing
        ..clear()
        ..addAll(executing);
      _pending
        ..clear()
        ..addAll(pending);
      _pendingTotal = intOf(map['pending_total']) ?? _pending.length;
      _loading = false;
    });
  }

  void _removeTask(String messageId) {
    if (messageId.isEmpty) return;
    var changed = false;
    if (_executing.any((t) => _str(t['message_id']) == messageId)) {
      _executing.removeWhere((t) => _str(t['message_id']) == messageId);
      changed = true;
    }
    if (_pending.any((t) => _str(t['message_id']) == messageId)) {
      _pending.removeWhere((t) => _str(t['message_id']) == messageId);
      if (_pendingTotal > _pending.length) {
        _pendingTotal = _pendingTotal - 1;
      }
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  void _handleEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    switch (_str(event['type'])) {
      case 'snapshot':
        _applySnapshot(event);
        break;
      case 'stats':
        setState(() {
          _stats = asMap(event['stats']);
          _loading = false;
        });
        break;
      case 'start':
        final task = asMap(event['task']);
        if (task.isEmpty) break;
        final messageId = _str(task['message_id']);
        _removeTask(messageId);
        task['status'] = 'executing';
        setState(() {
          _executing.removeWhere((t) => _str(t['message_id']) == messageId);
          _executing.insert(0, task);
        });
        break;
      case 'enqueued':
        final task = asMap(event['task']);
        if (task.isEmpty) break;
        final messageId = _str(task['message_id']);
        final exists = _executing.any((t) => _str(t['message_id']) == messageId) ||
            _pending.any((t) => _str(t['message_id']) == messageId);
        if (!exists) {
          setState(() {
            _pending.add(task);
            if (_pendingTotal < _pending.length) _pendingTotal = _pending.length;
          });
        }
        break;
      case 'done':
        _removeTask(_str(event['message_id']));
        break;
      case 'cleared':
        setState(() {
          _executing.clear();
          _pending.clear();
          _pendingTotal = 0;
          _stats = {
            ..._stats,
            'paused': true,
            'stream_length': 0,
            'pending_count': 0,
            'pending_tasks': 0,
            'executing_count': 0,
            'manual_active': false,
            'manual_quota': 0,
            'manual_ttl_sec': 0,
          };
        });
        break;
      case 'state':
        setState(() {
          _stats = {..._stats, 'paused': _flag(event['paused'])};
        });
        break;
      case 'error':
        if (_str(event['message']).isNotEmpty) {
          showSnack(context, _str(event['message']), error: true);
        }
        break;
    }
  }

  void _dispatchSse() {
    final raw = _dataBuffer.toString().trim();
    _dataBuffer.clear();
    if (raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _handleEvent(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {
      // 忽略无法解析的数据块。
    }
  }

  Future<void> _loadStatus() async {
    try {
      final api = ref.read(apiClientProvider);
      final data = await api.get<dynamic>('/admin/cold_tier/queue/status');
      if (!mounted) return;
      _applySnapshot(data);
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _connectStream() async {
    if (_disposed || !mounted) return;
    _cancelToken?.cancel();
    final cancel = CancelToken();
    _cancelToken = cancel;
    try {
      final dio = ref.read(dioProvider);
      final resp = await dio.get<ResponseBody>(
        '/admin/cold_tier/queue/stream',
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Accept': 'text/event-stream'},
          receiveTimeout: const Duration(seconds: 60),
        ),
        cancelToken: cancel,
      );
      final contentType = resp.headers.value('content-type') ?? '';
      if (!contentType.contains('text/event-stream')) {
        await ref.read(apiClientProvider).clearToken();
        if (mounted) ref.read(authStateProvider.notifier).forceLogout();
        return;
      }
      final body = resp.data;
      if (body == null) throw Exception('队列推送流为空');
      if (!mounted) return;
      setState(() {
        _connected = true;
        _loading = false;
        _reconnectDelay = 1000;
      });
      final lines = body.stream
          .map<List<int>>((chunk) => chunk)
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        if (_disposed || cancel.isCancelled || !mounted) return;
        if (line.isEmpty) {
          _dispatchSse();
        } else if (line.startsWith('data:')) {
          _dataBuffer.write(line.substring(5).trim());
        }
      }
      if (_disposed || cancel.isCancelled) return;
      throw Exception('SSE 连接已断开');
    } catch (e) {
      if (_disposed || cancel.isCancelled || !mounted) return;
      if (e is DioException) {
        final status = e.response?.statusCode;
        if (status == 401 || status == 302) {
          await ref.read(apiClientProvider).clearToken();
          if (mounted) ref.read(authStateProvider.notifier).forceLogout();
          return;
        }
      }
      setState(() => _connected = false);
      unawaited(_loadStatus());
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    final delay = _reconnectDelay;
    _reconnectTimer = Timer(Duration(milliseconds: delay), () {
      if (_disposed || !mounted) return;
      _reconnectDelay = (_reconnectDelay + 1000).clamp(1000, 5000);
      unawaited(_connectStream());
    });
  }

  Future<void> _postAction(String action, String successMessage) async {
    if (_busyAction.isNotEmpty) return;
    setState(() => _busyAction = action);
    try {
      final api = ref.read(apiClientProvider);
      await api.postJson('/admin/cold_tier/queue/$action');
      if (mounted) showSnack(context, successMessage);
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busyAction = '');
    }
  }

  Future<void> _pause() => _postAction('pause', '队列已暂停：当前在途文件会安全完成后停止拉取新任务');

  Future<void> _resume() => _postAction('resume', '队列已恢复执行');

  Future<void> _clear() async {
    if (_busyAction.isNotEmpty) return;
    final ok = await confirmAction(
      context,
      title: '停止并清空队列',
      message: '将立即停止队列执行并清空所有待执行任务与手动额度，当前正在复制的单个文件会安全完成后停止。确定继续吗？',
      danger: true,
      confirmText: '停止并清空',
    );
    if (!ok) return;
    await _postAction('clear', '队列已停止并清空');
  }

  Widget _statCard(BuildContext context, String label, String value, String hint) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Card(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
              const SizedBox(height: 4),
              Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Text(hint,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _taskCard(BuildContext context, Map<String, dynamic> task, {required bool executing}) {
    final scheme = Theme.of(context).colorScheme;
    final path = _str(task['path']);
    final meta = <String>[
      'ID ${_str(task['id'])}',
      formatBytes(task['size']),
      _actionText(task),
      '${_str(task['from_tier'], fallback: '-')} → ${_str(task['target_tier'], fallback: '-')}',
      _triggerText(task),
    ].where((e) => e.isNotEmpty).toList();
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              path.isEmpty ? '（无路径）' : path,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              meta.join(' · '),
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Text(
              executing
                  ? '已执行 ${_formatDuration(task['idle_ms'] ?? 0)}${((intOf(task['retry_count']) ?? 0) > 0) ? ' · 重试 ${intOf(task['retry_count'])}' : ''}'
                  : '入队时间 ${(task['created_at'] ?? '').toString().isEmpty ? '-' : formatDateTime(task['created_at'])}',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final paused = _flag(_stats['paused']);
    final quota = intOf(_stats['manual_quota']) ?? 0;
    final ttl = intOf(_stats['manual_ttl_sec']) ?? 0;
    final enabled = _flag(_stats['enabled']);
    final windowActive = _flag(_stats['window_active']);
    final modeLabel = quota > 0
        ? '手动额度执行中'
        : (enabled && windowActive
            ? '自动检查窗口内'
            : (paused
                ? '队列已暂停'
                : (!enabled ? '总开关关闭' : '等待自动检查窗口')));
    final pendingTotal = _pendingTotal < _pending.length ? _pending.length : _pendingTotal;

    return Scaffold(
      appBar: AppBar(
        title: const Text('正在执行的迁移任务'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: StatusPill(_connected ? 'SSE 已连接' : 'SSE 重连中…', ok: _connected ? true : null),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadStatus,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        StatusPill(paused ? '已暂停 / 已停止' : '运行中', ok: !paused),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '完成一个即从列表移除，支持队列暂停、恢复与停止清空。',
                            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _statCard(context, '正在执行', '${_executing.length}', '当前在途任务'),
                        const SizedBox(width: 8),
                        _statCard(context, '待执行', '$pendingTotal', 'Stream 排队任务'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _statCard(context, '手动额度', '$quota', '有效期 ${_formatTtl(ttl)}'),
                        const SizedBox(width: 8),
                        _statCard(context, '运行模式', modeLabel, '更新 ${formatDateTime(_stats['updated_at'])}'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busyAction.isNotEmpty || paused ? null : _pause,
                            icon: const Icon(Icons.pause, size: 18),
                            label: const Text('暂停队列'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _busyAction.isNotEmpty || !paused ? null : _resume,
                            icon: const Icon(Icons.play_arrow, size: 18),
                            label: const Text('恢复队列'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _busyAction.isNotEmpty ? null : _clear,
                        style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('停止并清空队列'),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '暂停后当前在途文件会安全完成再停止；恢复会补足本队列剩余任务的执行额度。',
                      style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '正在执行（${_executing.length}）',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ),
            if (_executing.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  child: Center(
                    child: Text(
                      _loading ? '正在加载…' : '当前没有正在执行的任务',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverList.builder(
                  itemCount: _executing.length,
                  itemBuilder: (context, index) => _taskCard(context, _executing[index], executing: true),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              sliver: SliverToBoxAdapter(
                child: Text(
                  '待执行（$pendingTotal）',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            if (_pending.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  child: Center(
                    child: Text(
                      _loading ? '正在加载…' : '当前没有待执行的任务',
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                sliver: SliverList.builder(
                  itemCount: _pending.length,
                  itemBuilder: (context, index) => _taskCard(context, _pending[index], executing: false),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
