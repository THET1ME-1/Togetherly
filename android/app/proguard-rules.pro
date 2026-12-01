## Правила R8 сверх тех, что приносят сами библиотеки

# Общих запретов «не трогать Firebase, сервисы Google и Flutter целиком»
# здесь больше нет (01.12.2026): Play Console отметил 1.45.0 (278)
# «Оптимизация DEX-кода ниже порога», переименовано 24% кода при пороге 25%
# (срок — февраль 2027). Они остались с 1.16, когда были Firestore и вход
# через Firebase; сейчас от Firebase только пуши (firebase-messaging), а
# Firebase, сервисы Google и Flutter сами приносят свои правила R8
# (consumer rules и flutter_proguard_rules). Проверочной сборкой это ещё не
# прогнано — задача TOG-118: вход через Google, пуши FCM, виджеты, покупки,
# реклама на релизной сборке.

-keepattributes Signature
-keepattributes *Annotation*
-keepattributes EnclosingMethod
-keepattributes InnerClasses

# Google Play Core (deferred components / split install)
-dontwarn com.google.android.play.core.splitcompat.**
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**

# OkHttp / network layer (used by Firebase)
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**
-dontwarn org.conscrypt.**

# HomeWidget plugin
-keep class es.antonborri.home_widget.** { *; }

# App Widget Providers (required for requestPinWidget)
-keep class com.togetherly.love.LoveWidgetProvider { *; }
-keep class com.togetherly.love.DaysCounterWidgetProvider { *; }
-keep class com.togetherly.love.TimerWidgetProvider { *; }
-keep class com.togetherly.love.PhotoDayWidgetProvider { *; }
-keep class com.togetherly.love.MoodWidgetProvider { *; }
-keep class com.togetherly.love.RelationshipStatsWidgetProvider { *; }
-keep class com.togetherly.love.PhotoGridWidgetProvider { *; }
-keep class com.togetherly.love.PetalTimerWidgetProvider { *; }
-keep class com.togetherly.love.LockScreenMoodWidgetProvider { *; }

