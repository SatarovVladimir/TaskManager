import 'package:flutter/material.dart';

import '../models/workspace_models.dart';
import '../services/api_service.dart';

enum _AuthMode { register, login }

class AuthScreen extends StatefulWidget {
  const AuthScreen(
      {super.key, required this.api, required this.onAuthenticated});

  final ApiService api;
  final Future<void> Function(AuthResult result) onAuthenticated;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _group = TextEditingController();
  _AuthMode _mode = _AuthMode.register;
  String? _error;
  bool _busy = false;
  bool _showPassword = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _group.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: const Color(0xFF24543F),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Icon(Icons.check_rounded,
                              color: Colors.white, size: 26),
                        ),
                        const SizedBox(width: 12),
                        Text('Смена',
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800)),
                      ]),
                      const SizedBox(height: 42),
                      Text(
                        _mode == _AuthMode.register
                            ? 'Создайте рабочий профиль'
                            : 'С возвращением',
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 24),
                      SegmentedButton<_AuthMode>(
                        segments: const [
                          ButtonSegment(
                            value: _AuthMode.register,
                            label: Text('Регистрация'),
                            icon: Icon(Icons.person_add_alt_1),
                          ),
                          ButtonSegment(
                            value: _AuthMode.login,
                            label: Text('Вход'),
                            icon: Icon(Icons.login),
                          ),
                        ],
                        selected: {_mode},
                        onSelectionChanged: (selection) => setState(() {
                          _mode = selection.first;
                          _error = null;
                        }),
                      ),
                      const SizedBox(height: 20),
                      if (_mode == _AuthMode.register) ...[
                        TextFormField(
                          key: const Key('auth-name'),
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Имя и фамилия',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                          validator: (value) => _mode == _AuthMode.login ||
                                  (value?.trim().length ?? 0) >= 2
                              ? null
                              : 'Введите имя (не менее 2 символов)',
                        ),
                        const SizedBox(height: 13),
                      ],
                      TextFormField(
                        key: const Key('auth-email'),
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Электронная почта',
                          prefixIcon: Icon(Icons.alternate_email),
                        ),
                        validator: (value) {
                          final email = value?.trim() ?? '';
                          return email.contains('@') && email.contains('.')
                              ? null
                              : 'Введите корректную почту';
                        },
                      ),
                      const SizedBox(height: 13),
                      TextFormField(
                        key: const Key('auth-password'),
                        controller: _password,
                        obscureText: !_showPassword,
                        textInputAction: _mode == _AuthMode.register
                            ? TextInputAction.next
                            : TextInputAction.done,
                        decoration: InputDecoration(
                          labelText: 'Пароль',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: _showPassword
                                ? 'Скрыть пароль'
                                : 'Показать пароль',
                            onPressed: () =>
                                setState(() => _showPassword = !_showPassword),
                            icon: Icon(_showPassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined),
                          ),
                        ),
                        validator: (value) => _mode == _AuthMode.login ||
                                (value?.length ?? 0) >= 8
                            ? null
                            : 'Пароль должен содержать минимум 8 символов',
                      ),
                      if (_mode == _AuthMode.register) ...[
                        const SizedBox(height: 13),
                        TextFormField(
                          key: const Key('auth-group'),
                          controller: _group,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.done,
                          decoration: const InputDecoration(
                            labelText: 'Первая рабочая группа (необязательно)',
                            prefixIcon: Icon(Icons.groups_outlined),
                          ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFE9E3),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(_error!,
                              style: const TextStyle(color: Color(0xFF8A3528))),
                        ),
                      ],
                      const SizedBox(height: 20),
                      SizedBox(
                        height: 52,
                        child: FilledButton.icon(
                          key: const Key('auth-submit'),
                          onPressed: _busy ? null : _submit,
                          icon: _busy
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Icon(_mode == _AuthMode.register
                                  ? Icons.arrow_forward_rounded
                                  : Icons.login),
                          label: Text(_busy
                              ? 'Подключение...'
                              : _mode == _AuthMode.register
                                  ? 'Создать профиль'
                                  : 'Войти'),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'После регистрации создатель первой группы получает права администратора.',
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(color: Color(0xFF68756E), fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = _mode == _AuthMode.register
          ? await widget.api.register(
              name: _name.text.trim(),
              email: _email.text.trim(),
              password: _password.text,
              initialGroupName:
                  _group.text.trim().isEmpty ? null : _group.text.trim(),
            )
          : await widget.api
              .login(email: _email.text.trim(), password: _password.text);
      await widget.onAuthenticated(result);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Не удалось подключиться к серверу. Проверьте адрес API и повторите попытку.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
