import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_providers.dart';
import '../../../design_system/app_date.dart';
import '../../../design_system/async_content.dart';
import '../../../design_system/tab_swipe.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../auth/presentation/session_provider.dart';
import '../../events/presentation/event_card.dart';
import '../../events/presentation/event_time.dart';
import '../data/api_calendar_repository.dart';
import '../domain/calendar_repository.dart';

final calendarRepositoryProvider = Provider<CalendarRepository>((ref) {
  return ApiCalendarRepository(ref.watch(apiClientProvider));
});

final calendarProvider = FutureProvider.autoDispose.family((
  ref,
  String userId,
) {
  return ref.watch(calendarRepositoryProvider).list(userId);
});

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime _day = DateUtils.dateOnly(DateTime.now());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Календарь')),
    body: AsyncContent(
      value: ref.watch(sessionProvider),
      retry: () => ref.invalidate(sessionProvider),
      builder: (account) {
        if (account == null) {
          return const LoginPrompt(
            message: 'Войдите, чтобы увидеть календарь участия.',
          );
        }
        final provider = calendarProvider(account.id);
        return AsyncContent(
          value: ref.watch(provider),
          retry: () => ref.invalidate(provider),
          builder: (events) {
            final forDay = events.where((event) {
              final first = eventLocalTime(event.startsAt, event.timezone);
              final last = event.endsAt == null
                  ? first
                  : eventLocalTime(
                      event.endsAt!.subtract(const Duration(microseconds: 1)),
                      event.timezone,
                    );
              return !_day.isBefore(
                    DateTime(first.year, first.month, first.day),
                  ) &&
                  !_day.isAfter(DateTime(last.year, last.month, last.day));
            }).toList();
            return RefreshIndicator(
              onRefresh: () => ref
                  .refresh(provider.future)
                  .then<void>((_) {}, onError: (Object _) {}),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                children: [
                  TabSwipeBoundary(
                    child: CalendarDatePicker(
                      initialDate: _day,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      onDateChanged: (value) => setState(() => _day = value),
                    ),
                  ),
                  Text(
                    appReadableDate(context, _day),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (forDay.isEmpty) const Text('На этот день событий нет.'),
                  for (final event in forDay) EventCard(event: event),
                ],
              ),
            );
          },
        );
      },
    ),
  );
}
