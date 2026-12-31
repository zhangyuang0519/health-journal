# 健康纪 · Flutter 客户端（app/）

步骤 8-10：客户端骨架与成员模块 —— 登录/注册、首次两层同意、安全令牌存储、Dio 自动刷新令牌、路由与主题（含老人模式字号 ×1.4）、成员完整档案表单（儿童监护人确认弹窗、紧急联系人、草稿自动保存）、顶部成员切换器、成员档案页与健康档案项（过敏/慢病/用药/手术/疫苗/家族史）增删改、`currentMemberProvider`（本地 + 服务端同步）。

## 环境

- Flutter 3.50.x / Dart 3.14.x（开发机 Windows）
- 后端：先按根目录 `AGENTS.md` 启动 `server/`（默认 `http://localhost:3000`）与本地 Docker 依赖

## 运行

```bash
cd app
flutter pub get

# Android 模拟器（默认 API_BASE_URL=http://10.0.2.2:3000 指向宿主机后端）
flutter run

# Android 真机（手机与电脑同一 Wi-Fi；把 <电脑局域网IP> 换成实际 IP）
flutter run --dart-define=API_BASE_URL=http://<电脑局域网IP>:3000
```

开发环境后端短信为 mock：点「获取验证码」后页面会显示开发环境验证码（固定 `SMS_DEV_CODE`，默认 `123456`）。

## 测试

```bash
flutter analyze
flutter test
```

## 目录结构

```
lib/
├── main.dart                 # 初始化 Hive 本地存储，启动 App
├── app/                      # app.dart（TextScaler 老人模式）、router.dart（go_router）、theme.dart
├── core/
│   ├── config/               # API_BASE_URL（--dart-define）
│   ├── network/              # ApiClient、AuthInterceptor（401 自动刷新重试）、TokenRefresher、异常映射
│   ├── storage/              # TokenStorage（flutter_secure_storage）与 LocalStore（Hive CE）
│   ├── settings/             # 老人模式（全局 TextScaler ×1.4）
│   └── current_member/       # currentMemberProvider（按账号隔离本地持久化）
└── features/
    ├── auth/                 # 登录页、两层同意页、AuthController、AuthRepository、模型
    ├── members/              # 成员完整档案与健康档案项：Repository/Controller、成员管理/编辑/档案页、健康档案项编辑页、顶部成员切换器
    └── home/                 # SplashPage、HomePage
```

## 关键设计说明

| 项 | 实现 |
|---|---|
| 令牌存储 | `flutter_secure_storage`（Android Keystore / iOS Keychain），不落普通本地存储 |
| 令牌刷新 | 业务请求 401 → 用 refreshToken 调 `/auth/refresh`（轮换，旧 refresh 作废）→ 保存新令牌并重试原请求一次；并发 401 合并为一次刷新；刷新失效触发会话过期回登录页 |
| 登录态恢复 | 启动时本地有令牌即视为登录（离线保持登录态），后台刷新 `/me`；令牌失效才退回登录页 |
| 两层同意 | 隐私政策同意 + 敏感健康信息单独同意（PIPL），均勾选才能继续 |
| 老人模式 | 通过 `MediaQuery` 的 `TextScaler.linear(1.4)` 全局缩放，页面不写死字号 |
| 当前成员 | `currentMemberProvider`（Riverpod 2.x），按 userId 隔离持久化到 Hive；切换时调用 `PUT /me/current-member` 同步服务端，登录后以服务端 `currentMemberId` 为准对账 |
| 依赖说明 | 按 AGENTS.md 使用 Riverpod 2.x（`^2.6.1`）；原版 Hive 2.x 不支持 Dart 3，改用其社区维护版 `hive_ce_flutter`；路由用 `go_router` |

## 待后续步骤接入（当前为本地实现/TODO）

- 两层同意目前只写入本地存储，待后端实现 `POST /me/consents` 后同步写入 `user_consents` 表。
- 首页为步骤 9 骨架，底部 3 Tab、AI 健康助手、健康记录在后续步骤实现。
- 健康档案项参与 AI 上下文构建在步骤 11 接入；成员档案与健康档案项已完成（步骤 10）。
