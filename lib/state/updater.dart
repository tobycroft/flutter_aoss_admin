import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socks5_proxy/socks_client.dart';

import 'proxy_state.dart';

/// GitHub 仓库（与 remote 一致）。
const gitRepo = 'tobycroft/flutter_aoss_admin';

/// 发布通道：stable=正式版，preview=测试版（CI 通过 --dart-define 注入）。
const appChannel = String.fromEnvironment('APP_CHANNEL', defaultValue: 'stable');

@immutable
class UpdateInfo {
  final String latestVersion; // 形如 v1.0.1+2
  final int latestBuild;
  final String apkUrl;
  final String releaseNotes;
  final bool hasUpdate;

  const UpdateInfo({
    required this.latestVersion,
    required this.latestBuild,
    required this.apkUrl,
    required this.releaseNotes,
    required this.hasUpdate,
  });
}

/// Proxy 模式已开启但未配置完整时抛出，message 直接用于界面提示。
class ProxyConfigException implements Exception {
  ProxyConfigException(this.message);

  final String message;

  @override
  String toString() => message;
}

class Updater {
  Updater(this._dio, this._proxy);

  final Dio _dio;
  final ProxyConfig _proxy;

  void _ensureProxyReady() {
    if (_proxy.enabled && !_proxy.isConfigured) {
      throw ProxyConfigException('Proxy 模式已开启，请先在「我的 → Proxy 模式」中配置代理服务器');
    }
  }

  /// 读取当前安装的 build number。
  Future<int> currentBuild() async {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  /// 查询 GitHub release，返回是否有更新。
  /// 正式版只查 `/releases/latest`（GitHub 自动忽略预发布）；
  /// 测试版从 `/releases` 里取最新一条 prerelease。
  Future<UpdateInfo> check() async {
    _ensureProxyReady();
    final current = await currentBuild();
    Map<String, dynamic>? release;
    if (appChannel == 'preview') {
      final resp = await _dio.get<dynamic>(
        'https://api.github.com/repos/$gitRepo/releases?per_page=30',
        options: Options(headers: {'Accept': 'application/vnd.github+json'}),
      );
      final raw = resp.data is String ? jsonDecode(resp.data as String) : resp.data;
      if (raw is List) {
        for (final item in raw) {
          if (item is Map && item['prerelease'] == true) {
            release = Map<String, dynamic>.from(item);
            break;
          }
        }
      }
    } else {
      final resp = await _dio.get<dynamic>(
        'https://api.github.com/repos/$gitRepo/releases/latest',
        options: Options(headers: {'Accept': 'application/vnd.github+json'}),
      );
      final raw = resp.data is String ? jsonDecode(resp.data as String) : resp.data;
      if (raw is Map) {
        release = Map<String, dynamic>.from(raw);
      }
    }
    if (release == null) {
      return const UpdateInfo(
        latestVersion: '',
        latestBuild: 0,
        apkUrl: '',
        releaseNotes: '',
        hasUpdate: false,
      );
    }
    final tag = release['tag_name']?.toString() ?? '';
    // tag 形如 v1.0.1+2 或 v1.0.1-preview+2，取 + 后的 build number 比较。
    final match = RegExp(r'\+(\d+)').firstMatch(tag);
    final build = int.tryParse(match?.group(1) ?? '') ?? 0;
    String apkUrl = '';
    final assets = release['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is Map && (a['name']?.toString().endsWith('.apk') ?? false)) {
          apkUrl = a['browser_download_url']?.toString() ?? '';
          break;
        }
      }
    }
    return UpdateInfo(
      latestVersion: tag,
      latestBuild: build,
      apkUrl: apkUrl,
      releaseNotes: release['body']?.toString() ?? '',
      hasUpdate: build > current && apkUrl.isNotEmpty,
    );
  }

  /// 下载 APK 到临时目录，返回文件。
  Future<File> downloadApk(String url, void Function(int, int) onProgress) async {
    _ensureProxyReady();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/aoss_admin_update.apk');
    await _dio.download(
      url,
      file.path,
      onReceiveProgress: onProgress,
      options: Options(headers: {
        'Accept': 'application/octet-stream',
      }),
    );
    return file;
  }
}

final updaterProvider = Provider<Updater>((ref) {
  final proxy = ref.watch(proxyConfigProvider);
  final dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(minutes: 5),
  ));
  if (proxy.isActive) {
    dio.httpClientAdapter = _buildUpdateProxyAdapter(proxy);
  }
  return Updater(dio, proxy);
});

/// 更新器专用代理适配器：只影响检查更新与下载更新包。
HttpClientAdapter _buildUpdateProxyAdapter(ProxyConfig proxy) {
  return IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient();
      if (proxy.kind == ProxyKind.http) {
        final host =
            proxy.host.contains(':') ? '[${proxy.host}]' : proxy.host;
        client.findProxy = (uri) => 'PROXY $host:${proxy.port}';
      } else {
        // SOCKS5 通过 connectionFactory 自行完成握手后再交给 HttpClient，
        // 因此关闭 findProxy 的 HTTP 代理逻辑。
        client.findProxy = (uri) => 'DIRECT';
        client.connectionFactory = (uri, _, _) async {
          final future = _connectViaSocks5(proxy, uri);
          return ConnectionTask.fromSocket(
            future,
            () => _closeQuietly(future),
          );
        };
      }
      return client;
    },
  );
}

Future<Socket> _connectViaSocks5(ProxyConfig proxy, Uri uri) async {
  final hosts = await InternetAddress.lookup(proxy.host.trim());
  if (hosts.isEmpty) {
    throw SocketException('无法解析代理服务器地址：${proxy.host}');
  }
  final targetPort =
      uri.port == 0 ? (uri.scheme == 'https' ? 443 : 80) : uri.port;
  final socks = await SocksTCPClient.connect(
    [ProxySettings(hosts.first, proxy.port)],
    InternetAddress(uri.host, type: InternetAddressType.unix),
    targetPort,
  );
  if (uri.scheme == 'https') {
    return socks.secure(uri.host);
  }
  return socks;
}

void _closeQuietly(Future<Socket> socket) {
  socket.then((s) => s.destroy(), onError: (_) {}).ignore();
}

final currentVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version}+${info.buildNumber}';
});

const _autoCheckDelay = Duration(seconds: 3);
const _autoCheckInterval = Duration(hours: 6);
const _lastAutoCheckKey = 'aoss_update_last_auto_check_ms';
const _skippedBuildKey = 'aoss_update_skipped_build';

@immutable
class AutoUpdateState {
  const AutoUpdateState({this.info, this.showDialog = false});

  final UpdateInfo? info;
  final bool showDialog;
}

/// 启动后自动检查更新：6 小时内不重复请求，失败静默，用户仍可在「我的」手动检查。
final autoUpdateProvider =
    NotifierProvider<AutoUpdateNotifier, AutoUpdateState>(AutoUpdateNotifier.new);

class AutoUpdateNotifier extends Notifier<AutoUpdateState> {
  Timer? _scheduleTimer;

  @override
  AutoUpdateState build() => const AutoUpdateState();

  /// 延迟启动自动检查；ProviderScope 销毁时取消定时器。
  void schedule() {
    _scheduleTimer?.cancel();
    _scheduleTimer = Timer(_autoCheckDelay, () {
      _scheduleTimer = null;
      check();
    });
    ref.onDispose(() => _scheduleTimer?.cancel());
  }

  Future<void> check() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      final last = prefs.getInt(_lastAutoCheckKey) ?? 0;
      if (now - last < _autoCheckInterval.inMilliseconds) return;
      await prefs.setInt(_lastAutoCheckKey, now);

      // 代理模式开启但未配置完整时静默跳过，避免启动即弹配置错误。
      final proxy = ref.read(proxyConfigProvider);
      if (proxy.enabled && !proxy.isConfigured) return;

      final info = await ref.read(updaterProvider).check();
      final skipped = prefs.getInt(_skippedBuildKey) ?? 0;
      if (info.hasUpdate && info.latestBuild > skipped) {
        state = AutoUpdateState(info: info, showDialog: true);
      }
    } catch (_) {
      // 自动检查失败不打扰用户。
    }
  }

  Future<void> dismiss({bool skip = false}) async {
    if (skip && state.info != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(_skippedBuildKey, state.info!.latestBuild);
      } catch (_) {
        // 忽略本地存储失败。
      }
    }
    state = const AutoUpdateState();
  }
}
