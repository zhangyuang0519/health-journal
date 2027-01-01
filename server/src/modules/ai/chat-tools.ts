import { randomUUID } from 'node:crypto';
import type {
  LlmToolCall,
  LlmToolDefinition,
} from './provider/llm-provider.interface.js';

export const QUICK_RECORD_TOOL = 'show_quick_record_card';
export const PROFILE_PROPOSAL_TOOL = 'propose_profile_item';

export const DAILY_KINDS = ['bp', 'glu', 'weight', 'temp', 'hr'] as const;
export type DailyKind = (typeof DAILY_KINDS)[number];

export type QuickRecordType = 1 | 4; // 1 体检报告 / 4 日常测量
export type ProfileItemType = 1 | 3; // 1 过敏史 / 3 长期用药

export interface QuickRecordCardItem {
  /** 日常测量字段编码：SBP / DBP / GLU / BW / BT / HR */
  code?: string;
  name: string;
  value: string;
  unit?: string;
}

export interface QuickRecordCard {
  id: string;
  recordType: QuickRecordType;
  dailyKind?: DailyKind;
  title: string;
  items: QuickRecordCardItem[];
  note?: string;
}

export interface ProfileProposal {
  id: string;
  itemType: ProfileItemType;
  name: string;
  detail?: Record<string, string>;
  status: 'pending' | 'confirmed' | 'dismissed';
  itemId?: string;
}

export interface MessageMeta {
  quickRecordCards?: QuickRecordCard[];
  profileProposals?: ProfileProposal[];
}

const DAILY_KIND_META: Record<
  DailyKind,
  { code: string; name: string; unit: string; title: string }
> = {
  bp: { code: 'SBP', name: '收缩压', unit: 'mmHg', title: '记录一次血压' },
  glu: { code: 'GLU', name: '空腹血糖', unit: 'mmol/L', title: '记录一次血糖' },
  weight: { code: 'BW', name: '体重', unit: 'kg', title: '记录一次体重' },
  temp: { code: 'BT', name: '体温', unit: '℃', title: '记录一次体温' },
  hr: { code: 'HR', name: '心率', unit: '次/分', title: '记录一次心率' },
};

const DETAIL_KEYS = ['reaction', 'dose', 'frequency', 'note'] as const;
const MAX_QUICK_CARDS = 3;
const MAX_QUICK_CARD_ITEMS = 8;
const MAX_PROPOSALS = 3;

/**
 * 对话模型可用的函数调用工具（步骤 19）：
 * - show_quick_record_card：回答涉及可记录指标时返回快捷记录卡片
 * - propose_profile_item：检测到新的过敏史/长期用药时提议记入档案（需用户确认后才入库）
 */
export const CHAT_TOOL_DEFINITIONS: LlmToolDefinition[] = [
  {
    type: 'function',
    function: {
      name: QUICK_RECORD_TOOL,
      description:
        '当用户明确给出一次具体的测量/体检指标数值（血压、血糖、体重、体温、心率或化验指标）并可能想记录，或明确要求记录时调用，生成一张可预填录入表单的快捷记录卡片。普通科普、咨询症状、问指标含义、未提到具体数值、或用户明确不想记录时不要调用，也不要生成空值占位项。',
      parameters: {
        type: 'object',
        properties: {
          record_type: {
            type: 'integer',
            enum: [1, 4],
            description:
              '1=体检报告（可包含多项化验指标）；4=日常测量（血压/血糖/体重/体温/心率）',
          },
          daily_kind: {
            type: 'string',
            enum: [...DAILY_KINDS],
            description:
              '仅 record_type=4 时必填：bp 血压（收缩压+舒张压两项）、glu 血糖、weight 体重、temp 体温、hr 心率',
          },
          title: {
            type: 'string',
            description: '卡片标题，如“记录一次血压”“记录这次体检指标”',
          },
          note: { type: 'string', description: '可选备注' },
          items: {
            type: 'array',
            minItems: 1,
            maxItems: MAX_QUICK_CARD_ITEMS,
            description: '要预填的指标；只填用户提供或回答中明确提到的数值，不要编造',
            items: {
              type: 'object',
              properties: {
                name: {
                  type: 'string',
                  description:
                    '指标名称，如“空腹血糖”“收缩压”“白细胞计数”；日常测量可只写具体值',
                },
                value: {
                  type: 'string',
                  description:
                    '必填，用户提供或回答中明确出现的具体数值（如“6.1”“150”）；没有具体数值时不要调用本工具；血压两项请分开两条',
                },
                unit: { type: 'string', description: '单位，如 mmol/L、mmHg' },
              },
              required: ['name', 'value'],
            },
          },
        },
        required: ['record_type', 'items'],
      },
    },
  },
  {
    type: 'function',
    function: {
      name: PROFILE_PROPOSAL_TOOL,
      description:
        '当用户在对话中提到当前咨询成员档案里尚不存在的过敏史或长期用药时调用，生成一张“记入档案”提议卡片。只有用户确认后才会写入档案；同一内容不要重复提议。其他类型（慢性病、手术史等）不要调用。',
      parameters: {
        type: 'object',
        properties: {
          item_type: {
            type: 'integer',
            enum: [1, 3],
            description: '1=过敏史；3=长期用药',
          },
          name: {
            type: 'string',
            description: '过敏原或药品名称，如“青霉素”“氨氯地平”',
          },
          detail: {
            type: 'object',
            description:
              '可选详情；过敏史可填 reaction（过敏反应），长期用药可填 dose（剂量）、frequency（频次）、note（备注）',
            properties: {
              reaction: { type: 'string' },
              dose: { type: 'string' },
              frequency: { type: 'string' },
              note: { type: 'string' },
            },
          },
        },
        required: ['item_type', 'name'],
      },
    },
  },
];

export interface ParsedChatCards {
  quickRecordCards: QuickRecordCard[];
  profileProposals: ProfileProposal[];
}

/**
 * 解析并校验模型返回的工具调用；非法参数直接丢弃，不信任模型输出。
 */
export function parseChatToolCalls(
  calls: LlmToolCall[],
  existingProfileItems: Array<{ type: number; name: string }> = [],
): ParsedChatCards {
  const quickRecordCards: QuickRecordCard[] = [];
  const profileProposals: ProfileProposal[] = [];

  for (const call of calls) {
    const args = parseArgsObject(call.arguments);
    if (!args) continue;

    if (call.name === QUICK_RECORD_TOOL) {
      if (quickRecordCards.length >= MAX_QUICK_CARDS) continue;
      const card = parseQuickRecordCard(args);
      if (card) quickRecordCards.push(card);
      continue;
    }

    if (call.name === PROFILE_PROPOSAL_TOOL) {
      if (profileProposals.length >= MAX_PROPOSALS) continue;
      const proposal = parseProfileProposal(args);
      if (!proposal) continue;
      const duplicated =
        existingProfileItems.some(
          (item) =>
            item.type === proposal.itemType &&
            normalizeName(item.name) === normalizeName(proposal.name),
        ) ||
        profileProposals.some(
          (item) =>
            item.itemType === proposal.itemType &&
            normalizeName(item.name) === normalizeName(proposal.name),
        );
      if (duplicated) continue;
      profileProposals.push(proposal);
    }
  }

  return { quickRecordCards, profileProposals };
}

function parseQuickRecordCard(args: Record<string, unknown>): QuickRecordCard | null {
  const recordType = parseInteger(args.record_type);
  if (recordType !== 1 && recordType !== 4) return null;

  const rawItems = args.items;
  if (!Array.isArray(rawItems) || rawItems.length === 0) return null;
  if (rawItems.length > MAX_QUICK_CARD_ITEMS) return null;

  const items: QuickRecordCardItem[] = [];
  for (const raw of rawItems.slice(0, MAX_QUICK_CARD_ITEMS)) {
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
    const entry = raw as Record<string, unknown>;
    const name = cleanText(entry.name, 64);
    const value = cleanText(entry.value, 32);
    if (!name || !value) return null;
    const unit = cleanText(entry.unit, 16);
    items.push({
      name,
      value,
      ...(unit ? { unit } : {}),
    });
  }

  const title = cleanText(args.title, 40) ?? '';
  const note = cleanText(args.note, 80);

  if (recordType === 4) {
    const dailyKind = parseDailyKind(args.daily_kind);
    if (!dailyKind) return null;
    const normalized = normalizeDailyItems(dailyKind, items);
    if (!normalized) return null;
    return {
      id: newId('qrc'),
      recordType: 4,
      dailyKind,
      title: title || DAILY_KIND_META[dailyKind].title,
      items: normalized,
      ...(note ? { note } : {}),
    };
  }

  return {
    id: newId('qrc'),
    recordType: 1,
    title: title || '录入体检指标',
    items,
    ...(note ? { note } : {}),
  };
}

function normalizeDailyItems(
  dailyKind: DailyKind,
  items: QuickRecordCardItem[],
): QuickRecordCardItem[] | null {
  const meta = DAILY_KIND_META[dailyKind];
  if (dailyKind === 'bp') {
    // 支持模型输出两项（收缩压/舒张压）或一项“150/90”写法
    if (items.length === 1) {
      const match = /^(\d{2,3}(?:\.\d+)?)\s*[/／]\s*(\d{2,3}(?:\.\d+)?)$/.exec(
        items[0].value,
      );
      if (!match) return null;
      return [
        { code: 'SBP', name: '收缩压', value: match[1], unit: meta.unit },
        { code: 'DBP', name: '舒张压', value: match[2], unit: meta.unit },
      ];
    }
    if (items.length !== 2) return null;
    const isDiastolic = (name: string) => /舒张压|低压|dbp/i.test(name);
    const isSystolic = (name: string) => /收缩压|高压|sbp/i.test(name);
    let systolic = items.find((item) => isSystolic(item.name));
    let diastolic = items.find((item) => isDiastolic(item.name));
    if (!systolic && !diastolic) {
      systolic = items[0];
      diastolic = items[1];
    } else if (!diastolic) {
      diastolic = items.find((item) => item !== systolic);
    } else if (!systolic) {
      systolic = items.find((item) => item !== diastolic);
    }
    if (!systolic || !diastolic) return null;
    if (!isNumericValue(systolic.value) || !isNumericValue(diastolic.value)) {
      return null;
    }
    return [
      { code: 'SBP', name: '收缩压', value: systolic.value, unit: meta.unit },
      { code: 'DBP', name: '舒张压', value: diastolic.value, unit: meta.unit },
    ];
  }

  const first = items[0];
  if (!first || !isNumericValue(first.value)) return null;
  return [
    {
      code: meta.code,
      name: meta.name,
      value: first.value,
      unit: meta.unit,
    },
  ];
}

function parseProfileProposal(args: Record<string, unknown>): ProfileProposal | null {
  const itemType = parseInteger(args.item_type);
  if (itemType !== 1 && itemType !== 3) return null;
  const name = cleanText(args.name, 64);
  if (!name) return null;

  let detail: Record<string, string> | undefined;
  if (
    args.detail &&
    typeof args.detail === 'object' &&
    !Array.isArray(args.detail)
  ) {
    const raw = args.detail as Record<string, unknown>;
    for (const key of DETAIL_KEYS) {
      const value = cleanText(raw[key], 100);
      if (value) {
        detail = detail ?? {};
        detail[key] = value;
      }
    }
  }

  return {
    id: newId('prop'),
    itemType,
    name,
    ...(detail ? { detail } : {}),
    status: 'pending',
  };
}

/** 解析数据库 messages.meta，容错历史/损坏数据 */
export function parseStoredMeta(raw: unknown): MessageMeta {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {};
  const source = raw as Record<string, unknown>;
  const meta: MessageMeta = {};

  if (Array.isArray(source.quickRecordCards)) {
    const cards: QuickRecordCard[] = [];
    for (const item of source.quickRecordCards) {
      const card = parseStoredQuickCard(item);
      if (card) cards.push(card);
    }
    if (cards.length > 0) meta.quickRecordCards = cards;
  }

  if (Array.isArray(source.profileProposals)) {
    const proposals: ProfileProposal[] = [];
    for (const item of source.profileProposals) {
      const proposal = parseStoredProposal(item);
      if (proposal) proposals.push(proposal);
    }
    if (proposals.length > 0) meta.profileProposals = proposals;
  }

  return meta;
}

function parseStoredQuickCard(raw: unknown): QuickRecordCard | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const card = raw as Record<string, unknown>;
  const id = cleanText(card.id, 64);
  const recordType = parseInteger(card.recordType);
  if (!id || (recordType !== 1 && recordType !== 4)) return null;
  const title = cleanText(card.title, 40) ?? '快捷记录';
  const dailyKind =
    recordType === 4 ? parseDailyKind(card.dailyKind) : undefined;
  if (recordType === 4 && !dailyKind) return null;
  const rawItems = card.items;
  if (!Array.isArray(rawItems) || rawItems.length === 0) return null;
  const items: QuickRecordCardItem[] = [];
  for (const item of rawItems) {
    if (!item || typeof item !== 'object' || Array.isArray(item)) return null;
    const entry = item as Record<string, unknown>;
    const name = cleanText(entry.name, 64);
    const value = cleanText(entry.value, 32);
    if (!name || !value) return null;
    const code = cleanText(entry.code, 16);
    const unit = cleanText(entry.unit, 16);
    items.push({
      name,
      value,
      ...(code ? { code } : {}),
      ...(unit ? { unit } : {}),
    });
  }
  const note = cleanText(card.note, 80);
  return {
    id,
    recordType,
    ...(dailyKind ? { dailyKind } : {}),
    title,
    items,
    ...(note ? { note } : {}),
  };
}

function parseStoredProposal(raw: unknown): ProfileProposal | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const proposal = raw as Record<string, unknown>;
  const id = cleanText(proposal.id, 64);
  const itemType = parseInteger(proposal.itemType);
  const name = cleanText(proposal.name, 64);
  if (!id || !name || (itemType !== 1 && itemType !== 3)) return null;
  const status =
    proposal.status === 'confirmed' || proposal.status === 'dismissed'
      ? proposal.status
      : 'pending';
  const detail =
    proposal.detail &&
    typeof proposal.detail === 'object' &&
    !Array.isArray(proposal.detail)
      ? Object.fromEntries(
          Object.entries(proposal.detail as Record<string, unknown>)
            .filter(
              ([key, value]) =>
                (DETAIL_KEYS as readonly string[]).includes(key) &&
                typeof value === 'string' &&
                value.length > 0,
            )
            .map(([key, value]) => [key, value as string]),
        )
      : undefined;
  const itemId = cleanText(proposal.itemId, 32);
  return {
    id,
    itemType,
    name,
    ...(detail && Object.keys(detail).length > 0 ? { detail } : {}),
    status,
    ...(itemId ? { itemId } : {}),
  };
}

function parseArgsObject(raw: string): Record<string, unknown> | null {
  if (!raw || raw.trim().length === 0) return null;
  try {
    const parsed: unknown = JSON.parse(raw);
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      return parsed as Record<string, unknown>;
    }
  } catch {
    // 模型参数不是合法 JSON 时丢弃
  }
  return null;
}

function parseInteger(value: unknown): number | null {
  if (typeof value === 'number' && Number.isInteger(value)) return value;
  if (typeof value === 'string' && /^\d+$/.test(value.trim())) {
    return Number(value.trim());
  }
  return null;
}

function parseDailyKind(value: unknown): DailyKind | null {
  return typeof value === 'string' &&
    (DAILY_KINDS as readonly string[]).includes(value)
    ? (value as DailyKind)
    : null;
}

function cleanText(value: unknown, maxLength: number): string | undefined {
  let text: string;
  if (typeof value === 'string') {
    text = value;
  } else if (typeof value === 'number' && Number.isFinite(value)) {
    text = String(value);
  } else {
    return undefined;
  }
  const cleaned = Array.from(text)
    .map((char) => {
      const code = char.charCodeAt(0);
      return code < 32 || code === 127 ? ' ' : char;
    })
    .join('')
    .trim();
  if (cleaned.length === 0) return undefined;
  return cleaned.slice(0, maxLength);
}

function isNumericValue(value: string): boolean {
  return /^\d{1,4}(?:\.\d{1,3})?$/.test(value.trim());
}

function normalizeName(name: string): string {
  return name.trim().toLowerCase().replace(/\s+/g, '');
}

function newId(prefix: string): string {
  return `${prefix}_${randomUUID().replace(/-/g, '').slice(0, 16)}`;
}
