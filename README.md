<div align="center">

# EeveeAntiCensor

**Версии треков без цензуры в штатном плеере Spotify**

`1.0.0-beta.1` · iOS 16.1+ · Spotify 9.2.2 · Eevee 7.5.1

[Установка](docs/INSTALL.md) · [Скриншоты](#скриншоты) · [Видео](#видео) · [Сборка](docs/BUILD.md) · [Ошибки](https://github.com/Roylax1337/EeveeAntiCensor/issues/new?template=beta.md)

</div>

AntiCensor находит трек в [каталоге сообщества](https://github.com/Kochan29k/spotify-anticensor-addons/tree/main/data), сравнивает звук и переключается на версию без цензуры с того же места. Пауза, перемотка, очередь и управление с экрана блокировки остаются у Spotify.

Следующий трек загружается заранее, если Spotify передал очередь. При первом запуске песни или после перемотки синхронизация может занять несколько секунд. Пока совпадения нет, звучит Spotify.

## Установка

Для установки без джейлбрейка нужны чистая IPA Spotify 9.2.2, пакет `EeveeAntiCensor-1.0.0-beta.1.deb` и сертификат с профилем подписи. Eevee уже входит в пакет.

**[Пошаговая установка через Feather](docs/INSTALL.md)** · [Сборки GitHub Actions](https://github.com/Roylax1337/EeveeAntiCensor/actions/workflows/feather.yml) · [Релизы](https://github.com/Roylax1337/EeveeAntiCensor/releases)

## Управление

| В плеере | Что означает |
| --- | --- |
| Цветная **E** в списке | В каталоге есть подходящая запись. Серая **E** — обычная метка Spotify. |
| **Синхронизация** | Идёт поиск совпадающего момента в двух записях. |
| **Подмена** и зелёная **E** в мини-плеере | Звучит версия из каталога. |
| **В исключениях** | Для этого трека всегда звучит Spotify. |

Кнопка на обложке раскрытого плеера открывает меню **Автоподмена** и **Всегда Spotify**. Если попалась другая версия песни, пункт **Исключить этот трек** отключает подмену только для её Spotify ID. Выбор сохраняется на устройстве. Возврат через **Убрать из исключений** в том же меню.

Состояние и размер базы доступны в **Настройки Spotify → Eevee → AntiCensor**. Каталог обновляется независимо от твика при запуске, если прошло 12 часов с последнего обновления.

## Скриншоты

| Плеер | Выбор режима | Любимые треки | Настройки Eevee |
| :---: | :---: | :---: | :---: |
| [![Статус подмены в плеере](docs/screenshots/player.png)](docs/screenshots/player.png) | [![Выбор источника звука](docs/screenshots/mode.png)](docs/screenshots/mode.png) | [![Метки рядом с исполнителями в любимых треках](docs/screenshots/liked.png)](docs/screenshots/liked.png) | [![Страница AntiCensor в Eevee](docs/screenshots/settings.png)](docs/screenshots/settings.png) |

[Как подготовить снимки и видео](docs/screenshots/README.md)

## Видео

<!-- Начало видео -->
Демонстрация на iPhone появится после проверки беты.
<!-- Конец видео -->

## Ограничения беты

Поддерживается стерео 44,1 или 48 кГц на скорости 1× без наложения треков. Подмена работает при воспроизведении на iPhone. При Spotify Connect на другом устройстве звук обрабатывается там. Доступность CarPlay зависит от профиля подписи.

## Источники

- [EeveeSpotifyReincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated) — основа твика и настройки.
- [AntiCensor](https://github.com/vvertax/AntiCensor) и [AntiCensor Add-ons](https://github.com/Kochan29k/spotify-anticensor-addons) — расширения для ПК, каталог и соответствия Spotify ID.
- [FckCensorData](https://github.com/Hazzz895/FckCensorData) и [FkCensorData](https://github.com/fcensor-data/FkCensorData) — базы и хранилища сообщества.
- [Остальные компоненты и лицензии](docs/BUILD.md#компоненты).

Независимый проект без связи со Spotify. Пакет включает изменения Eevee. [Правила Spotify](https://www.spotify.com/legal/user-guidelines/) ограничивают модификацию приложения. Использование требует соответствующих прав на приложение и записи. IPA, музыка и сертификаты в проекте не распространяются.
