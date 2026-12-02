import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/device_location.dart';
import '../../../design_system/async_content.dart';
import '../domain/event_repository.dart';
import 'discovery_options.dart';
import 'event_filters_sheet.dart';
import 'event_map.dart';

class DiscoveryScreen extends ConsumerWidget {
  const DiscoveryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(discoveryOptionsProvider.notifier);
    final theme = Theme.of(context);
    return Scaffold(
      body: EventMap(
        toolbar: Material(
          elevation: 3,
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(26),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Афиша',
                      style: theme.textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Уведомления',
                  onPressed: () => context.pushNamed('inbox'),
                  icon: const Icon(Icons.notifications_none),
                ),
                IconButton(
                  tooltip: 'Поиск и фильтры',
                  onPressed: () async {
                    final query = await showModalBottomSheet<EventQuery>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => EventFiltersSheet(
                        initial: ref.read(discoveryOptionsProvider).query,
                      ),
                    );
                    if (context.mounted && query != null) {
                      settings.setQuery(query);
                    }
                  },
                  icon: const Icon(Icons.tune),
                ),
                IconButton(
                  tooltip: 'Рядом со мной',
                  onPressed: () async {
                    try {
                      final point = await currentLocation();
                      if (context.mounted) settings.setOrigin(point);
                    } catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(errorMessage(error))),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.my_location),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
