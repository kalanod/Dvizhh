import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/network/api_client.dart';
import 'tab_swipe.dart';

String errorMessage(Object error) => switch (error) {
  ApiFailure(:final message) => message,
  FormatException(:final message) => message,
  _ => 'Не удалось загрузить данные. Попробуйте ещё раз.',
};

class AsyncContent<T> extends StatelessWidget {
  const AsyncContent({
    super.key,
    required this.value,
    required this.retry,
    required this.builder,
  });

  final AsyncValue<T> value;
  final VoidCallback retry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) => value.when(
    data: builder,
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (error, stack) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(errorMessage(error), textAlign: TextAlign.center),
            TabSwipeBoundary(
              child: TextButton(
                onPressed: retry,
                child: const Text('Повторить'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
