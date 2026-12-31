import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

/// GitHub 仓库（与 remote 一致）。
const gitRepo = 'tobycroft/flutter_aoss_admin';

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

  /// 查询 GitHub latest release，返回是否有更新。
  Future<UpdateInfo> check() async {
    final current = await currentBuild();
    final resp = await _dio.get<dynamic>(
      'https://api.github.com/repos/$gitRepo/releases/latest',
      options: Options(headers: {'Accept': 'application/vnd.github+json'}),
    );
    final map = resp.data is String
        ? jsonDecode(resp.data as String) as Map<String, dynamic>
        : resp.data as Map<String, dynamic>;
    final tag = map['tag_name']?.toString() ?? '';
    // tag 形如 v1.0.1+2，取 + 后的 build number 作为比较依据。
    final build = int.tryParse(tag.split('+').last) ?? 0;
    String apkUrl = '';
    final assets = map['assets'];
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
      releaseNotes: map['body']?.toString() ?? '',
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
