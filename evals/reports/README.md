# 报告识别评测集

步骤 4 的 (c)：50~100 份**真实检验/体检报告**，脱敏后用于评测拍照识别的准确率。

> ⚠️ **真实报告图片与标注只保存在本地，不进公开的 GitHub 仓库**（.gitignore 已排除）。本目录入库的只有脚本、模板、说明和标准参考区间。
> **已导入数据（2026-12-30）**：从公开数据集 **MedRepBench** 导入 80 份已脱敏中文检验报告（Laboratory 类，带结构化标注）→ `images/001..080`、`annotations/001..080.json`、`manifest.csv` 80 行。见下文「MedRepBench 导入说明」。

## 目录

```
reports/
├── README.md
├── manifest.csv                  # 每份报告一行：来源、日期、页数、标注状态
├── medrepbench-selection.json    # 选用的 80 个源文件名（顺序 = 001..080）
├── import_medrepbench.mjs        # 从 MedRepBench 导入（下载图 + 生成标注 + 写 manifest）
├── medrepbench-meta-zhCN.csv     # 原数据集元数据（导入时下载，不入库）
├── images/                       # 脱敏后的报告图片：001.jpg、002.jpg …（不入库）
├── annotations/                  # 每份报告一个 JSON：001.json（不入库）
│   └── 000.example.json          # 标注格式示例（不是真实报告）
└── reference_intervals.json      # 常见指标参考区间（卫生行业标准等，评测基线）
```

## MedRepBench 导入说明（2026-12-30）

| 项 | 内容 |
|---|---|
| 数据集 | MedRepBench：https://huggingface.co/datasets/MedRepBench/MedRepBench |
| 论文 | https://arxiv.org/abs/2508.16674 |
| 许可 | **CC BY-NC 4.0（仅限非商业研究用途）** |
| 原始规模 | 1,925 张去标识化中文医学报告图像：Laboratory 检验报告 819 份（带结构化指标）、Examination 检查报告 1,087 份及其他 |
| 本次选用 | 80 份 Laboratory 报告：按指标数分层（1-2 项:10、3-5:25、6-10:25、11-20:15、21+:5），只取 ≤1.5MB；源文件名见 `medrepbench-selection.json`（顺序 = 001..080） |
| 标注映射 | `item_name`→`name_raw`、`item_value`→`value`、`item_unit`→`unit`、`item_range`→`ref_text`、`is_abnormal`（1→abnormal / 0→normal / 空→unknown）→`flag`；`name_std` 暂空；`department`/`gender`/`age` 来自元数据 |
| 字段缺失 | 报告日期、机构类型、拍摄形式无信息 → manifest 留空 / `unknown` |
| 标注质量 | 数据集标注为机器解析 + 校验，未逐条人工复核 → manifest `annotated=n`，建议抽检 |
| 复现 | `node evals/reports/import_medrepbench.mjs`（走 hf-mirror.com，已内置 429 限流退避；已下载的图会跳过） |
| 合规提示 | 非商业许可；产品商业化后正式评测建议改用自有/授权数据。图片与标注仅本地保存，不入公开仓库 |

## 一、收集（你来做）

- **数量**：50~100 份，先收 50 份也能启动。
- **来源**：自己和家人、朋友的体检报告（须本人同意；只用脱敏件；不要从网上随便下载别人的报告）。
- **类型尽量覆盖**：
  - 血常规、尿常规
  - 生化：肝功能、肾功能、血脂、血糖
  - 甲状腺功能
  - 纸质报告拍照件 + 电子报告截图
  - 公立医院体检中心、民营体检机构各来一些
- **拍照要求**：光线充足、纸张平整、不反光、四角完整、清晰可读；允许少量倾斜、阴影（真实用户拍照就是这样），不要刻意摆拍。
- **脱敏（必须）**：用画图 / 微信涂鸦涂黑或裁掉：姓名、体检编号、身份证号、手机号、家庭住址、条码 / 二维码、照片。机构名称 / Logo 可保留也可涂掉。
- **命名**：依次 `001.jpg`、`002.jpg` … 放进 `images/`；多页报告用 `001-1.jpg`、`001-2.jpg`，并在 manifest 里写清楚。

## 二、manifest.csv

表头：`file,report_date,pages,org_type,format,annotated,notes`

| 列 | 说明 |
|---|---|
| file | 报告编号（不带扩展名，如 001） |
| report_date | 报告日期 YYYY-MM-DD，看不清就留空 |
| pages | 页数 |
| org_type | public（公立医院体检中心）/ private（民营体检机构）/ unknown |
| format | paper_photo（纸质拍照）/ screenshot（电子截图） |
| annotated | 是否已人工校正标注：y / n |
| notes | 备注 |

## 三、标注格式（annotations/<file>.json）

```json
{
  "file": "001",
  "report_title": "健康体检报告",
  "report_date": "2026-10-12",
  "items": [
    {
      "name_raw": "白细胞计数",
      "name_std": "WBC",
      "value": "5.6",
      "unit": "×10^9/L",
      "ref_text": "3.5-9.5",
      "flag": "normal"
    }
  ]
}
```

| 字段 | 说明 |
|---|---|
| name_raw | 报告原文写法（如“谷丙转氨酶”“白细胞计数”） |
| name_std | 标准代码（见 reference_intervals.json，可空） |
| value | 原样字符串（如 “5.6”“阴性”“±”） |
| unit | 报告上的单位原文 |
| ref_text | 报告上印刷的参考范围原文 |
| flag | normal / high / low / abnormal / unknown |

## 四、流程

1. 你收集脱敏图片 → 放 `images/` → `manifest.csv` 填好行
2. AI 预标注：跑一遍多模态模型，生成 `annotations/*.json` 初稿（步骤 4 要求）
3. 你校正（重点：数值、单位、参考范围）
4. 全部 `annotated=y` 后开始跑识别评测

## 五、识别评测指标（步骤 17 用）

- 指标级准确率（名 + 值 + 单位全对）、数字错误率、漏项率、串行率
- 目标：打印清晰报告指标级准确率 ≥ 95%；关键字段（血糖、血钾、肌酐、肝功）数字错误率 < 1%
- 参考基线：`reference_intervals.json`（来源：WS/T 405-2012、WS/T 404 系列等，**以报告上印刷的参考范围为准**）

### 评测运行（2027-01-01 步骤 17）

```bash
# 本地全量（使用 server/.env 的模型配置，deepseek-flash）
node --env-file=server/.env evals/run.mjs ocr
node --env-file=server/.env evals/run.mjs ocr --rescore evals/results/ocr-xxx.json  # 不调用模型重评分
node --env-file=server/.env evals/run.mjs ocr --no-curation  # 按原始标注评分
```

指标定义与别名/遮挡占位等评分口径见 `evals/README.md`。命令会生成 `evals/results/ocr-<时间>.json`（不入库），包含每份报告模型输出、逐条判定、失败原因、token/延迟。

### MedRepBench 数据质量复核与本地 curation（2027-01-01）

对照图片逐条复核失败案例后确认：MedRepBench 的 `censored/` 图片存在**随机遮挡项目名称/数值、截图顶部/底部截断**，而其标注来自未遮挡原文，另有少量机器解析噪声（乱码值、截断名/值、旧标注把 Positive/Negative 写成英文/漏项）。因此新增本地文件 `curation.json`（**仅本地保存，已在 .gitignore 排除**）：

- `fixItems`：对照图片修正明显标注错误（例如图片 0.194 标注成 0.19、图片 1.5 标注成乱码、名称为空、单位写进项目名等）；
- `replaceReports`：`013` 原标注为乱码，对照图片重标为页面显示的 5 项异常结果；
- `excludeItems`：图片中被遮挡/截断/不可见或非表格行的条目（如截断在画面外的行、T 细胞散点图内标注）；
- `excludeReports`：不属于指标表格识别范围的整份报告（TCT 描述性报告 `019`、基因检测叙述性报告 `021`、复发风险阈值表 `032`）。

`curation.json` 只影响评测计算（脚本内存中应用），不改写 `annotations/` 原始文件；**需用户过目确认**。未确认前用 `--no-curation` 看原始标注口径。

### 当前结果（2027-01-01，deepseek-flash，非思考模式）

| 轮次 | 口径 | 指标全对 | 漏项率 | 数字错误率 | 串行率 | 额外多识别项 |
|---|---|---|---|---|---|---|
| 基线（旧提示词） | 原始标注 628 条可核对 | 544/628 = 86.6% | 57/628 = 9.1% | 2/460 = 0.4% | 2/571 = 0.4% | 40/611 |
| 迭代 1（新提示词） | 原始标注 601 条可核对（另有 27 条遮挡/截断自动剔除） | 551/601 = 91.7% | 31/601 = 5.2% | 3/460 = 0.7% | 2/570 = 0.4% | 64/661 |
| 迭代 1 + 本地复核 `curation.json` | 567 条有效可核对 | **567/567 = 100%** | 0 | **0/462 = 0%** | 0 | 22/617 |

- 关键字段（curation 口径）：血糖 9/9、血钾 1/1、肌酐 5/5、肝功 79/79 全对，数字错误率均为 0%（目标 < 1%）。
- 迭代 1 原始标注口径下肝功数字错误率 1.3%（1/79）来自标注截断（图片 `前白蛋白 0.194`，标注 `0.19`）；其余剩余失败均为遮挡/截断/标注问题，对照图片已记录在 `curation.json`。
- 额外多识别项 22 条经人工查看基本为：标注漏记的真实行（如页面重复展示的卡片值）、排除报告的行或空白值条目，非模型编造。
- 模型调用：80 次，token 输入 108,891 / 输出 54,046 / 合计 162,937；平均延迟 1,607ms，P95 2,900ms（本地未配置单价，未估算金额）。
- 模型横向对比（qwen3.5-ocr / qwen-vl-ocr / GLM-OCR / qwen3-vl-plus）与关键字段第二模型交叉校验：**百炼账号欠费暂未进行**；脚本支持 `--model` + 环境变量复跑，待账号恢复后补做。

### 支持范围（建议，待用户确认）

- ✅ 支持：清晰的检验报告表格（含左右双栏排版），如 078 这类密集打印报告；图片/PDF/Word 走现有流水线。
- ⚠️ 以下版式识别准确率不足，已在 App 上传识别页提示“建议手动录入”：
  - 手写、严重模糊、被遮挡/裁切的图片；
  - 叙述性/描述性报告（如 TCT 液基细胞学、基因检测报告）；
  - 左右合并单元格的体格检查表；
  - 指标藏在散点图/结论文字里的报告（如流式细胞术报告）。
- 关键字段（血糖/血钾/肌酐/肝功）第二模型交叉校验：待有第二模型可用后实现并在确认页高亮不一致项。
