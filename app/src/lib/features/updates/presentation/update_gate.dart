import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'update_controller.dart';

class UpdateGate extends ConsumerStatefulWidget {
  const UpdateGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends ConsumerState<UpdateGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(updateControllerProvider)?.resume();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(updateControllerProvider);
    if (controller == null) return widget.child;
    return ListenableBuilder(
      listenable: controller,
      child: widget.child,
      builder: (context, child) {
        final active = controller.visible;
        final canDismiss = !controller.mandatory && !controller.busy;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: active,
              child: ExcludeSemantics(excluding: active, child: child!),
            ),
            if (active) ...[
              ModalBarrier(
                color: Colors.black54,
                dismissible: canDismiss,
                onDismiss: controller.dismiss,
                semanticsLabel: canDismiss ? 'Позже' : null,
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Material(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(28),
                        clipBehavior: Clip.antiAlias,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(22),
                          child: _UpdatePrompt(controller),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _UpdatePrompt extends StatelessWidget {
  const _UpdatePrompt(this.controller);

  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final update = controller.release;
    final stage = controller.stage;
    final percent = (controller.progress * 100).floor();
    final message = switch (stage) {
      UpdateStage.error => 'Не удалось скачать или проверить обновление. Проверьте подключение и свободное место.',
      UpdateStage.permission => 'Разрешите установку из этого источника в настройках Android и нажмите «Установить».',
      UpdateStage.started => 'Подтвердите обновление в окне Android. Если окно закрыто, откройте его снова.',
      _ when update == null => controller.checking ? 'Проверяем версию…' : 'Эта версия больше не поддерживается. Не удалось получить обновление.',
      _ => null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Center(
          child: CircleAvatar(
            radius: 26,
            backgroundColor: theme.colorScheme.primaryContainer,
            foregroundColor: theme.colorScheme.onPrimaryContainer,
            child: const Icon(Icons.system_update_rounded, size: 28),
          ),
        ),
        Text(
          controller.mandatory ? 'Обновите Движж' : 'Доступно обновление',
          style: theme.textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        if (update != null) ...[
          Text(
            '${controller.installed.version}  →  ${update.version}',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
            ),
            textAlign: TextAlign.center,
          ),
          if (controller.mandatory)
            const Text('Для продолжения нужна новая версия приложения.'),
          for (final note in update.notes) Text('•  $note'),
        ],
        if (message != null) Text(message),
        if (stage == UpdateStage.downloading)
          LinearProgressIndicator(
            value: controller.progress,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
        FilledButton(
          onPressed: controller.busy || controller.checking
              ? null
              : update == null
              ? controller.check
              : controller.install,
          child: Text(switch (stage) {
            UpdateStage.downloading => 'Загрузка · $percent%',
            UpdateStage.verifying => 'Проверяем файл…',
            UpdateStage.permission || UpdateStage.started => 'Установить',
            _ when update == null || stage == UpdateStage.error => 'Повторить',
            _ => 'Обновить · ${(update.size / 1048576).ceil()} МБ',
          }),
        ),
        if (!controller.mandatory && !controller.busy)
          Wrap(
            alignment: WrapAlignment.spaceEvenly,
            children: [
              TextButton(
                onPressed: controller.dismiss,
                child: const Text('Позже'),
              ),
              TextButton(
                onPressed: controller.skip,
                child: const Text('Пропустить версию'),
              ),
            ],
          ),
      ],
    );
  }
}
