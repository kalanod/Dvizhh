import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_providers.dart';
import '../domain/profile.dart';

class ProfileAvatar extends ConsumerWidget {
  const ProfileAvatar({super.key, required this.profile, required this.size});
  final double size;

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = profile.displayName.trim();
    final initials = (name.isEmpty ? profile.username : name)
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => word.characters.first)
        .join()
        .toUpperCase();
    final url = profile.avatarUrl;
    final bytes = url == null
        ? null
        : ref.watch(apiImageProvider(url)).asData?.value;
    final fallback = Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          initials,
          style:
              (size >= 64
                      ? theme.textTheme.headlineMedium
                      : theme.textTheme.titleSmall)
                  ?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
        ),
      ),
    );
    return ExcludeSemantics(
      child: ClipOval(
        child: ColoredBox(
          color: colors.primaryContainer,
          child: SizedBox.square(
            dimension: size,
            child: bytes == null
                ? fallback
                : Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                        .ceil(),
                    errorBuilder: (_, _, _) => fallback,
                  ),
          ),
        ),
      ),
    );
  }
}
