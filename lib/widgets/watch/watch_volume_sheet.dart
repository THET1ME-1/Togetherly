import 'package:flutter/material.dart';

import '../../services/locale_service.dart';
import '../../services/watch_voice_service.dart';
import '../app_sheet.dart';

/// Положение ползунка «Видео» 0..100 в громкость 0..1 — по квадрату.
///
/// Отзыв 06.12.2026: «добавьте больше диапазона громкости, чтоб можно было
/// сделать потише». Середина ползунка — четверть громкости, нижняя треть
/// разложена мелко, тише любого системного шага. Та же шкала у панели на
/// странице комнаты (`videoGain` в room.js).
double videoGainOf(double level) {
  final x = (level / 100).clamp(0.0, 1.0);
  return x * x;
}

/// Лист громкости плеера своих роликов: видео отдельно, голос отдельно.
///
/// Пока идёт звонок, Android держит телефон в режиме разговора, и кнопки
/// громкости крутят звонок вместе с видео. Здесь у каждого своя ручка:
/// «Видео» меняет громкость плеера, «Голос» — усиление собеседника.
Future<void> showWatchVolumeSheet(
  BuildContext context, {
  required double videoLevel,
  required ValueChanged<double> onVideo,
  required WatchVoiceService? voice,
}) {
  return showAppSheet<void>(
    context,
    builder: (ctx) => SheetScaffold(
      title: LocaleService.current.watchVolume,
      child: voice == null
          ? WatchVolumePanel(
              videoLevel: videoLevel,
              voiceLive: false,
              voiceVolume: 1.0,
              onVideo: onVideo,
              onVoice: (_) {},
            )
          // Разговор может начаться или оборваться при открытом листе: строка
          // голоса приходит и уходит вместе с ним.
          : ListenableBuilder(
              listenable: voice,
              builder: (_, _) => WatchVolumePanel(
                videoLevel: videoLevel,
                voiceLive: voice.state == VoiceCallState.live,
                voiceVolume: voice.volume,
                onVideo: (level) {
                  videoLevel = level;
                  onVideo(level);
                },
                onVoice: (gain) => voice.setVolume(gain),
              ),
            ),
    ),
  );
}

/// Содержимое листа: строка «Видео» всегда, строка «Голос» — в разговоре.
class WatchVolumePanel extends StatefulWidget {
  const WatchVolumePanel({
    super.key,
    required this.videoLevel,
    required this.voiceLive,
    required this.voiceVolume,
    required this.onVideo,
    required this.onVoice,
  });

  /// Положение ползунка видео, 0..100.
  final double videoLevel;
  final bool voiceLive;

  /// Усиление голоса, 0..2.
  final double voiceVolume;
  final ValueChanged<double> onVideo;
  final ValueChanged<double> onVoice;

  @override
  State<WatchVolumePanel> createState() => _WatchVolumePanelState();
}

class _WatchVolumePanelState extends State<WatchVolumePanel> {
  late double _video = widget.videoLevel;
  late double _voice = widget.voiceVolume;

  @override
  void didUpdateWidget(WatchVolumePanel old) {
    super.didUpdateWidget(old);
    if (old.voiceVolume != widget.voiceVolume) _voice = widget.voiceVolume;
  }

  @override
  Widget build(BuildContext context) {
    final s = LocaleService.current;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Row(
            key: const ValueKey('watchVolumeVideo'),
            icon: Icons.play_arrow_rounded,
            label: s.watchVolumeVideo,
            value: _video,
            max: 100,
            shown: '${_video.round()}%',
            onChanged: (v) {
              setState(() => _video = v);
              widget.onVideo(v);
            },
          ),
          if (widget.voiceLive)
            _Row(
              key: const ValueKey('watchVolumeVoice'),
              icon: Icons.call_rounded,
              label: s.watchVolumeVoice,
              value: _voice,
              max: kMaxVoiceGain,
              shown: '${(_voice * 100).round()}%',
              onChanged: (v) {
                setState(() => _voice = v);
                widget.onVoice(v);
              },
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.max,
    required this.shown,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final double value;
  final double max;
  final String shown;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          Icon(icon, size: 22, color: cs.onSurfaceVariant),
          const SizedBox(width: 12),
          // Подписи разной длины не сдвигают ползунки: колонка подписи одна.
          SizedBox(
            width: 72,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.titleSmall,
            ),
          ),
          Expanded(
            child: Slider(
              value: value.clamp(0, max).toDouble(),
              max: max,
              semanticFormatterCallback: (_) => shown,
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(
              shown,
              textAlign: TextAlign.end,
              maxLines: 1,
              style: text.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
