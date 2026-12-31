import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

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

class Updater {
  Updater(this._dio);

  final Dio _dio;

  /// 读取当前安装的 build number。
  Future<int> currentBuild() async {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  /// 查询 GitHub release，返回是否有更新。
  /// 正式版只查 `/releases/latest`（GitHub 自动忽略预发布）；
  /// 测试版从 `/releases` 里取最新一条 prerelease。
  Future<UpdateInfo> check() async {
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
  final dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(minutes: 5),
  ));
  return Updater(dio);
});

final currentVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version}+${info.buildNumber}';
});
