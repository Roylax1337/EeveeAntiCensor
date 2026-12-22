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

[Возможности](#возможности) · [Установка](#установка) · [Первый запуск](#первый-запуск) · [Интерфейс](#интерфейс) · [Кеш](#кеш-замен) · [FAQ](#faq)

</div>

## Что такое EeveeAntiCensor?

EeveeAntiCensor — твик антицензуры для Spotify на iOS на базе [EeveeSpotifyReincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated). Он позволяет слушать песни без цензуры на iPhone: если в каталоге сообщества есть подходящая оригинальная запись, твик автоматически синхронизирует её и подменяет звук во время воспроизведения. Песня продолжается с того же момента, а управление остаётся в Spotify.

Если подходящей записи нет или синхронизация не удалась, продолжает играть Spotify.

## Возможности

Функции опубликованной [beta.16](https://github.com/Roylax1337/EeveeAntiCensor/releases/tag/v1.0.0-beta.16) и предыдущих версий. Изменения новых сборок см. в [релизах](https://github.com/Roylax1337/EeveeAntiCensor/releases) и [Telegram](https://t.me/EeveeAntiCensor).

<table>
<tr><td width="50%" valign="top"><b>🎵 Автоподмена</b><p>Поиск подходящей записи и переключение на версию без цензуры.</p></td><td width="50%" valign="top"><b>🔄 Синхронизация</b><p>Продолжение песни с того же момента, в том числе после перемотки.</p></td></tr>
<tr><td valign="top"><b>⏩ Предзагрузка</b><p>Если Spotify передаёт очередь, твик заранее скачивает замены для трёх ближайших треков.</p></td><td valign="top"><b>🎧 Привычное управление</b><p>Пауза, очередь, перемотка и экран блокировки работают через Spotify.</p></td></tr>
<tr><td valign="top"><b>🎚 Выбор источника</b><p>Переключение между автоподменой и обычным звуком Spotify.</p></td><td valign="top"><b>📌 Исключения</b><p>Отключение подмены для отдельных песен с сохранением выбора.</p></td></tr>
<tr><td valign="top"><b>🔴 Метки треков</b><p>Красная E помогает увидеть, для каких песен доступна замена.</p></td><td valign="top"><b>📚 Обновление каталога</b><p>Автоматическая проверка базы и ручное обновление в настройках.</p></td></tr>
<tr><td valign="top"><b>📶 Индикатор загрузки</b><p>Прогресс скачивания оригинала, текущая скорость и цветные полоски сигнала.</p></td><td valign="top"><b>💾 Кеш оригиналов</b><p>Сохранение загруженных записей на iPhone. Настраиваемый лимит от 256 МБ до 4 ГБ.</p></td></tr>
<tr><td valign="top"><b>🔎 Умный поиск</b><p>Учёт разных написаний имён артистов, совместных треков и версий песен.</p></td><td valign="top"><b>🛠 Диагностика</b><p>Понятная причина сбоя и повторная загрузка, когда это возможно.</p></td></tr>
</table>

## Установка

**Требования:** iPhone с iOS 16.1 или новее, Spotify 9.2.2. Eevee 7.5.1 входит в пакет. Джейлбрейк не нужен. Конкретный установщик может требовать более новую iOS.

### Какой файл выбрать?

| Ваш способ установки | Что скачать |
| --- | --- |
| Подпись сертификатом: Feather, ESign, Scarlet и другие | Готовая IPA с пометкой **Patched** |
| SideStore | Готовая обычная IPA **без Patched** |
| [TrollStore](https://github.com/opa334/TrollStore) | Готовая IPA с пометкой **Patched** |
| Самостоятельное встраивание через Feather | Чистая IPA Spotify 9.2.2 + `.deb` |

**Чем подписать IPA?** [Feather](https://github.com/claration/feather) — основной способ, для которого подготовлена инструкция. [ESign](https://www.enqapp.com/en/) и [Scarlet](https://github.com/DebianArch64/ScarletGuide/blob/main/scarlet/certificates-developer-login.md) — другие примеры приложений для подписи собственным сертификатом (`.p12` и `.mobileprovision`). Можно использовать и другие установщики с такой возможностью, но совместимость конкретной сборки с каждым из них не подтверждена.

Готовые сборки и информация о них — в [Telegram](https://t.me/EeveeAntiCensor). В [GitHub Releases](https://github.com/Roylax1337/EeveeAntiCensor/releases/latest) находится пакет твика `.deb`, а не приложение.

> [!IMPORTANT]
> Если в IPA уже встроены Eevee и AntiCensor, повторно добавлять `.deb` не нужно. Этот пакет `.deb` не предназначен для прямой установки через SideStore, TrollStore, Sileo или Zebra.

<details>
<summary><b>Feather — установка готовой IPA</b></summary>

1. Импортируйте готовую Patched IPA в библиотеку Feather.
2. Выберите Sign и действующий сертификат с профилем подписи.
3. После подписи нажмите Install.
4. Если iOS требует режим разработчика, включите его в настройках конфиденциальности и безопасности.

</details>

<details>
<summary><b>ESign, Scarlet и другие установщики с сертификатом</b></summary>

Импортируйте действующий сертификат и соответствующий профиль подписи в выбранный установщик, затем импортируйте готовую Patched IPA, подпишите и установите её. Названия пунктов меню зависят от приложения. Встраивать `.deb` повторно не требуется.

Feather — документированный способ установки. Для остальных установщиков совместимость конкретной сборки не гарантируется. Если возникают проблемы, обратитесь в [чат проекта](https://t.me/EeveeAntiCensorChat).

</details>

<details>
<summary><b>SideStore — установка готовой IPA</b></summary>

В SideStore откройте My Apps → + и выберите обычную IPA без пометки Patched. Отдельно `.deb` не добавляется.

</details>

<details>
<summary><b>TrollStore — установка готовой IPA</b></summary>

Скачайте готовую **Patched IPA** из [Telegram-канала](https://t.me/EeveeAntiCensor), откройте файл через TrollStore и подтвердите установку. Сертификат, повторная подпись и отдельный `.deb` не нужны.

TrollStore подходит только для поддерживаемых версий iOS. С учётом требований EeveeAntiCensor (iOS 16.1+) это iOS 16.1–16.6.1, 16.7 RC (20H18) и 17.0. Подробнее: [TrollStore](https://github.com/opa334/TrollStore). Выбор Patched соответствует [рекомендациям базового проекта EeveeSpotify](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/Master/common_issues.md).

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
4. Включите трек с красной E и дождитесь загрузки оригинала (если он ещё не в кеше), затем синхронизации.

Для первой загрузки каталога нужен интернет.

## Как происходит подмена

**Поиск записи → Загрузка оригинала → Синхронизация → Подмена звука.**

> [!IMPORTANT]
> При первом прослушивании песни, оригинал которой ещё не сохранён на iPhone, подмена не происходит мгновенно. AntiCensor сначала скачивает файл целиком. Время ожидания зависит от скорости интернета, размера файла и доступности сервера. Пока оригинал загружается и синхронизируется, продолжает играть Spotify. Это нормальное поведение.

После загрузки твик сопоставляет звук двух записей и переключается на оригинал с текущего момента песни. При повторном прослушивании сохранённого трека повторное скачивание не требуется, но синхронизация всё равно необходима.

AntiCensor проверяет до трёх следующих треков и скачивает доступные замены по одной. В фоне предзагрузка зависит от данных, которые передаёт Spotify. Если их недостаточно, твик может использовать красные метки E на открытом экране очереди. В **Eevee → AntiCensor → Состояние → Предзагрузка** видно, сколько замен уже в кеше.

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
| Загрузка / процент и скорость | Скачивается оригинал; пока играет Spotify. |
| Синхронизация | Твик сопоставляет звук двух записей. |
| Сбой загрузки / Сбой аудио | Нажмите на статус, чтобы посмотреть причину. Если доступно, выберите «Повторить попытку». |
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

### Индикатор скорости загрузки

Начиная с beta.14 на обложке раскрытого плеера и в настройках AntiCensor отображаются прогресс загрузки оригинала, скорость и цветные полоски. Если сервер не сообщает размер файла, вместо процента отображается скачанный объём.

| Индикатор | Скорость скачивания |
| :---: | --- |
| ▫️▫️▫️▫️ | Ожидание первого замера |
| 🟥▫️▫️▫️ | Менее 128 КБ/с |
| 🟨🟨▫️▫️ | От 128 до 512 КБ/с (не включая 512) |
| 🟩🟩🟩▫️ | От 512 КБ/с до 1 МБ/с (не включая 1 МБ/с) |
| 🟩🟩🟩🟩 | От 1 МБ/с |

Это скорость скачивания текущего оригинала, а не уровень сигнала Wi-Fi или мобильной сети. При временной сетевой ошибке возможны автоматические повторные попытки; при доступном ручном повторе нажмите на статус и выберите «Повторить попытку».

### Демонстрация

https://github.com/user-attachments/assets/e9d61630-6452-4ab7-8a89-24e7c1366bb0

## Кеш замен

**Настройки Spotify → Eevee → AntiCensor → Кеш замен**

Загруженные оригиналы автоматически сохраняются на iPhone. Чем больше лимит кеша, тем больше песен можно хранить без повторного скачивания.

| Размер кеша | Примерная вместимость* |
| --- | ---: |
| **256 МБ (по умолчанию)** | ≈ 64 трека |
| 512 МБ | ≈ 128 треков |
| 1 ГБ | ≈ 256 треков |
| 2 ГБ | ≈ 512 треков |
| 4 ГБ | ≈ 1 024 трека |

\* Начальная оценка из расчёта 4 МБ на трек. Когда сохранено не менее пяти файлов и доступен их объём, твик рассчитывает вместимость по фактическому среднему размеру. Реальное число зависит от размеров оригиналов.

В меню «Кеш замен» отображаются **фактически занятый объём и число сохранённых аудиофайлов**, а рядом с каждым лимитом — примерное количество треков, которое в него поместится. При заполнении кеша или уменьшении его лимита удаляются наиболее давно использованные файлы, кроме защищённых в данный момент.

> [!TIP]
> Если часто слушаете одни и те же песни и на iPhone достаточно свободного места, увеличьте кеш. Это помогает сократить повторные загрузки оригиналов и расход трафика. Кеш AntiCensor не является самостоятельным офлайн-режимом Spotify.

## Обновления

| Действие в настройках | Что делает |
| --- | --- |
| Обновить каталог | Проверяет новые записи в источниках. Переустановка IPA не нужна. |
| Проверить обновления | Проверяет релизы твика на GitHub. Новая версия устанавливается вручную. |
| Telegram | Открывает канал со сборками и новостями. |
| О проекте → Ошибки и предложения | Открывает Telegram-чат поддержки. |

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

Красная E обозначает найденную запись. При первом прослушивании дождитесь скачивания оригинала и синхронизации до статуса «Подмена». Посмотрите индикатор скорости. Проверьте интернет, автоподмену, скорость 1×, отключённый кроссфейд и отсутствие песни в исключениях. После перемотки синхронизация может занять несколько секунд.

</details>

<details>
<summary><b>Почему оригинал загружается долго?</b></summary>

Первая загрузка зависит от скорости соединения, размера файла и сервера источника. Следите за процентом и цветными полосками на обложке. Пока файл загружается, Spotify продолжает играть. Если оригинал сохранился в кеше, при следующем воспроизведении повторная загрузка не нужна.

</details>

<details>
<summary><b>Как хранить больше оригинальных треков на iPhone?</b></summary>

Откройте Eevee → AntiCensor → Кеш замен и увеличьте лимит до 512 МБ, 1, 2 или 4 ГБ. В меню показаны занятый объём, текущее число сохранённых файлов и приблизительная вместимость каждого лимита. Это кеш оригинальных записей, а не отдельная офлайн-библиотека Spotify.

</details>

<details>
<summary><b>Почему у моей песни нет красной E?</b></summary>

Вероятно, подходящая запись ещё не найдена в каталоге. Попробуйте обновить каталог. AntiCensor не снимает цензуру с аудио самостоятельно и не может заменить каждую песню.

</details>

<details>
<summary><b>Подменяется не та версия песни</b></summary>

Откройте меню на обложке → «Исключить этот трек». Сообщите об ошибке в [чате проекта](https://t.me/EeveeAntiCensorChat), приложив ссылку на песню.

</details>

<details>
<summary><b>После установки приложение вылетает</b></summary>

Если вы встраивали `.deb` самостоятельно, убедитесь, что IPA была чистой, без повторно встроенных Eevee и AntiCensor. Проверьте совместимость и параметры подписи по [инструкции](docs/INSTALL.md).

</details>

<details>
<summary><b>Работает ли с Spotify Connect и CarPlay?</b></summary>

**Вывод звука:** антицензура работает при воспроизведении на iPhone, в том числе при выводе звука через Bluetooth и CarPlay. Если Spotify Connect воспроизводит звук непосредственно на другом устройстве, подмена там не работает.

**Приложение Spotify на экране CarPlay:** для появления приложения и доступа к его интерфейсу нужна подпись с соответствующими правами CarPlay (entitlements) в профиле либо установка через TrollStore с сохранёнными правами приложения. Обычный сертификат без этих прав не гарантирует отображение Spotify. Подробнее: [Apple CarPlay](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development) и [справка EeveeSpotify](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/Master/common_issues.md).

**Интерфейс AntiCensor в CarPlay** отдельно пока не разрабатывался и не тестировался. Поддержка вывода звука не означает, что статусы, метки E и меню AntiCensor доступны на экране автомобиля.

Для подмены поддерживается стерео 44,1 или 48 кГц, скорость 1× без наложения треков.

</details>

<details>
<summary><b>Нужен ли джейлбрейк?</b></summary>

Нет. Текущий пакет рассчитан на встраивание в IPA под сертификат, а не установку через менеджеры пакетов джейлбрейка.

</details>

## Поддержка

**[Telegram-чат — помощь, ошибки и предложения](https://t.me/EeveeAntiCensorChat)**

Все вопросы по работе твика, сообщения об ошибках и предложения отправляйте в чат проекта. [Канал](https://t.me/EeveeAntiCensor) предназначен для новостей и сборок.

Укажите версию iOS, Spotify и AntiCensor, способ установки, ссылку на проблемный трек (если применимо) и описание ошибки. Не публикуйте сертификаты, пароли и данные аккаунта.

## English overview

**EeveeAntiCensor — Spotify AntiCensor for iOS (iPhone).**

EeveeAntiCensor is an iOS tweak based on EeveeSpotifyReincarnated that automatically replaces censored Spotify tracks with matching uncensored recordings from community catalogs during playback. It synchronizes the recordings and keeps playback controls in Spotify. If no suitable recording is available or synchronization fails, Spotify audio continues playing.

- Compatibility: iOS 16.1+, Spotify 9.2.2, Eevee 7.5.1 included. No jailbreak required.
- Installation: use the appropriate prebuilt IPA for your signing method (Patched for certificate-based signing (Feather is the documented method; ESign and Scarlet are alternatives whose compatibility with this build is not confirmed), regular IPA for SideStore; Patched IPA for TrollStore on supported iOS versions), or inject the `.deb` into a clean compatible IPA using Feather.
- CarPlay: replacement audio works when playback is processed on the iPhone, including Bluetooth and CarPlay audio output. Displaying Spotify on the CarPlay screen requires a signing profile with CarPlay entitlements or a TrollStore installation retaining the required entitlements. The AntiCensor CarPlay interface has not been developed or tested. Remote Spotify Connect playback is not supported.
- Setup: Spotify Settings → Eevee → AntiCensor. Load the catalog, enable automatic replacement, disable crossfade and use 1× playback speed.
- Red E indicates a matching recording; green E in the mini-player indicates active replacement.
- First playback: if the original recording is not cached, the tweak downloads the entire file before synchronization. Download time depends on connection speed, file size and the source server. Spotify continues playing while the replacement is prepared.
- Download progress, transfer speed and colored signal bars are shown in the full player and AntiCensor settings. Error details and retry options are available when applicable.
- Replacement cache: 256 MB (default), 512 MB, 1 GB, 2 GB or 4 GB. Settings show actual storage usage and saved audio-file count, plus estimated track capacity for each limit. Cached originals can be reused without downloading again; this is not a standalone Spotify offline mode.

[IPA announcements and builds](https://t.me/EeveeAntiCensor) · [Tweak releases (.deb)](https://github.com/Roylax1337/EeveeAntiCensor/releases/latest) · [Installation guide (Russian)](docs/INSTALL.md) · [Telegram support and bug reports](https://t.me/EeveeAntiCensorChat)

## Разработка и источники

[Подробное описание всех функций](docs/FEATURES.md) · [Сборка из исходников](docs/BUILD.md) · [GitHub Actions](https://github.com/Roylax1337/EeveeAntiCensor/actions/workflows/feather.yml)

AntiCensor ищет соответствия по Spotify ID, названию, исполнителям и длительности, затем сверяет звук перед переключением. При неоднозначном результате продолжает играть Spotify. Подробности поиска, загрузки, кеша и других функций — в [FEATURES.md](docs/FEATURES.md).

<details>
<summary>Проекты и каталоги сообщества</summary>

- [EeveeSpotifyReincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated) — основа твика.
- [AntiCensor](https://github.com/vvertax/AntiCensor) и [AntiCensor Add-ons](https://github.com/Kochan29k/spotify-anticensor-addons) — расширения для ПК, каталоги и соответствия Spotify ID.
- [F_ckCensor](https://github.com/S4YN3X/F_ckCensor) — проект для Яндекс Музыки.
- [FckCensorData](https://github.com/Hazzz895/FckCensorData) и [FkCensorData](https://github.com/fcensor-data/FkCensorData) — базы сообщества.
- [Компоненты и лицензии](docs/BUILD.md#компоненты).

</details>

Независимый проект, не связанный со Spotify. Пакет включает изменения Eevee. [Правила Spotify](https://www.spotify.com/legal/user-guidelines/) ограничивают модификацию приложения. Использование требует соответствующих прав на приложение и записи. IPA, музыка и сертификаты в репозитории не распространяются.
