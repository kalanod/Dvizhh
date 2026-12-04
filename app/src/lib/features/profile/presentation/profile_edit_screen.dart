import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/media/media_upload.dart';
import '../../../design_system/app_field_frame.dart';
import '../../../design_system/app_text_field.dart';
import '../../../design_system/async_content.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../auth/presentation/session_provider.dart';
import '../domain/profile.dart';
import 'profile_screen.dart';

class ProfileEditScreen extends ConsumerWidget {
  const ProfileEditScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Редактировать профиль')),
    body: AsyncContent(
      value: ref.watch(sessionProvider),
      retry: () => ref.invalidate(sessionProvider),
      builder: (account) {
        if (account == null) {
          return const LoginPrompt(message: 'Войдите, чтобы изменить профиль.');
        }
        final provider = profileProvider(account.id);
        return AsyncContent(
          value: ref.watch(provider),
          retry: () => ref.invalidate(provider),
          builder: (profile) =>
              _ProfileForm(key: ValueKey(profile.id), profile: profile),
        );
      },
    ),
  );
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({super.key, required this.profile});
  final Profile profile;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile.displayName);
  late final _city = TextEditingController(text: widget.profile.city);
  late final _bio = TextEditingController(text: widget.profile.bio);
  SelectedImage? _photo;
  bool _remove = false;
  bool _busy = false;
  String? _uploaded;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _bio.dispose();
    super.dispose();
  }

  String? _optional(TextEditingController field) =>
      field.text.trim().isEmpty ? null : field.text.trim();

  Future<void> _select() async {
    try {
      final image = await selectImage();
      if (mounted && image != null) {
        setState(() {
          _photo = image;
          _remove = false;
          _uploaded = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    }
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    final id = widget.profile.id;
    final repository = ref.read(profileRepositoryProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await repository.update(
        id,
        displayName: _name.text.trim(),
        city: _optional(_city),
        bio: _optional(_bio),
      );
      if (_photo case final image?) {
        _uploaded ??= await ref.read(mediaUploadProvider).upload(id, image);
        await repository.setAvatar(id, _uploaded);
      } else if (_remove) {
        await repository.setAvatar(id, null);
      }
      if (!mounted) return;
      ref.invalidate(profileProvider(id));
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/profile');
      }
    } catch (error) {
      if (mounted) {
        ref.invalidate(profileProvider(id));
        setState(() => _error = errorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          spacing: AppFieldFrame.spacing,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: _name,
              maxLength: 120,
              enabled: !_busy,
              label: 'Отображаемое имя',
              validator: (value) =>
                  (value?.trim().isEmpty ?? true) ? 'Укажите имя.' : null,
            ),
            AppTextField(
              controller: _city,
              maxLength: 120,
              enabled: !_busy,
              label: 'Город',
            ),
            AppTextField(
              controller: _bio,
              maxLength: 2000,
              maxLines: 5,
              enabled: !_busy,
              label: 'О себе',
            ),
            if (_photo case final image?)
              Image.memory(
                image.bytes,
                height: 100,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Text('Не удалось показать файл.'),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  onPressed: _busy ? null : _select,
                  child: const Text('Выбрать аватар'),
                ),
                if (_photo != null ||
                    (!_remove && widget.profile.avatarUrl != null))
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _photo = null;
                            _remove = true;
                            _uploaded = null;
                          }),
                    child: const Text('Убрать аватар'),
                  ),
              ],
            ),
            if (_error case final error?) Text(error),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Сохранение…' : 'Сохранить профиль'),
            ),
          ],
        ),
      ),
    ),
  );
}
