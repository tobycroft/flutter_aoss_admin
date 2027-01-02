import 'package:passkeys/exceptions.dart';

import '../api/api_exception.dart';

/// 通行密钥（Passkey）使用的依赖方域名：与 Web 管理端保持同一 RPID，
/// 这样浏览器与 App 创建的密钥都属于 aoss.tuuz.cc，可跨端通用。
const passkeyOrigin = 'https://aoss.tuuz.cc';

/// 原生 App 请求没有浏览器 Origin，显式带上管理端站点 Origin，
/// 让服务端解析出统一的 RPID 并校验来源白名单。
const passkeyOriginHeaders = <String, String>{'Origin': passkeyOrigin};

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
