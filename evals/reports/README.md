# 报告识别评测集（待收集）

步骤 4 的 (c)：50~100 份**真实体检报告**，脱敏后用于评测拍照识别的准确率。

> ⚠️ **真实报告图片与标注只保存在本地，不进公开的 GitHub 仓库**（.gitignore 已排除）。本目录入库的只有模板、说明和标准参考区间。

## 目录

```
reports/
├── README.md
├── manifest.csv              # 每份报告一行：来源、日期、页数、标注状态
├── images/                   # 脱敏后的报告图片：001.jpg、002.jpg …（不入库）
├── annotations/              # 每份报告一个 JSON：001.json（不入库）
│   └── 000.example.json      # 标注格式示例（不是真实报告）
└── reference_intervals.json  # 常见指标参考区间（卫生行业标准等，评测基线）
```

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
