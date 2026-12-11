/// Thrown when an operation exceeds the per-device rate limit.
class RateLimitException implements Exception {
  final String message;
  final int minutesUntilReset;

  const RateLimitException(this.message, {this.minutesUntilReset = 1});

  @override
  String toString() => message;
}

/// Пределов частоты в телефоне больше нет. Последним был «30 комментариев в
/// час» — снят 11.12.2026 (владелец по скрину живой переписки в комментариях):
/// он жил только в телефоне, остался со времён Firestore и обрывал разговор
/// пары. Раньше сняты предел на воспоминания и 8 августа 2026 на импульсы
/// («думаю о тебе», «хочу обнять», своё пожелание): сервер держит поток сам.
/// Пустые проверки воспоминаний оставлены — их зовут главная и лента.
class RateLimiterService {
  static final RateLimiterService _instance = RateLimiterService._();
  factory RateLimiterService() => _instance;
  RateLimiterService._();

  Future<void> checkMemory() async {}

  Future<void> recordMemory() async {}

  Future<void> checkAndRecordMemory() async {}
}
