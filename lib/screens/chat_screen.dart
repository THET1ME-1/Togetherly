import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:device_info_plus/device_info_plus.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;
import 'package:image_picker/image_picker.dart';
import '../utils/calendar_day.dart';
import '../utils/clear_sent_text.dart';
import '../utils/safe_pick.dart';
import '../utils/safe_text.dart';
import '../utils/readable_text.dart';
import 'package:path_provider/path_provider.dart';

import '../models/call_record.dart';
import '../models/counter_pause.dart';
import '../models/chat_msg.dart';
import '../models/chat_pins.dart';
import '../models/chat_open_position.dart';
import '../models/chat_mention.dart';
import '../models/memory.dart';
import '../models/pair_data.dart';
import '../models/user_data.dart';
import '../services/chat_service.dart';
import '../services/pb_push_service.dart';
import '../services/locale_service.dart';
import '../services/media_service.dart';
import '../services/plus_access.dart';
import '../services/plus_service.dart';
import '../services/pocketbase_service.dart';
import '../services/memory_repository.dart';
import '../services/pb_data_service.dart';
import '../services/presence_service.dart';
import '../services/ui_prefs.dart';
import '../models/chat_background.dart';
import '../theme/app_theme.dart';
import '../theme/profile_theme.dart';
import '../services/voice_player_service.dart';
import '../services/note_player_service.dart';
import '../models/note_autoplay.dart';
import '../services/note_recorder_service.dart';
import '../services/voice_recorder_service.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/chat/bottom_stick.dart';
import '../widgets/chat/pinned_bar.dart';
import '../widgets/chat/send_mic_button.dart';
import '../widgets/chat/chat_haptics.dart';
import '../services/chat/auto_download.dart';
import '../services/offline/connectivity_service.dart';
import '../services/offline/media_file_fetch.dart';
import '../services/offline/media_view_cache.dart' show ChatMediaCacheManager;
import '../services/pb_media_service.dart';
import '../models/chat_attachment.dart';
import '../models/chat_sticker.dart';
import 'plus_screen.dart';
import '../widgets/chat/sticker_bubble.dart';
import '../widgets/chat/sticker_fx/sticker_fx.dart';
import '../widgets/chat/sticker_fx/sticker_fx_queue.dart';
import '../services/chat/chat_attach_flow.dart';
import '../services/chat/chat_limits.dart';
import '../services/chat/picked_media.dart';
import '../widgets/chat/attach/attach_sheet.dart';
import '../widgets/chat/attach/album_grid.dart';
import 'chat/attach_preview_screen.dart';
import 'chat/chat_camera_screen.dart';
import 'package:file_picker/file_picker.dart';
import '../utils/audio_picker.dart' show pickAudioFile;
import '../utils/safe_launch.dart' show safeLaunchUrl;
import '../models/chat_audio_queue.dart';
import '../services/chat/pending_attachment.dart';
import '../services/chat/song_search.dart';
import 'chat/song_pick_screen.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show Distance, LatLng, LengthUnit;
import '../services/live_location_service.dart';
import '../widgets/chat/attach/place_bubble.dart';
import 'chat/chat_place_screen.dart';
import 'chat/media_viewer_screen.dart';
import 'chat/chat_media_screen.dart';
import 'settings_screen.dart' show SettingsPage;
import '../models/memory_media.dart';
import '../services/chat/chat_media_repo.dart';
import '../services/media_save_queue.dart';
import '../services/offline/storage_usage.dart';
import '../widgets/memory_save/save_flow.dart';
import '../widgets/settings/storage_settings.dart';
import '../services/chat/attach_send_status.dart';
import '../services/chat/chat_file_service.dart';
import '../services/sound_clip_service.dart';
import '../widgets/chat/attach/audio_bubble.dart';
import '../widgets/chat/attach/file_bubble.dart';
import '../widgets/chat/attach/file_sheet.dart';
import '../widgets/chat/attach/mini_player_bar.dart';
import '../widgets/chat/composer/chat_composer_bar.dart';
import '../dict_strings.dart' show trKey;
import '../widgets/chat/voice_bubble.dart';
import '../widgets/chat/chat_drawing_card.dart';
import '../models/chat_drawing.dart';
import '../widgets/chat/bubble_looks.dart';
import '../widgets/chat/bubble_shell.dart';
import '../widgets/chat/chat_look_sheet.dart';
import '../widgets/chat/reaction_art.dart';
import '../widgets/memory_save/floating_note.dart';
import 'chat/chat_pinned_screen.dart';
import 'chat/chat_search_screen.dart';
import '../widgets/app_sheet.dart';
import '../models/chat_reaction.dart';
import '../models/scheduled_message.dart';
import '../models/chat_look.dart';
import 'chat/note_viewer_screen.dart';
import '../widgets/chat/note_bubble.dart';
import '../widgets/widget_content_view.dart';
import '../widgets/chat/note_recorder_overlay.dart';
import '../widgets/chat/note_shapes.dart';
import '../widgets/chat/voice_recording_bar.dart';
import '../widgets/common/app_dialog.dart';
import '../widgets/md_message_text.dart';
import '../widgets/storage_image.dart';
import 'memory_lane_screen.dart';
import '../widgets/common/m3_loading.dart';
import '../models/widget_data.dart';
import '../models/partner_clock.dart';
import '../models/chat_window.dart';
import '../services/zone_share.dart';
import '../widgets/common/plus_badge.dart';
import '../widgets/plus/plus_promo_sheet.dart';
import '../widgets/common/stable_stream_builder.dart';
import '../widgets/unfold/unfold_route.dart';
import '../utils/couple_days.dart';
import 'gifts/partner_profile_screen.dart';
import '../widgets/common/scaled_asset.dart';
import '../widgets/common/coin_image.dart';

/// Цена смены фона чата в монетах (зеркало CONSUMABLE_PRICES на сервере).
const int _kChatBgPrice = 20;
const String _kChatBgAction = 'chat_background';


/// true — кодпоинт принадлежит эмодзи (символы, пиктограммы, флаги, стрелки-
/// символы). Грубо по диапазонам — достаточно, чтобы отличить «только эмодзи».
bool _isEmojiRune(int r) =>
    (r >= 0x1F000 && r <= 0x1FAFF) || // основной блок эмодзи
    (r >= 0x2600 && r <= 0x27BF) || // символы и дингбаты (☀❤✨…)
    (r >= 0x2B00 && r <= 0x2BFF) || // звёзды/стрелки-символы (⭐⬆…)
    (r >= 0x2300 && r <= 0x23FF) || // ⌚⏰⏳…
    (r >= 0x1F1E6 && r <= 0x1F1FF) || // региональные индикаторы (флаги)
    r == 0x2122 ||
    r == 0x2139 ||
    r == 0x2764; // ❤

/// Если текст состоит ТОЛЬКО из эмодзи (1–3 шт., пробелы допустимы) — вернуть
/// крупный размер шрифта для отрисовки без пузыря; иначе null.
double? _emojiOnlySize(String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  var count = 0;
  for (final ch in t.characters) {
    if (ch.trim().isEmpty) continue; // пробелы между эмодзи допускаем
    var hasEmoji = false;
    var hasText = false;
    for (final r in ch.runes) {
      if (_isEmojiRune(r)) {
        hasEmoji = true;
      } else if (r == 0x200D || // ZWJ
          r == 0xFE0F || // вариативный селектор
          r == 0x20E3 || // комбинирующий keycap
          (r >= 0x1F3FB && r <= 0x1F3FF)) {
        // модификаторы тона кожи — нейтральны
      } else {
        hasText = true; // обычная буква/цифра/знак → это не «только эмодзи»
      }
    }
    if (hasText || !hasEmoji) return null;
    count++;
    if (count > 3) return null; // больше трёх — обычный пузырь
  }
  if (count == 0) return null;
  return count == 1
      ? 56.0
      : count == 2
      ? 48.0
      : 40.0;
}

/// Выражение мордочки на пузыре.
enum _FaceExpr { happy, love, wink, playful, sad, calm }

/// Постоянный текстовый чат пары. История целиком в RTDB → ноль Firestore-чтений.
class ChatScreen extends StatefulWidget {
  final PairData pairData;
  final AppTheme theme;
  final String myDisplayName;
  final UserData? userData;

  /// Дата системного таймера пары — для «дней вместе» в профиле партнёра,
  /// который открывается из шапки. Таймеры живут у главного экрана, сюда их
  /// дату передают те, кто открывает чат.
  final DateTime? timerStart;
  final CounterPauses pauses;

  const ChatScreen({
    super.key,
    required this.pauses,
    required this.pairData,
    required this.theme,
    required this.myDisplayName,
    this.userData,
    this.timerStart,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final ChatService _chat = ChatService.instance;
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  // ── Эффекты стикеров Ту (16.12.2026) ────────────────────────────────────
  late final StickerFxController _fx = StickerFxController(lang: LocaleService.instance.language.code);
  final GlobalKey _feedKey = GlobalKey(debugLabel: 'chat-feed');
  final GlobalKey _wallKey = GlobalKey(debugLabel: 'chat-wall');
  final Map<String, GlobalKey> _stickerKeys = {};

  /// Открыт ли чат прямо сейчас — от этого мига стикеры с эффектом играют
  /// сами при первом показе.
  final int _openedAtMs = DateTime.now().millisecondsSinceEpoch;

  /// Оба скинули стикеры разом — эффекты идут по очереди.
  late final StickerFxQueue _fxQueue = StickerFxQueue(
    start: _playSticker,
    cancel: _fx.cancel,
    onScreen: _stickerOnScreen,
    playing: _fx.playing,
  );
  Timer? _fxRetry;

  bool _stickerOnScreen(String msgId) {
    Rect? rect(GlobalKey? k) {
      final ro = k?.currentContext?.findRenderObject();
      return ro is RenderBox && ro.attached && ro.hasSize ? ro.localToGlobal(Offset.zero) & ro.size : null;
    }

    final s = rect(_stickerKeys[msgId]), f = rect(_feedKey);
    return s != null && f != null && s.top >= f.top - 1 && s.bottom <= f.bottom + 1;
  }

  /// Касание стикера. Разовый бесплатный эффект, который здесь уже видели, —
  /// с Togetherly+; не видели — играет.
  void _tapSticker(ChatMsg msg, ChatAttachment att) {
    if (att.fx.isEmpty) return;
    if (att.once && !PlusService.instance.active && _fx.seen.value.contains(msg.id)) {
      if (_fx.playing.value != msg.id) _stickerTip(trKey('st.tipAgain'));
      return;
    }
    _fxQueue.tap(msg.id);
  }

  /// Сыграть эффект стикера сообщения [id]. [auto] — играет сам, без касания.
  Future<bool> _playSticker(String id, {required bool auto}) async {
    if (!mounted) return false;
    // Сообщение берём свежее: сервер мог снять эффект, пока шла очередь.
    final msg = _lastMessages.where((m) => m.id == id).firstOrNull;
    final att = msg?.attachments.where((a) => a.kind == ChatAttachKind.sticker).firstOrNull;
    final key = _stickerKeys[id];
    if (msg == null || msg.deleted || att == null || att.fx.isEmpty || key == null) return false;
    final played = await _fx.play(
      msgId: msg.id,
      fx: att.fx,
      sticker: key,
      feed: _feedKey,
      wall: _wallKey,
      pixels: () => _scrollController.hasClients ? _scrollController.position.pixels : 0,
      waitStill: auto,
    );
    // Не показался (лента пролистана выше) — сыграет, когда долистают.
    if (played) unawaited(_fx.markPlayed([msg.id]));
    return played;
  }

  /// Стикер с эффектом в ленте: страницы проигрывателя заводятся заранее,
  /// а свежий, ещё не сыгранный — играет сам (один раз на этом телефоне).
  /// Свежий — непрочитанный от партнёра (сколько бы его ни ждали: зашёл в
  /// чат через неделю — увидит) или из последних трёх сообщений за сутки.
  final Set<String> _fxChecked = {};
  void _maybeAutoPlay(ChatMsg msg, ChatAttachment att) {
    if (att.fx.isEmpty || !_fxChecked.add(msg.id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _fx.prefetch(att.fx, sticker: _stickerKeys[msg.id]);
      if (MediaQuery.of(context).disableAnimations) return;
      final lastRead = await _readBeforeOpen.future;
      if (!mounted) return;
      final unread = msg.uid != _myUid && lastRead > 0 && msg.ts > lastRead;
      final recent = msg.ts > _openedAtMs - const Duration(days: 1).inMilliseconds;
      final tail = _lastMessages.length <= 3 || _lastMessages.sublist(_lastMessages.length - 3).any((m) => m.id == msg.id);
      if (!unread && !(recent && tail)) return;
      if (await _fx.wasPlayed(msg.id) || !mounted) return;
      _fxQueue.add(msg.id, msg.ts);
    });
  }
  final FocusNode _focusNode = FocusNode();

  String get _groupId => widget.pairData.pairId;

  /// Есть ли Togetherly+ у партнёра. Правила `users` чужую запись не отдают,
  /// поэтому читаем его карточку `widget_data` — туда флаг проставляет сервер
  /// (`widget_plus.pb.js`), и дорисовать его себе нельзя.
  bool _partnerPlus = false;

  /// Пояс и род партнёра из той же карточки: для подписи «у неё 02:14» в
  /// шапке, когда пояса разные (TOG-48).
  String? _partnerZone;
  String _partnerGender = '';
  Timer? _clockTick;
  // Личность из PocketBase: чат отличает свои сообщения по userId
  // (выравнивание/удаление).
  String get _myUid => PocketBaseService().userId ?? '';
  AppTheme get _t => widget.theme;

  /// Пины для @-подсказок (грузятся один раз, cache-first → 0 серверных чтений).
  List<Memory> _pins = [];
  StreamSubscription<List<Memory>>? _pinsSub;

  /// Сообщение, которое сейчас редактируем (null — обычная отправка).
  ChatMsg? _editing;

  /// Сообщение, на которое отвечаем (null — обычная отправка).
  ChatMsg? _replyingTo;

  /// Закреплённые с сервера: давние, которых нет в ленте (`pinnedMessages`).
  List<ChatMsg> _serverPins = const [];

  /// Какое закреплённое показывает полоска (`pinBarIndex`), null — новое.
  int? _pinIndex;

  /// «Печатает…»: таймер авто-сброса и троттлинг пингов.
  Timer? _typingStopTimer;
  DateTime _lastTypingPing = DateTime.fromMillisecondsSinceEpoch(0);

  /// Прикреплённый к набираемому сообщению пин.
  Memory? _attachedPin;

  /// Лист скрепки открыт — скрепка стоит крестиком.
  bool _attachOpen = false;

  /// Оформление сообщений живёт дольше экрана: выбранная мордочка, цвета и
  /// положение лица восстанавливаются при следующем заходе в чат. Раньше всё
  /// это сбрасывалось на выходе (жалоба от @Vidming).
  Future<void> _loadChatStyle() async {
    final style = await _chat.loadStyle(_groupId);
    if (!mounted || style.isEmpty) return;
    setState(() {
      final face = style['face'] as String?;
      _selectedFace = face == null
          ? null
          : _FaceExpr.values.where((f) => f.name == face).firstOrNull;
      final color = (style['color'] as num?)?.toInt();
      _selectedColor = color == null ? null : Color(color);
      final textColor = (style['textColor'] as num?)?.toInt();
      _selectedTextColor = textColor == null ? null : Color(textColor);
      _selectedFaceX = (style['fx'] as num?)?.toDouble() ?? _selectedFaceX;
      _selectedFaceY = (style['fy'] as num?)?.toDouble() ?? _selectedFaceY;
    });
  }

  void _saveChatStyle() {
    unawaited(
      _chat.saveStyle(_groupId, {
        'face': _selectedFace?.name,
        'color': _selectedColor?.toARGB32(),
        'textColor': _selectedTextColor?.toARGB32(),
        'fx': _selectedFaceX,
        'fy': _selectedFaceY,
      }),
    );
  }

  /// Выбранное отправителем выражение мордочки (липкое между сообщениями;
  /// null — без лица). Ставит автор сам — лицо больше не угадывается по тексту.
  _FaceExpr? _selectedFace = _FaceExpr.happy;

  /// Выбранный цвет пузыря (null — цвет темы). Липкий между сообщениями.
  Color? _selectedColor;

  /// Выбранный цвет текста (null — авто-контраст по фону). Липкий.
  Color? _selectedTextColor;

  /// Позиция мордочки (доли 0..1), по умолчанию низ-центр. Липкая.
  double _selectedFaceX = 0.5;
  double _selectedFaceY = 0.78;

  /// До 5 недавних цветов (глобально, из prefs).
  List<Color> _recentColors = const [];

  /// Снимок липкого оформления на время редактирования. Пока правим сообщение,
  /// _selected* временно держат стиль ИМЕННО этого сообщения (чтобы лист
  /// оформления показывал и менял его); после выхода из правки восстанавливаем
  /// липкий выбор для новых сообщений — правка старого не должна его сбивать.
  Color? _snapColor;
  Color? _snapTextColor;
  _FaceExpr? _snapFace;
  double _snapFaceX = 0.5;
  double _snapFaceY = 0.78;
  bool _hasStyleSnap = false;

  /// Текущий @-запрос для подсказок (null — подсказок нет).
  String? _mentionQuery;
  int _lastMessageTs = 0;

  /// Путь к локальному фону чата (null — фон не задан).
  String? _bgPath;

  /// Ссылка на общий фон пары (Togetherly+). Пусто — общего фона нет.
  String _sharedBgUrl = '';

  /// Окно подгрузки истории. Не грузим всю переписку сразу — стартуем с
  /// небольшого окна и расширяем его при прокрутке к началу (экономит трафик
  /// RTDB: onValue иначе тянул бы весь срез на каждое новое сообщение).
  static const int _kPageSize = 30;
  int _limit = _kPageSize;
  late Stream<List<ChatMsg>> _messagesStream;
  bool _loadingMore = false;
  bool _hasMore = true;
  double? _retainFromBottom;
  bool _didInitialScroll = false;
  bool _lastIsMine = false;
  // ts последнего сообщения, под которое уже автоскроллили вниз. Чтобы любой
  // ребилд (ответ, «печатает», баннер композера) НЕ дёргал камеру вниз —
  // вниз прыгаем только при ДЕЙСТВИТЕЛЬНО новом сообщении.
  int _autoScrolledTs = 0;
  // GlobalKey каждого бабла по id — для перехода к оригиналу по тапу на цитату.
  final Map<String, GlobalKey> _msgKeys = {};
  // Сообщение, кратковременно подсвеченное после перехода по цитате.
  String? _highlightMsgId;
  // Окно «влёта» сообщений со сторон: true при открытии чата (изначально
  // видимые баблы анимируются), затем выключается — при скролле без анимации.
  bool _playEntrance = true;
  // Эпоха «влёта»: кнопка ↻ в шапке инкрементит её → ключи _EntranceSlide
  // меняются → виджеты перемонтируются и проигрывают анимацию заново.
  int _entranceEpoch = 0;

  /// Идёт отправка — блокирует повторный тап, чтобы не уехал дубликат при плохой сети.
  bool _sending = false;

  /// Ключ маркера «Новые сообщения» — чтобы открыть чат на месте остановки чтения.
  final GlobalKey _unreadKey = GlobalKey();
  bool _hasUnreadMarker = false;

  /// ts последнего прочтения на момент ОТКРЫТИЯ чата — фиксируем до markRead,
  /// чтобы отрисовать разделитель «Новые сообщения» над первым непрочитанным.
  int _openLastRead = -1;

  /// Последний полученный срез — фолбэк, пока пересоздаём поток при пагинации
  /// (иначе StreamBuilder на миг показал бы спиннер вместо списка).
  List<ChatMsg> _lastMessages = const [];

  /// Окно ленты (`chatWindow`): поток отдаёт весь кэш переписки, а рисуем
  /// новейшие [_limit] и всё не старше [_windowFloorTs]. Пересчёт только на
  /// новый срез потока или новый лимит, иначе отметка прочтения уходила бы
  /// на каждую перерисовку.
  List<ChatMsg> _allMessages = const [];
  List<ChatMsg>? _windowSource;
  int _windowLimit = 0;
  int? _windowFloorTs;

  /// Готовый список строк — сообщения вперемешку с датами и меткой «Новые».
  ///
  /// Собирался заново на КАЖДОМ перестроении экрана, а их тут за полсотни:
  /// смена фона, реакция, тап по кнопке — и проход по всей истории с
  /// разбором дат. Пересобираем только когда приехал новый срез или сдвинулась
  /// граница непрочитанного; ссылку на срез сравниваем по тождеству, поэтому
  /// правка или удаление сообщения (у потока это новый список) кэш не переживёт.
  List<Object>? _items;
  List<ChatMsg>? _itemsOf;
  int _itemsOpenLastRead = -1;

  /// Срез, по которому уже отметились прочитавшими.
  ///
  /// Сравниваем именно срез, а не время последнего сообщения: `markRead`
  /// ходит на сервер, и при сбое сети повторить должно следующее же событие
  /// потока — реакция, прочтение партнёром, что угодно. По времени попытка
  /// была бы одна на сообщение, и упавшая отметка ждала бы нового письма.
  /// Перестроения экрана при этом отметку больше не дёргают: раньше она
  /// открывала SharedPreferences на каждое касание.
  List<ChatMsg>? _readOf;

  /// Минимальный ts прочтения среди остальных участников. Своё сообщение
  /// «прочитано» (✓✓), если его ts ≤ этого значения, иначе «отправлено» (✓).
  int _partnerReadTs = 0;
  StreamSubscription<Map<String, int>>? _readsSub;

  /// Кнопка «вниз» показывается, когда заметно отлистали вверх от низа.
  bool _showScrollDown = false;

  /// Держит ленту у низа, пока догружаются картинки и достраиваются ряды.
  late final BottomStick _stick = BottomStick(_scrollController);

  /// Сохранённая позиция прокрутки (восстанавливаем при открытии чата).
  double? _savedScrollOffset;

  /// Стоял ли человек у низа в момент выхода и какое сообщение было последним.
  bool _savedWasNearBottom = false;
  int _savedLastMessageTs = 0;

  /// Троттлинг сохранения позиции — чтобы не писать prefs на каждый кадр.
  DateTime _lastScrollSave = DateTime.fromMillisecondsSinceEpoch(0);

  /// Флаг Togetherly+ партнёра — разово при открытии чата.
  Future<void> _loadPartnerPlus() async {
    final uid = widget.pairData.partnerUid;
    if (_groupId.isEmpty || uid.isEmpty) return;
    final rec = await PbDataService().loadWidget(_groupId, uid);
    if (!mounted || rec == null) return;
    final card = WidgetData.fromPb(rec);
    setState(() {
      _partnerPlus = _partnerPlus || card.plus;
      _partnerZone = card.zone;
      _partnerGender = card.gender;
    });
    // Часы партнёра идут: шапка перерисовывается на смене минуты. Раньше —
    // раз в минуту от входа в чат, и часы отставали до минуты (письмо
    // 16.12.2026: у неё 21:39, в шапке 21:38).
    if (partnerClock(_partnerZone) != null && _clockTick == null) _tickClockOnMinute();
  }

  /// Новое сообщение партнёра в открытом чате — он прямо сейчас в
  /// приложении: шапка говорит «в сети», даже если удары по каналу не
  /// доходят. Первый срез ленты (история) признаком не считается.
  int _partnerNewestTs = 0;
  bool _partnerSeeded = false;
  void _notePartnerAlive(List<ChatMsg> messages) {
    final uid = widget.pairData.partnerUid;
    ChatMsg? newest;
    for (var i = messages.length - 1; i >= 0; i--) {
      if (messages[i].uid == uid) {
        newest = messages[i];
        break;
      }
    }
    if (newest == null) return;
    // Удалённое сообщение открывает более старое — это не признак жизни,
    // поэтому сравнивается время, а не номер.
    final fresh = _partnerSeeded && newest.ts > _partnerNewestTs;
    _partnerSeeded = true;
    if (newest.ts > _partnerNewestTs) _partnerNewestTs = newest.ts;
    if (fresh) PresenceService.instance.noteAlive(uid);
  }

  void _tickClockOnMinute() {
    _clockTick?.cancel();
    _clockTick = Timer(untilNextMinute(DateTime.now()), () {
      if (!mounted) return;
      setState(() {});
      _tickClockOnMinute();
    });
  }

  @override
  void initState() {
    super.initState();
    // Есть ли сеть — для строки «Нет сети — отправится, как появится».
    _onlineSub = ConnectivityService.instance.onOnlineChanged.listen((v) => _onlineNotifier.value = v);
    unawaited(_loadMyPoint());
    // Пока этот чат открыт — foreground-пуш о новом сообщении не дублируем.
    PbPushService.activeChatGroupId = _groupId;
    unawaited(_loadPartnerPlus());
    unawaited(ZoneShare.sync(_groupId));
    _messagesStream = _chat.watchMessages(_groupId, limit: _limit);
    unawaited(_loadPins());
    _captureUnreadAnchor();
    _watchPartnerReads();
    _chat.ensureMember(_groupId);
    // Медиа чата старше срока из «Память телефона» уходят с телефона: и
    // кэш вложений, и скачанные файлы. На сервере всё остаётся.
    unawaited(() async {
      try {
        final p = await AutoDownloadPrefs.load();
        final dirs = await StorageUsage.chatDirs();
        for (final d in [...dirs.media, ...dirs.files]) {
          await pruneOlderThan(Directory(d), p.keep);
        }
      } catch (_) {}
    }());
    _watchPins();
    _loadBackground();
    _loadSavedScroll();
    _loadRecentColors();
    _loadChatStyle();
    _loadChatLook();
    _loadQuickReaction();
    _loadNoteMode();
    _loadChatBackground();
    // Список стикеров Ту: стикеры в ленте берут из него свежие адреса.
    StickerCatalog.instance.refresh();
    unawaited(_fx.loadPlayed());
    unawaited(StickerCatalog.instance.loadTried(_myUid, fetch: () => PocketBaseService()
        .pb.send<Object?>('/api/chat/limits').timeout(const Duration(seconds: 8))));
    _noteFinishedSub =
        NotePlayerService.instance.finished.listen(_onNoteFinished);
    _voiceFinishedSub =
        VoicePlayerService.instance.finished.listen(_onVoiceFinished);
    _controller.addListener(_onTextChanged);
    _scrollController.addListener(_onScroll);
  }

  /// Подтягиваем сохранённую позицию прокрутки до первой раскладки списка.
  /// Вместе с ней — признаки, по которым решаем, верить ей или встать внизу
  /// (см. [chatOpenPosition]).
  Future<void> _loadSavedScroll() async {
    final px = await _chat.loadScrollOffset(_groupId);
    final nearBottom = await _chat.loadScrollNearBottom(_groupId);
    final ts = await _chat.loadScrollLastTs(_groupId);
    if (!mounted) return;
    _savedScrollOffset = px;
    _savedWasNearBottom = nearBottom;
    _savedLastMessageTs = ts;
  }

  Future<void> _loadRecentColors() async {
    final ints = await _chat.loadRecentColors();
    if (mounted) {
      setState(() => _recentColors = ints.map((i) => Color(i)).toList());
    }
  }

  /// Фиксируем ts последнего прочтения ДО того, как markRead его перезапишет —
  /// нужно для разделителя «Новые сообщения».
  final Completer<int> _readBeforeOpen = Completer<int>();
  Future<void> _captureUnreadAnchor() async {
    var ts = 0;
    try {
      ts = await _chat.lastReadTs(_groupId);
    } finally {
      if (!_readBeforeOpen.isCompleted) _readBeforeOpen.complete(ts);
    }
    if (mounted) setState(() => _openLastRead = ts);
  }

  /// Слушаем статусы прочтения партнёра(ов) для галочек ✓/✓✓ на своих
  /// сообщениях. «Прочитано» = минимальный ts среди всех, кроме меня.
  void _watchPartnerReads() {
    _readsSub = _chat.watchReads(_groupId).listen((reads) {
      if (!mounted) return;
      int? minOthers;
      reads.forEach((uid, ts) {
        if (uid == _myUid) return;
        minOthers = (minOthers == null || ts < minOthers!) ? ts : minOthers;
      });
      final next = minOthers ?? 0;
      if (next != _partnerReadTs) setState(() => _partnerReadTs = next);
    }, onError: (e) => debugPrint('watchReads error: $e'));
  }

  Future<void> _loadBackground() async {
    final path = await _chat.backgroundPath(_groupId);
    if (!mounted) return;
    if (path != null && File(path).existsSync()) {
      setState(() => _bgPath = path);
    } else if (path != null) {
      // Файл пропал (очистка кэша/переустановка) — сбрасываем.
      await _chat.clearBackground(_groupId);
    }
    // Общий фон пары приезжает с сервера и перекрывает локальный. Читается
    // всегда: пока запрос сидел внутри ветки «свой файл есть», у того, кто
    // своего фона не ставил, общий не появлялся никогда.
    final url = await _chat.sharedBackground(_groupId);
    if (mounted && url != _sharedBgUrl) setState(() => _sharedBgUrl = url);
  }

  @override
  void dispose() {
    _onlineSub?.cancel();
    _onlineNotifier.dispose();
    if (PbPushService.activeChatGroupId == _groupId) {
      PbPushService.activeChatGroupId = null;
    }
    _clockTick?.cancel();
    _readsSub?.cancel();
    _pinsSub?.cancel();
    _typingStopTimer?.cancel();
    _chat.setTyping(_groupId, false);
    // Сохраняем точную позицию выхода — вернёмся ровно сюда при перезаходе.
    if (_scrollController.hasClients) {
      final pos = _scrollController.position;
      _chat.saveScrollOffset(
        _groupId,
        pos.pixels,
        nearBottom: pos.maxScrollExtent - pos.pixels < 160,
        lastMessageTs: _lastMessageTs,
      );
    }
    _scrollController.removeListener(_onScroll);
    // Запись не должна пережить экран: уходя с открытым микрофоном, палец с
    // кнопки уже не поднимут.
    _voiceElapsedSub?.cancel();
    _voiceLevelsSub?.cancel();
    _voiceLimitSub?.cancel();
    _voiceElapsed.dispose();
    _voiceLevels.dispose();
    if (_recording) unawaited(VoiceRecorderService.instance.cancel());
    _noteElapsedSub?.cancel();
    _noteLimitSub?.cancel();
    _noteFinishedSub?.cancel();
    _voiceFinishedSub?.cancel();
    _noteElapsed.dispose();
    // Камера не должна пережить экран: иначе индикатор съёмки горит дальше.
    unawaited(NoteRecorderService.instance.release());
    NotePlayerService.instance.stop();
    VoicePlayerService.instance.stop();
    _controller.dispose();
    _scrollController.dispose();
    _fxRetry?.cancel();
    _fxQueue.dispose();
    _fx.dispose();
    _focusNode.dispose();
    if (_lastMessageTs > 0) _chat.markRead(_groupId, _lastMessageTs);
    super.dispose();
  }

  // ── Пагинация истории ───────────────────────────────────────────────────────

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    // Эффект стикера едет за лентой.
    _fx.scrolled(pos.pixels);
    // Долистали до стикера, который ещё не показался, — играет.
    _fxRetry?.cancel();
    _fxRetry = Timer(const Duration(milliseconds: 250), _fxQueue.retryMissed);
    // Кнопка «вниз» — когда заметно отлистали от низа.
    final show = (pos.maxScrollExtent - pos.pixels) > 320;
    if (show != _showScrollDown) setState(() => _showScrollDown = show);
    // Сохраняем позицию (троттлинг) — чтобы при перезаходе вернуть ровно сюда.
    final now = DateTime.now();
    if (now.difference(_lastScrollSave).inMilliseconds >= 400) {
      _lastScrollSave = now;
      _chat.saveScrollOffset(
        _groupId,
        pos.pixels,
        nearBottom: pos.maxScrollExtent - pos.pixels < 160,
        lastMessageTs: _lastMessageTs,
      );
    }
    // Пагинация: у начала ленты подгружаем старые.
    if (_loadingMore || !_hasMore) return;
    if (pos.pixels <= pos.minScrollExtent + 80) _loadMore();
  }

  /// Плавно вернуться к последнему сообщению (кнопка-стрелка «вниз»).
  void _jumpToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController
        .animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        )
        .then((_) {
          // Контент мог дорасти за время анимации (подгрузка/раскрытие пузырей) —
          // добиваем до фактического низа, чтобы остановиться ровно на последнем
          // сообщении, а не «где-то рядом».
          if (_scrollController.hasClients) {
            _scrollController.jumpTo(
              _scrollController.position.maxScrollExtent,
            );
          }
        });
  }

  void _loadMore() {
    _loadingMore = true;
    // Запоминаем расстояние от низа: контент добавится сверху, и так вьюпорт
    // не «прыгнет» после расширения окна.
    if (_scrollController.hasClients) {
      final pos = _scrollController.position;
      _retainFromBottom = pos.maxScrollExtent - pos.pixels;
    }
    setState(() {
      _limit += _kPageSize;
      _messagesStream = _chat.watchMessages(_groupId, limit: _limit);
    });
  }

  /// Управление прокруткой после отрисовки очередного среза сообщений.
  void _afterMessagesLayout() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;

    // Подгрузили старые — восстанавливаем позицию (держим расстояние от низа).
    if (_loadingMore) {
      if (_retainFromBottom != null) {
        final target = (pos.maxScrollExtent - _retainFromBottom!).clamp(
          0.0,
          pos.maxScrollExtent,
        );
        _scrollController.jumpTo(target);
      }
      _loadingMore = false;
      _retainFromBottom = null;
      return;
    }

    // Первая отрисовка: восстанавливаем сохранённую позицию — ровно туда, где
    // человек вышел. Нет сохранённой → встаём в самый низ (+ маркер «Новые»).
    if (!_didInitialScroll) {
      _didInitialScroll = true;
      _autoScrolledTs = _lastMessageTs;
      final where = chatOpenPosition(
        savedOffset: _savedScrollOffset,
        savedWasNearBottom: _savedWasNearBottom,
        hasUnread: _hasUnreadMarker,
        newMessagesSinceExit:
            _savedLastMessageTs > 0 && _lastMessageTs > _savedLastMessageTs,
      );
      switch (where) {
        case ChatOpenPosition.savedOffset:
          _stick.active = false;
          _scrollController.jumpTo(
            _savedScrollOffset!.clamp(0.0, pos.maxScrollExtent),
          );
        case ChatOpenPosition.unreadMarker:
          // Низ держим, пока маркер не построен: прокрутка к нему флаг снимет.
          _stick.active = true;
          _scrollController.jumpTo(pos.maxScrollExtent);
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _scrollToUnread(),
          );
        case ChatOpenPosition.bottom:
          _stick.active = true;
          _scrollController.jumpTo(pos.maxScrollExtent);
      }
      // Изначально видимые баблы уже проиграли «влёт» — дальше (при скролле)
      // сообщения появляются без анимации.
      Future.delayed(const Duration(milliseconds: 1000), () {
        if (mounted) _playEntrance = false;
      });
      return;
    }

    // Только при ДЕЙСТВИТЕЛЬНО новом сообщении. Иначе любой ребилд (ответ на
    // старое сообщение, «печатает», баннер композера, клавиатура) дёргал бы
    // камеру вниз — сравниваем ts последнего сообщения с тем, под который уже
    // скроллили.
    if (_lastMessageTs <= _autoScrolledTs) return;
    _autoScrolledTs = _lastMessageTs;

    // Новое сообщение: прокручиваем вниз, только если пользователь уже у низа
    // или это его собственное сообщение (как в мессенджерах).
    final nearBottom = pos.maxScrollExtent - pos.pixels < 160;
    if (nearBottom || _lastIsMine) {
      _stick.active = true;
      _scrollController.jumpTo(pos.maxScrollExtent);
    }
  }

  /// Плавно показывает маркер «Новые сообщения» у верхнего края, если он
  /// уже построен (находится близко к низу — обычный случай при паре непрочитанных).
  void _scrollToUnread() {
    final ctx = _unreadKey.currentContext;
    if (ctx == null || !_scrollController.hasClients) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.12, // маркер чуть ниже верхнего края вьюпорта
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  /// Записи для «собачки» берём ОТТУДА ЖЕ, откуда лента воспоминаний —
  /// `MemoryRepository.watch`: это локальный кэш плюс живой канал.
  ///
  /// Раньше здесь стоял разовый сетевой запрос из `initState` с `catch → []`.
  /// На айфоне приложение выгружается системой, каждый заход — холодный старт,
  /// и запрос успевал уйти раньше, чем восстанавливалась сессия PocketBase:
  /// отказ проглатывался, список оставался пустым до перезахода в чат, а
  /// панель подсказок при пустом списке не рисовалась вовсе. Со стороны это
  /// выглядело как мёртвая кнопка — «@ собачка не работает».
  void _watchPins() {
    if (_groupId.isEmpty) return;
    _pinsSub = MemoryRepository.instance
        .watch(_groupId)
        .listen(
          (list) {
            if (!mounted) return;
            setState(() => _pins = list);
          },
          onError: (Object e) {
            debugPrint('[Chat] пины не приехали: $e');
          },
        );
  }

  String _memoryLabel(Memory m) {
    return mentionLabel(m);
  }

  // ── @-подсказки ────────────────────────────────────────────────────────────

  /// Пусто ли поле ввода. От этого зависит вид кнопки отправки: тональная в
  /// покое, primary с первым символом.
  bool _hasText = false;

  /// Обычный вид Material вместо нашего: прямые скругления, без хвостиков,
  /// наклона и мордочек. Переключается в меню шапки, хранится локально.
  /// Реакция двойного касания — своя у каждого, выбирается в меню чата.
  String _quickReaction = kDefaultQuickReaction;

  /// Где пришлось второе касание: оттуда выпрыгивает реакция.
  Offset? _doubleTapAt;

  Future<void> _loadQuickReaction() async {
    final v = await UiPrefs.quickReaction();
    if (mounted && v != _quickReaction) setState(() => _quickReaction = v);
  }

  /// Двойное касание: ставит выбранную реакцию или снимает её, если стоит.
  void _quickReact(ChatMsg msg) {
    if (msg.deleted) return;
    final next = quickReactionToggle(
        mine: msg.reactions[_myUid], quick: _quickReaction);
    HapticFeedback.lightImpact();
    _chat.setReaction(groupId: _groupId, messageId: msg.id, emoji: next);
    final at = _doubleTapAt;
    if (next != null && at != null) showReactionBurst(context, next, at);
  }

  /// Поиск по переписке. Найденное сообщение чат подгружает в ленту и
  /// подсвечивает: у давнего сообщения ленту сперва надо дотянуть до него.
  Future<void> _openSearch() async {
    final found = await Navigator.of(context).push<ChatMsg>(MaterialPageRoute(
      builder: (_) => Theme(
        data: ProfileTheme.themeFor(_t),
        child: ChatSearchScreen(groupId: _groupId, myUid: _myUid),
      ),
    ));
    if (found == null || !mounted) return;
    await _jumpTo(found);
  }

  /// «Медиа чата» из меню шапки.
  Future<void> _openChatMedia() async {
    final cs = ProfileTheme.themeFor(_t).colorScheme;
    final repo = ChatMediaRepo.instance;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (ctx) => Theme(
        data: ProfileTheme.themeFor(_t),
        child: ChatMediaScreen(
          myUid: _myUid,
          scheme: cs,
          loadCachedStats: () => repo.cachedStats(_groupId),
          loadStats: () => repo.freshStats(_groupId),
          loadPage: (tab, before) => repo.page(_groupId, tab, before: before),
          // «На этом телефоне» — сколько занимает именно чат.
          phoneBytes: () async => (await StorageUsage.instance.measure())[StorageBucket.chat] ?? 0,
          onOpenVisual: (msg, media, i) => openChatMediaViewer(
            ctx,
            messageId: msg.id,
            items: media,
            index: i,
            author: msg.name,
            at: DateTime.fromMillisecondsSinceEpoch(msg.ts),
            caption: msg.caption,
            mine: msg.uid == _myUid,
            onToMemory: (a) => _attachmentToMemory(msg, a),
            // Из «Медиа чата»: закрыть и его, и показать сообщение в ленте.
            onShowInChat: () {
              Navigator.of(ctx).pop();
              _jumpTo(msg);
            },
          ),
          onOpenFile: _openChatFile,
          onPlay: (msg) {
            final a = chatAudioOf(msg);
            final v = msg.voice;
            if (a != null) {
              _playChatAudio(msg, a);
            } else if (v != null) {
              VoicePlayerService.instance.toggle(messageId: msg.id, url: v.url, knownDuration: v.duration);
            }
          },
          onOpenPlace: (a) => safeLaunchUrl(mapsLinkFor(a.lat, a.lng, a.title, ios: Platform.isIOS)),
          onDelete: (list) async {
            final ok = await AppDialog.confirm(
              ctx,
              message: trKey('ca.deleteSelected').replaceAll('{n}', '${list.length}'),
              confirmLabel: trKey('delete'),
              destructive: true,
            );
            if (!ok) return false;
            for (final m in list) {
              await _chat.delete(groupId: _groupId, messageId: m.id);
            }
            return true;
          },
          onSave: (list) async {
            await saveToGallery(
              ctx,
              title: trKey('ca.mediaTitle'),
              items: [
                for (final m in list)
                  for (final (i, a) in [for (final a in m.attachments) if (a.isVisual && a.isUploaded) a].indexed)
                    SaveItem(
                      memoryId: 'chat_${m.id}',
                      takenAt: DateTime.fromMillisecondsSinceEpoch(m.ts),
                      file: MediaFile(
                          ref: a.url,
                          kind: a.kind == ChatAttachKind.video ? SaveKind.video : SaveKind.photo,
                          index: i),
                    ),
              ],
            );
          },
          onStorage: () => Navigator.of(ctx).push(MaterialPageRoute<void>(
            builder: (_) => SettingsPage(scheme: cs, title: trKey('mem.title'), children: const [StorageSettingsBody()]),
          )),
        ),
      ),
    ));
  }

  Future<void> _jumpTo(ChatMsg m) async {
    if (!_lastMessages.any((x) => x.id == m.id)) {
      final newer = await PbDataService().countChatSince(_groupId, m.ts);
      if (!mounted || newer == null) return;
      final need = newer + 20;
      if (need > _limit) {
        setState(() {
          _limit = need;
          _messagesStream = _chat.watchMessages(_groupId, limit: _limit);
        });
      }
      // Лента приезжает потоком — ждём, пока нужное сообщение в неё попадёт.
      for (var i = 0; i < 40 && mounted; i++) {
        if (_lastMessages.any((x) => x.id == m.id)) break;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      if (!mounted) return;
      await WidgetsBinding.instance.endOfFrame;
    }
    _scrollToMessage(m.id);
  }

  // ── Закреплённые ────────────────────────────────────────────────────────────

  Future<void> _loadPins() async {
    final r = await PbDataService().pinnedChat(_groupId);
    if (!mounted || r == null) return;
    setState(() => _serverPins = r);
  }

  List<ChatMsg> get _chatPins => pinnedMessages(_serverPins, _lastMessages);

  /// Закрепить или открепить из меню сообщения. Полоска после этого снова
  /// показывает самое новое закреплённое.
  Future<void> _togglePin(ChatMsg msg) async {
    if (msg.isPinned) return _unpin(msg);
    HapticFeedback.lightImpact();
    setState(() => _pinIndex = null);
    await _chat.setPinned(msg.id, true);
  }

  Future<void> _unpin(ChatMsg msg) async {
    setState(() {
      _serverPins = [for (final m in _serverPins) if (m.id != msg.id) m];
      _pinIndex = null;
    });
    await _chat.setPinned(msg.id, false);
  }

  /// Касание по полоске: к сообщению, а полоска — к предыдущему закреплённому.
  Future<void> _onPinBarTap(List<ChatMsg> pins, int index) async {
    setState(() => _pinIndex = pinBarNext(index, pins.length));
    await _jumpTo(pins[index]);
  }

  Future<void> _openPinned() async {
    final found = await Navigator.of(context).push<ChatMsg>(MaterialPageRoute(
      builder: (_) => Theme(
        data: ProfileTheme.themeFor(_t),
        child: ChatPinnedScreen(
          pinned: _chatPins,
          myUid: _myUid,
          partnerName: widget.pairData.partnerDisplayName,
          quoteOf: _quoteOf,
          onUnpin: _unpin,
        ),
      ),
      settings: const RouteSettings(name: '/chat_pinned'),
    ));
    if (found == null || !mounted) return;
    await _jumpTo(found);
  }

  Widget _buildPinnedBar() {
    final pins = _chatPins;
    final index = pinBarIndex(_pinIndex, pins.length);
    if (index < 0) return const SizedBox.shrink();
    return Theme(
      data: ProfileTheme.themeFor(_t),
      child: PinnedBar(
        index: index,
        count: pins.length,
        preview: _quoteOf(pins[index]).replaceAll('\n', ' '),
        onTap: () => _onPinBarTap(pins, index),
        onOpenAll: _openPinned,
      ),
    );
  }

  /// Строка «Вы закрепили…» в ленте. Касание ведёт к самому сообщению.
  Widget _buildPinNote(ChatMsg pinned) {
    final cs = ProfileTheme.themeFor(_t).colorScheme;
    final text = _quoteOf(pinned).replaceAll('\n', ' ');
    final short = text.length > 40 ? '${text.substring(0, 40).trimRight()}…' : text;
    final label = pinned.pinnedBy == _myUid
        ? trKey('cpNoteMine').replaceAll('{0}', short)
        : trKey('cpNoteTheirs').replaceAll('{0}', short).replaceAll('{1}', widget.pairData.partnerDisplayName.trim());
    return Center(
      child: GestureDetector(
        onTap: () => _scrollToMessage(pinned.id),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 24),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(14)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.push_pin_rounded, size: 13, color: cs.onPrimaryContainer),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 12.5, color: cs.onPrimaryContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Выбор реакции двойного касания (меню чата).
  Future<void> _pickQuickReaction() async {
    final picked = await showAppSheet<String>(
      context,
      builder: (ctx) => SheetScaffold(
        title: trKey('chatQuickReactionTitle'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: ReactionGrid(
            selected: _quickReaction,
            onPick: (e) => Navigator.of(ctx).pop(e),
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _quickReaction = picked);
    await UiPrefs.setQuickReaction(picked);
  }

  /// Вид пузырей: наш, обычный, наклейка или пиксель (`ChatLook`).
  ChatLook _look = ChatLook.cozy;
  bool get _materialLook => _look == ChatLook.material;

  // ── Запись голосового ──
  /// Идёт запись: панель ввода уступает место полосе с таймером и волной.
  bool _recording = false;

  /// Палец убран, запись продолжается — «руки свободны».
  bool _voiceLocked = false;

  /// Что случится, если отпустить палец прямо сейчас.
  VoiceGesture _voiceGesture = VoiceGesture.recording;

  /// Таймер и волна записи. Отдельные нотифаеры, а не поля состояния: замеры
  /// идут каждые 60 мс, и setState на каждый тик перестраивал весь чат вместе
  /// со списком сообщений — интерфейс проседал до кадра в секунду.
  final ValueNotifier<Duration> _voiceElapsed = ValueNotifier<Duration>(
    Duration.zero,
  );
  final ValueNotifier<List<double>> _voiceLevels = ValueNotifier<List<double>>(
    const [],
  );
  StreamSubscription<Duration>? _voiceElapsedSub;
  StreamSubscription<List<double>>? _voiceLevelsSub;
  StreamSubscription<void>? _voiceLimitSub;

  // ── Съёмка фигурки ──
  /// Кнопка справа снимает фигурку, а не пишет голос. Переключается коротким
  /// касанием той же кнопки и запоминается на устройстве.
  bool _noteMode = false;

  /// Идёт съёмка: поверх чата стоит экран камеры.
  bool _noteRecording = false;
  bool _notePaused = false;
  bool _noteLocked = false;
  VoiceGesture _noteGesture = VoiceGesture.recording;

  /// Выбранная форма и зеркало превью.
  ///
  /// Зеркало по умолчанию выключено: плагин камеры на Android уже отдаёт кадр
  /// как есть, и наш разворот делал из превью зеркало, а из записи — нет.
  /// Человек снимал одно, а отправлял другое. Кнопка на месте: кому привычнее
  /// видеть себя как в зеркале, включает её сам.
  NoteShape _noteShape = kNoteShapes.first;
  bool _noteMirrored = false;

  /// Причина, по которой снимать нельзя. Держится, пока экран камеры открыт.
  String? _noteError;

  /// Камера уже поднимается — второй заход только помешает.
  bool _noteWarming = false;

  /// Камера живёт в сервисе; здесь только ссылка для превью.
  CameraController? _noteCamera;

  /// Таймер съёмки — своим нотифаером, как у голосовых: тик каждые 60 мс не
  /// должен перестраивать чат.
  final ValueNotifier<Duration> _noteElapsed = ValueNotifier<Duration>(
    Duration.zero,
  );
  StreamSubscription<Duration>? _noteElapsedSub;
  StreamSubscription<void>? _noteLimitSub;

  /// Досмотренный кружок включает следующий непросмотренный кружок партнёра.
  StreamSubscription<String>? _noteFinishedSub;

  /// Дослушанное голосовое включает следующее непрослушанное голосовое
  /// партнёра — так же, как кружки.
  StreamSubscription<String>? _voiceFinishedSub;

  Future<void> _onVoiceFinished(String id) async {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    // Дослушали песню — следующая песня ниже по ленте, голосовые не трогаем.
    final finished = _lastMessages.where((m) => m.id == id).firstOrNull;
    if (finished != null && chatAudioOf(finished) != null) {
      final nextSong = nextChatAudio(_lastMessages, finishedId: id);
      final a = nextSong == null ? null : chatAudioOf(nextSong);
      if (nextSong != null && a != null) await _playChatAudio(nextSong, a);
      return;
    }
    final next = nextUnheardVoice(_lastMessages, finishedId: id, myUid: _myUid);
    final voice = next?.voice;
    if (next == null || voice == null) return;
    // Следующее далеко за экраном — не тащим ленту, включат руками.
    final ctx = _keyFor(next.id).currentContext;
    if (ctx == null) return;
    await Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      alignment: 0.5,
    );
    if (!mounted) return;
    await VoicePlayerService.instance.toggle(
      messageId: next.id,
      url: voice.url,
      knownDuration: voice.duration,
    );
  }

  Future<void> _onNoteFinished(String id) async {
    if (!mounted) return;
    // Поверх открыт полный экран — он листает кружки сам, лента не дёргается.
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    final next = nextUnseenNote(_lastMessages, finishedId: id, myUid: _myUid);
    final note = next?.note;
    if (next == null || note == null) return;
    // Следующий далеко за экраном (его ещё не построили) — не тащим ленту
    // через полпереписки, человек включит его сам.
    final ctx = _keyFor(next.id).currentContext;
    if (ctx == null) return;
    final player = NotePlayerService.instance;
    final sound = !player.state.muted;
    await Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      alignment: 0.5,
    );
    if (!mounted) return;
    await player.open(
      messageId: next.id,
      url: note.url,
      knownDuration: note.duration,
      sound: sound,
    );
  }

  Future<void> _loadChatLook() async {
    final value = await UiPrefs.chatLook();
    if (!mounted || value == _look) return;
    setState(() => _look = value);
  }

  /// Узор фона. Картинка (общая у пары или своя) всегда перекрывает узор —
  /// если фон выбрали осознанно, показываем именно его.
  ChatBackground _bgPattern = kDefaultChatBackground;

  Future<void> _loadChatBackground() async {
    final value = chatBackgroundFromName(await UiPrefs.chatBackground());
    if (!mounted || value == _bgPattern) return;
    setState(() => _bgPattern = value);
  }

  void _onTextChanged() {
    _emitTyping();
    final text = _controller.text;
    // Перерисовываем панель только на переходе «пусто ↔ непусто», а не на
    // каждой букве: кнопка меняется один раз, гонять build незачем.
    final hasText = text.trim().isNotEmpty;
    if (hasText != _hasText) setState(() => _hasText = hasText);
    final sel = _controller.selection.baseOffset;
    if (sel < 0) {
      if (_mentionQuery != null) setState(() => _mentionQuery = null);
      return;
    }
    // Ищем последний '@' перед курсором без пробела после него.
    final upToCursor = text.substring(0, sel);
    final atIndex = upToCursor.lastIndexOf('@');
    if (atIndex == -1) {
      if (_mentionQuery != null) setState(() => _mentionQuery = null);
      return;
    }
    final afterAt = upToCursor.substring(atIndex + 1);
    if (afterAt.contains(' ') || afterAt.contains('\n')) {
      if (_mentionQuery != null) setState(() => _mentionQuery = null);
      return;
    }
    setState(() => _mentionQuery = afterAt.toLowerCase());
  }

  List<Memory> get _mentionResults {
    final q = _mentionQuery;
    if (q == null) return const [];
    return mentionMatches(_pins, q);
  }

  /// Вставляет '@' в конец и открывает список пинов (кнопка-скрепка).
  void _triggerPinPicker() {
    _controller.value = mentionTriggerValue(_controller.text);
    _focusNode.requestFocus();
    setState(() => _mentionQuery = '');
  }

  void _selectMention(Memory m) {
    // Убираем '@query' из поля и прикрепляем пин.
    final text = _controller.text;
    final sel = _controller.selection.baseOffset;
    final upToCursor = text.substring(0, sel);
    final atIndex = upToCursor.lastIndexOf('@');
    if (atIndex != -1) {
      final newText = text.substring(0, atIndex) + text.substring(sel);
      _controller.text = newText;
      _controller.selection = TextSelection.collapsed(offset: atIndex);
    }
    setState(() {
      _attachedPin = m;
      _mentionQuery = null;
    });
  }

  // ── Отправка / редактирование ───────────────────────────────────────────────

  // ── Голосовые ──────────────────────────────────────────────────────────────

  /// Палец лёг на микрофон. Ошибку показываем сразу: держать кнопку впустую,
  /// не понимая, пишется ли, — худшее из состояний.
  Future<void> _startVoice() async {
    final s = LocaleService.current;
    try {
      await VoiceRecorderService.instance.start();
    } on VoiceRecordException catch (e) {
      if (!mounted) return;
      _toast(
        e.reason == VoiceRecordError.noPermission
            ? s.voiceNoPermission
            : s.voiceFailed,
      );
      return;
    }
    if (!mounted) {
      await VoiceRecorderService.instance.cancel();
      return;
    }
    setState(() {
      _recording = true;
      _voiceLocked = false;
      _voiceGesture = VoiceGesture.recording;
    });
    _voiceElapsed.value = Duration.zero;
    _voiceLevels.value = const [];
    final rec = VoiceRecorderService.instance;
    _voiceElapsedSub = rec.elapsed.listen((d) {
      if (mounted) _voiceElapsed.value = d;
    });
    _voiceLevelsSub = rec.levels.listen((l) {
      if (mounted) _voiceLevels.value = l;
    });
    // Дошли до трёх минут — не обрываем молча, а отправляем записанное.
    _voiceLimitSub = rec.autoStopped.listen((_) {
      if (!mounted) return;
      _toast(s.voiceLimitReached);
      _finishVoice(cancelled: false);
    });
  }

  // ── Фигурки ────────────────────────────────────────────────────────────────

  /// Читает, чем человек снимал в прошлый раз: голосом или фигуркой, и какой
  /// формы была фигурка.
  Future<void> _loadNoteMode() async {
    final mode = await UiPrefs.chatNoteMode();
    final shapeId = await UiPrefs.chatNoteShape();
    if (!mounted) return;
    final saved = noteShapeById(shapeId);
    setState(() {
      _noteMode = mode;
      // Плюс мог кончиться с прошлой съёмки — тогда возвращаем круг, а не
      // открываем экран съёмки с формой, которой человек больше не владеет.
      _noteShape =
          PlusAccess.ownsNoteShape(
            id: saved.id,
            gate: PlusService.instance.gate,
          )
          ? saved
          : kNoteShapes.first;
    });
    // Камеру при входе в чат НЕ поднимаем, даже если режим фигурки сохранён:
    // иначе индикатор съёмки загорается у всех, кто просто открыл переписку,
    // и батарея тратится на превью, которое никто не смотрит. Она поднимется
    // при первом удержании кнопки — за двести миллисекунд порога и первые
    // кадры оверлея это незаметно.
  }

  /// Короткое касание кнопки меняет режим. Камеру поднимаем заранее: иначе
  /// первая съёмка начинается через полсекунды после нажатия, и начало фразы
  /// теряется.
  Future<void> _toggleNoteMode() async {
    if (_recording || _noteRecording) return;
    final next = !_noteMode;
    setState(() {
      _noteMode = next;
      _noteError = null;
    });
    HapticFeedback.selectionClick();
    await UiPrefs.setChatNoteMode(next);
    if (next) {
      await _warmCamera();
    } else {
      await NoteRecorderService.instance.release();
      if (mounted) setState(() => _noteCamera = null);
    }
  }

  /// Поднимает камеру и запоминает ссылку для превью.
  ///
  /// Ошибку гасим ПЕРЕД попыткой: прошлый отказ (человек не сразу нажал
  /// «Разрешить») не должен держать экран в состоянии «камера не открылась»
  /// навсегда.
  Future<void> _warmCamera() async {
    if (_noteWarming) return;
    _noteWarming = true;
    if (_noteError != null && mounted) setState(() => _noteError = null);
    try {
      final c = await NoteRecorderService.instance.prepare();
      if (!mounted) return;
      setState(() {
        _noteCamera = c;
        _noteError = null;
      });
    } on NoteRecordException catch (e) {
      if (!mounted) return;
      setState(() {
        _noteCamera = null;
        _noteError = _noteErrorText(e.reason);
      });
    } finally {
      _noteWarming = false;
    }
  }

  /// Кнопка «Повторить» на экране съёмки: человек нажал «Разрешить» в
  /// системном окне и хочет продолжить, не выходя из чата.
  Future<void> _retryCamera() async {
    await _warmCamera();
    if (!mounted || _noteError != null || !_noteRecording) return;
    await _startNoteCapture();
  }

  String _noteErrorText(NoteRecordError reason) {
    final s = LocaleService.current;
    return switch (reason) {
      NoteRecordError.noPermission => s.noteNoCameraPermission,
      NoteRecordError.busy => s.noteCameraBusy,
      NoteRecordError.noCamera => s.noteCameraFailed,
      NoteRecordError.failed => s.noteCameraFailed,
    };
  }

  /// Палец лёг на кнопку в режиме фигурки: показываем камеру и снимаем.
  Future<void> _startNote() async {
    setState(() {
      _noteRecording = true;
      _notePaused = false;
      _noteLocked = false;
      _noteGesture = VoiceGesture.recording;
    });
    _noteElapsed.value = Duration.zero;
    if (_noteCamera == null || !(_noteCamera?.value.isInitialized ?? false)) {
      await _warmCamera();
    }
    if (!mounted || !_noteRecording) return;
    if (_noteError != null) return; // экран уже объясняет, почему нельзя
    await _startNoteCapture();
  }

  /// Сама съёмка — отдельно от подъёма камеры: к ней возвращается кнопка
  /// «Повторить», когда разрешение выдали не с первого раза.
  Future<void> _startNoteCapture() async {
    final rec = NoteRecorderService.instance;
    try {
      await rec.start();
    } on NoteRecordException catch (e) {
      if (!mounted) return;
      setState(() => _noteError = _noteErrorText(e.reason));
      return;
    }
    _noteElapsedSub = rec.elapsed.listen((d) {
      if (mounted) _noteElapsed.value = d;
    });
    // Уткнулись в предел — не обрываем молча, а отправляем снятое.
    _noteLimitSub = rec.autoStopped.listen((_) {
      if (!mounted) return;
      _toast(LocaleService.current.noteLimitReached);
      _finishNote(cancelled: false);
    });
  }

  void _onNoteGesture(VoiceGesture g) {
    if (!mounted || !_noteRecording) return;
    setState(() => _noteGesture = g);
  }

  Future<void> _endNote({required bool cancelled, required bool locked}) async {
    if (!_noteRecording) return;
    if (locked && !cancelled) {
      setState(() {
        _noteLocked = true;
        _noteGesture = VoiceGesture.recording;
      });
      return;
    }
    await _finishNote(cancelled: cancelled);
  }

  /// Останавливает съёмку и либо отправляет фигурку, либо стирает снятое.
  Future<void> _finishNote({required bool cancelled}) async {
    final rec = NoteRecorderService.instance;
    await _noteElapsedSub?.cancel();
    await _noteLimitSub?.cancel();
    _noteElapsedSub = null;
    _noteLimitSub = null;

    if (cancelled) {
      await rec.cancel();
      if (mounted) {
        setState(() {
          _noteRecording = false;
          _notePaused = false;
          _noteLocked = false;
          _noteElapsed.value = Duration.zero;
        });
      }
      return;
    }

    final capture = await rec.stop();
    if (mounted) {
      setState(() {
        _noteRecording = false;
        _notePaused = false;
        _noteLocked = false;
        _noteElapsed.value = Duration.zero;
      });
    }
    if (capture == null) return;
    if (capture.duration < NoteRecorderService.minDuration) {
      if (mounted) _toast(LocaleService.current.noteTooShort);
      return;
    }

    final reply = _replyingTo;
    final ok = await _chat.sendNote(
      groupId: _groupId,
      senderName: widget.myDisplayName,
      capture: capture,
      shapeId: _noteShape.id,
      replyToId: reply?.id,
      replyToName: reply?.name,
      replyToText: reply == null ? null : _quoteOf(reply),
    );
    if (!mounted) return;
    if (ok) {
      setState(() => _replyingTo = null);
      _jumpToBottom();
    } else {
      _toast(LocaleService.current.noteFailed);
    }
  }

  /// Текст цитаты для ответа: у голосового и фигурки его нет, поэтому
  /// подписываем длительностью.
  String _quoteOf(ChatMsg m) {
    final s = LocaleService.current;
    if (m.isVoice) return ChatService.voiceQuote(m, s.voiceMessage);
    if (m.isNote) return ChatService.noteQuote(m, s.noteMessage);
    return m.text;
  }

  Future<void> _setNoteShape(NoteShape shape) async {
    if (shape.id == _noteShape.id) return;
    // Форма под замком: показываем витрину прямо поверх съёмки. Съёмку при
    // этом не рвём — человек закроет лист и продолжит снимать кругом.
    if (!PlusAccess.ownsNoteShape(
      id: shape.id,
      gate: PlusService.instance.gate,
    )) {
      HapticFeedback.lightImpact();
      await showPlusPromoSheet(context);
      return;
    }
    setState(() => _noteShape = shape);
    HapticFeedback.selectionClick();
    await UiPrefs.setChatNoteShape(shape.id);
  }

  Future<void> _flipNoteCamera() async {
    final rec = NoteRecorderService.instance;
    // Превью снимаем ДО переключения: вне записи `switchCamera` уничтожает
    // нынешний контроллер, а тот продолжает будить своих слушателей —
    // `CameraPreview` на мёртвом контроллере роняет экран съёмки
    // (CameraException(Disposed CameraController), Bugsink 29.08.2026).
    // На записи контроллер ЖИВОЙ, ему меняют сенсор на ходу: гасить превью
    // там значит моргать чёрным посреди съёмки.
    if (!rec.isRecording) setState(() => _noteCamera = null);
    final c = await rec.switchCamera();
    if (!mounted) return;
    setState(() => _noteCamera = c);
  }

  Future<void> _toggleNoteTorch() async {
    await NoteRecorderService.instance.toggleTorch();
    if (mounted) setState(() {});
  }

  Future<void> _toggleNotePause() async {
    final rec = NoteRecorderService.instance;
    if (rec.isPaused) {
      await rec.resume();
    } else {
      await rec.pause();
    }
    if (mounted) setState(() => _notePaused = rec.isPaused);
  }

  void _openNoteViewer(ChatMsg msg) {
    // В просмотр уходит вся переписка фигурками, а не одно сообщение: свайп
    // вбок листает соседние, не выкидывая человека обратно в ленту.
    final notes = _lastMessages
        .where((m) => m.isNote && !m.deleted)
        .toList(growable: false);
    final at = notes.indexWhere((m) => m.id == msg.id);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NoteViewerScreen(
          notes: at >= 0 ? notes : [msg],
          index: at >= 0 ? at : 0,
          myUid: _myUid,
        ),
      ),
    );
  }

  void _onVoiceGesture(VoiceGesture g) {
    if (!mounted || !_recording) return;
    setState(() => _voiceGesture = g);
  }

  /// Палец подняли. [locked] — запись остаётся идти без пальца.
  Future<void> _endVoice({
    required bool cancelled,
    required bool locked,
  }) async {
    if (!_recording) return;
    if (locked && !cancelled) {
      setState(() {
        _voiceLocked = true;
        _voiceGesture = VoiceGesture.recording;
      });
      return;
    }
    await _finishVoice(cancelled: cancelled);
  }

  /// Останавливает запись и либо отправляет её, либо стирает.
  Future<void> _finishVoice({required bool cancelled}) async {
    final rec = VoiceRecorderService.instance;
    await _voiceElapsedSub?.cancel();
    await _voiceLevelsSub?.cancel();
    await _voiceLimitSub?.cancel();
    _voiceElapsedSub = null;
    _voiceLevelsSub = null;
    _voiceLimitSub = null;

    if (cancelled) {
      await rec.cancel();
      if (mounted) {
        setState(() {
          _recording = false;
          _voiceLocked = false;
        });
      }
      return;
    }

    final capture = await rec.stop();
    if (mounted) {
      setState(() {
        _recording = false;
        _voiceLocked = false;
        _voiceElapsed.value = Duration.zero;
        _voiceLevels.value = const [];
      });
    }
    if (capture == null) return;
    if (capture.duration < VoiceRecorderService.minDuration) {
      if (mounted) _toast(LocaleService.current.voiceTooShort);
      return;
    }

    final reply = _replyingTo;
    final ok = await _chat.sendVoice(
      groupId: _groupId,
      senderName: widget.myDisplayName,
      capture: capture,
      replyToId: reply?.id,
      replyToName: reply?.name,
      replyToText: reply == null
          ? null
          : (reply.isVoice
                ? ChatService.voiceQuote(
                    reply,
                    LocaleService.current.voiceMessage,
                  )
                : reply.text),
    );
    if (!mounted) return;
    if (ok) {
      setState(() => _replyingTo = null);
      _jumpToBottom();
    } else {
      _toast(LocaleService.current.voiceFailed);
    }
  }

  Future<void> _send({int? deliverAt}) async {
    // Защита от повторной отправки: при плохой сети await может «висеть»,
    // и повторный тап по кнопке отправил бы дубликат.
    if (_sending) return;
    final text = _controller.text.trim();
    final editing = _editing;
    final pin = _attachedPin;
    final reply = _replyingTo;
    // Подпись к вложениям можно и стереть целиком.
    if (text.isEmpty && pin == null && !(editing?.hasAttachments ?? false)) return;

    // Оптимистично очищаем ввод СРАЗУ (до сети). RTDB с offline-persistence
    // ставит одну запись в очередь и доставит её ровно один раз при реконнекте,
    // поэтому очистка до await безопасна и исключает дубликаты. Клавиатура с
    // недописанным словом может вернуть текст в поле следом — его стирает
    // clearSentText.
    _sending = true;
    clearSentText(_controller, text, () => mounted);
    _stopTyping();
    setState(() {
      _editing = null;
      _attachedPin = null;
      _replyingTo = null;
      _mentionQuery = null;
    });

    try {
      if (editing != null && editing.hasAttachments) {
        await _chat.editCaption(msg: editing, caption: text);
        if (mounted) setState(_restoreStyleSnap);
      } else if (editing != null) {
        await _chat.edit(
          groupId: _groupId,
          messageId: editing.id,
          newText: text,
          face: _selectedFace?.name,
          color: _selectedColor?.toARGB32(),
          textColor: _selectedTextColor?.toARGB32(),
          faceX: _selectedFace == null ? null : _selectedFaceX,
          faceY: _selectedFace == null ? null : _selectedFaceY,
        );
        if (mounted) setState(_restoreStyleSnap);
      } else {
        final ok = await _chat.send(
          groupId: _groupId,
          senderName: widget.myDisplayName,
          text: text.isEmpty ? '📌' : text,
          pinId: pin?.id,
          pinTitle: pin != null ? _memoryLabel(pin) : null,
          pinThumb: pin != null ? _memoryThumb(pin) : null,
          replyToId: reply?.id,
          replyToName: reply?.name,
          replyToText: reply == null ? null : _replyQuoteText(reply),
          face: _selectedFace?.name, // выбранное автором лицо (липкое)
          color: _selectedColor?.toARGB32(),
          textColor: _selectedTextColor?.toARGB32(),
          faceX: _selectedFace == null ? null : _selectedFaceX,
          faceY: _selectedFace == null ? null : _selectedFaceY,
          deliverAt: deliverAt,
        );
        if (!ok && mounted) {
          // Сообщение не сохранилось (у мигрированной группы Supabase —
          // единственное хранилище, офлайн-очереди как у RTDB нет). Возвращаем
          // ввод, чтобы текст не потерялся и можно было повторить отправку.
          _controller.text = text;
          _controller.selection = TextSelection.collapsed(offset: text.length);
          setState(() {
            _attachedPin = pin;
            _replyingTo = reply;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(LocaleService.current.chatSendFailed)),
          );
        }
      }
    } finally {
      _sending = false;
    }
  }

  /// Текст цитаты в ответе. У голосового текста нет — подписываем его словом
  /// и длительностью, иначе ответ выглядел бы пустым.
  String _replyQuoteText(ChatMsg reply) {
    if (reply.deleted) return LocaleService.current.chatDeletedPlaceholder;
    if (reply.isVoice) {
      return ChatService.voiceQuote(reply, LocaleService.current.voiceMessage);
    }
    return reply.text.isNotEmpty ? reply.text : (reply.pinTitle ?? '📌');
  }

  // ── Скрепка: фото и видео ──────────────────────────────────────────────────

  /// Лист скрепки. Пока он открыт, скрепка повёрнута крестиком.
  Future<void> _openAttach() async {
    if (_recording || _attachOpen) return;
    FocusScope.of(context).unfocus();
    final cs = ProfileTheme.themeFor(_t).colorScheme;
    // Отправленные раньше стикеры «Новыми» уже не считаются.
    unawaited(StickerCatalog.instance.markUsed(sentStickerIds(_allMessages, _myUid)));
    setState(() => _attachOpen = true);
    final choice = await showAttachSheet(
      context,
      partnerName: widget.pairData.partnerDisplayName,
      scheme: cs,
      plus: PlusService.instance.active,
      onSticker: (s) => _sendSticker(s),
    );
    if (!mounted) return;
    setState(() => _attachOpen = false);
    switch (choice) {
      case AttachChoice.photos:
        await _attachFromGallery();
      case AttachChoice.camera:
        await _attachFromCamera();
      case AttachChoice.memory:
        _triggerPinPicker();
      case AttachChoice.file:
        await _attachFile();
      case AttachChoice.place:
        await _attachPlace();
      case AttachChoice.song:
        await _attachSong();
      case null:
        break;
    }
  }

  /// Стикер Ту (16.12.2026): эффект на весь экран — с Togetherly+, у
  /// бесплатных и при первой отправке платного (25.12.2026); дальше платный
  /// уходит живым Ту без эффекта, одна строка подсказки. Сервер снимает
  /// платный эффект сам, решение здесь — только для подсказки и для показа
  /// у отправителя.
  Future<void> _sendSticker(ChatStickerInfo s) async {
    final catalog = StickerCatalog.instance;
    final plus = PlusService.instance.active;
    final plays = plus || catalog.playsFree(s.id);
    final firstFree = plays && !plus && stickerFxNeedsPlus(s.id);
    final att = ChatAttachment(kind: ChatAttachKind.sticker, sid: s.id, fx: plays ? s.id : '', once: firstFree);
    final reply = _replyingTo;
    setState(() => _replyingTo = null);
    final id = await _chat.sendAttachments(
      groupId: _groupId,
      senderName: widget.myDisplayName,
      items: [PendingAttachment(kind: att.kind, att: att)],
      replyToId: reply?.id,
      replyToName: reply?.name,
      replyToText: reply == null ? null : _replyQuoteText(reply),
    );
    if (!mounted) return;
    if (id == null) {
      _toast(LocaleService.current.chatSendFailed);
      return;
    }
    unawaited(catalog.markUsed([s.id]));
    _jumpToBottom();
    // Подсказка про Togetherly+ — один раз за вход в чат: строка и кнопка.
    // На каждую отправку она стала бы надоедать.
    if (firstFree) {
      unawaited(catalog.markTried(s.id));
      if (_firstFxTipShown) return;
      _firstFxTipShown = true;
      await _fxFinished(id);
      if (mounted) _stickerTip(trKey('st.tipFirst'));
    } else if (!plays && !_stickerTipShown) {
      _stickerTipShown = true;
      _stickerTip(trKey('st.tipPlain'));
    }
  }

  bool _stickerTipShown = false;
  bool _firstFxTipShown = false;

  /// Дождаться, пока эффект сообщения доиграет: подсказка поверх него
  /// мешала бы смотреть. Перед ним в очереди может стоять стикер партнёра,
  /// поэтому ждём до 20 секунд. «Меньше движения» — сам не играет.
  Future<void> _fxFinished(String msgId) async {
    if (MediaQuery.of(context).disableAnimations) return;
    final done = Completer<void>();
    var started = false;
    void watch() {
      if (_fx.playing.value == msgId) {
        started = true;
      } else if (started && !done.isCompleted) {
        done.complete();
      }
    }

    _fx.playing.addListener(watch);
    watch();
    await Future.any([done.future, Future<void>.delayed(const Duration(seconds: 20))]);
    _fx.playing.removeListener(watch);
  }

  void _stickerTip(String text) {
    final cs = ProfileTheme.themeFor(_t).colorScheme;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: trKey('st.badgePlus'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => PlusScreen(scheme: cs)),
          ),
        ),
      ),
    );
  }

  /// Описать выбранное системным окном и отсеять видео длиннее предела.
  Future<List<PickedMedia>> _describe(List<XFile> files) async {
    final described = await Future.wait([
      for (final f in files) describePicked(f.path, name: f.name, mime: f.mimeType),
    ]);
    final media = described.whereType<PickedMedia>().toList();
    final limits = await ChatLimits.instance.get();
    final r = dropTooLong(media, videoMinutes: limits.videoMin);
    if (r.dropped > 0) {
      ChatHaptics.error();
      _toast(trKey('ca.videoTooLong').replaceAll('{min}', '${limits.videoMin}'));
    }
    return r.kept;
  }

  /// Системное окно выбора — без доступа ко всей галерее, как в
  /// воспоминаниях: человек отдаёт только то, что выбрал.
  Future<List<PickedMedia>> _pickMedia(int limit) async {
    if (limit <= 0) return const [];
    final files = await safePick(
      () => limit == 1
          ? ImagePicker().pickMedia(requestFullMetadata: false).then((f) => f == null ? null : [f])
          : ImagePicker().pickMultipleMedia(limit: limit, requestFullMetadata: false),
    );
    if (files == null || files.isEmpty) return const [];
    return _describe(files.take(limit).toList());
  }

  Future<void> _attachFromGallery() async {
    final media = await _pickMedia(kMaxVisualAttachments);
    if (media.isEmpty || !mounted) return;
    await _previewAndSend(media);
  }

  Future<void> _attachFromCamera() async {
    final limits = await ChatLimits.instance.get();
    if (!mounted) return;
    final shot = await openChatCamera(context, maxVideo: Duration(minutes: limits.videoMin));
    if (shot == null || !mounted) return;
    final media = await _describe([shot.file]);
    if (media.isEmpty || !mounted) return;
    await _previewAndSend(media);
  }

  /// Окно перед отправкой и сама отправка: альбомом — одним сообщением,
  /// иначе каждое отдельно; ответ цепляется к первому.
  Future<void> _previewAndSend(List<PickedMedia> media) async {
    // Качество по умолчанию — из «Память телефона → Отправлять»; в окне его
    // можно поменять для этой отправки.
    final prefs = await AutoDownloadPrefs.load();
    final net = await currentChatNet();
    if (!mounted) return;
    final quality = prefs.quality.resolve(onMobile: net == ChatNet.mobile || net == ChatNet.roaming);
    final res = await openAttachPreview(
      context,
      items: media,
      quality: quality,
      pickMore: _pickMedia,
      pickLater: _askDeliverAt,
      scheme: ProfileTheme.themeFor(_t).colorScheme,
    );
    if (res == null || !mounted) return;
    final reply = _replyingTo;
    setState(() => _replyingTo = null);
    var first = true;
    for (final batch in attachBatches(res.items, caption: res.caption, album: res.album)) {
      final id = await _chat.sendAttachments(
        groupId: _groupId,
        senderName: widget.myDisplayName,
        items: [for (final m in batch.items) pendingFromPicked(m)],
        caption: batch.caption,
        quality: res.quality,
        spoiler: res.spoiler,
        replyToId: first ? reply?.id : null,
        replyToName: first ? reply?.name : null,
        replyToText: first && reply != null ? _replyQuoteText(reply) : null,
        deliverAt: res.deliverAt,
      );
      if (id == null && mounted) {
        _toast(LocaleService.current.chatSendFailed);
        break;
      }
      first = false;
    }
    if (mounted) _jumpToBottom();
  }

  /// «Файл»: лист с выбором до 10 файлов, каждый уходит отдельным
  /// сообщением, подпись из листа — у последнего.
  Future<void> _attachFile() async {
    final limits = await ChatLimits.instance.get();
    if (!mounted) return;
    // Лист «Файл»: оригиналы фото без сжатия или любые файлы системным окном.
    final res = await showFileSheet(
      context,
      fileMb: limits.fileMb,
      scheme: ProfileTheme.themeFor(_t).colorScheme,
      pickFiles: () async {
        final picked = await safePick(() => FilePicker.platform.pickFiles(allowMultiple: true, withData: false));
        return [
          for (final f in picked?.files ?? const <PlatformFile>[])
            if (f.path != null) (path: f.path!, name: f.name, size: f.size),
        ];
      },
      // «Фото без сжатия»: исходные байты, как сняты (HEIC остаётся HEIC).
      // Выбор фото ImagePicker на iPhone может перекодировать снимок, поэтому
      // здесь окно файлов с выключенным сжатием системы.
      pickPhotos: () async {
        final picked = await safePick(() => FilePicker.platform.pickFiles(
              type: FileType.image,
              allowMultiple: true,
              allowCompression: false,
              compressionQuality: 0,
              withData: false,
            ));
        return [
          for (final f in picked?.files ?? const <PlatformFile>[])
            if (f.path != null) (path: f.path!, name: f.name, size: f.size),
        ];
      },
    );
    if (res == null || res.files.isEmpty || !mounted) return;
    await _sendFiles(res.files, res.caption);
  }

  /// Файлы — каждый отдельным сообщением, подпись у последнего, ответ у
  /// первого. Звук уходит аудио с названием и длительностью из файла.
  Future<void> _sendFiles(List<ChatPickedFile> files, String caption) async {
    final reply = _replyingTo;
    setState(() => _replyingTo = null);
    for (final (i, f) in files.indexed) {
      var pending = pendingFromFile(f);
      if (pending.kind == ChatAttachKind.audio) {
        // Название и длительность из самого файла: в ленте песня, а не
        // «track_01.mp3» без времени.
        try {
          final p = await SoundClipService.instance.probe(f.path).timeout(const Duration(seconds: 5));
          pending = pendingFromFile(f, ms: p.duration.inMilliseconds, title: p.title, artist: p.artist);
        } catch (_) {}
      }
      final last = i == files.length - 1;
      final id = await _chat.sendAttachments(
        groupId: _groupId,
        senderName: widget.myDisplayName,
        items: [pending],
        caption: last ? caption : '',
        replyToId: i == 0 ? reply?.id : null,
        replyToName: i == 0 ? reply?.name : null,
        replyToText: i == 0 && reply != null ? _replyQuoteText(reply) : null,
      );
      if (id == null && mounted) {
        _toast(LocaleService.current.chatSendFailed);
        break;
      }
    }
    if (mounted) _jumpToBottom();
  }

  /// Открыть файл из ленты: скачать с кольцом в пузыре и отдать системе.
  Future<void> _openChatFile(ChatMsg msg, ChatAttachment a) async {
    ChatHaptics.tap();
    final r = await ChatFileService.instance.open(msg.id, a);
    if (!mounted) return;
    switch (r) {
      case ChatFileOpen.ok:
        break;
      case ChatFileOpen.noApp:
        _toast(trKey('ca.fileNoApp'));
      case ChatFileOpen.failed:
        ChatHaptics.error();
        _toast(trKey('ca.fileFailed'));
    }
  }

  /// Песня или аудиофайл: одним плеером с голосовыми, чтобы не звучали разом.
  Future<void> _playChatAudio(ChatMsg msg, ChatAttachment a) async {
    final song = a.kind == ChatAttachKind.song;
    var url = song ? a.preview : a.url;
    // Отрывок Deezer подписан и живёт часы — перед первым включением берём
    // свежий по ссылке на трек. Пауза и продолжение идут без запроса.
    if (song && !VoicePlayerService.instance.isCurrent(msg.id)) {
      final found = FoundSong(title: a.title, artist: a.artist, preview: a.preview, link: a.link);
      if (needsFreshPreview(found)) url = await SongSearch().freshPreview(a.link) ?? url;
    }
    return VoicePlayerService.instance.toggle(
      messageId: msg.id,
      url: url,
      knownDuration: a.ms > 0 ? Duration(milliseconds: a.ms) : null,
      title: a.title.isNotEmpty ? a.title : a.name,
      artist: a.artist,
      cover: a.cover,
      cache: ChatMediaCacheManager.instance,
    );
  }

  /// Пузырь файла, песни или аудио: цитата, сама карточка, подпись и время.
  Widget _buildFileAudioContent(ChatMsg msg, ChatAttachment a, bool isMine, Color fg, Color metaColor) {
    final caption = msg.caption.trim();
    final bubbleMax = MediaQuery.sizeOf(context).width * (msg.reactions.isNotEmpty ? 0.6 : 0.72);
    final width = (bubbleMax - 28).clamp(180.0, 300.0);
    final isAudio = a.kind == ChatAttachKind.song || a.kind == ChatAttachKind.audio;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (msg.replyToId != null) ...[
            _buildReplyQuote(msg, isMine, fg),
            const SizedBox(height: 6),
          ],
          if (isAudio)
            AudioBubble(
              att: a,
              messageId: msg.id,
              foreground: fg,
              accent: _t.primary,
              onPlay: () => _playChatAudio(msg, a),
              onOpenLink: (u) => safeLaunchUrl(u),
            )
          else
            ValueListenableBuilder<Map<String, double>>(
              valueListenable: ChatFileService.instance.progress,
              builder: (context, prog, _) => ListenableBuilder(
                listenable: AttachSendStatus.instance,
                builder: (context, _) {
                  final send = isMine && !a.isUploaded ? AttachSendStatus.instance.of(msg.id) : null;
                  final uploading = isMine && !a.isUploaded && a.url.isNotEmpty;
                  return FileBubble(
                    att: a,
                    foreground: fg,
                    progress: send?.progress ?? prog[msg.id] ?? (uploading ? 0 : null),
                    sending: uploading,
                    onCancel: () => _chat.cancelAttachments(msg.id),
                    onOpen: () => _openChatFile(msg, a),
                  );
                },
              ),
            ),
          if (caption.isNotEmpty) ...[
            const SizedBox(height: 6),
            MdMessageText(caption, style: TextStyle(color: fg, fontSize: 15, height: 1.25)),
          ],
          const SizedBox(height: 4),
          Align(alignment: Alignment.centerRight, child: _metaRow(msg, isMine, metaColor)),
        ],
      ),
    );
  }
  /// «Место»: точка с карты или из «Рядом», либо «Делиться, где я» на срок.
  Future<void> _attachPlace() async {
    final pick = await openChatPlace(
      context,
      memories: [
        for (final m in _pins)
          if (m.latitude != null && m.longitude != null)
            (name: (m.locationName ?? '').isNotEmpty ? m.locationName! : (m.title ?? ''), lat: m.latitude!, lng: m.longitude!),
      ],
      scheme: ProfileTheme.themeFor(_t).colorScheme,
    );
    if (pick == null || !mounted) return;
    final ChatAttachment att;
    switch (pick) {
      case PlacePoint p:
        att = ChatAttachment(kind: ChatAttachKind.place, lat: p.lat, lng: p.lng, title: p.title, addr: p.addr);
      case PlaceLive l:
        final live = LiveLocationService.instance;
        // Сперва доступ и точка, потом срок: иначе без точки доступ остался
        // бы включён весь срок, а сообщение так и не ушло.
        if (!await live.ensurePermission()) {
          if (mounted) _toast(trKey('ca.liveNoAccess'));
          return;
        }
        Position? fix = live.myFix.value ?? await Geolocator.getLastKnownPosition();
        if (fix == null) {
          try {
            fix = await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 10));
          } catch (_) {}
        }
        if (fix == null) {
          if (mounted) _toast(trKey('ca.liveNoFix'));
          return;
        }
        final until = await live.chatTimer.start(
          l.duration,
          turnOn: () => live.setSharingEnabled(true, pairId: _groupId, partnerUid: widget.pairData.partnerUid),
        );
        if (until == null) {
          if (mounted) _toast(trKey('ca.liveNoAccess'));
          return;
        }
        if (!mounted) return;
        att = ChatAttachment(kind: ChatAttachKind.live, lat: fix.latitude, lng: fix.longitude, until: until);
    }
    final reply = _replyingTo;
    setState(() => _replyingTo = null);
    final id = await _chat.sendAttachments(
      groupId: _groupId,
      senderName: widget.myDisplayName,
      items: [PendingAttachment(kind: att.kind, att: att)],
      replyToId: reply?.id,
      replyToName: reply?.name,
      replyToText: reply == null ? null : _replyQuoteText(reply),
    );
    if (id == null && mounted) _toast(LocaleService.current.chatSendFailed);
    if (mounted) _jumpToBottom();
  }

  // ── «Скачивать сразу» ───────────────────────────────────────────────────────

  late final ValueNotifier<bool> _onlineNotifier = ValueNotifier(ConnectivityService.instance.isOnline);
  StreamSubscription<bool>? _onlineSub;

  /// Сообщения, которые уже проверены на автозагрузку за этот вход в чат.
  final Set<String> _prefetched = {};
  AutoDownloadPrefs? _autoPrefs;
  ChatNet? _net;
  DateTime _netAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Вложения партнёра качаются сразу, когда пузырь появился на экране, —
  /// по правилам сети из «Память телефона». Своё и так на телефоне.
  void _maybePrefetch(ChatMsg msg) {
    if (msg.uid == _myUid || msg.deleted || !msg.hasAttachments) return;
    if (!_prefetched.add(msg.id)) return;
    unawaited(_prefetch(msg));
  }

  Future<void> _prefetch(ChatMsg msg) async {
    final p = _autoPrefs ??= await AutoDownloadPrefs.load();
    if (_net == null || DateTime.now().difference(_netAt) > const Duration(minutes: 1)) {
      _net = await currentChatNet();
      _netAt = DateTime.now();
    }
    final net = _net!;
    for (final a in msg.attachments) {
      if (!a.isUploaded || !p.allows(a.kind, a.size, net)) continue;
      switch (a.kind) {
        case ChatAttachKind.photo:
          await StorageImage.prefetch(a.url, cacheManager: ChatMediaCacheManager.instance);
        case ChatAttachKind.file:
          await ChatFileService.instance.prefetch(msg.id, a);
        case ChatAttachKind.video || ChatAttachKind.audio:
          final src = await PbMediaService.instance.resolveUrlAuthed(a.url);
          if (src != null && src.isNotEmpty) {
            await cachedMediaPath(a.url, src, cache: ChatMediaCacheManager.instance);
          }
        default:
          break;
      }
    }
  }

  /// Где этот телефон — для «1,4 км от тебя» под местом партнёра. Только
  /// последняя известная точка и только с уже данным доступом: окно
  /// разрешения ради подписи не открываем.
  LatLng? _myPoint;

  Future<void> _loadMyPoint() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final p = LiveLocationService.instance.myFix.value ?? await Geolocator.getLastKnownPosition();
      if (p != null && mounted) setState(() => _myPoint = LatLng(p.latitude, p.longitude));
    } catch (_) {}
  }

  /// Потоки точек живого места — по сообщению, чтобы перестройка пузыря не
  /// переподписывала его на каждом кадре.
  final Map<String, Stream<LatLng?>> _liveStreams = {};

  Stream<LatLng?> _liveStreamFor(ChatMsg msg, bool isMine) => _liveStreams[msg.id] ??= (isMine
          ? LiveLocationService.instance.watchSelf(_groupId, widget.pairData.partnerUid)
          : LiveLocationService.instance.watchPartner(_groupId, widget.pairData.partnerUid))
      .map((p) => p == null ? null : LatLng(p.lat, p.lng))
      .asBroadcastStream();

  Widget _buildPlaceContent(ChatMsg msg, ChatAttachment a, bool isMine, Color fg, Color metaColor) {
    final bubbleMax = MediaQuery.sizeOf(context).width * (msg.reactions.isNotEmpty ? 0.6 : 0.72);
    final width = (bubbleMax - 2 * kMediaInset).clamp(180.0, 300.0);
    final timer = LiveLocationService.instance.chatTimer;
    void openAt(double lat, double lng) =>
        safeLaunchUrl(mapsLinkFor(lat, lng, a.title, ios: Platform.isIOS));
    void open() => openAt(a.lat, a.lng);
    final name = msg.name.trim().isEmpty ? widget.pairData.partnerDisplayName : msg.name.trim();
    final liveTitle = isMine
        ? trKey('ca.liveTitleMine')
        : trKey(switch (_partnerGender) {
            'female' => 'ca.liveTitleShe',
            'male' => 'ca.liveTitleHe',
            _ => 'ca.liveTitleAny',
          }).replaceAll('{name}', name);
    final me = _myPoint;
    final meters = me == null ? null : const Distance().as(LengthUnit.Meter, me, LatLng(a.lat, a.lng));
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (msg.replyToId != null)
            Padding(padding: const EdgeInsets.fromLTRB(8, 6, 8, 6), child: _buildReplyQuote(msg, isMine, fg)),
          if (a.kind == ChatAttachKind.live)
            LiveBubble(
              att: a,
              foreground: fg,
              title: liveTitle,
              points: _liveStreamFor(msg, isMine),
              onOpen: (p) => openAt(p.latitude, p.longitude),
              // «Остановить» — у своего, пока срок не вышел. Доступ выключает
              // только тот срок, что его включил; срок в сообщении кончается
              // всегда, и у обоих пузырь пишет «больше не делится».
              onStop: isMine
                  ? () async {
                      ChatHaptics.cancel();
                      if (timer.active && timer.until == a.until) await timer.stop();
                      await _chat.endLiveShare(msg);
                      if (mounted) setState(() {});
                    }
                  : null,
            )
          else
            PlaceBubble(att: a, foreground: fg, onOpen: open, meters: isMine ? null : meters),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
            child: Align(alignment: Alignment.centerRight, child: _metaRow(msg, isMine, metaColor)),
          ),
        ],
      ),
    );
  }
  /// «Песня»: поиск и отрывок на 30 с, текст из поля — подписью.
  Future<void> _attachSong() async {
    final pick = await openSongPick(context, scheme: ProfileTheme.themeFor(_t).colorScheme);
    if (pick == null || !mounted) return;
    if (pick.audioFile) {
      // «Выбрать аудиофайл»: песня целиком с телефона, играет в чате.
      final limits = await ChatLimits.instance.get();
      // Только через pickAudioFile: прямой выбор звука на iPhone открыл бы
      // медиатеку Apple Music и уронил приложение (ios_audio_picker_test).
      final picked = await pickAudioFile(allowMultiple: true);
      final files = [
        for (final f in picked?.files ?? const <PlatformFile>[])
          if (f.path != null && f.size > 0 && f.size <= limits.fileBytes) (path: f.path!, name: f.name, size: f.size),
      ].take(10).toList();
      if (files.isEmpty || !mounted) return;
      final caption = _controller.text.trim();
      if (caption.isNotEmpty) clearSentText(_controller, caption, () => mounted);
      await _sendFiles(files, caption);
      return;
    }
    final s = pick.song!;
    final caption = _controller.text.trim();
    if (caption.isNotEmpty) clearSentText(_controller, caption, () => mounted);
    final reply = _replyingTo;
    setState(() => _replyingTo = null);
    final id = await _chat.sendAttachments(
      groupId: _groupId,
      senderName: widget.myDisplayName,
      items: [PendingAttachment(kind: ChatAttachKind.song, att: s.toAttachment())],
      caption: caption,
      replyToId: reply?.id,
      replyToName: reply?.name,
      replyToText: reply == null ? null : _replyQuoteText(reply),
    );
    if (id == null && mounted) _toast(LocaleService.current.chatSendFailed);
    if (mounted) _jumpToBottom();
  }

  String _hm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  /// Когда придёт придержанное: время, а если не сегодня — ещё и «завтра».
  String _formatDeliver(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    if (day == today) return trKey('chatAtTime').replaceAll('{t}', _hm(d));
    if (day == calendarDay(today, 1)) {
      return trKey('chatTomorrowAt').replaceAll('{t}', _hm(d));
    }
    return trKey('chatDateAt')
        .replaceAll('{d}', '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}')
        .replaceAll('{t}', _hm(d));
  }

  /// Долгое нажатие на «отправить»: календарь, потом часы. Сообщение
  /// придёт партнёру в выбранный момент, даже если приложение будет закрыто.
  Future<void> _sendLater() async {
    if (_controller.text.trim().isEmpty && _attachedPin == null) return;
    HapticFeedback.mediumImpact();
    final at = await _askDeliverAt();
    if (at == null || !mounted) return;
    await _send(deliverAt: at);
    if (!mounted) return;
    showFloatingNote(
      context,
      trKey('chatScheduledAt').replaceAll('{t}', _formatDeliver(at)),
      icon: Icons.schedule_rounded,
    );
  }

  /// Календарь, потом часы: когда сообщение придёт партнёру (epoch-ms). Общее
  /// для текста и вложений; прошедшее время — подсказка и null.
  Future<int?> _askDeliverAt() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(kScheduleMaxAhead),
      helpText: trKey('chatSendLaterTitle'),
    );
    if (date == null || !mounted) return null;
    final soon = now.add(const Duration(hours: 1));
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: soon.hour, minute: 0),
      helpText: trKey('chatSendLaterTitle'),
    );
    if (time == null || !mounted) return null;
    final at = scheduledMoment(date, time.hour, time.minute);
    if (at == null) {
      showFloatingNote(context, trKey('chatSendPast'), icon: Icons.schedule_rounded);
      return null;
    }
    return at.millisecondsSinceEpoch;
  }

  void _startEdit(ChatMsg msg) {
    setState(() {
      _editing = msg;
      _attachedPin = null;
      _replyingTo = null;
      _mentionQuery = null;
      // Подхватываем оформление редактируемого сообщения (сняв снимок липкого),
      // чтобы лист стиля показал и дал поменять цвет/мордочку/позицию ровно
      // у этого сообщения.
      if (!_hasStyleSnap) {
        _snapColor = _selectedColor;
        _snapTextColor = _selectedTextColor;
        _snapFace = _selectedFace;
        _snapFaceX = _selectedFaceX;
        _snapFaceY = _selectedFaceY;
        _hasStyleSnap = true;
      }
      _selectedColor = msg.color != null ? Color(msg.color!) : null;
      _selectedTextColor = msg.textColor != null ? Color(msg.textColor!) : null;
      _selectedFace = _faceFromName(msg.face);
      _selectedFaceX = msg.faceX ?? 0.5;
      _selectedFaceY = msg.faceY ?? 0.78;
    });
    // У вложений правится подпись; заглушку «Фото» в поле не подставляем.
    _controller.text = msg.hasAttachments ? msg.caption : msg.text;
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    _focusNode.requestFocus();
  }

  /// Восстановить липкое оформление новых сообщений после выхода из правки.
  void _restoreStyleSnap() {
    if (!_hasStyleSnap) return;
    _selectedColor = _snapColor;
    _selectedTextColor = _snapTextColor;
    _selectedFace = _snapFace;
    _selectedFaceX = _snapFaceX;
    _selectedFaceY = _snapFaceY;
    _hasStyleSnap = false;
  }

  /// Стабильный GlobalKey бабла [id] — чтобы перейти к оригиналу по тапу на
  /// цитату (через Scrollable.ensureVisible).
  GlobalKey _keyFor(String id) => _msgKeys.putIfAbsent(id, () => GlobalKey());

  /// Переход к оригинальному сообщению по тапу на цитату «в ответ на …».
  /// Если бабл уже на экране — доводим в зону видимости. Если укатился за экран
  /// (ListView его не построил) — прыгаем примерно к его позиции по индексу в
  /// ленте, затем доводим точно, когда бабл построится.
  void _scrollToMessage(String? id) {
    if (id == null || !_scrollController.hasClients) return;
    final ctx = _msgKeys[id]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        alignment: 0.35,
      );
      _flashHighlight(id);
      return;
    }
    // Не построен — оцениваем позицию по индексу сообщения и подскролливаем.
    final msgs = _lastMessages;
    final idx = msgs.indexWhere((m) => m.id == id);
    if (idx < 0) {
      HapticFeedback.lightImpact(); // не в загруженной ленте
      return;
    }
    final pos = _scrollController.position;
    final approx = (idx / msgs.length) * pos.maxScrollExtent;
    _scrollController
        .animateTo(
          approx.clamp(0.0, pos.maxScrollExtent),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          // После прокрутки бабл уже должен быть построен — доводим точно.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final c = _msgKeys[id]?.currentContext;
            if (c != null) {
              Scrollable.ensureVisible(
                c,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: 0.35,
              );
            }
            _flashHighlight(id);
          });
        });
  }

  /// Кратко подсветить сообщение [id] (после перехода — чтобы было заметно).
  void _flashHighlight(String id) {
    setState(() => _highlightMsgId = id);
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (mounted && _highlightMsgId == id) {
        setState(() => _highlightMsgId = null);
      }
    });
  }

  /// Кнопка ↻ в шапке — проиграть «влёт» сообщений заново. Меняем эпоху (ключи
  /// _EntranceSlide обновляются → перемонтаж → анимация с нуля) и открываем окно.
  // _replayEntrance удалён вместе с кнопкой ↻ в шапке (чат realtime).

  /// Имя варианта мордочки → enum (или null — без лица / неизвестно).
  _FaceExpr? _faceFromName(String? name) {
    if (name == null) return null;
    for (final e in _FaceExpr.values) {
      if (e.name == name) return e;
    }
    return null;
  }

  /// Оформление сообщения (цвет + мордочка + её позиция). Выбор липкий —
  /// держится для следующих сообщений, пока не сменишь.
  void _showStyleSheet() {
    showModalSheet<_MsgStyle>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _t.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _StyleSheet(
        theme: _t,
        initialColor: _selectedColor,
        initialTextColor: _selectedTextColor,
        initialFace: _selectedFace,
        initialFx: _selectedFaceX,
        initialFy: _selectedFaceY,
        initialText: _controller.text,
        recent: _recentColors,
        // Превью повторяет настоящий пузырь: при правке — его форма/время,
        // у нового — текущее время (размер от времени одинаков — 5 символов).
        seed: _editing?.id.hashCode ?? 0,
        time: _formatTime(
          _editing?.ts ?? DateTime.now().millisecondsSinceEpoch,
        ),
        isEdited: _editing != null,
      ),
    ).then((result) {
      if (result == null || !mounted) return;
      setState(() {
        _selectedColor = result.color;
        _selectedTextColor = result.textColor;
        _selectedFace = result.face;
        _selectedFaceX = result.fx;
        _selectedFaceY = result.fy;
        _saveChatStyle();
        // Текст из превью — источник истины: что напечатали/правили в листе,
        // то и уходит в композер (двусторонняя синхронизация).
        if (result.text != _controller.text) {
          _controller.text = result.text;
          _controller.selection = TextSelection.collapsed(
            offset: _controller.text.length,
          );
        }
        // Недавние (до 5), новый цвет первым (без дублей).
        final c = result.color;
        if (c != null) {
          _recentColors = [
            c,
            ..._recentColors.where((x) => x.toARGB32() != c.toARGB32()),
          ].take(5).toList();
          _chat.saveRecentColors(
            _recentColors.map((x) => x.toARGB32()).toList(),
          );
        }
      });
    });
  }

  void _startReply(ChatMsg msg) {
    HapticFeedback.mediumImpact();
    setState(() {
      _replyingTo = msg;
      _editing = null;
      _restoreStyleSnap();
    });
    _focusNode.requestFocus();
  }

  /// Пингуем «печатаю» не чаще раза в 3с; через 4с молчания — авто-сброс.
  void _emitTyping() {
    if (_controller.text.trim().isEmpty) {
      _stopTyping();
      return;
    }
    final now = DateTime.now();
    if (now.difference(_lastTypingPing).inSeconds >= 3) {
      _lastTypingPing = now;
      _chat.setTyping(_groupId, true);
    }
    _typingStopTimer?.cancel();
    _typingStopTimer = Timer(const Duration(seconds: 4), _stopTyping);
  }

  void _stopTyping() {
    _typingStopTimer?.cancel();
    _typingStopTimer = null;
    _lastTypingPing = DateTime.fromMillisecondsSinceEpoch(0);
    _chat.setTyping(_groupId, false);
  }

  Future<void> _confirmDelete(ChatMsg msg) async {
    final s = LocaleService.current;
    final ok = await AppDialog.confirm(
      context,
      message: s.chatDeleteConfirm(msg.text),
      confirmLabel: s.chatDeleteMessage,
      destructive: true,
    );
    if (ok) {
      await _chat.delete(groupId: _groupId, messageId: msg.id);
    }
  }

  void _openPin(String pinId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MemoryLaneScreen(
          pairData: widget.pairData,
          theme: _t,
          initialMemoryId: pinId,
          userData: widget.userData,
        ),
        settings: const RouteSettings(name: '/memory_lane'),
      ),
    );
  }

  // ── Фон чата ────────────────────────────────────────────────────────────────

  /// Ставит общий фон чата — доступно с Togetherly+.
  ///
  /// Локальный фон видит только тот, кто его поставил; общий лежит в группе, и
  /// его видят оба. Монет за это не берём: платить за картинку, которую видишь
  /// один, было странно, а в Togetherly+ это уже оплачено.
  Future<void> _pickSharedChatBackground() async {
    final s = LocaleService.current;
    final picked = await safePick(
      () => ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
      ),
    );
    if (picked == null) return;

    _toast(s.chatBgUploading);
    try {
      final url = await MediaService().uploadFile(
        picked.path,
        'chat_bg/$_groupId/${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      if (url == null) {
        _toast(s.chatBgSaveFailed);
        return;
      }
      final ok = await _chat.setSharedBackground(_groupId, url);
      if (!ok) {
        _toast(s.chatBgSaveFailed);
        return;
      }
      if (mounted) {
        setState(() => _sharedBgUrl = url);
        _toast(s.chatBgSharedDone);
      }
    } catch (e) {
      _toast(s.chatBgSaveFailed);
    }
  }

  Future<void> _changeBackground() async {
    final s = LocaleService.current;
    final hasBg = _bgPath != null || _sharedBgUrl.isNotEmpty;
    // С Togetherly+ фон бесплатный и общий для пары; без него — как прежде,
    // за монеты и только у себя.
    final plus = PlusService.instance.active;

    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _t.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: _t.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: ScaledAsset(
                      'assets/images/logo/logo.jpg',
                      side: 30,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    s.chatBgTitle,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // Узоры идут первыми: они бесплатны, мгновенны и работают у всех,
            // а картинку ещё надо выбрать в галерее.
            _patternRow(s),
            const SizedBox(height: 6),
            ListTile(
              leading: Icon(Icons.image_outlined, color: _t.primary),
              title: Text(hasBg ? s.chatBgChange : s.chatBgSet),
              subtitle: plus ? Text(s.chatBgSharedHint) : null,
              trailing: plus
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CoinImage(side: 18),
                        const SizedBox(width: 3),
                        Text(
                          '$_kChatBgPrice',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
              onTap: () => Navigator.pop(ctx, 'change'),
            ),
            if (hasBg)
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.red.shade400,
                ),
                title: Text(s.chatBgRemove),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (action == 'change' && plus) {
      await _pickSharedChatBackground();
      return;
    }

    if (action == 'remove') {
      await _chat.clearBackground(_groupId);
      if (_sharedBgUrl.isNotEmpty) {
        await _chat.setSharedBackground(_groupId, '');
      }
      if (mounted) {
        setState(() {
          _bgPath = null;
          _sharedBgUrl = '';
        });
      }
      return;
    }
    if (action != 'change') return;

    final ud = widget.userData;
    if (ud == null) return;

    if (ud.coins < _kChatBgPrice) {
      _toast(s.notEnoughCoins);
      return;
    }

    // Подтверждение с предупреждением о цене каждой смены.
    final confirmed = await AppDialog.confirm(
      context,
      title: s.chatBgTitle,
      message: s.chatBgConfirmBody(_kChatBgPrice),
      confirmLabel: s.buyThemeConfirm,
    );
    if (!confirmed) return;

    // Сначала выбираем фото — если пользователь отменит, списания не будет.
    final picked = await safePick(
      () => ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
      ),
    );
    if (picked == null) return;

    // Списываем монеты на сервере (каждый раз).
    final ok = await ud.spendCoins(_kChatBgAction);
    if (!ok) {
      _toast(s.notEnoughCoins);
      return;
    }

    // Копируем во внутреннюю папку приложения, чтобы фон пережил очистку кэша.
    try {
      final dir = await getApplicationDocumentsDirectory();
      final ext = picked.path.contains('.')
          ? picked.path.substring(picked.path.lastIndexOf('.'))
          : '.jpg';
      final dest =
          '${dir.path}/chat_bg_${_groupId}_${DateTime.now().millisecondsSinceEpoch}$ext';
      await File(picked.path).copy(dest);
      // Удаляем прежний фон-файл, чтобы не копить мусор.
      final old = _bgPath;
      await _chat.setBackgroundPath(_groupId, dest);
      if (old != null && old != dest) {
        try {
          final f = File(old);
          if (f.existsSync()) await f.delete();
        } catch (_) {}
      }
      if (mounted) {
        setState(() => _bgPath = dest);
        _toast(s.chatBgCharged);
      }
    } catch (e) {
      _toast(s.chatBgSaveFailed);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // Версия Android не меняется, спрашиваем один раз за сеанс
  static Future<bool>? _androidCopyToast;

  Future<bool> _androidShowsCopyToast() {
    return _androidCopyToast ??= DeviceInfoPlugin()
        .androidInfo
        .then((info) => info.version.sdkInt >= 33)
        .catchError((_) => false);
  }

  Future<void> _copyMessage(ChatMsg msg) async {
    await Clipboard.setData(ClipboardData(text: chatCopyText(msg)));
    HapticFeedback.selectionClick();
    // Android 13+ сам показывает, что скопировано, — второй тост там лишний
    final systemShows = Platform.isAndroid && await _androidShowsCopyToast();
    if (!systemShows) _toast(trKey('chatCopied'));
  }

  void _showMessageMenu(ChatMsg msg) {
    final s = LocaleService.current;
    showModalBottomSheet(
      context: context,
      backgroundColor: _t.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: _t.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Полный набор реакций — по долгому нажатию, сверху меню.
            // Двойное касание ставит одну, выбранную в меню чата.
            if (!msg.deleted)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                child: ReactionGrid(
                  size: 34,
                  selected: msg.reactions[_myUid],
                  onPick: (e) {
                    Navigator.pop(ctx);
                    _chat.setReaction(
                      groupId: _groupId,
                      messageId: msg.id,
                      emoji: msg.reactions[_myUid] == e ? null : e,
                    );
                  },
                ),
              ),
            ListTile(
              leading: Icon(Icons.reply_rounded, color: _t.primary),
              title: Text(s.chatReply),
              onTap: () {
                Navigator.pop(ctx);
                _startReply(msg);
              },
            ),
            // Копировать — свои и партнёра, только написанный текст
            if (chatCopyText(msg).isNotEmpty)
              ListTile(
                key: const ValueKey('chat-copy-text'),
                leading: Icon(Icons.content_copy_rounded, color: _t.primary),
                title: Text(trKey('chatCopyText')),
                onTap: () {
                  Navigator.pop(ctx);
                  _copyMessage(msg);
                },
              ),
            // Закрепить может любой из пары, как в Telegram.
            if (!msg.deleted)
              ListTile(
                leading: Icon(
                  msg.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                  color: _t.primary,
                ),
                title: Text(trKey(msg.isPinned ? 'cpUnpin' : 'cpPin')),
                onTap: () {
                  Navigator.pop(ctx);
                  _togglePin(msg);
                },
              ),
            if (msg.uid == _myUid && isHeld(msg.deliverAt))
              ListTile(
                leading: Icon(Icons.send_rounded, color: _t.primary),
                title: Text(trKey('chatSendNow')),
                onTap: () {
                  Navigator.pop(ctx);
                  _chat.sendNow(msg.id);
                },
              ),
            if (msg.uid == _myUid) ...[
              // Пока вложения грузятся, править нечего: в сообщении ещё пути
              // с телефона, сервер такую правку не примет.
              // У места, живого места и стикера подписи в пузыре нет — править
              // нечего.
              if (!msg.attachments.any((a) =>
                  (a.url.isNotEmpty && !a.isUploaded) ||
                  a.kind == ChatAttachKind.place ||
                  a.kind == ChatAttachKind.live ||
                  a.kind == ChatAttachKind.sticker))
              ListTile(
                leading: Icon(Icons.edit_rounded, color: _t.primary),
                title: Text(s.chatEditMessage),
                onTap: () {
                  Navigator.pop(ctx);
                  _startEdit(msg);
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.red.shade400,
                ),
                title: Text(s.chatDeleteMessage),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmDelete(msg);
                },
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Баннер «В ответ {имя}» над полем ввода (двухстрочный, как в Telegram).
  Widget _buildReplyComposerBanner(AppStrings s) {
    final r = _replyingTo!;
    final preview = r.deleted
        ? s.chatDeletedPlaceholder
        : (r.text.isNotEmpty ? r.text : (r.pinTitle ?? '📌'));
    return ComposerBanner(
      key: const ValueKey('composer-reply'),
      scheme: ProfileTheme.themeFor(_t).colorScheme,
      icon: Icons.reply_rounded,
      title: s.chatReplyingTo(r.name),
      text: preview,
      onClose: () => setState(() => _replyingTo = null),
    );
  }

  /// Цитата «в ответ на …» внутри бабла (имя + снимок текста оригинала).
  /// [fg] — цвет текста пузыря (авто-контраст или выбранный автором): цитата
  /// живёт ВНУТРИ пузыря, поэтому красится им, а не жёстко белым.
  /// Время, «изменено», закреп, «к утру» и галочки под сообщением.
  Widget _metaRow(ChatMsg msg, bool isMine, Color metaColor, {Color? readColor}) {
    final s = LocaleService.current;
    final read = msg.ts <= _partnerReadTs;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (msg.isPinned && !msg.deleted) ...[
          Icon(Icons.push_pin_rounded, size: 11, color: metaColor),
          const SizedBox(width: 3),
        ],
        if (msg.isEdited) ...[
          Text(
            s.chatEdited,
            style: TextStyle(fontSize: 10, fontStyle: FontStyle.italic, color: metaColor),
          ),
          const SizedBox(width: 5),
        ],
        // «К утру»: вместо времени и галочек — когда придёт.
        if (isMine && isHeld(msg.deliverAt)) ...[
          Icon(Icons.schedule_rounded, size: 13, color: metaColor),
          const SizedBox(width: 3),
          Text(
            trKey('chatScheduledAt').replaceAll('{t}', _formatDeliver(msg.deliverAt!)),
            style: TextStyle(fontSize: 10, color: metaColor, fontWeight: FontWeight.w600),
          ),
        ] else ...[
          Text(
            _formatTime(msg.editedTs ?? msg.ts),
            style: TextStyle(fontSize: 10, color: metaColor),
          ),
          if (isMine && !msg.deleted) ...[
            const SizedBox(width: 4),
            Icon(
              read ? Icons.done_all_rounded : Icons.done_rounded,
              size: 14,
              color: read ? (readColor ?? const Color(0xFF8FD3FF)) : metaColor,
            ),
          ],
        ],
      ],
    );
  }

  /// Пузырь с фото и видео: цитата ответа, альбом, подпись. Без подписи
  /// время лежит на самом снимке тёмной плашкой — как в мессенджерах.
  Widget _buildMediaContent(
    ChatMsg msg,
    List<ChatAttachment> media,
    bool isMine,
    Color fg,
    Color metaColor,
  ) {
    final extra = _look == ChatLook.sticker ? kStickerInset : 0.0;
    final bubbleMax = MediaQuery.sizeOf(context).width * (msg.reactions.isNotEmpty ? 0.6 : 0.72);
    final albumW = (bubbleMax - 2 * (kMediaInset + extra)).clamp(160.0, 320.0);
    final caption = msg.caption.trim();
    final sending = isMine && media.any((a) => !a.isUploaded);
    return SizedBox(
      width: albumW,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (msg.replyToId != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              child: _buildReplyQuote(msg, isMine, fg),
            ),
          Stack(
            children: [
              AlbumGrid(
                key: ValueKey('album-${msg.id}'),
                messageId: msg.id,
                items: media,
                width: albumW,
                spoiler: msg.attachSpoiler,
                sending: sending,
                onOpen: (i) => _openAlbumItem(msg, media, i),
                onCancel: () => _chat.cancelAttachments(msg.id),
              ),
              if (caption.isEmpty && !sending)
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(7, 3, 7, 3),
                      decoration: BoxDecoration(
                        color: const Color(0x73000000),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: _metaRow(msg, isMine, Colors.white),
                    ),
                  ),
                ),
            ],
          ),
          if (caption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
              child: MdMessageText(
                caption,
                style: TextStyle(color: fg, fontSize: 15, height: 1.25),
              ),
            ),
          // Пока уходит — «Отправляется 1 из 3 · 2,1 из 4,6 МБ» слева от
          // времени, как в макете.
          if (sending)
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 4, 9, 3),
              child: ListenableBuilder(
                listenable: Listenable.merge([AttachSendStatus.instance, _onlineNotifier]),
                builder: (context, _) => Row(
                  children: [
                    Expanded(
                      child: Text(
                        albumSendingLine(AttachSendStatus.instance.of(msg.id), media,
                            online: _onlineNotifier.value),
                        maxLines: 2,
                        style: TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 12.5, color: fg.withValues(alpha: 0.9)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _metaRow(msg, isMine, metaColor),
                  ],
                ),
              ),
            )
          else if (caption.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 3, 10, 2),
              child: Align(
                alignment: Alignment.centerRight,
                child: _metaRow(msg, isMine, metaColor),
              ),
            ),
        ],
      ),
    );
  }

  /// Касание плитки альбома — просмотр всего альбома с этой плитки.
  void _openAlbumItem(ChatMsg msg, List<ChatAttachment> media, int index) {
    final mine = msg.uid == _myUid;
    openChatMediaViewer(
      context,
      messageId: msg.id,
      items: media,
      index: index,
      author: msg.name,
      at: DateTime.fromMillisecondsSinceEpoch(msg.ts),
      caption: msg.caption,
      mine: mine,
      onReply: () => _startReply(msg),
      onDelete: mine ? () => _confirmDelete(msg) : null,
      onToMemory: (a) => _attachmentToMemory(msg, a),
      onShowInChat: () => _scrollToMessage(msg.id),
    );
  }

  /// «В воспоминания» из просмотра: запись с тем же файлом на сервере, без
  /// повторной загрузки. Неотправленное ещё — нельзя, файла на сервере нет.
  Future<bool> _attachmentToMemory(ChatMsg msg, ChatAttachment a) async {
    if (!a.isUploaded) return false;
    final video = a.kind == ChatAttachKind.video;
    final m = await MemoryRepository.instance.add(
      groupId: _groupId,
      authorName: widget.myDisplayName,
      authorAvatar: '',
      type: video ? MemoryType.video : MemoryType.photo,
      imageUrl: video ? (a.thumb.isNotEmpty ? a.thumb : null) : a.url,
      videoUrl: video ? a.url : null,
      caption: msg.caption.isEmpty ? null : msg.caption,
      customDate: DateTime.fromMillisecondsSinceEpoch(msg.ts),
      countsForDailyTask: false,
    );
    return m != null;
  }

  Widget _buildReplyQuote(ChatMsg msg, bool isMine, Color fg) {
    // Цитата — вложенная карточка со своей подложкой и скруглением. В своём
    // пузыре подложка делается из цвета текста (он уже посчитан на контраст к
    // пузырю), в чужом — из роли схемы: так цитата читается и на цветном
    // пузыре, и на тональном.
    final cs = ProfileTheme.themeFor(_t).colorScheme;
    final bg = isMine
        ? fg.withValues(alpha: 0.20)
        : cs.surfaceContainerHighest.withValues(alpha: 0.9);
    final nameColor = isMine ? fg : cs.primary;
    final textColor = isMine ? fg.withValues(alpha: 0.78) : cs.onSurfaceVariant;
    // Миниатюру берём у оригинала, если он ещё в загруженной ленте. Своего
    // поля под неё в записи нет, а заводить его ради превью — менять схему на
    // проде; цитата на воспоминание почти всегда живёт рядом с оригиналом.
    final origin = _lastMessages.cast<ChatMsg?>().firstWhere(
      (m) => m?.id == msg.replyToId,
      orElse: () => null,
    );
    final thumb = origin?.pinThumb;
    final hasThumb = (thumb ?? '').isNotEmpty;
    return GestureDetector(
      onTap: () => _scrollToMessage(msg.replyToId),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: EdgeInsets.fromLTRB(11, 8, hasThumb ? 8 : 11, 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    msg.replyToName ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: nameColor,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    msg.replyToText ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: textColor),
                  ),
                ],
              ),
            ),
            // Миниатюра оригинала: у фото и прикреплённого воспоминания видно,
            // на что отвечают, без перехода к самому сообщению.
            if (hasThumb) ...[
              const SizedBox(width: 9),
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: StorageImage(
                  imageUrl: thumb!,
                  width: 34,
                  height: 34,
                  fit: BoxFit.cover,
                  memCacheWidth: 104,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Чипы-реакции СБОКУ от бабла (вертикальной стопкой, со стороны центра).
  /// Тап по своей реакции снимает её, по чужой — ставит такую же себе.
  /// Белая пилюля с рамкой/тенью; своя реакция — акцентная заливка.
  Widget _buildReactionChips(ChatMsg msg, bool isMine) {
    final counts = <String, int>{};
    for (final e in msg.reactions.values) {
      counts[e] = (counts[e] ?? 0) + 1;
    }
    if (counts.isEmpty) return const SizedBox.shrink();
    final mine = msg.reactions[_myUid];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isMine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        for (final entry in counts.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: GestureDetector(
              onTap: () => _chat.setReaction(
                groupId: _groupId,
                messageId: msg.id,
                emoji: mine == entry.key ? null : entry.key,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: mine == entry.key
                      ? _t.primary.withOpacity(0.14)
                      : _t.cardSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: mine == entry.key ? _t.primary : _t.divider,
                    width: mine == entry.key ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ReactionArt(emoji: entry.key, size: 20),
                    if (entry.value > 1) ...[
                      const SizedBox(width: 3),
                      Text(
                        '${entry.value}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: mine == entry.key
                              ? _t.primary
                              : _t.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _formatTime(int ts) {
    if (ts <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Хедер чата: аватар партнёра с точкой онлайн + имя с сердечком + статус
  /// «в сети · печатает…». Presence и «печатает» — живые стримы.
  /// Шапка чата: круглые кнопки по краям, аватар и имя в тональной пилюле.
  ///
  /// Пластика взята с карусели связей — там имя тоже лежит в светлой пилюле с
  /// точкой присутствия, и два экрана перестали выглядеть из разных приложений.
  /// Точка зелёная, когда партнёр в сети, и приглушённая, когда нет; правее
  /// имени мелким — когда он заходил в последний раз.
  Widget _buildTopBar(AppStrings s) {
    final cs = ProfileTheme.themeFor(_t).colorScheme;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 10, 8),
        child: Row(
          children: [
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.chevron_left_rounded, size: 30),
              color: cs.onSurface,
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            ),
            // Аватар с именем — одно целое: из них вырастает профиль
            // партнёра, а сами они перелетают в его шапку (метки те же, что
            // в ProfileHero).
            Expanded(
              child: UnfoldSource(
                fill: cs.primaryContainer,
                radius: 24,
                builder: (_, who) => Row(
                  children: [
                    _headerAvatarPill(cs),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _namePill(s, cs,
                          onTap: () => _openPartnerProfile(who)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            _headerMenu(s, cs),
          ],
        ),
      ),
    );
  }

  /// Аватар отдельным кружком слева от пилюли — как связь в карусели.
  Widget _headerAvatarPill(ColorScheme cs) {
    final url = widget.pairData.partnerAvatarUrl;
    final name = widget.pairData.partnerDisplayName.trim();
    return PlusAvatarDot(
      theme: _t,
      visible: _partnerPlus,
      size: 17,
      // Обводка под цвет шапки, иначе метка сливается с самим аватаром.
      ringColor: cs.surface,
      child: GestureDetector(
        // Фото партнёра открывается целиком: в шапке от него остаётся кружок
        // в 44 точки. У заглушки с буквой открывать нечего.
        onTap: url.isEmpty
            ? null
            : () =>
                  openWidgetPhotoView(context, imageUrl: url, authorName: name),
        child: FramedAvatar(
          uid: widget.pairData.partnerUid,
          size: 44,
          child: UnfoldShared(
            tag: 'avatar',
            radius: 22,
            child: SizedBox(
              width: 44,
              height: 44,
              child: ClipOval(
                child: url.isNotEmpty
                    ? StorageImage(
                        imageUrl: url,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        memCacheWidth: 132,
                        placeholder: (_, __) => _avatarLetter(cs, name),
                        errorWidget: (_, __, ___) => _avatarLetter(cs, name),
                      )
                    : _avatarLetter(cs, name),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _avatarLetter(ColorScheme cs, String name) => Container(
    color: cs.tertiaryContainer,
    alignment: Alignment.center,
    child: Text(
      name.firstGraphemeUpper('♥'),
      style: TextStyle(
        fontFamily: ProfileTheme.displayFont,
        fontWeight: FontWeight.w700,
        fontSize: 16,
        color: cs.onTertiaryContainer,
      ),
    ),
  );

  /// Пилюля с именем: точка присутствия, имя и время последнего визита.
  Widget _namePill(AppStrings s, ColorScheme cs,
      {required VoidCallback onTap}) {
    final name = widget.pairData.partnerDisplayName;
    final uid = widget.pairData.partnerUid;

    return Material(
      color: cs.primaryContainer,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: StableStreamBuilder<bool>(
            create: () => PresenceService().watchOnline(uid),
            keys: [uid],
            builder: (context, presSnap) {
              final online = presSnap.data == true;
              return Row(
                children: [
                  Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: online
                          ? const Color(0xFF2E9E5B)
                          : cs.onPrimaryContainer.withValues(alpha: 0.35),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: UnfoldShared(
                      tag: 'name',
                      fit: UnfoldFit.scale,
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: ProfileTheme.displayFont,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          letterSpacing: -0.2,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Подпись с часами партнёра бывает длинной: делит место с
                  // именем и обрезается многоточием, а не вылезает за пилюлю.
                  Flexible(child: _pillTrailing(s, cs, online: online, uid: uid)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Правый край пилюли: «печатает…», а в покое — когда партнёр был в сети.
  Widget _pillTrailing(
    AppStrings s,
    ColorScheme cs, {
    required bool online,
    required String uid,
  }) {
    final muted = cs.onPrimaryContainer.withValues(alpha: 0.7);
    // «у неё 02:14», когда пояса разные: дописывается к «в сети» и к времени
    // последнего визита (TOG-48).
    final clock = partnerClock(_partnerZone);
    final clockLabel = clock == null
        ? ''
        : trKey(partnerClockKey(_partnerGender)).replaceAll('{t}', clock);
    String withClock(String label) => clockLabel.isEmpty
        ? label
        : (label.isEmpty ? clockLabel : '$label · $clockLabel');
    return StableStreamBuilder<bool>(
      create: () => _chat.watchTyping(_groupId),
      keys: [_groupId],
      builder: (context, tSnap) {
        if (tSnap.data == true) {
          return _TypingStatus(
            prefix: '',
            label: s.chatTypingShort,
            color: cs.onPrimaryContainer,
          );
        }
        if (online) {
          return Text(
            withClock(s.chatOnline),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: ProfileTheme.bodyFont,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: muted,
            ),
          );
        }
        return StableStreamBuilder<int?>(
          create: () => PresenceService().watchLastSeen(uid),
          keys: [uid],
          builder: (context, seenSnap) {
            final label = withClock(partnerSeenLabel(seenSnap.data, _partnerGender, tr: trKey));
            if (label.isEmpty) return const SizedBox.shrink();
            return Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: ProfileTheme.bodyFont,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: muted,
              ),
            );
          },
        );
      },
    );
  }

  /// Меню шапки в круглой тональной кнопке.
  Widget _headerMenu(AppStrings s, ColorScheme cs) {
    return Material(
      color: cs.surfaceContainerHigh,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: PopupMenuButton<String>(
        icon: Icon(Icons.more_horiz_rounded, color: cs.onSurfaceVariant),
        tooltip: MaterialLocalizations.of(context).showMenuTooltip,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        onSelected: (v) {
          if (v == 'bg') _changeBackground();
          if (v == 'look') _pickChatLook();
          if (v == 'quick') _pickQuickReaction();
          if (v == 'search') _openSearch();
          if (v == 'media') _openChatMedia();
        },
        itemBuilder: (ctx) => [
          PopupMenuItem<String>(
            value: 'media',
            child: Row(
              children: [
                Icon(Icons.perm_media_rounded, color: cs.primary, size: 20),
                const SizedBox(width: 12),
                Flexible(child: Text(trKey('ca.mediaTitle'))),
              ],
            ),
          ),
          PopupMenuItem<String>(
            value: 'search',
            child: Row(
              children: [
                Icon(Icons.search_rounded, color: cs.primary, size: 20),
                const SizedBox(width: 12),
                Flexible(child: Text(trKey('chatSearchTitle'))),
              ],
            ),
          ),
          PopupMenuItem<String>(
            value: 'bg',
            child: Row(
              children: [
                Icon(Icons.wallpaper_rounded, color: cs.primary, size: 20),
                const SizedBox(width: 12),
                Text(s.chatBgTitle),
              ],
            ),
          ),
          PopupMenuItem<String>(
            value: 'look',
            child: Row(
              children: [
                Icon(Icons.chat_bubble_outline_rounded,
                    color: cs.primary, size: 20),
                const SizedBox(width: 12),
                Text(trKey('chatLookTitle')),
              ],
            ),
          ),
          PopupMenuItem<String>(
            value: 'quick',
            child: Row(
              children: [
                ReactionArt(emoji: _quickReaction, size: 22),
                const SizedBox(width: 12),
                Flexible(child: Text(trKey('chatQuickReactionTitle'))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Ряд узоров фона в листе. Превью рисуются теми же painter'ами, что и сам
  /// фон, только в масштабе [_kBgPreviewScale]: в натуральную величину в
  /// карточку 70×104 попадал случайный обрезок — одно сердце наполовину, три
  /// точки, кусок штриховки, и выбирать приходилось вслепую.
  Widget _patternRow(AppStrings s) {
    final cs = ProfileTheme.themeFor(_t).colorScheme;
    return SizedBox(
      height: 130,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: ChatBackground.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 9),
        itemBuilder: (ctx, i) {
          final bg = ChatBackground.values[i];
          final selected = bg == _bgPattern;
          return _ChatBgTile(
            background: bg,
            scheme: cs,
            selected: selected,
            label: chatBackgroundName(bg),
            onTap: () async {
              HapticFeedback.selectionClick();
              setState(() => _bgPattern = bg);
              await UiPrefs.setChatBackground(bg.name);
            },
          );
        },
      ),
    );
  }

  /// Выбрать вид пузырей. Хранится локально: наш чат нравится не всем, и
  /// это вкус каждого, а не решение пары.
  Future<void> _pickChatLook() async {
    final picked = await showChatLookSheet(
      context,
      current: _look,
      mine: _t.primary,
      partner: _t.isDark
          ? _t.cardSurface
          : Color.lerp(_t.primary, Colors.white, 0.62)!,
    );
    if (picked == null || !mounted || picked == _look) return;
    setState(() => _look = picked);
    await UiPrefs.setChatLook(picked);
  }

  /// Тап по пилюле с именем — профиль партнёра. Он вырастает из шапки чата,
  /// аватар и имя перелетают в его шапку. До 11.10.2026 пилюля только
  /// отзывалась вибрацией и не открывала ничего.
  void _openPartnerProfile(UnfoldSourceState who) {
    HapticFeedback.selectionClick();
    final pair = widget.pairData;
    if (pair.partnerUid.isEmpty) return;
    Navigator.of(context).push(
      unfoldFrom<void>(
        who,
        (_) => PartnerProfileScreen(
          theme: _t,
          groupId: pair.pairId,
          partnerUid: pair.partnerUid,
          partnerName: pair.partnerDisplayName,
          partnerAvatarUrl: pair.partnerAvatarUrl,
          // Тот же счёт, что в профиле и на «Связи»: без даты таймера число
          // расходилось бы у тех, кто правил её колесом.
          daysTogether: coupleDaysTogether(
            timerStart: widget.timerStart,
            pauses: widget.pauses,
            groupStart: pair.startDate,
            anniversary: pair.anniversaryDate,
          ),
        ),
        settings: const RouteSettings(name: '/partner'),
      ),
    );
  }

  Widget build(BuildContext context) {
    final s = LocaleService.current;
    return StickerBoilScope(
      active: _look == ChatLook.sticker,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Экран дрожит по кривой стикера («Офигеть», «Злюсь»).
          ValueListenableBuilder<Offset>(
            valueListenable: _fx.shake,
            // Transform стоит всегда: смена вида обёртки пересоздала бы экран.
            builder: (context, off, child) => Transform.translate(offset: off, child: child),
            child: Scaffold(
      backgroundColor: _t.bgGradient.last,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(70),
        // Шапка, лента и поле ввода проявляются по очереди, когда чат вырос
        // из своей плитки (UnfoldRoute). При обычном открытии обёртки
        // ничего не делают.
        child: Material(
          color: ProfileTheme.themeFor(_t).colorScheme.surface,
          child: UnfoldStagger(index: 0, child: _buildTopBar(s)),
        ),
      ),
      body: Stack(
        children: [
          // Фон чата одним слоем: его снимок берут стикеры, которые рвут или
          // гонят сам чат («Привет!», «Еду!»).
          Positioned.fill(
            child: RepaintBoundary(
              key: _wallKey,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: _t.bgGradient.last),
                  // Узор — нижний слой. Рисуется кодом от ролей схемы, поэтому следует
                  // за темой пары и не требует ни одного файла в ассетах.
                  if (_sharedBgUrl.isEmpty && _bgPath == null)
                    ChatBackgroundView(
                      background: _bgPattern,
                      scheme: ProfileTheme.themeFor(_t).colorScheme,
                    ),
                  // Общий фон пары — поверх него локальный не нужен: если пара
                  // выбрала картинку вместе, она и должна быть у обоих.
                  if (_sharedBgUrl.isNotEmpty)
                    // Ссылка вида pb://media/…: файл защищённый и открывается
                    // только с файловым токеном. Image.network её не понимал, и
                    // после «Фон поставлен» экран оставался чёрным.
                    StorageImage(
                      imageUrl: _sharedBgUrl,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const SizedBox.shrink(),
                    )
                  else if (_bgPath != null)
                    Image.file(
                      File(_bgPath!),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  // Лёгкая вуаль для читаемости пузырей поверх любого фото.
                  if (_sharedBgUrl.isNotEmpty || _bgPath != null)
                    Container(color: Colors.black.withOpacity(0.06)),
                ],
              ),
            ),
          ),
          // Нижний слой эффекта стикера: над фоном, под пузырями.
          Positioned.fill(child: StickerFxLayer(controller: _fx, role: StickerFxRole.under)),
          Column(
            children: [
              // Мини-плеер песни из скрепки: виден, пока она играет.
              ListenableBuilder(
                listenable: VoicePlayerService.instance,
                builder: (context, _) {
                  final st = VoicePlayerService.instance.state;
                  return MiniPlayerBar(
                    playback: st,
                    scheme: ProfileTheme.themeFor(_t).colorScheme,
                    onToggle: () => VoicePlayerService.instance.toggle(messageId: st.messageId, url: ''),
                    onClose: VoicePlayerService.instance.stop,
                    onTapTrack: () {
                      final ctx = _keyFor(st.messageId).currentContext;
                      if (ctx == null) return;
                      Scrollable.ensureVisible(ctx,
                          duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic, alignment: 0.5);
                    },
                  );
                },
              ),
              Expanded(
                // Во время съёмки лента не рисуется: сверху всё равно стоит
                // непрозрачный экран камеры, а список сообщений продолжал бы
                // раскладываться и перерисовываться каждый кадр. `Offstage`
                // сохраняет состояние — позиция прокрутки и подписки на месте.
                // Панель ввода при этом ОСТАЁТСЯ в дереве: палец держит кнопку на
                // ней, и уход виджета закрыл бы арену жеста.
                child: Offstage(
                  offstage: _noteRecording,
                  child: UnfoldStagger(
                    index: 2,
                    child: Stack(
                    children: [
                      StreamBuilder<List<ChatMsg>>(
                        stream: _messagesStream,
                        builder: (context, snap) {
                          // Во время пересоздания потока (пагинация) держим прошлый срез.
                          if (snap.data != null) _allMessages = snap.data!;
                          final all = _allMessages;
                          // Лента рисует окно, а не весь кэш: тысячи рядов
                          // при прыжке вниз вешали чат (жалоба 16.11.2026).
                          if (!identical(all, _windowSource) ||
                              _windowLimit != _limit) {
                            _windowSource = all;
                            _windowLimit = _limit;
                            _lastMessages = chatWindow<ChatMsg>(
                              all,
                              limit: _limit,
                              floorTs: _windowFloorTs,
                              tsOf: (m) => m.ts,
                            );
                            if (_lastMessages.isNotEmpty) {
                              _windowFloorTs = _lastMessages.first.ts;
                            }
                          }
                          final messages = _lastMessages;
                          _notePartnerAlive(messages);
                          if (messages.isNotEmpty) {
                            _lastMessageTs = messages.last.ts;
                            _lastIsMine = messages.last.uid == _myUid;
                            if (!identical(_readOf, messages)) {
                              _readOf = messages;
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                _chat.markRead(_groupId, _lastMessageTs);
                              });
                            }
                          }
                          // Меньше, чем просили → достигли начала истории.
                          _hasMore = all.length >= _limit;

                          if (snap.connectionState == ConnectionState.waiting &&
                              messages.isEmpty) {
                            return Center(
                              child: M3Loading(color: _t.primaryLight),
                            );
                          }
                          if (messages.isEmpty) {
                            return _buildEmptyChat(s);
                          }
                          // Без своего uid выравнивание «моё/чужое» неверно — ВСЕ пузыри
                          // уехали бы на одну сторону. Если PocketBase ещё не отдал
                          // userId (восстановление сессии), ждём, а не рисуем криво.
                          if (_myUid.isEmpty) {
                            return Center(
                              child: M3Loading(color: _t.primaryLight),
                            );
                          }

                          final items = _itemsFor(messages);
                          // Полоска закреплённого — над лентой и внутри потока:
                          // правка партнёра приходит с лентой, и полоска
                          // обновляется вместе с ней.
                          return Column(
                            children: [
                              // Первое закрепление выдвигает полоску, последнее
                              // откреплённое задвигает — лента не прыгает рывком.
                              AnimatedSize(
                                duration: MediaQuery.of(context).disableAnimations
                                    ? Duration.zero
                                    : const Duration(milliseconds: 240),
                                curve: Curves.easeOutCubic,
                                alignment: Alignment.topCenter,
                                child: _buildPinnedBar(),
                              ),
                              Expanded(
                                key: _feedKey,
                                child: _stick.wrap(
                                  ListView.builder(
                                    // Запас прогрева: без него ряд за краем экрана начинал готовиться
                                    // ровно тогда, когда его уже листают.
                                    cacheExtent: 600,
                                    controller: _scrollController,
                                    padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
                                    itemCount: items.length,
                                    itemBuilder: (context, i) =>
                                        _buildItem(items[i], i, items.length),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      // FAB «вниз» — в области списка, НАД композером (не перекрывает
                      // кнопку отправки). Виден, когда отлистали заметно вверх.
                      Positioned(
                        right: 14,
                        bottom: 8,
                        child: IgnorePointer(
                          ignoring: !_showScrollDown,
                          child: AnimatedScale(
                            scale: _showScrollDown ? 1 : 0,
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOut,
                            child: GestureDetector(
                              onTap: _jumpToBottom,
                              child: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: _t.cardSurface,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  color: _t.primary,
                                  size: 26,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
              ),
              if (mentionPanelVisible(_mentionQuery)) _buildMentionList(),
              // «Печатает…» теперь в хедере (см. _buildHeaderTitle).
              UnfoldStagger(index: 4, child: _buildComposer(s)),
            ],
          ),
          // Экран съёмки: живёт поверх чата, потому что человек снимает ответ
          // на конкретное сообщение и должен видеть, на какое.
          if (_noteRecording)
            Positioned.fill(
              child: NoteRecorderOverlay(
                controller: _noteCamera,
                shape: _noteShape,
                onShape: _setNoteShape,
                elapsed: _noteElapsed,
                recording: _noteRecording,
                paused: _notePaused,
                locked: _noteLocked,
                cancelling: _noteGesture == VoiceGesture.cancelling,
                mirrored: _noteMirrored && NoteRecorderService.instance.isFront,
                plusGate: PlusService.instance.gate,
                torchOn: NoteRecorderService.instance.torchOn,
                canFlip: NoteRecorderService.instance.hasSecondCamera,
                canTorch: !NoteRecorderService.instance.isFront,
                error: _noteError,
                onRetry: _retryCamera,
                onFlip: _flipNoteCamera,
                onTorch: _toggleNoteTorch,
                onMirror: () => setState(() => _noteMirrored = !_noteMirrored),
                onPauseToggle: _toggleNotePause,
                onCancel: () => _finishNote(cancelled: true),
                onSend: () => _finishNote(cancelled: false),
                onClose: () => _finishNote(cancelled: true),
              ),
            ),
        ],
      ),
    ),
          ),
          // Верхний слой эффекта стикера — поверх всего экрана, без касаний.
          Positioned.fill(child: StickerFxLayer(controller: _fx, role: StickerFxRole.over)),
        ],
      ),
    );
  }

  /// Превращает плоский список сообщений в список элементов с разделителями:
  /// заголовки дат (как в Telegram) и маркер «Новые сообщения».
  /// Строки списка для этого среза сообщений.
  ///
  /// Пересборка идёт только при новых данных; тогда же планируется разбор
  /// раскладки — он держит позицию прокрутки при подгрузке старых сообщений и
  /// доводит список до низа при новом. Гонять его на каждое перестроение
  /// экрана незачем: раскладка от смены фона или реакции не меняется.
  List<Object> _itemsFor(List<ChatMsg> messages) {
    final ready = _items;
    if (ready != null &&
        identical(_itemsOf, messages) &&
        _itemsOpenLastRead == _openLastRead) {
      return ready;
    }
    _itemsOf = messages;
    _itemsOpenLastRead = _openLastRead;
    final items = _items = _buildItems(messages);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _afterMessagesLayout();
    });
    return items;
  }

  List<Object> _buildItems(List<ChatMsg> messages) {
    final items = <Object>[];
    DateTime? lastDay;
    bool unreadShown = false;
    final pinNotes = pinNotesBefore(messages);
    for (final m in messages) {
      // «Закрепили» — перед разделителем дня: закрепили вчера, строка во вчерашнем.
      for (final p in pinNotes[m.id] ?? const <ChatMsg>[]) {
        items.add(_PinNote(p));
      }
      final d = DateTime.fromMillisecondsSinceEpoch(m.ts);
      final day = DateTime(d.year, d.month, d.day);
      if (lastDay == null || day != lastDay) {
        items.add(_DateHeader(day));
        lastDay = day;
      }
      // Разделитель — над первым непрочитанным сообщением партнёра.
      if (!unreadShown &&
          _openLastRead > 0 &&
          m.ts > _openLastRead &&
          m.uid != _myUid) {
        items.add(const _UnreadMarker());
        unreadShown = true;
      }
      items.add(m);
    }
    for (final p in pinNotes[kPinNotesTail] ?? const <ChatMsg>[]) {
      items.add(_PinNote(p));
    }
    _hasUnreadMarker = unreadShown;
    return items;
  }

  /// Пустой чат: показываем форму будущего разговора, а не строку «сообщений
  /// нет». Два призрачных пузыря объясняют, где чьё, и экран перестаёт
  /// выглядеть недогруженным — заполненный чат у нас живой, пустой обязан это
  /// обещать.
  Widget _buildEmptyChat(AppStrings s) {
    final cs = ProfileTheme.themeFor(_t).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ghostBubble(cs, s.chatEmptyGhostTheirs, mine: false),
            const SizedBox(height: 10),
            _ghostBubble(cs, s.chatEmptyGhostMine, mine: true),
            const SizedBox(height: 26),
            Text(
              s.chatEmptyTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: ProfileTheme.displayFont,
                fontSize: 19,
                height: 1.2,
                fontWeight: FontWeight.w700,
                fontVariations: const [FontVariation('wght', 700)],
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              s.chatEmptyBody,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: ProfileTheme.bodyFont,
                fontSize: 14,
                height: 1.45,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Пузырь-пример. Приглушён и без хвоста: это макет будущего сообщения, и
  /// перепутать его с настоящим нельзя.
  Widget _ghostBubble(ColorScheme cs, String text, {required bool mine}) {
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Opacity(
        opacity: 0.55,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 240),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: mine
                ? cs.primary.withValues(alpha: 0.22)
                : cs.surfaceContainerHigh,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(22),
              topRight: const Radius.circular(22),
              bottomLeft: Radius.circular(mine ? 22 : 6),
              bottomRight: Radius.circular(mine ? 6 : 22),
            ),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontFamily: ProfileTheme.bodyFont,
              fontSize: 14,
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(Object item, int index, int total) {
    if (item is _DateHeader) return _buildDateHeader(item.day);
    if (item is _UnreadMarker) return _buildUnreadMarker();
    if (item is _PinNote) return _buildPinNote(item.msg);
    final msg = item as ChatMsg;
    // Влёт со стороны при открытии чата: своё — справа, партнёр — слева.
    // Только для изначально видимых (пока открыто окно _playEntrance); при
    // скролле сообщения появляются без анимации. Стаггер — снизу вверх.
    // Эпоха в ключе → кнопка ↻ перезапускает анимацию.
    return _EntranceSlide(
      key: ValueKey('enter_${msg.id}_$_entranceEpoch'),
      fromRight: msg.uid == _myUid,
      // Влёт видно только у нижних рядов экрана; остальным тикер не нужен.
      animate: _playEntrance && total - 1 - index < 12,
      delay: Duration(milliseconds: (total - 1 - index).clamp(0, 6) * 60),
      child: _buildBubble(msg),
    );
  }

  Widget _buildDateHeader(DateTime day) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.18),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          LocaleService.current.chatDateHeader(day),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildUnreadMarker() {
    return Container(
      key: _unreadKey,
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(vertical: 4),
      color: _t.primary.withOpacity(0.12),
      child: Center(
        child: Text(
          LocaleService.current.chatNewMessages,
          style: TextStyle(
            color: _t.primary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildBubble(ChatMsg msg) {
    // Фигурка рисуется без пузыря — форма сама себе пузырь. Так же в этом чате
    // ведёт себя сообщение из одних эмодзи.
    if (msg.isNote && !msg.deleted) return _buildNoteMessage(msg);
    final isMine = msg.uid == _myUid;
    final s = LocaleService.current;
    final seed = msg.id.hashCode;

    // Цвет пузыря: выбранный автором (msg.color) приоритетнее. Иначе — тема:
    // своё — насыщенный primary, партнёр — пастельный тон. Текст/лицо — авто-
    // контраст по яркости фона (белый на тёмном, тёмный на светлом).
    final Color bg;
    if (msg.deleted) {
      bg = _t.isDark ? _t.surfaceMuted : Colors.grey.shade300;
    } else if (msg.color != null) {
      bg = Color(msg.color!);
    } else if (_materialLook) {
      // Обычный вид: свои — primary, чужие — тональный контейнер. Ролей две,
      // и обе из схемы, поэтому чат следует за темой без ручных подмешиваний.
      final cs = ProfileTheme.themeFor(_t).colorScheme;
      bg = isMine ? cs.primary : cs.surfaceContainerHigh;
    } else if (isMine) {
      bg = _t.primary;
    } else {
      bg = _t.isDark
          ? _t.cardSurface
          : Color.lerp(_t.primary, Colors.white, 0.62)!;
    }
    // Цвет текста: выбранный автором приоритетнее, иначе авто-контраст по
    // фону (белый на тёмном, почти чёрный на светлом — считаем по WCAG, а не
    // по одному порогу яркости: на жёлтом/салатовом белый пропадал).
    final fg = msg.deleted
        ? _t.textSecondary
        : (msg.textColor != null ? Color(msg.textColor!) : readableTextOn(bg));
    final metaColor = fg.withOpacity(0.65);

    // Форма, поля и наклон пузыря — ChatBubbleShell (bubble_shell.dart).
    final tilt = ChatBubbleShell.tiltOf(_look, seed);
    // Выражение мордочки — то, что ВЫБРАЛ отправитель (msg.face). Нет → без
    // лица. В обычном виде мордочек нет вовсе: это украшение нашего чата.
    final expr = (_look == ChatLook.cozy || _look == ChatLook.sticker)
        ? _faceFromName(msg.face)
        : null;

    // Сообщение из одних эмодзи (1–3) рисуем крупно и БЕЗ пузыря (как в
    // мессенджерах). Не трогаем удалённые, с пином, ответом или своей мордочкой.
    _maybePrefetch(msg);
    // Фото и видео сообщения — альбомом во весь пузырь.
    final media = msg.deleted
        ? const <ChatAttachment>[]
        : [for (final a in msg.attachments) if (a.isVisual) a];
    final placeAtt = msg.deleted
        ? null
        : msg.attachments
            .where((a) => a.kind == ChatAttachKind.place || a.kind == ChatAttachKind.live)
            .firstOrNull;
    // Стикер — без пузыря, как крупные эмодзи.
    final stickerAtt = msg.deleted
        ? null
        : msg.attachments.where((a) => a.kind == ChatAttachKind.sticker).firstOrNull;
    // Файл, песня или аудиофайл — своя карточка.
    final fileAtt = msg.deleted
        ? null
        : msg.attachments
            .where((a) => const {ChatAttachKind.file, ChatAttachKind.audio, ChatAttachKind.song}.contains(a.kind))
            .firstOrNull;

    final double? bigEmoji =
        (msg.deleted ||
            msg.hasAttachments ||
            msg.pinId != null ||
            msg.replyToId != null ||
            expr != null)
        ? null
        : _emojiOnlySize(msg.text);

    Widget content;
    if (msg.deleted) {
      content = Text(
        s.chatDeletedPlaceholder,
        style: TextStyle(color: fg, fontStyle: FontStyle.italic, fontSize: 14),
      );
    } else if (msg.isVoice) {
      // Голосовое: волна занимает всю ширину пузыря, поэтому текстовая ветка
      // ниже ему не подходит. Кнопка «слушать» берёт цвет пузыря наоборот —
      // так она читается и на primary, и на тональной поверхности.
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (msg.replyToId != null) ...[
            _buildReplyQuote(msg, isMine, fg),
            const SizedBox(height: 6),
          ],
          VoiceBubble(
            msg: msg,
            foreground: fg,
            buttonBackground: fg.withValues(alpha: .92),
            buttonForeground: bg,
            isMine: isMine,
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (msg.isPinned) ...[
                Icon(Icons.push_pin_rounded, size: 11, color: metaColor),
                const SizedBox(width: 3),
              ],
              Text(
                _formatTime(msg.ts),
                style: TextStyle(fontSize: 10, color: metaColor),
              ),
              if (isMine) ...[
                const SizedBox(width: 4),
                Icon(
                  msg.ts <= _partnerReadTs
                      ? Icons.done_all_rounded
                      : Icons.done_rounded,
                  size: 14,
                  color: msg.ts <= _partnerReadTs
                      ? const Color(0xFF8FD3FF)
                      : metaColor,
                ),
              ],
            ],
          ),
        ],
      );
    } else if (msg.isCall) {
      // Звонок из комнаты или лент: значок трубки, «Звонок» и длительность.
      // Текст «Звонок · 4:12» в записи — для сборок, которые карточку не знают.
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: fg.withValues(alpha: .14), shape: BoxShape.circle),
            child: Icon(Icons.call_rounded, size: 20, color: fg),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                s.chatCallTitle,
                style: TextStyle(fontFamily: 'Onest', fontSize: 15, fontWeight: FontWeight.w700, color: fg),
              ),
              Text(
                '${callDuration(msg.callMs!)} · ${_formatTime(msg.ts)}',
                style: TextStyle(
                  fontFamily: 'Onest',
                  fontSize: 12,
                  color: metaColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      );
    } else if (stickerAtt != null) {
      final meta = _t.textMuted;
      content = Column(
        crossAxisAlignment: isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Пузыря нет, поэтому цитата — в цветах чужого пузыря: роли схемы
          // читаются на любом фоне чата, цвет текста своего пузыря — нет.
          if (msg.replyToId != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: _buildReplyQuote(msg, false, fg),
            ),
          Builder(builder: (_) {
            _maybeAutoPlay(msg, stickerAtt);
            return ChatStickerBubble(
              att: stickerAtt,
              messageId: msg.id,
              imageKey: _stickerKeys.putIfAbsent(msg.id, () => GlobalKey(debugLabel: 'stk-${msg.id}')),
              playing: _fx.playing,
              seen: _fx.seen,
              plus: PlusService.instance.active,
              onTap: () => _tapSticker(msg, stickerAtt),
            );
          }),
          _metaRow(msg, isMine, meta),
        ],
      );
    } else if (media.isNotEmpty) {
      content = _buildMediaContent(msg, media, isMine, fg, metaColor);
    } else if (fileAtt != null) {
      content = _buildFileAudioContent(msg, fileAtt, isMine, fg, metaColor);
    } else if (placeAtt != null) {
      content = _buildPlaceContent(msg, placeAtt, isMine, fg, metaColor);
    } else if (bigEmoji != null) {
      // Крупные эмодзи + мета снизу. Цвета меты — серые (фон-то не пузырь).
      final meta = _t.textMuted;
      content = Column(
        crossAxisAlignment: isMine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(msg.text, style: TextStyle(fontSize: bigEmoji, height: 1.05)),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (msg.isEdited) ...[
                Text(
                  s.chatEdited,
                  style: TextStyle(
                    fontSize: 10,
                    fontStyle: FontStyle.italic,
                    color: meta,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                _formatTime(msg.editedTs ?? msg.ts),
                style: TextStyle(fontSize: 10, color: meta),
              ),
              if (isMine) ...[
                const SizedBox(width: 4),
                Icon(
                  msg.ts <= _partnerReadTs
                      ? Icons.done_all_rounded
                      : Icons.done_rounded,
                  size: 14,
                  color: msg.ts <= _partnerReadTs ? _t.primary : meta,
                ),
              ],
            ],
          ),
        ],
      );
    } else {
      content = Column(
        crossAxisAlignment: isMine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (msg.replyToId != null) _buildReplyQuote(msg, isMine, fg),
          if (isChatDrawing(msg.pinId))
            ChatDrawingCard(
              imageUrl: msg.pinThumb ?? '',
              title: msg.pinTitle ?? trKey('chatDrawingTitle'),
              foreground: fg,
              onTap: () {
                final url = msg.pinThumb ?? '';
                if (url.isEmpty) return;
                openWidgetPhotoView(context,
                    imageUrl: url, authorName: msg.name);
              },
            )
          else if (msg.pinId != null)
            _buildPinChip(msg, isMine, fg),
          if (showsChatText(pinId: msg.pinId, text: msg.text))
            MdMessageText(
              msg.text,
              style: TextStyle(color: fg, fontSize: 15, height: 1.25),
            ),
          const SizedBox(height: 4),
          _metaRow(msg, isMine, metaColor),
        ],
      );
    }

    final hasReactions = msg.reactions.isNotEmpty;

    final Widget tilted;
    if (bigEmoji != null || stickerAtt != null) {
      // Крупные эмодзи без пузыря: тот же тап-таргет (двойной тап — реакция,
      // долгий — меню), но без фона/хвоста/наклона.
      tilted = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTapDown: (d) => _doubleTapAt = d.globalPosition,
        onDoubleTap: () => _quickReact(msg),
        onLongPress: () => _showMessageMenu(msg),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: content,
        ),
      );
    } else {
      // Пузырь: форма (кривые углы + хвостик-клювик со стороны отправителя)
      // рисуется painter'ом, текст/лицо — поверх. Тап — реакции, долгое — меню.
      // Альбом и карта стоят почти вплотную к краю пузыря (рамка 4 точки,
      // мордочке там места нет); с мордочкой — больше воздуха.
      final tight = media.isNotEmpty || placeAtt?.kind == ChatAttachKind.place;
      final core = ChatBubbleShell(
        look: _look,
        color: bg,
        seed: seed,
        isMine: isMine,
        maxWidth: MediaQuery.of(context).size.width * (hasReactions ? 0.6 : 0.72),
        tight: tight,
        faceRoom: expr != null && !tight,
        child: content,
      );
      final bubble = GestureDetector(
        onDoubleTapDown: (d) => _doubleTapAt = d.globalPosition,
        onDoubleTap: msg.deleted ? null : () => _quickReact(msg),
        onLongPress: msg.deleted ? null : () => _showMessageMenu(msg),
        // Мордочка — оверлеем в выбранной автором позиции (доли 0..1), по
        // умолчанию низ-центр. IgnorePointer — чтобы не перехватывала тапы.
        child: expr == null || media.isNotEmpty || placeAtt != null
            ? core
            : Stack(
                children: [
                  core,
                  Positioned.fill(
                    child: Align(
                      alignment: Alignment(
                        (msg.faceX ?? 0.5) * 2 - 1,
                        (msg.faceY ?? 0.78) * 2 - 1,
                      ),
                      child: IgnorePointer(
                        child: CustomPaint(
                          size: const Size(30, 16),
                          painter: _FacePainter(color: fg, expr: expr),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      );

      // Лёгкий наклон — «криво расположены».
      tilted = Transform.rotate(angle: tilt, child: bubble);
    }

    // Реакции — сбоку (со стороны центра).
    final chips = hasReactions ? _buildReactionChips(msg, isMine) : null;
    // Пузырь качается по эффекту стикера (волны «Скучаю», половины чата
    // «Привет!») и даёт эффекту свой прямоугольник.
    final swayed = StickerFxSway(controller: _fx, messageId: msg.id, child: tilted);
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: isMine
          ? [
              if (chips != null) ...[chips, const SizedBox(width: 6)],
              Flexible(child: swayed),
            ]
          : [
              Flexible(child: swayed),
              if (chips != null) ...[const SizedBox(width: 6), chips],
            ],
    );

    return _SwipeToReply(
      key: ValueKey('swipe_${msg.id}'),
      enabled: !msg.deleted,
      iconColor: _t.primary,
      onReply: () => _startReply(msg), // вибрация — внутри _startReply
      child: AnimatedContainer(
        // Ключ — для перехода по цитате + подсветки. Спокойные отступы между
        // пузырями (без налезания).
        key: _keyFor(msg.id),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        margin: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          color: _highlightMsgId == msg.id
              ? _t.primary.withOpacity(0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Align(
          alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
          child: row,
        ),
      ),
    );
  }

  /// Фигурка в ленте: сама форма, обод, время под ней. Обвязка та же, что у
  /// пузыря — свайп отвечает, долгое нажатие открывает меню, реакции сбоку.
  Widget _buildNoteMessage(ChatMsg msg) {
    final isMine = msg.uid == _myUid;
    final size = (MediaQuery.of(context).size.width * 0.56).clamp(150.0, 230.0);
    final cs = ProfileTheme.themeFor(_t).colorScheme;
    final hasReactions = msg.reactions.isNotEmpty;

    final figure = GestureDetector(
      behavior: HitTestBehavior.deferToChild,
      onLongPress: () => _showMessageMenu(msg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: isMine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (msg.replyToId != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: size),
                child: _buildReplyQuote(msg, isMine, cs.onSurfaceVariant),
              ),
            ),
          NoteBubble(
            key: ValueKey('note_${msg.id}'),
            msg: msg,
            isMine: isMine,
            size: size.toDouble(),
            partnerReadTs: _partnerReadTs,
            onOpenFull: () => _openNoteViewer(msg),
          ),
        ],
      ),
    );

    final chips = hasReactions ? _buildReactionChips(msg, isMine) : null;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: isMine
          ? [
              if (chips != null) ...[chips, const SizedBox(width: 6)],
              Flexible(child: figure),
            ]
          : [
              Flexible(child: figure),
              if (chips != null) ...[const SizedBox(width: 6), chips],
            ],
    );

    return _SwipeToReply(
      key: ValueKey('swipe_${msg.id}'),
      enabled: true,
      iconColor: _t.primary,
      onReply: () => _startReply(msg),
      child: AnimatedContainer(
        key: _keyFor(msg.id),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        margin: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          color: _highlightMsgId == msg.id
              ? _t.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Align(
          alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
          child: row,
        ),
      ),
    );
  }

  /// URL миниатюры пина: обложка для музыки/книги, кадр/фото для остального.
  String? _memoryThumb(Memory m) {
    if (m.type == MemoryType.music) return m.musicCoverUrl;
    if (m.type == MemoryType.book) return m.bookCoverUrl;
    if (m.type == MemoryType.movie) return m.moviePosterUrl;
    return m.imageUrl ??
        (m.imageUrls?.isNotEmpty == true ? m.imageUrls!.first : null);
  }

  /// Квадратная миниатюра пина: картинка по [thumb], иначе [emoji].
  Widget _pinThumbView({
    required String? thumb,
    required IconData icon,
    required double size,
    double radius = 6,
    double emojiSize = 20,
    Color? iconColor,
  }) {
    // Без миниатюры показываем иконку типа записи: она берёт цвет из темы, в
    // отличие от системного эмодзи, который в тёмной теме светился пятном.
    final fallback = Center(
      child: Icon(icon, size: emojiSize, color: iconColor ?? _t.primary),
    );
    if (thumb == null || thumb.isEmpty) {
      return SizedBox(width: size, height: size, child: fallback);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: StorageImage(
          imageUrl: thumb,
          fit: BoxFit.cover,
          memCacheWidth: 120,
          errorWidget: (_, _, _) => fallback,
        ),
      ),
    );
  }

  /// Чип прикреплённого пина внутри сообщения — с миниатюрой предпросмотра.
  Widget _buildPinChip(ChatMsg msg, bool isMine, Color fg) {
    // Миниатюра: из самого сообщения, иначе ищем пин в загруженном списке.
    Memory? mem;
    for (final p in _pins) {
      if (p.id == msg.pinId) {
        mem = p;
        break;
      }
    }
    final thumb = msg.pinThumb ?? (mem != null ? _memoryThumb(mem) : null);
    final icon = mem?.typeIcon ?? Icons.push_pin_rounded;
    return GestureDetector(
      onTap: () => _openPin(msg.pinId!),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: isMine ? fg.withOpacity(0.20) : _t.primaryLight,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _pinThumbView(
              thumb: thumb,
              icon: icon,
              size: 36,
              radius: 8,
              emojiSize: 18,
              iconColor: isMine ? fg : _t.primary,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                msg.pinTitle ?? 'Pin',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: isMine ? fg : _t.primary,
                ),
              ),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }

  Widget _buildMentionList() {
    final results = _mentionResults;
    // Показывать нечего — говорим об этом строкой. Пустая панель отвечает на
    // нажатие, а тишина читается как сломанная кнопка.
    if (results.isEmpty) {
      final s = LocaleService.current;
      return Container(
        color: _t.cardSurface,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.push_pin_rounded, size: 16, color: _t.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _pins.isEmpty ? s.chatPinEmpty : s.chatPinNoMatches,
                style: TextStyle(fontSize: 12.5, color: _t.textMuted),
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      constraints: const BoxConstraints(maxHeight: 220),
      color: _t.cardSurface,
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: results.map((m) {
          return ListTile(
            dense: true,
            leading: _pinThumbView(
              thumb: _memoryThumb(m),
              icon: m.typeIcon,
              size: 40,
            ),
            title: Text(
              _memoryLabel(m),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              m.typeLabel,
              style: TextStyle(fontSize: 11, color: _t.textMuted),
            ),
            onTap: () => _selectMention(m),
          );
        }).toList(),
      ),
    );
  }

  /// Кнопка оформления внутри поля: кружок цвета сообщения с выбранной
  /// мордочкой. Левая половина блока «мордочка + микрофон» (сплит-кнопка):
  /// 44 на 44, справа малые углы к микрофону.
  Widget _buildStyleButton(AppStrings s, ColorScheme cs) {
    final fill = _selectedColor ?? cs.primary;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.horizontal(
        left: Radius.circular(kComposerInner / 2),
        right: Radius.circular(kComposerSplitInner),
      ),
    );
    return Tooltip(
      message: s.chatStyleTooltip,
      child: AnimatedContainer(
        key: const ValueKey('composer-style'),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        width: kComposerInner,
        height: kComposerInner,
        decoration: ShapeDecoration(color: fill, shape: shape),
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              ChatHaptics.open();
              _showStyleSheet();
            },
            child: Center(
              child: _selectedFace == null
                  ? null
                  : CustomPaint(
                      size: const Size(30, 17),
                      painter: _FacePainter(
                        color: fill.computeLuminance() > 0.55
                            ? cs.onSurface
                            : Colors.white,
                        expr: _selectedFace!,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  /// Кнопка записи и отправки. Одна и та же в обычном поле и во время
  /// записи — палец держит именно её, и жест не должен рваться.
  Widget _buildSendMic(ColorScheme cs) => SendMicButton(
        hasText: _hasText,
        editing: _editing != null,
        noteMode: _noteMode,
        noteShape: _noteShape,
        onModeToggle: _toggleNoteMode,
        handsFree: _noteMode,
        // Пока нет записи, слева вплотную мордочка — один блок.
        joined: !_recording,
        primary: cs.primary,
        onPrimary: cs.onPrimary,
        idleBackground: cs.surfaceContainerHigh,
        idleForeground: cs.onSurfaceVariant,
        onSend: _send,
        onSendLater: _sendLater,
        onRecordStart: _noteMode ? _startNote : _startVoice,
        onRecordGesture: _noteMode ? _onNoteGesture : _onVoiceGesture,
        onRecordEnd: ({required cancelled, required locked}) => _noteMode
            ? _endNote(cancelled: cancelled, locked: locked)
            : _endVoice(cancelled: cancelled, locked: locked),
      );

  Widget _buildComposer(AppStrings s) {
    final cs = ProfileTheme.themeFor(_t).colorScheme;
    final banners = <Widget>[
      if (_replyingTo != null) _buildReplyComposerBanner(s),
      if (_editing != null)
        _buildBanner(
          key: const ValueKey('composer-edit'),
          icon: Icons.edit_rounded,
          title: s.chatEditMessage,
          text: _editing!.text,
          onClose: () {
            setState(() {
              _editing = null;
              _restoreStyleSnap();
            });
            _controller.clear();
          },
        ),
      if (_attachedPin != null)
        _buildBanner(
          key: const ValueKey('composer-pin'),
          icon: Icons.auto_stories_rounded,
          title: trKey('ca.memory'),
          text: _memoryLabel(_attachedPin!),
          onClose: () => setState(() => _attachedPin = null),
        ),
    ];
    return Container(
      decoration: BoxDecoration(color: _t.cardSurface),
      // Когда клавиатура открыта, Scaffold уже поднимает композер над ней —
      // добавлять инсет системной навигации не нужно (иначе двойной отступ
      // и большой зазор между полем и клавиатурой).
      padding: EdgeInsets.fromLTRB(
        12,
        8,
        12,
        8 +
            (MediaQuery.of(context).viewInsets.bottom > 0
                ? 0
                : MediaQuery.of(context).viewPadding.bottom),
      ),
      // Поле ввода по направлению «Б. Печенька» (макет 12.12.2026): скрепка,
      // поле и кнопка записи — одна высота 52 на одной линии.
      //
      // Идёт запись — поле уступает место полосе с таймером и волной. Кнопка
      // при этом ОСТАЁТСЯ тем же элементом (ключ `composer-send` в баре):
      // палец держит именно её, и вместе с ней живёт распознавание жеста.
      // Пока её убирали из дерева, арена жеста закрывалась на первом же кадре.
      child: ChatComposerBar(
        scheme: cs,
        banners: banners,
        filled: _hasText,
        replaceField: !_recording
            ? null
            : VoiceRecordingBar(
                embedded: true,
                elapsed: _voiceElapsed,
                levels: _voiceLevels,
                gesture: _voiceGesture,
                locked: _voiceLocked,
                onCancel: () => _finishVoice(cancelled: true),
                onSend: () => _finishVoice(cancelled: false),
              ),
        above: _recording && !_voiceLocked
            ? VoiceRecordingHint(gesture: _voiceGesture)
            : null,
        // Ведут к отмене — капсула краснеет, как прежняя полоса записи.
        capsuleColor: _recording && _voiceGesture == VoiceGesture.cancelling
            ? cs.errorContainer
            : null,
        attachButton: ComposerAttachButton(
          scheme: cs,
          open: _attachOpen,
          tooltip: trKey('ca.attach'),
          onTap: _openAttach,
        ),
        field: TextField(
          controller: _controller,
          focusNode: _focusNode,
          minLines: 1,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(
            fontFamily: ProfileTheme.bodyFont,
            fontSize: 16,
            height: 1.3,
            color: cs.onSurface,
          ),
          decoration: composerFieldDecoration(
            hint: s.chatHint,
            hintStyle: TextStyle(
              fontFamily: ProfileTheme.bodyFont,
              fontSize: 16,
              height: 1.3,
              color: cs.onSurfaceVariant,
            ),
          ),
        ),
        fieldTrailing: _buildStyleButton(s, cs),
        sendButton: _recording && _voiceLocked ? null : _buildSendMic(cs),
      ),
    );
  }

  /// Карточка над полем: правка сообщения, прикреплённое воспоминание.
  Widget _buildBanner({
    required IconData icon,
    required String title,
    required String text,
    required VoidCallback onClose,
    Key? key,
  }) {
    return ComposerBanner(
      key: key,
      scheme: ProfileTheme.themeFor(_t).colorScheme,
      icon: icon,
      title: title,
      text: text,
      onClose: onClose,
    );
  }
}

/// Насколько сжимается узор в карточке выбора фона. 70 px карточки против
/// ~360 px экрана — рисунок сжимаем примерно во столько же раз.
const double _kBgPreviewScale = 0.42;

/// Карточка узора в листе оформления: превью фона, два пузыря-намёка и подпись.
///
/// Обводка рисуется не `Border` поверх скруглённого клипа (на дуге оставался
/// зубец), а отдельным слоем поверх содержимого с тем же радиусом — край
/// выходит ровным при любой толщине.
class _ChatBgTile extends StatelessWidget {
  const _ChatBgTile({
    required this.background,
    required this.scheme,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final ChatBackground background;
  final ColorScheme scheme;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 70,
            height: 104,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: radius,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ChatBackgroundView(
                        background: background,
                        scheme: scheme,
                        scale: _kBgPreviewScale,
                      ),
                      // Два пузыря вместо одного прямоугольника: видно, как
                      // узор ведёт себя под перепиской, а не сам по себе.
                      Positioned(
                        left: 8,
                        top: 34,
                        child: _miniBubble(36, scheme.surfaceContainerHigh),
                      ),
                      Positioned(
                        right: 8,
                        top: 52,
                        child: _miniBubble(30, scheme.primary),
                      ),
                    ],
                  ),
                ),
                // Обводка поверх: у невыбранного — тонкий контур, у выбранного
                // кольцо primary.
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: selected
                            ? scheme.primary
                            : scheme.outlineVariant,
                        width: selected ? 2.5 : 1,
                      ),
                    ),
                  ),
                ),
                if (selected)
                  Positioned(
                    top: 5,
                    right: 5,
                    child: Container(
                      width: 19,
                      height: 19,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: 70,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniBubble(double width, Color color) => Container(
    width: width,
    height: 11,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(99),
    ),
  );
}

/// Элемент-разделитель: заголовок даты в ленте чата.
class _DateHeader {
  final DateTime day;
  const _DateHeader(this.day);
}

/// Элемент-разделитель: маркер «Новые сообщения».
class _UnreadMarker {
  const _UnreadMarker();
}

/// Строка «Вы закрепили…» в ленте — по времени закрепления.
class _PinNote {
  final ChatMsg msg;
  const _PinNote(this.msg);
}


/// Милая мордочка под текстом: две точки-глаза + выражение рта (в тон текста).
/// Влюблённость добавляет щёчки, подмигивание — глаз-чёрточку, playful — язычок.
class _FacePainter extends CustomPainter {
  final Color color;
  final _FaceExpr expr;
  const _FacePainter({required this.color, required this.expr});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fill = Paint()
      ..color = color
      ..isAntiAlias = true;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final eyeY = h * 0.30;
    final lx = w * 0.30;
    final rx = w * 0.70;

    // Глаза.
    canvas.drawCircle(Offset(lx, eyeY), 1.8, fill);
    if (expr == _FaceExpr.wink) {
      canvas.drawLine(Offset(rx - 3, eyeY), Offset(rx + 3, eyeY), stroke);
    } else {
      canvas.drawCircle(Offset(rx, eyeY), 1.8, fill);
    }

    // Щёчки у влюблённости.
    if (expr == _FaceExpr.love) {
      final cheek = Paint()..color = const Color(0xFFFF7A93).withOpacity(0.55);
      canvas.drawCircle(Offset(lx - 4, h * 0.58), 2.4, cheek);
      canvas.drawCircle(Offset(rx + 4, h * 0.58), 2.4, cheek);
    }

    // Рот.
    final my = h * 0.64;
    final mouth = Path();
    switch (expr) {
      case _FaceExpr.happy:
      case _FaceExpr.love:
        mouth.moveTo(w * 0.40, my);
        mouth.quadraticBezierTo(w * 0.50, my + 4.5, w * 0.60, my);
        canvas.drawPath(mouth, stroke);
        break;
      case _FaceExpr.wink:
        mouth.moveTo(w * 0.42, my);
        mouth.quadraticBezierTo(w * 0.50, my + 3.5, w * 0.58, my);
        canvas.drawPath(mouth, stroke);
        break;
      case _FaceExpr.playful:
        canvas.drawCircle(Offset(w * 0.50, my + 1), 2.4, fill);
        break;
      case _FaceExpr.sad:
        mouth.moveTo(w * 0.40, my + 3);
        mouth.quadraticBezierTo(w * 0.50, my - 2, w * 0.60, my + 3);
        canvas.drawPath(mouth, stroke);
        break;
      case _FaceExpr.calm:
        mouth.moveTo(w * 0.43, my + 1);
        mouth.lineTo(w * 0.57, my + 1);
        canvas.drawPath(mouth, stroke);
        break;
    }
  }

  @override
  bool shouldRepaint(_FacePainter old) =>
      old.color != color || old.expr != expr;
}

/// Влёт сообщения со своей стороны при открытии чата: горизонтальный сдвиг
/// от края к месту (FractionalTranslation — на свою ширину) + проявление.
/// Анимация одноразовая; при [animate]=false бабл сразу на месте (скролл/новые).
class _EntranceSlide extends StatefulWidget {
  final Widget child;
  final bool fromRight; // своё влетает справа, партнёра — слева
  final bool animate;
  final Duration delay;
  const _EntranceSlide({
    super.key,
    required this.child,
    required this.fromRight,
    required this.animate,
    required this.delay,
  });

  @override
  State<_EntranceSlide> createState() => _EntranceSlideState();
}

class _EntranceSlideState extends State<_EntranceSlide>
    with SingleTickerProviderStateMixin {
  // Контроллер создаётся ТОЛЬКО когда нужна анимация — при скролле/новых
  // сообщениях (animate=false) виджет показан сразу, без тикера.
  AnimationController? _c;
  Animation<double>? _t;

  @override
  void initState() {
    super.initState();
    if (!widget.animate) return;
    final c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _c = c;
    _t = CurvedAnimation(parent: c, curve: Curves.easeOutCubic);
    Future.delayed(widget.delay, () {
      if (mounted) c.forward();
    });
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    if (t == null) return widget.child; // без анимации — сразу на месте
    return AnimatedBuilder(
      animation: t,
      builder: (_, child) {
        final p = 1 - t.value; // 1 → 0 по ходу анимации
        final dx = p * (widget.fromRight ? 1.0 : -1.0);
        // Лёгкий поворот вокруг «своей стены» — сообщение как бы выезжает из неё.
        final angle = p * (widget.fromRight ? 0.05 : -0.05);
        return Transform.rotate(
          angle: angle,
          alignment: widget.fromRight
              ? Alignment.centerRight
              : Alignment.centerLeft,
          child: FractionalTranslation(
            translation: Offset(dx, 0),
            child: Opacity(opacity: t.value.clamp(0.0, 1.0), child: child),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Анимированный статус «печатает…» в хедере: к слову циклично добавляются
/// 1→3 точки. [prefix] — напр. «в сети · » (или пусто), [label] — «печатает».
class _TypingStatus extends StatefulWidget {
  final String prefix;
  final String label;
  final Color color;
  const _TypingStatus({
    required this.prefix,
    required this.label,
    required this.color,
  });

  @override
  State<_TypingStatus> createState() => _TypingStatusState();
}

class _TypingStatusState extends State<_TypingStatus>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final n = 1 + (_c.value * 3).floor().clamp(0, 2); // 1..3 точки
        return Text(
          '${widget.prefix}${widget.label}${'.' * n}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: widget.color,
          ),
        );
      },
    );
  }
}

/// Свайп-влево по сообщению, чтобы ответить (как в Telegram).
///
/// Резисторный свайп: бабл визуально сдвигается максимум на [_kMaxVisual] px и
/// НЕ уезжает по экрану — сколько бы ни тянули. Срабатывание ответа привязано к
/// реальному ходу пальца ([_kTriggerRaw] px), а не к смещению бабла, поэтому
/// случайный короткий свайп не триггерит. По отпусканию — плавный пружинный
/// возврат на место. Иконка ответа справа проявляется/растёт по ходу свайпа.
class _SwipeToReply extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final VoidCallback onReply;
  final Color iconColor;
  const _SwipeToReply({
    super.key,
    required this.child,
    required this.enabled,
    required this.onReply,
    required this.iconColor,
  });

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply>
    with SingleTickerProviderStateMixin {
  // Бабл визуально сдвигается максимум на столько px (rubber-band асимптота).
  static const double _kMaxVisual = 22;
  // Сколько пройти пальцем влево (px), чтобы сработал ответ.
  static const double _kTriggerRaw = 64;

  // Пружина заводится при первом смахивании, а не у каждого пузыря: тикер
  // держит слушателя у TickerMode экрана, и разбор сотен пузырей в одном
  // кадре упирался в его список (зависания чата в Google Play, 1.43).
  AnimationController? _ctrl;

  double _raw = 0; // накопленный ход пальца влево, >= 0
  double _springFrom = 0; // с какого _raw начался пружинный возврат
  bool _armed = false; // достигнут ли порог ответа

  AnimationController _spring() {
    final made = _ctrl;
    if (made != null) return made;
    final c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    final curve = CurvedAnimation(parent: c, curve: Curves.easeOutCubic);
    c.addListener(() {
      setState(() => _raw = _springFrom * (1 - curve.value));
    });
    _ctrl = c;
    return c;
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  // Смещение бабла: rubber-band — растёт всё медленнее, упираясь в _kMaxVisual.
  double get _visual => -_kMaxVisual * (_raw / (_raw + _kMaxVisual));

  void _onStart(DragStartDetails _) => _ctrl?.stop();

  void _onUpdate(DragUpdateDetails d) {
    final next = (_raw - d.primaryDelta!).clamp(0.0, 400.0);
    final crossed = next >= _kTriggerRaw;
    if (crossed && !_armed) HapticFeedback.selectionClick();
    setState(() {
      _raw = next;
      _armed = crossed;
    });
  }

  void _onEnd(DragEndDetails _) {
    if (_armed) widget.onReply();
    _armed = false;
    _springFrom = _raw;
    _spring().forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    // Стрелка-иконка ответа убрана по требованию — остаётся сам свайп с лёгким
    // сдвигом пузыря и срабатыванием ответа по достижении порога.
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _onStart,
      onHorizontalDragUpdate: _onUpdate,
      onHorizontalDragEnd: _onEnd,
      child: Transform.translate(
        offset: Offset(_visual, 0),
        child: widget.child,
      ),
    );
  }
}

/// Результат листа оформления сообщения.
class _MsgStyle {
  final Color? color; // null — цвет темы
  final Color? textColor; // null — авто-контраст по фону пузыря
  final _FaceExpr? face;
  final double fx;
  final double fy;
  final String text; // текст из превью (правится прямо в листе)
  const _MsgStyle(
    this.color,
    this.textColor,
    this.face,
    this.fx,
    this.fy,
    this.text,
  );
}

/// Лист «оформление сообщения»: HSV-пикер цвета (любой оттенок) + 5 недавних +
/// выбор мордочки + перетаскивание её позиции на превью пузыря.
class _StyleSheet extends StatefulWidget {
  final AppTheme theme;
  final Color? initialColor;
  final Color? initialTextColor;
  final _FaceExpr? initialFace;
  final double initialFx;
  final double initialFy;
  final String initialText;
  final List<Color> recent;
  // Для точного совпадения превью с настоящим пузырём: сид формы (углы+наклон),
  // время в мете и флаг «изменено».
  final int seed;
  final String time;
  final bool isEdited;
  const _StyleSheet({
    required this.theme,
    required this.initialColor,
    required this.initialTextColor,
    required this.initialFace,
    required this.initialFx,
    required this.initialFy,
    required this.initialText,
    required this.recent,
    required this.seed,
    required this.time,
    required this.isEdited,
  });

  @override
  State<_StyleSheet> createState() => _StyleSheetState();
}

class _StyleSheetState extends State<_StyleSheet> {
  late HSVColor _hsv;
  late bool _useTheme; // true → цвет темы (color = null)
  // Второй слой — цвет текста. _autoText → авто-контраст по фону (textColor
  // = null), иначе красим тем, что накрутили пикером.
  late HSVColor _textHsv;
  late bool _autoText;
  bool _editingText = false; // какой слой сейчас правит пикер
  late _FaceExpr? _face;
  late double _fx;
  late double _fy;
  late final TextEditingController _textCtrl;
  // Ключ пузыря-превью — чтобы перевести глобальные координаты перетаскивания
  // мордочки в доли 0..1 (мордочка тащится поверх редактируемого текста).
  final GlobalKey _bubbleKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _useTheme = widget.initialColor == null;
    _hsv = HSVColor.fromColor(widget.initialColor ?? widget.theme.primary);
    _autoText = widget.initialTextColor == null;
    _textHsv = HSVColor.fromColor(
      widget.initialTextColor ??
          readableTextOn(widget.initialColor ?? widget.theme.primary),
    );
    _face = widget.initialFace;
    _fx = widget.initialFx;
    _fy = widget.initialFy;
    _textCtrl = TextEditingController(text: widget.initialText);
    // Пузырь меряется по содержимому (TextPainter) — пересчитываем на каждый
    // ввод, чтобы ширина/перенос совпадали с настоящим сообщением вживую.
    _textCtrl.addListener(_onTextChanged);
  }

  void _onTextChanged() => setState(() {});

  @override
  void dispose() {
    _textCtrl.removeListener(_onTextChanged);
    _textCtrl.dispose();
    super.dispose();
  }

  Color get _color => _hsv.toColor();
  Color get _bg => _useTheme ? widget.theme.primary : _color;
  Color get _fg => _autoText ? readableTextOn(_bg) : _textHsv.toColor();

  /// Цвет слоя, который сейчас правит пикер (фон или текст).
  HSVColor get _activeHsv => _editingText ? _textHsv : _hsv;

  /// Пикер тронули — слой перестаёт быть «темой»/«авто» и берёт свой цвет.
  void _setActiveHsv(HSVColor v) => setState(() {
    if (_editingText) {
      _autoText = false;
      _textHsv = v;
    } else {
      _useTheme = false;
      _hsv = v;
    }
  });

  Widget _thumb() => Container(
    width: 14,
    height: 14,
    decoration: BoxDecoration(
      color: widget.theme.isDark ? widget.theme.cardSurface : Colors.white,
      shape: BoxShape.circle,
      border: Border.all(
        color: widget.theme.isDark ? widget.theme.cardBorder : Colors.black26,
      ),
    ),
  );

  Widget _circleBtn({
    required bool selected,
    required VoidCallback onTap,
    required Widget child,
  }) {
    final accent = widget.theme.primary;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? accent.withOpacity(0.12)
              : widget.theme.surfaceMuted,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? accent : widget.theme.divider,
            width: selected ? 2 : 1,
          ),
        ),
        child: child,
      ),
    );
  }

  Widget _label(String t) => Align(
    alignment: Alignment.centerLeft,
    child: Text(
      t,
      style: TextStyle(
        fontWeight: FontWeight.w700,
        color: widget.theme.textPrimary,
      ),
    ),
  );

  Widget _preview() {
    // Перетаскивание мордочки: глобальная точка → доли 0..1 от РЕАЛЬНОГО размера
    // пузыря (он обнимает текст, размер плавающий — берём его из RenderBox).
    void moveFace(Offset global) {
      final box = _bubbleKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) return;
      final p = box.globalToLocal(global);
      final sz = box.size;
      setState(() {
        _fx = (p.dx / sz.width).clamp(0.0, 1.0);
        _fy = (p.dy / sz.height).clamp(0.0, 1.0);
      });
    }

    // Та же геометрия, что у настоящего пузыря: кривые углы + наклон по сиду.
    final seed = widget.seed;
    final corners = BorderRadius.only(
      topLeft: Radius.circular(15 + seededUnit(seed, 1) * 17),
      topRight: Radius.circular(15 + seededUnit(seed, 2) * 17),
      bottomLeft: Radius.circular(15 + seededUnit(seed, 3) * 17),
      bottomRight: Radius.circular(15 + seededUnit(seed, 4) * 17),
    );
    final tilt = ChatBubbleShell.tiltOf(ChatLook.cozy, seed);
    final metaColor = _fg.withOpacity(0.65);
    final s = LocaleService.current;
    // Превью в листе оформления всегда показывает наш вид: настраивают тут
    // именно его — цвет пузыря и мордочку.
    const tailDrop = 9.0;
    final maxW = MediaQuery.of(context).size.width * 0.72;

    // Текст меряем РОВНО как настоящий пузырь (тот же стиль, тот же потолок
    // ширины и тот же textScaler) — и задаём полю эту точную ширину. Так перенос
    // строк и итоговая ширина пузыря совпадают 1:1 с отправленным сообщением,
    // а раз размер совпал — мордочка (доля от размера) встаёт туда же.
    // Шрифт наследуем из темы (как настоящий Text — он берёт Rubik из textTheme).
    // Иначе TextPainter/поле мерили бы дефолтным Roboto и ширина не совпала бы.
    final textStyle = DefaultTextStyle.of(
      context,
    ).style.merge(TextStyle(color: _fg, fontSize: 15, height: 1.25));
    // Те же отступы, что у настоящего пузыря: с мордочкой — просторнее.
    final bubblePad = _face == null
        ? const EdgeInsets.fromLTRB(14, 10, 14, 19)
        : const EdgeInsets.fromLTRB(18, 22, 18, 31);
    final contentMaxW = maxW - (bubblePad.left + bubblePad.right);
    // Пусто → меряем по тексту-подсказке, чтобы «Сообщение…» влезло в одну строку
    // (а не «Сообщени\nе…»); иначе — по самому тексту.
    final measureText = _textCtrl.text.isEmpty ? s.chatHint : _textCtrl.text;
    final tp = TextPainter(
      text: TextSpan(text: measureText, style: textStyle),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: null,
    )..layout(maxWidth: contentMaxW);
    // +3px — запас под курсор: TextField резервирует место под него в конце
    // строки, и без запаса последний символ переносится раньше настоящего Text.
    // На итоговый размер пузыря влияет незаметно (округляем вверх для надёжности).
    final textW = tp.width.ceilToDouble() + 3;

    final core = CustomPaint(
      painter: ChatBubblePainter(
        color: _bg,
        corners: corners,
        tailLeft: false, // своё сообщение — хвостик справа
        tailDrop: tailDrop,
      ),
      child: Container(
        key: _bubbleKey,
        constraints: BoxConstraints(maxWidth: maxW),
        padding: bubblePad,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: textW.clamp(0.0, contentMaxW),
              child: TextField(
                controller: _textCtrl,
                maxLines: null,
                cursorColor: _fg,
                style: textStyle,
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: _textCtrl.text.isEmpty ? s.chatHint : null,
                  hintStyle: TextStyle(
                    color: _fg.withOpacity(0.55),
                    fontSize: 15,
                    height: 1.25,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.isEdited) ...[
                  Text(
                    s.chatEdited,
                    style: TextStyle(
                      fontSize: 10,
                      fontStyle: FontStyle.italic,
                      color: metaColor,
                    ),
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  widget.time,
                  style: TextStyle(fontSize: 10, color: metaColor),
                ),
                const SizedBox(width: 4),
                Icon(Icons.done_rounded, size: 14, color: metaColor),
              ],
            ),
          ],
        ),
      ),
    );

    return Align(
      alignment: Alignment.centerRight,
      child: Transform.rotate(
        angle: tilt,
        child: _face == null
            ? core
            : Stack(
                children: [
                  core,
                  // Мордочка поверх (как в _buildBubble), но перетаскиваемая.
                  Positioned.fill(
                    child: Align(
                      alignment: Alignment(_fx * 2 - 1, _fy * 2 - 1),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (d) => moveFace(d.globalPosition),
                        onPanUpdate: (d) => moveFace(d.globalPosition),
                        // Размер 1:1 как в _buildBubble (30×16) и без отступа —
                        // иначе центр лица смещается от настоящей позиции.
                        child: CustomPaint(
                          size: const Size(30, 16),
                          painter: _FacePainter(color: _fg, expr: _face!),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _svSquare() {
    return LayoutBuilder(
      builder: (ctx, c) {
        final w = c.maxWidth;
        const h = 150.0;
        void upd(Offset p) => _setActiveHsv(
          _activeHsv
              .withSaturation((p.dx / w).clamp(0.0, 1.0))
              .withValue((1 - p.dy / h).clamp(0.0, 1.0)),
        );
        return GestureDetector(
          onPanDown: (d) => upd(d.localPosition),
          onPanUpdate: (d) => upd(d.localPosition),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: w,
              height: h,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ColoredBox(
                      color: HSVColor.fromAHSV(
                        1,
                        _activeHsv.hue,
                        1,
                        1,
                      ).toColor(),
                    ),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Colors.white, Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: _activeHsv.saturation * w - 7,
                    top: (1 - _activeHsv.value) * h - 7,
                    child: _thumb(),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _hueSlider() {
    return LayoutBuilder(
      builder: (ctx, c) {
        final w = c.maxWidth;
        const h = 22.0;
        void upd(Offset p) =>
            _setActiveHsv(_activeHsv.withHue((p.dx / w).clamp(0.0, 1.0) * 360));
        return GestureDetector(
          onPanDown: (d) => upd(d.localPosition),
          onPanUpdate: (d) => upd(d.localPosition),
          child: Container(
            width: w,
            height: h,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              gradient: const LinearGradient(
                colors: [
                  Color(0xFFFF0000),
                  Color(0xFFFFFF00),
                  Color(0xFF00FF00),
                  Color(0xFF00FFFF),
                  Color(0xFF0000FF),
                  Color(0xFFFF00FF),
                  Color(0xFFFF0000),
                ],
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: (_activeHsv.hue / 360) * w - 7,
                  top: h / 2 - 7,
                  child: _thumb(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Кружок готового цвета — применяется к активному слою.
  Widget _swatch(Color col) {
    final active = _editingText ? !_autoText : !_useTheme;
    final current = _editingText ? _textHsv.toColor() : _color;
    final selected = active && col.toARGB32() == current.toARGB32();
    return GestureDetector(
      onTap: () => _setActiveHsv(HSVColor.fromColor(col)),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: col,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? widget.theme.primary : widget.theme.divider,
            width: selected ? 3 : 1,
          ),
        ),
      ),
    );
  }

  /// Переключатель слоя: пикер ниже красит либо пузырь, либо текст. Точка
  /// слева от подписи — текущий цвет этого слоя.
  Widget _layerTabs() {
    final s = LocaleService.current;
    Widget tab(String label, Color swatch, bool active, VoidCallback onTap) {
      return Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              color: active
                  ? widget.theme.primary.withOpacity(0.12)
                  : widget.theme.surfaceMuted,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: active ? widget.theme.primary : widget.theme.divider,
                width: active ? 2 : 1,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: swatch,
                    shape: BoxShape.circle,
                    border: Border.all(color: widget.theme.divider),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: widget.theme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        tab(
          s.chatStyleBackground,
          _bg,
          !_editingText,
          () => setState(() => _editingText = false),
        ),
        const SizedBox(width: 10),
        tab(
          s.chatStyleTextColor,
          _fg,
          _editingText,
          () => setState(() => _editingText = true),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.theme.primary;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: widget.theme.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              _preview(),
              const SizedBox(height: 16),
              _label(LocaleService.current.chatStyleFace),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in _FaceExpr.values)
                    _circleBtn(
                      selected: _face == e,
                      onTap: () => setState(() => _face = e),
                      child: CustomPaint(
                        size: const Size(30, 18),
                        painter: _FacePainter(
                          color: widget.theme.textPrimary,
                          expr: e,
                        ),
                      ),
                    ),
                  _circleBtn(
                    selected: _face == null,
                    onTap: () => setState(() => _face = null),
                    child: Icon(
                      Icons.block_rounded,
                      color: widget.theme.textMuted,
                      size: 20,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _layerTabs(),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  // Сброс активного слоя: фон → цвет темы, текст → авто-контраст.
                  _circleBtn(
                    selected: _editingText ? _autoText : _useTheme,
                    onTap: () => setState(() {
                      if (_editingText) {
                        _autoText = true;
                      } else {
                        _useTheme = true;
                      }
                    }),
                    child: Icon(
                      _editingText
                          ? Icons.auto_awesome_outlined
                          : Icons.palette_outlined,
                      color: accent,
                      size: 20,
                    ),
                  ),
                  // Готовые цвета текста — белый и почти чёрный; для фона —
                  // недавние из истории.
                  if (_editingText)
                    for (final col in const [
                      Color(0xFFFFFFFF),
                      kDarkBubbleText,
                    ])
                      _swatch(col)
                  else
                    for (final col in widget.recent) _swatch(col),
                ],
              ),
              const SizedBox(height: 12),
              _svSquare(),
              const SizedBox(height: 12),
              _hueSlider(),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.pop(
                    context,
                    _MsgStyle(
                      _useTheme ? null : _color,
                      _autoText ? null : _textHsv.toColor(),
                      _face,
                      _fx,
                      _fy,
                      _textCtrl.text,
                    ),
                  ),
                  child: Text(
                    LocaleService.current.done,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
