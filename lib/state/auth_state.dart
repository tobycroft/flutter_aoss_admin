import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';

@immutable
class AdminUser {
  final int? id;
  final String username;
  final String nickname;
  final String? avatar;
  final bool isSuper;

  const AdminUser({
    this.id,
    required this.username,
    required this.nickname,
    this.avatar,
    this.isSuper = false,
  });

  factory AdminUser.fromMap(Map<String, dynamic> map) {
    return AdminUser(
      id: map['id'] is int ? map['id'] as int : int.tryParse('${map['id']}'),
      username: map['username']?.toString() ?? '',
      nickname: map['nickname']?.toString() ?? '',
      avatar: map['avatar']?.toString(),
      isSuper: map['is_super'] == 1 || map['is_super']?.toString() == '1',
    );
  }
}

@immutable
class AuthState {
  final bool booting;
  final bool loggedIn;
  final AdminUser? user;

  const AuthState({
    this.booting = true,
    this.loggedIn = false,
    this.user,
  });

  AuthState copyWith({
    bool? booting,
    bool? loggedIn,
    AdminUser? user,
  }) {
    return AuthState(
      booting: booting ?? this.booting,
      loggedIn: loggedIn ?? this.loggedIn,
      user: user ?? this.user,
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier(this._api) : super(const AuthState()) {
    _restore();
  }

  final ApiClient _api;

  Future<void> _restore() async {
    final token = await _api.readToken();
    if (token == null || token.isEmpty) {
      state = const AuthState(booting: false, loggedIn: false);
      return;
    }
    try {
      final data = await _api.get<Map<String, dynamic>>('/admin/login/info');
      state = AuthState(
        booting: false,
        loggedIn: true,
        user: AdminUser.fromMap(data),
      );
    } catch (_) {
      await _api.clearToken();
      state = const AuthState(booting: false, loggedIn: false);
    }
  }

  Future<void> login(
    String username,
    String password, {
    String? captchaCode,
    String? turnstileToken,
  }) async {
    final data = await _api.post<Map<String, dynamic>>('/admin/login/index', {
      'username': username,
      'password': password,
      if (captchaCode != null && captchaCode.isNotEmpty) 'code': captchaCode,
      if (turnstileToken != null && turnstileToken.isNotEmpty)
        'turnstile_token': turnstileToken,
    });
    final token = data['token']?.toString() ?? '';
    if (token.isEmpty) {
      throw ApiException('登录响应缺少 token');
    }
    await _api.saveToken(token);
    final userMap = data['user'];
    state = state.copyWith(
      loggedIn: true,
      user: userMap is Map<String, dynamic>
          ? AdminUser.fromMap(userMap)
          : null,
    );
  }

  Future<void> logout() async {
    try {
      await _api.post<dynamic>('/admin/login/logout');
    } catch (_) {}
    await _api.clearToken();
    state = const AuthState(booting: false, loggedIn: false);
  }

  /// 被 dio 拦截器在 401 时调用。
  void forceLogout() {
    state = const AuthState(booting: false, loggedIn: false);
  }
}

final authStateProvider = StateNotifierProvider<AuthNotifier, AuthState>(
  (ref) => AuthNotifier(ref.watch(apiClientProvider)),
);
