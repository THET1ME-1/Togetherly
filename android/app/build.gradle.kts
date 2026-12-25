import java.util.Base64
import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties()
if (keyPropertiesFile.exists()) {
    keyProperties.load(FileInputStream(keyPropertiesFile))
}

// --dart-define сборки (Flutter передаёт их списком base64 «ИМЯ=значение»):
// ключ подписи входа нужен и нативному коду (AuthSign.kt, вход ключом
// восстановления без Flutter). Без ключа — пустая строка, подписи нет.
val dartDefines: Map<String, String> = (project.findProperty("dart-defines") as String?)
    ?.split(",")
    ?.mapNotNull { runCatching { String(Base64.getDecoder().decode(it)) }.getOrNull() }
    ?.mapNotNull { s ->
        val eq = s.indexOf('=')
        if (eq > 0) s.substring(0, eq) to s.substring(eq + 1) else null
    }
    ?.toMap()
    ?: emptyMap()
val tgSignKey = (dartDefines["TG_SIGN_KEY"] ?: "").filter { it.isLetterOrDigit() }

android {
    namespace = "com.togetherly.love"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    signingConfigs {
        if (keyPropertiesFile.exists()) {
            create("release") {
                keyAlias = keyProperties["keyAlias"] as String
                keyPassword = keyProperties["keyPassword"] as String
                storeFile = file(keyProperties["storeFile"] as String)
                storePassword = keyProperties["storePassword"] as String
            }
        }
    }

    // Нативные библиотеки в APK по умолчанию лежат НЕСЖАТЫМИ: 47,8 МБ у arm64,
    // из них libapp 18,3, WebRTC 11,5 и движок Flutter 10,8. Deflate ужимает их
    // до 21,1 МБ (проверено на живых файлах сборки 1.24.0), то есть загрузка
    // падает вдвое — а APK у нас скачивают целиком и по мобильному интернету:
    // самообновление тянет его с релизов GitHub, RuStore тоже отдаёт файл.
    //
    // Расплата — распаковка на устройстве: система кладёт библиотеки ещё и в
    // /data, места занимает больше, установка чуть дольше. Для AAB это чистый
    // вред: Play жмёт при доставке сам, а несжатые .so на устройстве не дублирует
    // — поэтому у сборки бандла флаг снимается. Задачу отличаем по её имени,
    // другого способа увидеть тип выхода в AGP нет.
    val buildingBundle = gradle.startParameter.taskNames.any {
        it.contains("bundle", ignoreCase = true)
    }
    packaging {
        jniLibs {
            useLegacyPackaging = !buildingBundle
        }
    }

    defaultConfig {
        applicationId = "com.togetherly.love"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Тесты натива на эмуляторе CI (android-sound-clip.yml)
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        buildConfigField("String", "TG_SIGN_KEY", "\"$tgSignKey\"")
    }

    buildFeatures {
        buildConfig = true
    }

    buildTypes {
        debug {
        }
        // Профильная сборка для замеров: отлаживаемое приложение Android
        // исполняет Java построчно, и замер главного потока врёт в разы.
        maybeCreate("profile").isDebuggable = false
        release {
            signingConfig = if (keyPropertiesFile.exists())
                signingConfigs.getByName("release")
            else
                signingConfigs.getByName("debug")

            // Enable R8 code shrinking with Firebase-safe ProGuard rules
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")

    // Пуши. Свой foreground-сервис держал сокет и стоил строки в шторке у
    // каждого плюс шести часов в сутки лимита Android 14 на dataSync — с FCM
    // сокет держит система. Версии тянет BOM, руками их не прописывать.
    implementation(platform("com.google.firebase:firebase-bom:33.7.0"))
    implementation("com.google.firebase:firebase-messaging")
    // Проверка «есть ли на телефоне сервисы Google»: где их нет, остаётся
    // прежний foreground-сервис.
    implementation("com.google.android.gms:play-services-base:18.5.0")
    // Своя служба показа места с режимом покоя (location/PairLocationService.kt).
    // Версия — как у geolocator_android 5.0.2, чтобы Gradle не тянул две.
    implementation("com.google.android.gms:play-services-location:21.2.0")

    // EXIF в снимки, сохраняемые в галерею (GallerySaver.kt): дата и место
    // воспоминания. Встроенный в систему ExifInterface на старых Android WebP
    // не пишет, а четыре кадра из пяти в Togetherly — WebP.
    implementation("androidx.exifinterface:exifinterface:1.4.1")

    // Запуск браузера системы по частям (WebStart.kt). Версия — как у
    // webview_flutter_android, плагин тянет её как implementation.
    implementation("androidx.webkit:webkit:1.15.0")

    // Разовая задача пакета workmanager из пуша и виджета карты
    // (WidgetRefreshWake.kt). Плагин тянет work-runtime как implementation, и
    // приложению он без этой строки не виден. Версия — как у плагина.
    implementation("androidx.work:work-runtime:2.10.2")

    // Возраст из Google Play (AgeSignalsBridge.kt): закон Калифорнии AB 1043
    // с 01.01.2027 и бразильский ECA Digital. Библиотека в бете, Google просит
    // держать последнюю версию; getApplicableAgeFeatures появился в 0.0.6.
    implementation("com.google.android.play:age-signals:0.0.6")

    // Уведомления «А» (notif/): переписка в шторке с ярлыком разговора
    // (ShortcutManagerCompat.pushDynamicShortcut, MessagingStyle с Person).
    // Плагины тянут androidx.core старше, Gradle выберет большую версию.
    implementation("androidx.core:core:1.13.1")

    // Ключ восстановления входа (restore/): Google Play с 01.04.2027 требует,
    // чтобы после переноса на новый телефон приложение входило само. Второй
    // пакет — поставщик ключей на Android до 14 через сервисы Google. Правила
    // R8 оба несут сами.
    implementation("androidx.credentials:credentials:1.6.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.6.0")

    // JVM-тесты разбора уведомлений (src/test): org.json в android.jar —
    // заглушки, на JVM нужен настоящий.
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")

    // Проверка вырезки звука на эмуляторе CI: в приложение не попадает.
    // Версии те же, что уже тянет integration_test: тестовый APK обязан
    // совпадать с приложением, и 1.6.2 падала на строгом 1.3.0.
    androidTestImplementation("androidx.test:runner:1.3.0")
    androidTestImplementation("androidx.test.ext:junit:1.1.2")

    // Google Play Billing тянет плагин in_app_purchase_android (0.5.x = billing 8.x).
    // Свою версию сюда не прописывать: Play отклоняет обновления на библиотеке ниже 8.
}
