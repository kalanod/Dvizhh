import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'event_card.dart';

class EventHeroCover extends StatelessWidget {
  const EventHeroCover({
    super.key,
    this.coverUrl,
    this.localBytes,
    this.actions = const [],
  });

  final String? coverUrl;
  final Uint8List? localBytes;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.surfaceContainer, colors.primaryContainer],
        ),
      ),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface.withValues(alpha: .64),
            shape: BoxShape.circle,
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Icon(
              Icons.local_activity_outlined,
              size: 32,
              color: colors.primary,
            ),
          ),
        ),
      ),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 248),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final image = switch ((localBytes, coverUrl)) {
              (final bytes?, _) => Image.memory(
                bytes,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => placeholder,
              ),
              (_, final url?) => EventCover(
                url: url,
                height: constraints.maxHeight,
                placeholder: placeholder,
              ),
              _ => placeholder,
            };
            return Stack(
              fit: StackFit.expand,
              children: [
                image,
                if (actions.isNotEmpty)
                  PositionedDirectional(
                    top: 10,
                    end: 10,
                    child: IconButtonTheme(
                      data: IconButtonThemeData(
                        style: IconButton.styleFrom(
                          backgroundColor: colors.surface,
                          foregroundColor: colors.onSurface,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: actions,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
