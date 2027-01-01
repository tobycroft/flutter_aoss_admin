import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:aoss_admin/state/proxy_state.dart';
import 'package:aoss_admin/state/updater.dart';

class _FakeUpdater extends Updater {
  _FakeUpdater(this.info) : super(Dio(), const ProxyConfig());

  final UpdateInfo info;
  int calls = 0;

  @override
  Future<UpdateInfo> check() async {
    calls++;
    return info;
  }
}

void main() {
  const newVersion = UpdateInfo(
    latestVersion: 'v1.0.5+5',
    latestBuild: 5,
    apkUrl: 'https://example.com/app.apk',
    releaseNotes: '修复问题',
    hasUpdate: true,
  );

  ProviderContainer makeContainer(Updater updater) => ProviderContainer(
        overrides: [updaterProvider.overrideWithValue(updater)],
      );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('发现有更新时提示，6 小时内不重复请求', () async {
    final fake = _FakeUpdater(newVersion);
    final container = makeContainer(fake);
    addTearDown(container.dispose);

    final notifier = container.read(autoUpdateProvider.notifier);
    await notifier.check();
    expect(container.read(autoUpdateProvider).showDialog, isTrue);
    expect(fake.calls, 1);

    await notifier.dismiss();
    await notifier.check();
    expect(fake.calls, 1);
    expect(container.read(autoUpdateProvider).showDialog, isFalse);
  });

  test('已跳过的版本在冷却结束后仍不提示', () async {
    SharedPreferences.setMockInitialValues({
      'aoss_update_last_auto_check_ms':
          DateTime.now().millisecondsSinceEpoch - 7 * 3600 * 1000,
      'aoss_update_skipped_build': 5,
    });
    final fake = _FakeUpdater(newVersion);
    final container = makeContainer(fake);
    addTearDown(container.dispose);

    await container.read(autoUpdateProvider.notifier).check();
    expect(fake.calls, 1);
    expect(container.read(autoUpdateProvider).showDialog, isFalse);
  });

  test('代理开启但未配置完整时静默跳过', () async {
    SharedPreferences.setMockInitialValues({'update_proxy_enabled': true});
    final fake = _FakeUpdater(newVersion);
    final container = makeContainer(fake);
    addTearDown(container.dispose);

    // 先触发 ProxyConfigNotifier 创建，再等它从 SharedPreferences 异步恢复配置。
    container.read(proxyConfigProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await container.read(autoUpdateProvider.notifier).check();
    expect(fake.calls, 0);
    expect(container.read(autoUpdateProvider).showDialog, isFalse);
  });
}
