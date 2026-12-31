import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../models/pair_story.dart';
import '../../models/user_data.dart';
import '../../screens/pair_story_screen.dart';
import '../../services/locale_service.dart';
import '../../services/pair_story_service.dart';
import '../../theme/profile_theme.dart';
import '../../services/offline/media_view_cache.dart';

/// Плитка истории: цвета, узор и слова прислал сервер, у каждого года свои.
class PairStoryCardView extends StatelessWidget {
  const PairStoryCardView({super.key, required this.story, required this.onTap, this.letter = false, this.debugPattern});

  final PairStory story;
  final VoidCallback onTap;

  /// Узор файлом: снимкам плитки сеть недоступна.
  final ImageProvider? debugPattern;

  /// Внутри ждёт открывшееся письмо партнёра.
  final bool letter;

  @override
  Widget build(BuildContext context) {
    final card = story.card, lang = LocaleService.instance.language.code;
    final text = letter ? trKey('story.letter') : PairStoryCard.pick(card.text, lang);
    final button = PairStoryCard.pick(card.button, lang);
    return Material(
      color: card.background,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            if (debugPattern case final image?)
              Positioned.fill(child: Image(image: image, fit: BoxFit.cover))
            else if (card.pattern != null)
              Positioned.fill(child: IgnorePointer(child: CachedNetworkImage(imageUrl: card.pattern!, cacheManager: OfflineImageCacheManager.instance, fit: BoxFit.cover, errorWidget: (_, _, _) => const SizedBox.shrink()))),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      PairStoryCard.pick(card.title, lang),
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: ProfileTheme.displayFont,
                        fontSize: 34,
                        height: 1.05,
                        letterSpacing: -1.6,
                        fontWeight: FontWeight.w800,
                        fontVariations: const [FontVariation('wght', 800)],
                        color: card.foreground,
                      ),
                    ),
                  ),
                  if (text.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      text,
                      style: TextStyle(fontFamily: 'Onest', fontSize: 15, height: 1.35, fontWeight: FontWeight.w600, color: card.foreground),
                    ),
                  ],
                  if (button.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    // Не отдельная кнопка: нажимается вся плитка.
                    DecoratedBox(
                      decoration: ShapeDecoration(color: card.foreground, shape: const StadiumBorder()),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                        child: Text(
                          button,
                          style: TextStyle(fontFamily: 'Onest', fontSize: 15, fontWeight: FontWeight.w700, color: card.background),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Блок главной. Стоит, пока история идёт и не досмотрена, или когда открылось
/// письмо от партнёра. Досмотренная остаётся в профиле.
class PairStoryHomeCard extends StatefulWidget {
  const PairStoryHomeCard({super.key, required this.groupId, this.userData});

  final String groupId;
  final UserData? userData;

  @override
  State<PairStoryHomeCard> createState() => _PairStoryHomeCardState();
}

class _PairStoryHomeCardState extends State<PairStoryHomeCard> with WidgetsBindingObserver {
  final _service = PairStoryService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_service.load(widget.groupId));
  }

  @override
  void didUpdateWidget(PairStoryHomeCard old) {
    super.didUpdateWidget(old);
    if (old.groupId != widget.groupId) unawaited(_service.load(widget.groupId));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_service.load(widget.groupId));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: _service.stories,
        builder: (context, _, _) {
          final story = _service.current;
          final letter = story != null && _service.hasLetter(story.id);
          final show = story != null && (letter || !story.seen);
          return AnimatedSize(
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: !show
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: PairStoryCardView(
                      story: story,
                      letter: letter,
                      onTap: () => openPairStory(context, story: story, groupId: widget.groupId, userData: widget.userData),
                    ),
                  ),
          );
        },
      );
}

/// Все истории пары из профиля. Одна — открывается сразу, иначе полка.
Future<void> openPairStories(BuildContext context, {required String groupId, UserData? userData}) async {
  final list = PairStoryService.instance.stories.value;
  if (list.isEmpty) return;
  if (list.length == 1) {
    return openPairStory(context, story: list.first, groupId: groupId, userData: userData);
  }
  await Navigator.of(context).push(MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/pair_stories'),
    builder: (_) => PairStoryShelf(groupId: groupId, userData: userData),
  ));
}

class PairStoryShelf extends StatelessWidget {
  const PairStoryShelf({super.key, required this.groupId, this.userData});

  final String groupId;
  final UserData? userData;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(trKey('story.shelf'))),
        body: ValueListenableBuilder(
          valueListenable: PairStoryService.instance.stories,
          builder: (context, stories, _) => ListView.separated(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
            itemCount: stories.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, i) => PairStoryCardView(
              story: stories[i],
              letter: PairStoryService.instance.hasLetter(stories[i].id),
              onTap: () => openPairStory(context, story: stories[i], groupId: groupId, userData: userData),
            ),
          ),
        ),
      );
}

/// Строка «Наши итоги» в профиле, в блоке «Наша пара». Нет историй — нет строки.
class PairStoriesRow extends StatefulWidget {
  const PairStoriesRow({super.key, required this.groupId, this.userData});

  final String groupId;
  final UserData? userData;

  @override
  State<PairStoriesRow> createState() => _PairStoriesRowState();
}

class _PairStoriesRowState extends State<PairStoriesRow> {
  @override
  void initState() {
    super.initState();
    unawaited(PairStoryService.instance.load(widget.groupId));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ValueListenableBuilder(
      valueListenable: PairStoryService.instance.stories,
      builder: (context, stories, _) {
        if (stories.isEmpty) return const SizedBox.shrink();
        final card = stories.first.card;
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Material(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => openPairStories(context, groupId: widget.groupId, userData: widget.userData),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(color: card.background, borderRadius: BorderRadius.circular(14)),
                      child: SizedBox.square(dimension: 44, child: Icon(Icons.auto_stories_rounded, color: card.foreground, size: 24)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trKey('story.shelf'),
                            style: TextStyle(fontFamily: ProfileTheme.displayFont, fontSize: 15, fontWeight: FontWeight.w700, color: cs.onSurface),
                          ),
                          Text(
                            trKey('story.shelfHint'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant, size: 22),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
