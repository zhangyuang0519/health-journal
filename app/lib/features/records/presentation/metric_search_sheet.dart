import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../data/metrics_repository.dart';
import '../domain/metric.dart';

/// 弹出标准指标搜索面板。
/// 返回 [Metric]（选中标准指标）或 [String]（手动填写的自定义指标名称）；取消返回 null。
Future<Object?> showMetricSearchSheet(BuildContext context) {
  return showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const MetricSearchSheet(),
  );
}

class MetricSearchSheet extends ConsumerStatefulWidget {
  const MetricSearchSheet({super.key});

  @override
  ConsumerState<MetricSearchSheet> createState() => _MetricSearchSheetState();
}

class _MetricSearchSheetState extends ConsumerState<MetricSearchSheet> {
  final _queryController = TextEditingController();
  Timer? _debounce;
  List<Metric> _results = const [];
  bool _loading = false;
  bool _searched = false;
  String? _error;
  int _requestSeq = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_search(''));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _queryController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      unawaited(_search(value));
    });
  }

  Future<void> _search(String query) async {
    final seq = ++_requestSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results =
          await ref.read(metricsRepositoryProvider).searchMetrics(query);
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _results = results;
        _loading = false;
        _searched = true;
      });
    } on ApiException catch (error) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _loading = false;
        _searched = true;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _loading = false;
        _searched = true;
        _error = '搜索指标失败，请稍后重试';
      });
    }
  }

  Future<void> _addCustom() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _CustomNameDialog(),
    );
    if (!mounted || name == null || name.isEmpty) return;
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = MediaQuery.of(context).size.height * 0.72;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SizedBox(
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('选择标准指标', style: theme.textTheme.titleMedium),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  key: const Key('metric_search_field'),
                  controller: _queryController,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: '搜索指标名称、别名或编码',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: _onQueryChanged,
                  onSubmitted: (value) {
                    _debounce?.cancel();
                    unawaited(_search(value));
                  },
                ),
              ),
              const SizedBox(height: 8),
              Expanded(child: _buildBody(theme)),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: OutlinedButton.icon(
                  key: const Key('metric_search_custom_button'),
                  onPressed: _addCustom,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('搜不到？手动填写指标名称'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading && _results.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('metric_search_retry_button'),
                onPressed: () => unawaited(_search(_queryController.text)),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _searched ? '没有找到匹配的指标，可手动填写名称' : '输入关键词开始搜索',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: _results.length,
      itemBuilder: (context, index) {
        final metric = _results[index];
        final subtitleParts = [
          if (metric.category != null && metric.category!.isNotEmpty)
            metric.category!,
          if (metric.defaultUnit != null && metric.defaultUnit!.isNotEmpty)
            metric.defaultUnit!,
        ];
        return ListTile(
          key: Key('metric_option_${metric.code}'),
          title: Text(metric.name),
          subtitle: subtitleParts.isEmpty ? null : Text(subtitleParts.join(' · ')),
          trailing: const Icon(Icons.add_circle_outline),
          onTap: () => Navigator.of(context).pop(metric),
        );
      },
    );
  }
}

class _CustomNameDialog extends StatefulWidget {
  const _CustomNameDialog();

  @override
  State<_CustomNameDialog> createState() => _CustomNameDialogState();
}

class _CustomNameDialogState extends State<_CustomNameDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入指标名称');
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('手动填写指标名称'),
      content: TextField(
        key: const Key('metric_custom_name_field'),
        controller: _controller,
        autofocus: true,
        maxLength: 128,
        decoration: InputDecoration(
          labelText: '指标名称',
          hintText: '例如：某新型检查项目',
          counterText: '',
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _confirm(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('metric_custom_name_confirm_button'),
          onPressed: _confirm,
          child: const Text('确定'),
        ),
      ],
    );
  }
}
