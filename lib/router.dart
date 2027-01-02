import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'state/auth_state.dart';
import 'pages/login_page.dart';
import 'pages/shell_page.dart';

/// 全局根 Navigator Key：供更新弹窗等全局对话框在任意页面（含登录页）使用。
final rootNavigatorKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authStateProvider);
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: auth.booting
        ? '/splash'
        : (auth.loggedIn ? '/home' : '/login'),
    redirect: (context, state) {
      if (auth.booting) {
        return state.matchedLocation == '/splash' ? null : '/splash';
      }
      final loggedIn = auth.loggedIn;
      final goingToLogin = state.matchedLocation == '/login';
      if (!loggedIn) return goingToLogin ? null : '/login';
      if (loggedIn && goingToLogin) return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const _Splash()),
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/home', builder: (_, _) => const ShellPage()),
    ],
  );
});

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
