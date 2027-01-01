import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../state/auth_state.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

final consoleProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final api = ref.watch(apiClientProvider);
  return api.get<Map<String, dynamic>>('/admin/console');
});

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(consoleProvider);
    final auth = ref.watch(authStateProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('控制台概览'),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(consoleProvider),
          ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorRetry(
          message: '$e',
          onRetry: () => ref.invalidate(consoleProvider),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(consoleProvider);
            await ref.read(consoleProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            children: [
              _HeaderCard(data: data, fallbackUser: auth.user),
              const SizedBox(height: 12),
              _KpiGrid(kpi: data['kpi']),
              const SizedBox(height: 12),
              _HealthCard(health: data['health']),
              const SizedBox(height: 12),
              _ChartsCard(charts: data['charts']),
              const SizedBox(height: 12),
              _ResourcesCard(resources: data['resources']),
              const SizedBox(height: 12),
              _RecentLoginsCard(
                title: '最近管理员登录',
                items: data['recent_admin_login'],
                timeKey: 'create_time',
              ),
              const SizedBox(height: 12),
              _RecentLoginsCard(
                title: '最近门户登录',
                items: data['recent_portal_login'],
                timeKey: 'date',
                showUid: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.data, required this.fallbackUser});

  final Map<String, dynamic> data;
  final AdminUser? fallbackUser;

  @override
  Widget build(BuildContext context) {
    final user = data['user'];
    String name = '';
    if (user is Map) {
      name = (user['nickname']?.toString().isNotEmpty ?? false)
          ? user['nickname'].toString()
          : (user['username']?.toString() ?? '');
    }
    if (name.isEmpty) {
      name = (fallbackUser?.nickname.isNotEmpty ?? false)
          ? fallbackUser!.nickname
          : (fallbackUser?.username ?? '管理员');
    }
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.primaryContainer.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$name，欢迎使用 AOSS 安全管理面板',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              '数据更新时间：${formatDateTime(data['updated_at'])}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.kpi});

  final dynamic kpi;

  @override
  Widget build(BuildContext context) {
    final map = kpi is Map ? Map<String, dynamic>.from(kpi as Map) : <String, dynamic>{};
    final cards = <_KpiData>[
      _KpiData('admin_users', '管理员', Icons.people_outline),
      _KpiData('active_admins', '启用管理员', Icons.verified_user_outlined),
      _KpiData('super_admins', '超级管理员', Icons.shield_outlined),
      _KpiData('admin_login_total', '管理员登录', Icons.login),
      _KpiData('portal_login_total', '门户登录', Icons.public),
      _KpiData('acme_certs', '有效证书', Icons.workspace_premium_outlined),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final width = (constraints.maxWidth - spacing * 2) / 3;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards.map((card) {
            final value = map[card.key];
            return SizedBox(
              width: width,
              child: Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(card.icon,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(height: 8),
                      Text(
                        value == null ? '—' : textOf(value),
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        card.label,
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}

class _KpiData {
  const _KpiData(this.key, this.label, this.icon);
  final String key;
  final String label;
  final IconData icon;
}

class _HealthCard extends StatelessWidget {
  const _HealthCard({required this.health});

  final dynamic health;

  @override
  Widget build(BuildContext context) {
    final map = health is Map ? Map<String, dynamic>.from(health as Map) : <String, dynamic>{};
    final adminRate = doubleOf(map['admin_login_success_rate']) ?? 0;
    final portalRate = doubleOf(map['portal_login_success_rate']) ?? 0;
    return _Panel(
      title: '登录健康度',
      child: Column(
        children: [
          _RateBar(label: '管理员登录成功率', rate: adminRate),
          const SizedBox(height: 12),
          _RateBar(label: '门户登录成功率', rate: portalRate),
        ],
      ),
    );
  }
}

class _RateBar extends StatelessWidget {
  const _RateBar({required this.label, required this.rate});

  final String label;
  final double rate;

  @override
  Widget build(BuildContext context) {
    final clamped = (rate / 100).clamp(0.0, 1.0);
    final color = clamped >= 0.9
        ? Colors.green
        : (clamped >= 0.7 ? Colors.orange : Colors.red);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
            Text(
              '${rate.toStringAsFixed(1)}%',
              style: TextStyle(fontWeight: FontWeight.bold, color: color),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: clamped.toDouble(),
            minHeight: 6,
            color: color,
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        ),
      ],
    );
  }
}

class _ChartsCard extends StatelessWidget {
  const _ChartsCard({required this.charts});

  final dynamic charts;

  @override
  Widget build(BuildContext context) {
    final map = charts is Map ? Map<String, dynamic>.from(charts as Map) : <String, dynamic>{};
    final admin = map['admin_login'];
    final portal = map['portal_login'];
    return _Panel(
      title: '登录分布',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _LoginBars(title: '管理员登录', data: admin),
          const SizedBox(height: 16),
          _LoginBars(title: '门户登录', data: portal),
        ],
      ),
    );
  }
}

class _LoginBars extends StatelessWidget {
  const _LoginBars({required this.title, required this.data});

  final String title;
  final dynamic data;

  @override
  Widget build(BuildContext context) {
    final map = data is Map ? Map<String, dynamic>.from(data as Map) : <String, dynamic>{};
    final labels = map['labels'] is List ? (map['labels'] as List) : const [];
    final values = map['values'] is List ? (map['values'] as List) : const [];
    final total = values.fold<double>(0, (sum, v) => sum + (doubleOf(v) ?? 0));
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        for (var i = 0; i < labels.length; i++) ...[
          Builder(builder: (context) {
            final value = i < values.length ? (doubleOf(values[i]) ?? 0) : 0.0;
            final ratio = total > 0 ? value / total : 0.0;
            final isFail = labels[i].toString().contains('失败');
            final color = isFail ? Colors.red : Colors.green;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(width: 44, child: Text(labels[i].toString(), style: const TextStyle(fontSize: 12))),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 8,
                        color: color,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 88,
                    child: Text(
                      '${value.round()}（${(ratio * 100).toStringAsFixed(1)}%）',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }
}

class _ResourcesCard extends StatelessWidget {
  const _ResourcesCard({required this.resources});

  final dynamic resources;

  @override
  Widget build(BuildContext context) {
    final list = resources is List ? resources : const [];
    if (list.isEmpty) return const SizedBox.shrink();
    return _Panel(
      title: '资源统计',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) const Divider(height: 20),
            Builder(builder: (context) {
              final item = list[i];
              if (item is! Map) return const SizedBox.shrink();
              final domain = item['domain']?.toString() ?? '资源';
              final rows = item['rows'] is List ? (item['rows'] as List) : const [];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(domain,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  for (final row in rows)
                    if (row is Map)
                      MetaRow(
                        row['label']?.toString() ?? '',
                        textOf(row['value']),
                      ),
                ],
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _RecentLoginsCard extends StatelessWidget {
  const _RecentLoginsCard({
    required this.title,
    required this.items,
    required this.timeKey,
    this.showUid = false,
  });

  final String title;
  final dynamic items;
  final String timeKey;
  final bool showUid;

  @override
  Widget build(BuildContext context) {
    final list = items is List ? items : const [];
    return _Panel(
      title: title,
      child: list.isEmpty
          ? Text(
              '暂无记录',
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            )
          : Column(
              children: [
                for (final item in list)
                  if (item is Map)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        item['username']?.toString() ?? '—',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontSize: 13, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    if (showUid &&
                                        item['uid'] != null &&
                                        item['uid'].toString() != '0')
                                      Text(
                                        ' #${item['uid']}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                      ),
                                    const SizedBox(width: 8),
                                    StatusPill(
                                      flagOn(item['success']) ? '成功' : '失败',
                                      ok: flagOn(item['success']),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    item['ip']?.toString() ?? '',
                                    if ((item['reason']?.toString() ?? '').isNotEmpty)
                                      item['reason'].toString(),
                                  ].where((s) => s.isNotEmpty).join(' · '),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatDateTime(item[timeKey]),
                            style: TextStyle(
                              fontSize: 11,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}
