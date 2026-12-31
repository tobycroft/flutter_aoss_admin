/// 业务层异常：后端返回 `code != 0` 或网络层失败时抛出。
class ApiException implements Exception {
  final String message;
  final int code;
  final int status;

  ApiException(this.message, {this.code = 0, this.status = 0});

  bool get isAuthExpired => code == -1 || code == 401 || status == 401;

  @override
  String toString() => message;
}
