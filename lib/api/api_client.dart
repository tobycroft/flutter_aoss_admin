import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api_exception.dart';
import '../state/auth_state.dart';

/// 后端 base URL，默认指向生产反代。
const defaultBaseUrl = 'https://upload.tuuz.cc:433';

const _storageTokenKey = 'admin_token';

final storageProvider = Provider<FlutterSecureStorage>((ref) {
  return const FlutterSecureStorage();
});

/// 可被覆盖的 baseUrl（测试/切环境时用）。
final baseUrlProvider = StateNotifierProvider<BaseUrlNotifier, String>(
  (ref) => BaseUrlNotifier(),
);

class BaseUrlNotifier extends StateNotifier<String> {
  BaseUrlNotifier() : super(defaultBaseUrl);

  void set(String url) => state = url;
}

final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: ref.watch(baseUrlProvider),
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 45),
      contentType: Headers.formUrlEncodedContentType,
      headers: {'Accept': 'application/json'},
    ),
  );
  // 手动维护 Cookie：Dio 默认不保存响应的 Set-Cookie，而 GIF 验证码答案
  // 的哈希存放在 admin_captcha Cookie 中，登录时必须带回服务端。
  final cookies = <String, String>{};
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        final storage = ref.read(storageProvider);
        final token = await storage.read(key: _storageTokenKey);
        if (token != null && token.isNotEmpty) {
          options.headers['admin-token'] = token;
        }
        if (cookies.isNotEmpty) {
          options.headers['Cookie'] = cookies.entries
              .map((e) => '${e.key}=${e.value}')
              .join('; ');
        }
        handler.next(options);
      },
      onResponse: (response, handler) {
        final rawSetCookies =
            response.headers['set-cookie'] ??
            response.headers.map.entries
                .where((e) => e.key.toLowerCase() == 'set-cookie')
                .expand((e) => e.value);
        for (final raw in rawSetCookies) {
          final parts = raw.split(';');
          final nv = parts.first.trim();
          final idx = nv.indexOf('=');
          if (idx <= 0) continue;
          final name = nv.substring(0, idx).trim();
          final value = nv.substring(idx + 1).trim();
          final expired = parts.any((p) {
            final lower = p.trim().toLowerCase();
            return lower == 'max-age=0' || lower.startsWith('max-age=-');
          });
          if (value.isEmpty || expired) {
            cookies.remove(name);
          } else {
            cookies[name] = value;
          }
        }
        handler.next(response);
      },
      onError: (e, handler) {
        handler.next(e);
      },
    ),
  );
  return dio;
});

/// 统一解包 `{code, data, echo}`。
class ApiClient {
  ApiClient(this._dio, this._storage, this._ref);

  final Dio _dio;
  final FlutterSecureStorage _storage;
  final Ref _ref;

  static const tokenKey = _storageTokenKey;

  Future<void> saveToken(String token) =>
      _storage.write(key: _storageTokenKey, value: token);

  Future<void> clearToken() => _storage.delete(key: _storageTokenKey);

  Future<String?> readToken() => _storage.read(key: _storageTokenKey);

  Future<T> get<T>(String path, {Map<String, dynamic>? params}) async {
    return _wrap<T>(() => _dio.get<dynamic>(path, queryParameters: params));
  }

  /// 返回原始 bytes（用于验证码 GIF 图片）。
  Future<Uint8List> getRaw(String path) async {
    final resp = await _dio.get<dynamic>(
      path,
      options: Options(responseType: ResponseType.bytes),
    );
    final data = resp.data;
    if (data is Uint8List) return data;
    if (data is List<int>) return Uint8List.fromList(data);
    throw ApiException('验证码返回类型异常');
  }

  Future<T> post<T>(String path, [Map<String, dynamic>? body]) async {
    return _wrap<T>(() => _dio.post<dynamic>(path, data: body ?? const {}));
  }

  /// 长耗时请求（DNS 同步 / AI 对话 / 备份恢复），单独放宽接收超时。
  Future<T> postSlow<T>(String path, [Map<String, dynamic>? body]) async {
    return _wrap<T>(
      () => _dio.post<dynamic>(
        path,
        data: body ?? const {},
        options: Options(
          receiveTimeout: const Duration(minutes: 10),
          sendTimeout: const Duration(minutes: 2),
        ),
      ),
    );
  }

  /// JSON 请求体：后端部分接口（如冷热丢失文件批量删除）要求 ShouldBindJSON。
  Future<T> postJson<T>(
    String path, [
    Map<String, dynamic>? body,
    Map<String, String>? headers,
  ]) async {
    return _wrap<T>(
      () => _dio.post<dynamic>(
        path,
        data: body ?? const {},
        options: Options(
          contentType: Headers.jsonContentType,
          headers: headers,
        ),
      ),
    );
  }

  Future<T> _wrap<T>(Future<Response<dynamic>> Function() send) async {
    try {
      final resp = await send();
      final raw = resp.data;
      if (raw is Map<String, dynamic>) {
        final code = raw['code'];
        if (code is! int) {
          throw ApiException('服务端返回了无法识别的数据', status: resp.statusCode ?? 0);
        }
        if (code == -1 || code == 401) {
          // 会话失效：清理并通知 auth state。
          await clearToken();
          _ref.read(authStateProvider.notifier).forceLogout();
          throw ApiException(
            raw['echo']?.toString() ?? '登录已失效',
            code: code,
            status: resp.statusCode ?? 0,
          );
        }
        if (code != 0) {
          throw ApiException(
            raw['echo']?.toString() ?? '请求失败（$code）',
            code: code,
            status: resp.statusCode ?? 0,
          );
        }
        final data = raw['data'];
        // 会话失效时服务端对 GET 请求会 302 到 /admin/login，Dio 跟随重定向后
        // 可能拿到登录入口 JSON（{login_api: ...}）且 code 为 0，需要单独识别。
        if (data is Map && data.containsKey('login_api')) {
          await clearToken();
          _ref.read(authStateProvider.notifier).forceLogout();
          throw ApiException('登录已失效，请重新登录', code: -1, status: 401);
        }
        return data as T;
      }
      // 未携带有效会话访问接口时服务端会 302 到登录页，Dio 跟随重定向后
      // 拿到的是 HTML 页面，这里同样按会话失效处理。
      final finalPath = resp.realUri.path;
      if (finalPath == '/admin/login' || finalPath == '/admin/login/') {
        await clearToken();
        _ref.read(authStateProvider.notifier).forceLogout();
        throw ApiException('登录已失效，请重新登录', code: -1, status: 401);
      }
      throw ApiException('服务端返回了无法识别的数据', status: resp.statusCode ?? 0);
    } on DioException catch (e) {
      // 后端错误以非 2xx 状态码返回时，Dio 会抛 DioException，但响应体里
      // 仍带有业务 JSON（{code, echo}），优先使用其中的提示信息。
      final resp = e.response;
      final raw = resp?.data;
      if (raw is Map) {
        final body = Map<String, dynamic>.from(raw);
        final rawCode = body['code'];
        final code = rawCode is int ? rawCode : int.tryParse('$rawCode');
        final message = body['echo']?.toString();
        final isLoginSubmit = e.requestOptions.path.endsWith(
          '/admin/login/index',
        );
        if ((code == -1 || code == 401) && !isLoginSubmit) {
          await clearToken();
          _ref.read(authStateProvider.notifier).forceLogout();
        }
        if (message != null && message.isNotEmpty) {
          throw ApiException(
            message,
            code: code ?? 0,
            status: resp?.statusCode ?? 0,
          );
        }
      }
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        throw ApiException('请求超时，请稍后重试');
      }
      throw ApiException(e.message ?? '网络请求失败');
    }
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(ref.watch(dioProvider), ref.watch(storageProvider), ref);
});
