import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_client.dart';
import '../../../design_system/app_text_field.dart';
import '../../../design_system/async_content.dart';
import 'session_provider.dart';

class AuthScreen extends ConsumerWidget {
  const AuthScreen({super.key, this.register = false});
  final bool register;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colors.primaryContainer.withValues(alpha: .55),
              Theme.of(context).scaffoldBackgroundColor,
              colors.tertiaryContainer.withValues(alpha: .3),
            ],
          ),
        ),
        child: SafeArea(
          child: AsyncContent(
            value: ref.watch(sessionProvider),
            retry: () => ref.invalidate(sessionProvider),
            builder: (account) => account != null
                ? const SizedBox.expand()
                : _AuthForm(key: ValueKey(register), register: register),
          ),
        ),
      ),
    );
  }
}

enum _Field { username, displayName, email, password }

class _AuthForm extends ConsumerStatefulWidget {
  const _AuthForm({super.key, required this.register});
  final bool register;
  @override
  ConsumerState<_AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends ConsumerState<_AuthForm> {
  final _controllers = {
    for (final field in _Field.values) field: TextEditingController(),
  };
  final _edited = <_Field>{};
  final _serverErrors = <_Field, String>{};
  bool _busy = false;
  bool _visible = false;
  String? _error;

  static final _username = RegExp(r'^[a-zA-Z0-9_]{3,50}$');
  static final _email = RegExp(r'^[^\s@]+@[^\s@.]+(?:\.[^\s@.]+)+$');

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _text(_Field field) => _controllers[field]!.text;
  String? _validate(_Field field) {
    final value = _text(field).trim();
    switch (field) {
      case _Field.username:
        if (value.isEmpty) {
          return widget.register
              ? 'Придумайте никнейм'
              : 'Введите никнейм или почту';
        }
        if (!widget.register && value.contains('@')) {
          return _email.hasMatch(value)
              ? null
              : 'Проверьте адрес почты, например name@mail.ru';
        }
        if (!_username.hasMatch(value)) {
          return 'От 3 до 50 символов — латинские буквы, цифры и _';
        }
      case _Field.displayName:
        if (value.isEmpty) return 'Укажите, как вас называть';
        if (value.runes.length > 120) {
          return 'Имя должно быть не длиннее 120 символов';
        }
      case _Field.email:
        if (value.isNotEmpty && !_email.hasMatch(value)) {
          return 'Проверьте адрес почты, например name@mail.ru';
        }
      case _Field.password:
        final length = _text(field).runes.length;
        if (length == 0) return 'Введите пароль';
        if (widget.register && length < 8) {
          return 'Нужно не менее 8 символов. Сейчас $length';
        }
        if (length > 128) return 'Пароль должен быть не длиннее 128 символов';
    }
    return _serverErrors[field];
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _edited.addAll(
        widget.register ? _Field.values : [_Field.username, _Field.password],
      );
      _serverErrors.clear();
      _error = null;
    });
    if (_edited.any((field) => _validate(field) != null)) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final session = ref.read(sessionProvider.notifier);
      final username = _text(_Field.username);
      final password = _text(_Field.password);
      if (widget.register) {
        final email = _text(_Field.email).trim();
        await session.register(
          username,
          password,
          _text(_Field.displayName),
          email.isEmpty ? null : email,
        );
      } else {
        await session.login(username, password);
      }
      TextInput.finishAutofillContext();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (error is ApiFailure && error.status == 401 && !widget.register) {
          _serverErrors[_Field.password] = 'Неверный никнейм, почта или пароль';
        } else if (error is ApiFailure &&
            error.status == 409 &&
            widget.register) {
          final hasEmail = _text(_Field.email).trim().isNotEmpty;
          _serverErrors[_Field.username] = hasEmail
              ? 'Никнейм или почта уже заняты'
              : 'Этот никнейм уже занят';
        } else {
          _error = errorMessage(error);
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    _Field field,
    String label, {
    required String hint,
    TextInputType? keyboard,
  }) {
    final password = field == _Field.password;
    return AppTextField(
      controller: _controllers[field]!,
      label: label,
      large: true,
      enabled: !_busy,
      autocorrect: false,
      enableSuggestions: !password,
      obscureText: password && !_visible,
      keyboardType: keyboard,
      autofillHints: [hint],
      textInputAction: password ? TextInputAction.done : TextInputAction.next,
      onSubmitted: password ? (_) => _submit() : null,
      errorText: _edited.contains(field) ? _validate(field) : null,
      highlightError:
          _serverErrors.isNotEmpty &&
          (widget.register
              ? field == _Field.email && _text(field).trim().isNotEmpty
              : field == _Field.username),
      onChanged: (_) => setState(() {
        _edited.add(field);
        if (field != _Field.displayName &&
            (!widget.register || field != _Field.password)) {
          _serverErrors.clear();
        }
        _error = null;
      }),
      suffixIcon: password
          ? IconButton(
              tooltip: _visible ? 'Скрыть пароль' : 'Показать пароль',
              icon: Icon(
                _visible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              onPressed: _busy
                  ? null
                  : () => setState(() => _visible = !_visible),
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final register = widget.register;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PopScope(
      canPop: !_busy,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 466),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 24,
                  ),
                  child: AutofillGroup(
                    onDisposeAction: AutofillContextAction.cancel,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _AuthHeader(register: register),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 16,
                          children: [
                            _field(
                              _Field.username,
                              register ? 'Никнейм' : 'Никнейм или почта',
                              hint: register
                                  ? AutofillHints.newUsername
                                  : AutofillHints.username,
                            ),
                            if (register) ...[
                              _field(
                                _Field.displayName,
                                'Отображаемое имя',
                                hint: AutofillHints.name,
                                keyboard: TextInputType.name,
                              ),
                              _field(
                                _Field.email,
                                'Почта (необязательно)',
                                hint: AutofillHints.email,
                                keyboard: TextInputType.emailAddress,
                              ),
                            ],
                            _field(
                              _Field.password,
                              'Пароль',
                              hint: register
                                  ? AutofillHints.newPassword
                                  : AutofillHints.password,
                              keyboard: TextInputType.visiblePassword,
                            ),
                            if (_error case final error?)
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  error,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.error,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 56),
                            textStyle: theme.textTheme.titleMedium,
                          ),
                          onPressed: _busy ? null : _submit,
                          child: _busy
                              ? const SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(register ? 'Создать аккаунт' : 'Войти'),
                        ),
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  FocusScope.of(context).unfocus();
                                  if (!register) {
                                    context.pushNamed('register');
                                  } else if (context.canPop()) {
                                    context.pop();
                                  } else {
                                    context.goNamed('login');
                                  }
                                },
                          child: Text(
                            register
                                ? 'Уже есть аккаунт? Войти'
                                : 'Зарегистрироваться',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthHeader extends StatelessWidget {
  const _AuthHeader({required this.register});
  final bool register;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 10,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset(
                'assets/icons/dvizzh.png',
                width: 46,
                height: 46,
                excludeFromSemantics: true,
              ),
            ),
            Flexible(
              child: Text(
                'Движж',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                  letterSpacing: -.8,
                  color: colors.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        Text(
          register ? 'Регистрация' : 'Вход',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -.7,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          register
              ? 'Выберите никнейм и придумайте пароль от 8 символов.'
              : 'Войдите, чтобы найти движи рядом.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 26),
      ],
    );
  }
}
