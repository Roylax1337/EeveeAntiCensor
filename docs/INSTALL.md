[← EeveeAntiCensor](../README.md)

# Установка на iPhone

Минимальная версия по [требованиям Eevee 7.5.1](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/releases/tag/7.5.1) — iOS 16.1. Конкретная IPA и приложение для подписи могут требовать более новую iOS. Для беты выбрана Spotify 9.2.2.

## 1. Получение пакета

- **[Releases](https://github.com/Roylax1337/EeveeAntiCensor/releases)** → нужная версия → **Assets** → файл `.deb`, если релиз опубликован.
- **[Actions](https://github.com/Roylax1337/EeveeAntiCensor/actions/workflows/feather.yml)** → успешная сборка с зелёной отметкой → **Artifacts** → архив `EeveeAntiCensor-1.0.0-beta.1`. После входа в GitHub архив доступен три дня. В приложении «Файлы» ZIP распаковывается нажатием.
- **[Сборка на Mac](BUILD.md#на-mac)** из исходников.

Для установки нужен только `.deb`. Файл `.sha256` предназначен для проверки целостности.

## 2. Подпись через Feather

1. Импорт действующего сертификата и профиля подписи в [Feather](https://github.com/claration/feather). Данные подписи остаются на устройстве.
2. Импорт чистой IPA Spotify 9.2.2, пригодной для повторной подписи. Уже встроенные Eevee, AntiCensor или другие копии тех же библиотек могут вызвать вылет при запуске.
3. В параметрах подписи Spotify → **Tweaks** → добавление одного файла `EeveeAntiCensor-1.0.0-beta.1.deb`. При обновлении также используется чистая IPA.
4. Настройки подключения твика по таблице ниже, затем **Sign → Install**.

| Параметр | Значение |
| --- | --- |
| Injection Folder | `Frameworks` |
| Injection Path | `@executable_path` |
| Inject into Extensions | Выключено |

## 3. Первый запуск

**Настройки Spotify → Eevee → AntiCensor**. Внизу страницы отображается версия **1.0.0-beta.1**. Для первой загрузки каталога нужен интернет. Число записей в строке **Каталог** означает, что база готова. Нажатие открывает источник на GitHub.

Для работы подмены нужны **Автоподмена**, скорость **1×** и выключенный кроссфейд. Если выбрана неверная запись, в раскрытом плеере доступно **меню на обложке → Исключить этот трек**.

## Другие способы установки

[Инструкция Eevee](https://github.com/SideloadLabs/EeveeSpotifyReincarnated#installation) описывает установку готовой IPA. Для SideStore нужна уже подготовленная IPA со встроенным AntiCensor. Сам файл `.deb` в SideStore установить нельзя. Сторонние сборки Eevee могут не содержать AntiCensor.

[Совместимость и частые вопросы Eevee](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/Master/common_issues.md) · [Отчёт об ошибке](https://github.com/Roylax1337/EeveeAntiCensor/issues/new?template=beta.md)
