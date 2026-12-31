import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings/elder_mode_provider.dart';
import 'router.dart';
import 'theme.dart';

class HealthJournalApp extends ConsumerWidget {
  const HealthJournalApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final elderMode = ref.watch(elderModeProvider);

    return MaterialApp.router(
      title: '健康纪',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      routerConfig: router,
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        final textScaler = elderMode
            ? const TextScaler.linear(kElderTextScale)
            : mediaQuery.textScaler;
        return MediaQuery(
          data: mediaQuery.copyWith(textScaler: textScaler),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
