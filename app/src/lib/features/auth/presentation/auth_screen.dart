import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/app_field_frame.dart';
import '../../../design_system/app_text_field.dart';
import '../../../design_system/async_content.dart';
import '../../../design_system/tab_swipe.dart';
import 'session_provider.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.register = false});
  final bool register;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _displayName = TextEditingController();
  final _email = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _displayName.dispose();
    _email.dispose();
    super.dispose();
  }

  void _complete() {
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go('/profile');
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = ref.read(sessionProvider.notifier);
      if (widget.register) {
        final email = _email.text.trim();
        await session.register(
          _username.text,
          _password.text,
          _displayName.text,
          email.isEmpty ? null : email,
        );
      } else {
        await session.login(_username.text, _password.text);
      }
      if (mounted) _complete();
    } catch (error) {
      if (mounted) setState(() => _error = errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final register = widget.register;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(register ? 'Регистрация' : 'Вход')),
        body: SafeArea(
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppTextField(
                  controller: _username,
                  enabled: !_busy,
                  autocorrect: false,
                  label: register ? 'Никнейм' : 'Никнейм или почта',
                  validator: (value) {
                    final name = value?.trim() ?? '';
                    if (name.isEmpty) return 'Укажите никнейм или почту.';
                    if (register &&
                        !RegExp(r'^[a-zA-Z0-9_]{3,50}$').hasMatch(name)) {
                      return 'От 3 до 50 латинских букв, цифр или знаков _.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppFieldFrame.spacing),
                if (register) ...[
                  AppTextField(
                    controller: _displayName,
                    enabled: !_busy,
                    maxLength: 120,
                    label: 'Отображаемое имя',
                    validator: (value) =>
                        value?.trim().isEmpty ?? true ? 'Укажите имя.' : null,
                  ),
                  const SizedBox(height: AppFieldFrame.spacing),
                  AppTextField(
                    controller: _email,
                    enabled: !_busy,
                    keyboardType: TextInputType.emailAddress,
                    label: 'Почта (необязательно)',
                  ),
                  const SizedBox(height: AppFieldFrame.spacing),
                ],
                AppTextField(
                  controller: _password,
                  enabled: !_busy,
                  obscureText: true,
                  label: 'Пароль',
                  validator: (value) {
                    final length = value?.length ?? 0;
                    return length < (register ? 8 : 1) || length > 128
                        ? (register
                              ? 'Пароль должен содержать от 8 до 128 символов.'
                              : 'Укажите пароль.')
                        : null;
                  },
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: AppFieldFrame.spacing),
                if (_error case final error?) ...[
                  Text(error),
                  const SizedBox(height: AppFieldFrame.spacing),
                ],
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Text(
                    _busy
                        ? 'Выполняется…'
                        : (register ? 'Создать аккаунт' : 'Войти'),
                  ),
                ),
                if (!register)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final registered = await context.pushNamed<bool>(
                              'register',
                            );
                            if (mounted && registered == true) _complete();
                          },
                    child: const Text('Зарегистрироваться'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LoginPrompt extends StatelessWidget {
  const LoginPrompt({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          TabSwipeBoundary(
            child: FilledButton(
              onPressed: () => context.pushNamed('login'),
              child: const Text('Войти'),
            ),
          ),
        ],
      ),
    ),
  );
}
