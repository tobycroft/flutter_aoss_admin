import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dns_ai_tab.dart';
import 'dns_automation_tabs.dart';
import 'dns_backup_tab.dart';
import 'dns_common.dart';
import 'dns_migrate_tab.dart';
import 'dns_records_tabs.dart';

/// DNS 管理：对齐 Web 端「DNS 管理」分组，含账号、域名、解析记录、
/// 自动同步、Callback 与备份等子页；所有接口仅超管可用。
class DnsPage extends ConsumerStatefulWidget {
  const DnsPage({super.key});

  @override
  ConsumerState<DnsPage> createState() => _DnsPageState();
}

class _DnsPageState extends ConsumerState<DnsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  static const _tabs = <String>[
    'AI 管理',
    'DNS 账号',
    '域名管理',
    '子域名',
    '解析记录',
    '自动同步',
    '同步日志',
    'Callback',
    'Callback 日志',
    'DNS 备份',
    'DNS 迁移',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _openSubdomains(int domainId, String name) {
    ref.read(dnsSubdomainFilterProvider.notifier).state =
        DnsSubdomainFilter(domainId, name);
    _tabController.animateTo(3);
  }

  void _openSyncLogs(int syncId, String name) {
    ref.read(dnsSyncLogFilterProvider.notifier).state =
        DnsSyncLogFilter(syncId, name);
    _tabController.animateTo(6);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('DNS 管理'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: _tabs.map((label) => Tab(text: label)).toList(),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          const DnsAiTab(),
          const DnsAccountsTab(),
          DnsDomainsTab(onOpenSubdomains: _openSubdomains),
          const DnsSubdomainsTab(),
          const DnsRecordsTab(),
          DnsSyncTab(onOpenLogs: _openSyncLogs),
          const DnsSyncLogTab(),
          const DnsCallbackTab(),
          const DnsCallbackLogTab(),
          const DnsBackupTab(),
          const DnsMigrateTab(),
        ],
      ),
    );
  }
}
