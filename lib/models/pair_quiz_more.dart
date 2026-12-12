part of 'pair_quiz.dart';

// Три теста 12.12.2026 по просьбам людей: «как партнёры проживают стресс, как
// хотят получать поддержку: советом, просто рядом или оставить на время», «какой
// вид тактильности нравится», «как проявляется привязанность».
//
// Форма — как у «Как вы ссоритесь»: пять типов, пятнадцать пар. Первые десять
// пар — каждое сочетание типов по разу, ещё пять идут по кругу, поэтому каждый
// тип встречается ровно шесть раз. У пары четыре варианта текста.
//
// «Как вас поддержать» опирается на виды поддержки из исследований пар:
// эмоциональная (выслушать), советом, делом, присутствием — и на то, что часть
// людей в стрессе сначала уходит в себя. Вопрос один: что нужно МНЕ, когда
// тяжело. Как я сам себя веду, сюда не смешивается.
//
// Тексты без рода: «наедине с собой» вместо «одному», «партнёр» вместо «он».

typedef _PairSlot = (String, String, List<(Map<String, String>, Map<String, String>)>);

final Map<QuizKind, Map<String, String>> _moreTitles = {
  QuizKind.support: _m('Как вас поддержать', 'How to support you', 'Як вас підтримати'),
  QuizKind.touch: _m('Любимые прикосновения', 'Favorite touch', 'Улюблені дотики'),
  QuizKind.show: _m('Как вы проявляете любовь', 'How you show love', 'Як ви виявляєте любов'),
};

final Map<QuizKind, Map<String, String>> _moreIntros = {
  QuizKind.support: _m(
    'Пятнадцать пар. В каждой выберите, что вам нужнее от партнёра, когда вам тяжело: устали, расстроены, всё валится из рук. Отвечайте, как есть, а не как правильно.',
    'Fifteen pairs. In each, pick what you need more from your partner when things are hard: you’re tired, upset, everything’s falling apart. Answer as things are, not as they should be.',
    'П’ятнадцять пар. У кожній оберіть, що вам потрібніше від партнера, коли вам важко: втомилися, засмучені, усе валиться з рук. Відповідайте як є, а не як правильно.',
  ),
  QuizKind.touch: _m(
    'Пятнадцать пар. В каждой выберите прикосновение, которое вам приятнее. Партнёр узнает, как вас порадовать, а вы узнаете то же о партнёре.',
    'Fifteen pairs. In each, pick the touch you like more. Your partner learns how to make you happy, and you learn the same about them.',
    'П’ятнадцять пар. У кожній оберіть дотик, який вам приємніший. Партнер дізнається, як вас порадувати, а ви дізнаєтеся те саме про партнера.',
  ),
  QuizKind.show: _m(
    'Пятнадцать пар. В каждой выберите, что вы чаще делаете сами, когда любите. Речь не о том, что приятно получать, а о том, как вы отдаёте.',
    'Fifteen pairs. In each, pick what you do more often when you love someone. Not what you like to receive, but how you give.',
    'П’ятнадцять пар. У кожній оберіть, що ви частіше робите самі, коли кохаєте. Ідеться не про те, що приємно отримувати, а про те, як ви віддаєте.',
  ),
};

final Map<QuizKind, Map<String, String>> _moreHints = {
  QuizKind.support: _m('Что вам нужно, когда тяжело', 'What you need when things are hard', 'Що вам потрібно, коли важко'),
  QuizKind.touch: _m('Какие прикосновения вам приятнее', 'Which touch you like most', 'Які дотики вам приємніші'),
  QuizKind.show: _m('Как вы сами показываете любовь', 'How you yourself show love', 'Як ви самі показуєте любов'),
};

// ── Как вас поддержать ──────────────────────────────────────────────────────

final Map<String, String> _supportQ =
    _m('Что вам нужнее, когда тяжело?', 'What do you need more when things are hard?', 'Що вам потрібніше, коли важко?');

final List<_PairSlot> _supportSlots = [
  ('listen', 'advice', [
    (_m('Чтобы партнёр просто выслушал и не перебивал', 'For my partner to just listen and not interrupt', 'Щоб партнер просто вислухав і не перебивав'),
     _m('Чтобы партнёр помог разложить проблему по полочкам', 'For my partner to help me break the problem down', 'Щоб партнер допоміг розкласти проблему по поличках')),
    (_m('Услышать: «понимаю, тебе правда тяжело»', 'To hear: “I get it, this is really hard for you”', 'Почути: «розумію, тобі справді важко»'),
     _m('Услышать, как партнёр поступил бы на моём месте', 'To hear what my partner would do in my place', 'Почути, як партнер вчинив би на моєму місці')),
    (_m('Выговориться, даже если решения не будет', 'To vent, even if there’s no solution', 'Виговоритися, навіть якщо рішення не буде'),
     _m('Вместе составить план, что делать дальше', 'To make a plan together for what to do next', 'Разом скласти план, що робити далі')),
    (_m('Чтобы партнёр сначала спросил, что я чувствую', 'For my partner to first ask how I feel', 'Щоб партнер спершу спитав, що я відчуваю'),
     _m('Чтобы партнёр подсказал, с чего начать', 'For my partner to tell me where to start', 'Щоб партнер підказав, з чого почати')),
  ]),
  ('listen', 'help', [
    (_m('Рассказать партнёру всё, что накипело', 'To tell my partner everything that’s been building up', 'Розповісти партнерові все, що накипіло'),
     _m('Чтобы партнёр взял на себя часть моих дел', 'For my partner to take on some of my tasks', 'Щоб партнер узяв на себе частину моїх справ')),
    (_m('Чтобы партнёр задавал вопросы и правда слушал ответы', 'For my partner to ask questions and really listen to the answers', 'Щоб партнер ставив питання й справді слухав відповіді'),
     _m('Чтобы партнёр сам приготовил ужин и ни о чём не спрашивал', 'For my partner to make dinner without asking me anything', 'Щоб партнер сам приготував вечерю й ні про що не питав')),
    (_m('Долгий разговор, в котором меня понимают', 'A long talk where I feel understood', 'Довга розмова, у якій мене розуміють'),
     _m('Чтобы партнёр позвонил вместо меня туда, куда мне тяжело звонить', 'For my partner to make the call I can’t bring myself to make', 'Щоб партнер зателефонував замість мене туди, куди мені важко дзвонити')),
    (_m('Чтобы мои чувства не обесценивали словами «да ерунда»', 'For no one to brush off my feelings with “it’s nothing”', 'Щоб мої почуття не знецінювали словами «та дурниці»'),
     _m('Чтобы партнёр съездил по моим делам, пока я прихожу в себя', 'For my partner to run my errands while I recover', 'Щоб партнер з’їздив у моїх справах, поки я оговтуюся')),
  ]),
  ('listen', 'near', [
    (_m('Поговорить по душам', 'A heart-to-heart talk', 'Поговорити по душах'),
     _m('Чтобы партнёр молча обнял', 'For my partner to hug me without a word', 'Щоб партнер мовчки обійняв')),
    (_m('Чтобы партнёр выслушал меня по телефону, даже издалека', 'For my partner to hear me out on the phone, even from far away', 'Щоб партнер вислухав мене телефоном, навіть здалеку'),
     _m('Чтобы партнёр приехал и просто сидел рядом', 'For my partner to come over and just sit with me', 'Щоб партнер приїхав і просто сидів поруч')),
    (_m('Чтобы партнёр показал, что понял, о чём я', 'For my partner to show they understood what I meant', 'Щоб партнер показав, що зрозумів, про що я'),
     _m('Лежать вместе под пледом без разговоров', 'Lying together under a blanket without talking', 'Лежати разом під пледом без розмов')),
    (_m('Рассказать перед сном, что меня гложет', 'Telling my partner at bedtime what’s eating at me', 'Розповісти перед сном, що мене гризе'),
     _m('Заснуть, держась за руку партнёра', 'Falling asleep holding my partner’s hand', 'Заснути, тримаючись за руку партнера')),
  ]),
  ('listen', 'space', [
    (_m('Выговориться сразу, пока всё кипит', 'Venting right away while it’s still boiling', 'Виговоритися одразу, поки все кипить'),
     _m('Сначала побыть наедине с собой и разобраться', 'First having time alone to sort myself out', 'Спершу побути наодинці з собою й розібратися')),
    (_m('Чтобы партнёр сам спросил, что случилось', 'For my partner to ask what happened', 'Щоб партнер сам спитав, що сталося'),
     _m('Чтобы партнёр не расспрашивал, пока я не начну разговор', 'For my partner not to ask until I bring it up', 'Щоб партнер не розпитував, поки я не почну розмову')),
    (_m('Обсудить всё вслух с партнёром', 'Talking it all through out loud with my partner', 'Обговорити все вголос із партнером'),
     _m('Посидеть в тишине в другой комнате', 'Sitting in silence in another room', 'Посидіти в тиші в іншій кімнаті')),
    (_m('Чтобы партнёр отложил дела и выслушал меня', 'For my partner to drop what they’re doing and listen', 'Щоб партнер відклав справи й вислухав мене'),
     _m('Чтобы партнёр отдал мне вечер наедине с собой и не обиделся', 'For my partner to give me an evening to myself without taking offense', 'Щоб партнер дав мені вечір наодинці з собою й не образився')),
  ]),
  ('advice', 'help', [
    (_m('Чтобы партнёр подсказал, что ответить начальнику', 'For my partner to suggest what to say to my boss', 'Щоб партнер підказав, що відповісти начальникові'),
     _m('Чтобы партнёр взял домашние дела на себя на эту неделю', 'For my partner to take over the housework this week', 'Щоб партнер узяв домашні справи на себе цього тижня')),
    (_m('Трезвый взгляд со стороны на мою проблему', 'A clear outside view of my problem', 'Тверезий погляд збоку на мою проблему'),
     _m('Помощь руками: съездить, купить, починить', 'Hands-on help: drive somewhere, buy something, fix it', 'Допомога руками: з’їздити, купити, полагодити')),
    (_m('Чтобы партнёр помог взвесить все за и против', 'For my partner to help me weigh the pros and cons', 'Щоб партнер допоміг зважити всі за і проти'),
     _m('Чтобы партнёр сам записал меня к врачу или в сервис', 'For my partner to book the doctor or the repair for me', 'Щоб партнер сам записав мене до лікаря чи в сервіс')),
    (_m('Список идей, что можно сделать', 'A list of ideas for what I could do', 'Список ідей, що можна зробити'),
     _m('Чтобы партнёр сделал за меня одно из моих дел', 'For my partner to do one of my tasks for me', 'Щоб партнер зробив за мене одну з моїх справ')),
  ]),
  ('advice', 'near', [
    (_m('Чтобы партнёр помог найти выход', 'For my partner to help me find a way out', 'Щоб партнер допоміг знайти вихід'),
     _m('Чтобы партнёр был рядом, даже если выхода нет', 'For my partner to be there even if there’s no way out', 'Щоб партнер був поруч, навіть якщо виходу немає')),
    (_m('Разговор о том, как всё исправить', 'A talk about how to fix it all', 'Розмова про те, як усе виправити'),
     _m('Объятие, после которого становится легче', 'A hug that makes it easier', 'Обійми, після яких стає легше')),
    (_m('Чтобы партнёр рассказал, как сам справлялся с похожим', 'For my partner to tell me how they handled something similar', 'Щоб партнер розповів, як сам упорувався з подібним'),
     _m('Чтобы партнёр сидел рядом, пока я разбираюсь со своим', 'For my partner to sit with me while I deal with my stuff', 'Щоб партнер сидів поруч, поки я розбираюся зі своїм')),
    (_m('Честное мнение партнёра, даже неприятное', 'My partner’s honest opinion, even if it stings', 'Чесна думка партнера, навіть неприємна'),
     _m('Тёплая рука на плече без лишних слов', 'A warm hand on my shoulder, no words needed', 'Тепла рука на плечі без зайвих слів')),
  ]),
  ('advice', 'space', [
    (_m('Сразу обсудить, что делать', 'Discussing what to do right away', 'Одразу обговорити, що робити'),
     _m('Сначала остыть наедине с собой, а решать потом', 'Cooling down alone first and deciding later', 'Спершу охолонути наодинці з собою, а вирішувати потім')),
    (_m('Чтобы партнёр подкинул идею, как выкрутиться', 'For my partner to toss me an idea for getting out of it', 'Щоб партнер підкинув ідею, як викрутитися'),
     _m('Чтобы меня на время оставили в покое', 'To be left in peace for a while', 'Щоб мене на якийсь час залишили в спокої')),
    (_m('Чтобы партнёр помог понять, что сейчас важнее', 'For my partner to help me see what matters most right now', 'Щоб партнер допоміг зрозуміти, що зараз важливіше'),
     _m('Прогуляться без людей, чтобы проветрить голову', 'A walk on my own to clear my head', 'Прогулятися без людей, щоб провітрити голову')),
    (_m('Чтобы партнёр подсказал, где я ошибаюсь', 'For my partner to point out where I’m going wrong', 'Щоб партнер підказав, де я помиляюся'),
     _m('Чтобы партнёр не трогал меня до утра', 'For my partner to leave me be until morning', 'Щоб партнер не чіпав мене до ранку')),
  ]),
  ('help', 'near', [
    (_m('Чтобы партнёр приготовил еду, когда у меня нет сил', 'For my partner to cook when I have no energy', 'Щоб партнер приготував їжу, коли в мене немає сил'),
     _m('Чтобы партнёр лёг рядом и обнял', 'For my partner to lie down next to me and hold me', 'Щоб партнер ліг поруч і обійняв')),
    (_m('Чтобы партнёр сам разобрался с бытом', 'For my partner to handle the chores', 'Щоб партнер сам розібрався з побутом'),
     _m('Чтобы партнёр не уходил и был в той же комнате', 'For my partner to stay in the same room', 'Щоб партнер не йшов і був у тій самій кімнаті')),
    (_m('Чтобы партнёр принёс лекарства и чай, когда я болею', 'For my partner to bring medicine and tea when I’m sick', 'Щоб партнер приніс ліки й чай, коли я хворію'),
     _m('Чтобы партнёр гладил меня по голове, когда я болею', 'For my partner to stroke my hair when I’m sick', 'Щоб партнер гладив мене по голові, коли я хворію')),
    (_m('Чтобы партнёр отвёз меня туда, куда надо', 'For my partner to drive me where I need to go', 'Щоб партнер відвіз мене туди, куди треба'),
     _m('Чтобы партнёр держал меня за руку в трудный момент', 'For my partner to hold my hand in a hard moment', 'Щоб партнер тримав мене за руку у важку хвилину')),
  ]),
  ('help', 'space', [
    (_m('Чтобы партнёр снял с меня хоть часть забот', 'For my partner to lift at least some of the load', 'Щоб партнер зняв із мене хоч частину турбот'),
     _m('Чтобы партнёр дал мне время наедине с собой', 'For my partner to give me time to myself', 'Щоб партнер дав мені час наодинці з собою')),
    (_m('Чтобы партнёр сделал то, что я откладываю', 'For my partner to do the thing I keep putting off', 'Щоб партнер зробив те, що я відкладаю'),
     _m('Чтобы партнёр не обижался, если я пару часов молчу', 'For my partner not to take it personally if I go quiet for a couple of hours', 'Щоб партнер не ображався, якщо я пару годин мовчу')),
    (_m('Чтобы партнёр сходил в магазин вместо меня', 'For my partner to do the shopping instead of me', 'Щоб партнер сходив у магазин замість мене'),
     _m('Чтобы партнёр ушёл погулять и оставил квартиру мне', 'For my partner to go out for a while and leave me the place', 'Щоб партнер пішов погуляти й залишив квартиру мені')),
    (_m('Чтобы партнёр помог делом, а не словами', 'For my partner to help with deeds, not words', 'Щоб партнер допоміг ділом, а не словами'),
     _m('Чтобы меня не трогали, пока я не приду поговорить', 'To be left alone until I come back on my own', 'Щоб мене не чіпали, поки я не прийду поговорити')),
  ]),
  ('near', 'space', [
    (_m('Чтобы партнёр был рядом, даже если я молчу', 'For my partner to be there even when I’m silent', 'Щоб партнер був поруч, навіть якщо я мовчу'),
     _m('Чтобы партнёр ушёл в другую комнату и дал мне тишину', 'For my partner to go to another room and give me quiet', 'Щоб партнер пішов в іншу кімнату й дав мені тишу')),
    (_m('Уснуть в обнимку после тяжёлого дня', 'Falling asleep in each other’s arms after a hard day', 'Заснути в обіймах після важкого дня'),
     _m('Лечь пораньше в тишине и выспаться', 'Going to bed early in silence and sleeping it off', 'Лягти раніше в тиші й виспатися')),
    (_m('Чтобы партнёр сел рядом и прижался', 'For my partner to sit close and lean into me', 'Щоб партнер сів поруч і пригорнувся'),
     _m('Чтобы партнёр написал «я рядом, если что» и не трогал', 'For my partner to text “I’m here if you need me” and leave it at that', 'Щоб партнер написав «я поруч, якщо що» і не чіпав')),
    (_m('Чтобы партнёр не отпускал меня', 'For my partner not to let go of me', 'Щоб партнер не відпускав мене'),
     _m('Чтобы партнёр отпустил меня побыть с собой', 'For my partner to let me be with myself', 'Щоб партнер відпустив мене побути з собою')),
  ]),
  ('listen', 'advice', [
    (_m('Чтобы партнёр кивал и не спешил с выводами', 'For my partner to nod along and not jump to conclusions', 'Щоб партнер кивав і не поспішав із висновками'),
     _m('Чтобы партнёр сказал, как поступил бы сам', 'For my partner to say what they would do', 'Щоб партнер сказав, як учинив би сам')),
    (_m('Чтобы партнёр был на моей стороне, а разбираться потом', 'For my partner to be on my side first and sort it out later', 'Щоб партнер був на моєму боці, а розбиратися потім'),
     _m('Чтобы партнёр помог понять, в чём я могу ошибаться', 'For my partner to help me see where I might be wrong', 'Щоб партнер допоміг зрозуміти, у чому я можу помилятися')),
    (_m('Услышать: «ты имеешь право так себя чувствовать»', 'To hear: “you have every right to feel this way”', 'Почути: «ти маєш право так почуватися»'),
     _m('Услышать один шаг, который можно сделать завтра', 'To hear one step I can take tomorrow', 'Почути один крок, який можна зробити завтра')),
    (_m('Чтобы партнёр помог назвать, что я чувствую', 'For my partner to help me name what I feel', 'Щоб партнер допоміг назвати, що я відчуваю'),
     _m('Чтобы партнёр нашёл, кто разбирается в моей проблеме', 'For my partner to find someone who knows about my problem', 'Щоб партнер знайшов, хто розуміється на моїй проблемі')),
  ]),
  ('advice', 'help', [
    (_m('Чтобы партнёр объяснил, как это решить', 'For my partner to explain how to solve it', 'Щоб партнер пояснив, як це розв’язати'),
     _m('Чтобы партнёр решил это вместо меня', 'For my partner to solve it for me', 'Щоб партнер розв’язав це замість мене')),
    (_m('Совет, как говорить с тем, кто меня обидел', 'Advice on how to talk to whoever hurt me', 'Порада, як говорити з тим, хто мене образив'),
     _m('Чтобы партнёр освободил мне вечер, взяв дела на себя', 'For my partner to free up my evening by taking over my tasks', 'Щоб партнер звільнив мені вечір, узявши справи на себе')),
    (_m('Чтобы партнёр подсказал слова для трудного разговора', 'For my partner to give me the words for a hard conversation', 'Щоб партнер підказав слова для важкої розмови'),
     _m('Чтобы партнёр навёл дома порядок, пока я в раздрае', 'For my partner to tidy up while I’m a mess', 'Щоб партнер навів удома лад, поки я в розпачі')),
    (_m('Чтобы партнёр помог посчитать, как выкрутиться с деньгами', 'For my partner to help me work out the money', 'Щоб партнер допоміг порахувати, як викрутитися з грошима'),
     _m('Чтобы партнёр оплатил что-то за меня в трудный месяц', 'For my partner to cover something for me in a tough month', 'Щоб партнер оплатив щось за мене у важкий місяць')),
  ]),
  ('help', 'near', [
    (_m('Чтобы партнёр заехал за мной, когда нет сил добираться', 'For my partner to pick me up when I can’t face the trip home', 'Щоб партнер заїхав по мене, коли немає сил добиратися'),
     _m('Чтобы дома меня ждали объятия', 'For a hug to be waiting for me at home', 'Щоб удома на мене чекали обійми')),
    (_m('Чтобы партнёр приготовил ванну или чай', 'For my partner to run me a bath or make tea', 'Щоб партнер приготував ванну чи чай'),
     _m('Чтобы партнёр посидел со мной, пока я не успокоюсь', 'For my partner to sit with me until I calm down', 'Щоб партнер посидів зі мною, поки я не заспокоюся')),
    (_m('Чтобы партнёр взял на себя звонки и переписку', 'For my partner to handle the calls and messages', 'Щоб партнер узяв на себе дзвінки й листування'),
     _m('Чтобы партнёр смотрел со мной сериал, прижавшись', 'For my partner to watch a show with me, snuggled up', 'Щоб партнер дивився зі мною серіал, пригорнувшись')),
    (_m('Чтобы партнёр заранее подумал, что мне понадобится', 'For my partner to think ahead about what I’ll need', 'Щоб партнер заздалегідь подумав, що мені знадобиться'),
     _m('Чтобы партнёр весь вечер был поблизости', 'For my partner to stay close by all evening', 'Щоб партнер увесь вечір був поблизу')),
  ]),
  ('near', 'space', [
    (_m('Чтобы меня обняли, едва я зайду домой', 'To be hugged the moment I walk in the door', 'Щоб мене обійняли, щойно я зайду додому'),
     _m('Полчаса тишины, когда я прихожу домой', 'Half an hour of quiet when I get home', 'Пів години тиші, коли я приходжу додому')),
    (_m('Поплакать на плече у партнёра', 'Crying on my partner’s shoulder', 'Поплакати на плечі в партнера'),
     _m('Поплакать без свидетелей', 'Crying with no one watching', 'Поплакати без свідків')),
    (_m('Чтобы партнёр не уходил по своим делам, когда мне плохо', 'For my partner not to head off to their own things when I feel bad', 'Щоб партнер не йшов у своїх справах, коли мені погано'),
     _m('Чтобы партнёр занялся своим и не ждал от меня разговора', 'For my partner to do their own thing and not expect me to talk', 'Щоб партнер зайнявся своїм і не чекав від мене розмови')),
    (_m('Чувствовать тепло партнёра рядом', 'Feeling my partner’s warmth next to me', 'Відчувати тепло партнера поруч'),
     _m('Чувствовать, что у меня есть свой угол', 'Feeling that I have a corner of my own', 'Відчувати, що в мене є свій куток')),
  ]),
  ('space', 'listen', [
    (_m('Сначала разобраться в себе, а рассказать потом', 'Working it out myself first and telling later', 'Спершу розібратися в собі, а розповісти потім'),
     _m('Рассказать сразу, пока всё свежо', 'Telling right away while it’s fresh', 'Розповісти одразу, поки все свіже')),
    (_m('Чтобы партнёр не лез с вопросами в первый вечер', 'For my partner not to press with questions the first evening', 'Щоб партнер не ліз із питаннями першого вечора'),
     _m('Чтобы партнёр не дал мне закрыться и расспросил', 'For my partner not to let me shut down and to ask', 'Щоб партнер не дав мені закритися й розпитав')),
    (_m('Записать мысли для себя, а не проговаривать', 'Writing my thoughts down for myself instead of saying them', 'Записати думки для себе, а не проговорювати'),
     _m('Проговорить всё вслух, чтобы понять себя', 'Saying it all out loud to understand myself', 'Проговорити все вголос, щоб зрозуміти себе')),
    (_m('Чтобы партнёр понял, что моё молчание не про него', 'For my partner to understand my silence isn’t about them', 'Щоб партнер зрозумів, що моє мовчання не про нього'),
     _m('Чтобы партнёр понял, что мне просто надо выговориться', 'For my partner to understand I just need to vent', 'Щоб партнер зрозумів, що мені просто треба виговоритися')),
  ]),
];

final Map<String, (Map<String, String>, Map<String, String>)> _supportTypes = {
  'listen': (_m('Выслушать', 'Listen', 'Вислухати'), _m(
    'Когда тяжело, вам нужно выговориться и чтобы вас услышали. Советы в этот момент звучат как «ты не так переживаешь». Сначала понимание, решения потом.',
    'When things are hard, you need to vent and be heard. Advice at that moment sounds like “you’re upset the wrong way.” Understanding first, solutions later.',
    'Коли важко, вам треба виговоритися і щоб вас почули. Поради в цю мить звучать як «ти не так переживаєш». Спершу розуміння, рішення потім.')),
  'advice': (_m('Совет', 'Advice', 'Порада'), _m(
    'Тяжесть отпускает, когда появляется план. Вам помогает трезвый взгляд со стороны и подсказка, с чего начать. Сочувствие без дела оставляет вас наедине с задачей.',
    'The weight lifts once there’s a plan. A clear outside view and a hint where to start help you most. Sympathy without action leaves you alone with the problem.',
    'Тягар відпускає, коли з’являється план. Вам допомагає тверезий погляд збоку й підказка, з чого почати. Співчуття без діла залишає вас наодинці із задачею.')),
  'help': (_m('Помощь делом', 'Practical help', 'Допомога ділом'), _m(
    'Вам легче, когда с плеч снимают часть забот: ужин, звонок, поездку. Забота для вас видна в делах, а не в разговорах.',
    'It gets easier when someone takes things off your plate: dinner, a call, an errand. To you, care shows in deeds, not in talk.',
    'Вам легше, коли з плечей знімають частину турбот: вечерю, дзвінок, поїздку. Турботу ви бачите у справах, а не в розмовах.')),
  'near': (_m('Рядом', 'Close by', 'Поруч'), _m(
    'Вам нужен человек рядом: обнять, посидеть вместе, не отпускать. Слова не обязательны, важно не оставаться в одиночестве.',
    'You need someone close: a hug, sitting together, not letting go. Words are optional; what matters is not being alone.',
    'Вам потрібна людина поруч: обійняти, посидіти разом, не відпускати. Слова не обов’язкові, важливо не лишатися на самоті.')),
  'space': (_m('Время наедине', 'Time alone', 'Час наодинці'), _m(
    'В трудный момент вам нужно побыть наедине с собой и разобраться. Это не обида и не холод: вы вернётесь, когда наберётесь сил.',
    'In a hard moment you need time alone to sort things out. It isn’t a grudge or coldness: you’ll come back once you’ve recharged.',
    'У важку хвилину вам треба побути наодинці з собою й розібратися. Це не образа й не холод: ви повернетеся, коли наберетеся сил.')),
};

/// Что делать партнёру, когда тяжело человеку с этим типом.
final Map<String, Map<String, String>> _supportDo = {
  'listen': _m('выслушать до конца и спросить: «тебе нужен совет или просто выговориться?»',
      'listen all the way through and ask: “do you want advice or just to vent?”',
      'вислухати до кінця й спитати: «тобі потрібна порада чи просто виговоритися?»'),
  'advice': _m('помочь разложить всё по полочкам и предложить первый шаг', 'help sort it all out and suggest a first step',
      'допомогти розкласти все по поличках і запропонувати перший крок'),
  'help': _m('взять на себя пару дел, не дожидаясь просьбы', 'take a couple of tasks off their plate without waiting to be asked',
      'узяти на себе кілька справ, не чекаючи прохання'),
  'near': _m('быть рядом и обнять, даже если сказать нечего', 'stay close and hug, even if there’s nothing to say',
      'бути поруч і обійняти, навіть якщо нема що сказати'),
  'space': _m('дать время наедине и сказать: «я рядом, когда захочешь поговорить»', 'give time alone and say: “I’m here whenever you want to talk”',
      'дати час наодинці й сказати: «я поруч, коли захочеш поговорити»'),
};

/// Чего не делать, когда тяжело человеку с этим типом.
final Map<String, Map<String, String>> _supportDont = {
  'listen': _m('сразу давать советы', 'jump straight to advice', 'одразу давати поради'),
  'advice': _m('ограничиваться словами «всё будет хорошо»', 'stop at “it’ll be fine”', 'обмежуватися словами «усе буде добре»'),
  'help': _m('обещать помочь и откладывать', 'promise to help and then put it off', 'обіцяти допомогти й відкладати'),
  'near': _m('уходить в свои дела и в телефон', 'disappear into your own stuff and your phone', 'іти у свої справи й у телефон'),
  'space': _m('расспрашивать и обижаться на молчание', 'press with questions or take the silence personally',
      'розпитувати й ображатися на мовчання'),
};

// ── Любимые прикосновения ───────────────────────────────────────────────────

final Map<String, String> _touchQ = _m('Что вам приятнее?', 'Which do you like more?', 'Що вам приємніше?');

final List<_PairSlot> _touchSlots = [
  ('hug', 'hands', [
    (_m('Крепкое объятие при встрече', 'A tight hug when we meet', 'Міцні обійми при зустрічі'),
     _m('Идти по улице, держась за руки', 'Walking down the street holding hands', 'Іти вулицею, тримаючись за руки')),
    (_m('Объятие сзади, когда я у плиты', 'A hug from behind while I’m at the stove', 'Обійми ззаду, коли я біля плити'),
     _m('Переплести пальцы с пальцами партнёра', 'Lacing my fingers with my partner’s', 'Переплести пальці з пальцями партнера')),
    (_m('Обняться на прощание у двери', 'Hugging goodbye at the door', 'Обійнятися на прощання біля дверей'),
     _m('Держаться за руки в кино', 'Holding hands at the movies', 'Триматися за руки в кіно')),
    (_m('Долгое объятие без повода', 'A long hug for no reason', 'Довгі обійми без приводу'),
     _m('Рука партнёра в моей под столом в гостях', 'My partner’s hand in mine under the table at a party', 'Рука партнера в моїй під столом у гостях')),
  ]),
  ('hug', 'cuddle', [
    (_m('Объятие посреди дня, на минутку', 'A quick hug in the middle of the day', 'Обійми посеред дня, на хвилинку'),
     _m('Полежать в обнимку утром, никуда не спеша', 'Cuddling in the morning with nowhere to be', 'Полежати в обіймах уранці, нікуди не поспішаючи')),
    (_m('Обняться при встрече на вокзале', 'Hugging when we meet at the station', 'Обійнятися при зустрічі на вокзалі'),
     _m('Заснуть, прижавшись друг к другу', 'Falling asleep pressed close together', 'Заснути, пригорнувшись одне до одного')),
    (_m('Объятие при друзьях, не стесняясь', 'A hug in front of friends, no shyness', 'Обійми при друзях, не соромлячись'),
     _m('Смотреть фильм, положив голову на плечо партнёру', 'Watching a movie with my head on my partner’s shoulder', 'Дивитися фільм, поклавши голову партнерові на плече')),
    (_m('Обняться после ссоры', 'Hugging after a fight', 'Обійнятися після сварки'),
     _m('Валяться на диване, переплетясь ногами', 'Lounging on the couch with our legs tangled', 'Валятися на дивані, переплівшись ногами')),
  ]),
  ('hug', 'stroke', [
    (_m('Когда грустно, крепкое объятие', 'When I’m sad, a tight hug', 'Коли сумно, міцні обійми'),
     _m('Когда грустно, ладонь, которая гладит по спине', 'When I’m sad, a hand stroking my back', 'Коли сумно, долоня, що гладить по спині')),
    (_m('Объятие, в котором можно спрятаться', 'A hug I can hide in', 'Обійми, у яких можна сховатися'),
     _m('Массаж плеч после долгого дня', 'A shoulder rub after a long day', 'Масаж плечей після довгого дня')),
    (_m('Обнять друг друга, едва проснувшись', 'Hugging each other as soon as we wake up', 'Обійняти одне одного, щойно прокинувшись'),
     _m('Чтобы партнёр перебирал мои волосы', 'My partner running their fingers through my hair', 'Щоб партнер перебирав моє волосся')),
    (_m('Обняться с разбега', 'A running hug', 'Обійнятися з розбігу'),
     _m('Лёгкие поглаживания по руке, пока мы разговариваем', 'Light strokes on my arm while we talk', 'Легкі погладжування по руці, поки ми розмовляємо')),
  ]),
  ('hug', 'kiss', [
    (_m('Объятие вместо «привет»', 'A hug instead of “hi”', 'Обійми замість «привіт»'),
     _m('Поцелуй вместо «привет»', 'A kiss instead of “hi”', 'Поцілунок замість «привіт»')),
    (_m('Обняться перед сном', 'Hugging before sleep', 'Обійнятися перед сном'),
     _m('Поцелуй перед сном', 'A kiss before sleep', 'Поцілунок перед сном')),
    (_m('Обняться, когда партнёр уходит из дома', 'Hugging when my partner heads out', 'Обійнятися, коли партнер іде з дому'),
     _m('Поцелуй в щёку на прощание', 'A kiss on the cheek goodbye', 'Поцілунок у щоку на прощання')),
    (_m('Крепкие объятия от радости', 'A big hug out of joy', 'Міцні обійми від радості'),
     _m('Поцелуй в лоб, когда грустно', 'A kiss on the forehead when I’m sad', 'Поцілунок у лоб, коли сумно')),
  ]),
  ('hands', 'cuddle', [
    (_m('Держаться за руки в дороге', 'Holding hands on the road', 'Триматися за руки в дорозі'),
     _m('Обниматься под одеялом в выходной', 'Cuddling under the covers on a day off', 'Обійматися під ковдрою у вихідний')),
    (_m('Коснуться руки партнёра и не отпускать', 'Touching my partner’s hand and not letting go', 'Торкнутися руки партнера й не відпускати'),
     _m('Лежать, положив голову партнёру на грудь', 'Lying with my head on my partner’s chest', 'Лежати, поклавши голову партнерові на груди')),
    (_m('Держать руку партнёра, когда страшно', 'Holding my partner’s hand when I’m scared', 'Тримати руку партнера, коли страшно'),
     _m('Прижаться к партнёру, когда холодно', 'Snuggling up to my partner when it’s cold', 'Пригорнутися до партнера, коли холодно')),
    (_m('Рука в руке на прогулке', 'Hand in hand on a walk', 'Рука в руці на прогулянці'),
     _m('Устроиться вдвоём в одном кресле', 'Squeezing into one armchair together', 'Умоститися вдвох в одному кріслі')),
  ]),
  ('hands', 'stroke', [
    (_m('Держаться за руки за столом в кафе', 'Holding hands across the table at a café', 'Триматися за руки за столиком у кав’ярні'),
     _m('Чтобы партнёр гладил меня по голове', 'My partner stroking my hair', 'Щоб партнер гладив мене по голові')),
    (_m('Пройтись по парку, держась за руки', 'A stroll through the park holding hands', 'Пройтися парком, тримаючись за руки'),
     _m('Массаж ступней, пока смотрим кино', 'A foot rub while we watch a movie', 'Масаж ступнів, поки дивимося кіно')),
    (_m('Взять партнёра за руку среди незнакомых людей', 'Taking my partner’s hand among strangers', 'Узяти партнера за руку серед незнайомих людей'),
     _m('Чтобы партнёр рисовал пальцем узоры у меня на спине', 'My partner drawing patterns on my back with a finger', 'Щоб партнер малював пальцем візерунки в мене на спині')),
    (_m('Сжать руку партнёра в важный момент', 'Squeezing my partner’s hand at a big moment', 'Стиснути руку партнера у важливу мить'),
     _m('Чтобы партнёр гладил меня по щеке', 'My partner stroking my cheek', 'Щоб партнер гладив мене по щоці')),
  ]),
  ('hands', 'kiss', [
    (_m('Взяться за руки, переходя дорогу', 'Holding hands crossing the street', 'Узятися за руки, переходячи дорогу'),
     _m('Короткий поцелуй мимоходом', 'A quick kiss in passing', 'Короткий поцілунок мимохідь')),
    (_m('Держаться за руки в самолёте при взлёте', 'Holding hands as the plane takes off', 'Триматися за руки в літаку під час зльоту'),
     _m('Поцелуй в макушку', 'A kiss on the top of my head', 'Поцілунок у маківку')),
    (_m('Рука партнёра на моём колене в машине', 'My partner’s hand on my knee in the car', 'Рука партнера на моєму коліні в машині'),
     _m('Поцелуй в ладонь', 'A kiss on my palm', 'Поцілунок у долоню')),
    (_m('Держаться за руки, пока говорим о важном', 'Holding hands while we talk about something serious', 'Триматися за руки, поки говоримо про важливе'),
     _m('Поцелуй, когда помирились', 'A kiss after making up', 'Поцілунок, коли помирилися')),
  ]),
  ('cuddle', 'stroke', [
    (_m('Лежать рядом и слушать, как партнёр дышит', 'Lying close and listening to my partner breathe', 'Лежати поруч і слухати, як партнер дихає'),
     _m('Чтобы партнёр размял мне плечи', 'My partner kneading my shoulders', 'Щоб партнер розім’яв мені плечі')),
    (_m('Засыпать в обнимку', 'Falling asleep in each other’s arms', 'Засинати в обіймах'),
     _m('Засыпать, пока партнёр гладит меня по волосам', 'Falling asleep while my partner strokes my hair', 'Засинати, поки партнер гладить мене по волоссю')),
    (_m('Сидеть, прижавшись, у окна', 'Sitting snuggled up by the window', 'Сидіти, пригорнувшись, біля вікна'),
     _m('Чтобы партнёр почесал мне спину', 'My partner scratching my back', 'Щоб партнер почухав мені спину')),
    (_m('Утро в постели в обнимку', 'A morning in bed, cuddling', 'Ранок у ліжку в обіймах'),
     _m('Просыпаться оттого, что партнёр гладит мою руку', 'Waking up to my partner stroking my arm', 'Прокидатися від того, що партнер гладить мою руку')),
  ]),
  ('cuddle', 'kiss', [
    (_m('Обниматься на диване весь вечер', 'Cuddling on the couch all evening', 'Обійматися на дивані весь вечір'),
     _m('Много коротких поцелуев за вечер', 'Lots of little kisses through the evening', 'Багато коротких поцілунків за вечір')),
    (_m('Лежать, уткнувшись партнёру в плечо', 'Lying with my face buried in my partner’s shoulder', 'Лежати, уткнувшись партнерові в плече'),
     _m('Поцелуй в нос', 'A kiss on the nose', 'Поцілунок у ніс')),
    (_m('Прижиматься друг к другу на холоде', 'Huddling together in the cold', 'Тулитися одне до одного на холоді'),
     _m('Поцелуй на морозе', 'A kiss in the frost', 'Поцілунок на морозі')),
    (_m('Тихо лежать вместе после тяжёлого дня', 'Lying quietly together after a hard day', 'Тихо лежати разом після важкого дня'),
     _m('Поцелуй, когда партнёр возвращается домой', 'A kiss when my partner comes home', 'Поцілунок, коли партнер повертається додому')),
  ]),
  ('stroke', 'kiss', [
    (_m('Чтобы партнёр гладил меня по спине', 'My partner stroking my back', 'Щоб партнер гладив мене по спині'),
     _m('Чтобы партнёр целовал меня в висок', 'My partner kissing my temple', 'Щоб партнер цілував мене в скроню')),
    (_m('Массаж рук после работы', 'A hand massage after work', 'Масаж рук після роботи'),
     _m('Поцелуй в щёку без повода', 'A kiss on the cheek for no reason', 'Поцілунок у щоку без приводу')),
    (_m('Чтобы партнёр заправил мне прядь за ухо', 'My partner tucking a strand of hair behind my ear', 'Щоб партнер заправив мені пасмо за вухо'),
     _m('Поцелуй в плечо', 'A kiss on the shoulder', 'Поцілунок у плече')),
    (_m('Лёгкие касания пальцами по лицу', 'Light fingertip touches on my face', 'Легкі дотики пальцями до обличчя'),
     _m('Поцелуй, когда я его не жду', 'A kiss when I don’t expect it', 'Поцілунок, коли я його не чекаю')),
  ]),
  ('hug', 'hands', [
    (_m('Обнять партнёра со спины на прогулке', 'Hugging my partner from behind on a walk', 'Обійняти партнера зі спини на прогулянці'),
     _m('Держать партнёра за мизинец', 'Holding my partner’s little finger', 'Тримати партнера за мізинець')),
    (_m('Обняться после долгой разлуки', 'Hugging after a long time apart', 'Обійнятися після довгої розлуки'),
     _m('Не отпускать руку партнёра после долгой разлуки', 'Not letting go of my partner’s hand after a long time apart', 'Не відпускати руку партнера після довгої розлуки')),
    (_m('Объятие, когда партнёр видит, что мне плохо', 'A hug when my partner sees I’m not okay', 'Обійми, коли партнер бачить, що мені погано'),
     _m('Чтобы партнёр молча взял меня за руку, когда мне плохо', 'My partner quietly taking my hand when I’m not okay', 'Щоб партнер мовчки взяв мене за руку, коли мені погано')),
    (_m('Обнимашки по утрам на кухне', 'Morning hugs in the kitchen', 'Обіймашки зранку на кухні'),
     _m('Держаться за руки во сне', 'Holding hands while we sleep', 'Триматися за руки уві сні')),
  ]),
  ('hands', 'cuddle', [
    (_m('Держаться за руки на людях', 'Holding hands in public', 'Триматися за руки на людях'),
     _m('Обниматься дома, где никто не видит', 'Cuddling at home where no one can see', 'Обійматися вдома, де ніхто не бачить')),
    (_m('Положить ладонь на руку партнёра во время разговора', 'Resting my hand on my partner’s arm while they talk', 'Покласти долоню на руку партнера під час розмови'),
     _m('Положить голову партнёру на колени', 'Resting my head in my partner’s lap', 'Покласти голову партнерові на коліна')),
    (_m('Идти под руку', 'Walking arm in arm', 'Іти під руку'),
     _m('Сидеть в обнимку на лавочке', 'Sitting wrapped up together on a bench', 'Сидіти в обіймах на лавці')),
    (_m('Держать партнёра за руку в очереди к врачу', 'Holding my partner’s hand in the doctor’s waiting room', 'Тримати партнера за руку в черзі до лікаря'),
     _m('Лежать в обнимку, когда болею', 'Cuddling when I’m sick', 'Лежати в обіймах, коли хворію')),
  ]),
  ('cuddle', 'stroke', [
    (_m('Свернуться клубочком рядом с партнёром', 'Curling up next to my partner', 'Згорнутися клубочком поруч із партнером'),
     _m('Чтобы партнёр размял мне шею', 'My partner rubbing my neck', 'Щоб партнер розім’яв мені шию')),
    (_m('Прижиматься к партнёру во сне', 'Pressing close to my partner in my sleep', 'Притискатися до партнера уві сні'),
     _m('Чтобы партнёр гладил меня, пока я не усну', 'My partner stroking me until I fall asleep', 'Щоб партнер гладив мене, поки я не засну')),
    (_m('Обниматься под одним пледом', 'Cuddling under one blanket', 'Обійматися під одним пледом'),
     _m('Чтобы партнёр расчёсывал мне волосы', 'My partner brushing my hair', 'Щоб партнер розчісував мені волосся')),
    (_m('Чтобы партнёр обнимал меня всю ночь', 'My partner holding me all night', 'Щоб партнер обіймав мене всю ніч'),
     _m('Чтобы партнёр водил большим пальцем по моей руке', 'My partner running their thumb over my hand', 'Щоб партнер водив великим пальцем по моїй руці')),
  ]),
  ('stroke', 'kiss', [
    (_m('Массаж головы', 'A head massage', 'Масаж голови'),
     _m('Поцелуй при встрече', 'A kiss when we meet', 'Поцілунок при зустрічі')),
    (_m('Чтобы партнёр гладил мне спину в конце тяжёлого дня', 'My partner stroking my back at the end of a hard day', 'Щоб партнер гладив мені спину наприкінці важкого дня'),
     _m('Поцелуй в лоб в конце тяжёлого дня', 'A kiss on the forehead at the end of a hard day', 'Поцілунок у лоб наприкінці важкого дня')),
    (_m('Поглаживание по колену в дороге', 'A stroke on my knee on the road', 'Погладжування по коліну в дорозі'),
     _m('Поцелуй на светофоре', 'A kiss at a red light', 'Поцілунок на світлофорі')),
    (_m('Чтобы партнёр трогал мои волосы', 'My partner playing with my hair', 'Щоб партнер торкався мого волосся'),
     _m('Поцелуй в руку', 'A kiss on my hand', 'Поцілунок у руку')),
  ]),
  ('kiss', 'hug', [
    (_m('Поцелуй на ночь', 'A goodnight kiss', 'Поцілунок на ніч'),
     _m('Объятие на ночь', 'A goodnight hug', 'Обійми на ніч')),
    (_m('Поцелуй, когда партнёр гордится мной', 'A kiss when my partner is proud of me', 'Поцілунок, коли партнер пишається мною'),
     _m('Объятие, когда партнёр гордится мной', 'A hug when my partner is proud of me', 'Обійми, коли партнер пишається мною')),
    (_m('Утренний поцелуй ещё до будильника', 'A morning kiss before the alarm goes off', 'Ранковий поцілунок ще до будильника'),
     _m('Утреннее объятие ещё до будильника', 'A morning hug before the alarm goes off', 'Ранкові обійми ще до будильника')),
    (_m('Поцелуй при всех', 'A kiss in front of everyone', 'Поцілунок при всіх'),
     _m('Объятие при всех', 'A hug in front of everyone', 'Обійми при всіх')),
  ]),
];

final Map<String, (Map<String, String>, Map<String, String>)> _touchTypes = {
  'hug': (_m('Объятия', 'Hugs', 'Обійми'), _m(
    'Ваше главное прикосновение — объятие: при встрече, на прощание, просто так. В нём вы чувствуете, что вас ждали и держат.',
    'Your favorite touch is a hug: hello, goodbye, or just because. In it you feel held and missed.',
    'Ваш головний дотик — обійми: при зустрічі, на прощання, просто так. У них ви відчуваєте, що на вас чекали й тримають.')),
  'hands': (_m('За руку', 'Hand in hand', 'За руку'), _m(
    'Вам дороги касания на ходу: рука в руке, ладонь на колене, плечо к плечу. Маленький знак «я здесь» посреди обычного дня.',
    'You treasure touch on the go: hand in hand, a palm on your knee, shoulder to shoulder. A small “I’m here” in the middle of an ordinary day.',
    'Вам дорогі дотики мимохідь: рука в руці, долоня на коліні, плече до плеча. Маленький знак «я тут» посеред звичайного дня.')),
  'cuddle': (_m('В обнимку', 'Cuddling', 'В обіймах'), _m(
    'Вам нужно долгое тепло: лежать рядом, засыпать вместе, сидеть, прижавшись. Чем дольше, тем спокойнее.',
    'You need long, slow warmth: lying close, falling asleep together, sitting snuggled up. The longer, the calmer you feel.',
    'Вам потрібне довге тепло: лежати поруч, засинати разом, сидіти, пригорнувшись. Що довше, то спокійніше.')),
  'stroke': (_m('Поглаживания', 'Gentle strokes', 'Погладжування'), _m(
    'Вас успокаивают руки партнёра: погладить по голове, по спине, размять плечи. Так забота чувствуется кожей.',
    'Your partner’s hands calm you: stroking your hair or back, rubbing your shoulders. That’s how you feel care on your skin.',
    'Вас заспокоюють руки партнера: погладити по голові, по спині, розім’яти плечі. Так турбота відчувається шкірою.')),
  'kiss': (_m('Поцелуи', 'Kisses', 'Поцілунки'), _m(
    'Вам приятны поцелуи: в щёку, в лоб, мимоходом и перед сном. Короткий поцелуй для вас как «люблю» без слов.',
    'You love kisses: on the cheek, on the forehead, in passing and before sleep. A quick kiss is an “I love you” without words.',
    'Вам приємні поцілунки: у щоку, у лоб, мимохідь і перед сном. Короткий поцілунок для вас як «кохаю» без слів.')),
};

/// Что порадует человека с этим типом — для общего итога, после «если».
final Map<String, Map<String, String>> _touchTip = {
  'hug': _m('обнимать при каждой встрече и на прощание', 'you hug at every hello and goodbye', 'обіймати при кожній зустрічі й на прощання'),
  'hands': _m('брать за руку на улице и касаться мимоходом', 'you take their hand outside and touch in passing', 'брати за руку на вулиці й торкатися мимохідь'),
  'cuddle': _m('оставлять время просто полежать в обнимку', 'you keep time just to lie and cuddle', 'залишати час просто полежати в обіймах'),
  'stroke': _m('гладить по голове и спине, разминать плечи', 'you stroke their hair and back and rub their shoulders', 'гладити по голові й спині, розминати плечі'),
  'kiss': _m('целовать чаще, даже мимоходом', 'you kiss more often, even in passing', 'цілувати частіше, навіть мимохідь'),
};

// ── Как вы проявляете любовь ────────────────────────────────────────────────

final Map<String, String> _showQ =
    _m('Что вы чаще делаете, когда любите?', 'What do you do more often when you love someone?', 'Що ви частіше робите, коли кохаєте?');

final List<_PairSlot> _showSlots = [
  ('words', 'time', [
    (_m('Пишу тёплое сообщение посреди дня', 'I send a warm message in the middle of the day', 'Пишу тепле повідомлення посеред дня'),
     _m('Освобождаю вечер, чтобы провести его вместе', 'I clear my evening to spend it together', 'Звільняю вечір, щоб провести його разом')),
    (_m('Говорю, за что люблю партнёра', 'I tell my partner what I love about them', 'Кажу, за що кохаю партнера'),
     _m('Зову партнёра погулять вдвоём', 'I ask my partner out for a walk, just us', 'Кличу партнера погуляти вдвох')),
    (_m('Хвалю партнёра при других', 'I praise my partner in front of others', 'Хвалю партнера при інших'),
     _m('Откладываю телефон, когда партнёр рядом', 'I put my phone away when my partner is around', 'Відкладаю телефон, коли партнер поруч')),
    (_m('Оставляю записки', 'I leave notes', 'Залишаю записки'),
     _m('Придумываю, куда нам сходить вдвоём', 'I plan places for the two of us to go', 'Вигадую, куди нам сходити вдвох')),
  ]),
  ('words', 'gifts', [
    (_m('Говорю «я тобой горжусь»', 'I say “I’m proud of you”', 'Кажу «я тобою пишаюся»'),
     _m('Покупаю мелочь, которая напомнила о партнёре', 'I buy a little thing that reminded me of my partner', 'Купую дрібничку, яка нагадала про партнера')),
    (_m('Пишу длинные поздравления', 'I write long birthday and holiday messages', 'Пишу довгі привітання'),
     _m('Долго выбираю подарок к празднику', 'I take ages choosing a holiday gift', 'Довго обираю подарунок до свята')),
    (_m('Подписываю общие фото нежными словами', 'I caption our photos with tender words', 'Підписую спільні фото ніжними словами'),
     _m('Привожу сувениры из поездок', 'I bring back souvenirs from trips', 'Привожу сувеніри з поїздок')),
    (_m('Благодарю за мелочи', 'I say thanks for little things', 'Дякую за дрібниці'),
     _m('Приношу любимую сладость партнёра без повода', 'I bring my partner’s favorite treat for no reason', 'Приношу улюблені солодощі партнера без приводу')),
  ]),
  ('words', 'acts', [
    (_m('Говорю «люблю» раньше партнёра', 'I’m the first to say “I love you”', 'Кажу «кохаю» раніше за партнера'),
     _m('Делаю дело, которое партнёр не любит', 'I do the chore my partner hates', 'Роблю справу, яку партнер не любить')),
    (_m('Подбадриваю перед важным днём', 'I cheer my partner on before a big day', 'Підбадьорюю перед важливим днем'),
     _m('Собираю партнёру еду с собой перед важным днём', 'I pack my partner food before a big day', 'Збираю партнерові їжу з собою перед важливим днем')),
    (_m('Делаю комплименты', 'I give compliments', 'Роблю компліменти'),
     _m('Чиню то, что сломалось', 'I fix what’s broken', 'Лагоджу те, що зламалося')),
    (_m('Пишу, как скучаю', 'I write how much I miss my partner', 'Пишу, як сумую'),
     _m('Встречаю партнёра с работы или с поезда', 'I meet my partner after work or off the train', 'Зустрічаю партнера з роботи чи з потяга')),
  ]),
  ('words', 'touch', [
    (_m('Называю партнёра ласковыми прозвищами', 'I call my partner sweet nicknames', 'Називаю партнера ласкавими прізвиськами'),
     _m('Обнимаю без повода', 'I hug for no reason', 'Обіймаю без приводу')),
    (_m('Желаю спокойной ночи нежными словами', 'I say goodnight with tender words', 'Бажаю на добраніч ніжними словами'),
     _m('Глажу партнёра по голове перед сном', 'I stroke my partner’s hair before sleep', 'Гладжу партнера по голові перед сном')),
    (_m('Говорю вслух, как мне хорошо с партнёром', 'I say out loud how good I feel with my partner', 'Кажу вголос, як мені добре з партнером'),
     _m('Беру партнёра за руку на улице', 'I take my partner’s hand outside', 'Беру партнера за руку на вулиці')),
    (_m('Успокаиваю словами, когда партнёру тяжело', 'I comfort my partner with words when things are hard', 'Заспокоюю словами, коли партнерові важко'),
     _m('Обнимаю, когда партнёру тяжело', 'I hug my partner when things are hard', 'Обіймаю, коли партнерові важко')),
  ]),
  ('time', 'gifts', [
    (_m('Устраиваю вечер только для нас', 'I set up an evening just for us', 'Влаштовую вечір тільки для нас'),
     _m('Дарю цветы просто так', 'I give flowers just because', 'Дарую квіти просто так')),
    (_m('Еду к партнёру, даже если далеко', 'I travel to my partner, even if it’s far', 'Їду до партнера, навіть якщо далеко'),
     _m('Отправляю посылку, когда мы далеко', 'I send a package when we’re apart', 'Надсилаю посилку, коли ми далеко')),
    (_m('Смотрю с партнёром то, что нравится партнёру', 'I watch what my partner likes with them', 'Дивлюся з партнером те, що до вподоби партнерові'),
     _m('Дарю то, о чём партнёр однажды обмолвился', 'I give something my partner once mentioned in passing', 'Дарую те, про що партнер колись обмовився')),
    (_m('Провожу выходной вдвоём, без друзей', 'I spend a day off with just the two of us', 'Проводжу вихідний удвох, без друзів'),
     _m('Покупаю билеты туда, куда партнёр мечтал попасть', 'I buy tickets to a place my partner dreamed of', 'Купую квитки туди, куди партнер мріяв потрапити')),
  ]),
  ('time', 'acts', [
    (_m('Слушаю рассказ о дне партнёра от начала до конца', 'I listen to the whole story of my partner’s day', 'Слухаю розповідь про день партнера від початку до кінця'),
     _m('Готовлю ужин к приходу партнёра', 'I have dinner ready when my partner gets home', 'Готую вечерю до приходу партнера')),
    (_m('Иду с партнёром даже туда, где мне скучно', 'I go with my partner even where I’m bored', 'Іду з партнером навіть туди, де мені нудно'),
     _m('Беру на себя хлопоты, чтобы партнёр отдохнул', 'I take on the hassle so my partner can rest', 'Беру на себе клопоти, щоб партнер відпочив')),
    (_m('Звоню, чтобы просто поболтать', 'I call just to chat', 'Телефоную, щоб просто побалакати'),
     _m('Напоминаю о делах, которые партнёр забывает', 'I remind my partner of things they forget', 'Нагадую про справи, які партнер забуває')),
    (_m('Начинаю с партнёром общее хобби', 'I start a shared hobby with my partner', 'Починаю з партнером спільне хобі'),
     _m('Помогаю партнёру с работой или учёбой', 'I help my partner with work or studies', 'Допомагаю партнерові з роботою чи навчанням')),
  ]),
  ('time', 'touch', [
    (_m('Гуляю с партнёром без цели', 'I wander around with my partner', 'Гуляю з партнером без мети'),
     _m('Обнимаю партнёра сзади', 'I hug my partner from behind', 'Обіймаю партнера ззаду')),
    (_m('Провожу утро вместе, не спеша', 'I spend a slow morning together', 'Проводжу ранок разом, не поспішаючи'),
     _m('Целую на прощание', 'I kiss goodbye', 'Цілую на прощання')),
    (_m('Играю с партнёром в настольные игры', 'I play board games with my partner', 'Граю з партнером у настільні ігри'),
     _m('Держу партнёра за руку под столом', 'I hold my partner’s hand under the table', 'Тримаю партнера за руку під столом')),
    (_m('Остаюсь на связи весь день, когда мы порознь', 'I stay in touch all day when we’re apart', 'Лишаюся на зв’язку весь день, коли ми нарізно'),
     _m('Кладу голову партнёру на плечо', 'I rest my head on my partner’s shoulder', 'Кладу голову партнерові на плече')),
  ]),
  ('gifts', 'acts', [
    (_m('Покупаю нужное, о чём партнёр забыл', 'I buy what my partner needs but forgot about', 'Купую потрібне, про що партнер забув'),
     _m('Делаю за партнёра нудное дело', 'I do a boring task for my partner', 'Роблю за партнера нудну справу')),
    (_m('Делаю подарок своими руками', 'I make a gift with my own hands', 'Роблю подарунок своїми руками'),
     _m('Убираю дома без просьб', 'I clean up without being asked', 'Прибираю вдома без прохань')),
    (_m('Собираю коробку с мелочами, которые партнёр любит', 'I put together a box of little things my partner loves', 'Збираю коробку з дрібничками, які партнер любить'),
     _m('Варю партнёру кофе по утрам', 'I make my partner coffee in the morning', 'Варю партнерові каву зранку')),
    (_m('Дарю открытки', 'I give cards', 'Дарую листівки'),
     _m('Беру на себя скучные бумаги', 'I take on the boring paperwork', 'Беру на себе нудні папери')),
  ]),
  ('gifts', 'touch', [
    (_m('Дарю мягкий плед или уютную мелочь', 'I give a soft blanket or something cozy', 'Дарую м’який плед чи затишну дрібничку'),
     _m('Обнимаю, пока партнёр не отпустит', 'I hug until my partner lets go', 'Обіймаю, поки партнер не відпустить')),
    (_m('Привожу партнёру угощение', 'I bring my partner a treat', 'Привожу партнерові частування'),
     _m('Делаю партнёру массаж', 'I give my partner a massage', 'Роблю партнерові масаж')),
    (_m('Запоминаю, что понравилось партнёру в магазине, и возвращаюсь за этим', 'I remember what my partner liked in a shop and go back for it', 'Запам’ятовую, що сподобалося партнерові в магазині, і повертаюся по це'),
     _m('Целую партнёра в лоб', 'I kiss my partner on the forehead', 'Цілую партнера в лоб')),
    (_m('Дарю украшения', 'I give jewelry', 'Дарую прикраси'),
     _m('Прижимаюсь к партнёру при каждой возможности', 'I snuggle up to my partner at every chance', 'Пригортаюся до партнера за кожної нагоди')),
  ]),
  ('acts', 'touch', [
    (_m('Слежу, чтобы партнёр поел', 'I make sure my partner has eaten', 'Стежу, щоб партнер поїв'),
     _m('Глажу партнёра по спине', 'I stroke my partner’s back', 'Гладжу партнера по спині')),
    (_m('Отвожу и забираю партнёра', 'I drive my partner there and back', 'Відвожу й забираю партнера'),
     _m('Обнимаю при встрече и на прощание', 'I hug hello and goodbye', 'Обіймаю при зустрічі й на прощання')),
    (_m('Ухаживаю, когда партнёр болеет', 'I take care of my partner when they’re sick', 'Доглядаю, коли партнер хворіє'),
     _m('Лежу рядом, когда партнёр болеет', 'I lie next to my partner when they’re sick', 'Лежу поруч, коли партнер хворіє')),
    (_m('Делаю так, чтобы у партнёра было меньше забот', 'I make sure my partner has less to worry about', 'Роблю так, щоб у партнера було менше турбот'),
     _m('Касаюсь партнёра, проходя мимо', 'I touch my partner as I walk past', 'Торкаюся партнера, проходячи повз')),
  ]),
  ('words', 'time', [
    (_m('Делаю комплименты внешности партнёра', 'I compliment how my partner looks', 'Роблю компліменти зовнішності партнера'),
     _m('Предлагаю вечер без телефонов', 'I suggest an evening without phones', 'Пропоную вечір без телефонів')),
    (_m('Пишу сообщения в течение дня', 'I text throughout the day', 'Пишу повідомлення впродовж дня'),
     _m('Обедаю с партнёром, когда получается', 'I have lunch with my partner when I can', 'Обідаю з партнером, коли виходить')),
    (_m('Признаюсь в чувствах в открытке', 'I confess my feelings in a card', 'Зізнаюся в почуттях у листівці'),
     _m('Устраиваю свидания, даже давно живя вместе', 'I plan dates even though we’ve lived together for ages', 'Влаштовую побачення, навіть давно живучи разом')),
    (_m('Говорю «спасибо, что ты есть»', 'I say “thank you for being you”', 'Кажу «дякую, що ти є»'),
     _m('Провожу важный для партнёра день рядом', 'I spend my partner’s important day by their side', 'Проводжу важливий для партнера день поруч')),
  ]),
  ('time', 'gifts', [
    (_m('Ухожу с работы пораньше ради партнёра', 'I leave work early for my partner', 'Іду з роботи раніше заради партнера'),
     _m('Заказываю партнёру любимую еду с доставкой', 'I order my partner’s favorite food delivered', 'Замовляю партнерові улюблену їжу з доставкою')),
    (_m('Еду с партнёром в поездку', 'I take a trip with my partner', 'Їду з партнером у подорож'),
     _m('Прячу маленький сюрприз в сумку партнёра', 'I hide a little surprise in my partner’s bag', 'Ховаю маленький сюрприз у сумку партнера')),
    (_m('Составляю партнёру компанию, пока партнёр занят своим', 'I keep my partner company while they do their stuff', 'Складаю партнерові компанію, поки партнер зайнятий своїм'),
     _m('Дарю книгу, которая напомнила о партнёре', 'I give a book that reminded me of my partner', 'Дарую книжку, яка нагадала про партнера')),
    (_m('Разговариваю с партнёром до ночи', 'I talk with my partner late into the night', 'Розмовляю з партнером до ночі')
     , _m('Дарю подарки к нашим маленьким датам', 'I give gifts on our little anniversaries', 'Дарую подарунки до наших маленьких дат')),
  ]),
  ('gifts', 'acts', [
    (_m('Откладываю деньги на подарок партнёру', 'I save up for a gift for my partner', 'Відкладаю гроші на подарунок партнерові'),
     _m('Отпрашиваюсь с работы, чтобы помочь партнёру', 'I take time off work to help my partner', 'Відпрошуюся з роботи, щоб допомогти партнерові')),
    (_m('Дарю впечатления: концерт, мастер-класс', 'I give experiences: a concert, a workshop', 'Дарую враження: концерт, майстер-клас'),
     _m('Собираю партнёру вещи в дорогу', 'I pack my partner’s bag for a trip', 'Збираю партнерові речі в дорогу')),
    (_m('Покупаю цветы в горшке, чтобы они долго радовали', 'I buy potted flowers so they last', 'Купую квіти в горщику, щоб довго тішили'),
     _m('Поливаю цветы и кормлю питомцев, когда партнёр в отъезде', 'I water the plants and feed the pets when my partner is away', 'Поливаю квіти й годую улюбленців, коли партнер у від’їзді')),
    (_m('Покупаю то, что партнёр давно хотел, но жалел денег', 'I buy what my partner long wanted but wouldn’t spend on', 'Купую те, що партнер давно хотів, але шкодував грошей'),
     _m('Решаю проблему партнёра, пока партнёр о ней не узнал', 'I solve my partner’s problem before they even hear about it', 'Розв’язую проблему партнера, поки партнер про неї не дізнався')),
  ]),
  ('acts', 'touch', [
    (_m('Готовлю завтрак в постель', 'I make breakfast in bed', 'Готую сніданок у ліжко'),
     _m('Бужу партнёра поцелуем', 'I wake my partner with a kiss', 'Буджу партнера поцілунком')),
    (_m('Привожу в порядок вещи партнёра', 'I put my partner’s things in order', 'Наводжу лад у речах партнера'),
     _m('Держу партнёра за руку, когда мы смотрим кино', 'I hold my partner’s hand during a movie', 'Тримаю партнера за руку, коли ми дивимося кіно')),
    (_m('Беру на себя тяжёлые сумки', 'I carry the heavy bags', 'Беру на себе важкі сумки'),
     _m('Обнимаю партнёра сзади, когда партнёр у плиты', 'I hug my partner from behind at the stove', 'Обіймаю партнера ззаду, коли партнер біля плити')),
    (_m('Чиню технику партнёра', 'I fix my partner’s gadgets', 'Лагоджу техніку партнера'),
     _m('Перебираю волосы партнёра', 'I run my fingers through my partner’s hair', 'Перебираю волосся партнера')),
  ]),
  ('touch', 'words', [
    (_m('Обнимаю вместо слов', 'I hug instead of talking', 'Обіймаю замість слів'),
     _m('Подбираю слова, чтобы сказать о чувствах', 'I find the words to say how I feel', 'Добираю слова, щоб сказати про почуття')),
    (_m('Касаюсь руки партнёра, когда мы спорим', 'I touch my partner’s hand when we argue', 'Торкаюся руки партнера, коли ми сперечаємося'),
     _m('Говорю «я на твоей стороне», когда трудно', 'I say “I’m on your side” when it’s hard', 'Кажу «я на твоєму боці», коли важко')),
    (_m('Целую партнёра в макушку', 'I kiss the top of my partner’s head', 'Цілую партнера в маківку'),
     _m('Пишу партнёру стихи или длинные письма', 'I write my partner poems or long letters', 'Пишу партнерові вірші чи довгі листи')),
    (_m('Прижимаюсь, когда сижу рядом', 'I lean in when I sit next to my partner', 'Пригортаюся, коли сиджу поруч'),
     _m('Говорю, что лучше партнёра у меня никого нет', 'I say there’s no one better for me than my partner', 'Кажу, що кращого за партнера в мене нікого немає')),
  ]),
];

final Map<String, (Map<String, String>, Map<String, String>)> _showTypes = {
  'words': (_m('Словами', 'With words', 'Словами'), _m(
    'Свою любовь вы говорите: признания, похвала, тёплые сообщения. Слова для вас — главный способ сказать партнёру, что он важен.',
    'You say your love out loud: confessions, praise, warm messages. Words are your main way to tell your partner they matter.',
    'Свою любов ви промовляєте: зізнання, похвала, теплі повідомлення. Слова для вас — головний спосіб сказати партнерові, що він важливий.')),
  'time': (_m('Временем', 'With time', 'Часом'), _m(
    'Вы показываете любовь вниманием: освобождаете вечер, слушаете, едете навстречу. Ваше время — ваш главный подарок.',
    'You show love with attention: clearing evenings, listening, showing up. Your time is your biggest gift.',
    'Ви показуєте любов увагою: звільняєте вечір, слухаєте, їдете назустріч. Ваш час — ваш головний подарунок.')),
  'gifts': (_m('Подарками', 'With gifts', 'Подарунками'), _m(
    'Вы любите приносить: мелочь без повода, вещь из поездки, то, о чём партнёр мечтал. Каждый подарок — знак, что вы думали о партнёре.',
    'You love bringing things: a small something for no reason, a find from a trip, what your partner dreamed of. Each gift says you were thinking of them.',
    'Ви любите приносити: дрібничку без приводу, річ із поїздки, те, про що партнер мріяв. Кожен подарунок — знак, що ви думали про партнера.')),
  'acts': (_m('Делами', 'With deeds', 'Справами'), _m(
    'Вы любите делами: приготовить, починить, встретить, снять заботы. Не всегда говорите о чувствах, зато всегда делаете.',
    'You love through deeds: cooking, fixing, picking up, taking worries off their plate. You don’t always talk about feelings, but you always act.',
    'Ви кохаєте справами: приготувати, полагодити, зустріти, зняти турботи. Не завжди говорите про почуття, зате завжди робите.')),
  'touch': (_m('Касаниями', 'With touch', 'Дотиками'), _m(
    'Ваша любовь в руках: обнять, взять за руку, прижаться. Касание говорит за вас больше, чем слова.',
    'Your love lives in your hands: a hug, holding hands, leaning in. A touch says more for you than words.',
    'Ваша любов у руках: обійняти, узяти за руку, пригорнутися. Дотик говорить за вас більше, ніж слова.')),
};

/// Как заметить любовь человека с этим типом — для общего итога.
final Map<String, Map<String, String>> _showSign = {
  'words': _m('тёплые слова и сообщения', 'warm words and messages', 'теплі слова й повідомлення'),
  'time': _m('время, которое партнёр выкраивает для вас', 'the time your partner carves out for you', 'час, який партнер викроює для вас'),
  'gifts': _m('мелочи, которые партнёр приносит', 'the little things your partner brings', 'дрібнички, які партнер приносить'),
  'acts': _m('дела, которые партнёр делает за вас', 'the things your partner does for you', 'справи, які партнер робить за вас'),
  'touch': _m('объятия и касания партнёра', 'your partner’s hugs and touches', 'обійми й дотики партнера'),
};

/// Способ в строке «вы показываете любовь …».
final Map<String, Map<String, String>> _showVia = {
  'words': _m('словами', 'with words', 'словами'),
  'time': _m('временем', 'with time', 'часом'),
  'gifts': _m('подарками', 'with gifts', 'подарунками'),
  'acts': _m('делами', 'with deeds', 'справами'),
  'touch': _m('касаниями', 'with touch', 'дотиками'),
};

// ── общее ───────────────────────────────────────────────────────────────────

/// Тесты из пар «что ближе»: вопрос и банк слотов.
final Map<QuizKind, (Map<String, String>, List<_PairSlot>)> _pairTests = {
  QuizKind.fight: (_fightQ, _fightSlots),
  QuizKind.support: (_supportQ, _supportSlots),
  QuizKind.touch: (_touchQ, _touchSlots),
  QuizKind.show: (_showQ, _showSlots),
};

(Map<String, String>, Map<String, String>)? _moreTypeEntry(QuizKind kind, String type) => switch (kind) {
      QuizKind.support => _supportTypes[type],
      QuizKind.touch => _touchTypes[type],
      QuizKind.show => _showTypes[type],
      _ => null,
    };

/// «Вместе» для трёх новых тестов. Главное — в разных типах: каждому сказано,
/// что нужно другому.
String _morePairText(QuizKind kind, String mine, String theirs, String lang) {
  String pick(String ru, String en, String uk) => _t(_m(ru, en, uk), lang);
  switch (kind) {
    case QuizKind.support:
      final doMine = _t(_supportDo[mine]!, lang), doTheirs = _t(_supportDo[theirs]!, lang);
      final dontTheirs = _t(_supportDont[theirs]!, lang);
      if (mine == theirs) {
        return pick('Когда тяжело, вам обоим нужно одно и то же. Друг другу лучше $doTheirs и не $dontTheirs.',
            'When things are hard, you both need the same thing. For each other, it’s best to $doTheirs and not $dontTheirs.',
            'Коли важко, вам обом потрібне одне й те саме. Одне одному краще $doTheirs і не $dontTheirs.');
      }
      return pick('Когда тяжело партнёру, лучше $doTheirs и не $dontTheirs. Когда тяжело вам, попросите партнёра $doMine.',
          'When your partner is struggling, it’s best to $doTheirs and not $dontTheirs. When you are, ask your partner to $doMine.',
          'Коли важко партнерові, краще $doTheirs і не $dontTheirs. Коли важко вам, попросіть партнера $doMine.');
    case QuizKind.touch:
      final a = quizTypeTitle(kind, mine, lang), b = quizTypeTitle(kind, theirs, lang);
      final tipMine = _t(_touchTip[mine]!, lang), tipTheirs = _t(_touchTip[theirs]!, lang);
      if (mine == theirs) {
        return pick('Вы оба больше всего любите «$a». Вам обоим хорошо, если $tipMine.',
            'You both love “$a” most. You’re both happy if $tipMine.',
            'Ви обоє найбільше любите «$a». Вам обом добре, якщо $tipMine.');
      }
      return pick('Вам ближе «$a», партнёру — «$b». Партнёру приятнее всего, если $tipTheirs, а вам — если $tipMine.',
          'You prefer “$a”, your partner “$b”. Your partner is happiest if $tipTheirs, and you are if $tipMine.',
          'Вам ближче «$a», партнерові — «$b». Партнерові найприємніше, якщо $tipTheirs, а вам — якщо $tipMine.');
    case QuizKind.show:
      final viaMine = _t(_showVia[mine]!, lang), viaTheirs = _t(_showVia[theirs]!, lang);
      final sign = _t(_showSign[theirs]!, lang);
      if (mine == theirs) {
        return pick('Вы оба показываете любовь $viaMine, поэтому легко понимаете друг друга. Замечайте и благодарите: $sign и есть «люблю».',
            'You both show love $viaMine, so you read each other easily. Notice it and say thanks: $sign are the “I love you”.',
            'Ви обоє показуєте любов $viaMine, тому легко розумієте одне одного. Помічайте й дякуйте: $sign і є «кохаю».');
      }
      return pick('Вы показываете любовь $viaMine, а партнёр — $viaTheirs. Замечайте: $sign и есть «люблю» партнёра, даже если вы ждёте другого.',
          'You show love $viaMine, your partner $viaTheirs. Notice it: $sign are your partner’s “I love you”, even if you expect something else.',
          'Ви показуєте любов $viaMine, а партнер — $viaTheirs. Помічайте: $sign і є «кохаю» партнера, навіть якщо ви чекаєте іншого.');
    default:
      return '';
  }
}
