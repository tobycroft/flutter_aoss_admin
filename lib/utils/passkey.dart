import 'package:flutter/foundation.dart';
import 'package:passkeys/exceptions.dart';

import '../api/api_exception.dart';

/// Web 管理端与 Android 端实际可访问的前端 Origin（433 端口）。
/// 与 Web 管理端保持同一 RPID aoss.tuuz.cc，创建出的密钥可跨端通用。
const passkeyFrontendOrigin = 'https://aoss.tuuz.cc:433';

/// iOS 原生 ASAuthorization 生成 clientDataJSON 时使用标准无端口 Origin，
/// 因此非 Android 平台仍使用不带端口的地址。
const passkeyNativeOrigin = 'https://aoss.tuuz.cc';

/// 原生 App 请求没有浏览器 Origin，显式带上与原生通行密钥客户端一致的
/// Origin，让服务端解析出统一的 RPID 并校验来源白名单。
/// Android 定制插件 setOrigin 使用 passkeyFrontendOrigin，其他平台使用
/// passkeyNativeOrigin，两边必须保持一致才能通过服务端校验。
Map<String, String> get passkeyOriginHeaders => {
  'Origin': !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? passkeyFrontendOrigin
      : passkeyNativeOrigin,
};

/// 把通行密钥相关异常转换为面向用户的中文提示。
String friendlyPasskeyError(Object error) {
  if (error is ApiException) return error.message;
  if (error is PasskeyAuthCancelledException) {
    return '已取消通行密钥验证';
  }
  if (error is NoCredentialsAvailableException) {
    return '未找到可用的通行密钥，请先登录后在「我的 - 密钥配置」中添加';
  }
  if (error is MissingGoogleSignInException) {
    return '请先在设备上登录 Google 账号后再使用通行密钥';
  }
  if (error is SyncAccountNotAvailableException) {
    return '通行密钥同步账号不可用，请检查 Google 账号或重启设备后重试';
  }
  if (error is DomainNotAssociatedException) {
    return '应用与域名尚未完成通行密钥关联，请检查 assetlinks / AASA 配置';
  }
  if (error is DeviceNotSupportedException ||
      error is PasskeyUnsupportedException) {
    return '当前设备不支持通行密钥';
  }
  if (error is NoCreateOptionException) {
    return '当前设备没有可用的通行密钥提供程序，请先在系统设置中启用';
  }
  if (error is ExcludeCredentialsCanNotBeRegisteredException) {
    return '该设备已注册过此账号的通行密钥';
  }
  if (error is TimeoutException) {
    return '通行密钥验证超时，请重试';
  }
  if (error is UnhandledAuthenticatorException) {
    return '通行密钥操作失败，请重试';
  }
  return '通行密钥操作失败，请重试';
}
