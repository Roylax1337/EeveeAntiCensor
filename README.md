<div align="center">

# EeveeAntiCensor — Spotify без цензуры на iPhone

**Антицензура для Spotify на iOS · IPA без джейлбрейка и DEB для Rootless / RootHide**

Автоматическая бесшовная подмена треков прямо в привычном плеере Spotify.

[English overview](#english-overview)

[![Скачать IPA](https://img.shields.io/badge/Скачать_IPA-Telegram-229ED9?style=for-the-badge&logo=telegram&logoColor=white)](https://t.me/EeveeAntiCensor)
[![Скачать IPA](https://img.shields.io/badge/Скачать_IPA-4PDA-3578B8?style=for-the-badge)](https://4pda.to/forum/index.php?showtopic=697113&view=findpost&p=146580948)
[![Релизы](https://img.shields.io/badge/GitHub-Релизы-24292f?style=for-the-badge&logo=github&logoColor=white)](https://github.com/Roylax1337/EeveeAntiCensor/releases)
[![Поддержка](https://img.shields.io/badge/Чат-Поддержка-229ED9?style=for-the-badge)](https://t.me/EeveeAntiCensorChat)

[![Версия](https://img.shields.io/github/v/release/Roylax1337/EeveeAntiCensor?label=EeveeAntiCensor)](https://github.com/Roylax1337/EeveeAntiCensor/releases/latest)
![iOS](https://img.shields.io/badge/iOS-16.1%2B-555)
![Spotify](https://img.shields.io/badge/Spotify-9.2.10-1DB954)
![Eevee](https://img.shields.io/badge/Eevee-7.6.0-555)

[Eevee](#возможности-eeveespotify) · [Антицензура](#возможности) · [Установка](#установка) · [Первый запуск](#первый-запуск) · [Интерфейс](#интерфейс) · [Кеш](#кеш-замен) · [Офлайн-замены](#офлайн-замены) · [Серые треки](#серые-треки-и-регион-аккаунта) · [FAQ](#faq)

</div>

## Что такое EeveeAntiCensor?

EeveeAntiCensor — твик антицензуры для Spotify на iOS на базе [EeveeSpotify](https://github.com/SideloadLabs/EeveeSpotifyReincarnated) с автоматической бесшовной подменой цензурированных треков на оригинальные версии. Если в каталоге сообщества есть подходящая запись, твик синхронизирует её и подменяет звук прямо во время воспроизведения. Песня продолжается с того же момента, а управление остаётся в Spotify.

Если подходящей записи нет или синхронизация не удалась, продолжает играть Spotify.

## [EeveeAntiCensor 1.0.0](https://github.com/Roylax1337/EeveeAntiCensor/releases/tag/v1.0.0)

**Что нового с beta.17**

- Spotify обновлён до 9.2.10, Eevee до 7.6.0. В IPA используется Pixie 1.5, ускорено автосохранение офлайн-замен.
- Улучшено распознавание треков с изменёнными названиями. Исправлено отображение красной E при прокрутке и в мини-плеере с Liquid Glass.
- При запуске и в настройках появилась проверка обновлений IPA со ссылкой на пост в Telegram.
- Добавлены резервные копии каталогов и переключение между настроенными источниками аудио.
- Добавлена аналитика.

## Возможности EeveeSpotify

EeveeAntiCensor не заменяет Eevee: это его сборка с дополнительным модулем антицензуры. В основе — [EeveeSpotifyReincarnated 7.6.0](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/releases/tag/7.6.0).

- Воспроизведение по запросу, управление очередью и перемотка.
- Тексты песен из LRCLIB, Genius, PetitLyrics и SpicyLyrics.
- 15-полосный эквалайзер, пресеты, настройка скорости и тональности.
- Настройки внешнего вида, Liquid Glass и фильтры главного экрана.
- Pixie Manager 1.5 в IPA отвечает за загрузки Spotify и управление офлайн-медиатекой. На Spotify 9.2.10 экспорт аудио в файлы недоступен. В DEB для джейлбрейка Pixie не входит.

AntiCensor добавляет поиск, синхронизацию, подмену и сохранение версий без цензуры. Для подмены используйте скорость 1× без кроссфейда. Некоторые серверные возможности Spotify остаются ограниченными.

[Исходный проект EeveeSpotifyReincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated) · [Возможности версии 7.6.0](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/releases/tag/7.6.0)

## Возможности

<table>
<tr><td width="50%" valign="top"><b>🎵 Бесшовная автоподмена</b><p>Автоматический поиск и подмена цензурированных треков на оригинальные версии.</p></td><td width="50%" valign="top"><b>🔄 Синхронизация</b><p>Продолжение песни с того же момента, в том числе после перемотки.</p></td></tr>
<tr><td valign="top"><b>⏩ Предзагрузка</b><p>Если Spotify передаёт очередь, твик заранее скачивает доступные замены для трёх ближайших треков.</p></td><td valign="top"><b>🎧 Привычное управление</b><p>Пауза, очередь, перемотка и экран блокировки работают через Spotify.</p></td></tr>
<tr><td valign="top"><b>🎚 Выбор источника</b><p>Переключение между автоподменой и обычным звуком Spotify.</p></td><td valign="top"><b>📌 Исключения</b><p>Отключение подмены для отдельных песен с сохранением выбора.</p></td></tr>
<tr><td valign="top"><b>🔴 Метки треков</b><p>Красная E помогает увидеть, для каких песен доступна замена.</p></td><td valign="top"><b>📚 Обновление каталога</b><p>Автоматическая проверка базы и ручное обновление в настройках.</p></td></tr>
<tr><td valign="top"><b>📶 Индикатор загрузки</b><p>Прогресс скачивания оригинала, текущая скорость и цветные полоски сигнала.</p></td><td valign="top"><b>💾 Кеш оригиналов</b><p>Сохранение загруженных записей на iPhone. Настраиваемый лимит от 256 МБ до 4 ГБ.</p></td></tr>
<tr><td valign="top"><b>🔎 Умный поиск</b><p>Учёт разных написаний имён артистов, совместных треков и версий песен.</p></td><td valign="top"><b>🛠 Диагностика</b><p>Понятная причина сбоя и повторная загрузка, когда это возможно.</p></td></tr>
<tr><td valign="top"><b>📥 Офлайн-замены</b><p>Постоянное сохранение оригиналов отдельно от кеша.</p></td><td valign="top"><b>🔄 Автосохранение загрузок</b><p>Поиск и сохранение доступных замен для уже скачанных в Spotify треков через функцию загрузок Eevee (Pixie).</p></td></tr>
</table>

## Установка

**Версия 1.0.0** · iOS 16.1+ · Spotify 9.2.10 · Eevee 7.6.0. В [сборке IPA](docs/BUILD.md) используется Pixie 1.5, также доступен вариант для Spotify 9.2.2. Для готовой IPA джейлбрейк не нужен. Для DEB нужен соответствующий джейлбрейк. Конкретный установщик может требовать более новую iOS.

### Какой файл выбрать?

| Ваш способ установки | Что скачать |
| --- | --- |
| Подпись сертификатом: Feather, ESign, Scarlet и другие | Готовая IPA с пометкой **Patched** |
| SideStore или AltStore | Готовая IPA с пометкой **NoPatch** |
| [TrollStore](https://github.com/opa334/TrollStore) | Готовая IPA с пометкой **Patched** |
| Джейлбрейк Rootless | [DEB Rootless 1.0.0](https://github.com/Roylax1337/EeveeAntiCensor/releases/download/v1.0.0/com.roylax1337.eeveeanticensor_1.0.0_iphoneos-arm64.deb) (`iphoneos-arm64`) |
| Джейлбрейк RootHide | [DEB RootHide 1.0.0](https://github.com/Roylax1337/EeveeAntiCensor/releases/download/v1.0.0/com.roylax1337.eeveeanticensor_1.0.0_iphoneos-arm64e-roothide.deb) (`iphoneos-arm64e`) |

**Чем подписать IPA?** [Feather](https://github.com/claration/feather) — основной способ, для которого подготовлена инструкция. [ESign](https://www.enqapp.com/en/) и [Scarlet](https://github.com/DebianArch64/ScarletGuide/blob/main/scarlet/certificates-developer-login.md) — другие примеры приложений для подписи собственным сертификатом (`.p12` и `.mobileprovision`). Можно использовать и другие установщики с такой возможностью, но совместимость конкретной сборки с каждым из них не подтверждена.

**Готовые IPA** — в [Telegram](https://t.me/EeveeAntiCensor) и на [4PDA](https://4pda.to/forum/index.php?showtopic=697113&view=findpost&p=146580948). **DEB для джейлбрейка** — в [GitHub Releases](https://github.com/Roylax1337/EeveeAntiCensor/releases).

[**Собрать IPA или DEB в своём форке**](docs/BUILD.md#github-actions) можно через GitHub Actions прямо с телефона. Собственный Mac не нужен.

> [!IMPORTANT]
> **DEB предназначены только для джейлбрейка.** В каждом пакете уже есть Eevee. Встраивание в IPA не поддерживается. В DEB доступны подмена, ручное сохранение замен и сохранение при прослушивании. Для массового сохранения по списку загрузок Spotify требуется IPA с Pixie.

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

В SideStore откройте My Apps → + и выберите IPA с пометкой **NoPatch**. Отдельно `.deb` не добавляется.

</details>

<details>
<summary><b>TrollStore — установка готовой IPA</b></summary>

Скачайте готовую **Patched IPA** из [Telegram](https://t.me/EeveeAntiCensor) или с [4PDA](https://4pda.to/forum/index.php?showtopic=697113&view=findpost&p=146580948), откройте файл через TrollStore и подтвердите установку. Сертификат, повторная подпись и отдельный `.deb` не нужны.

TrollStore подходит только для поддерживаемых версий iOS. С учётом требований EeveeAntiCensor (iOS 16.1+) это iOS 16.1–16.6.1, 16.7 RC (20H18) и 17.0. Подробнее: [TrollStore](https://github.com/opa334/TrollStore). Выбор Patched соответствует [рекомендациям базового проекта EeveeSpotify](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/Master/common_issues.md).

</details>

<details>
<summary><b>Rootless / RootHide — установка DEB</b></summary>

Для Spotify 9.2.10 установите один пакет из таблицы через менеджер пакетов своего джейлбрейка. Если уже установлен отдельный Eevee, сначала удалите его. Файлы `.sha256` нужны только для проверки целостности. [Подробности и зависимости](docs/INSTALL.md).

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

AntiCensor проверяет до трёх следующих треков и скачивает доступные замены по одной. В фоне предзагрузка зависит от данных, которые передаёт Spotify. Если их недостаточно, твик может использовать красные метки E на открытом экране очереди.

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

На обложке раскрытого плеера и в настройках AntiCensor отображаются прогресс загрузки оригинала, скорость и цветные полоски. Если сервер не сообщает размер файла, вместо процента отображается скачанный объём.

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

## Офлайн-замены

**Настройки Spotify → Eevee → AntiCensor → Офлайн-замены**

Слушайте скачанные в Spotify песни без цензуры даже без интернета: AntiCensor сохраняет доступные оригиналы в отдельном хранилище. Они остаются после очистки кеша AntiCensor и не ограничиваются его лимитом 4 ГБ.

> [!IMPORTANT]
> Для офлайн-прослушивания сам трек должен быть скачан в Spotify, а подходящая замена — сохранена в AntiCensor. Подмена по-прежнему требует синхронизации звука. Для массового сохранения нужна работающая функция загрузок Eevee (Pixie Manager 1.5). В DEB Rootless / RootHide она не входит: ручное сохранение и сохранение при прослушивании доступны, массовое сохранение загрузок — нет.

### Как скачать замены для всей офлайн-библиотеки?

1. Скачайте нужные плейлисты или альбомы штатной кнопкой Spotify с работающей функцией загрузок Eevee.
2. Откройте **Офлайн-замены**, оставив автоподмену включённой.
3. Нажмите **Проверить список Pixie**. Проверка не скачивает аудио.
4. После успешной проверки нажмите **Скачать доступные замены** и дождитесь завершения.
5. Включите **Автосохранение загрузок**, если хотите, чтобы твик повторно проверял библиотеку и сохранял новые доступные замены.

Не нужно заново скачивать весь плейлист: AntiCensor пропускает уже сохранённые записи и исключения, а файлы из обычного кеша использует без повторной загрузки.

| Настройка | Что делает |
| --- | --- |
| Сохранить текущую замену | Вручную сохраняет текущую запись из кеша плеера. |
| Сохранять при прослушивании | Сохраняет успешно подменённые треки, даже если они не скачаны в Spotify. |
| Автосохранение загрузок | Проверяет скачанные в Spotify треки и сохраняет недостающие доступные замены. Нужна работающая функция загрузок Eevee. |
| Только по Wi-Fi | Ограничивает массовую загрузку, но не обычную загрузку текущей песни. По умолчанию включено. |

Оба режима автосохранения по умолчанию выключены и работают независимо. Если нужно только поддерживать офлайн-библиотеку Spotify, достаточно **Автосохранения загрузок**.

<details>
<summary><b>Скриншоты офлайн-замен</b></summary>

| Сохранённые замены | Проверка загрузок Spotify |
| :---: | :---: |
| <img src="docs/screenshots/offline-saved.png" width="320" alt="Сохранённые офлайн-замены AntiCensor"> | <img src="docs/screenshots/offline-downloads.png" width="320" alt="Автосохранение и проверка загрузок Pixie"> |

</details>

<details>
<summary><b>Новые треки, Wi-Fi и управление хранилищем</b></summary>

- При включённом автосохранении AntiCensor сверяет список при запуске, при возвращении в Spotify и после уведомления о загрузке. Пока Spotify активен, AntiCensor дополнительно сверяет ID примерно раз в 30 секунд. Новые треки обрабатываются после появления в списке Pixie. Воспроизведение имеет приоритет.
- Если Wi-Fi отключается во время массовой загрузки с включённым ограничением, проверка останавливается. При включённом автосохранении возвращение Wi-Fi запускает новую проверку; иначе её можно запустить вручную.
- В меню видны количество сохранённых замен, занятое место и ход проверки: проверено, новых, ошибок. «Новых» — число сохранённых замен за текущую проверку.
- **Удалить сохранённые замены** очищает отдельное хранилище и выключает оба режима автосохранения. Обычный кеш и скачанные в Spotify треки остаются.

</details>

[Подробности реализации](docs/FEATURES.md#офлайн-замены--beta17).

## Обновления

При запуске Spotify сборка IPA проверяет публикации в [@EeveeAntiCensor](https://t.me/EeveeAntiCensor). Если вышла новая версия, в настройках Eevee рядом с AntiCensor появляется её номер. Строка **«Доступно обновление»** внутри раздела открывает пост со сборками. Скачивание и установка выполняются вручную.

| Действие в настройках | Что делает |
| --- | --- |
| Обновить каталог | Проверяет новые записи в источниках. Переустановка IPA не нужна. |
| Проверить обновления | Повторяет проверку IPA в Telegram. Для DEB проверяет GitHub Releases. |
| Telegram | Открывает канал со сборками и новостями. |
| О проекте → Ошибки и предложения | Открывает Telegram-чат поддержки. |

Автоматическая проверка каталога выполняется при запуске Spotify, если с последнего полного обновления прошло 12 часов.

## FAQ

### Как убрать цензуру в Spotify на iPhone?

EeveeAntiCensor автоматически заменяет цензурированные треки на подходящие версии без цензуры из каталогов сообщества прямо во время воспроизведения. Для работы установите совместимую IPA, загрузите каталог и включите автоподмену. Джейлбрейк не требуется. [Инструкция по установке](#установка).

### Можно ли слушать трек без цензуры, если оригинала нет в Spotify?

Да, если подходящая запись доступна в поддерживаемом внешнем каталоге. Если записи нет или синхронизация не удалась, продолжает играть Spotify. Твик не восстанавливает вырезанные слова самостоятельно.

### Где скачать Spotify с антицензурой для iOS?

Готовые сборки EeveeAntiCensor для iPhone доступны в двух официальных источниках:

- [Telegram — EeveeAntiCensor](https://t.me/EeveeAntiCensor)
- [4PDA — EeveeAntiCensor](https://4pda.to/forum/index.php?showtopic=697113&view=findpost&p=146580948)

В [GitHub Releases](https://github.com/Roylax1337/EeveeAntiCensor/releases) публикуются DEB для Rootless / RootHide.

### Серые треки и регион аккаунта

Если **большинство треков** стало серым и не запускается, проверьте страну аккаунта Spotify.

1. Подключитесь к VPN выбранной страны.
2. Откройте [страницу профиля Spotify](https://www.spotify.com/account/profile/) и войдите в аккаунт.
3. Выберите **Edit profile**, прокрутите вниз до **Country or region**.
4. Укажите страну, соответствующую выбранному региону подключения, и нажмите **Save profile**.
5. Откройте Spotify и дождитесь подключения к сервису.

**Чтобы не менять страну повторно:** после первоначальной настройки пользователи советуют хотя бы раз в 14 дней открывать Spotify с VPN той же страны, которая указана в профиле. Дождитесь подключения приложения; затем VPN можно отключить. Если сессия активна, специально выходить из аккаунта и входить заново не нужно. По отзывам пользователей, регулярное подключение помогает избежать повторного запроса региона, однако Spotify не подтверждает этот способ и не гарантирует результат.

**Важно:** Spotify официально не поддерживает VPN — он может вызывать ошибки входа или воспроизведения. Для Spotify Free действует ограничение на использование аккаунта в другой стране до 14 дней. При смене страны Premium может потребоваться способ оплаты, выпущенный в новой стране; для аккаунтов, созданных через Apple или Facebook, также проверьте регион этих сервисов.

Если серыми остаются **отдельные песни**, причина может быть в региональных лицензиях, настройках Explicit, скрытых треках или недоступности конкретной записи. Проверьте воспроизведение в веб-плеере Spotify и настройки контента.

AntiCensor не меняет регион аккаунта и не снимает ограничения самого Spotify. Сначала трек должен воспроизводиться в Spotify.

Подробнее: [официальная справка Spotify о стране аккаунта](https://support.spotify.com/article/country-region-settings/) · [почему песни отображаются серыми](https://community.spotify.com/forum/en/kb/articles/964-song-episode-greyed-out-this-content-is-not-available) · [позиция Spotify по VPN](https://community.spotify.com/forum/en/discussion/5424662/can-we-get-an-answer-why-vpn-services-are-not-supported-by-the-desktop-app-anymore).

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

Откройте Eevee → AntiCensor → Кеш замен и увеличьте лимит до 512 МБ, 1, 2 или 4 ГБ. В меню показаны занятый объём, текущее число сохранённых файлов и приблизительная вместимость каждого лимита. Это временный кеш. Для постоянного хранения используйте [Офлайн-замены](#офлайн-замены).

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

Убедитесь, что выбрана подходящая сборка для вашего способа установки. Для IPA проверьте подпись; для DEB — тип джейлбрейка, зависимости и отсутствие второй копии Eevee. См. [инструкцию](docs/INSTALL.md).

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

Для готовых IPA — нет. Для пакетов DEB — да, требуется Rootless или RootHide.

</details>

## Поддержка

**[Telegram-чат — помощь, ошибки и предложения](https://t.me/EeveeAntiCensorChat)**

Все вопросы по работе твика, сообщения об ошибках и предложения отправляйте в чат проекта. [Telegram-канал](https://t.me/EeveeAntiCensor) предназначен для новостей и сборок. Готовые IPA также доступны в [официальном посте проекта на 4PDA](https://4pda.to/forum/index.php?showtopic=697113&view=findpost&p=146580948).

Укажите версию iOS, Spotify и AntiCensor, способ установки, ссылку на проблемный трек (если применимо) и описание ошибки. Не публикуйте сертификаты, пароли и данные аккаунта.

## English overview

**EeveeAntiCensor — Spotify AntiCensor for iOS (iPhone).**

EeveeAntiCensor is an iOS tweak based on EeveeSpotifyReincarnated that automatically and seamlessly replaces censored Spotify tracks with matching uncensored recordings from community catalogs during playback. It synchronizes the audio in real time and preserves Spotify's native playback controls. If no suitable recording is available or synchronization fails, Spotify audio continues playing.

- [Release 1.0.0](https://github.com/Roylax1337/EeveeAntiCensor/releases/tag/v1.0.0) targets iOS 16.1+, Spotify 9.2.10 and Eevee 7.6.0. The IPA workflow also supports Spotify 9.2.2. Prebuilt IPAs run without a jailbreak. DEB packages require the matching jailbreak.
- Base tweak: [EeveeSpotifyReincarnated 7.6.0](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/releases/tag/7.6.0) provides playback and queue controls, custom lyrics, a 15-band equalizer, speed/pitch controls and UI customization. Eevee also supports native downloads and offline-library management through its Pixie Manager 1.5 feature, when available in the build. AntiCensor adds uncensored replacement playback and storage.
- Use **Patched** for certificate signing with Feather or for TrollStore on supported iOS versions. Use **NoPatch** for SideStore or AltStore. Jailbroken devices require the matching **Rootless** or **RootHide** package. DEBs already include Eevee and do not support IPA injection.
- CarPlay: replacement audio works when playback is processed on the iPhone, including Bluetooth and CarPlay audio output. Displaying Spotify on the CarPlay screen requires a signing profile with CarPlay entitlements or a TrollStore installation retaining the required entitlements. The AntiCensor CarPlay interface has not been developed or tested. Remote Spotify Connect playback is not supported.
- Setup: Spotify Settings → Eevee → AntiCensor. Load the catalog, enable automatic replacement, disable crossfade and use 1× playback speed.
- Red E indicates a matching recording; green E in the mini-player indicates active replacement.
- First playback: if the original recording is not cached, the tweak downloads the entire file before synchronization. Download time depends on connection speed, file size and the source server. Spotify continues playing while the replacement is prepared.
- Download progress, transfer speed and colored signal bars are shown in the full player and AntiCensor settings. Error details and retry options are available when applicable.
- Replacement cache: 256 MB (default), 512 MB, 1 GB, 2 GB or 4 GB. Settings show actual storage usage and saved audio-file count, plus estimated track capacity for each limit. Cached originals can be reused without downloading again; this is not a standalone Spotify offline mode.
- Offline replacements are saved separately from the temporary cache. With Eevee’s native-download feature (Pixie Manager 1.5), scan actually downloaded Spotify tracks and save missing replacements manually or automatically. Keep-on-playback also works for tracks not downloaded in Spotify. Spotify tracks must also be playable offline, and replacement audio must still synchronize. Rootless / RootHide DEBs do not include Eevee’s native-download feature, so bulk and automatic saving from the download list are unavailable there. Manual saving and keep-on-playback remain available.

**Download IPA:** [Telegram](https://t.me/EeveeAntiCensor) · [4PDA](https://4pda.to/forum/index.php?showtopic=697113&view=findpost&p=146580948)

[Tweak releases (.deb)](https://github.com/Roylax1337/EeveeAntiCensor/releases) · [Installation guide (Russian)](docs/INSTALL.md) · [Build in a personal fork (Russian)](docs/BUILD.md#github-actions) · [Telegram support and bug reports](https://t.me/EeveeAntiCensorChat)

## Разработка и источники

[Подробное описание всех функций](docs/FEATURES.md) · [Сборка из исходников](docs/BUILD.md) · [GitHub Actions](https://github.com/Roylax1337/EeveeAntiCensor/actions)

AntiCensor ищет соответствия по Spotify ID, названию, исполнителям и длительности, затем сверяет звук перед переключением. При неоднозначном результате продолжает играть Spotify. Подробности поиска, загрузки, кеша, офлайн-замен и других функций — в [FEATURES.md](docs/FEATURES.md).

Если для записи настроено несколько [аудиохранилищ](catalog/README.md#аудиохранилища), при недоступности первого AntiCensor автоматически пробует следующее. Адреса обновляются вместе с настройками каталога.

<details>
<summary>Проекты и каталоги сообщества</summary>

- [EeveeSpotifyReincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated) — основа твика.
- [AntiCensor](https://github.com/vvertax/AntiCensor) и [AntiCensor Add-ons](https://github.com/Kochan29k/spotify-anticensor-addons) — расширения для ПК, каталоги и соответствия Spotify ID.
- [F_ckCensor](https://github.com/S4YN3X/F_ckCensor) — проект для Яндекс Музыки.
- [FckCensorData](https://github.com/Hazzz895/FckCensorData) и [FkCensorData](https://github.com/fcensor-data/FkCensorData) — базы сообщества.
- [Компоненты и лицензии](docs/BUILD.md#компоненты).

</details>

## Статистика использования

В сборках с этой функцией статистика включена по умолчанию. Она нужна только для разработки и поддержки AntiCensor. Число активных установок за день, неделю и месяц помогает оценить возможную нагрузку на каталог. Сведения о версиях помогают планировать обновления. Отключение в **Spotify → Eevee → AntiCensor → Конфиденциальность → Счётчик установок** не влияет на музыку, Pixie и обновления каталога.

После подключения сервера при одной из проверок каталога в сутки передаются версия твика и интервал с предыдущей отметки (первая отметка, 1–29 дней или 30+). Аккаунт Spotify, ID устройства и история прослушивания в статистику не входят. При соединении Cloudflare видит IP-адрес. Без настроенного сервера статистика не отправляется. [Как устроен подсчёт и какие данные сохраняются](analytics/README.md).

**Usage statistics** are on by default in builds with this feature. Once a server is configured, one catalog check per UTC day can include the tweak version and days since the previous report (first, 1–29, or 30+). These totals are used only to develop and maintain AntiCensor. They help plan updates and estimate demand for the catalog. The counter does not measure network traffic. No Spotify account, device ID or listening history is sent for statistics. Cloudflare sees connection IPs. Disable it in **Eevee → AntiCensor → Конфиденциальность → Счётчик установок** without affecting playback or catalog updates.

---

Независимый проект, не связанный со Spotify. Пакет включает изменения Eevee. [Правила Spotify](https://www.spotify.com/legal/user-guidelines/) ограничивают модификацию приложения. Использование требует соответствующих прав на приложение и записи. IPA, музыка и сертификаты в репозитории не распространяются.
