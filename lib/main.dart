import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'router.dart';
import 'state/theme_state.dart';
import 'state/updater.dart';
import 'widgets/update_dialog.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: AossAdminApp()));
}

class AossAdminApp extends ConsumerStatefulWidget {
  const AossAdminApp({super.key});

  @override
  ConsumerState<AossAdminApp> createState() => _AossAdminAppState();
}

class _AossAdminAppState extends ConsumerState<AossAdminApp> {
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    // App 一打开就立即检查更新：登录页也能弹出更新提示，
    // 不再依赖进入首页后才触发检查。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(autoUpdateProvider.notifier).check();
    });
  }

  Future<void> _showAutoUpdate(UpdateInfo info) async {
    if (!mounted) return;
    // 使用根 Navigator 下的 OverlayContext，保证无论当前停留在登录页、
    // 闪屏页还是首页，都能弹出更新与下载进度对话框。
    final dialogContext = rootNavigatorKey.currentState?.overlay?.context;
    if (dialogContext == null) return;
    final notifier = ref.read(autoUpdateProvider.notifier);
    await showUpdateDialog(
      context: dialogContext,
      info: info,
      updater: ref.read(updaterProvider),
      allowSkip: true,
      onDismiss: notifier.dismiss,
      onSkip: () => notifier.dismiss(skip: true),
    );
    _dialogOpen = false;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(autoUpdateProvider, (_, next) {
      if (next.showDialog && next.info != null && !_dialogOpen) {
        _dialogOpen = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _showAutoUpdate(next.info!);
        });
      }
    });
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final oledEnabled = ref.watch(oledEnabledProvider);
    final light = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      useMaterial3: true,
    );
    final baseDarkScheme = ColorScheme.fromSeed(
      seedColor: Colors.blue,
      brightness: Brightness.dark,
    );
    final darkScheme = oledEnabled
        ? baseDarkScheme.copyWith(
            surface: Colors.black,
            surfaceContainerLowest: Colors.black,
            surfaceContainerLow: const Color(0xFF080808),
            surfaceContainer: const Color(0xFF0D0D0D),
            surfaceContainerHigh: const Color(0xFF141414),
            surfaceContainerHighest: const Color(0xFF1B1B1B),
          )
        : baseDarkScheme;
    final dark = ThemeData(
      colorScheme: darkScheme,
      scaffoldBackgroundColor: oledEnabled ? Colors.black : null,
      canvasColor: oledEnabled ? Colors.black : null,
      appBarTheme: oledEnabled
          ? const AppBarTheme(
              backgroundColor: Colors.black,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
            )
          : null,
      navigationBarTheme: oledEnabled
          ? const NavigationBarThemeData(
              backgroundColor: Colors.black,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
            )
          : null,
      useMaterial3: true,
    );
    return MaterialApp.router(
      title: 'AOSS 控制台',
      debugShowCheckedModeBanner: false,
      theme: light,
      darkTheme: dark,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
