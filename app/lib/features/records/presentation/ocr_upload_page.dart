import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/current_member/current_member_provider.dart';
import '../../../core/network/api_exception.dart';
import '../data/ocr_media_picker.dart';
import '../data/ocr_repository.dart';
import '../domain/ocr_task.dart';

/// 拍照 / 从相册或手机本地文件上传，创建识别任务。
class OcrUploadPage extends ConsumerStatefulWidget {
  const OcrUploadPage({super.key});

  @override
  ConsumerState<OcrUploadPage> createState() => _OcrUploadPageState();
}

class _OcrUploadPageState extends ConsumerState<OcrUploadPage> {
  int _recordType = OcrRecordTypes.checkup;
  bool _busy = false;
  double? _progress;
  String _stage = '';

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickAndUpload(String source) async {
    if (_busy) return;
    final current = ref.read(currentMemberProvider);
    if (current == null) {
      _showMessage('请先选择或添加健康成员');
      return;
    }

    final picker = ref.read(ocrMediaPickerProvider);
    PickedOcrFile? picked;
    try {
      switch (source) {
        case 'camera':
          picked = await picker.pickImage(fromCamera: true);
        case 'gallery':
          picked = await picker.pickImage(fromCamera: false);
        default:
          picked = await picker.pickDocument();
      }
    } catch (_) {
      _showMessage('无法打开选择器，请检查应用权限后重试');
      return;
    }
    if (!mounted || picked == null) return;
    if (picked.bytes.isEmpty) {
      _showMessage('文件内容为空，请重新选择');
      return;
    }
    if (picked.bytes.length > ocrMaxUploadBytes) {
      _showMessage('单个文件不能超过 10MB');
      return;
    }

    final repository = ref.read(ocrRepositoryProvider);
    setState(() {
      _busy = true;
      _progress = 0;
      _stage = '正在上传…';
    });
    try {
      final ticket = await repository.requestUploadTicket(
        current.id,
        fileName: picked.fileName,
        mime: picked.mime,
        sizeBytes: picked.bytes.length,
      );
      await repository.uploadToPresignedUrl(
        ticket.uploadUrl,
        picked.bytes,
        mime: ticket.mime.isEmpty ? picked.mime : ticket.mime,
        onProgress: (sent, total) {
          if (!mounted) return;
          if (total > 0) {
            setState(() => _progress = (sent / total).clamp(0, 1));
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _stage = '正在确认上传…';
        _progress = null;
      });
      final uploaded = await repository.completeUpload(
        current.id,
        ticket.ossKey,
      );
      if (!mounted) return;
      setState(() => _stage = '正在创建识别任务…');
      final task = await repository.createTask(
        memberId: current.id,
        fileIds: [uploaded.id],
        recordType: _recordType,
      );
      if (!mounted) return;
      context.pushReplacement('/records/ocr/confirm?taskId=${task.id}');
    } on ApiException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('上传失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _stage = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('拍照 / 上传识别')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('识别内容', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final type in OcrRecordTypes.all)
                  ChoiceChip(
                    key: Key('ocr_type_$type'),
                    label: Text(OcrRecordTypes.label(type)),
                    selected: _recordType == type,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() => _recordType = type),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('选择上传方式', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const Key('ocr_take_photo_button'),
                      onPressed: _busy ? null : () => _pickAndUpload('camera'),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('拍照'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const Key('ocr_pick_gallery_button'),
                      onPressed: _busy ? null : () => _pickAndUpload('gallery'),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('从相册选图片'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const Key('ocr_pick_file_button'),
                      onPressed: _busy ? null : () => _pickAndUpload('file'),
                      icon: const Icon(Icons.upload_file_outlined),
                      label: const Text('选 PDF / Word 文件'),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '支持 JPG / PNG / WebP / HEIC 图片、PDF、Word（.docx / .doc），单个文件不超过 10MB。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_busy)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Column(
                  children: [
                    LinearProgressIndicator(value: _progress),
                    const SizedBox(height: 8),
                    Text(_stage.isEmpty ? '正在处理…' : _stage),
                    if (_progress != null)
                      Text(
                        '${(_progress! * 100).clamp(0, 100).toStringAsFixed(0)}%',
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            Text(
              '识别结果仅供参考，必须核对确认后才会写入健康记录。拍照清晰、完整的检验/体检表格识别效果更好；手写、严重模糊或被遮挡/裁切的图片，以及叙述性报告（如细胞学、基因检测）和合并单元格体检表，建议手动录入。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
