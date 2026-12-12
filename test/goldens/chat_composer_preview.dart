import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/services/locale_service.dart';
import 'package:love_app/theme/app_theme.dart';
import 'package:love_app/theme/profile_theme.dart';
import 'package:love_app/widgets/chat/composer/chat_composer_bar.dart';
import 'package:love_app/widgets/chat/send_mic_button.dart';
import 'package:love_app/widgets/chat/voice_recording_bar.dart';

/// Поле ввода чата «Б. Печенька» на розовой теме: пусто, ответ с двумя
/// строками, запись; справа — 320 точек со шрифтом 1,3.
///
/// Имя без `_test`: файл для глаз. `flutter test test/goldens/chat_composer_preview.dart`
/// → `build/chat-composer/composer.png`.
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

void main() {
  setUpAll(() async {
    await _loadFont('Onest', ['assets/fonts/Onest.ttf']);
    await _loadFont('Unbounded', ['assets/fonts/Unbounded.ttf']);
    await _loadFont('MaterialIcons', [
      '${Platform.environment['HOME']}/snap/flutter/common/flutter/bin/cache'
          '/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  testWidgets('поле ввода', (tester) async {
    LocaleService.instance.setLanguage(AppLanguage.ru);
    tester.view.physicalSize = const Size(1500, 1900);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final cs = ProfileTheme.schemeFor(AppThemes.pink);
    final key = GlobalKey();

    Widget send({bool text = false, bool joined = true}) => SendMicButton(
          hasText: text,
          editing: false,
          joined: joined,
          primary: cs.primary,
          onPrimary: cs.onPrimary,
          idleBackground: cs.surfaceContainerHigh,
          idleForeground: cs.onSurfaceVariant,
          onSend: () {},
          onRecordStart: () {},
          onRecordGesture: (_) {},
          onRecordEnd: ({required cancelled, required locked}) {},
        );

    Widget styleDot() => Center(
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: cs.primary,
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(22),
                right: Radius.circular(kComposerSplitInner),
              ),
            ),
          ),
        );

    Widget field(String text) => TextField(
          controller: TextEditingController(text: text),
          minLines: 1,
          maxLines: 5,
          style: TextStyle(
              fontFamily: ProfileTheme.bodyFont, fontSize: 16, height: 1.3, color: cs.onSurface),
          decoration: composerFieldDecoration(
            hint: 'Сообщение…',
            hintStyle: TextStyle(
                fontFamily: ProfileTheme.bodyFont,
                fontSize: 16,
                height: 1.3,
                color: cs.onSurfaceVariant),
          ),
        );

    Widget state(String label, Widget bar) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(label,
                  style: TextStyle(
                      fontFamily: ProfileTheme.bodyFont,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurfaceVariant)),
            ),
            Container(
              color: cs.surface,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: bar,
            ),
          ],
        );

    Widget phone(double w, double scale) => SizedBox(
          width: w,
          child: MediaQuery(
            data: MediaQueryData(size: Size(w, 900), textScaler: TextScaler.linear(scale)),
            child: Material(
              color: const Color(0xFFF3F0EE),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  state(
                    'ПУСТО',
                    ChatComposerBar(
                      scheme: cs,
                      attachButton: ComposerAttachButton(scheme: cs, open: false, onTap: () {}),
                      field: field(''),
                      fieldTrailing: styleDot(),
                      sendButton: send(),
                    ),
                  ),
                  state(
                    'ОТВЕТ, ДВЕ СТРОКИ',
                    ChatComposerBar(
                      scheme: cs,
                      filled: true,
                      banners: [
                        ComposerBanner(
                          scheme: cs,
                          icon: Icons.reply_rounded,
                          title: 'Ответ Ане',
                          text: 'Покажи, что вы там купили',
                          onClose: () {},
                        ),
                      ],
                      attachButton: ComposerAttachButton(scheme: cs, open: false, onTap: () {}),
                      field: field('Апельсины, сыр и тот хлеб с орехами, который ты любишь'),
                      fieldTrailing: styleDot(),
                      sendButton: send(text: true),
                    ),
                  ),
                  for (final g in [VoiceGesture.recording, VoiceGesture.cancelling])
                    state(
                      g == VoiceGesture.recording ? 'ЗАПИСЬ' : 'ЗАПИСЬ, ВЕДУТ К ОТМЕНЕ',
                      ChatComposerBar(
                        scheme: cs,
                        attachButton: ComposerAttachButton(scheme: cs, open: false, onTap: () {}),
                        field: field(''),
                        above: VoiceRecordingHint(gesture: g),
                        capsuleColor: g == VoiceGesture.cancelling ? cs.errorContainer : null,
                        replaceField: VoiceRecordingBar(
                          embedded: true,
                          elapsed: ValueNotifier(const Duration(seconds: 7)),
                          levels: ValueNotifier(List.generate(30, (i) => (i % 7) / 7)),
                          gesture: g,
                          locked: false,
                          onCancel: () {},
                          onSend: () {},
                        ),
                        sendButton: send(joined: false),
                      ),
                    ),
                  state(
                    'СКРЕПКА ОТКРЫТА',
                    ChatComposerBar(
                      scheme: cs,
                      attachButton: ComposerAttachButton(scheme: cs, open: true, onTap: () {}),
                      field: field(''),
                      fieldTrailing: styleDot(),
                      sendButton: send(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ProfileTheme.data(cs),
      home: RepaintBoundary(
        key: key,
        child: ColoredBox(
          color: const Color(0xFF171210),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [phone(390, 1), const SizedBox(width: 12), phone(320, 1.3)],
            ),
          ),
        ),
      ),
    ));
    // Полоса записи мигает точкой, пока идёт запись, — до тишины не дождаться.
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('build/chat-composer')..createSync(recursive: true);
      File('${dir.path}/composer.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}
