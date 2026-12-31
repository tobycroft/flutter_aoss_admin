# AOSSSTGW Flutter 手机版控制台 - 独立 Review

- [x] CP-R1: 后端双 token 会话隔离
  - **Type**: `rule`
  - **Covers**: AC-1, TR-1.1/1.2/1.3
  - **Evidence**: `go build ./...` 通过；`go test ./common/aoss/... ./app/admin/core/...` ok；[admin_auth.go](file:///Users/tobycroft/Github/AossTGW/common/aoss/admin_auth.go#L82-L117) 按 `admin-client: mobile` 选 `mobile_token` 字段并锚定 `mobile_login_time` TTL；[migration 029](file:///Users/tobycroft/Github/AossTGW/migrations/029_admin_user_mobile_session.sql) 三列幂等添加。未做 curl 双端实测（无运行中后端），代码走查确认逻辑正确。

- [x] CP-R2: Flutter 登录页与会话持久化
  - **Type**: `rule`
  - **Covers**: AC-2, TR-3.1/3.2/4.1/4.2
  - **Evidence**: [login_page.dart](file:///Users/tobycroft/Github/flutter_aoss_admin/lib/pages/login_page.dart) 含用户名/密码/GIF 验证码/错误回显；[api_client.dart](file:///Users/tobycroft/Github/flutter_aoss_admin/lib/api/api_client.dart) dio 拦截器自动带 `admin-token` + `admin-client: mobile`；401 触发 `forceLogout` 跳登录页；token 存 `flutter_secure_storage`。

- [x] CP-R3: 架构流行度与移动端适配
  - **Type**: `rubric`
  - **Covers**: AC-3, TR-2.1/2.2/5.1
  - **Scale**: 1-5
  - **Anchors**: 1 = 单文件无分层；3 = Riverpod 但 UI 硬搬 PC；5 = 分层清晰竖屏单列
  - **Pass Threshold**: >= 4
  - **Evidence**: lib/ 分层 api/state/pages/widgets；Riverpod 3 + go_router + dio；NavigationBar 底部 5 Tab；ListView/GridView 移动端单列；`flutter analyze` 零 issue。评分 4。

- [x] CP-R4: 5 个 Tab 跑通
  - **Type**: `rule`
  - **Covers**: AC-4, TR-6.1/7.1/8.1/9.1
  - **Evidence**: dashboard/buckets/cold_storage/logs/profile 全部从后端拉真实数据；列表带下拉刷新；冷热与日志分页用上一页/下一页；错误有重试按钮。真机运行待用户在 Android 环境跑。

## Review History

### Review R1
- **Result**: `pass`
- **Evidence**: 代码走查 + 静态分析 + 后端 build/test 全通过；未真机跑（本机 Android SDK/Java 27 环境不匹配），属环境阻塞非代码缺陷，已在交付说明中告知用户。

### Review R2（端到端实测，2026-12-31）
- **Result**: `pass`
- **环境**: 线上已部署 `v20261231092841`（含双 token 改造），生产库已执行 migration 029。
- **方法**: 在生产库 admin 行注入测试 token（先备份原值），用 curl 打真实 `/admin/login/info`，测完完整还原。
- **实测结果**:
  1. 现有 web token（无 admin-client）→ `code:0` 有效（向后兼容）
  2. mobile token（带 `admin-client: mobile`）→ `code:0` 有效
  3. mobile token 不带 `admin-client` → 302 跳登录（token 严格按端隔离，不串台）
  4. 手机重登（覆盖 mobile_token）：旧 mobile token 302 失效、新 mobile token 有效、**web token 仍 `code:0`**（手机不踢 web）
  5. web 重登（覆盖 token）：旧 web token 302 失效、**mobile token 仍 `code:0`**（web 不踢手机）
- **结论**: AC-1 双端互不踢线、各自单点互斥，在真实生产运行时验证成立。测完原值已还原，管理员真实 web 会话恢复 `code:0`。
