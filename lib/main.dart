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
    ref.read(autoUpdateProvider.notifier).schedule();
  }

  Future<void> _showAutoUpdate(UpdateInfo info) async {
    if (!mounted) return;
    final notifier = ref.read(autoUpdateProvider.notifier);
    await showUpdateDialog(
      context: context,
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
    final light = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      useMaterial3: true,
    );
    final dark = ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.blue,
        brightness: Brightness.dark,
      ),
      useMaterial3: true,
    );
    return MaterialApp.router(
      title: 'AossTGW 控制台',
      debugShowCheckedModeBanner: false,
      theme: light,
      darkTheme: dark,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
