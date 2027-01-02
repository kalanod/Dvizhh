import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../design_system/floating_list_panel.dart';
import '../features/auth/presentation/auth_screen.dart';
import '../features/auth/presentation/session_provider.dart';
import '../features/calendar/presentation/calendar_screen.dart';
import '../features/events/domain/event.dart';
import '../features/events/presentation/discovery_screen.dart';
import '../features/events/presentation/event_detail_screen.dart';
import '../features/events/presentation/event_editor_screen.dart';
import '../features/events/presentation/event_participants.dart';
import '../features/gallery/presentation/gallery_screen.dart';
import '../features/my_events/presentation/my_events_screen.dart';
import '../features/notifications/presentation/inbox_screen.dart';
import '../features/notifications/presentation/send_invites_screen.dart';
import '../features/profile/presentation/friends_screen.dart';
import '../features/profile/presentation/profile_edit_screen.dart';
import '../features/profile/presentation/profile_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import 'tab_branch_transition.dart';
import 'tab_scaffold.dart';

const _homeRoute = '/';

final appRouterProvider = Provider<GoRouter>((ref) {
  final discoveryPanel = FloatingListPanelController();
  ref.onDispose(discoveryPanel.dispose);
  String? pendingLocation;
  final router = GoRouter(
    redirect: (context, state) {
      final signedIn = ref.read(sessionProvider).asData?.value != null;
      final auth = state.uri.path == '/login' || state.uri.path == '/register';
      if (signedIn) return auth ? _homeRoute : null;
      if (auth) return null;
      if (state.uri.path != _homeRoute &&
          state.uri.path.startsWith('/') &&
          !state.uri.hasAuthority) {
        pendingLocation = state.uri.toString();
      }
      return '/login';
    },
    routes: [
      GoRoute(
        name: 'inbox',
        path: '/notifications',
        builder: (context, state) => const InboxScreen(),
      ),
      GoRoute(
        name: 'settings',
        path: '/profile/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        name: 'friends',
        path: '/profile/friends',
        builder: (context, state) => const FriendsScreen(),
      ),
      GoRoute(
        name: 'editProfile',
        path: '/profile/edit',
        builder: (context, state) => const ProfileEditScreen(),
      ),
      GoRoute(
        name: 'userProfile',
        path: '/users/:id',
        builder: (context, state) =>
            ProfileScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        name: 'sendInvites',
        path: '/events/:id/invitations',
        builder: (context, state) =>
            SendInvitesScreen(id: state.pathParameters['id']!),
      ),
      StatefulShellRoute(
        builder: (context, state, shell) => TabScaffold(
          shell: shell,
          discoveryPanel: discoveryPanel,
          destinations: const [
            (icon: Icons.explore_outlined, label: 'Афиша'),
            (icon: Icons.calendar_today_outlined, label: 'Календарь'),
            (icon: Icons.bookmark_border, label: 'Мои события'),
            (icon: Icons.person_outline, label: 'Профиль'),
          ],
        ),
        navigatorContainerBuilder: (context, shell, children) =>
            TabBranchTransition(
              index: shell.currentIndex,
              branches: [
                children.first,
                for (final branch in children.skip(1))
                  SafeArea(
                    top: false,
                    left: false,
                    right: false,
                    child: branch,
                  ),
              ],
            ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: _homeRoute,
                builder: (context, state) =>
                    DiscoveryScreen(panel: discoveryPanel),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/calendar',
                builder: (context, state) => const CalendarScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/my',
                builder: (context, state) => const MyEventsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        name: 'createEvent',
        path: '/events/new',
        builder: (context, state) => EventEditorScreen(
          initialPlace: _placeFromQuery(state.uri.queryParameters),
        ),
      ),
      GoRoute(
        name: 'event',
        path: '/events/:id',
        builder: (context, state) =>
            EventDetailScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        name: 'editEvent',
        path: '/events/:id/edit',
        builder: (context, state) =>
            EventEditorScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        name: 'eventGallery',
        path: '/events/:id/gallery',
        builder: (context, state) =>
            GalleryScreen(eventId: state.pathParameters['id']!),
      ),
      GoRoute(
        name: 'eventParticipants',
        path: '/events/:id/participants',
        builder: (context, state) =>
            EventParticipantsScreen(id: state.pathParameters['id']!),
      ),
      GoRoute(
        name: 'login',
        path: '/login',
        builder: (context, state) => const AuthScreen(),
      ),
      GoRoute(
        name: 'register',
        path: '/register',
        builder: (context, state) => const AuthScreen(register: true),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(title: const Text('Страница не найдена')),
      body: Center(
        child: FilledButton(
          onPressed: () => context.go(_homeRoute),
          child: const Text('На главную'),
        ),
      ),
    ),
  );
  ref.listen(sessionProvider, (previous, next) {
    final wasSignedIn = previous?.asData?.value != null;
    final signedIn = next.asData?.value != null;
    if (wasSignedIn == signedIn) return;
    final destination = pendingLocation;
    pendingLocation = null;
    // Replace the entire stack on login, revocation and logout.
    router.go(signedIn ? destination ?? _homeRoute : '/login');
  });
  ref.onDispose(router.dispose);
  return router;
});

EventPlace? _placeFromQuery(Map<String, String> query) {
  final latitude = double.tryParse(query['lat'] ?? '');
  final longitude = double.tryParse(query['lng'] ?? '');
  if (latitude == null ||
      !latitude.isFinite ||
      latitude.abs() > 90 ||
      longitude == null ||
      !longitude.isFinite ||
      longitude.abs() > 180) {
    return null;
  }
  return EventPlace(latitude: latitude, longitude: longitude);
}
