import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/avatar_look.dart';
import 'avatar_art.dart';
import 'home_widget_service.dart';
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

/// Ключ виджета: путь к картинке пары из аватаров. Пусто — рисунок по полу.
String avatarCoupleKey(String group) => 'days_${group}_couple_path';

/// Аватары для виджета «Дни вместе»: свой образ (хранится на телефоне и в
/// записи виджета пары), образ партнёра (приходит из его записи) и картинка
/// пары, которую рисуют натив Android и расширение iPhone.
///
/// Пока своего образа нет, виджет рисует прежнюю пару по полу: аватар — выбор
/// человека, а не замена всем сразу.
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
    _stash = mineOk ? AvatarLook.tryParse(p.getString(_stashKey)) : null;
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

  /// Образ, убранный с виджета кнопкой «Вернуть рисунок»: редактор открывается
  /// с ним, собирать заново не нужно.
  AvatarLook? _stash;
  AvatarLook? get stash => _stash;
  static const _stashKey = 'avatar_look_stash';

  /// Сохраняет свой образ; null — вернуть на виджет прежний рисунок (образ
  /// остаётся в запасе).
  Future<void> save(AvatarLook? look) async {
    final p = await SharedPreferences.getInstance();
    if (look == null && _mine != null) {
      _stash = _mine;
      await p.setString(_stashKey, _mine!.encode());
    }
    _mine = look;
    if (look == null) {
      await p.remove(_prefsKey);
    } else {
      await p.setString(_prefsKey, look.encode());
      await p.setString(_prefsOwner, _uid);
    }
    notifyListeners();
    if (look == null) {
      _artSig = '';
      await HomeWidget.saveWidgetData<String>(avatarCoupleKey(_group.isEmpty ? 'solo' : _group), '');
      await _updateWidget();
    } else {
      await syncWidget();
    }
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
      // Своё `data` читаем целиком: в нём живут пояс, занятие, заметка.
      final existing = await PbDataService().loadWidgetOrThrow(g, uid);
      final raw = existing?.data['data'];
      final now = avatarFromData(raw);
      if (now == _mine) {
        _sent[g] = mark;
        return;
      }
      final data = withAvatar(raw is Map ? raw : const {}, _mine);
      if (await PbDataService().upsertWidget(g, uid, {'data': data})) _sent[g] = mark;
    } catch (e) {
      debugPrint('AvatarService: образ не ушёл в запись пары — $e');
    }
  }

  String _artSig = '';

  /// Картинка пары для виджета. Без своего образа — ключ пустой, натив рисует
  /// прежнюю пару по полу. Партнёр без образа — образ по умолчанию по его полу.
  Future<void> syncWidget() async {
    await ensureLoaded();
    final g = _group.isEmpty ? 'solo' : _group;
    final hw = HomeWidgetService.instance;
    final mine = _mine;
    // Своего образа нет — ключ не трогаем: стирает его только явный выбор
    // человека (`save(null)`). Фоновый процесс без входа образа не знает и
    // иначе сносил бы картинку со стола.
    if (mine == null) return;
    try {
      final pg = hw.cachedPartnerGender;
      final partner = _partner ?? AvatarLook.defaultFor(pg.isNotEmpty ? pg : (hw.cachedMyGender == 'female' ? 'male' : 'female'));
      final sig = '$g|${mine.encode()}|${partner.encode()}';
      final key = avatarCoupleKey(g);
      final known = await HomeWidget.getWidgetData<String>(key) ?? '';
      if (sig == _artSig && known.isNotEmpty && File(known).existsSync()) return;
      final png = await AvatarArt.couplePng(mine, partner);
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/avatar_widget')..createSync(recursive: true);
      // имя меняется с образом: расширение iPhone держит картинку по пути
      final name = 'ava_couple_${g}_${sig.hashCode.toUnsigned(32).toRadixString(36)}.png';
      for (final f in dir.listSync()) {
        if (f is File && f.path.contains('ava_couple_$g')) f.deleteSync();
      }
      final file = File('${dir.path}/$name')..writeAsBytesSync(png);
      await hw.clearAppGroupMedia('ava_couple_$g');
      final shared = await hw.appGroupReadablePath(file.path, name);
      if (shared.isEmpty) return;
      await HomeWidget.saveWidgetData<String>(key, shared);
      _artSig = sig;
      await _updateWidget();
    } catch (e) {
      debugPrint('AvatarService: картинка пары не собралась — $e');
    }
  }

  Future<void> _updateWidget() => WidgetUpdates.update(
        name: 'DaysCounterWidgetProvider',
        androidName: 'DaysCounterWidgetProvider',
      );
}
