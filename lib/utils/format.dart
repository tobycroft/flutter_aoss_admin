// 通用格式化工具，对齐 Web 端 `utils/format.ts` 的展示口径。

Map<String, dynamic> asMap(dynamic value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

List<Map<String, dynamic>> asMapList(dynamic value) {
  if (value is List) {
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
  return <Map<String, dynamic>>[];
}

int? intOf(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is double) return value.isFinite ? value.toInt() : null;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString().trim());
}

double? doubleOf(dynamic value) {
  if (value == null) return null;
  if (value is double) return value.isFinite ? value : null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().trim());
}

bool flagOn(dynamic value) {
  if (value == true) return true;
  if (value == false || value == null) return false;
  if (value is num) return value != 0;
  final raw = value.toString().trim().toLowerCase();
  return raw == '1' || raw == 'true' || raw == 'yes';
}

String textOf(dynamic value, {String fallback = '—'}) {
  if (value == null) return fallback;
  if (value is double && value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  final text = value.toString();
  return text.isEmpty ? fallback : text;
}

String formatBytes(dynamic value) {
  final size = doubleOf(value);
  if (size == null || size <= 0) return '0 B';
  const mib = 1024 * 1024;
  const gib = 1024 * mib;
  if (size >= 1024 * gib) return '${(size / (1024 * gib)).toStringAsFixed(2)} TiB';
  if (size >= gib) return '${(size / gib).toStringAsFixed(1)} GiB';
  if (size >= mib) return '${(size / mib).toStringAsFixed(1)} MiB';
  if (size >= 1024) return '${(size / 1024).toStringAsFixed(1)} KiB';
  return '${size.round()} B';
}

final _rfc3339 = RegExp(
  r'^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})$',
  caseSensitive: false,
);
final _wallTime = RegExp(
  r'^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?)$',
);

/// 时间统一按 CST+8 本地时区展示，兼容后端 RFC3339 与数据库墙钟时间。
String formatDateTime(dynamic value) {
  if (value == null) return '—';
  final raw = value.toString().trim();
  if (raw.isEmpty) return '—';
  if (value is num) {
    if (value <= 0) return '—';
    final ms = value < 1e12 ? (value * 1000).round() : value.round();
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return _fmt(dt);
  }
  if (_rfc3339.hasMatch(raw)) {
    try {
      final normalized = raw
          .replaceFirst(' ', 'T')
          .replaceFirst(RegExp(r'([+-]\d{2})(\d{2})$'), r'$1:$2');
      final dt = DateTime.parse(normalized).toLocal();
      return _fmt(dt);
    } catch (_) {
      return raw;
    }
  }
  final wall = _wallTime.firstMatch(raw);
  if (wall != null) {
    final date = wall.group(1)!;
    final time = wall.group(2)!;
    return '$date ${time.length > 8 ? time.substring(0, 8) : time}';
  }
  return raw;
}

String _fmt(DateTime dt) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
      '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
}

/// 截断长文本用于列表摘要。
String truncateText(dynamic value, {int max = 80, String fallback = '—'}) {
  final raw = value?.toString().replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  if (raw.isEmpty) return fallback;
  return raw.length > max ? '${raw.substring(0, max)}…' : raw;
}
