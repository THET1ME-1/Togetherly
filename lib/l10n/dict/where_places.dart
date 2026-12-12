// «Где мы» + наши места (12.12.2026, макет «Б. Всё на одной карте»,
// https://claude.ai/artifact/AqjFKkUzQ6g6PbSy9h5tg5). Украинский и китайский —
// в `../uk/where_places.dart` и `../zh/where_places.dart`; полноту сверяет
// test/l10n/where_places_strings_test.dart. Числа — тройками One/Few/Many,
// форму выбирает `wpCount` (lib/l10n/where_places_text.dart).

const Map<String, Map<String, String>> wherePlacesStrings = {
  'wp.notSharing': {'ru': '{name} пока не делится местом', 'en': '{name} isn’t sharing location yet', 'pt': '{name} ainda não compartilha a localização', 'it': '{name} non condivide ancora la posizione', 'es': '{name} aún no comparte su ubicación', 'fr': '{name} ne partage pas encore sa position', 'de': '{name} teilt den Standort noch nicht'},
  'wp.youSharing': {'ru': 'Ты на карте · сейчас', 'en': 'You’re on the map · now', 'pt': 'Você está no mapa · agora', 'it': 'Sei sulla mappa · ora', 'es': 'Estás en el mapa · ahora', 'fr': 'Tu es sur la carte · maintenant', 'de': 'Du bist auf der Karte · jetzt'},
  'wp.ask': {'ru': 'Попросить', 'en': 'Ask', 'pt': 'Pedir', 'it': 'Chiedi', 'es': 'Pedir', 'fr': 'Demander', 'de': 'Bitten'},
  'wp.askSent': {'ru': 'Попросили — {name} получит уведомление', 'en': 'Asked — {name} will get a notification', 'pt': 'Pedido feito — {name} vai receber uma notificação', 'it': 'Chiesto — {name} riceverà una notifica', 'es': 'Pedido — {name} recibirá una notificación', 'fr': 'Demandé — {name} recevra une notification', 'de': 'Gebeten — {name} bekommt eine Benachrichtigung'},
  'wp.askWait': {'ru': 'Уже попросили, подожди немного', 'en': 'Already asked, give it a little time', 'pt': 'Já pedimos, espere um pouco', 'it': 'Già chiesto, aspetta un po’', 'es': 'Ya lo pediste, espera un poco', 'fr': 'Déjà demandé, patiente un peu', 'de': 'Schon gebeten, warte ein wenig'},
  'wp.askFail': {'ru': 'Не получилось попросить, попробуй ещё раз', 'en': 'Couldn’t ask, try again', 'pt': 'Não deu para pedir, tente de novo', 'it': 'Non è stato possibile chiedere, riprova', 'es': 'No se pudo pedir, inténtalo de nuevo', 'fr': 'Impossible de demander, réessaie', 'de': 'Bitten hat nicht geklappt, versuch es noch einmal'},
  'wp.askedYou': {'ru': '{name} просит показать, где ты', 'en': '{name} asks where you are', 'pt': '{name} pede para ver onde você está', 'it': '{name} chiede dove sei', 'es': '{name} pide ver dónde estás', 'fr': '{name} demande où tu es', 'de': '{name} möchte sehen, wo du bist'},
  'wp.youNotSharing': {'ru': 'Ты не делишься местом — {name} тебя не видит', 'en': 'You’re not sharing — {name} can’t see you', 'pt': 'Você não compartilha — {name} não te vê', 'it': 'Non condividi — {name} non ti vede', 'es': 'No compartes tu ubicación — {name} no te ve', 'fr': 'Tu ne partages pas — {name} ne te voit pas', 'de': 'Du teilst nicht — {name} sieht dich nicht'},
  'wp.share': {'ru': 'Поделиться', 'en': 'Share', 'pt': 'Compartilhar', 'it': 'Condividi', 'es': 'Compartir', 'fr': 'Partager', 'de': 'Teilen'},
  'wp.ourPlaces': {'ru': 'Наши места', 'en': 'Our places', 'pt': 'Nossos lugares', 'it': 'I nostri posti', 'es': 'Nuestros lugares', 'fr': 'Nos lieux', 'de': 'Unsere Orte'},
  'wp.nearYou': {'ru': 'Рядом с тобой', 'en': 'Near you', 'pt': 'Perto de você', 'it': 'Vicino a te', 'es': 'Cerca de ti', 'fr': 'Près de toi', 'de': 'In deiner Nähe'},
  'wp.fromYou': {'ru': '{d} от тебя', 'en': '{d} from you', 'pt': 'A {d} de você', 'it': 'A {d} da te', 'es': 'A {d} de ti', 'fr': 'À {d} de toi', 'de': '{d} von dir'},
  'wp.openMemory': {'ru': 'Открыть воспоминание', 'en': 'Open memory', 'pt': 'Abrir memória', 'it': 'Apri ricordo', 'es': 'Abrir recuerdo', 'fr': 'Ouvrir le souvenir', 'de': 'Erinnerung öffnen'},
  'wp.ofCount': {'ru': '{n} из {count} здесь', 'en': '{n} of {count} here', 'pt': '{n} de {count} aqui', 'it': '{n} di {count} qui', 'es': '{n} de {count} aquí', 'fr': '{n} sur {count} ici', 'de': '{n} von {count} hier'},
  'wp.close': {'ru': 'Закрыть', 'en': 'Close', 'pt': 'Fechar', 'it': 'Chiudi', 'es': 'Cerrar', 'fr': 'Fermer', 'de': 'Schließen'},
  'wp.shareMine': {'ru': 'Поделиться своим', 'en': 'Share mine', 'pt': 'Compartilhar o meu', 'it': 'Condividi il mio', 'es': 'Compartir el mío', 'fr': 'Partager le mien', 'de': 'Meinen teilen'},
  'wp.placesOne': {'ru': '{n} место', 'en': '{n} place', 'pt': '{n} lugar', 'it': '{n} posto', 'es': '{n} lugar', 'fr': '{n} lieu', 'de': '{n} Ort'},
  'wp.placesFew': {'ru': '{n} места', 'en': '{n} places', 'pt': '{n} lugares', 'it': '{n} posti', 'es': '{n} lugares', 'fr': '{n} lieux', 'de': '{n} Orte'},
  'wp.placesMany': {'ru': '{n} мест', 'en': '{n} places', 'pt': '{n} lugares', 'it': '{n} posti', 'es': '{n} lugares', 'fr': '{n} lieux', 'de': '{n} Orte'},
  'wp.countriesOne': {'ru': '{n} страна', 'en': '{n} country', 'pt': '{n} país', 'it': '{n} paese', 'es': '{n} país', 'fr': '{n} pays', 'de': '{n} Land'},
  'wp.countriesFew': {'ru': '{n} страны', 'en': '{n} countries', 'pt': '{n} países', 'it': '{n} paesi', 'es': '{n} países', 'fr': '{n} pays', 'de': '{n} Länder'},
  'wp.countriesMany': {'ru': '{n} стран', 'en': '{n} countries', 'pt': '{n} países', 'it': '{n} paesi', 'es': '{n} países', 'fr': '{n} pays', 'de': '{n} Länder'},
  'wp.memoriesOne': {'ru': '{n} воспоминание', 'en': '{n} memory', 'pt': '{n} memória', 'it': '{n} ricordo', 'es': '{n} recuerdo', 'fr': '{n} souvenir', 'de': '{n} Erinnerung'},
  'wp.memoriesFew': {'ru': '{n} воспоминания', 'en': '{n} memories', 'pt': '{n} memórias', 'it': '{n} ricordi', 'es': '{n} recuerdos', 'fr': '{n} souvenirs', 'de': '{n} Erinnerungen'},
  'wp.memoriesMany': {'ru': '{n} воспоминаний', 'en': '{n} memories', 'pt': '{n} memórias', 'it': '{n} ricordi', 'es': '{n} recuerdos', 'fr': '{n} souvenirs', 'de': '{n} Erinnerungen'},
  'wp.onMap': {'ru': 'Наши места на карте', 'en': 'Our places on the map', 'pt': 'Nossos lugares no mapa', 'it': 'I nostri posti sulla mappa', 'es': 'Nuestros lugares en el mapa', 'fr': 'Nos lieux sur la carte', 'de': 'Unsere Orte auf der Karte'},
};
