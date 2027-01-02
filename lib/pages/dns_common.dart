import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../api/api_client.dart';
import '../widgets/common.dart';

class DnsSubdomainFilter {
  const DnsSubdomainFilter(this.domainId, this.domainName);

  final int domainId;
  final String domainName;
}

final dnsSubdomainFilterProvider =
    StateProvider<DnsSubdomainFilter?>((ref) => null);

class DnsSyncLogFilter {
  const DnsSyncLogFilter(this.syncId, this.name);

  final int syncId;
  final String name;
}

final dnsSyncLogFilterProvider =
    StateProvider<DnsSyncLogFilter?>((ref) => null);

const dnsProviders = <MapEntry<String, String>>[
  MapEntry('dnspod', 'DNSPod'),
  MapEntry('aliyun', '阿里云 DNS'),
  MapEntry('cloudflare', 'Cloudflare'),
];

const dnsProviderMinTtl = <String, int>{
  'dnspod': 600,
  'aliyun': 60,
  'cloudflare': 0,
};

const dnsRecordTypes = <String>[
  'A', 'AAAA', 'CNAME', 'MX', 'TXT', 'NS', 'SRV', 'CAA', '显性URL', '隐性URL',
];

String dnsProviderLabel(String provider) {
  for (final entry in dnsProviders) {
    if (entry.key == provider) return entry.value;
  }
  return provider.isEmpty ? '—' : provider;
}

String dnsAccountAccessIdLabel(String provider) {
  if (provider == 'cloudflare') return 'Cloudflare Account ID';
  if (provider == 'aliyun') return 'AccessKey ID';
  return 'DNSPod API ID';
}

String dnsAccountSecretLabel(String provider) {
  if (provider == 'aliyun') return 'AccessKey Secret';
  return 'API Token';
}

String dnsStatusLabel(dynamic status) {
  final text = status?.toString().toLowerCase() ?? '';
  if (text == 'enable' || text == '1' || text == 'true') return '启用';
  if (text == 'disable' || text == '0' || text == 'false') return '停用';
  return text.isEmpty ? '—' : text;
}

bool dnsStatusOk(dynamic status) {
  final text = status?.toString().toLowerCase() ?? '';
  return text == 'enable' || text == '1' || text == 'true';
}

String callbackUrlFor(String token) {
  return '$defaultBaseUrl/callback/dns?token=$token&domain=#{domain}'
      '&ip=#{ip}&recordType=#{recordType}&ttl=#{ttl}';
}

String buildCallbackGuide(Map<String, dynamic>? row) {
  final token = row == null
      ? '<token>（在「Callback 设定」列表中复制对应设定的 token）'
      : (row['token']?.toString() ?? '');
  final domain =
      row == null ? '<主域名，如 example.com>' : (row['domain']?.toString() ?? '');
  final record =
      row == null ? '<主机记录，@ 根域名 / * 任意>' : (row['record']?.toString() ?? '');
  final accountName = row?['account_name']?.toString() ?? '';
  final account = accountName.isEmpty ? '' : '目标 DNS 账号：$accountName\n';
  return [
    '# ddns-go Callback 接入说明',
    '',
    '本服务提供 ddns-go 兼容的 DNS 回调接口。请在设备上安装/打开 ddns-go，按以下步骤配置：',
    '',
    '${account}1. ddns-go「DNS 服务商」选择 Callback。',
    '2. Callback URL 填写（一行，原样复制）：',
    callbackUrlFor(token),
    '3. RequestBody 留空（发起 GET 请求）。',
    '4. 域名一行填写完整域名（主机头.主域名），例如：${record == '@' ? domain : '$record.$domain'}；IPv4/IPv6 按需启用。',
    '5. 保存并运行，日志出现「Callback调用成功」即接入完成。',
    '',
    '## 本条设定信息',
    '- 允许的主域名：$domain',
    '- 允许的主记录：$record（@ 为根域名，* 表示该域名下任意主机头）',
    '- 回调写入时记录不存在会自动创建，无需预先在 DNS 服务商处建记录。',
    '- 记录类型支持 A（IPv4）/ AAAA（IPv6）；TTL 会被限制在 60-86400 秒（默认 600）。',
    '- 每次回调结果可在后台「DNS 管理 → Callback 日志」查看；token 泄露时可在后台重新生成，旧 token 立即失效。',
  ].join('\n');
}

Future<void> dnsCopyText(
  BuildContext context,
  String text, {
  String message = '已复制',
}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showSnack(context, message);
}

/// DNS 各子页统一使用的搜索框。
class DnsSearchBar extends StatelessWidget {
  const DnsSearchBar({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSubmit,
    this.loading = false,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final VoidCallback onSubmit;
  final bool loading;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              hintText: hint,
              prefixIcon: const Icon(Icons.search, size: 20),
              border: const OutlineInputBorder(),
            ),
            onChanged: onChanged,
            onSubmitted: (_) => onSubmit(),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: loading ? null : onSubmit,
          child: const Text('查询'),
        ),
      ],
    );
  }
}

/// DNS 子页统一的说明/错误容器。
class DnsNotice extends StatelessWidget {
  const DnsNotice(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final base = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: base.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(fontSize: 12, height: 1.45, color: base)),
    );
  }
}

/// DNS 表单统一输入框。
Widget dnsTextField({
  required String label,
  required TextEditingController controller,
  String? helper,
  TextInputType? keyboardType,
  int maxLines = 1,
  bool obscureText = false,
  Widget? suffixIcon,
  ValueChanged<String>? onChanged,
  ValueChanged<String>? onSubmitted,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      obscureText: obscureText,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 3,
        suffixIcon: suffixIcon,
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

/// 受控下拉框：value 不在候选中时显示 hint，避免 FormField 内部状态失效。
class DnsSelectField<T> extends StatelessWidget {
  const DnsSelectField({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.helper,
    this.hint,
  });

  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String? helper;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final hasValue = items.any((item) => item.value == value);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: hasValue ? value : null,
            isExpanded: true,
            isDense: true,
            hint: hint == null
                ? null
                : Text(hint!, overflow: TextOverflow.ellipsis),
            items: items,
            onChanged: onChanged,
          ),
        ),
      ),
    );
  }
}

/// DNS 列表页信息卡片容器。
class DnsCard extends StatelessWidget {
  const DnsCard({super.key, required this.child, this.margin});

  final Widget child;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: margin ?? const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: child,
      ),
    );
  }
}
