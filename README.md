<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="Aether icon" style="border-radius: 28px;" />
</p>

<h1 align="center">Aether</h1>

<p align="center">
  <strong>Быстрый независимый OLED-музыкальный плеер для iOS 16+ на чистом SwiftUI.</strong><br/>
  Ноль сторонних зависимостей, нативный AVFoundation, Lossless FLAC и полная кастомизация.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-16.0%2B-A855F7?style=flat-square&logo=apple&logoColor=white" alt="iOS 16+" />
  <img src="https://img.shields.io/badge/Swift-5.9-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9" />
  <img src="https://img.shields.io/badge/Dependencies-0-22C55E?style=flat-square" alt="Zero Dependencies" />
</p>

---

## Возможности

- **Настоящий OLED-интерфейс** - чистый черный фон, динамическая подсветка плеера под цвет обложки, 5 акцентных тем и кастомизируемые виджеты главного экрана.
- **Качество звука** - поддержка Lossless FLAC и MP3/AAC с интеллектуальным локальным кэшем и предзагрузкой следующего трека.
- **Моя волна** - полный набор фильтров (характер, настроение, язык) и 3 стиля визуализации на выбор.
- **Обход цензуры** - автоматическое воспроизведение версий без цензуры с пометками в списках и возможностью переключиться на оригинал в один тап.
- **Внешний поиск** - параллельный поиск и стриминг удаленных треков через SoundCloud и YouTube.
- **Тексты песен** - синхронизированная караоке-прокрутка с переключением источников (Авто, LRCLIB, Яндекс, Genius) и аннотациями Genius.
- **Продвинутый плеер** - кроссфейд (0-12 сек), скорость воспроизведения (0.5x-2.0x), таймер сна, управление очередью, свайпы по мини-плееру и кнопка избранного на экране блокировки iOS.
- **Медиатека и статистика** - полное управление плейлистами, избранные альбомы и артисты, расширенная карточка артиста с галереей и локальная статистика прослушиваний.
- **Приватность** - токен хранится исключительно в защищенном iOS Keychain на устройстве, без телеметрии и сторонних серверов.

---

## Быстрая установка на iPhone

> **Важно:** Скачивайте готовый `.ipa` со страницы [**Releases**](https://github.com/KENNYY412/Aether/releases/latest) или подключите источник `apps.json` для автообновлений в 1 клик.

### Способ 1: SideStore / AltStore (бесплатно, обновления по Wi-Fi)

Подходит, если у вас нет платного сертификата разработчика. После первичной настройки **SideStore** обновляет Aether прямо на iPhone без компьютера.

1. Установите [SideStore](https://sidestore.io) или [AltStore](https://altstore.io).
2. Нажмите на ссылку источника с iPhone, чтобы добавить Aether в каталог:
   - **SideStore:** `sidestore://source?url=https://raw.githubusercontent.com/KENNYY412/Aether/main/apps.json`
   - **AltStore:** `altstore://source?url=https://raw.githubusercontent.com/KENNYY412/Aether/main/apps.json`
   - Или скопируйте URL вручную в **Sources -> +**:
     ```text
     https://raw.githubusercontent.com/KENNYY412/Aether/main/apps.json
     ```
3. Нажмите **Get** рядом с **Aether**. Все будущие обновления будут прилетать прямо в приложение.

### Способ 2: Feather / ESign / KravaSign (по сертификату, на 1 год без ПК)

Если у вас есть сертификат разработчика (UDID-сертификат):

1. Добавьте репозиторий в Feather / ESign:
   ```text
   https://raw.githubusercontent.com/KENNYY412/Aether/main/apps.json
   ```
2. Установите **Aether** в один клик прямо с iPhone.

### Способ 3: Sideloadly (Windows / macOS за 2 минуты)

1. Скачайте `Aether.ipa` из последнего [**Release**](https://github.com/KENNYY412/Aether/releases/latest).
2. Откройте [Sideloadly](https://sideloadly.io), подключите iPhone по кабелю, перетащите `Aether.ipa` и нажмите **Start**.
3. На iPhone откройте **Настройки -> Основные -> VPN и управление устройством** и нажмите **Доверять**.
4. Для iOS 16+ включите **Режим разработчика** в **Настройки -> Конфиденциальность и безопасность**.

---

## Сборка из исходников

Проект написан на чистом SwiftUI без SPM/CocoaPods и собирается стандартным Xcode 15/16 через `XcodeGen`.

### На macOS

```bash
git clone https://github.com/KENNYY412/Aether.git
cd Aether
chmod +x setup_mac.sh && ./setup_mac.sh
```

Скрипт проверит Xcode, установит `xcodegen`, сгенерирует `Aether.xcodeproj` и откроет его. Выберите свою Team в **Signing & Capabilities** и нажмите **Run**.

### Облачная сборка `.ipa` (без Mac)

В репозитории уже настроены конфигурации для автоматической сборки неподписанного `Aether.ipa`:

- **GitHub Actions:** `.github/workflows/ios-check.yml` (автоматически собирает и публикует `Aether.ipa` в Releases при пуше тега `v*`).
- **Codemagic:** `codemagic.yaml` (собирает `Aether.ipa` на облачном Mac mini M2 за ~1.5 минуты).
- **GitLab CI:** `.gitlab-ci.yml`.

---

## Дисклеймер

Aether - независимый некоммерческий клиент с открытым исходным кодом. Проект не аффилирован с какими-либо стриминговыми сервисами, не хранит и не распространяет аудиофайлы. Все торговые марки принадлежат их законным владельцам.
