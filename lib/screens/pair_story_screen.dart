import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../dict_strings.dart' show trKey;
import '../models/pair_story.dart';
import '../models/user_data.dart';
import '../services/locale_service.dart';
import '../services/offline/media_view_cache.dart';
import '../services/pair_story_service.dart';
import '../services/pb_media_service.dart';
import '../utils/share_origin.dart';
import '../widgets/common/m3_loading.dart';
import '../widgets/fortune/fortune_layer.dart';

/// Открыть историю пары на весь экран.
Future<void> openPairStory(
  BuildContext context, {
  required PairStory story,
  required String groupId,
  UserData? userData,
}) async {
  await Navigator.of(context).push(PageRouteBuilder<void>(
    settings: const RouteSettings(name: '/pair_story'),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => PairStoryScreen(story: story, groupId: groupId, userData: userData),
    transitionsBuilder: (_, a, _, child) =>
        FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOutCubic), child: child),
  ));
  // Досмотрели, прочитали письмо — плитка и профиль узнают сразу.
  unawaited(PairStoryService.instance.load(groupId, force: true));
}

/// Просьбы страницы к приложению — мост 1. Вторая сторона договора —
/// `stories/kit/host.js` мастерской. Новую просьбу добавлять вместе с
/// [PairStoryService.bridge].
class PairStoryBridge {
  PairStoryBridge({
    required this.story,
    required this.groupId,
    required this.userData,
    required this.onReady,
    required this.onShown,
    required this.onClose,
    required this.onFailed,
    required this.origin,
  });

  final PairStory story;
  final String groupId;
  final UserData? userData;
  final VoidCallback onReady;
  final VoidCallback onShown;
  final VoidCallback onClose;
  final ValueChanged<String> onFailed;
  final Rect? Function() origin;

  Future<Object?> handle(String name, Object? d, EdgeInsets padding) async {
    switch (name) {
      case 'boot':
        return {
          'bridge': PairStoryService.bridge,
          'id': story.id,
          'insets': {'top': padding.top, 'bottom': padding.bottom},
        };
      case 'ready':
        onReady();
      case 'shown':
        onShown();
      case 'close':
        onClose();
      case 'failed':
        onFailed('$d');
      case 'log':
        unawaited(Sentry.addBreadcrumb(Breadcrumb(category: 'story', message: '$d')));
      case 'api':
        if (d is Map) return PairStoryService.instance.api(groupId, Map<String, dynamic>.from(d));
      case 'haptic':
        unawaited(FortuneHaptics.play(d));
      case 'img':
        return picture('$d');
      case 'share':
        return d is Map && await share(d);
      case 'wear':
        return wear('$d');
    }
    return null;
  }

  /// Надеть подаренное. Сервер уже положил рамку в покупки, профиль о ней ещё
  /// не знает — перечитываем и надеваем.
  Future<bool> wear(String feature) async {
    final ud = userData;
    const prefix = 'frame:frame_';
    if (ud == null || !feature.startsWith(prefix)) return false;
    final key = feature.substring(prefix.length);
    if (!ud.ownsFrame(key)) await ud.refreshCoinsFromServer();
    if (!ud.ownsFrame(key)) return false;
    await ud.setFrame(key);
    return true;
  }

  /// Картинка, которую страница нарисовала сама, — в системное «Поделиться».
  Future<bool> share(Map<dynamic, dynamic> d) async {
    try {
      final name = RegExp(r'^[a-z0-9_\-]{1,40}\.png$').hasMatch('${d['name']}') ? '${d['name']}' : 'togetherly.png';
      final file = File('${(await getTemporaryDirectory()).path}/$name');
      await file.writeAsBytes(base64Decode('${d['png']}'), flush: true);
      await Share.shareXFiles([XFile(file.path, mimeType: 'image/png')], sharePositionOrigin: origin());
      return true;
    } catch (e) {
      debugPrint('PairStory share: $e');
      return false;
    }
  }

  /// Фото пары закрыты: качает приложение своим входом, странице отдаёт готовое.
  static Future<String?> picture(String ref) async {
    if (ref.isEmpty) return null;
    try {
      final url = ref.startsWith('pb://') ? await PbMediaService.instance.resolveUrlAuthed(ref) : ref;
      if (url == null || !url.startsWith('https://')) return null;
      final b = await (await OfflineImageCacheManager.instance.getSingleFile(url, key: ref)).readAsBytes();
      final mime = b.length > 3 && b[0] == 0x89 ? 'png' : (b.length > 3 && b[0] == 0x52 ? 'webp' : 'jpeg');
      return 'data:image/$mime;base64,${base64Encode(b)}';
    } catch (_) {
      return null;
    }
  }
}

/// Окно истории. На Android страница живёт в родном окне поверх Flutter, том
/// же, что у гадания: внутри Flutter она шла в 30 кадров. На iPhone — здесь.
class PairStoryScreen extends StatefulWidget {
  const PairStoryScreen({super.key, required this.story, required this.groupId, this.userData});

  final PairStory story;
  final String groupId;
  final UserData? userData;

  /// История уже на экране: второй поверх не класть, окно у них одно.
  static bool get open => _open > 0;
  static int _open = 0;

  @override
  State<PairStoryScreen> createState() => _PairStoryScreenState();
}

class _PairStoryScreenState extends State<PairStoryScreen> with WidgetsBindingObserver {
  static const _channel = MethodChannel('love_app/fortune');
  static bool get _native => FortuneController.native;

  /// Страница весит полтора мегабайта. Молчит столько — связи нет.
  static const _silence = Duration(seconds: 25);

  late final PairStoryBridge _bridge = PairStoryBridge(
    story: widget.story,
    groupId: widget.groupId,
    userData: widget.userData,
    onReady: _onReady,
    onShown: () => setState(() => _shown = true),
    onClose: _close,
    onFailed: _onFailed,
    origin: () => mounted ? shareOriginFromContext(context) : null,
  );

  InAppWebViewController? _web;
  Timer? _silent;
  EdgeInsets _pad = EdgeInsets.zero;
  bool _started = false, _shown = false, _failed = false, _closed = false, _made = false;
  int _try = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FortuneController.screenOpened();
    PairStoryScreen._open++;
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = MediaQuery.viewPaddingOf(context);
    if (p != _pad) {
      _pad = p;
      if (_shown) unawaited(_eval('TG.insets({top:${p.top},bottom:${p.bottom}})'));
    }
    if (_started) return;
    _started = true;
    _listen();
    if (_native) unawaited(_create());
  }

  void _listen() {
    _silent?.cancel();
    _silent = Timer(_silence, () => _onFailed('silence'));
  }

  Future<void> _create() async {
    FortuneController.lend();
    _channel.setMethodCallHandler((c) async {
      if (_closed) return null;
      if (c.method == 'failed') {
        _made = false;
        _onFailed('window');
        return null;
      }
      if (c.method != 'call') return null;
      final a = c.arguments as Map;
      if (a['name'] == 'load') {
        if (!_shown) _listen();
        return null;
      }
      return jsonEncode(await _bridge.handle('${a['name']}', jsonDecode((a['data'] as String?) ?? 'null'), _pad));
    });
    try {
      _made = await _channel.invokeMethod<bool>('create', {
            'url': _url,
            'debug': kProfileMode || kDebugMode,
            'color': widget.story.card.background.toARGB32(),
          }) ??
          false;
      if (!_made) _onFailed('create');
    } catch (e) {
      _onFailed('$e');
    }
  }

  String get _url => PairStoryService.pageUrl(widget.story,
      lang: LocaleService.instance.language.code, still: MediaQuery.disableAnimationsOf(context));

  Future<Object?> _eval(String js) async {
    try {
      if (_native) return _made ? await _channel.invokeMethod<String>('eval', js) : null;
      return await _web?.evaluateJavascript(source: js);
    } catch (_) {
      return null;
    }
  }

  void _onReady() {
    if (_closed) return;
    _silent?.cancel();
    if (_native) {
      unawaited(_channel.invokeMethod<bool>('now', '0').then((ok) {
        if (ok != true) _onFailed('now');
      }, onError: (Object e) => _onFailed('$e')));
    } else {
      unawaited(_eval('TG.enter({now:1})'));
    }
  }

  void _onFailed(String why) {
    _silent?.cancel();
    if (_closed || !mounted || _shown) return;
    debugPrint('PairStory: $why');
    if (_native && _made) unawaited(_channel.invokeMethod<bool>('destroy', false).then((_) {}, onError: (_) {}));
    _made = false;
    setState(() => _failed = true);
  }

  void _retry() {
    setState(() {
      _failed = false;
      _try++;
    });
    _listen();
    if (_native) unawaited(_create());
  }

  /// «Назад»: из письма сперва убирается клавиатура, иначе закрываем.
  Future<void> _back() async {
    if (_shown && '${await _eval('TG.back()')}' == 'true') return;
    _close();
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    _drop();
    if (mounted) Navigator.of(context).pop();
  }

  void _drop() {
    _silent?.cancel();
    if (!_native) return;
    _channel.setMethodCallHandler(null);
    if (_made) unawaited(_channel.invokeMethod<bool>('destroy', true).then((_) {}, onError: (_) {}));
    _made = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_shown) return;
    if (state == AppLifecycleState.paused) unawaited(_eval('TG.pause()'));
    if (state == AppLifecycleState.resumed) unawaited(_eval('TG.resume()'));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!_closed) {
      _closed = true;
      _drop();
    }
    FortuneController.screenClosed();
    PairStoryScreen._open--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.story.card;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) unawaited(_back());
      },
      child: Scaffold(
        backgroundColor: card.background,
        resizeToAvoidBottomInset: false,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (!_native && !_failed) _iosPage(),
            if (!_shown) ColoredBox(color: card.background, child: _failed ? _failure(card) : _waiting(card)),
          ],
        ),
      ),
    );
  }

  Widget _waiting(PairStoryCard card) => Center(
        child: M3Loading(color: card.foreground, size: 64),
      );

  Widget _failure(PairStoryCard card) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                trKey('story.failed'),
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Onest', fontSize: 18, height: 1.35, fontWeight: FontWeight.w600, color: card.foreground),
              ),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: card.foreground,
                  foregroundColor: card.background,
                  minimumSize: const Size.fromHeight(56),
                ),
                onPressed: _retry,
                child: Text(trKey('story.retry')),
              ),
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: card.foreground, minimumSize: const Size.fromHeight(48)),
                onPressed: _close,
                child: Text(trKey('story.close')),
              ),
            ],
          ),
        ),
      );

  Widget _iosPage() => InAppWebView(
        key: ValueKey('story-${widget.story.page}-$_try'),
        gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
        initialUrlRequest: URLRequest(url: WebUri(_url)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          supportZoom: false,
          textZoom: 100,
          disableContextMenu: true,
          disallowOverScroll: true,
          verticalScrollBarEnabled: false,
          horizontalScrollBarEnabled: false,
          // Папка версии неизменна: второй раз история открывается без сети.
          cacheMode: CacheMode.LOAD_CACHE_ELSE_NETWORK,
          useShouldOverrideUrlLoading: true,
          useOnLoadResource: true,
          isInspectable: kProfileMode || kDebugMode,
        ),
        onWebViewCreated: (w) {
          _web = w;
          w.addJavaScriptHandler(
            handlerName: 'tg',
            callback: (args) => _bridge.handle(args.isEmpty ? '' : '${args.first}', args.length > 1 ? args[1] : null, _pad),
          );
        },
        // Со страницы истории уходить некуда.
        shouldOverrideUrlLoading: (_, a) async =>
            const {'togetherly.day', 'edge.togetherly.day'}.contains(a.request.url?.host) &&
                    (a.request.url?.path ?? '').startsWith('/stories/')
                ? NavigationActionPolicy.ALLOW
                : NavigationActionPolicy.CANCEL,
        onLoadResource: (_, _) {
          if (!_shown) _listen();
        },
        onReceivedError: (_, req, e) {
          if (req.isForMainFrame != false) _onFailed(e.description);
        },
        onReceivedHttpError: (_, req, r) {
          if (req.isForMainFrame != false) _onFailed('http ${r.statusCode}');
        },
        onWebContentProcessDidTerminate: (_) => _close(),
      );
}
