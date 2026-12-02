import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/presentation/auth_screen.dart';
import '../features/calendar/presentation/calendar_screen.dart';
import '../features/events/presentation/discovery_screen.dart';
import '../features/events/presentation/event_detail_screen.dart';
import '../features/events/presentation/event_editor_screen.dart';
import '../features/events/presentation/event_organizer.dart';
import '../features/my_events/presentation/my_events_screen.dart';
import '../features/notifications/presentation/inbox_screen.dart';
import '../features/notifications/presentation/send_invites_screen.dart';
import '../features/profile/presentation/friends_screen.dart';
import '../features/profile/presentation/profile_edit_screen.dart';
import '../features/profile/presentation/profile_screen.dart';
import 'tab_scaffold.dart';

const _homeRoute = '/';

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      GoRoute(
        name: 'inbox',
        path: '/notifications',
        builder: (context, state) => const InboxScreen(),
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
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => TabScaffold(
          shell: shell,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              label: 'Афиша',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_today_outlined),
              label: 'Календарь',
            ),
            NavigationDestination(
              icon: Icon(Icons.bookmark_border),
              label: 'Мои события',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              label: 'Профиль',
            ),
          ],
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: _homeRoute,
                builder: (context, state) => const DiscoveryScreen(),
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
        builder: (context, state) => const EventEditorScreen(),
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
        name: 'eventRequests',
        path: '/events/:id/requests',
        builder: (context, state) =>
            EventRequestsScreen(id: state.pathParameters['id']!),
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
  ref.onDispose(router.dispose);
  return router;
});
