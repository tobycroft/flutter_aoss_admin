import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';

final consoleProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final api = ref.watch(apiClientProvider);
  final data = await api.get<Map<String, dynamic>>('/admin/console');
  return data;
});

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(consoleProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('控制台概览')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('加载失败：$e'),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => ref.invalidate(consoleProvider),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
        data: (data) {
          final kpi = data['kpi'];
          final entries = <MapEntry<String, String>>[];
          if (kpi is Map<String, dynamic>) {
            const labels = {
              'v3_projects': 'V3 项目',
              'projects': '项目',
              'v3_storages': 'V3 存储',
              'storages': '存储',
              'attachments': '附件',
              'cert_sites': '证书站点',
              'acme_certs': 'ACME 证书',
              'admin_users': '管理员',
            };
            kpi.forEach((key, value) {
              entries.add(MapEntry(labels[key] ?? key.toString(), value.toString()));
            });
          }
          if (entries.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('原始响应', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(data.toString()),
              ],
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(consoleProvider),
            child: GridView.count(
              crossAxisCount: 2,
              padding: const EdgeInsets.all(16),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.6,
              children: entries.map((e) {
                return Card(
                  elevation: 0,
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(e.value,
                            style: const TextStyle(
                                fontSize: 26, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(e.key,
                            style: TextStyle(color: Colors.grey[600])),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          );
        },
      ),
    );
  }
}
