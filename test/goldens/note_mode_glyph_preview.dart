// Снимок значка режима «кружок» на кнопке записи для всех форм:
// flutter test test/goldens/note_mode_glyph_preview.dart → build/note-glyph/
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_app/widgets/chat/note_shape_view.dart';
import 'package:love_app/widgets/chat/note_shapes.dart';

void main() {
  setUpAll(() async {
    final loader = FontLoader('MaterialIcons')
      ..addFont(File('/home/alelx/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf').readAsBytes().then(ByteData.sublistView));
    await loader.load();
  });

  testWidgets('значок кружка на кнопке', (tester) async {
    final key = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(600, 200));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: RepaintBoundary(
            key: key,
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final s in kNoteShapes)
                  Padding(
                    padding: const EdgeInsets.all(6),
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: Color(0xFF8E4C5E),
                        shape: BoxShape.circle,
                      ),
                      child: NoteModeGlyph(
                          shape: s, size: 24, color: Colors.white),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    ));
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 4);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('build/note-glyph').createSync(recursive: true);
      File('build/note-glyph/glyphs.png')
          .writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}
