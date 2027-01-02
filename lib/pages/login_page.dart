import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../state/auth_state.dart';
import '../utils/passkey.dart';

enum _LoginMode { password, passkey }

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _captcha = TextEditingController();
  _LoginMode _mode = _LoginMode.password;
  bool _submitting = false;
  bool _obscure = true;
  String? _error;

  // 服务端决定验证码类型：turnstile（生产默认）或 gif（未配置 Turnstile 时）。
  // 验证码不再随页面初始化加载，只有点击“登录”后才按需加载并弹出。
  String? _captchaType;
  bool _needCaptcha = false;
  bool _captchaVisible = false;
  bool _pendingTurnstileAutoSubmit = false;
  List<int>? _captchaBytes;
  String _turnstileSiteKey = '';
  String? _turnstileToken;
  bool _turnstileLoading = true;
  bool _turnstileError = false;
  WebViewController? _turnstileController;
  int _turnstileRetries = 0;

  // 人机验证脚本（challenges.cloudflare.com）在部分网络下会偶发加载失败，
  // 自动重试几次，仍失败再提示用户手动点击重试。
  static const _maxTurnstileRetries = 2;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _captcha.dispose();
    super.dispose();
  }

  Future<bool> _loadCaptchaChallenge() async {
    try {
      final api = ref.read(apiClientProvider);
      final data = await api.get<Map<String, dynamic>>(
        '/admin/login/captcha_required',
      );
      if (!mounted) return false;
      final need = data['need_captcha'] == true;
      if (!need) {
        setState(() {
          _needCaptcha = false;
          _captchaType = 'none';
          _captchaVisible = false;
          _captchaBytes = null;
          _turnstileController = null;
          _error = null;
        });
        return true;
      }
      if (data['captcha_type']?.toString() == 'turnstile') {
        final siteKey = data['site_key']?.toString() ?? '';
        setState(() {
          _needCaptcha = true;
          _captchaType = 'turnstile';
          _turnstileSiteKey = siteKey;
          _turnstileToken = null;
          _turnstileLoading = true;
          _turnstileError = false;
          _captchaBytes = null;
          _error = null;
          _turnstileRetries = 0;
          _turnstileController = null;
        });
      } else {
        setState(() {
          _needCaptcha = true;
          _captchaType = 'gif';
          _turnstileToken = null;
          _turnstileController = null;
          _error = null;
        });
      }
      return true;
    } catch (_) {
      if (mounted) {
        setState(() {
          _captchaType = null;
          _error = '验证码配置加载失败，请检查手机网络后重试';
        });
      }
      return false;
    }
  }

  Future<void> _loadCaptcha() async {
    try {
      final api = ref.read(apiClientProvider);
      final bytes = await api.getRaw('/admin/captcha/gif');
      if (mounted) {
        setState(() {
          _captchaBytes = bytes;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = '验证码加载失败，请检查手机网络后点击图片重试');
      }
    }
  }

  void _initTurnstile() {
    if (_turnstileSiteKey.isEmpty) {
      setState(() {
        _turnstileLoading = false;
        _turnstileError = true;
        _pendingTurnstileAutoSubmit = false;
        _error = '人机验证配置缺失，请联系管理员';
      });
      return;
    }
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'TurnstileChannel',
        onMessageReceived: (message) {
          if (!mounted) return;
          final raw = message.message;
          if (raw == 'ready') {
            if (_turnstileToken == null) {
              setState(() => _turnstileLoading = false);
            }
            return;
          }
          if (raw == 'error' ||
              raw == 'expired' ||
              raw == 'script_error' ||
              raw == 'load_timeout') {
            final isLoadFailure =
                raw == 'script_error' || raw == 'load_timeout';
            if (isLoadFailure && _turnstileRetries < _maxTurnstileRetries) {
              _turnstileRetries++;
              setState(() {
                _turnstileToken = null;
                _turnstileLoading = true;
                _turnstileError = false;
                _turnstileController = null;
              });
              Future<void>.delayed(const Duration(milliseconds: 800), () {
                if (mounted && _captchaType == 'turnstile') _initTurnstile();
              });
              return;
            }
            setState(() {
              _turnstileToken = null;
              _turnstileError = raw == 'error' || isLoadFailure;
              _turnstileLoading = false;
              _pendingTurnstileAutoSubmit = false;
            });
            return;
          }
          setState(() {
            _turnstileToken = raw;
            _turnstileError = false;
            _turnstileLoading = false;
          });
          if (_pendingTurnstileAutoSubmit && raw.isNotEmpty) {
            _pendingTurnstileAutoSubmit = false;
            _submitPasswordLogin();
          }
        },
      )
      ..loadHtmlString(
        _turnstileHtml(_turnstileSiteKey),
        baseUrl: ref.read(baseUrlProvider),
      );
    setState(() => _turnstileController = controller);
  }

  String _turnstileHtml(String siteKey) {
    return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<style>
html, body { margin: 0; padding: 0; background: transparent; overflow: hidden; }
#turnstile-widget { display: flex; justify-content: center; min-height: 65px; }
</style>
</head>
<body>
<div id="turnstile-widget"></div>
<script>
(function () {
  var sitekey = ${jsonEncode(siteKey)};
  var attempts = 0;
  var failed = false;
  function send(msg) {
    if (window.TurnstileChannel && window.TurnstileChannel.postMessage) {
      window.TurnstileChannel.postMessage(msg);
    }
  }
  function fail(msg) {
    if (failed) return;
    failed = true;
    send(msg);
  }
  var script = document.createElement('script');
  script.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
  script.async = true;
  script.onerror = function () { fail('script_error'); };
  document.head.appendChild(script);
  function render() {
    if (failed) return;
    if (window.turnstile && typeof window.turnstile.render === 'function') {
      window.turnstile.render('#turnstile-widget', {
        sitekey: sitekey,
        callback: function (token) { send(token); },
        'error-callback': function () { fail('error'); },
        'expired-callback': function () { send('expired'); },
        'timeout-callback': function () { send('expired'); }
      });
      send('ready');
      return;
    }
    attempts++;
    if (attempts > 100) { fail('load_timeout'); return; }
    setTimeout(render, 150);
  }
  render();
})();
</script>
</body>
</html>
''';
  }

  Future<void> _refreshCaptcha({bool autoSubmit = false}) async {
    if (_captchaType == 'turnstile') {
      if (mounted) {
        setState(() {
          _turnstileToken = null;
          _turnstileLoading = true;
          _turnstileError = false;
          _turnstileRetries = 0;
          _turnstileController = null;
          _pendingTurnstileAutoSubmit = autoSubmit;
        });
      }
      _initTurnstile();
      return;
    }
    if (_captchaType == 'gif') {
      _captcha.clear();
      await _loadCaptcha();
    }
  }

  /// 点击“登录”后才加载验证码配置并弹出对应验证方式：
  /// Turnstile 完成后自动提交，GIF 验证码由用户填写后再次点击登录。
  Future<void> _onPasswordLoginPressed() async {
    if (_submitting) return;
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = '请输入用户名和密码');
      return;
    }

    if (_captchaType == null) {
      setState(() {
        _submitting = true;
        _error = null;
      });
      final loaded = await _loadCaptchaChallenge();
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _captchaVisible = loaded && _needCaptcha;
      });
      if (!loaded) return;
      if (_needCaptcha) {
        if (_captchaType == 'turnstile') {
          setState(() => _pendingTurnstileAutoSubmit = true);
          _initTurnstile();
        } else {
          await _loadCaptcha();
        }
        return;
      }
    }

    if (_needCaptcha && _captchaVisible && _captchaType == 'turnstile') {
      if (_turnstileToken == null || _turnstileToken!.isEmpty) {
        if (_turnstileError || _turnstileController == null) {
          setState(() {
            _turnstileToken = null;
            _turnstileLoading = true;
            _turnstileError = false;
            _turnstileRetries = 0;
            _turnstileController = null;
            _pendingTurnstileAutoSubmit = true;
          });
          _initTurnstile();
        } else {
          setState(() => _error = '请先完成人机验证');
        }
        return;
      }
    }

    await _submitPasswordLogin();
  }

  Future<void> _submitPasswordLogin() async {
    if (_submitting) return;
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = '请输入用户名和密码');
      return;
    }
    if (_needCaptcha &&
        _captchaVisible &&
        _captchaType == 'turnstile' &&
        (_turnstileToken == null || _turnstileToken!.isEmpty)) {
      setState(() => _error = '请先完成人机验证');
      return;
    }
    if (_needCaptcha &&
        _captchaVisible &&
        _captchaType == 'gif' &&
        _captcha.text.trim().isEmpty) {
      setState(() => _error = '请输入验证码');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref
          .read(authStateProvider.notifier)
          .login(
            username,
            password,
            captchaCode: _captchaType == 'gif' && _captchaVisible
                ? _captcha.text.trim()
                : null,
            turnstileToken: _captchaType == 'turnstile' && _captchaVisible
                ? _turnstileToken
                : null,
          );
      // 路由监听 loggedIn 自动跳转，这里无需手动 navigator。
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
      });
      await _refreshCaptcha();
    } catch (_) {
      setState(() => _error = '网络请求失败');
      await _refreshCaptcha();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 密钥登录直接调用系统通行密钥验证，不经过任何验证码流程。
  Future<void> _submitPasskeyLogin() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(authStateProvider.notifier).loginWithPasskey();
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyPasskeyError(e));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _buildCaptchaSection(BuildContext context) {
    if (!_captchaVisible || !_needCaptcha || _captchaType == null) {
      return const SizedBox.shrink();
    }
    if (_captchaType == 'turnstile') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          SizedBox(
            height: 70,
            child: _turnstileError
                ? Center(
                    child: TextButton(
                      onPressed: () => _refreshCaptcha(autoSubmit: true),
                      child: const Text('人机验证加载失败，点击重试'),
                    ),
                  )
                : _turnstileController == null
                ? const Center(child: Text('正在加载人机验证...'))
                : WebViewWidget(controller: _turnstileController!),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              _turnstileToken != null && _turnstileToken!.isNotEmpty
                  ? '人机验证已完成'
                  : (_turnstileLoading ? '正在加载人机验证...' : '请完成上方人机验证'),
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
        ],
      );
    }
    // GIF 验证码
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        TextField(
          controller: _captcha,
          decoration: const InputDecoration(
            labelText: '验证码',
            prefixIcon: Icon(Icons.shield_outlined),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        // 验证码图片独占一行，放大显示，点击刷新。
        Center(
          child: GestureDetector(
            onTap: _loadCaptcha,
            child: Container(
              height: 64,
              width: 220,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(8),
                color: Colors.grey[100],
              ),
              clipBehavior: Clip.antiAlias,
              child: _captchaBytes == null
                  ? const Center(child: Text('点击加载验证码'))
                  : Image.memory(
                      Uint8List.fromList(_captchaBytes!),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) =>
                          const Center(child: Text('加载失败，点击重试')),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        const Center(
          child: Text(
            '点击图片刷新验证码',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ),
      ],
    );
  }

  Widget _buildError() {
    if (_error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Text(_error!, style: TextStyle(color: Colors.red[700])),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('登录'),
        centerTitle: true,
        automaticallyImplyLeading: false,
        // 登录是根路由，没有上一级页面，返回键直接退出 App 回到桌面。
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: '返回',
          onPressed: () => SystemNavigator.pop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.asset(
                    'assets/branding/aoss_console_logo.png',
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'AOSS 控制台',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 28),
              SegmentedButton<_LoginMode>(
                segments: const [
                  ButtonSegment(
                    value: _LoginMode.password,
                    icon: Icon(Icons.password),
                    label: Text('密码登录'),
                  ),
                  ButtonSegment(
                    value: _LoginMode.passkey,
                    icon: Icon(Icons.fingerprint),
                    label: Text('密钥登录'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (selection) {
                  if (_submitting) return;
                  setState(() {
                    _mode = selection.first;
                    _error = null;
                    if (_mode == _LoginMode.passkey) {
                      _pendingTurnstileAutoSubmit = false;
                    }
                  });
                },
              ),
              const SizedBox(height: 24),
              Visibility(
                visible: _mode == _LoginMode.password,
                maintainState: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _username,
                      decoration: const InputDecoration(
                        labelText: '用户名',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _password,
                      obscureText: _obscure,
                      decoration: InputDecoration(
                        labelText: '密码',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure ? Icons.visibility_off : Icons.visibility,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                        border: const OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _onPasswordLoginPressed(),
                    ),
                    _buildCaptchaSection(context),
                    _buildError(),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _submitting ? null : _onPasswordLoginPressed,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: _submitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('登 录'),
                    ),
                  ],
                ),
              ),
              Visibility(
                visible: _mode == _LoginMode.passkey,
                maintainState: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    Icon(
                      Icons.fingerprint,
                      size: 64,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '使用通行密钥登录',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '点击下方按钮后，使用当前设备的指纹、面容或锁屏密码验证身份，无需输入用户名、密码，也无需人机验证。',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                    _buildError(),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: _submitting ? null : _submitPasskeyLogin,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: _submitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.key),
                      label: Text(_submitting ? '验证中…' : '使用密钥登录'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
