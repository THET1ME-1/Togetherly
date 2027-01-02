import 'package:flutter/material.dart';

import '../../dict_strings.dart';
import '../../services/login_code.dart';
import '../../services/network/server_reach.dart';
import '../../services/pb_auth_service.dart';
import '../../services/session_check.dart';
import '../../theme/profile_theme.dart';
import '../../theme/theme_scope.dart';
import '../../utils/auth_failure.dart';
import '../../utils/network_failure_text.dart';
import '../app_sheet.dart';
import '../common/login_code_sheet.dart';

/// Чем кончился лист «Пароль сменили».
enum SignInAgainOutcome {
  /// Вошли с новым паролем, приложение живёт дальше.
  done,

  /// Человек хочет войти другим способом: на экран входа.
  other,
}

bool _open = false;

/// Токен, о котором уже спросили: закрытый лист до перезапуска не возвращается.
String? _askedToken;

/// Вход телефона сервер больше не принимает: просим новый пароль на месте.
///
/// Чаще всего человек сам сменил пароль по ссылке из письма. Ссылка гасит все
/// прежние входы, и приложение с виду работало, но ничего не сохраняло, а
/// после перезапуска встречало экраном входа: «сбрасывает аккаунт» в отзывах
/// (02.01.2027: из 55 человек с мёртвым входом большинство на той же неделе
/// сменили пароль, у многих отказы начались через секунды после смены).
/// Из приложения никого не выкидываем, лист можно закрыть.
///
/// Возвращает [SignInAgainOutcome.other], когда нужен экран входа.
Future<SignInAgainOutcome?> maybeAskSignInAgain(BuildContext context) async {
  final auth = PbAuthService();
  final dead = SessionCheck.instance.dead.value;
  if (_open || dead == null || dead == _askedToken) return null;
  // Пока лист собирался, человек мог войти заново или выйти.
  if (dead != auth.sessionToken) return null;
  _open = true;
  _askedToken = dead;
  try {
    return await showSignInAgainSheet(
      context,
      scheme: ProfileTheme.schemeFor(context.appTheme),
      email: (auth.currentProfile()?['email'] ?? '').toString(),
      signIn: (email, password) =>
          auth.signInWithEmail(email: email, password: password),
      confirm: auth.confirmLoginCode,
    );
  } finally {
    _open = false;
  }
}

Future<SignInAgainOutcome?> showSignInAgainSheet(
  BuildContext context, {
  required ColorScheme scheme,
  required String email,
  required Future<Object?> Function(String email, String password) signIn,
  required Future<String?> Function(LoginCodeRequired ask, String code) confirm,
}) =>
    showAppSheet<SignInAgainOutcome>(
      context,
      background: scheme.surfaceContainerHigh,
      builder: (_) => Theme(
        // Лист живёт выше экрана и цвета берёт у MaterialApp: без своей темы
        // он выезжает в чужой.
        data: ProfileTheme.data(scheme),
        child: _SignInAgainSheet(
          scheme: scheme,
          email: email,
          signIn: signIn,
          confirm: confirm,
        ),
      ),
    );

class _SignInAgainSheet extends StatefulWidget {
  const _SignInAgainSheet({
    required this.scheme,
    required this.email,
    required this.signIn,
    required this.confirm,
  });

  final ColorScheme scheme;
  final String email;
  final Future<Object?> Function(String email, String password) signIn;
  final Future<String?> Function(LoginCodeRequired ask, String code) confirm;

  @override
  State<_SignInAgainSheet> createState() => _SignInAgainSheetState();
}

class _SignInAgainSheetState extends State<_SignInAgainSheet> {
  final _password = TextEditingController();
  bool _busy = false;
  String _error = '';

  /// У входа через Apple почты может не быть, пароль вводить не к чему.
  bool get _byPassword => widget.email.isNotEmpty;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _close(SignInAgainOutcome outcome) => Navigator.pop(context, outcome);

  Future<void> _submit() async {
    final password = _password.text;
    if (_busy) return;
    if (password.isEmpty) {
      setState(() => _error = trKey('enterPassword'));
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.signIn(widget.email, password);
      if (mounted) _close(SignInAgainOutcome.done);
    } on LoginCodeRequired catch (ask) {
      await _askCode(ask, password);
    } catch (e) {
      final failure = AuthFailure.of(e);
      final text = failure.isNetwork
          ? networkFailureText(await ServerReach.instance.check())
          : switch (failure) {
              AuthFailure.badCredentials => trKey('wrongPassword'),
              AuthFailure.tooManyAttempts => trKey('tooManyAttempts'),
              _ => trKey('serverSlowRetry'),
            };
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = text;
      });
    }
  }

  /// Новая страна: код из письма, как на экране входа.
  Future<void> _askCode(LoginCodeRequired ask, String password) async {
    if (!mounted) return;
    setState(() => _busy = false);
    final done = await showLoginCodeSheet(
      context,
      scheme: widget.scheme,
      ask: ask,
      confirm: widget.confirm,
      resend: () async {
        try {
          await widget.signIn(widget.email, password);
        } on LoginCodeRequired catch (next) {
          return next;
        } catch (_) {}
        return null;
      },
    );
    if (!mounted || done == null) return;
    _close(done == LoginCodeOutcome.noMail
        ? SignInAgainOutcome.other
        : SignInAgainOutcome.done);
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.scheme;
    final other = _byPassword
        ? TextButton(
            onPressed: _busy ? null : () => _close(SignInAgainOutcome.other),
            child: Text(trKey('siaOther')),
          )
        : null;
    return SheetScaffold(
      title: trKey('siaTitle'),
      bottom: SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const Key('sign-in-again'),
          onPressed: _busy
              ? null
              : _byPassword
                  ? _submit
                  : () => _close(SignInAgainOutcome.other),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          child: Text(
            trKey('login'),
            style: const TextStyle(
              fontFamily: 'Onest',
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            trKey('siaText'),
            style: TextStyle(
              fontFamily: 'Onest',
              fontSize: 14,
              height: 1.35,
              color: cs.onSurfaceVariant,
            ),
          ),
          if (_byPassword) ...[
            const SizedBox(height: 16),
            TextField(
              key: const Key('sign-in-again-password'),
              controller: _password,
              obscureText: true,
              enabled: !_busy,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: trKey('siaPassword'),
                helperText: widget.email,
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ],
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _error,
              style: TextStyle(
                fontFamily: 'Onest',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: cs.error,
              ),
            ),
          ],
          if (other != null) ...[
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerLeft, child: other),
          ],
        ],
      ),
    );
  }
}
