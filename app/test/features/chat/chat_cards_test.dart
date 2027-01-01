import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/features/chat/domain/chat_cards.dart';
import 'package:health_journal/features/chat/domain/chat_message.dart';
import 'package:health_journal/features/records/domain/record_prefill.dart';

void main() {
  group('ChatMessage 卡片与档案提议解析', () {
    test('解析快捷记录卡片与档案提议字段', () {
      final message = ChatMessage.fromJson({
        'id': '102',
        'role': 2,
        'content': '可以这样记录',
        'createdAt': '2027-01-01T00:00:00.000Z',
        'quickRecordCards': [
          {
            'id': 'qrc_1',
            'recordType': 4,
            'dailyKind': 'glu',
            'title': '记录一次血糖',
            'note': '空腹状态',
            'items': [
              {
                'code': 'GLU',
                'name': '空腹血糖',
                'value': '6.1',
                'unit': 'mmol/L',
              },
            ],
          },
          {'id': '', 'recordType': 1, 'items': []},
        ],
        'profileProposals': [
          {
            'id': 'prop_1',
            'itemType': 1,
            'name': '青霉素',
            'detail': {'reaction': '皮疹'},
            'status': 'pending',
          },
          {
            'id': 'prop_2',
            'itemType': 3,
            'name': '氨氯地平',
            'detail': {'dose': '5mg', 'frequency': '每日一次'},
            'status': 'confirmed',
            'itemId': '88',
          },
        ],
      });

      expect(message.quickRecordCards, hasLength(1));
      final card = message.quickRecordCards.single;
      expect(card.title, '记录一次血糖');
      expect(card.dailyKind, 'glu');
      expect(card.summary, '空腹血糖 6.1 mmol/L');
      expect(card.note, '空腹状态');

      expect(message.profileProposals, hasLength(2));
      expect(message.profileProposals[0].isPending, isTrue);
      expect(message.profileProposals[0].typeLabel, '过敏史');
      expect(message.profileProposals[0].detailSummary, '反应：皮疹');
      expect(message.profileProposals[1].isConfirmed, isTrue);
      expect(message.profileProposals[1].typeLabel, '长期用药');
      expect(message.profileProposals[1].detailSummary, '剂量：5mg；频次：每日一次');
      expect(message.profileProposals[1].itemId, '88');
    });

    test('缺少卡片字段时为空列表；非对象元素会被忽略', () {
      final message = ChatMessage.fromJson({
        'id': '1',
        'role': 2,
        'content': '普通回答',
        'quickRecordCards': ['bad', 3],
        'profileProposals': 'bad',
      });
      expect(message.quickRecordCards, isEmpty);
      expect(message.profileProposals, isEmpty);
    });
  });

  group('RecordPrefill.fromQuickRecordCard', () {
    test('日常测量按字段编码映射，缺编码时按类型/名称兜底', () {
      const bpCard = QuickRecordCard(
        id: 'qrc_bp',
        recordType: 4,
        dailyKind: 'bp',
        title: '记录一次血压',
        note: '安静休息后测量',
        items: [
          QuickRecordCardItem(
            code: 'SBP',
            name: '收缩压',
            value: '150',
            unit: 'mmHg',
          ),
          QuickRecordCardItem(
            code: 'DBP',
            name: '舒张压',
            value: '90',
            unit: 'mmHg',
          ),
        ],
      );
      final bp = RecordPrefill.fromQuickRecordCard(bpCard);
      expect(bp.dailyKind, 'bp');
      expect(bp.values, {'sbp': '150', 'dbp': '90'});
      expect(bp.note, '安静休息后测量');

      const gluCard = QuickRecordCard(
        id: 'qrc_glu',
        recordType: 4,
        dailyKind: 'glu',
        title: '记录血糖',
        items: [QuickRecordCardItem(name: '血糖', value: '6.1')],
      );
      final glu = RecordPrefill.fromQuickRecordCard(gluCard);
      expect(glu.dailyKind, 'glu');
      expect(glu.values, {'glu': '6.1'});

      const noCodeBp = QuickRecordCard(
        id: 'qrc_bp2',
        recordType: 4,
        dailyKind: 'bp',
        title: '记录血压',
        items: [
          QuickRecordCardItem(name: '舒张压', value: '85'),
          QuickRecordCardItem(name: '收缩压', value: '140'),
        ],
      );
      expect(RecordPrefill.fromQuickRecordCard(noCodeBp).values, {
        'dbp': '85',
        'sbp': '140',
      });
    });

    test('体检报告卡片映射为指标项列表', () {
      const card = QuickRecordCard(
        id: 'qrc_checkup',
        recordType: 1,
        title: '录入体检指标',
        note: '来自本次体检',
        items: [
          QuickRecordCardItem(name: '空腹血糖', value: '5.6', unit: 'mmol/L'),
          QuickRecordCardItem(name: '白细胞计数', value: '6.2', unit: '10^9/L'),
        ],
      );
      final prefill = RecordPrefill.fromQuickRecordCard(card);
      expect(prefill.dailyKind, isNull);
      expect(prefill.note, '来自本次体检');
      expect(prefill.items, hasLength(2));
      expect(prefill.items[0].name, '空腹血糖');
      expect(prefill.items[0].value, '5.6');
      expect(prefill.items[0].unit, 'mmol/L');
    });
  });
}
