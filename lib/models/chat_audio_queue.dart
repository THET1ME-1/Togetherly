import 'chat_attachment.dart';
import 'chat_msg.dart';

/// Песня или аудиофайл в сообщении — то, что играет мини-плеер.
ChatAttachment? chatAudioOf(ChatMsg m) {
  if (m.deleted) return null;
  for (final a in m.attachments) {
    if (a.kind == ChatAttachKind.song || a.kind == ChatAttachKind.audio) return a;
  }
  return null;
}

/// Что играть после дослушанного: ближайшая ниже по ленте песня или
/// аудиофайл. Подряд присланные песни так слушаются как пластинка.
ChatMsg? nextChatAudio(List<ChatMsg> messages, {required String finishedId}) {
  final sorted = [...messages]..sort((a, b) => a.ts.compareTo(b.ts));
  final i = sorted.indexWhere((m) => m.id == finishedId);
  if (i < 0) return null;
  for (final m in sorted.skip(i + 1)) {
    if (chatAudioOf(m) != null) return m;
  }
  return null;
}
