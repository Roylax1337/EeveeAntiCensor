<div align="center">

# EeveeAntiCensor — Spotify без цензуры на iPhone

**Антицензура для Spotify на iOS без джейлбрейка.**

Оригинальные версии треков прямо в привычном плеере.

[English overview](#english-overview)

[![Скачать IPA](https://img.shields.io/badge/Скачать_IPA-Telegram-229ED9?style=for-the-badge&logo=telegram&logoColor=white)](https://t.me/EeveeAntiCensor)
[![Релизы](https://img.shields.io/badge/GitHub-Релизы-24292f?style=for-the-badge&logo=github&logoColor=white)](https://github.com/Roylax1337/EeveeAntiCensor/releases/latest)
[![Поддержка](https://img.shields.io/badge/Чат-Поддержка-229ED9?style=for-the-badge)](https://t.me/EeveeAntiCensorChat)

[![Версия](https://img.shields.io/github/v/release/Roylax1337/EeveeAntiCensor?include_prereleases&label=EeveeAntiCensor)](https://github.com/Roylax1337/EeveeAntiCensor/releases)
![iOS](https://img.shields.io/badge/iOS-16.1%2B-555)
![Spotify](https://img.shields.io/badge/Spotify-9.2.2-1DB954)
![Eevee](https://img.shields.io/badge/Eevee-7.5.1-555)

[Возможности](#возможности) · [Установка](#установка) · [Первый запуск](#первый-запуск) · [Интерфейс](#интерфейс) · [FAQ](#faq)

</div>

## Что такое EeveeAntiCensor?

EeveeAntiCensor — твик антицензуры для Spotify на iOS на базе [EeveeSpotifyReincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated). Он позволяет слушать песни без цензуры на iPhone: если в каталоге сообщества есть подходящая оригинальная запись, твик автоматически синхронизирует её и подменяет звук во время воспроизведения. Песня продолжается с того же момента, а управление остаётся в Spotify.

Если подходящей записи нет или синхронизация не удалась, продолжает играть Spotify.

## Возможности

Функции опубликованной бета-версии. Изменения новых сборок см. в [релизах](https://github.com/Roylax1337/EeveeAntiCensor/releases) и [Telegram](https://t.me/EeveeAntiCensor).

<table>
<tr><td width="50%" valign="top"><b>🎵 Автоподмена</b><p>Поиск подходящей записи и переключение на версию без цензуры.</p></td><td width="50%" valign="top"><b>🔄 Синхронизация</b><p>Продолжение песни с того же момента, в том числе после перемотки.</p></td></tr>
<tr><td valign="top"><b>⏩ Предзагрузка</b><p>Следующий трек готовится заранее, если доступна очередь Spotify.</p></td><td valign="top"><b>🎧 Привычное управление</b><p>Пауза, очередь, перемотка и экран блокировки работают через Spotify.</p></td></tr>
<tr><td valign="top"><b>🎚 Выбор источника</b><p>Переключение между автоподменой и обычным звуком Spotify.</p></td><td valign="top"><b>📌 Исключения</b><p>Отключение подмены для отдельных песен с сохранением выбора.</p></td></tr>
<tr><td valign="top"><b>🔴 Метки треков</b><p>Красная E помогает увидеть, для каких песен доступна замена.</p></td><td valign="top"><b>📚 Обновление каталога</b><p>Автоматическая проверка базы и ручное обновление в настройках.</p></td></tr>
</table>

## Установка

**Требования:** iPhone с iOS 16.1 или новее, Spotify 9.2.2. Eevee 7.5.1 входит в пакет. Джейлбрейк не нужен. Конкретный установщик может требовать более новую iOS.

### Какой файл выбрать?

| Ваш способ установки | Что скачать |
| --- | --- |
| Feather + сертификат | Готовая IPA с пометкой **Patched** |
| SideStore | Готовая обычная IPA **без Patched** |
| Самостоятельное встраивание через Feather | Чистая IPA Spotify 9.2.2 + `.deb` |

Готовые сборки и информация о них — в [Telegram](https://t.me/EeveeAntiCensor). В [GitHub Releases](https://github.com/Roylax1337/EeveeAntiCensor/releases/latest) находится пакет твика `.deb`, а не приложение.

> [!IMPORTANT]
> Если в IPA уже встроены Eevee и AntiCensor, повторно добавлять `.deb` не нужно. Этот пакет `.deb` не предназначен для установки через SideStore, Sileo или Zebra.

<details>
<summary><b>Feather — установка готовой IPA</b></summary>

1. Импортируйте готовую Patched IPA в библиотеку Feather.
2. Выберите Sign и действующий сертификат с профилем подписи.
3. После подписи нажмите Install.
4. Если iOS требует режим разработчика, включите его в настройках конфиденциальности и безопасности.

</details>

<details>
<summary><b>SideStore — установка готовой IPA</b></summary>

В SideStore откройте My Apps → + и выберите обычную IPA без пометки Patched. Отдельно `.deb` не добавляется.

</details>

<details>
<summary><b>Самостоятельное встраивание .deb</b></summary>

Используйте чистую IPA Spotify 9.2.2 и пакет из GitHub Releases. Подробные параметры подписи находятся в [инструкции](docs/INSTALL.md).

</details>

## Первый запуск

Откройте **Настройки Spotify → Eevee → AntiCensor**.

1. Дождитесь загрузки каталога: в строке «Каталог» появится число записей.
2. Включите «Автоподмена».
3. Установите скорость воспроизведения 1× и отключите кроссфейд (плавный переход между песнями).
4. Включите трек с красной E и дождитесь синхронизации.

Для первой загрузки каталога нужен интернет.

## Интерфейс

| Плеер | Режимы | Любимые треки | Настройки |
| :---: | :---: | :---: | :---: |
| [<img src="docs/screenshots/player.png" width="180" alt="EeveeAntiCensor для Spotify iOS: статус подмены трека">](docs/screenshots/player.png) | [<img src="docs/screenshots/mode.png" width="180" alt="Режимы подмены">](docs/screenshots/mode.png) | [<img src="docs/screenshots/liked.png" width="180" alt="Метки треков">](docs/screenshots/liked.png) | [<img src="docs/screenshots/settings.png" width="180" alt="Настройки антицензуры Spotify на iPhone">](docs/screenshots/settings.png) |

### Что означают метки и статусы?

| Метка или статус | Значение |
| --- | --- |
| 🔴 E | В каталоге найдена подходящая запись. Это ещё не означает, что она уже играет. |
| 🟢 E / Подмена | В мини-плеере зелёная E означает, что сейчас звучит версия из каталога. |
| Серая E | Обычная метка Explicit от Spotify, не статус AntiCensor. |
| Синхронизация | Твик сопоставляет звук двух записей. |
| В исключениях | Для этой песни воспроизводится Spotify. |

Нажмите кнопку в правом нижнем углу обложки в раскрытом плеере, чтобы открыть меню управления.

<details>
<summary><b>Режимы и исключения</b></summary>

- **Автоподмена** — автоматический выбор версии без цензуры, если она найдена.
- **Всегда Spotify** — обычный источник звука Spotify.
- **Исключить этот трек** — отключить замену для конкретной песни.
- **Убрать из исключений** — вернуть возможность подмены.

Список исключений: Eevee → AntiCensor → Исключения. Удалите отдельную запись свайпом влево или выберите несколько через «Изменить».

</details>

### Демонстрация

https://github.com/user-attachments/assets/e9d61630-6452-4ab7-8a89-24e7c1366bb0

## Обновления

| Действие в настройках | Что делает |
| --- | --- |
| Обновить каталог | Проверяет новые записи в источниках. Переустановка IPA не нужна. |
| Проверить обновления | Проверяет релизы твика на GitHub. Новая версия устанавливается вручную. |
| Telegram | Открывает канал со сборками и новостями. |

Автоматическая проверка каталога выполняется при запуске Spotify, если с последнего полного обновления прошло 12 часов. Сборки из Actions и Telegram учитываются проверкой версии после публикации в GitHub Releases.

## FAQ

### Как убрать цензуру в Spotify на iPhone?

EeveeAntiCensor автоматически заменяет цензурированные треки на подходящие версии без цензуры из каталогов сообщества прямо во время воспроизведения. Для работы установите совместимую IPA, загрузите каталог и включите автоподмену. Джейлбрейк не требуется. [Инструкция по установке](#установка).

### Можно ли слушать трек без цензуры, если оригинала нет в Spotify?

Да, если подходящая запись доступна в поддерживаемом внешнем каталоге. Если записи нет или синхронизация не удалась, продолжает играть Spotify. Твик не восстанавливает вырезанные слова самостоятельно.

### Где скачать Spotify с антицензурой для iOS?

Готовые сборки и новости публикуются в [Telegram-канале EeveeAntiCensor](https://t.me/EeveeAntiCensor). В [GitHub Releases](https://github.com/Roylax1337/EeveeAntiCensor/releases/latest) доступен пакет `.deb` для самостоятельного встраивания в IPA через Feather.

### Почему не стоит путать красную E и обычную метку Explicit?

Серая E — стандартная метка Spotify. Красная E в EeveeAntiCensor означает наличие подходящей записи, а зелёная E в мини-плеере — активную подмену.

<details>
<summary><b>Красная E есть, но цензура осталась</b></summary>

Красная E обозначает найденную запись. Дождитесь статуса «Подмена». Проверьте интернет, автоподмену, скорость 1×, отключённый кроссфейд и отсутствие песни в исключениях. После перемотки синхронизация может занять несколько секунд.

</details>

<details>
<summary><b>Почему у моей песни нет красной E?</b></summary>

Вероятно, подходящая запись ещё не найдена в каталоге. Попробуйте обновить каталог. AntiCensor не снимает цензуру с аудио самостоятельно и не может заменить каждую песню.

</details>

<details>
<summary><b>Подменяется не та версия песни</b></summary>

Откройте меню на обложке → «Исключить этот трек». Сообщите об ошибке в чате проекта, приложив ссылку на песню.

</details>

<details>
<summary><b>После установки приложение вылетает</b></summary>

Если вы встраивали `.deb` самостоятельно, убедитесь, что IPA была чистой, без повторно встроенных Eevee и AntiCensor. Проверьте совместимость и параметры подписи по [инструкции](docs/INSTALL.md).

</details>

<details>
<summary><b>Работает ли с Spotify Connect и CarPlay?</b></summary>

Подмена обрабатывается на iPhone. Если Spotify Connect воспроизводит звук на другом устройстве, подмена там не работает. Доступность CarPlay зависит от профиля подписи. Поддерживается стерео 44,1 или 48 кГц, скорость 1× без наложения треков.

</details>

<details>
<summary><b>Нужен ли джейлбрейк?</b></summary>

Нет. Текущий пакет рассчитан на встраивание в IPA под сертификат, а не установку через менеджеры пакетов джейлбрейка.

</details>

## Поддержка

[Telegram-чат](https://t.me/EeveeAntiCensorChat) · [Сообщить об ошибке на GitHub](https://github.com/Roylax1337/EeveeAntiCensor/issues/new?template=beta.md)

Укажите версию iOS, Spotify и AntiCensor, способ установки, ссылку на проблемный трек (если применимо) и описание ошибки. Не публикуйте сертификаты, пароли и данные аккаунта.

## English overview

**EeveeAntiCensor — Spotify AntiCensor for iOS (iPhone).**

EeveeAntiCensor is an iOS tweak based on EeveeSpotifyReincarnated that automatically replaces censored Spotify tracks with matching uncensored recordings from community catalogs during playback. It synchronizes the recordings and keeps playback controls in Spotify. If no suitable recording is available or synchronization fails, Spotify audio continues playing.

- Compatibility: iOS 16.1+, Spotify 9.2.2, Eevee 7.5.1 included. No jailbreak required.
- Installation: use the appropriate prebuilt IPA for your signing method (Patched for Feather with a certificate, regular IPA for SideStore), or inject the `.deb` into a clean compatible IPA using Feather.
- Setup: Spotify Settings → Eevee → AntiCensor. Load the catalog, enable automatic replacement, disable crossfade and use 1× playback speed.
- Red E indicates a matching recording; green E in the mini-player indicates active replacement.

[IPA announcements and builds](https://t.me/EeveeAntiCensor) · [Tweak releases (.deb)](https://github.com/Roylax1337/EeveeAntiCensor/releases/latest) · [Installation guide (Russian)](docs/INSTALL.md) · [Support](https://t.me/EeveeAntiCensorChat)

## Разработка и источники

[Сборка из исходников](docs/BUILD.md) · [GitHub Actions](https://github.com/Roylax1337/EeveeAntiCensor/actions/workflows/feather.yml)

<details>
<summary><b>Как работает поиск и синхронизация</b></summary>

Сначала проверяется Spotify ID. Если точного соответствия нет, сверяются название и исполнители. Поиск охватывает также записи из альбомов F_ckCensor, не имеющие отдельной страницы трека.

Начиная с beta.6 учитываются различия в пробелах, похожие кириллические и латинские буквы и транслитерация имени артиста. Одна опечатка в длинном имени или названии допускается при дополнительной проверке длительности (разница до секунды). В этом случае красная E может появиться после получения данных плеера.

Если подходящих версий несколько, учитываются исполнители и длительность. При неоднозначном результате продолжает играть Spotify. Перед подменой дополнительно сверяется звук. Красная E в альбоме означает, что найдена хотя бы одна замена. Если состав альбома неизвестен, метка может появиться после его открытия или воспроизведения трека.

Источники каталога: AntiCensor Add-ons, FckCensorData и FkCensorData. При частичном обновлении сохраняются предыдущие данные недоступных источников. Нажатие на строку «Каталог» открывает меню источников.

</details>

<details>
<summary>Проекты и каталоги сообщества</summary>

- [EeveeSpotifyReincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated) — основа твика.
- [AntiCensor](https://github.com/vvertax/AntiCensor) и [AntiCensor Add-ons](https://github.com/Kochan29k/spotify-anticensor-addons) — расширения для ПК, каталоги и соответствия Spotify ID.
- [F_ckCensor](https://github.com/S4YN3X/F_ckCensor) — проект для Яндекс Музыки.
- [FckCensorData](https://github.com/Hazzz895/FckCensorData) и [FkCensorData](https://github.com/fcensor-data/FkCensorData) — базы сообщества.
- [Компоненты и лицензии](docs/BUILD.md#компоненты).

</details>

Независимый проект, не связанный со Spotify. Пакет включает изменения Eevee. [Правила Spotify](https://www.spotify.com/legal/user-guidelines/) ограничивают модификацию приложения. Использование требует соответствующих прав на приложение и записи. IPA, музыка и сертификаты в репозитории не распространяются.
