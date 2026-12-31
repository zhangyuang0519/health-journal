import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../application/auth_controller.dart';

/// 登录 / 注册页：手机号 + 短信验证码（验证码通过即注册）。
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  static final RegExp _phonePattern = RegExp(r'^1[3-9]\d{9}$');
  static final RegExp _codePattern = RegExp(r'^\d{6}$');

  final _formKey = GlobalKey<FormState>();
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();

  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;
  bool _sendingCode = false;
  bool _submitting = false;
  String? _devCode;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _phoneController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  Future<void> _sendCode() async {
    if (_sendingCode || _cooldownSeconds > 0) {
      return;
    }
    final phone = _phoneController.text.trim();
    if (!_phonePattern.hasMatch(phone)) {
      _showMessage('请输入正确的 11 位手机号');
      return;
    }

    setState(() => _sendingCode = true);
    try {
      final result =
          await ref.read(authControllerProvider.notifier).sendSmsCode(phone);
      if (!mounted) {
        return;
      }
      setState(() {
        _sendingCode = false;
        _devCode = result.devCode;
        _cooldownSeconds = result.cooldownSeconds;
      });
      _startCooldown();
      _showMessage('验证码已发送');
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _sendingCode = false);
      }
      _showMessage(error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _sendingCode = false);
      }
      _showMessage('发送失败，请稍后重试');
    }
  }

  Future<void> _login() async {
    if (_submitting) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);
    try {
      await ref.read(authControllerProvider.notifier).verifySmsCode(
            phone: _phoneController.text.trim(),
            code: _codeController.text.trim(),
          );
      // 登录成功后由路由根据 AuthState 自动跳转到 /consent 或 /
    } on ApiException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('登录失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final canSendCode = !_sendingCode && _cooldownSeconds == 0;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.health_and_safety_outlined,
                      size: 64,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '健康纪',
                      textAlign: TextAlign.center,
                      style: textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '家庭健康记录 · AI 健康助手',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 32),
                    TextFormField(
                      key: const Key('login_phone_field'),
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      maxLength: 11,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: '手机号',
                        prefixText: '+86 ',
                        counterText: '',
                      ),
                      validator: (value) =>
                          _phonePattern.hasMatch(value?.trim() ?? '')
                              ? null
                              : '请输入正确的 11 位手机号',
                    ),
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: const Key('login_code_field'),
                            controller: _codeController,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: const InputDecoration(
                              labelText: '验证码',
                              counterText: '',
                            ),
                            validator: (value) =>
                                _codePattern.hasMatch(value?.trim() ?? '')
                                    ? null
                                    : '请输入 6 位数字验证码',
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          height: 56,
                          child: OutlinedButton(
                            key: const Key('login_send_code_button'),
                            onPressed: canSendCode ? _sendCode : null,
                            child: _sendingCode
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    _cooldownSeconds > 0
                                        ? '${_cooldownSeconds}s 后重发'
                                        : '获取验证码',
                                  ),
                          ),
                        ),
                      ],
                    ),
                    if (_devCode != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        '开发环境验证码：$_devCode（仅本地调试显示）',
                        key: const Key('login_dev_code_hint'),
                        style: textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.tertiary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const Key('login_submit_button'),
                      onPressed: _submitting ? null : _login,
                      child: _submitting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('登录 / 注册'),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '未注册的手机号验证通过后将自动注册',
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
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
