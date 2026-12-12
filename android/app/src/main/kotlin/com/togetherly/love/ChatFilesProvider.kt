package com.togetherly.love

import androidx.core.content.FileProvider

/**
 * Поставщик файлов чата для чужих приложений (`res/xml/chat_files.xml`,
 * ChatFileOpener.kt). Свой класс по той же причине, что NotifImagesProvider:
 * два `androidx.core.content.FileProvider` в манифесте слияние не пропустит.
 */
class ChatFilesProvider : FileProvider(R.xml.chat_files)
