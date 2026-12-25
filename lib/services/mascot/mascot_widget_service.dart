import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:home_widget/home_widget.dart';

import '../widget_updates.dart';
import 'package:path_provider/path_provider.dart';

import '../../models/cloud_mascot.dart';
import '../../models/mascot.dart';
import '../../models/mascot_anim.dart';
import '../../models/mascot_widget_data.dart';
import '../catalog_service.dart';
import '../home_widget_service.dart';
import '../launch_calm.dart';
import '../locale_service.dart';
import '../offline/media_view_cache.dart';
import '../pb_media_service.dart';
import 'mascot_art_source.dart';
import 'mascot_frame_render.dart';
import 'mascot_widget_keys.dart';

/// Подписи виджета на языке человека.
///
/// Собираются здесь, а не на нативной стороне: у расширений локализации нет.
/// Обе подписи сна кладутся разом — в 23:00 приложение может и не работать.
MascotWidgetLabels buildMascotWidgetLabels(MascotWidgetData data) {
  final s = LocaleService.current;

  final stage = switch (data.stage) {
    MascotStage.baby => s.mascotStageBaby,
    MascotStage.teen => s.mascotStageTeen,
    MascotStage.adult => s.mascotStageAdult,
  };

  final next = switch (data.stage) {
    MascotStage.baby => s.mascotWidgetToTeen(data.daysToNextStage),
    MascotStage.teen => s.mascotWidgetToAdult(data.daysToNextStage),
    MascotStage.adult => s.mascotWidgetGrown,
  };

  final sleeps = data.sleep.enabled;

  return MascotWidgetLabels(
    stage: stage,
    streak: s.mascotWidgetStreakLabel(data.streakDays),
    next: next,
    // Ночная сцена есть у восьмерых из тридцати с лишним, а у рисованных её
    // нет вовсе. Пустая подпись значащая: натив прячет пилюлю целиком, чтобы
    // не врать «не ложится спать» про картинку, которая одна на все часы.
    sleepDay: sleeps ? s.mascotWidgetAwakeUntil(_hhmm(data.sleep.from)) : '',
    sleepNight: sleeps ? s.mascotWidgetSleepsUntil(_hhmm(data.sleep.to)) : '',
    record: s.mascotWidgetRecord(data.recordStreak),
  );
}

String _hhmm(int minutes) {
  final m = minutes < 0 ? 0 : minutes % (24 * 60);
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

/// Кладёт кадры маскота туда, где их видит виджет рабочего стола.
class MascotWidgetService {
  MascotWidgetService._();

  static final MascotWidgetService instance = MascotWidgetService._();

  static const _dirName = 'mascot_widget';

  /// Сторона картинки непиксельного маскота. Больше не нужно: виджет 4×4 на
  /// плотном экране просит около 420 точек, а Binder держит немного.
  static const int _kSingleFrameSide = 432;

  /// Последнее, что уехало на стол: повторная публикация того же состояния
  /// только гоняет диск и будит четыре провайдера впустую.
  String? _lastSignature;

  /// Готовит картинку активного персонажа и будит все четыре размера.
  ///
  /// Работает с любым маскотом: пиксельный атлас режется на кадры, встроенный
  /// берётся из ассетов, каталожный и нарисованный человеком — из сети и
  /// хранилища. Подробности выбора — в `mascot_art_source.dart`.
  Future<void> publish({
    required String groupId,
    required Mascot mascot,
    MascotAnim? anim,
    required MascotWidgetData data,
    DateTime? now,
    bool force = false,
  }) async {
    final when = now ?? DateTime.now();
    final cloudIdle = CatalogService.instance.giftArt(kCloudIdleArtKey);
    // Неподвижный кадр: PNG 480 точек весит 37 КБ, анимация — 1,3 МБ.
    final art = mascotArtSource(mascot, anim, cloudIdleUrl: cloudIdle?.stillUrl ?? cloudIdle?.lgUrl);
    if (art.kind == MascotArtKind.none) {
      // Ту ждёт каталог: стирать стол незачем, кадр приедет с ним
      // (`MascotService._onCatalogChanged`).
      if (mascot.id != kCloudMascotId) await clear(groupId);
      return;
    }
    final signature = [
      groupId,
      mascot.id,
      data.name,
      art.kind.name,
      art.ref,
      data.atlasLevel,
      data.streakDays,
      data.recordStreak,
      data.sad,
      data.sleep.from,
      data.sleep.to,
      LocaleService.instance.language.code,
      // Сезонный наряд меняется первого числа: месяц в подписи держит кадр
      // свежим, не перерисовывая виджет каждый час.
      when.month,
    ].join('|');
    if (!force && signature == _lastSignature) return;
    // Кадр прошлого запуска ещё годится — не рисуем его заново на каждом входе.
    // Вторая просьба с тем же состоянием отпадает здесь же, до очереди.
    _lastSignature = signature;
    if (!force) {
      await LaunchCalm.instance.turn();
      if (_lastSignature != signature) return;
      if (await _stillThere(groupId, signature)) return;
    }

    var done = false;
    try {
      var frames = <MascotWidgetFrame, Uint8List>{};
      var strips = <MascotWidgetFrame, MascotFrameStrip>{};
      if (anim != null) {
        // Атлас открывается ОДИН раз: и кадры, и полосы режутся за проход.
        // Вторая загрузка промахивалась мимо кэша, и виджет оставался без
        // полос — то есть без движения.
        final sheet = await _sheetImage(anim.sheetUrl);
        if (sheet == null) return;
        try {
          frames = await renderMascotWidgetFrames(
            sheet: sheet,
            anim: anim,
            level: data.atlasLevel,
            now: when,
          );
          for (final kind in MascotWidgetFrame.values) {
            final strip = await renderMascotStrip(
              sheet: sheet,
              anim: anim,
              level: data.atlasLevel,
              now: when,
              frame: kind,
            );
            if (strip != null) strips[kind] = strip;
          }
        } finally {
          sheet.dispose();
        }
      } else {
        frames = await _singleFrame(art);
      }
      if (frames.isEmpty) return;

      final paths = await _writeFrames(groupId, frames);
      final stripPaths = await _writeStrips(groupId, strips);

      final keys = mascotWidgetKeys(
        groupId: groupId,
        data: data,
        labels: buildMascotWidgetLabels(data),
        framePaths: paths,
        framePx: anim?.frame ?? 0,
        pixel: art.pixel,
        stripDay: stripPaths[MascotWidgetFrame.day] ?? '',
        stripNight: stripPaths[MascotWidgetFrame.night] ?? '',
        stripSad: stripPaths[MascotWidgetFrame.sad] ?? '',
        animManifest: strips.isEmpty ? '' : jsonEncode(strips.values.first.manifest),
      );

      for (final e in keys.entries) {
        await HomeWidget.saveWidgetData<String>(e.key, e.value);
      }
      await HomeWidget.saveWidgetData<String>(_drawnKey(groupId), '$_drawnVersion|$signature');
      await _publishToAppGroup(keys, paths, data);
      await _wakeProviders();
      done = true;
    } catch (e) {
      debugPrint('MascotWidgetService.publish не справился: $e');
    } finally {
      // Не вышло — следующая просьба попробует снова.
      if (!done && _lastSignature == signature) _lastSignature = null;
    }
  }

  /// Меняется вместе с тем, КАК рисуется кадр: иначе после обновления на столе
  /// останется прежний рисунок.
  static const int _drawnVersion = 1;

  static String _drawnKey(String groupId) => 'mascot_${groupId.isEmpty ? 'solo' : groupId}_drawn';

  /// На столе уже это состояние, и файл кадра цел. Данные виджетов стираются
  /// вместе с аккаунтом, поэтому отметка чужого не переживает.
  Future<bool> _stillThere(String groupId, String signature) async {
    try {
      final g = groupId.isEmpty ? 'solo' : groupId;
      if (await HomeWidget.getWidgetData<String>(_drawnKey(groupId)) != '$_drawnVersion|$signature') return false;
      if (await HomeWidget.getWidgetData<String>('mascot_latest_group') != g) return false;
      final frame = await HomeWidget.getWidgetData<String>('mascot_${g}_frame_day') ?? '';
      return frame.isNotEmpty && File(frame).existsSync();
    } catch (_) {
      return false;
    }
  }

  /// iPhone: те же данные плоскими ключами и кадры в контейнере App Group.
  ///
  /// Расширение не видит песочницу приложения и привязки к паре не знает —
  /// оно читает ключи без группы, как это делает карта «Где мы».
  Future<void> _publishToAppGroup(
    Map<String, String> keys,
    Map<MascotWidgetFrame, String> paths,
    MascotWidgetData data,
  ) async {
    if (!Platform.isIOS) return;
    try {
      final g = keys['mascot_latest_group'] ?? 'solo';
      // Значения уже собраны для Android — переносим их один в один, чтобы
      // платформы не разошлись в подписях. Ключи перечислены буквально:
      // сторож `test/ios_widget_keys_test.dart` ищет в Dart ровно те строки,
      // что читает Swift, а склеенные из кусков он не находит.
      const fields = <String, String>{
        'ios_mascot_name': 'name',
        'ios_mascot_stage_label': 'stage_label',
        'ios_mascot_streak': 'streak',
        'ios_mascot_streak_label': 'streak_label',
        'ios_mascot_next_label': 'next_label',
        'ios_mascot_progress': 'progress',
        'ios_mascot_record': 'record',
        'ios_mascot_record_label': 'record_label',
        'ios_mascot_sleep_from': 'sleep_from',
        'ios_mascot_sleep_to': 'sleep_to',
        'ios_mascot_sleep_label_day': 'sleep_label_day',
        'ios_mascot_sleep_label_night': 'sleep_label_night',
        'ios_mascot_sad': 'sad',
        'ios_mascot_pixel': 'pixel',
        'ios_mascot_frame_px': 'frame_px',
      };
      for (final e in fields.entries) {
        await HomeWidget.saveWidgetData<String>(
          e.key,
          keys['mascot_${g}_${e.value}'] ?? '',
        );
      }

      // Старые кадры убираем: WidgetKit держит картинку по пути и показал бы
      // вчерашнего персонажа.
      await HomeWidgetService.instance.clearAppGroupMedia('mascotw_');
      final rev = DateTime.now().millisecondsSinceEpoch;
      const frameKeys = <MascotWidgetFrame, String>{
        MascotWidgetFrame.day: 'ios_mascot_frame_day',
        MascotWidgetFrame.night: 'ios_mascot_frame_night',
        MascotWidgetFrame.sad: 'ios_mascot_frame_sad',
      };
      for (final e in frameKeys.entries) {
        final local = paths[e.key];
        if (local == null || local.isEmpty) {
          await HomeWidget.saveWidgetData<String>(e.value, '');
          continue;
        }
        final shared = await HomeWidgetService.instance
            .appGroupReadablePath(local, 'mascotw_${e.key.name}_$rev.png');
        await HomeWidget.saveWidgetData<String>(e.value, shared);
      }

      await WidgetUpdates.update(iOSName: 'MascotWidget');
    } catch (e) {
      debugPrint('MascotWidgetService: iPhone не получил кадры — $e');
    }
  }

  /// Персонажа сняли: виджету больше нечего показывать.
  Future<void> clear(String groupId) async {
    final g = groupId.isEmpty ? 'solo' : groupId;
    try {
      for (final key in const ['frame_day', 'frame_night', 'frame_sad', 'id', 'name']) {
        await HomeWidget.saveWidgetData<String>('mascot_${g}_$key', '');
      }
      await _deleteGroupFiles(g);
      await _wakeProviders();
      _lastSignature = null;
    } catch (e) {
      debugPrint('MascotWidgetService.clear не справился: $e');
    }
  }

  /// Кладёт полосы кадров на диск. Манифест у них общий: строки одного
  /// атласа одинаковы и по размеру кадра, и по скорости.
  Future<Map<MascotWidgetFrame, String>> _writeStrips(
    String groupId,
    Map<MascotWidgetFrame, MascotFrameStrip> strips,
  ) async {
    if (strips.isEmpty) return {};
    final g = groupId.isEmpty ? 'solo' : groupId;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/$_dirName');
    dir.createSync(recursive: true);
    final rev = DateTime.now().millisecondsSinceEpoch;

    final out = <MascotWidgetFrame, String>{};
    for (final e in strips.entries) {
      final file = File('${dir.path}/mascot_${g}_strip_${e.key.name}_$rev.png');
      await file.writeAsBytes(e.value.png, flush: true);
      out[e.key] = file.path;
    }
    return out;
  }

  /// Одна картинка на все часы: встроенный, каталожный или нарисованный
  /// маскот. Ночной и грустной сцены у них нет — рисунок один.
  Future<Map<MascotWidgetFrame, Uint8List>> _singleFrame(MascotArtSource art) async {
    final bytes = switch (art.kind) {
      MascotArtKind.asset => await _assetBytes(art.ref),
      MascotArtKind.network => await _cachedBytes(art.ref, art.ref),
      MascotArtKind.storage => await _storageBytes(art.ref),
      _ => null,
    };
    if (bytes == null || bytes.isEmpty) return {};
    final small = await _fitTo(bytes, _kSingleFrameSide);
    return small == null ? {} : {MascotWidgetFrame.day: small};
  }

  Future<Uint8List?> _assetBytes(String asset) async {
    try {
      final data = await rootBundle.load(asset);
      return data.buffer.asUint8List();
    } catch (e) {
      debugPrint('MascotWidgetService: ассет $asset не прочитался — $e');
      return null;
    }
  }

  Future<Uint8List?> _cachedBytes(String key, String url) async {
    try {
      var hit = await OfflineImageCacheManager.instance.getFileFromCache(key);
      hit ??= await OfflineImageCacheManager.instance.downloadFile(url, key: key);
      return await hit.file.readAsBytes();
    } catch (e) {
      debugPrint('MascotWidgetService: картинка $key не скачалась — $e');
      return null;
    }
  }

  /// Нарисованный маскот лежит в хранилище пары, и ссылка на него живёт
  /// минуты. Ключ кэша — исходный `pb://`, иначе каждый показ качал бы заново.
  Future<Uint8List?> _storageBytes(String ref) async {
    final url = await PbMediaService().resolveUrlAuthed(ref) ?? ref;
    return _cachedBytes(ref, url);
  }

  /// Вписывает картинку в квадрат [side] точек, сохраняя пропорции.
  ///
  /// Рисунок человека приезжает мегапиксельным, а RemoteViews упирается в
  /// Binder: на этом уже пустели виджеты с фотографиями.
  Future<Uint8List?> _fitTo(Uint8List bytes, int side) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final longest = image.width > image.height ? image.width : image.height;
      if (longest <= side) {
        image.dispose();
        return bytes;
      }
      final k = side / longest;
      final w = (image.width * k).round().clamp(1, side);
      final h = (image.height * k).round().clamp(1, side);
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(
        image,
        ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      image.dispose();
      final small = await recorder.endRecording().toImage(w, h);
      try {
        final data = await small.toByteData(format: ui.ImageByteFormat.png);
        return data?.buffer.asUint8List();
      } finally {
        small.dispose();
      }
    } catch (e) {
      debugPrint('MascotWidgetService: картинка не ужалась — $e');
      return null;
    }
  }

  Future<ui.Image?> _sheetImage(String url) async {
    try {
      // Тот же склад, из которого атлас берёт `PixelMascotView`: ключ — сам
      // адрес листа, поэтому второй закачки не будет.
      var hit = await OfflineImageCacheManager.instance.getFileFromCache(url);
      hit ??= await OfflineImageCacheManager.instance.downloadFile(url);
      final bytes = await hit.file.readAsBytes();
      if (bytes.isEmpty) return null;
      final codec = await ui.instantiateImageCodec(bytes);
      return (await codec.getNextFrame()).image;
    } catch (e) {
      debugPrint('MascotWidgetService: атлас не прочитался — $e');
      return null;
    }
  }

  Future<Map<MascotWidgetFrame, String>> _writeFrames(
    String groupId,
    Map<MascotWidgetFrame, Uint8List> frames,
  ) async {
    final g = groupId.isEmpty ? 'solo' : groupId;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/$_dirName');
    dir.createSync(recursive: true);
    await _deleteGroupFiles(g);

    // Номер в имени: лончер держит картинку по пути и с прежним именем
    // показывал бы вчерашний кадр.
    final rev = DateTime.now().millisecondsSinceEpoch;
    final out = <MascotWidgetFrame, String>{};
    for (final e in frames.entries) {
      final file = File('${dir.path}/mascot_${g}_${e.key.name}_$rev.png');
      await file.writeAsBytes(e.value, flush: true);
      out[e.key] = file.path;
    }
    return out;
  }

  Future<void> _deleteGroupFiles(String g) async {
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/$_dirName');
      if (!dir.existsSync()) return;
      for (final f in dir.listSync()) {
        if (f is File && f.path.contains('mascot_${g}_')) {
          try {
            f.deleteSync();
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('MascotWidgetService: старые кадры не убрались — $e');
    }
  }

  Future<void> _wakeProviders() async {
    for (final p in kMascotWidgetProviders) {
      await WidgetUpdates.update(
        name: p,
        androidName: p,
        qualifiedAndroidName: 'com.togetherly.love.$p',
      );
    }
  }
}
