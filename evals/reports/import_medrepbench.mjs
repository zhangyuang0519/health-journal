#!/usr/bin/env node
// 从 MedRepBench 导入报告识别评测数据(仅本地使用,数据不入库)
//
// 用法: node evals/reports/import_medrepbench.mjs
//
// 做什么:
//   1. 读取 medrepbench-selection.json(已选定的 80 个源文件名,固定顺序 001..080)
//   2. 从 hf-mirror 下载元数据 datasets-meta-zhCN.csv(已存在则跳过)
//   3. 下载对应脱敏报告图片 → evals/reports/images/NNN.<ext>
//   4. 生成标注 → evals/reports/annotations/NNN.json
//   5. 更新 manifest.csv
//
// 来源: https://huggingface.co/datasets/MedRepBench/MedRepBench
// 许可: CC BY-NC 4.0(仅限非商业研究用途;引用见 reports/README.md)
// 说明: 图像与标注仅本地保存(.gitignore 已排除),不入公开仓库。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const DIR = path.dirname(fileURLToPath(import.meta.url));
const MIRROR = 'https://hf-mirror.com/datasets/MedRepBench/MedRepBench/resolve/main';
const META_CSV = path.join(DIR, 'medrepbench-meta-zhCN.csv');
const SELECTION = path.join(DIR, 'medrepbench-selection.json');
const IMG_DIR = path.join(DIR, 'images');
const ANN_DIR = path.join(DIR, 'annotations');
const MANIFEST = path.join(DIR, 'manifest.csv');

function parseCSV(t) {
  const rows = [];
  let row = [];
  let cur = '';
  let q = false;
  for (let i = 0; i < t.length; i++) {
    const c = t[i];
    if (q) {
      if (c === '"') {
        if (t[i + 1] === '"') {
          cur += '"';
          i++;
        } else q = false;
      } else cur += c;
    } else if (c === '"') q = true;
    else if (c === ',') {
      row.push(cur);
      cur = '';
    } else if (c === '\n') {
      row.push(cur);
      cur = '';
      rows.push(row);
      row = [];
    } else if (c !== '\r') cur += c;
  }
  if (cur || row.length) {
    row.push(cur);
    rows.push(row);
  }
  return rows;
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function fetchBuf(url, tries = 5) {
  let last;
  for (let i = 0; i < tries; i++) {
    try {
      const res = await fetch(url, { redirect: 'follow' });
      if (res.status === 429) {
        // 被镜像限流:尊重 Retry-After,否则逐步加长等待
        const ra = Number(res.headers.get('retry-after')) || 0;
        const wait = Math.max(ra * 1000, 4000 * (i + 1));
        console.log(`  429 限流,等待 ${Math.round(wait / 1000)}s…`);
        await sleep(wait);
        continue;
      }
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      return Buffer.from(await res.arrayBuffer());
    } catch (e) {
      last = e;
      await sleep(1500 * (i + 1));
    }
  }
  throw last || new Error('下载失败');
}

const flagOf = (v) => (v === '1' ? 'abnormal' : v === '0' ? 'normal' : 'unknown');

async function main() {
  fs.mkdirSync(IMG_DIR, { recursive: true });
  fs.mkdirSync(ANN_DIR, { recursive: true });

  if (!fs.existsSync(META_CSV)) {
    console.log('下载元数据 CSV…');
    fs.writeFileSync(META_CSV, await fetchBuf(`${MIRROR}/datasets-meta-zhCN.csv`));
  }

  const selection = JSON.parse(fs.readFileSync(SELECTION, 'utf8'));
  const rows = parseCSV(fs.readFileSync(META_CSV, 'utf8')).slice(1);
  const byImage = new Map(rows.filter((r) => r[0]).map((r) => [r[0], r]));

  const manifestRows = [];
  for (let i = 0; i < selection.length; i++) {
    const image = selection[i];
    const num = String(i + 1).padStart(3, '0');
    const row = byImage.get(image);
    if (!row) {
      console.warn(`跳过(元数据里找不到): ${image}`);
      continue;
    }
    let meta = {};
    let items = [];
    try {
      meta = JSON.parse(row[1]);
    } catch {}
    try {
      items = JSON.parse(row[2]);
    } catch {}

    const ext = path.extname(image).toLowerCase() || '.jpg';
    const dest = path.join(IMG_DIR, num + ext);
    if (!fs.existsSync(dest)) {
      const buf = await fetchBuf(`${MIRROR}/censored/${encodeURIComponent(image)}`);
      fs.writeFileSync(dest, buf);
      console.log(`${num} ✓ ${image} (${(buf.length / 1024).toFixed(0)}KB)`);
      await sleep(500); // 控制请求速率,避免被镜像限流
    }

    const ann = {
      file: num,
      source: 'MedRepBench',
      source_image: image,
      report_title: '',
      report_date: '',
      department: meta.department || '',
      gender: meta.gender || '',
      age: meta.age === '' || meta.age === undefined ? null : meta.age,
      items: items.map((it) => ({
        name_raw: it.item_name,
        name_std: '',
        value: it.item_value,
        unit: it.item_unit,
        ref_text: it.item_range,
        flag: flagOf(it.is_abnormal),
      })),
    };
    fs.writeFileSync(path.join(ANN_DIR, `${num}.json`), JSON.stringify(ann, null, 2));

    manifestRows.push({ file: num, row: [num, '', '1', 'unknown', 'unknown', 'n', `MedRepBench ${image} items=${items.length}`].join(',') });
  }

  // 合并 manifest:保留非本次编号的已有行
  const existed = fs.existsSync(MANIFEST) ? fs.readFileSync(MANIFEST, 'utf8').split(/\r?\n/).filter((l) => l.trim() !== '') : [];
  const header = 'file,report_date,pages,org_type,format,annotated,notes';
  const keep = existed.slice(1).filter((l) => !manifestRows.some((m) => l.startsWith(m.file + ',')));
  const all = [...keep, ...manifestRows.map((m) => m.row)].sort((a, b) => a.localeCompare(b));
  fs.writeFileSync(MANIFEST, [header, ...all].join('\n') + '\n', 'utf8');

  console.log(`完成: ${selection.length} 份 → images/、annotations/、manifest.csv`);
}

await main();
