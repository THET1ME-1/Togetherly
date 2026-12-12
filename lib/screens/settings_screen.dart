import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../dict_strings.dart';
import '../services/locale_service.dart';
import '../services/phone_calendar_sync.dart';
import '../theme/profile_theme.dart';
import '../utils/email_typo.dart';
import '../widgets/app_icon_sheet.dart';
import '../widgets/home_layout_editor.dart';
import '../widgets/settings/storage_settings.dart';
import '../widgets/settings_scaffold.dart';
import 'settings/login_methods_screen.dart';
import '../widgets/settings/app_motion_row.dart';
import '../widgets/settings/time_zone_row.dart';

/// Экран настроек.
///
/// Раньше настройки жили внутри профиля: девять сворачивающихся блоков вперемешку
/// с карточками пары и статистикой, каждый со своим набором плиток. Одни и те же
/// вещи попадались дважды, а стиль плыл от блока к блоку.
///
/// Здесь один каркас на весь экран ([SettingsGroup] + [SettingsRow]) и порядок
/// от «трогаешь каждый день» к «раз в полгода». Логика осталась в профиле:
/// экран получает готовые обработчики и ничего не знает про PocketBase.
///
/// С 29.11.2026 главный экран — короткий список разделов: строка с итогом под
/// названием, а сами пункты на экране раздела (владелец: «слишком долго
/// листать настройки»). Прямо здесь остаются только одиночные пункты.
/// «Сообщить о проблеме» стоит на главном экране нарочно: путь «Профиль →
/// Настройки → Сообщить о проблеме» записан в декларации Google Play.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.scheme,
    required this.accountEmail,
    required this.onAppearance,
    required this.onNotifications,
    required this.onLanguage,
    required this.onCoinShop,
    required this.onPrivacyPolicy,
    required this.onExport,
    required this.onResetMissYou,
    required this.onTerms,
    required this.onSupport,
    required this.onOfficial,
    required this.onDrawTools,
    required this.onTelegramChannel,
    required this.onBugBot,
    this.onHelp,
    this.onFeedback,
    this.onChangeEmail,
    required this.onAbout,
    required this.onChangePassword,
    required this.onLogout,
    required this.onDeleteAccount,
    required this.sideActionIsArrow,
    required this.onToggleSideAction,
    this.appVersion = '',
    this.plusActive = false,
    this.plusVisible = true,
    this.onPlus,
    this.cycleAvailable = false,
    this.cycleShared = false,
    this.onCycleSharedChanged,
    this.onCycleWipe,
    this.onCycleConsentWithdraw,
    this.onExportMyData,
    this.mascotSleepAvailable = false,
    this.onMascotSleep,
    this.appIconId,
    this.onAppIcon,
    this.onPhoneCalendar,
  });

  final ColorScheme scheme;

  /// Почта, на которую заведён аккаунт.
  ///
  /// В приложении её было видно только в шапке профиля и только у тех, у кого
  /// нет пары: как только пара собирается, там встают «дни вместе». Покупателю
  /// Togetherly+ почта нужна, а взять её негде — вопрос в поддержку
  /// 13 августа 2026 звучал ровно так.
  final String accountEmail;

  final VoidCallback onAppearance;
  final VoidCallback onNotifications;
  final VoidCallback onLanguage;
  final VoidCallback onCoinShop;
  final VoidCallback onPrivacyPolicy;
  final VoidCallback onExport;
  final VoidCallback onResetMissYou;
  final VoidCallback onTerms;
  final VoidCallback onSupport;
  final VoidCallback onOfficial;

  /// Настройка панели быстрого доступа холста: состав и порядок кнопок.
  final VoidCallback onDrawTools;

  /// Оба адреса стоят подписями к строкам: «Написать нам» не говорит, куда
  /// именно письмо уйдёт, а человеку это надо знать заранее.
  static const String supportEmail = 'support@togetherly.day';

  /// Ящик для писем от организаций, а не от людей.
  static const String officialEmail = 'official@togetherly.day';

  /// Канал в Telegram и бот, принимающий жалобы. Обе ссылки жили где угодно,
  /// кроме приложения: «не могу найти ссылку на тгк» — обычный вопрос в
  /// поддержке, а про бота знали только те, кому его присылали в ответ.
  final VoidCallback onTelegramChannel;
  final VoidCallback onBugBot;

  /// Справка «Как сделать».
  final VoidCallback? onHelp;

  /// «Сообщить о проблеме» — форма обращения внутри приложения. Google Play
  /// требует, чтобы о проблеме можно было сообщить, не выходя из него.
  final VoidCallback? onFeedback;

  /// Смена почты кодом из письма.
  final VoidCallback? onChangeEmail;
  final VoidCallback onAbout;
  /// Письмо со ссылкой на смену пароля — на почту аккаунта.
  ///
  /// Дублирует «Забыли пароль?» с экрана входа: до сюда доходят те, кто
  /// пароль помнит и хочет сменить, и те, кто в приложение уже вошёл, а
  /// экрана входа больше не видит.
  final VoidCallback onChangePassword;
  final VoidCallback onLogout;
  final VoidCallback onDeleteAccount;

  final bool sideActionIsArrow;
  final VoidCallback onToggleSideAction;

  final String appVersion;

  /// Есть ли у человека хоть один персонаж с ночной сценой. Нет такого — и
  /// строки нет: настраивать нечего, а пустой лист только сбивает с толку.
  final bool mascotSleepAvailable;
  final VoidCallback? onMascotSleep;

  /// Куплен ли Togetherly+ — от этого зависит подпись строки.
  final bool plusActive;

  /// Существует ли Togetherly+ на этой платформе. На iOS строки нет вовсе:
  /// продавать там нечего, а название без покупки только путает.
  final bool plusVisible;
  final VoidCallback? onPlus;

  /// Раздел цикла показывается только при женском поле в профиле: у остальных
  /// цикла не бывает, и пункт был бы шумом.
  final bool cycleAvailable;
  final bool cycleShared;
  final ValueChanged<bool>? onCycleSharedChanged;
  final VoidCallback? onCycleWipe;

  /// Отзыв согласия на обработку данных цикла: закрывает раздел и стирает
  /// отметки. Отзывать должно быть так же просто, как соглашаться.
  final VoidCallback? onCycleConsentWithdraw;

  /// Архив «мои данные» — право забрать копию по закону 133/2011 и GDPR.
  final VoidCallback? onExportMyData;

  /// Текущая иконка приложения; null — сменить её тут нельзя (iOS: alias'ы
  /// живут только в Android-манифесте).
  final String? appIconId;
  final VoidCallback? onAppIcon;

  /// Наши даты в календаре телефона — тот же лист, что в форме даты. Без пары
  /// дат нет вовсе, и профиль строку не передаёт.
  final VoidCallback? onPhoneCalendar;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// Свежие настройки для открытых экранов разделов. Экран раздела — свой
  /// маршрут, профиль про него не знает и перестраивает только этот экран:
  /// без этой ниточки тумблер внутри раздела нажимался бы, а стоял на месте.
  late final ValueNotifier<SettingsScreen> _latest = ValueNotifier(widget);

  @override
  void initState() {
    super.initState();
    unawaited(PhoneCalendarSync.instance.load());
  }

  @override
  void didUpdateWidget(SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Перестраивать чужой маршрут посреди сборки этого нельзя — после кадра.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _latest.value = widget;
    });
  }

  @override
  void dispose() {
    _latest.dispose();
    super.dispose();
  }

  /// Экран раздела: шапка с названием и пункты, собранные из свежих настроек.
  void _openSection(
    String title,
    List<Widget> Function(BuildContext context, SettingsScreen cfg) rows,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ValueListenableBuilder<SettingsScreen>(
          valueListenable: _latest,
          builder: (context, cfg, _) => SettingsPage(
            scheme: cfg.scheme,
            title: title,
            children: rows(context, cfg),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = LocaleService.current;
    final w = widget;
    final scheme = w.scheme;
    final emailTypo = w.accountEmail.isNotEmpty &&
        emailTypoFix(w.accountEmail) != null &&
        w.onChangeEmail != null;

    return SettingsPage(
      scheme: scheme,
      title: s.settingsTitle,
      children: [
        // Togetherly+ первым: это главное, что можно тут сделать.
        if (w.plusVisible) ...[
          SettingsGroup([
            SettingsRow(
              icon: Icons.workspace_premium_rounded,
              title: s.plusTitle,
              subtitle: w.plusActive ? s.plusActiveBody : s.plusHeroBody,
              iconBg: w.plusActive ? scheme.primary : scheme.primaryContainer,
              iconFg:
                  w.plusActive ? scheme.onPrimary : scheme.onPrimaryContainer,
              trailing: const SettingsChevron(),
              onTap: w.onPlus,
            ),
          ]),
          const SizedBox(height: _groupGap),
        ],

        // То, что меняют чаще всего.
        SettingsGroup([
          SettingsRow(
            key: const ValueKey('settings-look'),
            icon: Icons.brush_rounded,
            title: s.appearanceTitle,
            subtitle: trKey(
              w.appIconId != null ? 'set.lookHint' : 'set.lookHintNoIcon',
            ),
            trailing: const SettingsChevron(),
            onTap: () => _openSection(s.appearanceTitle, _lookRows),
          ),
          SettingsRow(
            key: const ValueKey('settings-home'),
            icon: Icons.dashboard_customize_rounded,
            title: trKey('homeLayoutTitle'),
            subtitle: trKey('set.homeHint'),
            trailing: const SettingsChevron(),
            onTap: () => _openSection(trKey('homeLayoutTitle'), _homeRows),
          ),
          SettingsRow(
            icon: Icons.notifications_rounded,
            title: s.notifications,
            subtitle: s.settingsNotificationsHint,
            trailing: const SettingsChevron(),
            onTap: w.onNotifications,
          ),
          if (w.onPhoneCalendar != null) _phoneCalendarRow(w),
          SettingsRow(
            icon: Icons.draw_rounded,
            title: s.drawToolsTitle,
            subtitle: s.drawToolsHint,
            trailing: const SettingsChevron(),
            onTap: w.onDrawTools,
          ),
        ]),
        const SizedBox(height: _groupGap),

        // Своё и пары: цикл, данные, монеты.
        SettingsGroup([
          if (w.cycleAvailable)
            SettingsRow(
              key: const ValueKey('settings-cycle'),
              icon: Icons.water_drop_rounded,
              title: s.cycleTitle,
              subtitle: trKey('cycleSettingsHint'),
              trailing: const SettingsChevron(),
              onTap: () => _openSection(s.cycleTitle, _cycleRows),
            ),
          SettingsRow(
            key: const ValueKey('settings-data'),
            icon: Icons.storage_rounded,
            title: s.settingsDataSection,
            subtitle: trKey('set.dataHint'),
            trailing: const SettingsChevron(),
            onTap: () => _openSection(s.settingsDataSection, _dataRows),
          ),
          SettingsRow(
            icon: Icons.monetization_on_rounded,
            title: s.coinShopTitle,
            subtitle: s.settingsCoinsHint,
            trailing: const SettingsChevron(),
            onTap: w.onCoinShop,
          ),
        ]),
        const SizedBox(height: _groupGap),

        // Помощь: справка и обращение видны сразу, остальное — в «О приложении».
        SettingsGroup([
          if (w.onHelp != null)
            SettingsRow(
              icon: Icons.help_rounded,
              title: trKey('help.title'),
              subtitle: trKey('help.subtitle'),
              trailing: const SettingsChevron(),
              onTap: w.onHelp,
            ),
          if (w.onFeedback != null)
            SettingsRow(
              icon: Icons.flag_rounded,
              title: trKey('fb.row'),
              subtitle: trKey('fb.rowHint'),
              trailing: const SettingsChevron(),
              onTap: w.onFeedback,
            ),
          SettingsRow(
            key: const ValueKey('settings-about'),
            icon: Icons.info_rounded,
            title: s.aboutApp,
            subtitle: trKey('set.aboutHint'),
            trailing: const SettingsChevron(),
            onTap: () => _openSection(s.aboutApp, _aboutRows),
          ),
        ]),
        const SizedBox(height: _groupGap),

        // Почта с опечаткой видна и снаружи: письмо для смены пароля туда не
        // дойдёт, а внутрь раздела человек может не заглянуть.
        SettingsGroup([
          SettingsRow(
            key: const ValueKey('settings-account'),
            icon: emailTypo
                ? Icons.alternate_email_rounded
                : Icons.person_rounded,
            title: s.settingsAccountSection,
            subtitle: emailTypo
                ? trKey('emailTypoAccountHint')
                : (w.accountEmail.isNotEmpty
                    ? w.accountEmail
                    : trKey('set.accountHint')),
            iconBg: emailTypo ? scheme.errorContainer : null,
            iconFg: emailTypo ? scheme.onErrorContainer : null,
            trailing: const SettingsChevron(),
            onTap: () =>
                _openSection(s.settingsAccountSection, _accountRows),
          ),
        ]),
      ],
    );
  }

  static const double _groupGap = 20;

  /// Календарь телефона: та же строка, что в форме даты, — тумблер и
  /// выбранный календарь подписью.
  Widget _phoneCalendarRow(SettingsScreen w) {
    final sync = PhoneCalendarSync.instance;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) => SettingsRow(
        key: const ValueKey('settings-phone-calendar'),
        icon: Icons.event_available_rounded,
        title: trKey('set.calendarTitle'),
        subtitle: sync.enabled && sync.calendarLabel.isNotEmpty
            ? sync.calendarLabel
            : trKey('set.calendarOff'),
        trailing: Switch(
          value: sync.enabled,
          onChanged: (_) => w.onPhoneCalendar?.call(),
        ),
        onTap: w.onPhoneCalendar,
      ),
    );
  }

  List<Widget> _lookRows(BuildContext context, SettingsScreen w) {
    final s = LocaleService.current;
    return [
      SettingsGroup([
        SettingsRow(
          icon: Icons.palette_rounded,
          title: s.appearanceTitle,
          subtitle: s.settingsAppearanceHint,
          trailing: const SettingsChevron(),
          onTap: w.onAppearance,
        ),
        if (w.appIconId != null)
          SettingsRow(
            icon: Icons.apps_rounded,
            title: s.appIconTitle,
            subtitle: appIconNameOf(w.appIconId!),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIconBadge(option: appIconOptionOf(w.appIconId!)),
                const SizedBox(width: 8),
                const SettingsChevron(),
              ],
            ),
            onTap: w.onAppIcon,
          ),
        if (w.mascotSleepAvailable)
          SettingsRow(
            icon: Icons.bedtime_rounded,
            title: s.mascotSleepTitle,
            subtitle: s.mascotSleepHint,
            trailing: const SettingsChevron(),
            onTap: w.onMascotSleep,
          ),
        SettingsRow(
          icon: Icons.translate_rounded,
          title: s.language,
          subtitle: LocaleService.instance.language.label,
          trailing: const SettingsChevron(),
          onTap: w.onLanguage,
        ),
        // Часовой пояс приложения: «моё время» для партнёра (12.12.2026).
        const TimeZoneRow(),
        // Слабый телефон не тянет анимации сундука (обращение 03.12.2026).
        const AppMotionRow(),
      ]),
    ];
  }

  List<Widget> _homeRows(BuildContext context, SettingsScreen w) {
    final s = LocaleService.current;
    return [
      SettingsGroup([
        SettingsRow(
          icon: Icons.touch_app_rounded,
          title: s.sideActionTitle,
          subtitle:
              w.sideActionIsArrow ? s.sideActionOpenFeed : s.sideActionCreatePin,
          trailing: Icon(
            Icons.swap_horiz_rounded,
            color: w.scheme.onSurfaceVariant,
          ),
          onTap: w.onToggleSideAction,
        ),
      ]),
      const SizedBox(height: 16),
      // Скрыть лишние вкладки и блоки главной, переставить блоки —
      // с Togetherly+ (отзыв 02.10.2026, «кто-то минимализм любит»).
      const HomeLayoutSettingsBody(),
    ];
  }

  List<Widget> _cycleRows(BuildContext context, SettingsScreen w) {
    final s = LocaleService.current;
    final scheme = w.scheme;
    return [
      SettingsGroup([
        SettingsRow(
          icon: Icons.visibility_rounded,
          title: s.cycleShareWithPartner,
          subtitle: s.cycleShareHint,
          trailing: Switch(
            value: w.cycleShared,
            onChanged: w.onCycleSharedChanged,
          ),
          onTap: () => w.onCycleSharedChanged?.call(!w.cycleShared),
        ),
        SettingsRow(
          icon: Icons.gpp_maybe_outlined,
          title: s.cycleConsentWithdraw,
          subtitle: s.cycleConsentWithdrawHint,
          trailing: const SettingsChevron(),
          onTap: w.onCycleConsentWithdraw,
        ),
        SettingsRow(
          icon: Icons.delete_outline_rounded,
          title: s.cycleWipe,
          subtitle: s.cycleWipeHint,
          iconBg: scheme.errorContainer,
          iconFg: scheme.onErrorContainer,
          titleColor: scheme.error,
          onTap: w.onCycleWipe,
        ),
      ]),
    ];
  }

  List<Widget> _dataRows(BuildContext context, SettingsScreen w) {
    final s = LocaleService.current;
    return [
      SettingsGroup([
        SettingsRow(
          icon: Icons.folder_zip_outlined,
          title: s.exportMyData,
          subtitle: s.exportMyDataHint,
          trailing: const SettingsChevron(),
          onTap: w.onExportMyData,
        ),
        SettingsRow(
          icon: Icons.download_rounded,
          title: s.exportMemories,
          subtitle: s.settingsExportHint,
          trailing: const SettingsChevron(),
          onTap: w.onExport,
        ),
        // Кэш картинок и медиа: сколько занято и очистка (обращение 689,
        // 02.12.2026 — раньше помогала только переустановка).
        StorageSettingsRow(
          onTap: () => _openSection(
            trKey('mem.title'),
            (context, cfg) => const [StorageSettingsBody()],
          ),
        ),
        SettingsRow(
          icon: Icons.replay_rounded,
          title: s.resetMissYouCount,
          subtitle: s.settingsResetMissHint,
          trailing: const SettingsChevron(),
          onTap: w.onResetMissYou,
        ),
        SettingsRow(
          icon: Icons.shield_rounded,
          title: s.privacy,
          subtitle: s.settingsPrivacyHint,
          trailing: const SettingsChevron(),
          onTap: w.onPrivacyPolicy,
        ),
      ]),
    ];
  }

  List<Widget> _aboutRows(BuildContext context, SettingsScreen w) {
    final s = LocaleService.current;
    return [
      SettingsGroup([
        SettingsRow(
          icon: Icons.info_rounded,
          title: s.aboutApp,
          subtitle: w.appVersion.isEmpty ? null : w.appVersion,
          trailing: const SettingsChevron(),
          onTap: w.onAbout,
        ),
        SettingsRow(
          icon: Icons.description_rounded,
          title: s.termsOfUse,
          trailing: const SettingsChevron(),
          onTap: w.onTerms,
        ),
      ]),
      const SizedBox(height: _groupGap),
      SettingsGroup([
        SettingsRow(
          icon: Icons.mail_rounded,
          title: s.supportTitle,
          subtitle: SettingsScreen.supportEmail,
          trailing: const SettingsChevron(),
          onTap: w.onSupport,
        ),
        // Официальные обращения идут в отдельный ящик: письма от
        // магазинов, юристов и правообладателей нельзя терять в
        // потоке жалоб на ошибки.
        SettingsRow(
          icon: Icons.gavel_rounded,
          title: s.officialTitle,
          subtitle: SettingsScreen.officialEmail,
          trailing: const SettingsChevron(),
          onTap: w.onOfficial,
        ),
        SettingsRow(
          icon: Icons.campaign_rounded,
          title: s.telegramChannelTitle,
          subtitle: s.telegramChannelHint,
          trailing: const SettingsChevron(),
          onTap: w.onTelegramChannel,
        ),
        SettingsRow(
          icon: Icons.bug_report_rounded,
          title: s.bugBotTitle,
          subtitle: s.bugBotHint,
          trailing: const SettingsChevron(),
          onTap: w.onBugBot,
        ),
      ]),
    ];
  }

  List<Widget> _accountRows(BuildContext context, SettingsScreen w) {
    final s = LocaleService.current;
    final scheme = w.scheme;
    final email = w.accountEmail;
    return [
      SettingsGroup([
        // Почта с опечаткой (gmail.con и подобные): письмо для смены
        // пароля туда не дойдёт — строка предупреждает и ведёт
        // исправлять, а не копировать.
        if (email.isNotEmpty &&
            emailTypoFix(email) != null &&
            w.onChangeEmail != null)
          SettingsRow(
            icon: Icons.alternate_email_rounded,
            title: email,
            subtitle: trKey('emailTypoAccountHint'),
            iconBg: scheme.errorContainer,
            iconFg: scheme.onErrorContainer,
            trailing: const SettingsChevron(),
            onTap: w.onChangeEmail,
          )
        else if (email.isNotEmpty)
          SettingsRow(
            icon: Icons.alternate_email_rounded,
            title: email,
            subtitle: s.settingsAccountEmailHint,
            iconBg: scheme.surfaceContainerHighest,
            iconFg: scheme.onSurfaceVariant,
            onTap: () {
              Clipboard.setData(ClipboardData(text: email));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(s.accountEmailCopied),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
          ),
        // Смена почты кодом: раньше её правили руками по просьбе
        // в приёмную («у меня не та почта»).
        if (w.onChangeEmail != null)
          SettingsRow(
            icon: Icons.mark_email_read_rounded,
            title: trKey('emailChangeTitle'),
            subtitle: trKey('emailChangeHint'),
            trailing: const SettingsChevron(),
            onTap: w.onChangeEmail,
          ),
        // Несколько способов входа на одном аккаунте: забытый пароль
        // не закрывает вход, если привязан Google или Яндекс.
        LoginMethodsRow(
          scheme: scheme,
          onChangePassword: w.onChangePassword,
        ),
        SettingsRow(
          icon: Icons.lock_reset_rounded,
          title: s.changePasswordTitle,
          subtitle: s.changePasswordHint,
          trailing: const SettingsChevron(),
          onTap: w.onChangePassword,
        ),
      ]),
      const SizedBox(height: _groupGap),
      SettingsGroup([
        SettingsRow(
          icon: Icons.logout_rounded,
          title: s.logout,
          iconBg: scheme.surfaceContainerHighest,
          iconFg: scheme.onSurfaceVariant,
          onTap: w.onLogout,
        ),
        SettingsRow(
          icon: Icons.delete_forever_rounded,
          title: s.deleteAccount,
          subtitle: s.settingsDeleteHint,
          iconBg: scheme.errorContainer,
          iconFg: scheme.onErrorContainer,
          titleColor: scheme.error,
          onTap: w.onDeleteAccount,
        ),
      ]),
    ];
  }
}

/// Шапка и прокрутка экрана настроек — одна на главный экран и экраны
/// разделов, чтобы переход между ними не менял ни шрифт, ни поля.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.scheme,
    required this.title,
    required this.children,
  });

  final ColorScheme scheme;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ProfileTheme.data(scheme),
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: scheme.surface,
          appBar: AppBar(
            backgroundColor: scheme.surface,
            surfaceTintColor: Colors.transparent,
            centerTitle: true,
            title: Text(
              title,
              style: TextStyle(
                fontFamily: 'Unbounded',
                fontSize: 22,
                fontWeight: FontWeight.w600,
                fontVariations: const [FontVariation('wght', 600)],
                color: scheme.onSurface,
              ),
            ),
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              MediaQuery.of(context).padding.bottom + 32,
            ),
            children: children,
          ),
        ),
      ),
    );
  }
}
