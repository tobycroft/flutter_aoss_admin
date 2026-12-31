import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';

final coldConfigProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final api = ref.watch(apiClientProvider);
  return api.get<Map<String, dynamic>>('/admin/cold_tier/config');
});

final upcomingProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, int>((ref, page) async {
  final api = ref.watch(apiClientProvider);
  return api.get<Map<String, dynamic>>('/admin/cold_tier/upcoming',
      params: {'page': page, 'limit': 20});
});

class ColdStoragePage extends ConsumerStatefulWidget {
  const ColdStoragePage({super.key});

  @override
  ConsumerState<ColdStoragePage> createState() => _ColdStoragePageState();
}

class _ColdStoragePageState extends ConsumerState<ColdStoragePage> {
  int _page = 1;

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(coldConfigProvider);
    final upcoming = ref.watch(upcomingProvider(_page));

    return Scaffold(
      appBar: AppBar(title: const Text('冷热存储')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: config.when(
                loading: () => const ListTile(title: Text('加载配置中…')),
                error: (e, _) => ListTile(
                  title: const Text('配置加载失败'),
                  subtitle: Text('$e'),
                  trailing: IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: () => ref.invalidate(coldConfigProvider),
                  ),
                ),
                data: (data) {
                  final tierCounts = data['tier_counts'];
                  final disk = data['disk'];
                  final hotDisk = data['hot_disk'];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('全局配置', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      if (tierCounts != null) Text('分层计数：$tierCounts'),
                      if (disk != null) Text('冷盘：$disk'),
                      if (hotDisk != null) Text('热盘：$hotDisk'),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('即将纳入冷存储的候选',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          upcoming.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Text('候选加载失败：$e'),
            data: (data) {
              final items = data['items'];
              final hasMore = data['has_more'] == true;
              return Column(
                children: [
                  if (items is List && items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('暂无候选'),
                    ),
                  if (items is List)
                    ...items.map((it) => Card(
                          child: ListTile(
                            title: Text(it.toString()),
                          ),
                        )),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TextButton(
                        onPressed: _page <= 1
                            ? null
                            : () => setState(() => _page -= 1),
                        child: const Text('上一页'),
                      ),
                      const SizedBox(width: 16),
                      Text('第 $_page 页'),
                      const SizedBox(width: 16),
                      TextButton(
                        onPressed: hasMore
                            ? () => setState(() => _page += 1)
                            : null,
                        child: const Text('下一页'),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
