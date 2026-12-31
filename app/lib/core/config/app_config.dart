import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 应用级配置。
///
/// 本地调试：
/// - Android 模拟器：默认 `http://10.0.2.2:3000` 指向宿主机后端
/// - Android 真机：启动时传 `--dart-define=API_BASE_URL=http://<电脑局域网IP>:3000`
const String kApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:3000',
);

class AppConfig {
  const AppConfig({required this.apiBaseUrl});

  final String apiBaseUrl;
}

final appConfigProvider = Provider<AppConfig>(
  (ref) => const AppConfig(apiBaseUrl: kApiBaseUrl),
);
