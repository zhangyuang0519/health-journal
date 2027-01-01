import 'package:material_ui/material_ui.dart';

import '../domain/record.dart';

/// 指标项异常标记（↑ 偏高 / ↓ 偏低 / 正常 / 异常）。
/// 颜色不作为唯一信息载体：箭头 + 文字同时展示。
class RecordFlagChip extends StatelessWidget {
  const RecordFlagChip({super.key, required this.flag});

  final int? flag;

  @override
  Widget build(BuildContext context) {
    if (flag == null) return const SizedBox.shrink();
    final String label;
    final Color color;
    switch (flag) {
      case RecordFlags.high:
        label = '↑ 偏高';
        color = const Color(0xFFC62828);
      case RecordFlags.low:
        label = '↓ 偏低';
        color = const Color(0xFF1565C0);
      case RecordFlags.abnormal:
        label = '异常';
        color = const Color(0xFFEF6C00);
      case RecordFlags.normal:
        label = '正常';
        color = const Color(0xFF2E7D32);
      default:
        return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
