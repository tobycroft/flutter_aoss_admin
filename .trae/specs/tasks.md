# AOSSSTGW Flutter 手机版控制台 - 实施计划

## Task 1: 后端双 token 会话拆分（AossTGW）
- **Status**: `pending`
- **Priority**: high
- **Depends On**: None
- **Description**:
  - `admin_user` 表增加 `mobile_token`、`mobile_login_ip`、`mobile_login_time` 三列（提供 SQL；确认项目有无 migration 机制）。
  - `POST /admin/login/index` 接受可选 `client_type`（`web`/`mobile`，默认 `web`）；`mobile` 分支写 `mobile_*` 字段，返回相同结构。
  - 认证中间件 `AdminUser`：当请求带 `client_type=mobile` 标识（或新增 `admin-client` 头）时，按 `mobile_token` 匹配；否则保持原 `token` 逻辑。
  - `Logout` 按当前会话类型清理对应字段。
  - 保持向后兼容：旧 Web token 行为不变，升级后已登录 Web 会话不失效。
- **Acceptance Criteria Addressed**: AC-1
- **Test Requirements**:
  - `rule` TR-1.1: 同一账号 Web 登录后 Flutter 再登录，Web token 调 `/admin/login/info` 仍 200（curl 验证）
  - `rule` TR-1.2: 两台手机先后登录，第一台 token 再请求返回 `code=-1`
  - `rule` TR-1.3: `go build ./...` 与现有后端测试通过

## Task 2: Flutter 项目脚手架与依赖
- **Status**: `pending`
- **Priority**: high
- **Depends On**: None
- **Description**:
  - 在空目录执行 `flutter create --org cc.tuuz --project-name aoss_admin .`（启用 android+ios）。
  - 引入依赖：`flutter_riverpod`、`go_router`、`dio`、`flutter_secure_storage`、`shared_preferences`。
  - 基础结构：`lib/main.dart`、`lib/router.dart`、`lib/api/`、`lib/state/`、`lib/pages/`、`lib/widgets/`。
- **Acceptance Criteria Addressed**: AC-3
- **Test Requirements**:
  - `rule` TR-2.1: `flutter analyze` 无 error
  - `rule` TR-2.2: `flutter build apk --debug` 成功

## Task 3: API Client 与会话状态（Flutter）
- **Status**: `pending`
- **Priority**: high
- **Depends On**: Task 2
- **Description**:
  - 基于 dio 封装：baseUrl 可配置（默认 `https://upload.tuuz.cc:433`），POST 序列化为 `x-www-form-urlencoded`，请求头自动携带 `admin-token` 与 `admin-client: mobile`。
  - 统一响应解包 `{code,data,echo}`；`code!=0` 抛 `ApiException`；`code==-1`/401 触发登出。
  - Riverpod `AuthNotifier`：token/user 持久化到 secure_storage；启动时恢复会话。
  - go_router 路由守卫：未登录跳 `/login`。
- **Acceptance Criteria Addressed**: AC-2, AC-3
- **Test Requirements**:
  - `rule` TR-3.1: 401/失效场景自动跳登录页并清空本地 token
  - `rule` TR-3.2: 冷启动后已登录态直接进首页

## Task 4: 登录页（含 GIF 验证码）
- **Status**: `pending`
- **Priority**: high
- **Depends On**: Task 3
- **Description**:
  - 用户名/密码输入框 + 验证码图片（`GET /admin/captcha/gif`，dio bytes 解码为 Image）+ 刷新按钮。
  - 登录按钮调用 `/admin/login/index?client_type=mobile`（实际为表单字段）。
  - 错误信息用后端 `echo` 展示。
- **Acceptance Criteria Addressed**: AC-2
- **Test Requirements**:
  - `rule` TR-4.1: 错误密码展示 echo 错误；验证码可点击刷新
  - `rule` TR-4.2: 登录成功后 router 跳 `/home` 且 token 写入 secure storage

## Task 5: 主框架与底部导航
- **Status**: `pending`
- **Priority**: high
- **Depends On**: Task 3
- **Description**:
  - Scaffold + BottomNavigationBar（或 NavigationBar）：概览 / 存储 / 冷热 / 我的。
  - "我的"页展示当前用户昵称、username、is_super，退出登录按钮（调 `/admin/login/logout` 并清本地态）。
- **Acceptance Criteria Addressed**: AC-3
- **Test Requirements**:
  - `rubric` TR-5.1: 竖屏单列布局无溢出；scale 1-5；threshold >=4

## Task 6: 控制台概览页
- **Status**: `pending`
- **Priority**: medium
- **Depends On**: Task 5
- **Description**:
  - 调 `GET /admin/console`，KPI 卡片网格（2 列），字段对齐 Web 端 Dashboard.vue。
- **Acceptance Criteria Addressed**: AC-4
- **Test Requirements**:
  - `rule` TR-6.1: 真实数据渲染；加载失败有重试按钮

## Task 7: 存储管理（Bucket 列表）页
- **Status**: `pending`
- **Priority**: medium
- **Depends On**: Task 5
- **Description**:
  - 先读 vue_aoss_admin 存储管理页面组件，对齐接口路径与字段；手机端只读列表（名称/用量/状态）。
- **Acceptance Criteria Addressed**: AC-4
- **Test Requirements**:
  - `rule` TR-7.1: 列表下拉刷新；空列表有占位提示

## Task 8: 冷热存储任务页
- **Status**: `pending`
- **Priority**: medium
- **Depends On**: Task 5
- **Description**:
  - 对齐 Web 端冷热存储页面接口；任务列表 + 候选列表仅"上一页/下一页"（无总页数）。
- **Acceptance Criteria Addressed**: AC-4
- **Test Requirements**:
  - `rule` TR-8.1: 翻页按钮在首页/末页正确禁用

## Task 9: 登录日志与诊断页
- **Status**: `pending`
- **Priority**: medium
- **Depends On**: Task 5
- **Description**:
  - 登录日志 `GET /admin/login_log` 分页列表；诊断 `GET /admin/diagnose` 只读展示。
- **Acceptance Criteria Addressed**: AC-4
- **Test Requirements**:
  - `rule` TR-9.1: 日志分页加载；诊断 JSON 可滚动查看

## Task 10: 联调、构建与文档收尾
- **Status**: `pending`
- **Priority**: medium
- **Depends On**: Task 1, Task 4, Task 6-9
- **Description**:
  - 真机/模拟器跑通全流程；`flutter analyze` 清零；提交 git；后端改动按用户偏好自动 commit+push。
- **Acceptance Criteria Addressed**: AC-1..AC-4
- **Test Requirements**:
  - `rule` TR-10.1: 5 个 Tab 截图齐全；双端互不踢线 curl 证据留存
