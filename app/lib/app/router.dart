import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/application/auth_controller.dart';
import '../features/auth/presentation/consent_page.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/chat/presentation/chat_page.dart';
import '../features/family/presentation/family_page.dart';
import '../features/home/presentation/home_page.dart';
import '../features/home/presentation/splash_page.dart';
import '../features/members/presentation/health_item_edit_page.dart';
import '../features/members/presentation/member_edit_page.dart';
import '../features/members/presentation/member_profile_page.dart';
import '../features/members/presentation/members_page.dart';
import '../features/records/domain/record.dart';
import '../features/records/domain/record_prefill.dart';
import '../features/records/presentation/ocr_confirm_page.dart';
import '../features/records/presentation/ocr_upload_page.dart';
import '../features/records/presentation/record_form_page.dart';
import '../features/records/presentation/records_page.dart';
import '../features/records/presentation/trend_chart_page.dart';
import '../features/records/presentation/trend_metrics_page.dart';

class _RouterNotifier extends ChangeNotifier {
  _RouterNotifier(Ref ref) {
    ref.listen<AuthState>(authControllerProvider, (_, _) {
      notifyListeners();
    });
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final notifier = _RouterNotifier(ref);
  ref.onDispose(notifier.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: notifier,
    routes: [
      GoRoute(path: '/', builder: (context, state) => const HomePage()),
      GoRoute(path: '/splash', builder: (context, state) => const SplashPage()),
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      GoRoute(
        path: '/consent',
        builder: (context, state) => const ConsentPage(),
      ),
      GoRoute(path: '/chat', builder: (context, state) => const ChatPage()),
      GoRoute(path: '/family', builder: (context, state) => const FamilyPage()),
      GoRoute(path: '/records', builder: (context, state) => const RecordsPage()),
      GoRoute(
        path: '/records/ocr',
        builder: (context, state) => const OcrUploadPage(),
      ),
      GoRoute(
        path: '/records/ocr/confirm',
        builder: (context, state) => OcrConfirmPage(
          taskId: state.uri.queryParameters['taskId'] ?? '',
        ),
      ),
      GoRoute(
        path: '/records/new',
        builder: (context, state) => NewRecordPage(
          type: int.tryParse(state.uri.queryParameters['type'] ?? '') ??
              RecordTypes.checkup,
          prefill: state.extra is RecordPrefill
              ? state.extra as RecordPrefill
              : null,
        ),
      ),
      GoRoute(
        path: '/records/trend',
        builder: (context, state) => const TrendMetricsPage(),
      ),
      GoRoute(
        path: '/records/trend/:code',
        builder: (context, state) => TrendChartPage(
          code: Uri.decodeComponent(state.pathParameters['code'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/records/:id/edit',
        builder: (context, state) => EditRecordPage(
          recordId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(path: '/members', builder: (context, state) => const MembersPage()),
      GoRoute(
        path: '/members/new',
        builder: (context, state) => const MemberEditPage(),
      ),
      GoRoute(
        path: '/members/:id/edit',
        builder: (context, state) => MemberEditPage(
          memberId: state.pathParameters['id'],
        ),
      ),
      GoRoute(
        path: '/members/:id/profile',
        builder: (context, state) => MemberProfilePage(
          memberId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/members/:id/health-items/new',
        builder: (context, state) => HealthItemEditPage(
          memberId: state.pathParameters['id']!,
          initialType: int.tryParse(state.uri.queryParameters['type'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/members/:id/health-items/:itemId/edit',
        builder: (context, state) => HealthItemEditPage(
          memberId: state.pathParameters['id']!,
          itemId: state.pathParameters['itemId'],
        ),
      ),
    ],
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final location = state.matchedLocation;

      if (auth.status == AuthStatus.unknown) {
        return location == '/splash' ? null : '/splash';
      }
      if (auth.status == AuthStatus.unauthenticated) {
        return location == '/login' ? null : '/login';
      }
      if (auth.needsConsent) {
        return location == '/consent' ? null : '/consent';
      }
      if (location == '/login' ||
          location == '/consent' ||
          location == '/splash') {
        return '/';
      }
      return null;
    },
  );
});
