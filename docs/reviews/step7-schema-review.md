# 步骤 7 · 数据库 Schema 逐表审阅记录

| 项 | 内容 |
|---|---|
| 审阅对象 | `server/prisma/schema.prisma`（15 张表）与 `server/prisma/migrations/`（2 个迁移） |
| 设计依据 | `docs/design.md` 4.7 数据模型、3.2 成员模块、5.2/5.3 安全与合规；`AGENTS.md` §4 编码约定 |
| 审阅日期 | 2026-12-31 |
| 审阅方式 | AI 逐表核对字段、类型、默认值、索引、UNIQUE 约束、外键与软删除；并核对本地 MySQL 实际索引/外键 |
| 审阅结论 | AI 复核完成：15 张表结构与设计一致，迁移已在本地库应用（metrics 173 条）。**数据库结构属人必须把关项（`docs/dev-workflow.md` §9），需用户对第 1 节判断项确认并签字后方视为最终审定** |

> 说明：步骤 7 的指标词典 30 条抽查另见 `server/prisma/seed/metrics/spot-check-30.md`，用户已于 2026-12-31 确认 30 条无误；本记录只负责数据库结构审阅。

---

## 1. 需要用户拍板的判断项（AI 建议，待签字确认）

| # | 判断项 | 当前实现 | AI 建议/说明 | 用户确认 |
|---:|---|---|---|---|
| 1 | 表数量 | 15 张表（认证 3 + 业务 12），按设计文档 4.7；`docs/dev-workflow.md` 步骤 7 写的“13 张表”是笔误 | 以设计文档 4.7 为准，保持 15 张 | ☐ |
| 2 | 字符集排序规则 | Prisma 迁移在本地生成 `utf8mb4_unicode_ci`；设计文档 4.7 写 `utf8mb4_0900_ai_ci` | 中文存储不受影响；如需严格对齐文档，后续可加迁移 `ALTER TABLE ... COLLATE utf8mb4_0900_ai_ci`（需重建索引）。MVP 可保留现状 | ☐ |
| 3 | `users.current_member_id` | 设计文档 4.7 未列该列；步骤 7 新增可空 `BIGINT UNSIGNED`，**不建外键**；由成员接口校验归属后写入；软删成员时清空指向该成员的值 | 当前成员属“账号偏好”，无外键便于成员软删/恢复与解耦；已由 `UsersService.setCurrentMember` 与 `FamilyAccessGuard` 校验家庭归属 | ☐ |
| 4 | 相对 4.7 新增/调整的字段 | `records.extra`（JSON，类型专属字段）、`ocr_tasks.record_type`、`ocr_tasks.updated_at`；`record_items` 用 `value_num` + `value_text` 并存、`confidence` DECIMAL(4,3)、`flag` TINYINT；`messages` 含 `latency_ms`、`red_flag_hit` 等 | 这些字段支撑复诊提醒/用药记录/识别任务与 AI 调用记录（AGENTS §6），建议保留 | ☐ |
| 5 | 软删除覆盖范围 | `users`、`families`、`members`、`member_health_items`、`records`、`conversations` 带 `deleted_at`；`user_identities`、`user_consents`、`family_users`、`record_items`、`metrics`、`files`、`ocr_tasks`、`messages`、`audit_logs` **不带** | 子表/追加型表不单独软删（随父表级联或本身是审计/预置数据）；`ocr_tasks`/`files` 是否需软删待记录模块（步骤 16）再确认 | ☐ |
| 6 | 枚举与业务上限的 DB 约束 | 所有枚举用 TINYINT，但**不建 CHECK 约束**；每家庭最多 8 位成员、每家庭最多 5 个账号由应用层校验 | 与 AGENTS“枚举 TINYINT + 代码常量”一致，新增取值不需改表；上限在 service 层校验，数据库不做 CHECK | ☐ |
| 7 | `family_users.UNIQUE(user_id)` | 保证 MVP“一人一家”；V2 多家庭需迁移放开 | 符合设计文档 3.2.1，保留 | ☐ |

## 2. 逐表审阅

约定：主键均为 `BIGINT UNSIGNED AUTO_INCREMENT`；MySQL 8.4 / InnoDB；时间列 `DATETIME(3)`；布尔列 `TINYINT(1)`；外键默认行为除注明外为 `RESTRICT`。索引一列以本地库 `information_schema.STATISTICS` 实测为准（MySQL 会为外键自动建索引，下文一并列出）。

### 2.1 认证三表（步骤 6 迁移 `20261230093124_init`）

| 表 | 字段与类型 | 索引 / 约束 | 审阅意见 |
|---|---|---|---|
| `users` | `id` PK；`phone_enc` TEXT NOT NULL（AES-256-GCM 密文）；`phone_hash` CHAR(64) NOT NULL；`nickname` VARCHAR(64) NULL；`avatar_url` VARCHAR(500) NULL；`status` TINYINT NOT NULL DEFAULT 1（1 正常/0 禁用）；`current_member_id` BIGINT UNSIGNED NULL；`created_at`/`updated_at`；`deleted_at` NULL | UNIQUE(`phone_hash`)；PK(`id`) | 手机号加密存储、`phone_hash` 唯一用于查找，符合 4.7/5.3；`current_member_id` 见第 1 节 #3；`status` 与 `deleted_at` 并存属正常（禁用与注销分离） |
| `user_identities` | `id` PK；`user_id`；`provider` TINYINT（1 手机/2 微信/3 Apple）；`provider_uid` VARCHAR(128)；`created_at` | FK `user_id`→`users.id`；UNIQUE(`provider`,`provider_uid`)；INDEX(`user_id`) | 唯一约束防同一第三方账号重复绑定；**当前手机验证码登录只写 `users.phone_hash`，未写 `user_identities` 行**（接入微信/Apple 登录时补齐并评估是否回填手机 identity） |
| `user_consents` | `id` PK；`user_id`；`consent_type` TINYINT（1 隐私政策/2 敏感健康信息/3 监护人确认）；`version` VARCHAR(32)；`consented_at` DEFAULT now；`ip` VARCHAR(64) NULL | FK `user_id`→`users.id`；INDEX(`user_id`) | 追加式记录，不设唯一约束以保留历史版本与重新同意记录，合理；**同意落库接口 `POST /me/consents` 尚未实现**（客户端目前只存本地），后续步骤补齐（不影响 schema） |

### 2.2 业务表（步骤 7 迁移 `20261230100933_step7_business_tables`）

| 表 | 字段与类型 | 索引 / 约束 | 审阅意见 |
|---|---|---|---|
| `families` | `id` PK；`name` VARCHAR(64)；`owner_user_id`；`invite_code` VARCHAR(16) NULL；`invite_code_expires_at` NULL；`created_at`/`updated_at`；`deleted_at` NULL | FK `owner_user_id`→`users.id`（自动索引 `families_owner_user_id_fkey`）；UNIQUE(`invite_code`)；PK(`id`) | 邀请码可空 + UNIQUE 允许多个空值；6 位/7 天有效/重置逻辑在应用层（步骤 20）；软删除符合设计 |
| `family_users` | `id` PK；`family_id`；`user_id`；`role` TINYINT DEFAULT 2（1 所有者/2 管理者）；`joined_at` | FK `family_id`→`families` ON DELETE CASCADE；FK `user_id`→`users`；UNIQUE(`family_id`,`user_id`)；UNIQUE(`user_id`)；INDEX(`family_id`) | `UNIQUE(user_id)` 在库级保证 MVP 一人一家（第 1 节 #5）；`role` 用代码常量；家庭被硬删时成员关系级联清理 |
| `members` | `id` PK；`family_id`；`name` VARCHAR(32)；`gender` TINYINT DEFAULT 0（0 未知/1 男/2 女）；`birth_date` DATE NULL；`height_cm` DECIMAL(5,1) NULL；`weight_kg` DECIMAL(5,1) NULL；`blood_type` TINYINT NULL（0 未知/1 A/2 B/3 AB/4 O/5 其他）；`relation` VARCHAR(16) NULL；`is_managed` TINYINT(1) DEFAULT false；`emergency_contact_enc` TEXT NULL（密文 JSON `{name, phone}`）；`extra` JSON NULL；`created_at`/`updated_at`；`deleted_at` NULL | FK `family_id`→`families` ON DELETE CASCADE；INDEX(`family_id`)；PK(`id`) | 核心表字段与 3.2/4.7 对齐；紧急联系人加密存储；不含 `family_id`+`deleted_at` 复合索引——单家庭 ≤ 8 位成员，现有索引足够，记录模块起量后再评估；成员上限在应用层校验（步骤 9 已实现） |
| `member_health_items` | `id` PK；`member_id`；`type` TINYINT（1 过敏史/2 慢性病/3 长期用药/4 手术史/5 疫苗/6 家族史）；`name` VARCHAR(128)；`detail` JSON NULL；`status` TINYINT DEFAULT 1（1 有效/0 已结束或停用）；`noted_at` DATE NULL；`created_at`/`updated_at`；`deleted_at` NULL | FK `member_id`→`members` ON DELETE CASCADE；INDEX(`member_id`)；INDEX(`member_id`,`type`)；PK(`id`) | 独立表而非 JSON 数组，便于按类型筛选与 AI 上下文构建（4.7）；复合索引覆盖按成员+类型查询，合理 |
| `records` | `id` PK；`member_id`；`type` TINYINT（1 体检报告/2 就诊记录/3 复诊提醒/4 日常测量/5 用药记录）；`title` VARCHAR(128) NULL；`occurred_at` DATETIME(3) NOT NULL（复诊提醒=应复查时间）；`facility` VARCHAR(128) NULL；`department` VARCHAR(64) NULL；`doctor` VARCHAR(64) NULL；`diagnosis` TEXT NULL（医生原文，字段名源自设计文档）；`notes` TEXT NULL；`source` TINYINT DEFAULT 2（1 拍照识别/2 手动）；`status` TINYINT DEFAULT 2（1 待确认/2 已确认）；`extra` JSON NULL（类型专属字段）；`created_by`；`created_at`/`updated_at`；`deleted_at` NULL | FK `member_id`→`members` ON DELETE CASCADE；FK `created_by`→`users`（自动索引 `records_created_by_fkey`）；INDEX(`member_id`,`occurred_at`)；PK(`id`) | 列表/趋势主查询按成员+时间，复合索引匹配；`extra` 承载复诊提醒/用药记录专属字段（第 1 节 #4）；`diagnosis` 为设计文档字段名，UI/提示词仍须遵守禁用词规范；`created_by` 对用户硬删为 RESTRICT，30 天硬删任务需规划（见第 3 节） |
| `record_items` | `id` PK；`record_id`；`metric_id` NULL；`raw_name` VARCHAR(128) NULL；`name` VARCHAR(128)；`category` VARCHAR(32) NULL；`value_num` DECIMAL(12,4) NULL；`value_text` VARCHAR(64) NULL；`unit` VARCHAR(32) NULL；`ref_min`/`ref_max` DECIMAL(12,4) NULL；`ref_text` VARCHAR(128) NULL；`flag` TINYINT NULL（0 正常/1 偏高/2 偏低/3 异常）；`confidence` DECIMAL(4,3) NULL；`created_at`/`updated_at` | FK `record_id`→`records` ON DELETE CASCADE；FK `metric_id`→`metrics` ON DELETE SET NULL；INDEX(`record_id`)；INDEX(`metric_id`)；PK(`id`) | 指标值 DECIMAL(12,4) 避免浮点误差；数值型/定性值并存符合 4.7；`metric_id` 置空保留原文，词典调整不影响历史记录；无 `deleted_at`（子表随记录软删可见性控制，第 1 节 #5） |
| `metrics` | `id` PK；`code` VARCHAR(64)；`name` VARCHAR(128)；`aliases` JSON NULL；`category` VARCHAR(32) NULL；`default_unit` VARCHAR(32) NULL；`conversions` JSON NULL；`is_trendable` TINYINT(1) DEFAULT true；`ref_rules` JSON NULL；`created_at`/`updated_at` | UNIQUE(`code`)；PK(`id`) | 预置词典表，种子脚本按 `code` 幂等 upsert；本地库现有 173 条（≥150 条完成标准）；无 `deleted_at`（非用户数据）；参考范围口径见 `server/prisma/seed/metrics/README.md` |
| `files` | `id` PK；`record_id` NULL；`uploader_user_id`；`oss_key` VARCHAR(255)；`mime` VARCHAR(64)；`size_bytes` INT UNSIGNED；`sha256` CHAR(64)；`created_at` | FK `record_id`→`records` ON DELETE CASCADE；FK `uploader_user_id`→`users`；INDEX(`record_id`)；INDEX(`uploader_user_id`)；INDEX(`sha256`)；PK(`id`) | 数据库只存对象存储元数据；`record_id` 可空支持上传后未确认绑定；`sha256` 便于去重/完整性校验，未设唯一（允许多次上传同一文件），可接受；无 `deleted_at`，见第 1 节 #5 |
| `ocr_tasks` | `id` PK；`member_id`；`file_ids` JSON；`record_type` TINYINT NULL；`status` TINYINT DEFAULT 0（0 待处理/1 处理中/2 成功/3 失败）；`result` JSON NULL；`error` TEXT NULL；`created_at`/`updated_at` | FK `member_id`→`members` ON DELETE CASCADE；INDEX(`member_id`)；INDEX(`status`)；PK(`id`) | 任务状态索引支持 Worker 轮询；`file_ids` 用 JSON 不建关联表（设计如此）；识别结果必须经用户确认后才入库，任务表与正式记录解耦；任务清理/保留策略待步骤 16 定 |
| `conversations` | `id` PK；`member_id`；`user_id`（创建者）；`title` VARCHAR(128) NULL；`last_message_at` NULL；`created_at`/`updated_at`；`deleted_at` NULL | FK `member_id`→`members` ON DELETE CASCADE；FK `user_id`→`users`；INDEX(`member_id`,`last_message_at`)；自动索引 `conversations_user_id_fkey`；PK(`id`) | 家庭内账号可见同一成员会话（设计 3.2.1）；`user_id` 仅记录创建者；按成员+最近消息排序索引匹配会话列表查询；软删除符合设计 |
| `messages` | `id` PK；`conversation_id`；`role` TINYINT（1 用户/2 助手）；`content` TEXT；`intent` TINYINT NULL（1 health/2 report/3 medication/4 guidance/5 product/6 off_topic/7 unsure）；`is_off_topic` TINYINT(1) DEFAULT false；`model` VARCHAR(64) NULL；`prompt_tokens` INT UNSIGNED NULL；`completion_tokens` INT UNSIGNED NULL；`latency_ms` INT UNSIGNED NULL；`red_flag_hit` TINYINT(1) DEFAULT false；`created_at` | FK `conversation_id`→`conversations` ON DELETE CASCADE；INDEX(`conversation_id`,`created_at`)；PK(`id`) | 每次模型调用记录 `model`/tokens/延迟/意图/红旗命中，满足 AGENTS §6；无 `updated_at`/`deleted_at`（消息只追加）；消息内容属健康数据与对话内容，日志不得输出（AGENTS §6） |
| `audit_logs` | `id` PK；`user_id` NULL；`action` VARCHAR(64)；`target_type` VARCHAR(32) NULL；`target_id` BIGINT UNSIGNED NULL；`ip` VARCHAR(64) NULL；`ua` VARCHAR(255) NULL；`created_at` | FK `user_id`→`users` ON DELETE SET NULL；INDEX(`user_id`,`created_at`)；INDEX(`action`,`created_at`)；PK(`id`) | 审计日志只追加；`user_id` 置空保留审计轨迹；步骤 9 删除成员已写入 `member.delete`；**登录/退出/同意/家庭变更等敏感操作审计尚未全部接入**，后续逐步补齐 |

## 3. 复核发现的后续待办（不属于 schema 结构错误，不影响步骤 7 结论）

1. **登录审计**：`auth.service` 目前未写 `audit_logs`；AGENTS §4 要求“登录、导出、删除、家庭变更”写审计，建议在认证模块补登录/退出审计。
2. **同意落库**：`user_consents` 表已建，客户端同意仍只存本地；待 `POST /me/consents` 就绪后写入并同步同意版本。
3. **用户硬删除（注销 30 天）**：`records.created_by`、`files.uploader_user_id` 等外键对用户为 RESTRICT；定时硬删任务实现前需确定保留/匿名化策略，避免删除失败。
4. **排序规则**：若上线前要求严格对齐设计文档的 `utf8mb4_0900_ai_ci`，需新增迁移并评估索引重建；否则在第 1 节 #2 签字接受现状。
5. **`user_identities` 回填**：手机号登录目前不写该表；接入微信/Apple 时统一写入，并决定是否回填手机 identity。

## 4. 本地库实测核对（2026-12-31）

- 已应用迁移：`20261230093124_init`、`20261230100933_step7_business_tables`；`prisma validate` / `generate` 通过。
- 本地库共 15 张业务表 + `_prisma_migrations`；索引与外键与 `schema.prisma` 一致（外键列自动索引：`families_owner_user_id_fkey`、`records_created_by_fkey`、`conversations_user_id_fkey`）。
- 指标词典导入 173 条；重复执行 `npm run seed:metrics` 幂等（新增 0 / 更新 173）。
- 步骤 9 的成员 e2e 已在本地库验证：自动建家庭、成员 CRUD、软删除写 `audit_logs`、越权 403、未登录 401、每家庭 8 人上限。

## 5. 签字

- 审阅人（AI 复核底稿）：已完成，2026-12-31
- 项目负责人确认：＿＿＿＿＿＿＿＿（签字/回复确认第 1 节判断项）　日期：＿＿＿＿＿＿

> 在项目负责人确认前，本记录视为“AI 逐表复核完成、待人签字”，不代表数据库结构已最终审定。
