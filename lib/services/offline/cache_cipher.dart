import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart' show Mac, SecretBox, SecretKeyData;
import 'package:cryptography/dart.dart' show DartAesGcm;
import 'package:sembast/sembast.dart';

/// Шифрование офлайн-кэша (sembast) — AES-256-GCM на каждую запись.
///
/// До этого база `files/offline/pb_cache.db` лежала на диске открытым json: вся
/// переписка пары, очередь отправки и снимки записей PB. Пока файл сидит в
/// песочнице приложения, его читает рут, снятый дамп и (до правки backup_rules)
/// автобэкап Google.
///
/// Устройство кодека:
/// • ключ — 32 случайных байта, живёт в Keystore/Keychain (см. [CacheKeyStore]),
///   на диск рядом с базой НЕ попадает;
/// • каждая строка файла = base64(IV ‖ шифртекст ‖ тег), IV случайный на запись,
///   поэтому одинаковые сообщения дают разные строки;
/// • подпись базы — отпечаток ключа, поэтому чужим ключом sembast откажется
///   открывать файл сразу, не расшифровывая построчно.
///
/// Чистый Dart (`cryptography`, синхронный AES-GCM), нативного кода не
/// добавляет — сборки iOS и RuStore не трогаем, как и задумано у офлайн-стора.
class CacheCipher {
  CacheCipher._();

  /// Длина ключа AES-256.
  static const int keyLength = 32;

  /// Длина nonce GCM (стандартные 96 бит).
  static const int _ivLength = 12;

  /// Метка версии схемы шифрования: попадёт в подпись базы, поэтому смена
  /// алгоритма автоматически сделает старый файл нечитаемым (и он пересоздастся).
  static const String _scheme = 'aes-gcm-256-v1';

  /// Новый случайный ключ базы.
  static Uint8List generateKey() {
    final r = Random.secure();
    return Uint8List.fromList(
      List<int>.generate(keyLength, (_) => r.nextInt(256)),
    );
  }

  /// Кодек sembast для этого ключа. [ready] — строки, расшифрованные заранее
  /// ([readAhead]): каждая отдаётся один раз и забывается.
  static SembastCodec codec(Uint8List key, {Map<String, Object?>? ready}) => SembastCodec(
        signature: _signature(key),
        codec: _AesGcmCodec(key, ready),
      );

  /// Меньше этого файл проще расшифровать на месте, чем заводить потоки.
  static const int _aheadFrom = 48 * 1024;

  /// Расшифровать файл базы в фоновых потоках: строка файла → запись.
  ///
  /// sembast при открытии расшифровывает всё подряд в главном потоке, и чем
  /// длиннее история пары, тем дольше запуск стоял на заставке: 74 мс у
  /// владельца сразу после установки (25.12.2026). Нечитаемая строка сюда не
  /// попадает, её встретит и разберёт сам sembast.
  static Future<Map<String, Object?>> readAhead(String path, Uint8List key) async {
    try {
      final size = await File(path).length();
      if (size < _aheadFrom) return {};
      final parts = size < 512 * 1024 ? 2 : 3;
      final done = await Future.wait([
        for (var i = 0; i < parts; i++) Isolate.run(() => _readPart(path, key, i, parts)),
      ]);
      return {for (final part in done) ...part};
    } catch (_) {
      return {};
    }
  }

  static Map<String, Object?> _readPart(String path, Uint8List key, int part, int parts) {
    final lines = File(path).readAsLinesSync();
    final decoder = _AesGcmDecoder(key, null);
    final out = <String, Object?>{};
    for (var i = lines.length * part ~/ parts; i < lines.length * (part + 1) ~/ parts; i++) {
      final line = lines[i];
      if (line.isEmpty || line.startsWith('{')) continue;
      try {
        out[line] = decoder.convert(line);
      } catch (_) {}
    }
    return out;
  }

  /// Отпечаток ключа для подписи базы: по нему нельзя восстановить ключ, но
  /// подмена ключа ловится на открытии.
  static String _signature(Uint8List key) {
    final digest = crypto.sha256.convert(<int>[
      ...utf8.encode('togetherly-cache/$_scheme/'),
      ...key,
    ]);
    return '$_scheme:${base64Url.encode(digest.bytes.sublist(0, 12))}';
  }
}

class _AesGcmCodec extends Codec<Object?, String> {
  _AesGcmCodec(Uint8List key, Map<String, Object?>? ready)
      : encoder = _AesGcmEncoder(key),
        decoder = _AesGcmDecoder(key, ready);

  @override
  final Converter<Object?, String> encoder;

  @override
  final Converter<String, Object?> decoder;
}

/// AES-256-GCM пакета `cryptography`, синхронно (кодек sembast синхронный).
///
/// До 29.11.2026 здесь был `encrypt` (pointycastle): 3,9 мс на запись в
/// полтора килобайта против 0,23 мс. sembast при запуске уплотняет файл и
/// заново шифрует каждую запись — на телефоне владельца это держало главный
/// поток (а с ним и сигнал кадра) больше секунды при каждом запуске. Шифр
/// тот же байт в байт: строки выпущенных сборок читаются, и обратно.
final DartAesGcm _aes = DartAesGcm.with256bits();

/// Длина тега GCM.
const int _tagLength = 16;

class _AesGcmEncoder extends Converter<Object?, String> {
  _AesGcmEncoder(Uint8List key) : _key = SecretKeyData(key);

  final SecretKeyData _key;
  final Random _random = Random.secure();

  @override
  String convert(Object? input) {
    final iv = Uint8List(CacheCipher._ivLength);
    for (var i = 0; i < iv.length; i++) {
      iv[i] = _random.nextInt(256);
    }
    final box = _aes.encryptSync(utf8.encode(json.encode(input)), secretKeyData: _key, nonce: iv);
    return base64.encode(<int>[...iv, ...box.cipherText, ...box.mac.bytes]);
  }
}

class _AesGcmDecoder extends Converter<String, Object?> {
  _AesGcmDecoder(Uint8List key, this._ready) : _key = SecretKeyData(key);

  final SecretKeyData _key;
  final Map<String, Object?>? _ready;

  @override
  Object? convert(String input) {
    final ready = _ready;
    if (ready != null && ready.isNotEmpty) {
      final hit = ready.remove(input);
      if (hit != null) return hit;
    }
    final all = base64.decode(input);
    if (all.length <= CacheCipher._ivLength + _tagLength) {
      throw const FormatException('строка кэша короче nonce и тега');
    }
    final box = SecretBox(
      Uint8List.sublistView(all, CacheCipher._ivLength, all.length - _tagLength),
      nonce: Uint8List.sublistView(all, 0, CacheCipher._ivLength),
      mac: Mac(Uint8List.sublistView(all, all.length - _tagLength)),
    );
    return json.decode(utf8.decode(_aes.decryptSync(box, secretKeyData: _key)));
  }
}
