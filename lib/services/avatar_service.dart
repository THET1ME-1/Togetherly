import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/avatar_look.dart';
import 'avatar_art.dart';
import 'home_widget_service.dart';
import 'launch_calm.dart';
import 'pb_data_service.dart';
import 'pocketbase_service.dart';
import 'widget_updates.dart';

/// Ключ образа в поле `data` своей записи виджета пары: так партнёр получает
/// мой аватар тем же живым каналом, что и пояс, и занятие (без новых полей
/// на сервере).
const String kAvatarDataKey = 'ava';

/// Образ из поля `data` записи виджета. Пусто и мусор — null.
AvatarLook? avatarFromData(dynamic data) => data is Map ? AvatarLook.tryParse(data[kAvatarDataKey]) : null;

/// Поле `data` с образом (null — убрать). Остальные ключи на месте: сервер
/// перезаписывает json целиком.
Map<String, dynamic> withAvatar(Map<dynamic, dynamic> data, AvatarLook? look) => {
      for (final e in data.entries)
        if (e.key.toString() != kAvatarDataKey) e.key.toString(): e.value,
      if (look != null) kAvatarDataKey: look.toJson(),
    };

/// Ключи виджета «Дни вместе»: картинки двух аватаров для комнаток (свой уже
/// отражён). Пусто — натив рисует прежний рисунок пары по полу, пока
/// приложение ни разу их не собрало.
String avatarMeKey(String group) => 'days_${group}_ava_me';
String avatarPartnerKey(String group) => 'days_${group}_ava_partner';

/// Аватары для виджета «Дни вместе»: свой образ (хранится на телефоне и в
/// записи виджета пары), образ партнёра (приходит из его записи) и картинка
/// пары, которую рисуют натив Android и расширение iPhone.
///
/// Пока свой образ не собран, на виджете образ по умолчанию по полу: прежний
/// рисунок пары владелец убрал (13.12.2026, «почему ты оставил старые рисунки»).
class AvatarService extends ChangeNotifier {
  AvatarService._();
  static final AvatarService instance = AvatarService._();

  static const _prefsKey = 'avatar_look_v1';
  static const _prefsOwner = 'avatar_look_owner';

  AvatarLook? _mine;
  AvatarLook? _partner;
  String _group = '';
  bool _loaded = false;

  AvatarLook? get mine => _mine;
  AvatarLook? get partner => _partner;
  bool get loaded => _loaded;

  String get _uid => PocketBaseService().userId ?? '';

  String _loadedFor = '';

  /// Загрузить, если ещё не грузили для этого аккаунта (сменили вход — заново).
  Future<void> ensureLoaded() async {
    if (_loaded && _loadedFor == _uid) return;
    await load();
  }

  /// Свой образ с телефона. Образ чужого аккаунта (вышел и вошёл другим) не берём.
  Future<void> load() async {
    _loadedFor = _uid;
    final p = await SharedPreferences.getInstance();
    final owner = p.getString(_prefsOwner) ?? '';
    final mineOk = owner.isNotEmpty && owner == _uid;
    _mine = mineOk ? AvatarLook.tryParse(p.getString(_prefsKey)) : null;
    _loaded = true;
    notifyListeners();
  }

  /// Привязка к паре: свой образ уезжает в её запись, если его там нет.
  Future<void> bind(String groupId) async {
    await ensureLoaded();
    if (_group != groupId) {
      _group = groupId;
      _partner = null;
    }
    unawaited(_push());
    unawaited(syncWidget());
  }

  void unbind() {
    _group = '';
    _partner = null;
  }

  /// Образ партнёра из его записи виджета. Сменился — перерисовать картинку.
  void setPartner(AvatarLook? look) {
    if (look == _partner) return;
    _partner = look;
    notifyListeners();
    unawaited(syncWidget());
  }

  /// Сохраняет свой образ и перерисовывает картинку виджета.
  Future<void> save(AvatarLook look) async {
    final p = await SharedPreferences.getInstance();
    _mine = look;
    await p.setString(_prefsKey, look.encode());
    await p.setString(_prefsOwner, _uid);
    notifyListeners();
    await syncWidget(now: true);
    await _push(force: true);
  }

  /// Что уже лежит в записи пары — повторно не пишем.
  final Map<String, String> _sent = {};

  Future<void> _push({bool force = false}) async {
    final g = _group, uid = _uid;
    if (g.isEmpty || g == 'solo' || uid.isEmpty) return;
    final mark = _mine?.encode() ?? '';
    if (!force && _sent[g] == mark) return;
    try {
      final saved = await PbDataService().editWidgetData(
        g,
        uid,
        (data) => avatarFromData(data) == _mine ? null : withAvatar(data, _mine),
      );
      if (saved) _sent[g] = mark;
    } catch (e) {
      debugPrint('AvatarService: образ не ушёл в запись пары — $e');
    }
  }

  String _artSig = '';

  /// Картинка пары для виджета. Кто образ не собрал (я или партнёр) — стоит
  /// образом по умолчанию по своему полу.
  Future<void> syncWidget({bool now = false}) async {
    // На входе образ партнёра приезжает вслед за своим: рисуем раз, когда оба
    // уже здесь и главную не листают.
    if (!now) await LaunchCalm.instance.turn();
    await ensureLoaded();
    final g = _group.isEmpty ? 'solo' : _group;
    final hw = HomeWidgetService.instance;
    // Фоновый процесс без входа своего образа не знает (он привязан к
    // аккаунту) и затёр бы собранный аватар образом по умолчанию.
    if (_mine == null && _uid.isEmpty) return;
    final mine = _mine ?? AvatarLook.defaultFor(hw.cachedMyGender == 'male' ? 'male' : 'female');
    try {
      final pg = hw.cachedPartnerGender;
      final partner = _partner ?? AvatarLook.defaultFor(pg.isNotEmpty ? pg : (hw.cachedMyGender == 'female' ? 'male' : 'female'));
      final sig = '$g|${mine.encode()}|${partner.encode()}';
      final meKey = avatarMeKey(g), partnerKey = avatarPartnerKey(g);
      final known = [await HomeWidget.getWidgetData<String>(meKey) ?? '', await HomeWidget.getWidgetData<String>(partnerKey) ?? ''];
      // Имя картинки держит образ, поэтому прежние видно и после перезапуска:
      // раньше обе рисовались заново на каждом входе.
      final tag = sig.hashCode.toUnsigned(32).toRadixString(36);
      final same = sig == _artSig || known.every((p) => p.endsWith('_$tag.png'));
      if (same && known.every((p) => p.isNotEmpty && File(p).existsSync())) return;
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/avatar_widget')..createSync(recursive: true);
      // имя меняется с образом: расширение iPhone держит картинку по пути
      for (final f in dir.listSync()) {
        if (f is File && f.path.contains('ava_${g}_')) f.deleteSync();
      }
      await hw.clearAppGroupMedia('ava_${g}_');
      // свой — отражён: в левой комнатке смотрит на стык
      final paths = <String>[];
      for (final (who, look, flip) in [('me', mine, true), ('partner', partner, false)]) {
        final name = 'ava_${g}_${who}_$tag.png';
        final file = File('${dir.path}/$name')..writeAsBytesSync(await AvatarArt.avatarPng(look, flip: flip));
        final shared = await hw.appGroupReadablePath(file.path, name);
        if (shared.isEmpty) return;
        paths.add(shared);
      }
      await HomeWidget.saveWidgetData<String>(meKey, paths[0]);
      await HomeWidget.saveWidgetData<String>(partnerKey, paths[1]);
      _artSig = sig;
      await _updateWidget();
    } catch (e) {
      debugPrint('AvatarService: аватары для виджета не собрались — $e');
    }
  }

  Future<void> _updateWidget() => WidgetUpdates.update(
        name: 'DaysCounterWidgetProvider',
        androidName: 'DaysCounterWidgetProvider',
      );
}
