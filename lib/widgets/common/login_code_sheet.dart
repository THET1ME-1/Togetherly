import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../dict_strings.dart';
import '../../services/login_code.dart';
import '../../theme/fonts.dart';
import '../../theme/profile_theme.dart';
import '../app_sheet.dart';

/// Чем кончился лист кода. null — человек его закрыл.
enum LoginCodeOutcome { signedIn, noMail }

/// Вход из новой страны: код из письма.
///
/// [confirm] отправляет код и отдаёт причину отказа (`wrong`, `expired`,
/// `tries`, `network`) или null — вошли. [resend] входит заново тем же паролем:
/// сервер шлёт новый код и отдаёт новый вопрос.
Future<LoginCodeOutcome?> showLoginCodeSheet(
  BuildContext context, {
  required ColorScheme scheme,
  required LoginCodeRequired ask,
  required Future<String?> Function(LoginCodeRequired ask, String code) confirm,
  required Future<LoginCodeRequired?> Function() resend,
}) {
  return showAppSheet<LoginCodeOutcome>(
    context,
    background: scheme.surfaceContainerLow,
    builder: (_) => Theme(
      data: ProfileTheme.data(scheme),
      child: _LoginCodeSheet(ask: ask, confirm: confirm, resend: resend),
    ),
  );
}

class _LoginCodeSheet extends StatefulWidget {
  const _LoginCodeSheet({
    required this.ask,
    required this.confirm,
    required this.resend,
  });

  final LoginCodeRequired ask;
  final Future<String?> Function(LoginCodeRequired ask, String code) confirm;
  final Future<LoginCodeRequired?> Function() resend;

  @override
  State<_LoginCodeSheet> createState() => _LoginCodeSheetState();
}

class _LoginCodeSheetState extends State<_LoginCodeSheet> {
  final _code = TextEditingController();
  late LoginCodeRequired _ask = widget.ask;
  bool _busy = false;
  String _error = '';
  int _resendIn = 60;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _countdown();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _countdown() {
    _tick?.cancel();
    _resendIn = 60;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn--);
      if (_resendIn <= 0) t.cancel();
    });
  }

  Future<void> _confirm() async {
    final code = _code.text.trim();
    if (code.length != 6 || _busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    final why = await widget.confirm(_ask, code);
    if (!mounted) return;
    if (why == null) {
      Navigator.pop(context, LoginCodeOutcome.signedIn);
      return;
    }
    setState(() {
      _busy = false;
      _error = trKey('emailChangeErr.$why');
    });
  }

  Future<void> _resend() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    final next = await widget.resend();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (next == null) {
        _error = trKey('emailChangeErr.mail');
        return;
      }
      _ask = next;
      _code.clear();
      _countdown();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SheetScaffold(
      title: trKey('loginCodeTitle'),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton(
            key: const Key('login-code-main'),
            onPressed: _busy ? null : _confirm,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            child: _busy
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: cs.onPrimary,
                    ),
                  )
                : Text(trKey('emailChangeConfirm')),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton(
                  key: const Key('login-code-no-mail'),
                  onPressed: _busy
                      ? null
                      : () => Navigator.pop(context, LoginCodeOutcome.noMail),
                  child: Text(trKey('loginCodeNoMail')),
                ),
                TextButton(
                  key: const Key('login-code-resend'),
                  onPressed: _busy || _resendIn > 0 ? null : _resend,
                  child: Text(
                    _resendIn > 0
                        ? trKey(
                            'emailChangeResendIn',
                          ).replaceAll('{s}', '$_resendIn')
                        : trKey('emailChangeResend'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              trKey('loginCodeHint').replaceAll('{email}', _ask.email),
              style: AppFonts.onest(size: 14.5, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('login-code-field'),
              controller: _code,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              textInputAction: TextInputAction.done,
              onChanged: (v) {
                if (v.length == 6) _confirm();
              },
              style: AppFonts.unbounded(
                size: 24,
                weight: 700,
                color: cs.onSurface,
              ),
              decoration: InputDecoration(
                labelText: trKey('emailChangeCodeLabel'),
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
              ),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                _error,
                key: const Key('login-code-error'),
                style: AppFonts.onest(size: 14, weight: 600, color: cs.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
