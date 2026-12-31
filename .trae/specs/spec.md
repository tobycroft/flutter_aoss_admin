# AOSSSTGW Flutter 手机版控制台 - 需求文档

## Overview
- **Summary**: 在 `/Users/tobycroft/Github/flutter_aoss_admin`（当前为空目录，需 `flutter create` 初始化）开发 AossTGW 对象存储网关的手机版管理控制台，含后端会话模型拆分改造（PC/Web 与移动端双 token 互不干扰）。
- **Purpose**: 让管理员在手机上随时查看网关运行状态、Bucket 概况、冷热存储任务与登录日志，而不影响 PC 端已登录会话。
- **Target Users**: AossTGW 超级管理员（与 PC 端 vue_aoss_admin 同一批人）。

## Goals
- Flutter App 通过 `admin-token` 请求头调用现有 AossTGW REST API，登录后本地持久化会话。
- 手机端与 PC 端各自独立单点互斥：手机端新登录只顶掉手机端旧会话，PC 端会话不受影响，反之亦然。
- 第一版包含：登录页（含 GIF 图形验证码）、控制台概览（KPI 卡片）、Bucket/存储管理列表、冷热存储任务列表、登录日志列表、控制台诊断。
- UI 采用当前主流 Flutter 方案（Riverpod + go_router + dio），移动端优先展示（竖屏单列、底部导航）。

## Non-Goals
- 不做 PC 端已有的全部模块（AI 对话、DNS、证书、门户用户、短信、邮件、系统设置、管理员管理等）。
- 不做 App Store 发布、签名上架；调试包可安装即可。
- 不改动 PC 端 vue_aoss_admin 前端代码与行为。

## Background & Context
- 后端现状：`admin_user` 表只有单个 `token` 字段（[login.go](file:///Users/tobycroft/Github/AossTGW/app/admin/core/login.go#L122-L131) 登录时覆盖写），认证中间件 [admin_auth.go](file:///Users/tobycroft/Github/AossTGW/common/aoss/admin_auth.go#L74-L100) 按 `token` 查表 + 24h TTL。
- 已确认支持：token 可通过 `admin-token` 请求头携带（[AdminToken](file:///Users/tobycroft/Github/AossTGW/common/aoss/admin_auth.go#L16-L30)），Flutter 不发 cookie，天然绕过 CSRF origin 校验。
- Web 前端约定：响应统一为 `{code, data, echo}`；`code === 0` 为成功；`code === -1` 或 `401` 表示登录失效；POST 为 `application/x-www-form-urlencoded`。
- 生产后端地址默认 `https://upload.tuuz.cc:433`。
- 本机 Flutter 3.47.2 stable（Dart 3.13.2）。

## Functional Requirements
- **FR-1 项目初始化**：在空目录 `flutter_aoss_admin` 执行 `flutter create`，启用 android/ios 平台，包名 `cc.tuuz.aossadmin` 或类似。
- **FR-2 后端会话拆分**：`admin_user` 增加 `mobile_token`、`mobile_login_ip`、`mobile_login_time` 三列；登录接口接受可选 `client_type=mobile` 参数，移动端登录写 `mobile_*` 字段；认证中间件优先按 `mobile_token` 匹配（当请求来自移动端标识），PC/Web 行为完全不变；登出同理按端清理。
- **FR-3 移动端登录**：用户名 + 密码 + GIF 验证码（图片从 `/admin/captcha/gif` 拉取），调用 `POST /admin/login/index`（带 `client_type=mobile`），成功后本地安全存储 token。
- **FR-4 会话持久化**：token 与用户信息用 `flutter_secure_storage` / `shared_preferences` 持久化；App 重启后自动进入已登录态；任意接口返回 `code=-1`/401 时自动清理会话并跳登录页。
- **FR-5 控制台概览**：调用 `GET /admin/console`，竖屏 KPI 卡片网格展示核心指标。
- **FR-6 Bucket/存储管理**：复用 Web 端存储管理列表接口，手机端列表展示（名称、用量、状态），只读为主。
- **FR-7 冷热存储任务**：复用冷热存储任务列表接口，手机端展示任务列表与候选翻页（仅上一页/下一页）。
- **FR-8 登录日志**：`GET /admin/login_log`，分页列表展示。
- **FR-9 控制台诊断**：`GET /admin/diagnose`，只读展示。
- **FR-10 底部导航**：概览 / 存储 / 冷热 / 日志（含"我的"页展示当前登录用户与退出登录按钮）。

## Non-Functional Requirements
- **NFR-1**：依赖方案为 Riverpod（状态）+ go_router（路由）+ dio（HTTP）+ flutter_secure_storage（持久化）——当前 Flutter 生态主流组合。
- **NFR-2**：API base URL 可在 App 设置页/启动参数配置，默认 `https://upload.tuuz.cc:433`。
- **NFR-3**：冷启动到首页展示 ≤ 2s（中端 Android 机）。

## Constraints
- **Technical**：后端 ORM 为 gorose-pro；不引入新的后端框架；不改动 PC 端 Web 前端。
- **Business**：后端改动必须向后兼容——已登录的 Web 会话在升级后不被强制踢下线（新列可为 NULL/空）。
- **Dependencies**：AossTGW 后端需先发布带双 token 支持的版本，移动端才能联调；否则移动端只能先用临时补丁/直接用单 token 模式开发 UI。

## Assumptions
- 管理员账号 `admin_user` 表结构变更通过手工 SQL 或项目现有迁移机制执行（实现时确认 AossTGW 是否有 migration 目录；若无则提供 SQL 脚本并手动执行）。
- Bucket/冷热/日志接口的具体响应字段在实现时通过阅读 Web 端对应页面组件对齐，本 spec 不逐字段定义。
- iOS 仅保证编译通过，不做真机调试优先；优先 Android 真机。

## Acceptance Criteria

### AC-1: 后端双 token 会话隔离
- **Type**: `rule`
- **Given**: 管理员 A 已在 PC Web 端登录（`admin_user.token` 有值）
- **When**: 该管理员在 Flutter 端用 `client_type=mobile` 登录成功
- **Then**: `mobile_token` 字段写入新 token，原 `token` 字段值与 `login_time` 不变；随后用旧 Web token 调 `GET /admin/login/info` 仍返回 200
- **Pass Condition**: Web 会话不被踢；同一管理员在第二台手机登录后，第一台手机 token 立即失效（`mobile_token` 被覆盖）
- **Evidence**: curl 双端分别调用 + 数据库字段快照对比

### AC-2: 移动端登录页可用
- **Type**: `rule`
- **Given**: App 冷启动且本地无 token
- **When**: 进入登录页，输入正确用户名密码与验证码
- **Then**: 登录成功跳转概览页；token 持久化；杀进程重启后直接进入概览页
- **Pass Condition**: `flutter run` 真机/模拟器通过；错误密码时展示后端返回的 echo 错误信息
- **Evidence**: 截图 + 操作录屏/日志

### AC-3: 移动端 UI 流行度与适配
- **Type**: `rubric`
- **Dimension**: Flutter 架构与移动端适配质量
- **Scale**: 1-5
- **Anchors**: 1 = 所有逻辑塞在 main.dart 单文件、无状态管理、无路由；3 = 有状态管理和路由但 UI 是 PC 表格硬搬、小屏溢出；5 = Riverpod + go_router + dio 分层清晰，列表/卡片为竖屏单列移动端原生体验
- **Pass Threshold**: >= 4
- **Evidence**: 目录结构审查 + 关键页面截图

### AC-4: 概览/存储/冷热/日志/诊断 5 个模块跑通
- **Type**: `rule`
- **Given**: 已登录态
- **When**: 依次打开底部导航 5 个 Tab
- **Then**: 每个 Tab 都能从后端拉到真实数据并渲染；空列表与加载失败有友好提示；日志/候选列表支持上一页/下一页
- **Pass Condition**: 无未捕获异常；`flutter analyze` 无 error
- **Evidence**: 每 Tab 截图 + analyze 输出

## Open Questions
- [ ] Bucket 列表与冷热任务接口在 Web 端具体路径与字段（实现时从 vue_aoss_admin 页面组件读取）
- [ ] AossTGW 是否有数据库迁移机制，还是手工执行 ALTER TABLE（实现时确认）
