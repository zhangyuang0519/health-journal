import 'package:material_ui/material_ui.dart';

import '../domain/record.dart';
import '../domain/record_item_draft.dart';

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

/// 「编辑指标」对话框返回值
class RecordItemEditResult {
  const RecordItemEditResult({
    required this.name,
    required this.unit,
    this.refMin,
    this.refMax,
    required this.refText,
  });

  final String name;
  final String unit;
  final double? refMin;
  final double? refMax;
  final String refText;
}

/// 弹出「编辑指标」对话框（改名称/单位/参考范围），取消返回 null。
class RecordItemEditDialog extends StatefulWidget {
  const RecordItemEditDialog({super.key, required this.draft});

  final RecordItemDraft draft;

  @override
  State<RecordItemEditDialog> createState() => _RecordItemEditDialogState();
}

class _RecordItemEditDialogState extends State<RecordItemEditDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _unitController;
  late final TextEditingController _minController;
  late final TextEditingController _maxController;
  late final TextEditingController _textController;

  String? _nameError;
  String? _minError;
  String? _maxError;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    final refs = draft.effectiveReference;
    _nameController = TextEditingController(text: draft.name);
    _unitController = TextEditingController(text: draft.unit ?? '');
    _minController = TextEditingController(
      text: refs.min == null ? '' : formatNumber(refs.min!),
    );
    _maxController = TextEditingController(
      text: refs.max == null ? '' : formatNumber(refs.max!),
    );
    _textController = TextEditingController(text: refs.text ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _unitController.dispose();
    _minController.dispose();
    _maxController.dispose();
    _textController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    final unit = _unitController.text.trim();
    final minText = _minController.text.trim();
    final maxText = _maxController.text.trim();
    final refText = _textController.text.trim();
    final min = minText.isEmpty ? null : double.tryParse(minText);
    final max = maxText.isEmpty ? null : double.tryParse(maxText);
    setState(() {
      _nameError = name.isEmpty ? '请输入指标名称' : null;
      _minError = (minText.isNotEmpty && min == null) ? '请输入数字' : null;
      _maxError = (maxText.isNotEmpty && max == null) ? '请输入数字' : null;
    });
    if (_nameError != null || _minError != null || _maxError != null) {
      return;
    }
    Navigator.of(context).pop(
      RecordItemEditResult(
        name: name,
        unit: unit,
        refMin: min,
        refMax: max,
        refText: refText,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('编辑指标'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('checkup_item_edit_name'),
              controller: _nameController,
              maxLength: 128,
              decoration: InputDecoration(
                labelText: '指标名称',
                counterText: '',
                errorText: _nameError,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('checkup_item_edit_unit'),
              controller: _unitController,
              maxLength: 32,
              decoration: const InputDecoration(
                labelText: '单位（选填）',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('checkup_item_edit_ref_min'),
              controller: _minController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: '参考范围下限（选填）',
                helperText: '按报告印刷值填写，留空则使用词典默认范围',
                errorText: _minError,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('checkup_item_edit_ref_max'),
              controller: _maxController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: '参考范围上限（选填）',
                errorText: _maxError,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('checkup_item_edit_ref_text'),
              controller: _textController,
              maxLength: 128,
              decoration: const InputDecoration(
                labelText: '参考范围说明（选填）',
                hintText: '例如：阴性、9–50',
                counterText: '',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('checkup_item_edit_save_button'),
          onPressed: _submit,
          child: const Text('确定'),
        ),
      ],
    );
  }
}
