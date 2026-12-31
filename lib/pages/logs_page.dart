import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';

final loginLogProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, int>((ref, page) async {
  final api = ref.watch(apiClientProvider);
  return api.get<Map<String, dynamic>>('/admin/login_log',
      params: {'page': page, 'limit': 20});
});

class LogsPage extends ConsumerStatefulWidget {
  const LogsPage({super.key});

  @override
  ConsumerState<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends ConsumerState<LogsPage> {
  int _page = 1;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(loginLogProvider(_page));
    return Scaffold(
      appBar: AppBar(title: const Text('登录日志')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (data) {
          final list = data['list'] ?? data['items'] ?? data['data'];
          return Column(
            children: [
              Expanded(
                child: list is List
                    ? ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (_, i) => Card(
                          margin: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          child: ListTile(
                            title: Text(list[i].toString()),
                          ),
                        ),
                      )
                    : ListView(children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(data.toString()),
                        ),
                      ]),
              ),
              SafeArea(
                top: false,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton(
                      onPressed:
                          _page <= 1 ? null : () => setState(() => _page -= 1),
                      child: const Text('上一页'),
                    ),
                    Text('第 $_page 页'),
                    TextButton(
                      onPressed: () => setState(() => _page += 1),
                      child: const Text('下一页'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
