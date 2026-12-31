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
final baseUrlProvider =
    StateNotifierProvider<BaseUrlNotifier, String>((ref) => BaseUrlNotifier());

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
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) async {
        final storage = ref.read(storageProvider);
        final token = await storage.read(key: _storageTokenKey);
        if (token != null && token.isNotEmpty) {
          options.headers['admin-token'] = token;
        }
        // 移动端标识：后端按此走 mobile_token 会话。
        options.headers['admin-client'] = 'mobile';
        handler.next(options);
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
          throw ApiException(raw['echo']?.toString() ?? '登录已失效',
              code: code, status: resp.statusCode ?? 0);
        }
        if (code != 0) {
          throw ApiException(raw['echo']?.toString() ?? '请求失败（$code）',
              code: code, status: resp.statusCode ?? 0);
        }
        return raw['data'] as T;
      }
      throw ApiException('服务端返回了无法识别的数据', status: resp.statusCode ?? 0);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        throw ApiException('请求超时，请稍后重试');
      }
      throw ApiException(e.message ?? '网络请求失败');
    }
  }
}

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    ref.watch(dioProvider),
    ref.watch(storageProvider),
    ref,
  );
});
