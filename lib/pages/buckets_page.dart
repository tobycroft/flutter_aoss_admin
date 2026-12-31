import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';

/// 对齐 Web 端 Resource.vue：统一走 `/admin/resource/{name}/list`。
/// 手机端只读展示 V3 Bucket 列表。
final bucketsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final api = ref.watch(apiClientProvider);
  return api.get<Map<String, dynamic>>('/admin/resource/v3_storage/list',
      params: {'page': 1, 'limit': 50});
});

class BucketsPage extends ConsumerWidget {
  const BucketsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(bucketsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('存储管理')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('加载失败：$e'),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => ref.invalidate(bucketsProvider),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
        data: (data) {
          final list = data['list'] ?? data['items'] ?? data['data'];
          if (list is! List || list.isEmpty) {
            return RefreshIndicator(
              onRefresh: () async => ref.invalidate(bucketsProvider),
              child: ListView(children: [
                const SizedBox(height: 120),
                const Center(child: Text('暂无 Bucket')),
              ]),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(bucketsProvider),
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final row = list[i];
                String title = '';
                String subtitle = '';
                if (row is Map<String, dynamic>) {
                  title = (row['name'] ?? row['bucket'] ?? row['id'] ?? '').toString();
                  final type = row['type']?.toString() ?? '';
                  final url = row['url']?.toString() ?? '';
                  final size = row['size_limit']?.toString() ?? '';
                  subtitle = [type, url, size]
                      .where((s) => s.isNotEmpty)
                      .join(' · ');
                }
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: ListTile(
                    leading: const Icon(Icons.folder),
                    title: Text(title.isEmpty ? 'Bucket #$i' : title),
                    subtitle: subtitle.isEmpty ? null : Text(subtitle),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
