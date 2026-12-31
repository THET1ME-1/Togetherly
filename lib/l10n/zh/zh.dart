// Китайская колонка словаря (упрощённое письмо, `zh`).
//
// Почему отдельно, а не строкой `'zh': …` в каждой записи `../dict/`:
// колонку добавили разом на две с половиной тысячи ключей, и правка каждого
// из пятидесяти семи разделов задела бы файлы, которые в это же время
// правят другие задачи. Здесь те же ключи, сгруппированные по тем же
// разделам. `kStrings` в `../../dict_strings.dart` вливает колонку в каждую
// запись при старте, поэтому для остального кода `kStrings[key]['zh']`
// выглядит как любой другой язык.
//
// Новый ключ словаря обязан получить перевод и здесь — иначе китайский
// экран откатится на английский. Это стережёт
// `test/services/locale_zh_test.dart`.

import 'chat_a.dart';
import 'chat_b.dart';
import 'connect_partner.dart';
import 'date_helpers.dart';
import 'home.dart';
import 'memory_lane.dart';
import 'mid_a.dart';
import 'mid_b.dart';
import 'mid_c.dart';
import 'mid_d.dart';
import 'mid_e.dart';
import 'profile.dart';
import 'small_a.dart';
import 'small_b.dart';
import 'small_c.dart';
import 'small_d.dart';
import 'launch_splash.dart';
import 'stickers.dart';
import 'widget_screen.dart';
import 'home_widgets.dart';
import 'hour_ranks.dart';
import 'login_methods.dart';
import 'feedback.dart';
import 'doing.dart';
import 'xmas.dart';
import 'dates.dart';
import 'settings_hub.dart';
import 'fair.dart';
import 'fortune.dart';
import 'pair_story.dart';
import 'storage.dart';
import 'giant_tree.dart';
import 'counter_pause.dart';
import 'evening_reminder.dart';
import 'chat_pins.dart';
import 'gift_shelf.dart';
import 'ailment_multi.dart';
import 'chat_attach.dart';
import 'countries.dart';
import 'trips.dart';
import 'where_places.dart';
import 'avatar.dart';
import 'watch_invite.dart';

const Map<String, String> kZhStrings = {
  ...dateHelpersZh,
  ...giftShelfZh,
  ...ailmentMultiZh,
  ...chatAttachZh,
  ...countriesZh,
  ...tripsZh,
  ...wherePlacesZh,
  ...hourRanksZh,
  ...loginMethodsZh,
  ...feedbackZh,
  ...doingZh,
  ...xmasZh,
  ...datesZh,
  ...settingsHubZh,
  ...fairZh,
  ...fortuneZh,
  ...pairStoryZh,
  ...storageZh,
  ...giantTreeZh,
  ...avatarZh,
  ...watchInviteZh,
  ...counterPauseZh,
  ...eveningReminderZh,
  ...chatPinsZh,
  ...smallAZh,
  ...smallBZh,
  ...smallCZh,
  ...smallDZh,
  ...midAZh,
  ...midBZh,
  ...midCZh,
  ...midDZh,
  ...midEZh,
  ...connectPartnerZh,
  ...homeZh,
  ...profileZh,
  ...memoryLaneZh,
  ...widgetScreenZh,
  ...homeWidgetsZh,
  ...stickersZh,
  ...launchSplashZh,
  ...chatAZh,
  ...chatBZh,
};
