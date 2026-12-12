import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:latlong2/latlong.dart';
import 'package:love_app/models/chat_attachment.dart';
import 'package:love_app/models/chat_look.dart';
import 'package:love_app/widgets/chat/bubble_shell.dart';
import 'package:love_app/models/chat_msg.dart';
import 'package:love_app/screens/chat/attach_preview_screen.dart';
import 'package:love_app/screens/chat/chat_media_screen.dart';
import 'package:love_app/screens/chat/chat_place_screen.dart';
import 'package:love_app/screens/chat/media_viewer_screen.dart';
import 'package:love_app/screens/chat/song_pick_screen.dart';
import 'package:love_app/services/chat/chat_media_repo.dart';
import 'package:love_app/services/chat/media_prep.dart';
import 'package:love_app/services/chat/nearby_places.dart';
import 'package:love_app/services/chat/picked_media.dart';
import 'package:love_app/services/chat/song_search.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/chat/attach/album_grid.dart';
import 'package:love_app/widgets/chat/attach/attach_sheet.dart';
import 'package:love_app/widgets/chat/attach/audio_bubble.dart';
import 'package:love_app/widgets/chat/attach/file_bubble.dart';
import 'package:love_app/widgets/chat/attach/place_bubble.dart';
import 'package:love_app/widgets/settings/chat_storage_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Экраны скрепки на розовой теме для сверки с макетом
/// (https://claude.ai/artifact/HnjR8qRiec9pXo9Hj5fo5K).
///
/// Имя без `_test`: файл для глаз.
/// `flutter test test/goldens/chat_attach_preview.dart` → `build/chat-attach/`.
Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  var any = false;
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) continue;
    loader.addFont(file.readAsBytes().then(ByteData.sublistView));
    any = true;
  }
  if (any) await loader.load();
}

/// Снимок-заглушка: мягкий градиент с «горизонтом», чтобы видно было кадр.
String _photo(Directory dir, String name, int w, int h, List<int> a, List<int> b) {
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    final t = y / h;
    for (var x = 0; x < w; x++) {
      final s = (x / w) * 0.25;
      im.setPixelRgb(x, y, (a[0] + (b[0] - a[0]) * (t + s)).clamp(0, 255).toInt(),
          (a[1] + (b[1] - a[1]) * (t + s)).clamp(0, 255).toInt(), (a[2] + (b[2] - a[2]) * (t + s)).clamp(0, 255).toInt());
    }
  }
  final f = File('${dir.path}/$name.jpg')..writeAsBytesSync(img.encodeJpg(im, quality: 85));
  return f.path;
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('build/chat-attach')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

/// Картинки с диска разжимаются настоящими часами — даём им время.
Future<void> _settleImages(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  late Directory dir;
  late List<String> shots;

  setUpAll(() async {
    await _loadFont('Onest', ['assets/fonts/Onest.ttf']);
    await _loadFont('Unbounded', ['assets/fonts/Unbounded.ttf']);
    await _loadFont('MaterialIcons', [
      '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache'
          '/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    dir = Directory.systemTemp.createTempSync('chat_attach_preview');
    shots = [
      _photo(dir, 'sea', 1200, 900, [120, 170, 210], [235, 205, 170]),
      _photo(dir, 'market', 900, 1600, [190, 140, 110], [90, 60, 55]),
      _photo(dir, 'park', 1200, 900, [150, 190, 130], [70, 100, 70]),
      _photo(dir, 'city', 1200, 1200, [120, 110, 150], [230, 180, 150]),
      _photo(dir, 'cake', 900, 1200, [240, 200, 200], [170, 110, 120]),
    ];
    PlaceMap.debugNoMap = true;
    ChatPlaceScreen.debugNoMap = true;
  });

  final cs = ProfileTheme.schemeFor(AppThemes.pink);

  Widget phone(Widget child, {double w = 390, double h = 844, double scale = 1}) => Padding(
        padding: const EdgeInsets.all(10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: SizedBox(
            width: w,
            height: h,
            child: MediaQuery(
              data: MediaQueryData(size: Size(w, h), textScaler: TextScaler.linear(scale), devicePixelRatio: 3),
              child: Theme(data: ProfileTheme.data(cs), child: child),
            ),
          ),
        ),
      );

  Future<void> sheet(WidgetTester tester, String name, List<Widget> phones, {double height = 1900}) async {
    LocaleService.instance.setLanguage(AppLanguage.ru);
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = Size(phones.length * 410.0 * 2 + 40, height);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ProfileTheme.data(cs),
      home: RepaintBoundary(
        key: key,
        child: ColoredBox(
          color: const Color(0xFF171210),
          child: Align(alignment: Alignment.topLeft, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: phones)),
        ),
      ),
    ));
    await _settleImages(tester);
    await _shot(tester, key, name);
  }

  // Лента: альбомы, файл, песня, место, живое место — в настоящей оболочке
  // пузыря (ChatBubbleShell), во всех четырёх видах чата.
  testWidgets('лента', (tester) async {
    var look = ChatLook.cozy;
    var seed = 0;
    Widget bubble(Widget child, {bool mine = true, double pad = 4}) {
      final s = ++seed * 7919;
      return Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
          child: Transform.rotate(
            angle: ChatBubbleShell.tiltOf(look, s),
            child: ChatBubbleShell(
              look: look,
              color: look == ChatLook.material
                  ? (mine ? cs.primary : cs.surfaceContainerHigh)
                  : (mine ? cs.primary : Color.lerp(cs.primary, Colors.white, 0.62)!),
              seed: s,
              isMine: mine,
              maxWidth: 390 * 0.72,
              tight: pad == 4,
              child: child,
            ),
          ),
        ),
      );
    }
    List<ChatAttachment> album(List<int> idx) => [
          for (final i in idx)
            ChatAttachment(
              kind: i == 1 ? ChatAttachKind.video : ChatAttachKind.photo,
              url: shots[i],
              thumb: i == 1 ? shots[i] : '',
              w: i == 1 || i == 4 ? 900 : 1200,
              h: i == 1 ? 1600 : (i == 4 ? 1200 : (i == 3 ? 1200 : 900)),
              ms: i == 1 ? 18000 : 0,
            ),
        ];
    final w = 390 * 0.72 - 8;
    Widget feed(double width, double scale) => Scaffold(
          backgroundColor: cs.surface,
          body: ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              bubble(AlbumGrid(messageId: 'a1', items: album([0, 1, 2]), width: w, onOpen: (_) {}), mine: false),
              bubble(AlbumGrid(messageId: 'a2', items: album([0, 2, 3, 4, 1]), width: w, onOpen: (_) {})),
              bubble(AlbumGrid(messageId: 'a3', items: album([4]), width: w, spoiler: true, onOpen: (_) {}), mine: false),
              bubble(
                  SizedBox(
                    width: 240,
                    child: FileBubble(
                        att: const ChatAttachment(
                            kind: ChatAttachKind.file, url: 'pb://x', name: 'Билеты на поезд.pdf', size: 2516582),
                        foreground: cs.onPrimary,
                        onOpen: () {}),
                  ),
                  pad: 12),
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
                  pad: 12),
              bubble(
                  SizedBox(
                    width: w,
                    child: PlaceBubble(
                        att: const ChatAttachment(
                            kind: ChatAttachKind.place, lat: 47, lng: 28, title: 'Кофейня у парка', addr: 'ул. Пушкина, 12'),
                        foreground: cs.onSurface,
                        meters: 1400,
                        onOpen: () {}),
                  ),
                  mine: false),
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
                  pad: 12),
              bubble(
                  SizedBox(
                    width: 240,
                    child: FileBubble(
                      att: const ChatAttachment(
                          kind: ChatAttachKind.file, url: '/tmp/v.mov', name: 'Наше видео с моря.mov', size: 222298112),
                      foreground: cs.onPrimary,
                      progress: 0.23,
                      sending: true,
                      onCancel: () {},
                      onOpen: () {},
                    ),
                  ),
                  pad: 12),
            ],
          ),
        );
    final phones = <Widget>[];
    for (final l in ChatLook.values) {
      look = l;
      seed = 0;
      phones.add(phone(feed(390, 1), h: 1750));
    }
    look = ChatLook.cozy;
    seed = 0;
    phones.add(phone(feed(320, 1.3), w: 320, h: 1750, scale: 1.3));
    await sheet(tester, 'feed', phones, height: 3600);
  });

  testWidgets('лист, отправка, песня, место', (tester) async {
    final picked = [
      for (final (i, p) in shots.take(3).indexed)
        PickedMedia(
            path: p,
            kind: i == 1 ? ChatPickedKind.video : ChatPickedKind.photo,
            w: i == 1 ? 900 : 1200,
            h: i == 1 ? 1600 : 900,
            ms: i == 1 ? 24000 : 0,
            bytes: 3000000,
            thumb: i == 1 ? p : ''),
    ];
    final sheetPhone = Scaffold(
      backgroundColor: const Color(0x99000000),
      body: Align(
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
    );
    await sheet(tester, 'screens', [
      phone(sheetPhone),
      phone(AttachPreviewScreen(initial: picked, quality: ChatQuality.sharp, pickMore: (_) async => const [], scheme: cs)),
      phone(ChatPlaceScreen(
        start: const LatLng(47.0245, 28.8323),
        scheme: cs,
        address: (_) async => 'ул. Пушкина, 12',
        nearby: (_) async => const [
          NearbyPlace(name: 'Кофейня у парка', kind: NearbyKind.cafe, point: LatLng(47.025, 28.833), meters: 120),
          NearbyPlace(name: 'Парк Победы', kind: NearbyKind.park, point: LatLng(47.026, 28.83), meters: 300),
          NearbyPlace(name: 'Наше место', kind: NearbyKind.ours, point: LatLng(47.03, 28.84), meters: 2100),
        ],
      )),
      phone(SongPickScreen(scheme: cs, preview: false)),
    ]);
  });

  testWidgets('просмотр, медиа, память', (tester) async {
    final now = DateTime.now();
    ChatMsg m(String id, int days, List<int> idx) => ChatMsg(
          id: id,
          uid: id == 'b' ? 'her' : 'me',
          name: 'Аня',
          text: '',
          ts: now.subtract(Duration(days: days)).millisecondsSinceEpoch,
          attachments: [
            for (final i in idx)
              ChatAttachment(
                  kind: i == 1 ? ChatAttachKind.video : ChatAttachKind.photo,
                  url: shots[i],
                  thumb: i == 1 ? shots[i] : '',
                  w: 10,
                  h: 10,
                  ms: i == 1 ? 18000 : 0),
          ],
        );
    final msgs = [m('a', 0, [0, 1, 2]), m('b', 1, [3, 4]), m('c', 40, [2, 0, 4])];
    final stats = ChatMediaStats.fromJson({
      'tabs': {
        'visual': {'n': 248, 'bytes': 0},
        'file': {'n': 12, 'bytes': 0},
        'music': {'n': 9, 'bytes': 0},
        'voice': {'n': 431, 'bytes': 0},
        'places': {'n': 6, 'bytes': 0},
      },
      'bytes': 1288490188,
      'months': {
        'visual': [
          {'month': monthKeyOf(msgs[0].ts), 'n': 23, 'bytes': 100663296},
          {'month': monthKeyOf(msgs[2].ts), 'n': 61, 'bytes': 325058560},
        ],
      },
    });
    await sheet(tester, 'more', [
      phone(MediaViewerScreen(
        messageId: 'a',
        items: msgs[0].attachments,
        index: 0,
        author: 'Аня',
        at: now.subtract(const Duration(days: 1)),
        caption: 'Вот что нашли на рынке',
      )),
      phone(ChatMediaScreen(
        myUid: 'me',
        scheme: cs,
        loadStats: () async => stats,
        loadPage: (tab, _) async => (items: tab == ChatMediaTab.visual ? msgs : <ChatMsg>[], more: false),
        phoneBytes: () async => 356515840,
      )),
      phone(Scaffold(
        backgroundColor: cs.surface,
        body: const SafeArea(
          child: SingleChildScrollView(padding: EdgeInsets.all(16), child: ChatStorageSection()),
        ),
      )),
    ]);
  });
}
