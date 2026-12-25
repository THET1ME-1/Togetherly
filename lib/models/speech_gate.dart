import 'dart:math' as math;

/// Говорит ли человек, по уровню звука из статистики звонка (TOG-124).
///
/// Уровень приходит от 0 до 1 несколько раз в секунду. Просто сравнить его с
/// порогом нельзя: в комнате играет фильм, и его остаток в микрофоне держит
/// уровень выше тишины. Поэтому ворота помнят фон: вниз он идёт сразу за
/// уровнем, вверх ползёт медленно, и ровный звук фильма за несколько секунд
/// сам становится фоном, а голос над ним выделяется.
class SpeechGate {
  SpeechGate({this.quiet = 0.012, this.over = 2.6, this.hold = const Duration(milliseconds: 1300)});

  /// Тише этого — точно не голос.
  final double quiet;

  /// Во сколько раз голос громче фона.
  final double over;

  /// Сколько считаем, что человек ещё говорит, после последнего громкого
  /// замера: паузы между словами не должны дёргать громкость фильма.
  final Duration hold;

  double _floor = 0;
  int _loud = 0;
  Duration? _heardAt;
  bool _talking = false;

  bool get talking => _talking;

  /// Очередной замер [level] в момент [at] (от начала звонка).
  bool add(double level, Duration at) {
    final value = level.isFinite ? level.clamp(0.0, 1.0) : 0.0;
    final loud = value > quiet && value > _floor * over;
    // Стук и щелчок — один замер, голос — хотя бы два подряд.
    _loud = loud ? _loud + 1 : 0;
    if (_loud >= 2) _heardAt = at;
    _floor = value < _floor ? value : _floor + (value - _floor) * (loud ? 0.01 : 0.12);
    _floor = math.min(_floor, 0.2);
    final heard = _heardAt;
    return _talking = heard != null && at - heard < hold;
  }

  void reset() {
    _floor = 0;
    _loud = 0;
    _heardAt = null;
    _talking = false;
  }
}
