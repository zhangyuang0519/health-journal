# 健康纪(Health Chronicle)

面向家庭的健康记录 + AI 健康问答 App:为老人、小孩和普通家庭成员建立健康档案,把体检报告、就诊记录变成可追踪的数据,并基于档案给出更适合这个人的健康建议。

**状态**:设计定稿(v0.5),开发待启动。路线图见 [docs/design.md](docs/design.md) 第 7 章。

## 文档

| 文档 | 说明 |
|---|---|
| [docs/design.md](docs/design.md) | 产品设计文档:功能设计、数据模型、API、安全合规 |
| [docs/dev-workflow.md](docs/dev-workflow.md) | AI 辅助开发流程:28 个步骤、任务卡格式、评测方法 |
| [docs/compliance/](docs/compliance/) | 合规材料初稿:隐私政策、用户协议、儿童规则、SDK 清单、备案材料 |
| [docs/adr/](docs/adr/) | 决策记录(ADR) |
| [docs/reviews/](docs/reviews/) | 人把关审阅记录（如步骤 7 数据库 Schema 逐表审阅） |
| [AGENTS.md](AGENTS.md) | AI 编码助手协作约定 |

## 技术栈

| 层 | 选型 |
|---|---|
| 客户端 | Flutter 3.x + Riverpod + Dio |
| 后端 | NestJS(TypeScript)+ Prisma |
| 数据 | MySQL 8.4 + Redis 7 |
| 大模型 | OpenAI 兼容接口(通义千问为主,DeepSeek 备份) |
| 云 | 阿里云 |

## 目录结构

```
docs/     设计文档、开发流程、ADR
app/      Flutter 客户端(待搭建,开发流程步骤 8)
server/   NestJS 后端(待搭建,开发流程步骤 6)
evals/    评测集与脚本(安全问答、意图识别、报告识别)
deploy/   docker-compose、nginx、部署脚本
```

## 开发方式

个人开发者 + AI 辅助:按 [docs/dev-workflow.md](docs/dev-workflow.md) 的 28 步流程推进,AI 协作规则见 [AGENTS.md](AGENTS.md)。提交遵循 Conventional Commits。
