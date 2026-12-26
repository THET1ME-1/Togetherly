# -*- coding: utf-8 -*-
"""Тексты уведомлений hotpath на языке получателя.

Уведомления пишет сервер, и до 08.11.2026 он писал их только по-русски:
языка, выбранного в приложении, он не знал (отзыв в App Store 19.08.2026:
«The notification and widgets are in Russian though the app I have set to
English»). Теперь приложение кладёт код языка в `users.lang`, а текст
выбирается по нему. Пустой или незнакомый язык — русский, как было: так
пишутся пуши людям на сборках старше поля.

Подписи «Скучаю» совпадают с приложением (`lib/l10n/dict/i_miss_you_vibes.dart`).
Языки — те же девять, что в `AppLanguage`.
"""

ЯЗЫКИ = ("ru", "en", "de", "fr", "es", "it", "pt", "zh", "uk")

ТЕКСТЫ: dict[str, dict[str, str]] = {
    # Имя автора, когда его нет в записи.
    "partner": {
        "ru": "Партнёр", "en": "Partner", "de": "Partner", "fr": "Partenaire",
        "es": "Tu pareja", "it": "Partner", "pt": "Seu par", "zh": "伴侣",
        "uk": "Партнер",
    },
    # Чат: сообщение без текста.
    "voice": {
        "ru": "Голосовое сообщение", "en": "Voice message", "de": "Sprachnachricht",
        "fr": "Message vocal", "es": "Mensaje de voz", "it": "Messaggio vocale",
        "pt": "Mensagem de voz", "zh": "语音消息", "uk": "Голосове повідомлення",
    },
    "figure": {
        "ru": "Фигурка", "en": "Figurine", "de": "Figur", "fr": "Figurine",
        "es": "Figurita", "it": "Statuina", "pt": "Bonequinho", "zh": "小人偶",
        "uk": "Фігурка",
    },
    "message": {
        "ru": "Сообщение", "en": "Message", "de": "Nachricht", "fr": "Message",
        "es": "Mensaje", "it": "Messaggio", "pt": "Mensagem", "zh": "消息",
        "uk": "Повідомлення",
    },
    # Чат: вложения без подписи (скрепка, 12.12.2026). Те же слова, что
    # заглушки в приложении (`ca.fb*`, lib/l10n/dict/chat_attach.dart).
    "att_photo": {
        "ru": "Фото", "en": "Photo", "de": "Foto", "fr": "Photo", "es": "Foto",
        "it": "Foto", "pt": "Foto", "zh": "照片", "uk": "Фото",
    },
    "att_album": {
        "ru": "Альбом · {count}", "en": "Album · {count}", "de": "Album · {count}",
        "fr": "Album · {count}", "es": "Álbum · {count}", "it": "Album · {count}",
        "pt": "Álbum · {count}", "zh": "相册 · {count}", "uk": "Альбом · {count}",
    },
    "att_video": {
        "ru": "Видео", "en": "Video", "de": "Video", "fr": "Vidéo", "es": "Vídeo",
        "it": "Video", "pt": "Vídeo", "zh": "视频", "uk": "Відео",
    },
    "att_file": {
        "ru": "Файл: {name}", "en": "File: {name}", "de": "Datei: {name}",
        "fr": "Fichier : {name}", "es": "Archivo: {name}", "it": "File: {name}",
        "pt": "Arquivo: {name}", "zh": "文件：{name}", "uk": "Файл: {name}",
    },
    "att_audio": {
        "ru": "Аудио: {name}", "en": "Audio: {name}", "de": "Audio: {name}",
        "fr": "Audio : {name}", "es": "Audio: {name}", "it": "Audio: {name}",
        "pt": "Áudio: {name}", "zh": "音频：{name}", "uk": "Аудіо: {name}",
    },
    "att_song": {
        "ru": "Песня: {title}", "en": "Song: {title}", "de": "Song: {title}",
        "fr": "Chanson : {title}", "es": "Canción: {title}", "it": "Canzone: {title}",
        "pt": "Música: {title}", "zh": "歌曲：{title}", "uk": "Пісня: {title}",
    },
    "att_place": {
        "ru": "Место: {title}", "en": "Place: {title}", "de": "Ort: {title}",
        "fr": "Lieu : {title}", "es": "Lugar: {title}", "it": "Luogo: {title}",
        "pt": "Local: {title}", "zh": "位置：{title}", "uk": "Місце: {title}",
    },
    "att_place_bare": {
        "ru": "Место", "en": "Place", "de": "Ort", "fr": "Lieu", "es": "Lugar",
        "it": "Luogo", "pt": "Local", "zh": "位置", "uk": "Місце",
    },
    "att_live": {
        "ru": "Делюсь, где я", "en": "Sharing where I am", "de": "Teile, wo ich bin",
        "fr": "Je partage où je suis", "es": "Comparto dónde estoy",
        "it": "Condivido dove sono", "pt": "Compartilhando onde estou",
        "zh": "正在共享我的位置", "uk": "Ділюся, де я",
    },
    # Стикер в чате (16.12.2026).
    "att_sticker": {
        "ru": "Стикер", "en": "Sticker", "de": "Sticker", "fr": "Sticker",
        "es": "Sticker", "it": "Sticker", "pt": "Figurinha", "zh": "贴纸",
        "uk": "Стікер",
    },
    # Новое воспоминание: заголовок — имя автора.
    "memory_added": {
        "ru": "Добавил воспоминание", "en": "Added a memory",
        "de": "Hat eine Erinnerung hinzugefügt", "fr": "A ajouté un souvenir",
        "es": "Añadió un recuerdo", "it": "Ha aggiunto un ricordo",
        "pt": "Adicionou uma lembrança", "zh": "添加了一段回忆",
        "uk": "Додав спогад",
    },
    # Настроение.
    "mood_title": {
        "ru": "Настроение партнёра", "en": "Your partner’s mood",
        "de": "Stimmung deines Partners", "fr": "Humeur de votre partenaire",
        "es": "Ánimo de tu pareja", "it": "Umore del partner",
        "pt": "Humor do seu par", "zh": "伴侣的心情", "uk": "Настрій партнера",
    },
    "mood_today": {
        "ru": "Сегодня: {label}", "en": "Today: {label}", "de": "Heute: {label}",
        "fr": "Aujourd’hui : {label}", "es": "Hoy: {label}", "it": "Oggi: {label}",
        "pt": "Hoje: {label}", "zh": "今天：{label}", "uk": "Сьогодні: {label}",
    },
    "mood_marked": {
        "ru": "Партнёр отметил настроение", "en": "Your partner logged their mood",
        "de": "Dein Partner hat die Stimmung eingetragen",
        "fr": "Votre partenaire a noté son humeur",
        "es": "Tu pareja marcó su ánimo", "it": "Il partner ha segnato l’umore",
        "pt": "Seu par marcou o humor", "zh": "伴侣记录了心情",
        "uk": "Партнер відмітив настрій",
    },
    # «Скучаю».
    "miss_title": {
        "ru": "Скучает по тебе", "en": "Misses you", "de": "Vermisst dich",
        "fr": "Pense à toi", "es": "Te echa de menos", "it": "Sente la tua mancanza",
        "pt": "Está com saudade de você", "zh": "想你了", "uk": "Сумує за тобою",
    },
    "miss_hug": {
        "ru": "Обними в ответ", "en": "Hug back", "de": "Umarme zurück",
        "fr": "Fais-lui un câlin en retour", "es": "Devuélvele el abrazo",
        "it": "Ricambia l’abbraccio", "pt": "Abrace de volta", "zh": "回抱一下",
        "uk": "Обійми у відповідь",
    },
    "miss_reply": {
        "ru": "В ответ на «{text}»", "en": "In reply to “{text}”",
        "de": "Als Antwort auf „{text}“", "fr": "En réponse à « {text} »",
        "es": "En respuesta a «{text}»", "it": "In risposta a «{text}»",
        "pt": "Em resposta a “{text}”", "zh": "回应「{text}」",
        "uk": "У відповідь на «{text}»",
    },
    "vibe_miss_you": {
        "ru": "Я скучаю", "en": "I miss you", "de": "Ich vermisse dich",
        "fr": "Tu me manques", "es": "Te echo de menos", "it": "Mi manchi",
        "pt": "Estou com saudade", "zh": "我想你", "uk": "Я сумую",
    },
    "vibe_thinking_of_you": {
        "ru": "Думаю о тебе", "en": "Thinking of you", "de": "Ich denke an dich",
        "fr": "Je pense à toi", "es": "Pienso en ti", "it": "Penso a te",
        "pt": "Penso em você", "zh": "在想你", "uk": "Думаю про тебе",
    },
    "vibe_want_hug": {
        "ru": "Хочу обнять", "en": "Want a hug", "de": "Ich will dich umarmen",
        "fr": "J’ai envie de te serrer", "es": "Quiero abrazarte",
        "it": "Voglio abbracciarti", "pt": "Quero te abraçar", "zh": "想抱抱",
        "uk": "Хочу обійняти",
    },
    # Снежок темы «Новый год» (27.11.2026): партнёр не в приложении.
    # Гадание (24.12.2026): партнёр спросил шар и зовёт вытянуть карту.
    "fortune_title": {
        "ru": "{name} гадает на вас двоих", "en": "{name} is telling your fortune", "de": "{name} befragt die Karten für euch",
        "fr": "{name} tire les cartes pour vous deux", "es": "{name} lee las cartas para los dos",
        "it": "{name} legge le carte per voi due", "pt": "{name} está lendo as cartas para vocês",
        "zh": "{name} 正在为你们俩占卜", "uk": "{name} ворожить на вас двох",
    },
    "fortune_body": {
        "ru": "Вытяни свою карту, без неё ответ неполный", "en": "Draw your card, the answer isn’t complete without it",
        "de": "Zieh deine Karte, ohne sie fehlt die halbe Antwort", "fr": "Tire ta carte, sans elle la réponse est incomplète",
        "es": "Saca tu carta, sin ella falta media respuesta", "it": "Pesca la tua carta, senza la risposta è a metà",
        "pt": "Tire sua carta, sem ela falta metade da resposta", "zh": "抽出你的牌，少了它答案就不完整",
        "uk": "Витягни свою карту, без неї відповідь неповна",
    },
    "duo_title": {
        "ru": "{name} ждёт твоих ответов", "en": "{name} is waiting for your answers", "de": "{name} wartet auf deine Antworten",
        "fr": "{name} attend tes réponses", "es": "{name} espera tus respuestas", "it": "{name} aspetta le tue risposte",
        "pt": "{name} está esperando suas respostas", "zh": "{name} 在等你的回答", "uk": "{name} чекає на твої відповіді",
    },
    "duo_body": {
        "ru": "Три вопроса о вас двоих. Совпадёте — загорится звезда", "en": "Three questions about you two. Match, and a star lights up",
        "de": "Drei Fragen über euch zwei. Stimmt ihr überein, leuchtet ein Stern auf", "fr": "Trois questions sur vous deux. D’accord tous les deux, une étoile s’allume",
        "es": "Tres preguntas sobre los dos. Si coinciden, se enciende una estrella", "it": "Tre domande su voi due. Se coincidete, si accende una stella",
        "pt": "Três perguntas sobre vocês dois. Se combinarem, uma estrela acende", "zh": "三个关于你们俩的问题，答案一致就会亮起一颗星",
        "uk": "Три запитання про вас двох. Збіжитеся — засвітиться зірка",
    },
    "snow_title": {
        "ru": "В тебя прилетел снежок", "en": "A snowball hit you", "de": "Ein Schneeball hat dich getroffen",
        "fr": "Une boule de neige t’a touché", "es": "Te dieron con una bola de nieve",
        "it": "Ti è arrivata una palla di neve", "pt": "Uma bola de neve te acertou", "zh": "你被雪球砸中了",
        "uk": "У тебе влучила сніжка",
    },
    "snow_body": {
        "ru": "Открой и кинь в ответ", "en": "Open the app and throw one back", "de": "Öffne die App und wirf zurück",
        "fr": "Ouvre l’app et renvoie-la", "es": "Abre la app y devuélvela", "it": "Apri l’app e rilanciala",
        "pt": "Abra o app e jogue de volta", "zh": "打开应用扔回去", "uk": "Відкрий і кинь у відповідь",
    },
    # Наши точки (TOG-7, 12.12.2026): «Аня пришла: Дом». Род — по полю
    # `users.gender`; без пола — нейтрально («на месте», «уже не здесь»).
    "point_in_f": {
        "ru": "{name} пришла: {point}", "en": "{name} arrived: {point}", "de": "{name} ist angekommen: {point}",
        "fr": "{name} est arrivée : {point}", "es": "{name} llegó: {point}", "it": "{name} è arrivata: {point}",
        "pt": "{name} chegou: {point}", "zh": "{name} 到了：{point}", "uk": "{name} прийшла: {point}",
    },
    "point_in_m": {
        "ru": "{name} пришёл: {point}", "en": "{name} arrived: {point}", "de": "{name} ist angekommen: {point}",
        "fr": "{name} est arrivé : {point}", "es": "{name} llegó: {point}", "it": "{name} è arrivato: {point}",
        "pt": "{name} chegou: {point}", "zh": "{name} 到了：{point}", "uk": "{name} прийшов: {point}",
    },
    "point_in_x": {
        "ru": "{name} на месте: {point}", "en": "{name} is at {point}", "de": "{name} ist da: {point}",
        "fr": "{name} est là : {point}", "es": "{name} está en {point}", "it": "{name} è qui: {point}",
        "pt": "{name} está em {point}", "zh": "{name} 在 {point}", "uk": "{name} на місці: {point}",
    },
    "point_out_f": {
        "ru": "{name} ушла: {point}", "en": "{name} left: {point}", "de": "{name} ist gegangen: {point}",
        "fr": "{name} est partie : {point}", "es": "{name} se fue: {point}", "it": "{name} è uscita: {point}",
        "pt": "{name} saiu: {point}", "zh": "{name} 离开了：{point}", "uk": "{name} пішла: {point}",
    },
    "point_out_m": {
        "ru": "{name} ушёл: {point}", "en": "{name} left: {point}", "de": "{name} ist gegangen: {point}",
        "fr": "{name} est parti : {point}", "es": "{name} se fue: {point}", "it": "{name} è uscito: {point}",
        "pt": "{name} saiu: {point}", "zh": "{name} 离开了：{point}", "uk": "{name} пішов: {point}",
    },
    "point_out_x": {
        "ru": "{name} уже не здесь: {point}", "en": "{name} has left {point}", "de": "{name} ist nicht mehr da: {point}",
        "fr": "{name} n’est plus là : {point}", "es": "{name} ya no está en {point}", "it": "{name} non è più qui: {point}",
        "pt": "{name} não está mais em {point}", "zh": "{name} 已离开 {point}", "uk": "{name} вже не тут: {point}",
    },
    "point_body": {
        "ru": "Наша точка на совместной карте", "en": "Our point on the shared map",
        "de": "Unser Punkt auf der gemeinsamen Karte", "fr": "Notre point sur la carte partagée",
        "es": "Nuestro punto en el mapa compartido", "it": "Il nostro punto sulla mappa condivisa",
        "pt": "Nosso ponto no mapa compartilhado", "zh": "共享地图上我们的点", "uk": "Наша точка на спільній карті",
    },
    # Совместная карта (12.12.2026): партнёр просит показать, где ты.
    "live_ask_title": {
        "ru": "Просит показать, где ты", "en": "Asks where you are", "de": "Möchte sehen, wo du bist",
        "fr": "Demande où tu es", "es": "Pide ver dónde estás", "it": "Chiede dove sei",
        "pt": "Pede para ver onde você está", "zh": "想看看你在哪", "uk": "Просить показати, де ти",
    },
    "live_ask_body": {
        "ru": "Включи показ места на совместной карте", "en": "Turn on location sharing on the shared map",
        "de": "Schalte die Standortfreigabe auf der gemeinsamen Karte ein",
        "fr": "Active le partage de position sur la carte partagée",
        "es": "Activa compartir ubicación en el mapa compartido",
        "it": "Attiva la condivisione della posizione sulla mappa condivisa",
        "pt": "Ative o compartilhamento de localização no mapa compartilhado",
        "zh": "在共享地图上打开位置共享", "uk": "Увімкни показ місця на спільній карті",
    },
    # Наши даты (TOG-61, 28.11.2026). Новая дата от партнёра: заголовок — имя.
    "date_added": {
        "ru": "Новая дата: {title}", "en": "New date: {title}", "de": "Neues Datum: {title}",
        "fr": "Nouvelle date : {title}", "es": "Nueva fecha: {title}", "it": "Nuova data: {title}",
        "pt": "Nova data: {title}", "zh": "新的日子：{title}", "uk": "Нова дата: {title}",
    },
    # Напоминание: заголовок — название даты, без него — это.
    "date_untitled": {
        "ru": "Наша дата", "en": "Our date", "de": "Unser Datum", "fr": "Notre date",
        "es": "Nuestra fecha", "it": "La nostra data", "pt": "Nossa data", "zh": "我们的日子",
        "uk": "Наша дата",
    },
    "date_today": {
        "ru": "Сегодня", "en": "Today", "de": "Heute", "fr": "Aujourd’hui", "es": "Hoy",
        "it": "Oggi", "pt": "Hoje", "zh": "就是今天", "uk": "Сьогодні",
    },
    "date_tomorrow": {
        "ru": "Завтра", "en": "Tomorrow", "de": "Morgen", "fr": "Demain", "es": "Mañana",
        "it": "Domani", "pt": "Amanhã", "zh": "明天", "uk": "Завтра",
    },
    "date_now": {
        "ru": "Начинается сейчас", "en": "Starting now", "de": "Beginnt jetzt",
        "fr": "Ça commence maintenant", "es": "Empieza ahora", "it": "Inizia ora",
        "pt": "Começa agora", "zh": "现在开始", "uk": "Починається зараз",
    },
    "date_today_at": {
        "ru": "Сегодня в {time}", "en": "Today at {time}", "de": "Heute um {time}",
        "fr": "Aujourd’hui à {time}", "es": "Hoy a las {time}", "it": "Oggi alle {time}",
        "pt": "Hoje às {time}", "zh": "今天 {time}", "uk": "Сьогодні о {time}",
    },
    "date_tomorrow_at": {
        "ru": "Завтра в {time}", "en": "Tomorrow at {time}", "de": "Morgen um {time}",
        "fr": "Demain à {time}", "es": "Mañana a las {time}", "it": "Domani alle {time}",
        "pt": "Amanhã às {time}", "zh": "明天 {time}", "uk": "Завтра о {time}",
    },
    # «Через 3 дня, в 19:00»: {days} — готовая строка «Через 3 дня».
    "date_in_days_at": {
        "ru": "{days}, в {time}", "en": "{days}, at {time}", "de": "{days}, um {time}",
        "fr": "{days}, à {time}", "es": "{days}, a las {time}", "it": "{days}, alle {time}",
        "pt": "{days}, às {time}", "zh": "{days}，{time}", "uk": "{days}, о {time}",
    },
    # Формы числа: one, few (только ru и uk), many.
    "date_in_days_one": {
        "ru": "Через {n} день", "en": "In {n} day", "de": "In {n} Tag", "fr": "Dans {n} jour",
        "es": "Dentro de {n} día", "it": "Tra {n} giorno", "pt": "Daqui a {n} dia",
        "zh": "还有 {n} 天", "uk": "Через {n} день",
    },
    "date_in_days_few": {"ru": "Через {n} дня", "uk": "Через {n} дні"},
    "date_in_days_many": {
        "ru": "Через {n} дней", "en": "In {n} days", "de": "In {n} Tagen", "fr": "Dans {n} jours",
        "es": "Dentro de {n} días", "it": "Tra {n} giorni", "pt": "Daqui a {n} dias",
        "zh": "还有 {n} 天", "uk": "Через {n} днів",
    },
    "date_in_minutes_one": {
        "ru": "Через {n} минуту", "en": "In {n} minute", "de": "In {n} Minute",
        "fr": "Dans {n} minute", "es": "Dentro de {n} minuto", "it": "Tra {n} minuto",
        "pt": "Daqui a {n} minuto", "zh": "还有 {n} 分钟", "uk": "Через {n} хвилину",
    },
    "date_in_minutes_few": {"ru": "Через {n} минуты", "uk": "Через {n} хвилини"},
    "date_in_minutes_many": {
        "ru": "Через {n} минут", "en": "In {n} minutes", "de": "In {n} Minuten",
        "fr": "Dans {n} minutes", "es": "Dentro de {n} minutos", "it": "Tra {n} minuti",
        "pt": "Daqui a {n} minutos", "zh": "还有 {n} 分钟", "uk": "Через {n} хвилин",
    },
    "date_in_hours_one": {
        "ru": "Через {n} час", "en": "In {n} hour", "de": "In {n} Stunde", "fr": "Dans {n} heure",
        "es": "Dentro de {n} hora", "it": "Tra {n} ora", "pt": "Daqui a {n} hora",
        "zh": "还有 {n} 小时", "uk": "Через {n} годину",
    },
    "date_in_hours_few": {"ru": "Через {n} часа", "uk": "Через {n} години"},
    "date_in_hours_many": {
        "ru": "Через {n} часов", "en": "In {n} hours", "de": "In {n} Stunden",
        "fr": "Dans {n} heures", "es": "Dentro de {n} horas", "it": "Tra {n} ore",
        "pt": "Daqui a {n} horas", "zh": "还有 {n} 小时", "uk": "Через {n} годин",
    },

    # ── Обложка «А» (push_cover.py, 28.11.2026): подпись над заголовком ──
    "c_miss": {
        "ru": "Скучаю", "en": "Missing you", "de": "Vermisse dich", "fr": "Tu me manques",
        "es": "Te extraño", "it": "Mi manchi", "pt": "Saudade", "zh": "想你", "uk": "Сумую",
    },
    "c_mood": {
        "ru": "Настроение", "en": "Mood", "de": "Stimmung", "fr": "Humeur", "es": "Ánimo",
        "it": "Umore", "pt": "Humor", "zh": "心情", "uk": "Настрій",
    },
    "c_mood_today": {
        "ru": "Настроение на сегодня", "en": "Mood for today", "de": "Stimmung für heute",
        "fr": "Humeur du jour", "es": "Ánimo de hoy", "it": "Umore di oggi",
        "pt": "Humor de hoje", "zh": "今天的心情", "uk": "Настрій на сьогодні",
    },
    "c_memory": {
        "ru": "Воспоминание", "en": "Memory", "de": "Erinnerung", "fr": "Souvenir",
        "es": "Recuerdo", "it": "Ricordo", "pt": "Lembrança", "zh": "回忆", "uk": "Спогад",
    },
    "c_memory_new": {
        "ru": "Новое воспоминание", "en": "New memory", "de": "Neue Erinnerung",
        "fr": "Nouveau souvenir", "es": "Nuevo recuerdo", "it": "Nuovo ricordo",
        "pt": "Nova lembrança", "zh": "新回忆", "uk": "Новий спогад",
    },
    "c_date_new": {
        "ru": "Новая дата", "en": "New date", "de": "Neues Datum", "fr": "Nouvelle date",
        "es": "Nueva fecha", "it": "Nuova data", "pt": "Nova data", "zh": "新日子",
        "uk": "Нова дата",
    },
    "c_date": {
        "ru": "Наша дата", "en": "Our date", "de": "Unser Datum", "fr": "Notre date",
        "es": "Nuestra fecha", "it": "La nostra data", "pt": "Nossa data", "zh": "我们的日子",
        "uk": "Наша дата",
    },
    "c_snow": {
        "ru": "Снежок", "en": "Snowball", "de": "Schneeball", "fr": "Boule de neige",
        "es": "Bola de nieve", "it": "Palla di neve", "pt": "Bola de neve", "zh": "雪球",
        "uk": "Сніжка",
    },
    "c_map": {
        "ru": "Совместная карта", "en": "Shared map", "de": "Gemeinsame Karte", "fr": "Carte partagée",
        "es": "Mapa compartido", "it": "Mappa condivisa", "pt": "Mapa compartilhado", "zh": "共享地图",
        "uk": "Спільна карта",
    },
    "c_fortune": {
        "ru": "Гадание", "en": "Fortune", "de": "Wahrsagen", "fr": "Voyance", "es": "Adivinación",
        "it": "Predizione", "pt": "Adivinhação", "zh": "占卜", "uk": "Ворожіння",
    },
    "c_evening": {
        "ru": "Вечернее напоминание", "en": "Evening reminder", "de": "Abenderinnerung",
        "fr": "Rappel du soir", "es": "Recordatorio de la noche", "it": "Promemoria serale",
        "pt": "Lembrete da noite", "zh": "晚间提醒", "uk": "Вечірнє нагадування",
    },
    "c_chest": {
        "ru": "Сундук", "en": "Chest", "de": "Truhe", "fr": "Coffre", "es": "Cofre",
        "it": "Forziere", "pt": "Baú", "zh": "宝箱", "uk": "Скриня",
    },
    "c_gift": {
        "ru": "Подарок", "en": "Gift", "de": "Geschenk", "fr": "Cadeau", "es": "Regalo",
        "it": "Regalo", "pt": "Presente", "zh": "礼物", "uk": "Подарунок",
    },
    "c_comment": {
        "ru": "Комментарий", "en": "Comment", "de": "Kommentar", "fr": "Commentaire",
        "es": "Comentario", "it": "Commento", "pt": "Comentário", "zh": "评论",
        "uk": "Коментар",
    },
    "c_draw": {
        "ru": "Рисунок", "en": "Drawing", "de": "Zeichnung", "fr": "Dessin", "es": "Dibujo",
        "it": "Disegno", "pt": "Desenho", "zh": "画画", "uk": "Малюнок",
    },
    "c_security": {
        "ru": "Безопасность", "en": "Security", "de": "Sicherheit", "fr": "Sécurité",
        "es": "Seguridad", "it": "Sicurezza", "pt": "Segurança", "zh": "安全", "uk": "Безпека",
    },
    # Кнопки.
    "a_open_gift": {
        "ru": "Открыть подарок", "en": "Open gift", "de": "Geschenk öffnen",
        "fr": "Ouvrir le cadeau", "es": "Abrir el regalo", "it": "Apri il regalo",
        "pt": "Abrir presente", "zh": "打开礼物", "uk": "Відкрити подарунок",
    },
    "a_canvas": {
        "ru": "Открыть холст", "en": "Open canvas", "de": "Leinwand öffnen",
        "fr": "Ouvrir la toile", "es": "Abrir el lienzo", "it": "Apri la tela",
        "pt": "Abrir a tela", "zh": "打开画布", "uk": "Відкрити полотно",
    },
    "a_hug_back": {
        "ru": "Обнять в ответ", "en": "Hug back", "de": "Zurück umarmen",
        "fr": "Câlin en retour", "es": "Devolver el abrazo", "it": "Ricambia l’abbraccio",
        "pt": "Abraçar de volta", "zh": "回抱", "uk": "Обійняти у відповідь",
    },
    "a_hug": {
        "ru": "Обнять", "en": "Hug", "de": "Umarmen", "fr": "Câlin", "es": "Abrazar",
        "it": "Abbraccia", "pt": "Abraçar", "zh": "抱抱", "uk": "Обійняти",
    },
    "a_write": {
        "ru": "Написать", "en": "Write", "de": "Schreiben", "fr": "Écrire", "es": "Escribir",
        "it": "Scrivi", "pt": "Escrever", "zh": "写消息", "uk": "Написати",
    },
    "a_reply": {
        "ru": "Ответить", "en": "Reply", "de": "Antworten", "fr": "Répondre",
        "es": "Responder", "it": "Rispondi", "pt": "Responder", "zh": "回复",
        "uk": "Відповісти",
    },
    "a_read": {
        "ru": "Прочитано", "en": "Mark as read", "de": "Gelesen", "fr": "Lu", "es": "Leído",
        "it": "Letto", "pt": "Lido", "zh": "已读", "uk": "Прочитано",
    },
    "a_open": {
        "ru": "Открыть", "en": "Open", "de": "Öffnen", "fr": "Ouvrir", "es": "Abrir",
        "it": "Apri", "pt": "Abrir", "zh": "打开", "uk": "Відкрити",
    },
    "a_watch": {
        "ru": "Смотреть", "en": "View", "de": "Ansehen", "fr": "Voir", "es": "Ver",
        "it": "Guarda", "pt": "Ver", "zh": "查看", "uk": "Дивитися",
    },
    "a_show_place": {
        "ru": "Показать", "en": "Show", "de": "Zeigen", "fr": "Montrer", "es": "Mostrar",
        "it": "Mostra", "pt": "Mostrar", "zh": "共享", "uk": "Показати",
    },
    "c_duo": {
        "ru": "Совместимость", "en": "Compatibility", "de": "Partnercheck", "fr": "Compatibilité", "es": "Compatibilidad",
        "it": "Affinità", "pt": "Compatibilidade", "zh": "默契", "uk": "Сумісність",
    },
    "a_duo": {
        "ru": "Ответить", "en": "Answer", "de": "Antworten", "fr": "Répondre", "es": "Responder", "it": "Rispondi",
        "pt": "Responder", "zh": "去回答", "uk": "Відповісти",
    },
    "a_draw_card": {
        "ru": "Вытянуть карту", "en": "Draw a card", "de": "Karte ziehen", "fr": "Tirer une carte",
        "es": "Sacar una carta", "it": "Pesca una carta", "pt": "Tirar uma carta", "zh": "抽一张牌",
        "uk": "Витягти карту",
    },
    "a_throw": {
        "ru": "Кинуть в ответ", "en": "Throw back", "de": "Zurückwerfen", "fr": "Renvoyer",
        "es": "Lanzar de vuelta", "it": "Rilancia", "pt": "Jogar de volta", "zh": "扔回去",
        "uk": "Кинути у відповідь",
    },
    "a_mood": {
        "ru": "Отметить настроение", "en": "Log mood", "de": "Stimmung eintragen",
        "fr": "Noter l’humeur", "es": "Marcar ánimo", "it": "Segna l’umore",
        "pt": "Marcar humor", "zh": "记录心情", "uk": "Позначити настрій",
    },
    "a_task": {
        "ru": "Задание дня", "en": "Today’s task", "de": "Aufgabe des Tages",
        "fr": "Mission du jour", "es": "Tarea del día", "it": "Sfida del giorno",
        "pt": "Tarefa do dia", "zh": "今日任务", "uk": "Завдання дня",
    },
    "a_chest": {
        "ru": "Открыть сундук", "en": "Open chest", "de": "Truhe öffnen",
        "fr": "Ouvrir le coffre", "es": "Abrir el cofre", "it": "Apri il forziere",
        "pt": "Abrir o baú", "zh": "打开宝箱", "uk": "Відкрити скриню",
    },
    "a_mood_back": {
        "ru": "Ответить настроением", "en": "Reply with a mood", "de": "Mit Stimmung antworten",
        "fr": "Répondre par une humeur", "es": "Responder con un ánimo",
        "it": "Rispondi con un umore", "pt": "Responder com humor", "zh": "用心情回应",
        "uk": "Відповісти настроєм",
    },
    # Быстрые ответы под полем ответа в чате (только Android).
    "q_hug": {
        "ru": "Обнимаю", "en": "Hugging you", "de": "Umarme dich", "fr": "Je te serre fort",
        "es": "Te abrazo", "it": "Ti abbraccio", "pt": "Te abraço", "zh": "抱抱你",
        "uk": "Обіймаю",
    },
    "q_miss": {
        "ru": "Скучаю тоже", "en": "Miss you too", "de": "Vermisse dich auch",
        "fr": "Tu me manques aussi", "es": "Yo también te extraño", "it": "Mi manchi anche tu",
        "pt": "Também tô com saudade", "zh": "我也想你", "uk": "Теж сумую",
    },
    "q_love": {
        "ru": "Люблю тебя", "en": "Love you", "de": "Hab dich lieb", "fr": "Je t’aime",
        "es": "Te quiero", "it": "Ti amo", "pt": "Te amo", "zh": "爱你", "uk": "Кохаю тебе",
    },
    # Шторка чата без сети: подпись своих ответов, ответ в очереди, объятие.
    "c_you": {
        "ru": "Вы", "en": "You", "de": "Du", "fr": "Toi", "es": "Tú", "it": "Tu",
        "pt": "Você", "zh": "你", "uk": "Ви",
    },
    "c_queued": {
        "ru": "Отправлю, когда появится связь", "en": "Will send when you’re back online",
        "de": "Wird gesendet, sobald du wieder online bist",
        "fr": "Envoi dès le retour de la connexion", "es": "Se enviará cuando vuelva la conexión",
        "it": "Lo invio appena torna la connessione", "pt": "Envio quando a conexão voltar",
        "zh": "联网后发送", "uk": "Надішлю, щойно з’явиться зв’язок",
    },
    # Свои уведомления приложения по расписанию (капсула, праздник, Ту, приглашение).
    "c_capsule": {
        "ru": "Капсула времени", "en": "Time capsule", "de": "Zeitkapsel", "fr": "Capsule temporelle",
        "es": "Cápsula del tiempo", "it": "Capsula del tempo", "pt": "Cápsula do tempo",
        "zh": "时间胶囊", "uk": "Капсула часу",
    },
    "c_celebration": {
        "ru": "Праздник", "en": "Celebration", "de": "Feiertag", "fr": "Fête", "es": "Celebración",
        "it": "Festa", "pt": "Comemoração", "zh": "纪念日", "uk": "Свято",
    },
    "c_mascot": {
        "ru": "Ту скучает", "en": "Tu misses you", "de": "Tu vermisst dich", "fr": "Tu s’ennuie de toi",
        "es": "Tu te echa de menos", "it": "Tu sente la tua mancanza", "pt": "Tu sente sua falta",
        "zh": "图图想你了", "uk": "Ту сумує",
    },
    "c_invite": {
        "ru": "Приглашение", "en": "Invitation", "de": "Einladung", "fr": "Invitation",
        "es": "Invitación", "it": "Invito", "pt": "Convite", "zh": "邀请", "uk": "Запрошення",
    },
    "c_how_now": {
        "ru": "Как ты сейчас?", "en": "How are you now?", "de": "Wie geht es dir gerade?",
        "fr": "Comment tu te sens ?", "es": "¿Cómo estás ahora?", "it": "Come stai adesso?",
        "pt": "Como você está agora?", "zh": "你现在心情如何？", "uk": "Як ти зараз?",
    },
    "c_days": {
        "ru": "Дни вместе", "en": "Days together", "de": "Tage zusammen", "fr": "Jours ensemble",
        "es": "Días juntos", "it": "Giorni insieme", "pt": "Dias juntos", "zh": "在一起的日子",
        "uk": "Дні разом",
    },
    "a_open_letter": {
        "ru": "Прочитать", "en": "Read", "de": "Lesen", "fr": "Lire", "es": "Leer", "it": "Leggi",
        "pt": "Ler", "zh": "阅读", "uk": "Прочитати",
    },
    # Зов в совместную ленту (`reels_invite.pb.js`) и значок в подарок.
    "c_reels": {
        "ru": "Ленты вдвоём", "en": "Feeds together", "de": "Feeds zu zweit",
        "fr": "Fils à deux", "es": "Feeds juntos", "it": "Feed in due",
        "pt": "Feeds a dois", "zh": "一起刷视频", "uk": "Стрічки удвох",
    },
    # Зов в комнату совместного просмотра (`watch_invite.pb.js`).
    "c_watch": {
        "ru": "Кино вдвоём", "en": "Movie for two", "de": "Kino zu zweit", "fr": "Ciné à deux",
        "es": "Cine para dos", "it": "Cinema in due", "pt": "Cinema a dois", "zh": "双人影院",
        "uk": "Кіно удвох",
    },
    "a_join": {
        "ru": "Смотреть вместе", "en": "Watch together", "de": "Zusammen schauen",
        "fr": "Regarder ensemble", "es": "Ver juntos", "it": "Guarda insieme",
        "pt": "Assistir juntos", "zh": "一起看", "uk": "Дивитися разом",
    },
    "a_thank": {
        "ru": "Поблагодарить", "en": "Say thanks", "de": "Danke sagen", "fr": "Dire merci",
        "es": "Dar las gracias", "it": "Ringrazia", "pt": "Agradecer", "zh": "说声谢谢", "uk": "Подякувати",
    },
    "c_thanked": {
        "ru": "Спасибо отправлено", "en": "Thanks sent", "de": "Danke gesendet", "fr": "Merci envoyé",
        "es": "Gracias enviadas", "it": "Grazie inviato", "pt": "Agradecimento enviado", "zh": "已道谢",
        "uk": "Подяку надіслано",
    },
    "c_plus": {
        "ru": "Togetherly+", "en": "Togetherly+", "de": "Togetherly+", "fr": "Togetherly+", "es": "Togetherly+",
        "it": "Togetherly+", "pt": "Togetherly+", "zh": "Togetherly+", "uk": "Togetherly+",
    },
    "a_plus_see": {
        "ru": "Что открылось", "en": "See what’s new", "de": "Was jetzt geht", "fr": "Ce qui s’ouvre",
        "es": "Qué se desbloqueó", "it": "Cosa si sblocca", "pt": "O que liberou", "zh": "看看解锁了什么",
        "uk": "Що відкрилося",
    },
    "a_cancel_reset": {
        "ru": "Отменить", "en": "Cancel", "de": "Abbrechen", "fr": "Annuler", "es": "Cancelar",
        "it": "Annulla", "pt": "Cancelar", "zh": "取消", "uk": "Скасувати",
    },
    "c_reset_cancelled": {
        "ru": "Смена пароля отменена", "en": "Password change cancelled",
        "de": "Passwortänderung abgebrochen", "fr": "Changement de mot de passe annulé",
        "es": "Cambio de contraseña cancelado", "it": "Cambio password annullato",
        "pt": "Troca de senha cancelada", "zh": "已取消修改密码", "uk": "Зміну пароля скасовано",
    },
    "c_badge": {
        "ru": "Новый значок", "en": "New badge", "de": "Neues Abzeichen", "fr": "Nouveau badge",
        "es": "Nueva insignia", "it": "Nuovo badge", "pt": "Novo selo", "zh": "新徽章",
        "uk": "Новий значок",
    },
    "c_failed": {
        "ru": "Не отправилось, открой приложение", "en": "Didn’t go through, open the app",
        "de": "Nicht gesendet, öffne die App", "fr": "Échec de l’envoi, ouvre l’appli",
        "es": "No se envió, abre la app", "it": "Non è partito, apri l’app",
        "pt": "Não foi enviado, abra o app", "zh": "未发送，请打开应用",
        "uk": "Не надіслалося, відкрий застосунок",
    },
    "c_hugged": {
        "ru": "Объятие отправлено", "en": "Hug sent", "de": "Umarmung gesendet",
        "fr": "Câlin envoyé", "es": "Abrazo enviado", "it": "Abbraccio inviato",
        "pt": "Abraço enviado", "zh": "已送出拥抱", "uk": "Обійми надіслано",
    },
}


def язык(код: str | None) -> str:
    """Код из профиля → язык текста. Пусто или незнакомо — русский."""
    код = (код or "").strip().lower()[:2]
    return код if код in ЯЗЫКИ else "ru"


def пуш(ключ: str, код: str | None = None, **подстановки: str) -> str:
    """Текст уведомления [ключ] на языке [код] с подстановками `{имя}`."""
    варианты = ТЕКСТЫ[ключ]
    текст = варианты.get(язык(код)) or варианты["ru"]
    for имя, значение in подстановки.items():
        текст = текст.replace("{" + имя + "}", значение)
    return текст
