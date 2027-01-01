import {
  CHAT_TOOL_DEFINITIONS,
  PROFILE_PROPOSAL_TOOL,
  QUICK_RECORD_TOOL,
  parseChatToolCalls,
  parseStoredMeta,
} from './chat-tools.js';
import type { LlmToolCall } from './provider/llm-provider.interface.js';

function call(name: string, args: unknown): LlmToolCall {
  return {
    id: `call_${name}`,
    name,
    arguments: typeof args === 'string' ? args : JSON.stringify(args),
  };
}

describe('chat-tools', () => {
  it('工具定义包含快捷记录卡片与档案提议两个函数', () => {
    expect(CHAT_TOOL_DEFINITIONS.map((tool) => tool.function.name)).toEqual([
      QUICK_RECORD_TOOL,
      PROFILE_PROPOSAL_TOOL,
    ]);
    for (const tool of CHAT_TOOL_DEFINITIONS) {
      expect(tool.type).toBe('function');
      expect(tool.function.parameters.type).toBe('object');
    }
  });

  it('解析日常测量血糖卡片并规范化单位与编码', () => {
    const result = parseChatToolCalls([
      call(QUICK_RECORD_TOOL, {
        record_type: 4,
        daily_kind: 'glu',
        title: '记录餐后血糖',
        items: [{ name: '餐后2小时血糖', value: '7.8', unit: 'mmol/L' }],
      }),
    ]);

    expect(result.quickRecordCards).toHaveLength(1);
    expect(result.quickRecordCards[0]).toMatchObject({
      recordType: 4,
      dailyKind: 'glu',
      title: '记录餐后血糖',
      items: [{ code: 'GLU', name: '空腹血糖', value: '7.8', unit: 'mmol/L' }],
    });
    expect(result.quickRecordCards[0].id).toMatch(/^qrc_[a-f0-9]{16}$/);
  });

  it('血压支持两项与“150/90”单项写法，并统一为 SBP/DBP', () => {
    const twoItems = parseChatToolCalls([
      call(QUICK_RECORD_TOOL, {
        record_type: 4,
        daily_kind: 'bp',
        items: [
          { name: '舒张压', value: 90 },
          { name: '收缩压', value: 150 },
        ],
      }),
    ]);
    expect(twoItems.quickRecordCards[0].items).toEqual([
      { code: 'SBP', name: '收缩压', value: '150', unit: 'mmHg' },
      { code: 'DBP', name: '舒张压', value: '90', unit: 'mmHg' },
    ]);

    const combined = parseChatToolCalls([
      call(QUICK_RECORD_TOOL, {
        record_type: 4,
        daily_kind: 'bp',
        items: [{ name: '血压', value: '150/90' }],
      }),
    ]);
    expect(combined.quickRecordCards[0].items.map((i) => i.value)).toEqual([
      '150',
      '90',
    ]);
  });

  it('拒绝非法数值、未知日常类型与超限条目', () => {
    expect(
      parseChatToolCalls([
        call(QUICK_RECORD_TOOL, {
          record_type: 4,
          daily_kind: 'glu',
          items: [{ name: '血糖', value: '不是数字' }],
        }),
      ]).quickRecordCards,
    ).toEqual([]);
    expect(
      parseChatToolCalls([
        call(QUICK_RECORD_TOOL, {
          record_type: 4,
          daily_kind: 'unknown',
          items: [{ name: '血糖', value: '6.1' }],
        }),
      ]).quickRecordCards,
    ).toEqual([]);
    expect(
      parseChatToolCalls([
        call(QUICK_RECORD_TOOL, {
          record_type: 4,
          daily_kind: 'bp',
          items: [{ name: '收缩压', value: '150' }],
        }),
      ]).quickRecordCards,
    ).toEqual([]);
    expect(
      parseChatToolCalls([call(QUICK_RECORD_TOOL, '{not json')])
        .quickRecordCards,
    ).toEqual([]);
    expect(
      parseChatToolCalls([
        call(QUICK_RECORD_TOOL, {
          record_type: 1,
          items: Array.from({ length: 9 }, (_, index) => ({
            name: `指标${index}`,
            value: '1',
          })),
        }),
      ]).quickRecordCards,
    ).toEqual([]);
  });

  it('解析体检报告卡片（多项指标，保留名称与单位）', () => {
    const result = parseChatToolCalls([
      call(QUICK_RECORD_TOOL, {
        record_type: 1,
        note: '来自本次体检',
        items: [
          { name: '空腹血糖', value: '5.6', unit: 'mmol/L' },
          { name: '白细胞计数', value: '6.2', unit: '10^9/L' },
        ],
      }),
    ]);

    expect(result.quickRecordCards[0]).toMatchObject({
      recordType: 1,
      title: '录入体检指标',
      note: '来自本次体检',
      items: [
        { name: '空腹血糖', value: '5.6', unit: 'mmol/L' },
        { name: '白细胞计数', value: '6.2', unit: '10^9/L' },
      ],
    });
  });

  it('解析档案提议：仅允许过敏史/长期用药，白名单详情并去重', () => {
    const result = parseChatToolCalls([
      call(PROFILE_PROPOSAL_TOOL, {
        item_type: 1,
        name: ' 青霉素 ',
        detail: { reaction: '皮疹', unknown: '忽略', note: '   ' },
      }),
      call(PROFILE_PROPOSAL_TOOL, {
        item_type: 1,
        name: '青霉素',
        detail: { reaction: '重复' },
      }),
      call(PROFILE_PROPOSAL_TOOL, {
        item_type: 3,
        name: '氨氯地平',
        detail: { dose: '5mg', frequency: '每日一次' },
      }),
      call(PROFILE_PROPOSAL_TOOL, { item_type: 2, name: '高血压' }),
      call(PROFILE_PROPOSAL_TOOL, { item_type: 1, name: '' }),
    ]);

    expect(result.profileProposals).toHaveLength(2);
    expect(result.profileProposals[0]).toMatchObject({
      itemType: 1,
      name: '青霉素',
      detail: { reaction: '皮疹' },
      status: 'pending',
    });
    expect(result.profileProposals[1]).toMatchObject({
      itemType: 3,
      name: '氨氯地平',
      detail: { dose: '5mg', frequency: '每日一次' },
    });
  });

  it('档案中已有的过敏史/用药不重复提议', () => {
    const result = parseChatToolCalls(
      [
        call(PROFILE_PROPOSAL_TOOL, { item_type: 1, name: '青霉素' }),
        call(PROFILE_PROPOSAL_TOOL, { item_type: 3, name: '二甲双胍' }),
      ],
      [{ type: 1, name: ' 青霉素 ' }],
    );

    expect(result.profileProposals).toHaveLength(1);
    expect(result.profileProposals[0].name).toBe('二甲双胍');
  });

  it('parseStoredMeta 容错解析并保留已确认/已忽略状态', () => {
    expect(parseStoredMeta(null)).toEqual({});
    expect(parseStoredMeta('oops')).toEqual({});
    expect(parseStoredMeta({ quickRecordCards: [{ bad: true }] })).toEqual({});

    const meta = parseStoredMeta({
      quickRecordCards: [
        {
          id: 'qrc_1',
          recordType: 4,
          dailyKind: 'glu',
          title: '记录一次血糖',
          items: [{ code: 'GLU', name: '空腹血糖', value: '6.1', unit: 'mmol/L' }],
        },
      ],
      profileProposals: [
        {
          id: 'prop_1',
          itemType: 1,
          name: '青霉素',
          status: 'confirmed',
          itemId: '88',
        },
        {
          id: 'prop_2',
          itemType: 3,
          name: '氨氯地平',
          status: 'dismissed',
        },
      ],
    });

    expect(meta.quickRecordCards?.[0].dailyKind).toBe('glu');
    expect(meta.profileProposals?.[0]).toMatchObject({
      status: 'confirmed',
      itemId: '88',
    });
    expect(meta.profileProposals?.[1].status).toBe('dismissed');
  });
});
