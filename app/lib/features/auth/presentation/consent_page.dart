import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/auth_controller.dart';

/// 首次登录的两层同意弹窗（不可跳过）：
/// 1. 隐私政策 / 用户协议同意
/// 2. 敏感健康信息单独同意（PIPL 要求）
class ConsentPage extends ConsumerStatefulWidget {
  const ConsentPage({super.key});

  @override
  ConsumerState<ConsentPage> createState() => _ConsentPageState();
}

class _ConsentPageState extends ConsumerState<ConsentPage> {
  bool _agreedPrivacy = false;
  bool _agreedSensitive = false;
  bool _submitting = false;

  Future<void> _accept() async {
    if (!_agreedPrivacy || !_agreedSensitive || _submitting) {
      return;
    }
    setState(() => _submitting = true);
    try {
      await ref.read(authControllerProvider.notifier).acceptConsents();
      // 同意完成后由路由自动进入首页
    } catch (_) {
      if (mounted) {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('保存同意状态失败，请重试')),
        );
      }
    }
  }

  Future<void> _decline() async {
    await ref.read(authControllerProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final canAccept = _agreedPrivacy && _agreedSensitive && !_submitting;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('隐私保护提示', style: textTheme.headlineSmall),
                    const SizedBox(height: 12),
                    Text(
                      '开始使用前，请先阅读并同意以下内容：',
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: CheckboxListTile(
                        key: const Key('consent_privacy_checkbox'),
                        value: _agreedPrivacy,
                        onChanged: (value) =>
                            setState(() => _agreedPrivacy = value ?? false),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text('我已阅读并同意《用户协议》和《隐私政策》'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('敏感健康信息单独同意',
                                style: textTheme.titleMedium),
                            const SizedBox(height: 8),
                            Text(
                              '我们会处理您的健康记录、体检报告、用药与病史等敏感个人信息，仅用于建立家庭健康档案、为您提供健康参考和 AI 健康助手回答。信息在账号存续期间保存，注销后 15 天内删除或匿名化。不同意将无法使用健康记录与 AI 健康助手功能。',
                              style: textTheme.bodyMedium,
                            ),
                            CheckboxListTile(
                              key: const Key('consent_sensitive_checkbox'),
                              contentPadding: EdgeInsets.zero,
                              value: _agreedSensitive,
                              onChanged: (value) => setState(
                                  () => _agreedSensitive = value ?? false),
                              controlAffinity: ListTileControlAffinity.leading,
                              title: const Text('我单独同意处理我的敏感健康信息'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const Key('consent_accept_button'),
                      onPressed: canAccept ? _accept : null,
                      child: _submitting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('同意并继续'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      key: const Key('consent_decline_button'),
                      onPressed: _submitting ? null : _decline,
                      child: const Text('暂不同意，退出登录'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
