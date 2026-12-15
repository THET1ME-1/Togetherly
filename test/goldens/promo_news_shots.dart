// Кадры для ролика об обновлении 1.46.2 (скрепка, совместная карта, аватары
// в виджете): настоящие экраны приложения в 3× с настоящими фото.
//
//   PROMO_PHOTOS=~/Projects/GitHub/togetherly-news-promo/photos \
//     flutter test test/goldens/promo_news_shots.dart
//
// → build/promo-news/. Имя без `_test`: обычный прогон его не берёт.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:love_app/models/avatar_look.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/models/chat_look.dart';
import 'package:love_app/models/memory.dart';
import 'package:love_app/models/pair_point.dart';
import 'package:love_app/models/user_data.dart';
import 'package:love_app/screens/avatar_editor_screen.dart';
import 'package:love_app/screens/chat/attach_preview_screen.dart';
import 'package:love_app/screens/live_map_screen.dart';
import 'package:love_app/services/avatar_service.dart';
import 'package:love_app/services/chat/media_prep.dart';
import 'package:love_app/services/chat/picked_media.dart';
import 'package:love_app/services/live_location_service.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_palettes.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/avatar/avatar_view.dart';
import 'package:love_app/widgets/avatar/days_rooms_view.dart';
import 'package:love_app/widgets/chat/attach/album_grid.dart';
import 'package:love_app/widgets/chat/attach/attach_sheet.dart';
import 'package:love_app/widgets/chat/attach/audio_bubble.dart';
import 'package:love_app/widgets/chat/attach/file_bubble.dart';
import 'package:love_app/widgets/chat/attach/place_bubble.dart';
import 'package:love_app/widgets/chat/bubble_shell.dart';
import 'package:love_app/widgets/storage_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/banner_cache_fakes.dart';

const _out = 'build/promo-news';

Future<void> _font(String family, String path) async {
  final file = File(path);
  if (!file.existsSync()) return;
  await (FontLoader(family)..addFont(file.readAsBytes().then(ByteData.sublistView))).load();
}

Future<void> _settle(WidgetTester t, {int rounds = 6, int ms = 300}) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(WidgetTester t, GlobalKey key, String name, {double ratio = 3}) async {
  await t.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  final photosDir = Platform.environment['PROMO_PHOTOS'] ??
      '${Platform.environment['HOME']}/Projects/GitHub/togetherly-news-promo/photos';
  String photo(String id) => '$photosDir/$id.jpg';

  setUpAll(() async {
    await _font('Onest', 'assets/fonts/Onest.ttf');
    await _font('Unbounded', 'assets/fonts/Unbounded.ttf');
    await _font('MaterialIcons',
        '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    PlaceMap.debugNoMap = true;
    // Кэш картинок меток просит папки у path_provider — даём временную.
    final cacheDir = Directory.systemTemp.createTempSync('promo_news');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => cacheDir.path);
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLanguage(AppLanguage.ru);
  });

  final cs = ProfileTheme.schemeFor(AppThemes.pink);

  // Экран телефона 390×844 точек; снимок в 3× — 1170×2532.
  Future<GlobalKey> host(WidgetTester t, Widget child,
      {double w = 390, double h = 844, Color bg = Colors.transparent, ThemeData? theme}) async {
    t.view.physicalSize = Size(w * 3, h * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme ?? ProfileTheme.data(cs),
      home: MediaQuery(
        data: MediaQueryData(size: Size(w, h), devicePixelRatio: 3),
        child: RepaintBoundary(
          key: key,
          child: Material(type: MaterialType.transparency, child: ColoredBox(color: bg, child: child)),
        ),
      ),
    ));
    return key;
  }

  // ── Скрепка ───────────────────────────────────────────────────────────

  Widget bubble(Widget child, {required bool mine, int seed = 1, bool tight = true}) => ChatBubbleShell(
        look: ChatLook.cozy,
        color: mine ? cs.primary : Color.lerp(cs.primary, Colors.white, 0.62)!,
        seed: seed * 7919,
        isMine: mine,
        maxWidth: 390 * 0.72,
        tight: tight,
        child: child,
      );

  ChatAttachment pic(String id, int w, int h, {bool video = false}) => ChatAttachment(
        kind: video ? ChatAttachKind.video : ChatAttachKind.photo,
        url: photo(id),
        thumb: video ? photo(id) : '',
        w: w,
        h: h,
        ms: video ? 18000 : 0,
      );

  // Каждый пузырь отдельно, на прозрачном: ролик собирает ленту сам.
  Future<void> piece(WidgetTester t, String name, Widget child, {double w = 300, double h = 400}) async {
    final key = await host(t, Center(child: child), w: w, h: h);
    // Снимки 1200 точек разжимаются настоящими часами, потом плитка проявляется.
    await _settle(t, rounds: 12, ms: 500);
    await _shot(t, key, name);
  }

  const albumW = 390 * 0.72 - 8;

  // Текст сообщения — как в чате: Onest 15, под ним время и галочки.
  Widget text(String s, {required bool mine}) {
    final fg = mine ? cs.onPrimary : cs.onSurface;
    final meta = fg.withValues(alpha: 0.7);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(s, style: TextStyle(fontFamily: 'Onest', color: fg, fontSize: 15, height: 1.25)),
        const SizedBox(height: 4),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text('18:40', style: TextStyle(fontFamily: 'Onest', fontSize: 10, color: meta)),
          if (mine) ...[const SizedBox(width: 4), Icon(Icons.done_all_rounded, size: 14, color: meta)],
        ]),
      ],
    );
  }

  testWidgets('скрепка: текст', (t) async {
    await piece(t, 'bubble_text_her', bubble(text('Покажешь фотки с выходных?', mine: false), mine: false, seed: 6, tight: false), h: 140);
    await piece(t, 'bubble_text_me', bubble(text('Сейчас скину все', mine: true), mine: true, seed: 7, tight: false), h: 140);
  });

  testWidgets('скрепка: пузыри', (t) async {
    await piece(
        t,
        'bubble_album',
        bubble(
            AlbumGrid(messageId: 'a1', width: albumW, onOpen: (_) {}, items: [
              pic('129', 1200, 900),
              pic('164', 900, 1600, video: true),
              pic('431', 1200, 1200),
              pic('110', 1200, 900),
              pic('1053', 1200, 900),
            ]),
            mine: true),
        h: 460);
    await piece(
        t,
        'bubble_album_her',
        bubble(
            AlbumGrid(messageId: 'a2', width: albumW, onOpen: (_) {}, items: [
              pic('1040', 1200, 900),
              pic('401', 900, 1200),
              pic('429', 1200, 1200),
            ]),
            mine: false,
            seed: 2),
        h: 360);
    await piece(
        t,
        'bubble_file',
        bubble(
            SizedBox(
              width: 240,
              child: FileBubble(
                  att: const ChatAttachment(kind: ChatAttachKind.file, url: 'pb://x', name: 'Билеты на поезд.pdf', size: 2516582),
                  foreground: cs.onPrimary,
                  onOpen: () {}),
            ),
            mine: true,
            seed: 3,
            tight: false),
        h: 160);
    await piece(
        t,
        'bubble_song',
        bubble(
            SizedBox(
              width: 240,
              child: AudioBubble(
                att: const ChatAttachment(
                    kind: ChatAttachKind.song, title: 'Звёзды', artist: 'Uma2rman', preview: 'x', link: 'https://music.apple.com/x', ms: 30000),
                messageId: 's1',
                foreground: cs.onSurface,
                accent: cs.primary,
                onPlay: () {},
                onOpenLink: (_) {},
              ),
            ),
            mine: false,
            seed: 4,
            tight: false),
        h: 200);
    await piece(
        t,
        'bubble_live',
        bubble(
            SizedBox(
              width: 240,
              child: LiveBubble(
                att: ChatAttachment(
                    kind: ChatAttachKind.live,
                    lat: 47,
                    lng: 28,
                    until: DateTime.now().add(const Duration(minutes: 47)).millisecondsSinceEpoch),
                foreground: cs.onSurface,
                title: 'Аня делится, где она',
                points: const Stream.empty(),
                onOpen: (_) {},
              ),
            ),
            mine: false,
            seed: 5,
            tight: false),
        h: 160);
  });

  testWidgets('скрепка: лист', (t) async {
    final key = await host(
      t,
      Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: cs.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 24),
            child: AttachSheetBody(scheme: cs, onPick: (_) {}),
          ),
        ),
      ),
      h: 600,
    );
    // Пункты листа въезжают по очереди — ждём, пока встанут все.
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await _settle(t, rounds: 2);
    await _shot(t, key, 'sheet');
  });

  testWidgets('скрепка: окно отправки', (t) async {
    final picked = [
      PickedMedia(path: photo('129'), kind: ChatPickedKind.photo, w: 1200, h: 900, ms: 0, bytes: 3000000, thumb: ''),
      PickedMedia(path: photo('164'), kind: ChatPickedKind.video, w: 900, h: 1600, ms: 24000, bytes: 3000000, thumb: photo('164')),
      PickedMedia(path: photo('431'), kind: ChatPickedKind.photo, w: 1200, h: 1200, ms: 0, bytes: 3000000, thumb: ''),
    ];
    final key = await host(t,
        AttachPreviewScreen(initial: picked, quality: ChatQuality.sharp, pickMore: (_) async => const [], scheme: cs));
    await _settle(t, rounds: 12, ms: 500);
    await _shot(t, key, 'preview');
  });

  // ── Совместная карта ──────────────────────────────────────────────────

  // Метки берут фото через кэш приложения: ссылка `pb://` лежит в нём готовой.
  String ref(String img) => 'pb://media/promo$img/photo.jpg';
  Memory mem(String id, double lat, double lng, String place, String img) => Memory(
        id: id,
        groupId: 'g',
        authorUid: 'a',
        authorName: 'А',
        type: MemoryType.photo,
        createdAt: DateTime(2025, 5, 1),
        latitude: lat,
        longitude: lng,
        locationName: place,
        imageUrl: ref(img),
      );

  Future<void> photoCache(WidgetTester t) async {
    final manager = (await t.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('promo_cache');
      final m = fakeBannerManager(dir, FakeBannerServer((_) => const []));
      for (final id in ['129', '431', '164', '1053', '110', '1015', '1040', '401']) {
        await m.putFile('v2|${ref(id)}', File(photo(id)).readAsBytesSync(), fileExtension: 'jpg');
      }
      return m;
    }))!;
    StorageImage.debugCacheManager = manager;
    addTearDown(() => StorageImage.debugCacheManager = null);
  }

  final memories = [
    for (var i = 0; i < 6; i++) mem('home$i', 47.01 + i * .002, 28.86 + i * .002, 'Кишинёв', i.isEven ? '129' : '431'),
    mem('paris', 48.8566, 2.3522, 'Париж', '164'),
    mem('crete', 35.24, 24.81, 'Крит', '1053'),
    mem('luxor', 25.69, 32.64, 'Луксор', '110'),
    mem('alps', 46.5, 8.0, 'Альпы', '1015'),
    mem('bavaria', 47.55, 10.75, 'Бавария', '1040'),
    mem('istanbul', 41.01, 28.98, 'Стамбул', '401'),
  ];

  testWidgets('карта: глобус с местами', (t) async {
    LiveMapScreen.debugNoTiles = true;
    LiveMapScreen.debugPartner = (_, _) => Stream.value(null);
    LiveMapScreen.debugPoints = (_) => Stream.value(const <PairPoint>[]);
    addTearDown(() {
      LiveMapScreen.debugNoTiles = false;
      LiveMapScreen.debugPartner = null;
      LiveMapScreen.debugPoints = null;
    });
    await photoCache(t);
    final key = await host(
      t,
      LiveMapScreen(
        pairId: 'g',
        partnerUid: 'p1',
        partnerName: 'Аня',
        partnerAvatarUrl: '',
        myAvatarUrl: '',
        theme: AppThemes.pink,
        memories: memories,
      ),
    );
    await t.pump(const Duration(seconds: 5));
    await _settle(t, rounds: 6);
    final toGlobe = find.byKey(const ValueKey('live-to-globe'));
    if (toGlobe.evaluate().isNotEmpty) {
      await t.tap(toGlobe);
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }
    await _settle(t, rounds: 4);
    await _shot(t, key, 'globe_full');
    // Панель вниз: шар виден целиком.
    final handle = find.byKey(const ValueKey('live-panel-handle'));
    if (handle.evaluate().isNotEmpty) {
      await t.drag(handle, const Offset(0, 420));
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }
    await _settle(t, rounds: 6);
    await _shot(t, key, 'globe_00', ratio: 2.5);
    // Шар крутится пальцем: тянем понемногу и снимаем каждый шаг. В ролике
    // кадры идут с конца — места выезжают из-за края и встают на место.
    final g = await t.startGesture(const Offset(150, 300));
    for (var i = 1; i <= 72; i++) {
      await g.moveBy(const Offset(-4.5, 0.75));
      await t.pump(const Duration(milliseconds: 33));
      if (i % 6 == 0) await _settle(t, rounds: 1, ms: 60);
      await _shot(t, key, 'globe_${i.toString().padLeft(2, '0')}', ratio: 2.5);
    }
    await g.up();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });

  testWidgets('карта: наши точки', (t) async {
    LiveMapScreen.debugNoTiles = true;
    LiveMapScreen.debugPoints = (_) => Stream.value(const [
          PairPoint(id: 'p1', groupId: 'g', authorUid: 'a', name: 'Дом', icon: 'home', lat: 47.0105, lng: 28.8638),
          PairPoint(id: 'p2', groupId: 'g', authorUid: 'a', name: 'Работа', icon: 'work', lat: 47.0260, lng: 28.8350, radius: 100, who: 'p1', leave: true),
          PairPoint(id: 'p3', groupId: 'g', authorUid: 'a', name: 'Зал', icon: 'fitness_center', lat: 47.0050, lng: 28.8450),
        ]);
    LiveMapScreen.debugPartner = (_, _) => Stream.value(
        LivePoint(lat: 47.0106, lng: 28.8639, accuracy: 10, updatedAt: DateTime.now().millisecondsSinceEpoch));
    addTearDown(() {
      LiveMapScreen.debugNoTiles = false;
      LiveMapScreen.debugPoints = null;
      LiveMapScreen.debugPartner = null;
    });
    final key = await host(
      t,
      LiveMapScreen(
        pairId: 'g',
        partnerUid: 'p1',
        partnerName: 'Аня',
        partnerAvatarUrl: '',
        myAvatarUrl: '',
        theme: AppThemes.pink,
        memories: const [],
        initialCenter: const LatLng(47.0105, 28.8638),
      ),
    );
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(seconds: 2));
    await _settle(t, rounds: 2);
    await _shot(t, key, 'points');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });

  // ── Аватары и виджет ──────────────────────────────────────────────────

  final girl = AvatarLook.defaultFor('female').copyWith(
      hair: 'f1b1', top: 'shirt', clothColor: kAvatarClothColors[4],
      acc: const ['glasses', 'hoop'], pos: const {'glasses': AccPos(r: -8, s: 1.1)});
  final guy = AvatarLook.defaultFor('male').copyWith(top: 'hoodie', eyeShape: 'n5', eyeColor: const Color(0xFF3F8F9E));

  // Примерка: причёска, цвет, глаза, одежда, украшения — по шагу.
  final base = AvatarLook.defaultFor('female');
  final looks = <String, AvatarLook>{
    'try_0': base,
    'try_1': base.copyWith(hair: 'f2b3'),
    'try_2': base.copyWith(hair: 'f2b3', hairColor: kAvatarHairColors[5]),
    'try_3': base.copyWith(hair: 'f4b5', hairColor: kAvatarHairColors[6]),
    'try_4': base.copyWith(hair: 'f4b5', hairColor: kAvatarHairColors[6], top: 'hoodie', clothColor: kAvatarClothColors[1]),
    'try_5': base.copyWith(hair: 'f1b1', hairColor: kAvatarHairColors[1], top: 'hoodie', clothColor: kAvatarClothColors[1]),
    'try_6': base.copyWith(hair: 'f1b1', hairColor: kAvatarHairColors[1], top: 'shirt', clothColor: kAvatarClothColors[4]),
    'try_7': girl,
    'him': guy,
  };

  for (final h in ['lock_bob', 'strand_wavy', 'f1b2', 'f2b2', 'f3b2', 'f5b2', 'f6b2', 'f1b4', 'f2b6', 'f5b6', 'f3b3', 'f6b5', 'f2b1', 'f5b1']) {
    looks['hair_$h'] = base.copyWith(hair: h);
  }

  // Причёска выходит за холст (чёлка вперёд, пучок вверх): вокруг аватара
  // запас, чтобы ничего не срезалось. Аватар 320 стоит у низа и правее.
  for (final e in looks.entries) {
    testWidgets('аватар ${e.key}', (t) async {
      final key = await host(
          t,
          Padding(
            padding: const EdgeInsets.only(left: 60, top: 60),
            child: SizedBox(width: 320, height: 320, child: AvatarView(look: e.value)),
          ),
          w: 380,
          h: 380);
      await _settle(t, rounds: 3, ms: 700);
      await _shot(t, key, 'ava_${e.key}');
    });
  }

  testWidgets('виджет: две комнатки', (t) async {
    final key = await host(
      t,
      Center(
        child: SizedBox(
          width: 338,
          height: 158,
          child: DaysRoomsView(
            me: girl,
            partner: guy,
            myWall: const Color(0xFFFEEAF1),
            partnerWall: const Color(0xFFFFDDB4),
            days: '802',
            unit: 'дня',
            caption: '2 года вместе',
            since: 'С 2 октября 2024',
            aspectRatio: 338 / 158,
          ),
        ),
      ),
      w: 338,
      h: 158,
      theme: ThemeData(brightness: Brightness.light),
    );
    await _settle(t, rounds: 3, ms: 700);
    await _shot(t, key, 'rooms', ratio: 4);
  });

  testWidgets('редактор аватара', (t) async {
    AvatarService.instance.setPartner(guy);
    addTearDown(() => AvatarService.instance.setPartner(null));
    final ud = UserData()..applyOwnedFeatures(const ['ava:back_b1']);
    final theme = buildAppTheme(kPalettes[0], Brightness.light);
    final key = await host(
      t,
      AvatarEditorScreen(userData: ud, myGender: 'female', partnerGender: 'male', groupId: 'g'),
      theme: ProfileTheme.data(ProfileTheme.schemeFor(theme)),
    );
    await _settle(t, rounds: 3, ms: 900);
    await _shot(t, key, 'editor_hair');
    await t.tap(find.byType(Tab).at(3));
    await t.pumpAndSettle();
    await t.tap(find.text('Очки-сердечки'));
    await t.pump(const Duration(milliseconds: 400));
    await _settle(t, rounds: 3, ms: 900);
    await _shot(t, key, 'editor_acc');
    File('$_out/editor.json').writeAsStringSync(jsonEncode({'ok': true}));
  });
}
