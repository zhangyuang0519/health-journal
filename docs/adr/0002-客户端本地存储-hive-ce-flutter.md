# ADR-0002:客户端本地存储使用 hive_ce_flutter

- 状态:已接受
- 决策日期:2026-12-31（步骤 8 客户端骨架采用；本记录整理于 2026-12-31）
- 关联:`docs/design.md` 4.2 技术选型与 4.6 客户端架构（本地存储 Isar 或 Hive）、`AGENTS.md` §2 / §4、`app/pubspec.yaml`

## 背景

设计文档给出的客户端本地存储候选是 **Isar 或 Hive**;`AGENTS.md` 锁定 Flutter 3.x + Dart,当前工程为 Flutter 3.50 / Dart 3.14。步骤 8 需要为非敏感数据（设置、两层同意缓存、当前成员缓存等）提供本地 KV 存储,同时令牌必须存入系统安全存储。

原版 Hive（`hive` 2.2.3）的 pubspec 约束为 `sdk: <3.0.0`,无法在当前 Dart 3.14 工程中安装;需要在保持 Hive 使用方式的前提下选择一个兼容 Dart 3 的维护版本。

## 决策

客户端非敏感本地 KV 存储使用社区维护的 **`hive_ce_flutter` ^2.8.0**,由 `core/storage/local_store.dart` 的 `LocalStore` / `HiveLocalStore` 封装;令牌等敏感信息只使用 `flutter_secure_storage`（Android Keystore / iOS Keychain）,不进入 `LocalStore`。

## 理由

- 原版 `hive` 2.2.3 不支持 Dart 3,无法安装;`hive_ce_flutter` 2.8.0 在 pub.dev 存在且兼容当前 Flutter 3.50 / Dart 3.14,已通过 `flutter pub get`、`flutter analyze`、`flutter test` 与步骤 8 真机验收。
- 与设计文档和 `AGENTS.md` 的既定技术栈一致（Hive 系）,API 与原版 Hive 基本兼容,后续若更换存储方案迁移成本低。
- 当前本地数据只有设置、同意缓存、当前成员缓存等少量非敏感 KV,不需要 Isar 的关系查询、全文索引能力,少引入一个较重的依赖。
- 令牌、手机号、健康数据不写入 Hive;敏感数据走安全存储或只存服务端（`AGENTS.md` §4 / §5）。

## 曾考虑的替代方案

- **原版 Hive 2.2.3**:不支持 Dart 3,排除。
- **Isar**:能力更强,但当前只需 KV 缓存;记录模块若后续需要离线复杂查询/全文检索,再单独评估并写 ADR。
- **shared_preferences**:只适合少量标量配置,不适合结构化 JSON 缓存,也不能用于令牌;未采用。
- **sqflite**:需要自行建表写 SQL,当前需求过重;未采用。

## 后果

- 依赖社区 fork 的维护与安全更新;版本锁定为 `^2.8.0`,升级前需确认 pub.dev 上的 Dart/Flutter 兼容性并跑 `flutter analyze && flutter test`。
- `LocalStore` 只允许存放非敏感数据;令牌继续只走 `TokenStorage`（`flutter_secure_storage`）;新增缓存前需按 `AGENTS.md` 确认不含手机号、健康数据。
- 若未来替换为 Isar 或其他存储,需新增 ADR,并保留本地数据迁移或清理策略。
