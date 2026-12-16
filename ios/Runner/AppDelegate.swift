import AVFoundation
import CoreHaptics
import CoreLocation
#if canImport(DeclaredAgeRange)
// Фреймворк есть только с iOS 26, приложение — с 15: в проекте он подключён
// слабо (`-weak_framework DeclaredAgeRange` в OTHER_LDFLAGS цели Runner),
// иначе на старых iOS приложение не запустится вовсе.
import DeclaredAgeRange
#endif
import Flutter
import Photos
import UIKit
import UserNotifications
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Канал для копирования фото в контейнер App Group, чтобы расширение
  /// виджета (TogetherlyWidget) могло читать изображения. Файлы из обычного
  /// app-sandbox (getApplicationSupportDirectory) виджету недоступны.
  private var widgetMediaChannel: FlutterMethodChannel?

  /// Идентификатор App Group — совпадает с entitlements Runner и виджета.
  private static let appGroupId = "group.com.togetherly.love"

  /// Подкаталог внутри контейнера App Group, куда складываем медиа виджетов.
  private static let widgetMediaDir = "widget_media"

  /// Окно активной сцены.
  ///
  /// Приложение живёт на UIScene (`FlutterSceneDelegate` в Info.plist), поэтому
  /// окно принадлежит сцене, а делегат приложения о нём не знает. Плагины,
  /// которые ищут контроллер старым путём —
  /// `UIApplication.shared.delegate?.window??.rootViewController`, — получают
  /// nil. Так у нас молча не работала вся полноэкранная реклама Яндекса на
  /// iPhone: SDK отвечала «no view controller present» десятки раз в час, а
  /// показ ни разу не начинался. Отдаём таким плагинам окно сцены.
  private var activeSceneWindow: UIWindow? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let foreground = scenes.filter { $0.activationState == .foregroundActive }
    let candidates = foreground.isEmpty ? scenes : foreground
    return candidates.flatMap { $0.windows }.first { $0.isKeyWindow }
      ?? candidates.flatMap { $0.windows }.first
  }

  override var window: UIWindow? {
    get { super.window ?? activeSceneWindow }
    set { super.window = newValue }
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Без делегата iOS не показывает локальные уведомления, пока приложение
    // открыто: отвечать на willPresent некому, и баннер не рисуется. Плагин
    // flutter_local_notifications ставит делегата сам только на macOS, на iOS
    // это делается здесь (см. пример плагина, ios/Runner/AppDelegate.swift).
    //
    // Вместе с отсутствием APNs это давало «уведомления не приходят вообще»:
    // в фоне их нет, потому что сокет мёртв, а на переднем плане — из-за этой
    // строки.
    UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    // Режим покоя: система могла поднять приложение из-за выхода из круга —
    // менеджер с делегатом должен существовать до того, как она отдаст событие.
    LocationWake.shared.boot()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    setupWidgetMediaChannel(engineBridge.pluginRegistry)
    setupGalleryChannel(engineBridge.pluginRegistry)
    setupSoundClipChannel(engineBridge.pluginRegistry)
    setupApnsChannel(engineBridge.pluginRegistry)
    setupLocationAlwaysChannel(engineBridge.pluginRegistry)
    setupReelsInviteChannel(engineBridge.pluginRegistry)
    setupPushArrivedChannel(engineBridge.pluginRegistry)
    setupScreenAwakeChannel(engineBridge.pluginRegistry)
    setupAdCoverChannel(engineBridge.pluginRegistry)
    setupAgeSignalsChannel(engineBridge.pluginRegistry)
    setupFxHapticsChannel(engineBridge.pluginRegistry)
    setupTimeZoneChannel(engineBridge.pluginRegistry)
    setupChatFileChannel(engineBridge.pluginRegistry)
    // Уведомления «А»: категории кнопок и досылка ответов из шторки.
    NotifCoverBridge.setup(engineBridge.pluginRegistry)
  }

  // MARK: - Часовой пояс телефона

  /// Канал `love_app/time_zone`: имя пояса по городу (`Europe/Kyiv`). По нему
  /// сервер шлёт напоминания «Наших дат» в 9:00 по часам человека, и перевод
  /// часов не сдвигает их на час (TOG-61). Смещения `+03:00` для этого мало.
  private func setupTimeZoneChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyTimeZone")?
      .messenger()
    else { return }

    let channel = FlutterMethodChannel(
      name: "love_app/time_zone",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "name":
        result(TimeZone.current.identifier)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: - Возраст из App Store

  /// Канал `love_app/age_signals`, разбор ответа — `lib/services/age_signals.dart`.
  ///
  /// Закон Калифорнии AB 1043 с 01.01.2027 обязывает спрашивать возраст при
  /// запуске. Спрашиваем только там, где закон обязывает
  /// (`isEligibleForAgeFeatures`, iOS 26.2+): в остальном мире
  /// `requestAgeRange` показал бы окно «поделиться возрастом» всем подряд.
  /// Ответ: `{mandatory, status, lower, upper}`, при сбое `{error}`.
  ///
  /// Нужна возможность Declared Age Range у App ID (включена 26.11.2026) и
  /// `com.apple.developer.declared-age-range` в `Runner.entitlements`. Любую
  /// ошибку Apple Dart понимает как «не ответил» и оставляет прошлый ответ.
  private func setupAgeSignalsChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyAgeSignals")?
      .messenger()
    else { return }

    let channel = FlutterMethodChannel(
      name: "love_app/age_signals",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "check":
        Task { @MainActor in
          let answer = await self?.checkAgeRange() ?? ["error": "no_app"]
          result(answer)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  @MainActor
  private func checkAgeRange() async -> [String: Any] {
    #if canImport(DeclaredAgeRange)
    guard #available(iOS 26.2, *) else {
      return ["mandatory": false, "status": "not_asked"]
    }
    do {
      let eligible = try await AgeRangeService.shared.isEligibleForAgeFeatures
      guard eligible else {
        return ["mandatory": false, "status": "not_asked"]
      }
      guard let host = topController() else {
        return ["error": "no_controller"]
      }
      // Пороги — как группы Google: до 13, 13–15, 16–17, 18+. В зоне закона
      // система может поставить свои.
      let response = try await AgeRangeService.shared.requestAgeRange(
        ageGates: 13, 16, 18,
        in: host
      )
      switch response {
      case let .sharing(range):
        var answer: [String: Any] = ["mandatory": true, "status": "shared"]
        if let lower = range.lowerBound { answer["lower"] = lower }
        if let upper = range.upperBound { answer["upper"] = upper }
        return answer
      case .declinedSharing:
        return ["mandatory": true, "status": "not_shared"]
      @unknown default:
        return ["mandatory": true, "status": "not_shared"]
      }
    } catch {
      return ["error": String(describing: error)]
    }
    #else
    return ["mandatory": false, "status": "not_asked"]
    #endif
  }

  /// Верхний показанный контроллер: системное окно Apple встаёт поверх него.
  private func topController() -> UIViewController? {
    var top = activeSceneWindow?.rootViewController
    while let next = top?.presentedViewController {
      top = next
    }
    return top
  }

  // MARK: - Реклама поверх Flutter

  /// Канал `love_app/ad_cover` (TOG-37). Плагин Яндекса показывает ролик
  /// прозрачным контроллером `.overCurrentContext` поверх Flutter, а сам
  /// ролик SDK кладёт поверх него. Экран Flutter при этом не исчезает, и
  /// приложение не узнаёт, что его накрыли. Событие «закрыто» теряется, и
  /// сундук ждал до получаса. Dart (`AdCoverWatch`) видит конец ролика по
  /// стопке: `state` описывает её, `dismissLeftover` убирает пустой слой
  /// плагина, оставшийся после ролика: он держит касания.
  private func setupAdCoverChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyAdCover")?
      .messenger()
    else { return }

    let channel = FlutterMethodChannel(
      name: "love_app/ad_cover",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "state":
        result(self?.adCoverState() ?? ["depth": 0, "pluginTop": false, "topEmpty": true])
      case "dismissLeftover":
        result(self?.dismissAdLeftover() ?? false)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Контроллеры, показанные поверх Flutter, снизу вверх.
  private func presentedOverFlutter() -> [UIViewController] {
    var chain: [UIViewController] = []
    var current = activeSceneWindow?.rootViewController
    while let next = current?.presentedViewController {
      chain.append(next)
      current = next
    }
    return chain
  }

  /// Прозрачный контроллер плагина рекламы. Он раздаёт события ролика в Dart
  /// и потому сам служит `FlutterStreamHandler`.
  private static func isAdPluginController(_ controller: UIViewController) -> Bool {
    controller is FlutterStreamHandler
      || NSStringFromClass(type(of: controller)).hasPrefix("yandex_mobileads.")
  }

  /// Ничего внутри: ни показанного поверх, ни дочерних, ни видов.
  private static func isBare(_ controller: UIViewController) -> Bool {
    controller.presentedViewController == nil
      && controller.children.isEmpty
      && (!controller.isViewLoaded || controller.view.subviews.isEmpty)
  }

  private func adCoverState() -> [String: Any] {
    let chain = presentedOverFlutter()
    guard let top = chain.last else {
      return ["depth": 0, "pluginTop": false, "topEmpty": true]
    }
    return [
      "depth": chain.count,
      "pluginTop": Self.isAdPluginController(top),
      "topEmpty": Self.isBare(top),
    ]
  }

  /// Убирает только пустой контроллер плагина, который один висит над
  /// Flutter. Плагин сам убрал бы его по событию SDK, которого не было.
  private func dismissAdLeftover() -> Bool {
    let chain = presentedOverFlutter()
    guard chain.count == 1,
          let top = chain.first,
          Self.isAdPluginController(top),
          Self.isBare(top)
    else { return false }
    top.presentingViewController?.dismiss(animated: false)
    return true
  }

  // MARK: - Экран не гаснет, пока идёт видео

  /// Канал `love_app/screen_awake`. Смотреть фильм для системы — бездействие,
  /// и экран гаснет по своему таймеру (жалоба 12.10.2026). Кто и когда держит
  /// экран, решает Dart (`ScreenAwake`); здесь только выключатель.
  private func setupScreenAwakeChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyScreenAwake")?
      .messenger()
    else { return }

    let channel = FlutterMethodChannel(
      name: "love_app/screen_awake",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "set":
        let on = (call.arguments as? [String: Any])?["on"] as? Bool ?? false
        DispatchQueue.main.async {
          UIApplication.shared.isIdleTimerDisabled = on
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: - Зов в совместную ленту

  /// «Аня зовёт смотреть TikTok» (`pb_hooks/reels_invite.pb.js`) — из системы
  /// во Flutter, канал `love_app/reels_invite`. Касание по пушу на холодном
  /// старте приходит раньше, чем Dart начнёт слушать, — тогда зов лежит в
  /// `pendingReelsInvite`, и Dart забирает его вопросом `pending`. Пока Dart
  /// хоть раз не спросил, считаем, что он не слушает.
  private var reelsInviteChannel: FlutterMethodChannel?
  private var pendingReelsInvite: [String: String]?
  private var reelsDartListens = false

  private func setupReelsInviteChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyReelsInvite")?
      .messenger()
    else { return }
    let channel = FlutterMethodChannel(name: "love_app/reels_invite", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "pending" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.reelsDartListens = true
      result(self?.pendingReelsInvite)
      self?.pendingReelsInvite = nil
    }
    reelsInviteChannel = channel
  }

  private func reelsInvite(from info: [AnyHashable: Any]) -> [String: String]? {
    guard (info["kind"] as? String) == "reels" else { return nil }
    return [
      "kind": "reels",
      "feed": info["feed"] as? String ?? "",
      "group": info["group"] as? String ?? "",
      "name": info["name"] as? String ?? "",
    ]
  }

  // MARK: - Пуш при открытом приложении

  /// Пуш, пришедший при открытом приложении, — во Flutter, канал
  /// `love_app/push_arrived` (TOG-36). Сервер шлёт пуш только тем, кого не
  /// видит на связи: раз он пришёл, пока приложение на экране, сокет
  /// Centrifugo умер молча, и открытый чат ждёт его зря. Вид пуша (`chat`,
  /// `memory`, `mood`…) уходит в Dart (`PushArrivals`), тот сам решает, что
  /// догнать. Как показывать баннер, это не меняет.
  private var pushArrivedChannel: FlutterMethodChannel?

  private func setupPushArrivedChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyPushArrived")?
      .messenger()
    else { return }
    pushArrivedChannel = FlutterMethodChannel(
      name: "love_app/push_arrived", binaryMessenger: messenger)
  }

  private func pushArrived(_ info: [AnyHashable: Any]) {
    guard let kind = info["kind"] as? String, !kind.isEmpty else { return }
    pushArrivedChannel?.invokeMethod("arrived", arguments: kind)
  }

  /// Зов пришёл, пока приложение на экране: баннер не рисуем, спрашивает
  /// Dart листом. Пока Dart не слушает — обычный баннер.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    // Своё уведомление «А» (из сокета, `NotifCoverBridge.show`) — баннером:
    // плагины чужое уведомление не покажут.
    if let options = NotifCoverBridge.presentation(notification) {
      completionHandler(options)
      return
    }
    pushArrived(notification.request.content.userInfo)
    if let invite = reelsInvite(from: notification.request.content.userInfo) {
      if reelsDartListens, let channel = reelsInviteChannel {
        channel.invokeMethod("arrived", arguments: invite)
        completionHandler([])
      } else {
        completionHandler([.banner, .list, .sound])
      }
      return
    }
    super.userNotificationCenter(center, willPresent: notification, withCompletionHandler: completionHandler)
  }

  // MARK: - Разрешение «Всегда» для карты «Где мы»

  /// Менеджер живёт полем: запрос разрешения асинхронный, и у временного
  /// объекта система успевает отпустить владельца раньше, чем человек ответит,
  /// — диалог тогда не показывается вовсе.
  private var alwaysLocationManager: CLLocationManager?
  private var locationAlwaysChannel: FlutterMethodChannel?

  /// Просит «Разрешить всегда» отдельным каналом.
  ///
  /// `geolocator` этого не умеет: на iOS его `requestPermission` зовёт только
  /// `requestWhenInUseAuthorization` (ветка в `PermissionHandler.m`), а до
  /// `requestAlwaysAuthorization` из Dart дотянуться нечем. Без «Всегда» iOS
  /// отдаёт фоновую локацию, лишь пока процесс жив: человек убил приложение —
  /// и метка партнёра стоит до следующего открытия.
  ///
  /// Порядок обязателен: сперва система должна выдать «При использовании»,
  /// иначе Always-запрос молча ничего не покажет. Спрашивать имеет смысл один
  /// раз — повторный вызов при уже принятом решении диалога не даёт.
  private func setupLocationAlwaysChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyLocationAlways")?
      .messenger()
    else { return }

    let channel = FlutterMethodChannel(
      name: "love_app/location_always",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "status":
        result(self?.locationAlwaysStatus())
      // Режим покоя (12.12.2026): можно ли усыплять поток — будить его
      // будет система по выходу из круга, а это только с «Всегда».
      case "canWake":
        result(LocationWake.shared.canWake())
      case "armWake":
        let a = call.arguments as? [String: Any] ?? [:]
        let lat = (a["lat"] as? NSNumber)?.doubleValue ?? 0
        let lng = (a["lng"] as? NSNumber)?.doubleValue ?? 0
        let radius = (a["radius"] as? NSNumber)?.doubleValue ?? 150
        result(LocationWake.shared.arm(lat: lat, lng: lng, radius: radius))
      case "disarmWake":
        LocationWake.shared.disarm()
        result(true)
      case "request":
        guard let self else {
          result("unknown")
          return
        }
        let manager = self.alwaysLocationManager ?? CLLocationManager()
        self.alwaysLocationManager = manager
        // Запрос показывается только поверх «При использовании».
        guard manager.authorizationStatus == .authorizedWhenInUse else {
          result(self.locationAlwaysStatus())
          return
        }
        DispatchQueue.main.async {
          manager.requestAlwaysAuthorization()
        }
        result(self.locationAlwaysStatus())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    locationAlwaysChannel = channel
    FlutterEventChannel(name: "love_app/location_wake", binaryMessenger: messenger)
      .setStreamHandler(LocationWake.shared)
  }

  private func locationAlwaysStatus() -> String {
    let manager = alwaysLocationManager ?? CLLocationManager()
    alwaysLocationManager = manager
    switch manager.authorizationStatus {
    case .authorizedAlways: return "always"
    case .authorizedWhenInUse: return "whenInUse"
    case .denied, .restricted: return "denied"
    case .notDetermined: return "notDetermined"
    @unknown default: return "unknown"
    }
  }

  // MARK: - Токен APNs

  /// Канал токена устройства.
  ///
  /// Уведомления рисует приложение по своему сокету, а iOS выгружает процесс —
  /// вместе с ним умирает и сокет, поэтому с закрытым приложением человек не
  /// узнаёт ни о сообщении, ни о «скучаю». Единственный путь — пуш от Apple, а
  /// для него нужен токен устройства. Забираем его здесь и отдаём в Dart, тот
  /// кладёт в профиль (`users.apns_token`), откуда его берёт серверный хук.
  private var apnsChannel: FlutterMethodChannel?

  /// Токен может прийти раньше, чем Dart успеет попросить: держим последний.
  private var lastApnsToken: String?

  private func setupApnsChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyApns")?
      .messenger()
    else { return }

    let channel = FlutterMethodChannel(
      name: "love_app/apns",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "register":
        DispatchQueue.main.async {
          UIApplication.shared.registerForRemoteNotifications()
        }
        result(self?.lastApnsToken)
      case "token":
        result(self?.lastApnsToken)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    apnsChannel = channel
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
    lastApnsToken = hex
    apnsChannel?.invokeMethod("token", arguments: hex)
    super.application(
      application,
      didRegisterForRemoteNotificationsWithDeviceToken: deviceToken
    )
  }

  // MARK: - Тихий пуш: обновление виджетов на закрытом телефоне

  /// Движок фонового обновления. Держим ссылку, пока Dart работает: без неё
  /// ARC убьёт его на выходе из метода, и обновление не случится.
  private var backgroundEngine: FlutterEngine?

  /// Страховка на случай, если Dart не ответил: iOS ругается на невызванный
  /// completionHandler и в следующий раз даёт меньше времени.
  private var backgroundTimeout: DispatchWorkItem?

  /// Тихий пуш от сервера (`content-available`), которым мы будим приложение,
  /// когда партнёр поменял данные виджетов.
  ///
  /// У WidgetKit нет фонового обновления: пока приложение закрыто, фото и
  /// статус на рабочем столе застывают до следующего запуска (на Android то же
  /// место закрывает WorkManager). Поэтому здесь поднимается отдельный
  /// безголовый движок Flutter с точкой входа `widgetPushRefresh`: он тянет
  /// свежие данные из PocketBase, перекладывает их в контейнер App Group и
  /// сообщает «готово».
  override func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    let aps = userInfo["aps"] as? [String: Any]
    let silent = (aps?["content-available"] as? NSNumber)?.intValue == 1
    guard silent else {
      super.application(
        application,
        didReceiveRemoteNotification: userInfo,
        fetchCompletionHandler: completionHandler
      )
      return
    }

    // Приложение на переднем плане обновляет виджеты само, по своему сокету.
    if application.applicationState == .active {
      completionHandler(.noData)
      return
    }

    // Второй пуш, пока работает первый: молча пропускаем, иначе два движка
    // начнут писать в один контейнер.
    if backgroundEngine != nil {
      completionHandler(.noData)
      return
    }

    let engine = FlutterEngine(
      name: "togetherly-widget-refresh",
      project: nil,
      allowHeadlessExecution: true
    )
    guard engine.run(withEntrypoint: "widgetPushRefresh") else {
      completionHandler(.failed)
      return
    }
    GeneratedPluginRegistrant.register(with: engine)
    // Мост медиа виджетов нужен и здесь, а не только в основном движке.
    //
    // Без него `copyToAppGroup` в этом изоляте падает с MissingPluginException,
    // Dart эту ошибку глотает и пишет в ключ пустую строку — то есть каждый
    // тихий пуш «обнови виджеты» СТИРАЛ фото с рабочего стола. На iOS
    // приложение почти всегда выгружено, виджеты живут именно этими фоновыми
    // проходами, поэтому у человека фотографии в парном виджете не появлялись
    // вовсе, хотя в самом приложении и на Android у партнёра они были на месте
    // (связка Android — iOS, 17.08.2026).
    setupWidgetMediaChannel(engine)
    backgroundEngine = engine

    var finished = false
    let finish: (UIBackgroundFetchResult) -> Void = { [weak self] result in
      guard let self, !finished else { return }
      finished = true
      self.backgroundTimeout?.cancel()
      self.backgroundTimeout = nil
      self.backgroundEngine?.destroyContext()
      self.backgroundEngine = nil
      completionHandler(result)
    }

    let channel = FlutterMethodChannel(
      name: "love_app/widget_bg_refresh",
      binaryMessenger: engine.binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      result(nil)
      guard call.method == "done" else { return }
      let changed = (call.arguments as? Bool) ?? true
      DispatchQueue.main.async { finish(changed ? .newData : .noData) }
    }

    // Apple даёт около тридцати секунд; на двадцати пяти закрываемся сами.
    let timeout = DispatchWorkItem { finish(.noData) }
    backgroundTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: timeout)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    NSLog("APNs: устройство не зарегистрировалось — %@", error.localizedDescription)
    super.application(
      application,
      didFailToRegisterForRemoteNotificationsWithError: error
    )
  }

  // MARK: - Пуш о выходе Togetherly Wallet

  /// Касание по пушу «Togetherly Wallet вышел» (`pocketbase/wallet_release.py`)
  /// ведёт на страницу Wallet в App Store: чужое приложение по имени пакета на
  /// iPhone не запустить, а App Store сам покажет «Открыть», если Wallet уже
  /// стоит. Остальные пуши идут дальше как обычно — через плагины.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    // Уведомление «А»: нажатие открывает свой экран, кнопки ответа,
    // «обнять», «прочитано» и снежка телефон выполняет сам.
    if NotifCoverBridge.handle(response, completion: completionHandler) { return }
    let info = response.notification.request.content.userInfo
    if let invite = reelsInvite(from: info) {
      if reelsDartListens, let channel = reelsInviteChannel {
        channel.invokeMethod("opened", arguments: invite)
      } else {
        pendingReelsInvite = invite
      }
    }
    if (info["kind"] as? String) == "wallet",
       let raw = info["url"] as? String,
       let url = URL(string: raw) {
      DispatchQueue.main.async { UIApplication.shared.open(url) }
    }
    super.userNotificationCenter(
      center,
      didReceive: response,
      withCompletionHandler: completionHandler
    )
  }

  // MARK: - Мост медиа виджетов

  private func setupWidgetMediaChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyWidgetMedia")?
      .messenger()
    else { return }

    let channel = FlutterMethodChannel(
      name: "love_app/ios_widget_media",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "copyToAppGroup":
        let args = call.arguments as? [String: Any]
        let srcPath = args?["srcPath"] as? String ?? ""
        let name = args?["name"] as? String ?? ""
        result(self?.copyToAppGroup(srcPath: srcPath, name: name))
      case "clearAppGroupMedia":
        let prefix = (call.arguments as? [String: Any])?["prefix"] as? String ?? ""
        self?.clearAppGroupMedia(prefix: prefix)
        result(nil)
      // Стереть всё, что виджеты знают о прошлом человеке: и значения, и
      // картинки. Общий контейнер App Group живёт на устройстве, а не внутри
      // аккаунта, поэтому у человека с двумя аккаунтами виджет свежей пары
      // показывал фото из прежней (жалоба 14.08.2026).
      case "wipeWidgetData":
        self?.wipeWidgetData()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    widgetMediaChannel = channel
  }

  /// Полная очистка данных виджетов в App Group: значения и файлы.
  ///
  /// Ключи расширений пишет пакет home_widget в общий `UserDefaults`, а
  /// картинки лежат в каталоге `widget_media`. При смене аккаунта нужно убрать
  /// и то, и другое, иначе виджет рисует прежнюю пару. Таймлайны просим
  /// перечитать, чтобы на экране не осталось нарисованного кадра.
  private func wipeWidgetData() {
    if let defaults = UserDefaults(suiteName: AppDelegate.appGroupId) {
      for key in defaults.dictionaryRepresentation().keys {
        defaults.removeObject(forKey: key)
      }
      defaults.synchronize()
    }
    clearAppGroupMedia(prefix: "")
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
    }
  }

  /// Каталог `widget_media` внутри контейнера App Group (создаёт при отсутствии).
  private func widgetMediaDirectory() -> URL? {
    guard let container = FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: AppDelegate.appGroupId
    ) else { return nil }
    let dir = container.appendingPathComponent(AppDelegate.widgetMediaDir, isDirectory: true)
    if !FileManager.default.fileExists(atPath: dir.path) {
      try? FileManager.default.createDirectory(
        at: dir, withIntermediateDirectories: true
      )
    }
    return dir
  }

  /// Копирует файл `srcPath` в контейнер App Group под именем `<name>.jpg`.
  /// Возвращает абсолютный путь внутри контейнера (читается расширением виджета)
  /// или nil при ошибке.
  private func copyToAppGroup(srcPath: String, name: String) -> String? {
    guard !srcPath.isEmpty, !name.isEmpty,
          FileManager.default.fileExists(atPath: srcPath),
          let dir = widgetMediaDirectory()
    else { return nil }

    let safeName = name.replacingOccurrences(of: "/", with: "_")
    let dest = dir.appendingPathComponent("\(safeName).jpg")
    do {
      if FileManager.default.fileExists(atPath: dest.path) {
        try FileManager.default.removeItem(at: dest)
      }
      try FileManager.default.copyItem(atPath: srcPath, toPath: dest.path)
      return dest.path
    } catch {
      return nil
    }
  }

  /// Удаляет файлы медиа виджетов, чьи имена начинаются с `prefix`
  /// (пустой prefix — очищает весь каталог).
  private func clearAppGroupMedia(prefix: String) {
    guard let dir = widgetMediaDirectory() else { return }
    let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
    for file in files where prefix.isEmpty || file.hasPrefix(prefix) {
      try? FileManager.default.removeItem(at: dir.appendingPathComponent(file))
    }
  }
}

// MARK: - Сохранение медиа воспоминаний в «Фото»

/// Канал `love_app/gallery`: кадр ложится в альбом «Togetherly» с датой и
/// местом воспоминания.
///
/// Togetherly при загрузке срезает у снимков дату съёмки, и без неё 94 летних
/// кадра встали бы в «Фото» на день сохранения. PhotoKit позволяет задать
/// `creationDate` и `location` прямо при импорте — это надёжнее EXIF, который
/// «Фото» читает не у всех форматов.
extension AppDelegate {
  func setupGalleryChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyGallery")?
      .messenger()
    else { return }

    let channel = FlutterMethodChannel(
      name: "love_app/gallery",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "save":
        let args = call.arguments as? [String: Any] ?? [:]
        // Не на главном потоке: поиск альбома ждёт PhotoKit синхронно. Очередь
        // последовательная, иначе три кадра разом завели бы три альбома.
        GallerySaver.queue.async {
          GallerySaver.save(args) { uri, error in
            DispatchQueue.main.async {
              if let error = error {
                result(error)
              } else {
                result(uri)
              }
            }
          }
        }
      case "open":
        if let url = URL(string: "photos-redirect://") {
          UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
        result(nil)
      // Фоновая запись: Dart отдаёт файлы и забирает готовое, а качает
      // системная фоновая сессия — и в свёрнутом, и в выгруженном приложении.
      case "engineSubmit":
        BackgroundSaveEngine.shared.submit(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "engineStatus":
        BackgroundSaveEngine.shared.status { value in
          DispatchQueue.main.async { result(value) }
        }
      case "engineAck":
        let keys = (call.arguments as? [String: Any])?["keys"] as? [String] ?? []
        BackgroundSaveEngine.shared.ack(keys)
        result(nil)
      case "engineCancel":
        let keys = (call.arguments as? [String: Any])?["keys"] as? [String] ?? []
        BackgroundSaveEngine.shared.cancel(keys)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    // Сессия поднимается сразу: события загрузок, начатых до перезапуска,
    // приходят только живой сессии с тем же идентификатором.
    BackgroundSaveEngine.shared.reconnect()
  }

  /// Система будит приложение, когда фоновые загрузки кончились, пока оно
  /// было выгружено. Обработчик отдаём после того, как сессия разберёт события.
  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    if identifier == BackgroundSaveEngine.sessionId {
      BackgroundSaveEngine.shared.backgroundCompletion = completionHandler
      BackgroundSaveEngine.shared.reconnect()
      return
    }
    super.application(
      application,
      handleEventsForBackgroundURLSession: identifier,
      completionHandler: completionHandler
    )
  }
}

enum GallerySaver {
  static let queue = DispatchQueue(label: "com.togetherly.love.gallery", qos: .userInitiated)

  static func save(
    _ args: [String: Any],
    completion: @escaping (String?, FlutterError?) -> Void
  ) {
    guard let path = args["path"] as? String else {
      completion(nil, FlutterError(code: "SAVE_FAILED", message: "нет пути", details: nil))
      return
    }
    let kind = args["kind"] as? String ?? "photo"
    if kind == "audio" {
      // Звук «Фото» не принимает: на iPhone он уходит через «Поделиться».
      completion(nil, FlutterError(code: "UNSUPPORTED", message: "звук не для «Фото»", details: nil))
      return
    }
    let millis = (args["takenAt"] as? NSNumber)?.doubleValue
      ?? Date().timeIntervalSince1970 * 1000
    let latitude = (args["latitude"] as? NSNumber)?.doubleValue
    let longitude = (args["longitude"] as? NSNumber)?.doubleValue
    let album = args["album"] as? String ?? "Togetherly"
    let hidden = args["hidden"] as? Bool ?? false
    var name = args["name"] as? String ?? URL(fileURLWithPath: path).lastPathComponent

    var fileURL = URL(fileURLWithPath: path)
    var temp: URL?
    // WebP «Фото» принимает не везде, а четыре кадра из пяти в Togetherly —
    // WebP. Пережимаем в JPEG с запасом по качеству.
    if kind == "photo", fileURL.pathExtension.lowercased() == "webp",
       let image = UIImage(contentsOfFile: path),
       let data = image.jpegData(compressionQuality: 0.95) {
      let t = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString + ".jpg")
      if (try? data.write(to: t)) != nil {
        fileURL = t
        temp = t
        name = (name as NSString).deletingPathExtension + ".jpg"
      }
    }
    let cleanup = {
      if let t = temp { try? FileManager.default.removeItem(at: t) }
    }

    authorize { status in
      guard status == .authorized || status == .limited else {
        cleanup()
        completion(nil, FlutterError(code: "ACCESS_DENIED", message: "нет доступа к «Фото»", details: nil))
        return
      }
      // Альбом доступен только с полным доступом; при «Только добавлять»
      // кадр сохраняется без альбома — лучше так, чем никак.
      let collection = status == .authorized ? findOrCreateAlbum(album) : nil
      write(
        fileURL: fileURL, kind: kind, name: name, millis: millis,
        latitude: latitude, longitude: longitude, hidden: hidden,
        collection: collection
      ) { id, error in
        if id == nil, collection != nil {
          // Альбом не принял — сохраняем хотя бы в медиатеку.
          write(
            fileURL: fileURL, kind: kind, name: name, millis: millis,
            latitude: latitude, longitude: longitude, hidden: hidden,
            collection: nil
          ) { id2, error2 in
            cleanup()
            completion(id2, error2)
          }
          return
        }
        cleanup()
        completion(id, error)
      }
    }
  }

  private static func write(
    fileURL: URL, kind: String, name: String, millis: Double,
    latitude: Double?, longitude: Double?, hidden: Bool,
    collection: PHAssetCollection?,
    completion: @escaping (String?, FlutterError?) -> Void
  ) {
    var placeholder: PHObjectPlaceholder?
    PHPhotoLibrary.shared().performChanges({
      let request = PHAssetCreationRequest.forAsset()
      let options = PHAssetResourceCreationOptions()
      options.originalFilename = name
      request.addResource(with: kind == "video" ? .video : .photo, fileURL: fileURL, options: options)
      request.creationDate = Date(timeIntervalSince1970: millis / 1000)
      if let lat = latitude, let lng = longitude, !(lat == 0 && lng == 0) {
        request.location = CLLocation(latitude: lat, longitude: lng)
      }
      if hidden { request.isHidden = true }
      placeholder = request.placeholderForCreatedAsset
      if let collection = collection,
         let ph = placeholder,
         let albumRequest = PHAssetCollectionChangeRequest(for: collection) {
        albumRequest.addAssets([ph] as NSArray)
      }
    }) { ok, error in
      if ok {
        completion(placeholder?.localIdentifier ?? "", nil)
      } else {
        completion(nil, FlutterError(
          code: "SAVE_FAILED",
          message: error?.localizedDescription ?? "не сохранилось",
          details: nil
        ))
      }
    }
  }

  /// Полный доступ нужен альбому; без него просим «Только добавлять».
  private static func authorize(_ done: @escaping (PHAuthorizationStatus) -> Void) {
    let full = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    switch full {
    case .notDetermined:
      // Ответ приходит на чужом потоке — возвращаемся в свою очередь, иначе
      // три первых кадра разом завели бы три альбома.
      PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
        queue.async { done(status) }
      }
    case .authorized, .limited:
      done(full)
    default:
      let add = PHPhotoLibrary.authorizationStatus(for: .addOnly)
      if add == .notDetermined {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
          queue.async { done(status == .authorized ? .limited : status) }
        }
      } else {
        done(add == .authorized ? .limited : add)
      }
    }
  }

  private static func findOrCreateAlbum(_ title: String) -> PHAssetCollection? {
    let options = PHFetchOptions()
    options.predicate = NSPredicate(format: "title = %@", title)
    if let found = PHAssetCollection.fetchAssetCollections(
      with: .album, subtype: .any, options: options
    ).firstObject {
      return found
    }
    var localId: String?
    do {
      try PHPhotoLibrary.shared().performChangesAndWait {
        localId = PHAssetCollectionChangeRequest
          .creationRequestForAssetCollection(withTitle: title)
          .placeholderForCreatedAssetCollection.localIdentifier
      }
    } catch {
      return nil
    }
    guard let id = localId else { return nil }
    return PHAssetCollection.fetchAssetCollections(
      withLocalIdentifiers: [id], options: nil
    ).firstObject
  }
}

// MARK: - Фоновая запись в «Фото»

/// Очередь фоновой записи в «Фото» (19.09.2026) — живёт без Dart.
///
/// Файлы качает фоновая сессия `URLSession`: система продолжает загрузку,
/// когда приложение свёрнуто и даже выгружено, и будит его, когда всё готово.
/// Готовый файл сразу уходит в «Фото» через [GallerySaver] — с датой и местом
/// воспоминания, в альбом «Togetherly». Итоги лежат на диске, пока Dart их не
/// подтвердит; повторная постановка того же ключа ничего не удваивает.
/// Когда всё кончилось, а приложение не на экране, — уведомление «В галерее: 94».
final class BackgroundSaveEngine: NSObject, URLSessionDownloadDelegate {
  static let shared = BackgroundSaveEngine()
  static let sessionId = "com.togetherly.love.gallery-save"

  var backgroundCompletion: (() -> Void)?

  private let queue = DispatchQueue(label: "com.togetherly.love.gallery-engine")
  private var items: [String: [String: Any]] = [:]
  private var results: [[String: Any]] = []
  private var labels: [String: String] = [:]
  private var attempts: [String: Int] = [:]
  /// Файлы, которые прямо сейчас пишутся в «Фото» или качаются задачей этого
  /// процесса: повторный подъём очереди их не трогает, иначе кадр лёг бы дважды.
  private var active: Set<String> = []
  private var resumed = false
  private var savingNow: Set<String> = []
  private var batchDone = 0
  private var batchFailed = 0
  private var lastTitle = ""
  private var loaded = false

  lazy var session: URLSession = {
    let config = URLSessionConfiguration.background(withIdentifier: Self.sessionId)
    config.sessionSendsLaunchEvents = true
    config.isDiscretionary = false
    config.allowsCellularAccess = true
    return URLSession(configuration: config, delegate: self, delegateQueue: nil)
  }()

  private var stateURL: URL {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("gallery_save_engine.json")
  }

  func reconnect() {
    queue.async {
      self.load()
      // Сессию с нашим идентификатором надо создать при каждом запуске: иначе
      // система не отдаст события загрузок, начатых до перезапуска.
      let session = self.session
      guard !self.resumed else { return }
      self.resumed = true
      // Загрузки, потерянные вместе с процессом, ставим заново. Живые задачи
      // система помнит сама — их не трогаем.
      session.getAllTasks { tasks in
        let running = Set(tasks.compactMap { $0.taskDescription })
        self.queue.async {
          for (key, args) in self.items where !running.contains(key) && !self.active.contains(key) {
            if let path = args["path"] as? String {
              self.saveFile(key: key, path: path, args: args, deleteAfter: args["deleteAfter"] as? Bool ?? false)
            } else if let url = args["url"] as? String {
              self.startTask(key: key, url: url)
            }
          }
        }
      }
    }
  }

  func submit(_ args: [String: Any]) {
    queue.async {
      self.load()
      if let l = args["labels"] as? [String: String] { self.labels = l }
      guard let key = args["key"] as? String else { return }
      let known = self.items[key] != nil
        || self.results.contains { ($0["key"] as? String) == key }
      if known { return }
      self.items[key] = args
      if let title = args["title"] as? String, !title.isEmpty { self.lastTitle = title }
      self.persist()
      if let path = args["path"] as? String {
        self.saveFile(key: key, path: path, args: args, deleteAfter: args["deleteAfter"] as? Bool ?? false)
      } else if let url = args["url"] as? String {
        self.startTask(key: key, url: url)
      } else {
        self.record(key: key, code: "FAILED", uri: nil, error: "нет ни пути, ни ссылки")
      }
    }
  }

  /// Статус без ожидания на главном потоке. Прежний `queue.sync` держал главный
  /// поток, пока очередь пишет кадр в «Фото», а Dart спрашивает статус каждые
  /// 800 мс; с баннером рекламы (platform view) вместе с главным потоком
  /// вставал весь экран.
  func status(_ done: @escaping ([String: Any]) -> Void) {
    queue.async {
      self.load()
      done(["results": self.results, "pending": self.items.count])
    }
  }

  func ack(_ keys: [String]) {
    queue.async {
      self.results.removeAll { keys.contains(($0["key"] as? String) ?? "") }
      self.persist()
    }
  }

  /// Крестик в приложении: Dart уже знает, итогов не нужно.
  func cancel(_ keys: [String]) {
    queue.async {
      for k in keys {
        self.items.removeValue(forKey: k)
        self.attempts.removeValue(forKey: k)
      }
      self.persist()
      self.session.getAllTasks { tasks in
        for t in tasks where keys.contains(t.taskDescription ?? "") { t.cancel() }
      }
      if self.items.isEmpty { self.finishBatch() }
    }
  }

  /// Вызывать на [queue].
  private func startTask(key: String, url: String) {
    guard let u = URL(string: url) else {
      record(key: key, code: "FAILED", uri: nil, error: "плохая ссылка")
      return
    }
    active.insert(key)
    let task = session.downloadTask(with: u)
    task.taskDescription = key
    task.resume()
  }

  /// Вызывать на [queue].
  private func saveFile(key: String, path: String, args: [String: Any], deleteAfter: Bool) {
    active.insert(key)
    savingNow.insert(key)
    var dict = args
    dict["path"] = path
    GallerySaver.queue.async {
      GallerySaver.save(dict) { uri, error in
        if deleteAfter { try? FileManager.default.removeItem(atPath: path) }
        self.queue.async {
          if let error = error {
            self.record(key: key, code: error.code == "ACCESS_DENIED" ? "ACCESS_DENIED" : "FAILED",
                        uri: nil, error: error.message)
          } else {
            self.record(key: key, code: "OK", uri: uri, error: nil)
          }
        }
      }
    }
  }

  /// Вызывать на [queue].
  private func record(key: String, code: String, uri: String?, error: String?) {
    active.remove(key)
    savingNow.remove(key)
    guard items.removeValue(forKey: key) != nil else { return }
    attempts.removeValue(forKey: key)
    var r: [String: Any] = ["key": key, "code": code]
    if let uri = uri { r["uri"] = uri }
    if let error = error { r["error"] = error }
    results.append(r)
    if code == "OK" { batchDone += 1 } else { batchFailed += 1 }
    persist()
    if items.isEmpty { finishBatch() }
  }

  /// Вызывать на [queue].
  private func finishBatch() {
    let done = batchDone, failed = batchFailed, title = lastTitle
    batchDone = 0
    batchFailed = 0
    persist()
    guard done + failed > 0 else { return }
    let labels = self.labels
    DispatchQueue.main.async {
      // На экране итог показывает островок — уведомление только в фоне.
      guard UIApplication.shared.applicationState != .active else { return }
      let content = UNMutableNotificationContent()
      content.title = failed > 0
        ? (labels["failed"] ?? "Не сохранилось: {n}").replacingOccurrences(of: "{n}", with: "\(failed)")
        : (labels["done"] ?? "В галерее: {n}").replacingOccurrences(of: "{n}", with: "\(done)")
      content.body = title
      let request = UNNotificationRequest(
        identifier: "gallery-save-done", content: content, trigger: nil)
      UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
  }

  // MARK: URLSessionDownloadDelegate

  func urlSession(
    _ session: URLSession,
    downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    guard let key = downloadTask.taskDescription else { return }
    let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
    // Файл во временной папке живёт только до выхода из этого метода —
    // переносим сразу.
    var moved: URL?
    if code == 200 {
      let name = queue.sync { self.items[key]?["name"] as? String } ?? "file.bin"
      let ext = (name as NSString).pathExtension
      let dest = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString + (ext.isEmpty ? "" : "." + ext))
      if (try? FileManager.default.moveItem(at: location, to: dest)) != nil { moved = dest }
    }
    queue.async {
      // Файла уже ждать некому (сняли крестиком) или его пишет другая
      // загрузка того же ключа — лишнюю копию выбрасываем.
      guard let args = self.items[key], !(moved != nil && self.savingNow.contains(key)) else {
        if let m = moved { try? FileManager.default.removeItem(at: m) }
        return
      }
      if let m = moved {
        self.saveFile(key: key, path: m.path, args: args, deleteAfter: true)
      } else if (400..<500).contains(code) {
        self.record(key: key, code: "FAILED", uri: nil, error: "HTTP \(code)")
      } else {
        self.retry(key: key, error: "HTTP \(code)")
      }
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let error = error, let key = task.taskDescription else { return }
    // Отмену крестиком не повторяем: файл уже снят из [items], и [retry]
    // выйдет сам. Отмена системой (приложение смахнули из недавних) — повод
    // поставить загрузку снова.
    queue.async { self.retry(key: key, error: error.localizedDescription) }
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    DispatchQueue.main.async {
      self.backgroundCompletion?()
      self.backgroundCompletion = nil
    }
  }

  /// Вызывать на [queue]. Три попытки: мобильная сеть рвётся.
  private func retry(key: String, error: String) {
    active.remove(key)
    guard let args = items[key], let url = args["url"] as? String else { return }
    let n = (attempts[key] ?? 0) + 1
    attempts[key] = n
    if n >= 3 {
      record(key: key, code: "FAILED", uri: nil, error: error)
    } else {
      startTask(key: key, url: url)
    }
  }

  // MARK: Диск

  /// Вызывать на [queue].
  private func load() {
    if loaded { return }
    loaded = true
    guard let data = try? Data(contentsOf: stateURL),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return }
    items = obj["items"] as? [String: [String: Any]] ?? [:]
    results = obj["results"] as? [[String: Any]] ?? []
    labels = obj["labels"] as? [String: String] ?? [:]
    lastTitle = obj["lastTitle"] as? String ?? ""
    batchDone = obj["batchDone"] as? Int ?? 0
    batchFailed = obj["batchFailed"] as? Int ?? 0
  }

  /// Вызывать на [queue].
  private func persist() {
    let obj: [String: Any] = [
      "items": items, "results": results, "labels": labels, "lastTitle": lastTitle,
      "batchDone": batchDone, "batchFailed": batchFailed,
    ]
    guard JSONSerialization.isValidJSONObject(obj),
          let data = try? JSONSerialization.data(withJSONObject: obj)
    else { return }
    try? data.write(to: stateURL, options: .atomic)
  }
}

// MARK: - Кусок песни к воспоминанию и подарку «Песня»

/// Разбор идёт на своей последовательной очереди: песню на десять минут
/// AVFoundation разбирает секунду, главный поток ждать не должен.
private let soundClipQueue = DispatchQueue(label: "com.togetherly.love.sound-clip")

/// Канал `love_app/sound_clip`: проба песни, волна для рамки выбора и вырезка
/// куска в m4a. Сама работа — в `SoundClipCore` ниже, его же гоняет CI.
extension AppDelegate {
  func setupSoundClipChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlySoundClip")?
      .messenger()
    else { return }

    let channel = FlutterMethodChannel(name: "love_app/sound_clip", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      guard let path = args["path"] as? String, !path.isEmpty else {
        result(FlutterError(code: "failed", message: "нет пути к файлу", details: nil))
        return
      }
      let number: (String) -> Int = { key in (args[key] as? NSNumber)?.intValue ?? 0 }
      soundClipQueue.async {
        do {
          let value: Any
          switch call.method {
          case "probe":
            value = try SoundClipCore.probe(path)
          case "waveform":
            value = try SoundClipCore.waveform(path, buckets: number("buckets") > 0 ? number("buckets") : 72)
          case "clip":
            value = try SoundClipCore.clip(
              path,
              startMs: number("startMs"),
              endMs: number("endMs"),
              fadeMs: number("fadeMs"),
              outPath: args["outPath"] as? String ?? ""
            )
          default:
            DispatchQueue.main.async { result(FlutterMethodNotImplemented) }
            return
          }
          DispatchQueue.main.async { result(value) }
        } catch SoundClipFailure.unsupported(let text) {
          DispatchQueue.main.async { result(FlutterError(code: "unsupported", message: text, details: nil)) }
        } catch {
          DispatchQueue.main.async { result(FlutterError(code: "failed", message: "\(error)", details: nil)) }
        }
      }
    }
  }
}

// MARK: SoundClipCore begin
// Ядро без Flutter: прогон ios-sound-clip.yml вырезает его между метками и
// собирает консольной проверкой на macOS. Импорты стоят в начале файла.

enum SoundClipFailure: Error {
  case unsupported(String)
  case failed(String)
}

enum SoundClipCore {
  static func probe(_ path: String) throws -> [String: Any] {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard !asset.tracks(withMediaType: .audio).isEmpty else {
      throw SoundClipFailure.unsupported("в файле нет звука")
    }
    let seconds = CMTimeGetSeconds(asset.duration)
    var title = ""
    var artist = ""
    for item in asset.commonMetadata {
      if item.commonKey == .commonKeyTitle, let value = item.stringValue { title = value }
      if item.commonKey == .commonKeyArtist, let value = item.stringValue { artist = value }
    }
    return [
      "durationMs": Int((seconds.isFinite ? seconds : 0) * 1000),
      "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
      "artist": artist.trimmingCharacters(in: .whitespacesAndNewlines),
    ]
  }

  /// Волна всей песни, нормированная по самому громкому месту.
  static func waveform(_ path: String, buckets: Int) throws -> [Double] {
    let values = try envelope(URL(fileURLWithPath: path), buckets: max(8, min(400, buckets)))
    let peak = values.max() ?? 0
    return values.map { peak > 0 ? $0 / peak : 0 }
  }

  /// Кусок в m4a: экспорт AVFoundation с затуханием краёв через громкость.
  static func clip(_ path: String, startMs: Int, endMs: Int, fadeMs: Int, outPath: String) throws -> [String: Any] {
    guard endMs > startMs, !outPath.isEmpty else { throw SoundClipFailure.failed("пустой кусок") }
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    guard let track = asset.tracks(withMediaType: .audio).first else {
      throw SoundClipFailure.unsupported("в файле нет звука")
    }
    guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
      throw SoundClipFailure.unsupported("файл не перекодировать")
    }
    let out = URL(fileURLWithPath: outPath)
    try? FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: out)

    let start = CMTime(value: CMTimeValue(startMs), timescale: 1000)
    var end = CMTime(value: CMTimeValue(endMs), timescale: 1000)
    if CMTimeCompare(end, asset.duration) > 0 { end = asset.duration }
    guard CMTimeCompare(end, start) > 0 else { throw SoundClipFailure.failed("кусок за концом песни") }
    let lengthMs = Int(CMTimeGetSeconds(CMTimeSubtract(end, start)) * 1000)
    let fade = CMTime(value: CMTimeValue(min(fadeMs, lengthMs / 2)), timescale: 1000)

    // Края затухают громкостью, без этого кусок обрывается на полуслове
    let volume = AVMutableAudioMixInputParameters(track: track)
    volume.setVolumeRamp(fromStartVolume: 0, toEndVolume: 1, timeRange: CMTimeRange(start: start, duration: fade))
    volume.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: CMTimeSubtract(end, fade), duration: fade))
    let mix = AVMutableAudioMix()
    mix.inputParameters = [volume]

    session.outputURL = out
    session.outputFileType = .m4a
    session.timeRange = CMTimeRange(start: start, end: end)
    session.audioMix = mix
    let done = DispatchSemaphore(value: 0)
    session.exportAsynchronously { done.signal() }
    done.wait()
    guard session.status == .completed else {
      try? FileManager.default.removeItem(at: out)
      throw SoundClipFailure.failed(session.error?.localizedDescription ?? "экспорт не удался")
    }

    let saved = AVURLAsset(url: out)
    let seconds = CMTimeGetSeconds(saved.duration)
    return [
      "path": outPath,
      "durationMs": Int((seconds.isFinite ? seconds : 0) * 1000),
      "peaks": try envelope(out, buckets: 40),
    ]
  }

  /// RMS по корзинам. PCM моно 8 кГц: волне хватает, а разбор легче.
  private static func envelope(_ url: URL, buckets: Int) throws -> [Double] {
    let asset = AVURLAsset(url: url)
    guard let track = asset.tracks(withMediaType: .audio).first else {
      throw SoundClipFailure.unsupported("в файле нет звука")
    }
    let reader: AVAssetReader
    do {
      reader = try AVAssetReader(asset: asset)
    } catch {
      throw SoundClipFailure.unsupported("файл не открывается: \(error.localizedDescription)")
    }
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatLinearPCM,
      AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false,
      AVLinearPCMIsNonInterleaved: false,
      AVNumberOfChannelsKey: 1,
      AVSampleRateKey: 8000,
    ]
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else { throw SoundClipFailure.unsupported("звук не разобрать") }
    reader.add(output)
    guard reader.startReading() else {
      throw SoundClipFailure.unsupported(reader.error?.localizedDescription ?? "звук не разобрать")
    }

    let seconds = CMTimeGetSeconds(asset.duration)
    let total = max(1, Int((seconds.isFinite ? seconds : 0) * 8000))
    var sums = [Double](repeating: 0, count: buckets)
    var counts = [Int](repeating: 0, count: buckets)
    var index = 0
    while let sample = output.copyNextSampleBuffer() {
      if let block = CMSampleBufferGetDataBuffer(sample) {
        let length = CMBlockBufferGetDataLength(block)
        var data = [Int16](repeating: 0, count: length / 2)
        data.withUnsafeMutableBytes { raw in
          _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
        }
        for value in data {
          let bucket = min(buckets - 1, index * buckets / total)
          let level = Double(value) / 32768
          sums[bucket] += level * level
          counts[bucket] += 1
          index += 1
        }
      }
      CMSampleBufferInvalidate(sample)
    }
    if reader.status == .failed {
      throw SoundClipFailure.failed(reader.error?.localizedDescription ?? "разбор оборвался")
    }
    return (0..<buckets).map { counts[$0] > 0 ? (sums[$0] / Double(counts[$0])).squareRoot() : 0 }
  }
}
// MARK: SoundClipCore end

// MARK: - Файл из чата

/// Канал `love_app/chat_file`: открыть файл из чата системным просмотром
/// (скрепка, 12.12.2026). Что Quick Look умеет показать — показывает сам,
/// остальное — меню «Открыть в…». Ответ как у Android: ok, missing, no_app.
final class ChatFilePreview: NSObject, UIDocumentInteractionControllerDelegate {
  static let shared = ChatFilePreview()
  private var controller: UIDocumentInteractionController?

  func documentInteractionControllerViewControllerForPreview(
    _ controller: UIDocumentInteractionController
  ) -> UIViewController {
    ChatFilePreview.topController() ?? UIViewController()
  }

  func documentInteractionControllerDidEndPreview(_ controller: UIDocumentInteractionController) {
    self.controller = nil
  }

  static func topController() -> UIViewController? {
    let scene = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
    while let shown = top?.presentedViewController { top = shown }
    return top
  }

  func open(_ path: String) -> String {
    guard FileManager.default.fileExists(atPath: path) else { return "missing" }
    let doc = UIDocumentInteractionController(url: URL(fileURLWithPath: path))
    doc.delegate = self
    controller = doc
    if doc.presentPreview(animated: true) { return "ok" }
    guard let view = ChatFilePreview.topController()?.view else { return "no_app" }
    let rect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
    return doc.presentOpenInMenu(from: rect, in: view, animated: true) ? "ok" : "no_app"
  }
}

extension AppDelegate {
  func setupChatFileChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyChatFile")?
      .messenger()
    else { return }
    let channel = FlutterMethodChannel(name: "love_app/chat_file", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "open",
            let path = (call.arguments as? [String: Any])?["path"] as? String
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.main.async { result(ChatFilePreview.shared.open(path)) }
    }
  }
}

// MARK: - Режим покоя геопозиции (12.12.2026)

/// Будит показ места, когда человек ушёл с места, где долго стоял.
///
/// Пока человек дома, Dart снимает поток geolocator (ни спутника, ни синей
/// стрелки), а здесь просит систему следить за выходом из круга вокруг точки
/// и за крупными сдвигами (вышки). Оба способа почти не тратят заряд и
/// поднимают даже выгруженное приложение. Событие уходит в Dart каналом
/// `love_app/location_wake`; пришло раньше, чем Dart подписался (система
/// подняла приложение из-за выхода), — ждёт подписки.
///
/// Только с «Всегда»: без него система круги в фоне не отслеживает, и Dart
/// поток не усыпляет (`canWake`).
final class LocationWake: NSObject, CLLocationManagerDelegate, FlutterStreamHandler {
  static let shared = LocationWake()
  private static let regionId = "togetherly.still"

  private var manager: CLLocationManager?
  private var sink: FlutterEventSink?
  private var pending: String?
  /// Где человек уснул и радиус круга — крупный сдвиг ближе не будит.
  private var anchor: CLLocation?
  private var radius: Double = 150

  /// Менеджер с делегатом — при каждом запуске, до событий системы.
  func boot() {
    if manager != nil { return }
    let m = CLLocationManager()
    m.delegate = self
    manager = m
  }

  func canWake() -> Bool {
    boot()
    guard let m = manager else { return false }
    return m.authorizationStatus == .authorizedAlways
      && CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)
  }

  /// Следить за выходом из круга [radius] м вокруг точки и за крупными сдвигами.
  func arm(lat: Double, lng: Double, radius: Double) -> Bool {
    guard canWake(), let m = manager else { return false }
    disarm()
    let r = min(max(radius, 100), m.maximumRegionMonitoringDistance)
    let region = CLCircularRegion(
      center: CLLocationCoordinate2D(latitude: lat, longitude: lng),
      radius: r,
      identifier: LocationWake.regionId
    )
    region.notifyOnEntry = false
    region.notifyOnExit = true
    anchor = CLLocation(latitude: lat, longitude: lng)
    self.radius = r
    m.startMonitoring(for: region)
    if CLLocationManager.significantLocationChangeMonitoringAvailable() {
      m.startMonitoringSignificantLocationChanges()
    }
    return true
  }

  func disarm() {
    guard let m = manager else { return }
    for r in m.monitoredRegions where r.identifier == LocationWake.regionId {
      m.stopMonitoring(for: r)
    }
    m.stopMonitoringSignificantLocationChanges()
  }

  private func wake(_ why: String) {
    // Разбудили один раз — дальше поток ведёт geolocator, Dart переарминит.
    disarm()
    if let s = sink {
      s(why)
    } else {
      pending = why
    }
  }

  // MARK: CLLocationManagerDelegate

  func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
    if region.identifier == LocationWake.regionId { wake("exit") }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    // Крупный сдвиг (вышки) — тоже повод проснуться: круг мог не сработать.
    // При включении слежения iOS сразу отдаёт текущую точку: она рядом и не
    // будит. Будит точка дальше круга с поправкой на её точность.
    guard let last = locations.last, let a = anchor else { return }
    let slack = min(max(last.horizontalAccuracy, 0), 500)
    if last.distance(from: a) > radius + slack { wake("moved") }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

  // MARK: FlutterStreamHandler

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    if let p = pending {
      pending = nil
      events(p)
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }
}

// MARK: - Вибрация стикеров Ту с силой (16.12.2026)

/// Dart присылает волну: отрезки в миллисекундах и сила каждого 0…255
/// (та же, что для Android, FxHaptics.kt). Короткий отрезок — щелчок
/// (transient), длинный — ровная дрожь (continuous) с той же силой.
final class FxHapticsPlayer {
  static let shared = FxHapticsPlayer()
  private var engine: CHHapticEngine?
  private var player: CHHapticPatternPlayer?

  private func ready() -> CHHapticEngine? {
    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return nil }
    if let engine { return engine }
    do {
      let e = try CHHapticEngine()
      e.isAutoShutdownEnabled = true
      e.resetHandler = { [weak self] in try? self?.engine?.start() }
      try e.start()
      engine = e
      return e
    } catch {
      return nil
    }
  }

  func play(timings: [Int], amps: [Int]) -> Bool {
    guard timings.count == amps.count, !timings.isEmpty, let engine = ready() else { return false }
    var events: [CHHapticEvent] = []
    var at = 0.0
    for (i, ms) in timings.enumerated() {
      let amp = Float(max(0, min(255, amps[i]))) / 255
      let dur = Double(ms) / 1000
      if amp > 0 {
        let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: amp)
        // Сильный удар — резче, мягкая волна — глуше.
        let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.25 + 0.5 * amp)
        if ms <= 25 {
          events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [intensity, sharpness], relativeTime: at))
        } else {
          events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [intensity, sharpness], relativeTime: at, duration: dur))
        }
      }
      at += dur
    }
    if events.isEmpty { return false }
    do {
      try? player?.stop(atTime: CHHapticTimeImmediate)
      try engine.start()
      let p = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
      try p.start(atTime: CHHapticTimeImmediate)
      player = p
      return true
    } catch {
      return false
    }
  }

  func stop() {
    try? player?.stop(atTime: CHHapticTimeImmediate)
    player = nil
  }
}

extension AppDelegate {
  func setupFxHapticsChannel(_ registry: FlutterPluginRegistry) {
    guard let messenger = registry
      .registrar(forPlugin: "TogetherlyFxHaptics")?
      .messenger()
    else { return }
    let channel = FlutterMethodChannel(name: "love_app/fx_haptics", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "play":
        let args = call.arguments as? [String: Any] ?? [:]
        let timings = (args["timings"] as? [NSNumber] ?? []).map { $0.intValue }
        let amps = (args["amps"] as? [NSNumber] ?? []).map { $0.intValue }
        result(FxHapticsPlayer.shared.play(timings: timings, amps: amps))
      case "stop":
        FxHapticsPlayer.shared.stop()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
