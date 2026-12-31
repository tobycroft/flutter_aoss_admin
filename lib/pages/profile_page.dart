import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/auth_state.dart';

class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authStateProvider);
    final user = auth.user;
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ListView(
        children: [
          const SizedBox(height: 24),
          const Icon(Icons.account_circle, size: 80, color: Colors.grey),
          const SizedBox(height: 12),
          Text(
            (user?.nickname.isNotEmpty ?? false)
                ? user!.nickname
                : (user?.username ?? '未登录'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          if (user?.isSuper == true)
            const Text('超级管理员',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.blue)),
          const SizedBox(height: 32),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('退出登录'),
            onTap: () async {
              await ref.read(authStateProvider.notifier).logout();
            },
          ),
        ],
      ),
    );
  }
}
