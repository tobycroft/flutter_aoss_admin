import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _enabledKey = 'update_proxy_enabled';
const _kindKey = 'update_proxy_kind';
const _hostKey = 'update_proxy_host';
const _portKey = 'update_proxy_port';

/// 更新代理协议类型。
enum ProxyKind {
  http('HTTP', 'http'),
  socks5('SOCKS5', 'socks5');

  const ProxyKind(this.label, this.storageValue);

  final String label;
  final String storageValue;

  static ProxyKind fromStorage(String? value) =>
      value == socks5.storageValue ? socks5 : http;
}

/// Proxy 模式配置：仅作用于检查更新与下载更新包。
@immutable
class ProxyConfig {
  const ProxyConfig({
    this.enabled = false,
    this.kind = ProxyKind.http,
    this.host = '',
    this.port = 0,
  });

  final bool enabled;
  final ProxyKind kind;
  final String host;
  final int port;

  bool get isConfigured =>
      host.trim().isNotEmpty && port > 0 && port <= 65535;

  bool get isActive => enabled && isConfigured;

  String get address => '$host:$port';

  ProxyConfig copyWith({
    bool? enabled,
    ProxyKind? kind,
    String? host,
    int? port,
  }) {
    return ProxyConfig(
      enabled: enabled ?? this.enabled,
      kind: kind ?? this.kind,
      host: host ?? this.host,
      port: port ?? this.port,
    );
  }
}

class ProxyConfigNotifier extends StateNotifier<ProxyConfig> {
  ProxyConfigNotifier() : super(const ProxyConfig()) {
    _restore();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    state = ProxyConfig(
      enabled: prefs.getBool(_enabledKey) ?? false,
      kind: ProxyKind.fromStorage(prefs.getString(_kindKey)),
      host: prefs.getString(_hostKey) ?? '',
      port: prefs.getInt(_portKey) ?? 0,
    );
  }

  Future<void> setEnabled(bool enabled) async {
    state = state.copyWith(enabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, enabled);
  }

  Future<void> saveConfig({
    required ProxyKind kind,
    required String host,
    required int port,
  }) async {
    final trimmedHost = host.trim();
    state = state.copyWith(kind: kind, host: trimmedHost, port: port);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kindKey, kind.storageValue);
    await prefs.setString(_hostKey, trimmedHost);
    await prefs.setInt(_portKey, port);
  }
}

final proxyConfigProvider =
    StateNotifierProvider<ProxyConfigNotifier, ProxyConfig>((ref) {
  return ProxyConfigNotifier();
});
