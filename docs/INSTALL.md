[← EeveeAntiCensor](../README.md)

# Встраивание .deb в чистую IPA

Минимальная версия по [требованиям Eevee 7.5.1](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/releases/tag/7.5.1) — iOS 16.1. Конкретная IPA и приложение для подписи могут требовать более новую iOS. Для беты выбрана Spotify 9.2.2.

**Текущий .deb предназначен только для подписи сертификатом через Feather (Patched).** В SideStore устанавливается готовая обычная IPA. Установка этого пакета через Sileo или Zebra не поддерживается.

Пакет включает Eevee и AntiCensor. Для [готовой IPA с обоими модулями](../README.md#установка) этот шаг не нужен.

## 1. Получение пакета

- **[Releases](https://github.com/Roylax1337/EeveeAntiCensor/releases/tag/v1.0.0-beta.2)** → **Assets** → файл `.deb`.
- **[Actions](https://github.com/Roylax1337/EeveeAntiCensor/actions/workflows/feather.yml)** → успешная сборка с зелёной отметкой → **Artifacts** → архив `EeveeAntiCensor-1.0.0-beta.10`. После входа в GitHub архив доступен три дня. В приложении «Файлы» ZIP распаковывается нажатием.
- **[Сборка на Mac](BUILD.md#на-mac)** из исходников.

Для установки нужен только `.deb`. Файл `.sha256` предназначен для проверки целостности.

## 2. Подпись через Feather

1. Импорт действующего сертификата и профиля подписи в [Feather](https://github.com/claration/feather). Данные подписи остаются на устройстве.
2. Импорт чистой IPA Spotify 9.2.2, пригодной для повторной подписи. Уже встроенные Eevee, AntiCensor или другие копии тех же библиотек могут вызвать вылет при запуске.
3. В параметрах подписи Spotify → **Tweaks** → добавление одного файла `EeveeAntiCensor-*.deb` выбранной версии. При обновлении также используется чистая IPA.
4. Настройки подключения твика по таблице ниже, затем **Sign → Install**.

| Параметр | Значение |
| --- | --- |
| Injection Folder | `Frameworks` |
| Injection Path | `@executable_path` |
| Inject into Extensions | Выключено |

[Первый запуск и проверка установки](../README.md#первый-запуск) · [Справка Eevee](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/Master/common_issues.md)
