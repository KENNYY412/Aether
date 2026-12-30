<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="Aether icon" style="border-radius: 28px;" />
</p>

<h1 align="center">Aether</h1>

<p align="center">
  <strong>Лёгкий и быстрый OLED-плеер для iOS 16+ на чистом SwiftUI</strong><br/>
  Без лишнего мусора и сторонних библиотек - только музыка, нормальный звук и удобное управление
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-16.0%2B-A855F7?style=flat-square&logo=apple&logoColor=white" alt="iOS 16+" />
  <img src="https://img.shields.io/badge/Swift-5.9-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9" />
  <img src="https://img.shields.io/badge/Dependencies-0-22C55E?style=flat-square" alt="Zero Dependencies" />
</p>

---

## Что умеет

- **Чистый OLED-дизайн** - настоящий чёрный фон, подсветка плеера в цвет обложки, 5 акцентных тем и настраиваемые виджеты на главной
- **Качественный звук и офлайн** - Lossless FLAC и MP3/AAC, скачивание треков и целых плейлистов на iPhone (работает даже в авиарежиме)
- **Моя волна** - все фильтры по настроению, характеру и языку, 3 визуализации на выбор и защита от повторов
- **Обход цензуры** - автоматическая подмена запиканных треков на версии без цензуры (база FckCensorData), кнопка переключения на оригинал и отправка новых зацензуренных треков прямо из меню
- **Удалённые треки и плейлисты** - встроенный поиск по SoundCloud и YouTube с плейлистами, добавлением в «Мне нравится» и скачиванием в офлайн
- **Тексты и Genius** - синхронизированная прокрутка (Авто, LRCLIB, Яндекс, Genius) и разборы строчек с Genius
- **Удобный плеер** - кроссфейд, скорость (0.5x-2.0x), таймер сна с любым временем, свайпы по мини-плееру и обложке, лайк с экрана блокировки iOS
- **Приватность** - токены лежат только локально на телефоне, без телеметрии и сторонних серверов

---

## Как установить на iPhone

Готовый файл `Aether.ipa` всегда лежит в разделе [**Releases**](https://github.com/KENNYY412/Aether/releases/latest) (блок **Assets** в самом низу релиза).

### Вариант 1: Без компьютера (прямо с iPhone)

Подходит, если у вас есть **сертификат разработчика** (UDID-сертификат на год) и установлен **Feather**, **ESign**, **Scarlet** или **KravaSign**:

1. Откройте **Sources / Репозитории** в вашем установщике и добавьте ссылку:
   ```text
   https://raw.githubusercontent.com/KENNYY412/Aether/main/apps.json
   ```
2. Найдите **Aether** в списке и нажмите установить - обновления потом тоже будут прилетать прямо туда

Либо просто скачайте `Aether.ipa` из [**Releases**](https://github.com/KENNYY412/Aether/releases/latest) в Safari и откройте файл через Feather / ESign.

> Если платного сертификата нет, можно один раз поставить [**SideStore**](https://sidestore.io) с компьютера - после этого он умеет сам обновлять и переподписывать Aether по Wi-Fi прямо с iPhone без ПК (источник для SideStore тот же: `https://raw.githubusercontent.com/KENNYY412/Aether/main/apps.json`)

---

### Вариант 2: С компьютера на Windows (бесплатно через Sideloadly)

1. Установите **iTunes** и **iCloud** для Windows с сайта Apple (обычные `.exe` установщики, **не** версии из Microsoft Store)
2. Скачайте и установите [**Sideloadly**](https://sideloadly.io)
3. Скачайте `Aether.ipa` из последнего [**Release**](https://github.com/KENNYY412/Aether/releases/latest)
4. Подключите iPhone к ПК по кабелю и нажмите «Доверять» на экране телефона
5. Откройте Sideloadly, перетащите туда `Aether.ipa`, введите свой Apple ID и нажмите **Start**
6. После установки зайдите на iPhone в **Настройки -> Основные -> VPN и управление устройством** и нажмите **Доверять**
7. Если iOS попросит - включите **Режим разработчика** в **Настройки -> Конфиденциальность и безопасность** и перезагрузите телефон

> На бесплатном Apple ID подпись действует 7 дней - потом достаточно снова подключить телефон или включить Wi-Fi refresh в Sideloadly

---

### Вариант 3: С компьютера на macOS

**Быстро (через Sideloadly):**
1. Скачайте [**Sideloadly**](https://sideloadly.io) и `Aether.ipa` из [**Releases**](https://github.com/KENNYY412/Aether/releases/latest)
2. Подключите iPhone, перетащите `.ipa` в окно Sideloadly, введите Apple ID и нажмите **Start**
3. На iPhone откройте **Настройки -> Основные -> VPN и управление устройством -> Доверять**

**Или собрать напрямую из исходников через Xcode:**
```bash
git clone https://github.com/KENNYY412/Aether.git
cd Aether
chmod +x setup_mac.sh && ./setup_mac.sh
```
Скрипт поставит `xcodegen`, сгенерирует проект и откроет его в Xcode - останется выбрать свою Team в **Signing & Capabilities** и нажать **Run**.

---

## Дисклеймер

Aether - независимый некоммерческий open-source клиент. Проект не связан со стриминговыми сервисами, не хранит и не распространяет аудиофайлы. Все торговые марки принадлежат их владельцам.
