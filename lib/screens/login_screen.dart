import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;
import '../dict_strings.dart';
import '../models/partner_reset.dart';
import '../models/user_data.dart';
import '../services/login_code.dart';
import '../services/pb_auth_service.dart';
import '../widgets/common/login_code_sheet.dart';
import '../services/locale_service.dart';
import '../services/network/server_reach.dart';
import '../utils/auth_failure.dart';
import '../utils/email_typo.dart';
import '../utils/network_failure_text.dart';
import '../widgets/auth_widgets.dart';
import '../theme/theme_scope.dart';
import '../theme/profile_theme.dart';
import 'package:material3_expressive_loading_indicator/material3_expressive_loading_indicator.dart';

import 'auth/forgot_password_sheet.dart';
import 'auth/partner_code_screen.dart';
import 'home_screen.dart';
import 'setup_screen.dart';
import 'welcome_screen.dart';

class LoginScreen extends StatefulWidget {
  final UserData userData;
  const LoginScreen({super.key, required this.userData});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  /// Акцент берётся у активной темы, а не прибит розовым.
  ///
  /// До 11 августа 2026 здесь лежал `#FF6B9D`: на персиковой теме «Забыли
  /// пароль?», «Создать» и галочка «Запомнить меня» светились чужим цветом, а
  /// кнопка «Войти» рядом была персиковой — экран выглядел собранным из двух
  /// приложений. Градиент кнопки заодно ушёл: он не использовался.
  Color get _accent => ProfileTheme.schemeFor(context.appTheme).primary;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _rememberMe = true;

  // OAuth: PB authWithOAuth2 зависает навсегда, если юзер закрыл окно провайдера
  // крестиком (нет сигнала отмены). Ловим возврат в приложение и снимаем спиннер.
  AppLifecycleListener? _lifecycle;
  bool _oauthInFlight = false;

  /// Версия сборки подписью внизу экрана.
  String _appVersion = '';

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onOAuthResume);
    unawaited(_loadVersion());
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final build = info.buildNumber.trim();
      if (!mounted) return;
      setState(() {
        _appVersion = build.isEmpty
            ? info.version
            : '${info.version} ($build)';
      });
    } catch (_) {
      // Версию не достали — подписи просто не будет.
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  /// Вернулись из in-app браузера. Если OAuth-вход не завершился за грейс-период
  /// (юзер отменил) — снимаем бесконечную загрузку. На успехе `_oauthInFlight`
  /// уже сброшен (см. `_oauthSignIn`), поэтому ложно не срабатывает.
  /// ⚠️ Грейс ДОЛЖЕН быть щедрым: на Android вкладка не закрывается сама, юзер
  /// возвращается раньше, чем realtime-редирект + register дозавершатся (особенно
  /// на медленной сети). Прежние 1500мс рубили загрузку ПОСРЕДИ успешного входа
  /// → спиннер пропадал, казалось «сбой», хотя вход проходил. 8с покрывают успех;
  /// истинная отмена всё равно снимется (просто чуть позже).
  void _onOAuthResume() {
    if (!_oauthInFlight) return;
    Future.delayed(const Duration(seconds: 8), () {
      if (mounted && _oauthInFlight) {
        setState(() {
          _isLoading = false;
          _oauthInFlight = false;
        });
      }
    });
  }

  Future<void> _signInWithEmail() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || !email.contains('@')) {
      _showError(LocaleService.current.invalidEmail);
      return;
    }
    if (password.isEmpty) {
      _showError(LocaleService.current.enterPassword);
      return;
    }

    setState(() => _isLoading = true);

    try {
      final auth = PbAuthService();
      final user = await _signInAllowingTypo(auth, email, password);

      if (user == null) {
        if (mounted) setState(() => _isLoading = false);
        _showError(LocaleService.current.loginFailed);
        return;
      }

      await _continueAfterSignIn(auth);
    } on LoginCodeRequired catch (ask) {
      await _askLoginCode(ask, password);
    } catch (e) {
      final message = await _authErrorText(e);
      if (mounted) setState(() => _isLoading = false);
      _showError(message);
    }
  }

  /// Вход из новой страны: код из письма, без доступа к почте — сброс через
  /// партнёра.
  Future<void> _askLoginCode(LoginCodeRequired ask, String password) async {
    if (!mounted) return;
    setState(() => _isLoading = false);
    final auth = PbAuthService();
    final done = await showLoginCodeSheet(
      context,
      scheme: ProfileTheme.themeFor(context.appTheme).colorScheme,
      ask: ask,
      confirm: auth.confirmLoginCode,
      resend: () async {
        try {
          await _signInAllowingTypo(
              auth, _emailController.text.trim(), password);
        } on LoginCodeRequired catch (next) {
          return next;
        } catch (_) {}
        return null;
      },
    );
    if (!mounted || done == null) return;
    if (done == LoginCodeOutcome.noMail) return _forgotPassword();
    setState(() => _isLoading = true);
    try {
      await _continueAfterSignIn(auth);
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
      _showError(await _authErrorText(e));
    }
  }

  /// Сессия есть — дальше на главную или, если профиль не дозаполнен, в
  /// настройку. Общий хвост входа по паролю и сброса через партнёра.
  Future<void> _continueAfterSignIn(PbAuthService auth) async {
    // Профиль из записи users PocketBase (camelCase — как раньше Firestore).
    final profile = auth.currentProfile();

    if (profile != null &&
        profile['displayName'] != null &&
        profile['gender'] != null) {
      final displayName = profile['displayName'] as String;
      final userEmail = profile['email'] as String? ?? '';
      final avatarUrl = profile['avatarUrl'] as String? ?? '';
      final parsed = UserData.genderFromStorage(profile['gender'] as String);

      await widget.userData.register(
        displayName: displayName,
        email: userEmail,
        gender: parsed?.gender ?? Gender.female,
        customGender: parsed?.custom,
        avatarUrl: avatarUrl,
        isReturningUser: true, // Login - don't clear existing data
      );

      // TODO(pb-cutover): статус «онлайн» (presence) переедет на PB-слой
      // (heartbeat+TTL) вместе с data/realtime-срезом — см. CUTOVER §3.

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          pageBuilder: (_, __, ___) => HomeScreen(userData: widget.userData),
          transitionsBuilder: (_, animation, __, child) =>
              FadeTransition(opacity: animation, child: child),
          transitionDuration: const Duration(milliseconds: 400),
        ),
      );
    } else {
      // No complete profile yet — send to setup to finish registration
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          pageBuilder: (_, __, ___) => SetupScreen(userData: widget.userData),
          transitionsBuilder: (_, animation, __, child) =>
              FadeTransition(opacity: animation, child: child),
          transitionDuration: const Duration(milliseconds: 400),
        ),
      );
    }
  }

  /// «Забыли пароль?»: лист с выбором пути (макет «Вход без писем», 1-А).
  /// Через партнёра — код в его приложении, затем новый пароль и сразу вход.
  Future<void> _forgotPassword() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showError(LocaleService.current.invalidEmail);
      return;
    }
    final way = await showForgotPasswordSheet(context, email: email);
    if (!mounted || way == null) return;
    if (way == ForgotWay.email) {
      await _sendPasswordReset();
      return;
    }

    setState(() => _isLoading = true);
    String via;
    try {
      via = await PbAuthService().requestPartnerReset(email);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      switch (partnerResetFailureOf(e)) {
        // Код уже у партнёра: ведём к вводу, повтор не нужен.
        case PartnerResetFailure.gap:
          via = 'partner';
        case PartnerResetFailure.day:
          _showError(trKey('prDayLimit'));
          return;
        case PartnerResetFailure.network:
          _showError(networkFailureText(await ServerReach.instance.check()));
          return;
        default:
          _showError(trKey('serverSlowRetry'));
          return;
      }
    }
    if (!mounted) return;
    setState(() => _isLoading = false);

    // Пары нет: остаётся письмо.
    if (via != 'partner') {
      await _sendPasswordReset(
        sentText: trKey('prNoPair').replaceAll('{0}', email),
      );
      return;
    }

    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => PartnerCodeScreen(email: email)),
    );
    if (done != true || !mounted) return;
    setState(() => _isLoading = true);
    try {
      await _continueAfterSignIn(PbAuthService());
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
      _showError(await _authErrorText(e));
    }
  }

  /// Вход, который находит аккаунт, заведённый на почту с опечаткой.
  ///
  /// Около 1270 аккаунтов на проде лежат на `gmail.con`, `gmai.com` и похожих.
  /// Человек входит с правильной почтой, получает «неверный пароль» и заводит
  /// новый пустой аккаунт, теряя пару (обращения 208, 223, 232). Если пароль не
  /// подошёл, пробуем тот же пароль с частыми опечатками этого домена. Без
  /// пароля так никуда не войти. Найденный аккаунт главная попросит исправить.
  Future<Object?> _signInAllowingTypo(
      PbAuthService auth, String email, String password) async {
    try {
      return await auth.signInWithEmail(email: email, password: password);
    } catch (e) {
      if (AuthFailure.of(e) != AuthFailure.badCredentials) rethrow;
      for (final typo in emailTypoVariants(email)) {
        try {
          final user = await auth.signInWithEmail(email: typo, password: password);
          if (user != null) return user;
        } on LoginCodeRequired {
          rethrow;
        } catch (_) {
          // Нет такого аккаунта или другой пароль — пробуем следующий.
        }
      }
      rethrow;
    }
  }

  /// Текст ошибки входа. Если запрос не дошёл до сервера, сперва проверяем
  /// сеть (TOG-16): у людей из Украины и США интернет работал, а приложение
  /// просило его проверить, хотя сервер закрывал провайдер.
  Future<String> _authErrorText(Object e) async {
    if (AuthFailure.of(e).isNetwork) {
      return networkFailureText(await ServerReach.instance.check());
    }
    return _authErrorMessage(e);
  }

  /// Человеко-понятный текст ошибки входа. Приложение на PocketBase — прежние
  /// проверки строк Firebase (`wrong-password`/`invalid-credential`/…) НИКОГДА не
  /// совпадали, и юзер видел сырой `ClientException{…}` вместо понятной причины.
  /// PB отдаёт 400/403 и на неверный email, и на пароль (анти-энумерация) — их
  /// не различить, показываем общий «неверный email или пароль».
  String _authErrorMessage(Object e) {
    final s = LocaleService.current;
    return switch (AuthFailure.of(e)) {
      // Соединение рвут по дороге — сервер при этом жив и отвечает остальным,
      // поэтому «сервер не отвечает» тут сбивало бы с толку.
      AuthFailure.blockedConnection => s.connectionBlocked,
      // Сеть разбирает _authErrorText; сюда обрыв попадает, только если
      // проверку не звали. Сервер ответил ошибкой — он на месте, просим
      // повторить, а не проверять интернет.
      AuthFailure.noConnection ||
      AuthFailure.timeout ||
      AuthFailure.serverDown =>
        trKey('serverSlowRetry'),
      AuthFailure.tooManyAttempts => s.tooManyAttempts,
      // PB отвечает одинаково и на чужую почту, и на неверный пароль —
      // различить их нельзя, это защита от перебора адресов.
      // Встроенный браузер не открыл страницу Apple или Google. До сервера дело
      // не дошло, повтор обычно проходит — так и говорим, вместо технической
      // строки PlatformException.
      AuthFailure.providerPageFailed => s.providerPageFailed,
      AuthFailure.providerUnreachable => s.providerUnreachable,
      AuthFailure.badCredentials || AuthFailure.emailTaken => s.wrongPassword,
      AuthFailure.updateRequired => trKey('authUpdateRequired'),
      AuthFailure.unknown => s.loginError(e.toString()),
    };
  }

  /// Универсальный OAuth-вход: google / apple / yandex / vk / facebook.
  /// Логика одинаковая: есть профиль с полом → домой, иначе → setup.
  Future<void> _oauthSignIn(String provider) async {
    // «Повторить» в сообщении об ошибке живёт дольше экрана входа: нажатие
    // после ухода с экрана звало setState у снятого состояния.
    if (!mounted) return;
    setState(() => _isLoading = true);
    _oauthInFlight = true;
    try {
      final auth = PbAuthService();
      final user = await auth.signInWithOAuth2(provider);
      _oauthInFlight = false;

      if (user == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      final profile = auth.currentProfile();
      if (profile != null &&
          profile['displayName'] != null &&
          profile['gender'] != null) {
        final displayName = profile['displayName'] as String;
        final email = profile['email'] as String? ?? '';
        final avatarUrl = profile['avatarUrl'] as String? ?? '';
        final parsed = UserData.genderFromStorage(profile['gender'] as String);

        await widget.userData.register(
          displayName: displayName,
          email: email,
          gender: parsed?.gender ?? Gender.female,
          customGender: parsed?.custom,
          avatarUrl: avatarUrl,
          isReturningUser: true, // Login - don't clear existing data
        );

        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          PageRouteBuilder(
            pageBuilder: (_, _, _) => HomeScreen(userData: widget.userData),
            transitionsBuilder: (_, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
            transitionDuration: const Duration(milliseconds: 400),
          ),
        );
      } else {
        // No profile yet - redirect to setup for first time setup
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          PageRouteBuilder(
            pageBuilder: (_, _, _) => SetupScreen(userData: widget.userData),
            transitionsBuilder: (_, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
            transitionDuration: const Duration(milliseconds: 400),
          ),
        );
      }
    } catch (e) {
      _oauthInFlight = false;
      final message = await _authErrorText(e);
      if (mounted) setState(() => _isLoading = false);
      // Обрыв связи предлагаем повторить прямо из сообщения: сам вход в
      // порядке, ему просто не хватило соединения (или VPN, если сервер
      // закрыт в этой сети).
      final failure = AuthFailure.of(e);
      final broke =
          failure.isNetwork || failure == AuthFailure.blockedConnection;
      _showError(
        message,
        retry: broke ? () => _oauthSignIn(provider) : null,
      );
    }
  }

  /// Письмо сброса. [sentText] — своя подпись к успеху (по умолчанию «письмо
  /// отправлено на …»).
  Future<void> _sendPasswordReset({String? sentText}) async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showError(LocaleService.current.invalidEmail);
      return;
    }
    try {
      await PbAuthService().sendPasswordReset(email);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      // Чистим очередь: при повторных тапах «Забыли пароль» SnackBar'ы копились
      // и показывались один за другим по 5с каждый → баннер «залипал» и уходил
      // только после перезапуска. Теперь всегда виден только последний, ~4с.
      messenger?.clearSnackBars();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(sentText ?? LocaleService.current.passwordResetSent(email)),
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF4CAF50),
          duration: const Duration(seconds: 4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          margin: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      // PB (не Firebase): различаем лишь «слишком часто» (429), остальное —
      // общий текст. Прежние строки Firebase здесь тоже никогда не совпадали.
      if (e is ClientException && e.statusCode == 429) {
        _showError(LocaleService.current.tooManyAttempts);
      } else if (AuthFailure.of(e).isNetwork) {
        // Письмо не ушло из-за связи, а не из-за адреса (TOG-16): прежний
        // текст «Проверьте email» отправлял человека искать опечатку.
        final verdict = await ServerReach.instance.check();
        if (!mounted) return;
        _showError(networkFailureText(verdict));
      } else {
        _showError(LocaleService.current.passwordResetError);
      }
    }
  }

  void _showError(String msg, {VoidCallback? retry}) {
    if (!mounted) return;
    // maybeOf + mounted: _showError зовётся из catch-блоков после async-гэпа,
    // когда экран мог быть снят с дерева → ScaffoldMessenger.of делает `!` по
    // null ("Null check operator used on a null value"). См. Bugsink TypeError.
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.red.shade400,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        duration: retry == null
            ? const Duration(seconds: 4)
            : const Duration(seconds: 8),
        // Оборванная связь — не приговор входу: вход через провайдера держит
        // долгое соединение, и в мобильной сети оно рвётся на ровном месте.
        // Одноразовый отказ заставлял человека искать кнопку заново.
        action: retry == null
            ? null
            : SnackBarAction(
                label: LocaleService.current.retry,
                textColor: Colors.white,
                onPressed: retry,
              ),
      ),
    );
  }

  void _goToWelcome() {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => WelcomeScreen(userData: widget.userData),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );
  }

  void _goToSetup() {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => SetupScreen(userData: widget.userData),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 300),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = LocaleService.current;
    final t = context.appTheme;
    final cs = ProfileTheme.themeFor(t).colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Container(
        // M3: плоский фон, без градиента.
        color: cs.surface,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // ── Шапка поверх фона: кнопка «назад» ──
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _backButton(),
                ),
              ),
              const SizedBox(height: 20),
              // ── Белая карточка с формой (как в референсе) ──
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(34)),
                  ),
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(28, 34, 28, 28 + bottomInset),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Text(
                            s.welcomeBack,
                            style: TextStyle(
                              fontFamily: 'Unbounded',
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
        fontVariations: const [FontVariation('wght', 800)],
                              color: cs.onSurface,
                              letterSpacing: -1,
                            ),
                          ),
                        ),
                        const SizedBox(height: 30),
                        AuthField(
                          controller: _emailController,
                          label: s.email,
                          hint: s.yourEmail,
                          accent: _accent,
                          keyboardType: TextInputType.emailAddress,
                          inputFormatters: [
                            FilteringTextInputFormatter.deny(
                                RegExp(r'[а-яёА-ЯЁ]')),
                          ],
                        ),
                        const SizedBox(height: 18),
                        AuthField(
                          controller: _passwordController,
                          label: s.password,
                          hint: s.yourPassword,
                          accent: _accent,
                          isPassword: true,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) {
                            if (!_isLoading) _signInWithEmail();
                          },
                        ),
                        const SizedBox(height: 16),
                        // Remember me + Forgot password
                        Row(
                          children: [
                            _rememberMeToggle(s),
                            const Spacer(),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _isLoading ? null : _forgotPassword,
                              child: Text(
                                s.forgotPassword,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: _accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        _primaryButton(
                          label: s.login,
                          onTap: _isLoading ? null : _signInWithEmail,
                        ),
                        const SizedBox(height: 26),
                        AuthSocialRow(
                          label: s.signInWith,
                          onGoogle:
                              _isLoading ? null : () => _oauthSignIn('google'),
                          onYandex:
                              _isLoading ? null : () => _oauthSignIn('yandex'),
                          onApple: Platform.isIOS
                              ? (_isLoading ? null : () => _oauthSignIn('apple'))
                              : null,
                        ),
                        const SizedBox(height: 28),
                        // Don't have an account? Sign up
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '${s.noAccount} ',
                              style: TextStyle(
                                  fontSize: 14, color: t.textSecondary),
                            ),
                            GestureDetector(
                              onTap: _isLoading ? null : _goToSetup,
                              child: Text(
                                s.create,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: _accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        // Версия прямо здесь: «О приложении» лежит за входом, и
                        // человек, который войти как раз НЕ может, назвать свою
                        // сборку не в состоянии — а без неё разбор жалобы идёт
                        // вслепую.
                        if (_appVersion.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          Text(
                            _appVersion,
                            style: TextStyle(
                              fontSize: 12,
                              color: t.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _backButton() {
    return GestureDetector(
      onTap: _goToWelcome,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.75),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.6)),
        ),
        child: Icon(Icons.arrow_back_rounded,
            color: Colors.grey.shade800, size: 20),
      ),
    );
  }

  Widget _rememberMeToggle(AppStrings s) {
    final t = context.appTheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _rememberMe = !_rememberMe),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: _rememberMe ? _accent : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: _rememberMe ? _accent : t.divider,
                width: 2,
              ),
            ),
            child: _rememberMe
                ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
                : null,
          ),
          const SizedBox(width: 8),
          Text(
            s.rememberMe,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: t.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _primaryButton({required String label, required VoidCallback? onTap}) {
    // M3: широкая таблетка сплошного цвета (StadiumBorder), без градиента и
    // свечения; загрузка — морфинг-индикатор ExpressiveLoadingIndicator.
    final cs = ProfileTheme.themeFor(context.appTheme).colorScheme;
    return SizedBox(
      width: double.infinity,
      height: 58,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: cs.primary,
          foregroundColor: cs.onPrimary,
          disabledBackgroundColor: cs.primary.withValues(alpha: 0.5),
          shape: const StadiumBorder(),
          elevation: 0,
        ),
        child: _isLoading
            ? SizedBox(
                width: 26,
                height: 26,
                child: ExpressiveLoadingIndicator(color: cs.onPrimary),
              )
            : Text(
                label,
                style: const TextStyle(
                  fontFamily: 'Onest',
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
        fontVariations: const [FontVariation('wght', 700)],
                ),
              ),
      ),
    );
  }
}
