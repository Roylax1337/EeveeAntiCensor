[← EeveeAntiCensor](../README.md)

# Сборка EeveeAntiCensor

Номер версии берётся из [VERSION](../VERSION). Для 1.0.0 доступны два ручных сценария сборки. Каждый создаёт два варианта пакета.

| Вариант | Назначение | Функция загрузок Eevee |
| --- | --- | --- |
| Patched IPA | Подпись сертификатом, TrollStore | Включается при сборке IPA |
| NoPatch IPA | SideStore | Включается при сборке IPA |
| Rootless DEB | Джейлбрейк Rootless | Не входит |
| RootHide DEB | Джейлбрейк RootHide | Не входит |

Пакеты для джейлбрейка включают Eevee и AntiCensor, но не предназначены для встраивания в IPA. Промежуточный пакет для сборки IPA не публикуется как установочный DEB. См. [установку](INSTALL.md).

## GitHub Actions

### Сборка в личном форке

GitHub запускает сборку на macOS. Управлять ей можно из браузера на телефоне. Запуск и повтор доступны владельцу личного публичного форка из ветки `main`. Для доступа к исходникам достаточно стандартных прав на чтение.

1. Откройте [создание форка](https://github.com/Roylax1337/EeveeAntiCensor/fork), выберите личный аккаунт и нажмите **Create fork**. Если форк уже есть, обновите его через **Sync fork → Update branch**.
2. Откройте **Actions** в своём форке. Если GitHub попросит, нажмите **I understand my workflows, go ahead and enable them**.
3. На телефоне откройте список **All workflows**. Выберите **Build IPA** или **Build DEB (Rootless + RootHide)** и нажмите **Run workflow**. Оставьте ветку `main`.
   - **IPA** — выберите версию Spotify в `spotify_version` (по умолчанию 9.2.10). В `ipa_url` укажите прямую публичную HTTPS-ссылку на чистую IPA этой версии, которую разрешено использовать и распространять. Для закрытой ссылки используйте секрет по инструкции ниже. В `ipa_sha256` можно указать контрольную сумму исходного файла. Твик собирается из исходников форка, отдельная ссылка на DEB не нужна.
   - **DEB** — дополнительные поля, IPA и секреты не нужны. Сборка создаст оба пакета для джейлбрейка.
4. Подтвердите **Run workflow**. После успешного завершения откройте запуск и прокрутите страницу до **Artifacts**.
5. Для IPA скачайте архив `EeveeAntiCensor-IPA-…` с вариантами Patched и NoPatch. Для DEB выберите архив с окончанием `rootless` или `roothide`. Распакуйте ZIP перед [установкой](INSTALL.md).

> [!IMPORTANT]
> В публичном форке артефакты доступны другим пользователям GitHub после входа в аккаунт. Срок хранения составляет три дня. Секрет защищает только адрес исходного файла. Для непубличной сборки подходит локальный запуск на Mac.

### Закрытая ссылка на исходную IPA

В своём форке откройте **Settings → Secrets and variables → Actions → New repository secret**. Укажите имя `SPOTIFY_IPA_URL` и прямую HTTPS-ссылку в поле **Secret**. Нажмите **Add secret**. Секреты исходного репозитория в форк не копируются.

Оставьте поле `ipa_url` пустым, иначе сборка использует значение из формы. При смене версии Spotify проверьте ссылку в секрете. Если версия исходной IPA отличается от выбранной, проверка остановится до установки инструментов.

### Что делает сборка

В основном репозитории действуют те же условия запуска. Обновление ветки `main` само по себе не запускает сборку. Сценарии не создают тег или релиз. При локальном запуске версию Spotify задаёт переменная `SPOTIFY_VERSION`.

[build_ipa.sh](../scripts/build_ipa.sh) использует одну закреплённую ревизию [Eevee 7.6.0 и Pixie 1.5](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/releases/tag/7.6.0) для обеих IPA.

| Spotify | Режим Pixie |
| --- | --- |
| **9.2.10** | Универсальный режим [из сборки Eevee](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/741d761624f18db948d0f7fff11d8681d6712b31/.github/workflows/buildpatched.yml#L165). Экспорт аудио в файлы недоступен. Предупреждения Pixie видны в журнале сборки. |
| 9.2.2 | Профиль для сборки 920202587 с фиксированным UUID. |

[verify_ipa.py](../scripts/verify_ipa.py) сверяет версию, номер сборки и UUID обеих IPA с исходным файлом. Для каждого варианта проверяются режим и версия Pixie, ревизия Eevee, контрольная сумма из отчёта и наличие исходников для повторной сборки. Patched отличается подключением `zxPluginsInject.dylib`. В **Artifacts** отдельно сохраняются IPA с `SHA256SUMS.txt` и отчёты с исходниками Pixie. Проверка файлов не подтверждает работу загрузок на устройстве.

Для DEB [macos_package.sh](../scripts/macos_package.sh) использует соответствующую схему Theos. [verify_package.py](../scripts/verify_package.py) проверяет состав, архитектуру, версию, идентификатор пакета и зависимости. Пакеты используют идентификатор `com.roylax1337.eeveeanticensor`, архитектуры `iphoneos-arm64` (Rootless) и `iphoneos-arm64e` (RootHide). Проверка пакета не заменяет тест на iPhone.

## Публикация IPA в Telegram

Имена файлов формируются из [VERSION](../VERSION). Для версии 1.0.0 это `Patched_EeveeAntiCensor-1.0.0.ipa` и `NoPatch_EeveeAntiCensor-1.0.0.ipa`. При выпуске новой версии номер увеличивается до сборки. Повторная публикация с тем же номером не вызывает уведомления.

Оба варианта удобно публиковать одним постом в [@EeveeAntiCensor](https://t.me/EeveeAntiCensor). Telegram иногда скрывает имена вложений в веб-версии. Для распознавания достаточно добавить в начало подписи к самим файлам такую строку с номером из `VERSION`.

```text
🎧 EeveeAntiCensor 1.0.0 · IPA #release
```

При доступной веб-ленте проверяются имена документов и подписи. Если Telegram показывает только профиль канала, проверка продолжает с последнего известного публичного поста. Поиск ограничен восемью страницами за проверку и тремя пропусками подряд. После большого перерыва в нумерации помогает прямая ссылка на пост с IPA в описании канала. Бот и ключ Telegram не требуются.

Для проверки опубликованного поста доступна команда `.build/updates-test --telegram` после компиляции теста из раздела ниже. Она выводит версию и ссылку на найденную публикацию без загрузки IPA. В CI используются только локальные примеры.

## На Mac

Нужны полный Xcode 26.3 с iPhoneOS SDK, Metal Toolchain, Git, Homebrew и Python 3.12+ с поддержкой `tarfile.data_filter`. Перед сборкой завершите первый запуск Xcode. Путь к проекту должен быть без пробелов.

В GitHub Actions только аудиотест `tests/render.py` использует Xcode 26.6. На macOS 26.4 и новее AddressSanitizer из Xcode 26.3 может [зависать при запуске](https://github.com/llvm/llvm-project/issues/200447). Для локальной проверки на этих версиях macOS подойдёт Xcode 26.4.1 или новее.

```sh
git clone https://github.com/Roylax1337/EeveeAntiCensor.git
cd EeveeAntiCensor
brew install make dpkg ldid python
export PATH="$(brew --prefix make)/libexec/gnubin:$(brew --prefix)/bin:$PATH"
export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
xcrun --sdk iphoneos metal --version || xcodebuild -downloadComponent MetalToolchain
```

Путь к Xcode задаёт `DEVELOPER_DIR`. Для каждой сборки используйте новый выходной каталог. Сценарий сам его создаст.

```sh
mkdir -p .build
bash scripts/macos_package.sh "$PWD/.build/rootless-$(date +%Y%m%d-%H%M%S)" rootless
bash scripts/macos_package.sh "$PWD/.build/roothide-$(date +%Y%m%d-%H%M%S)" roothide
```

Результаты находятся в `verified/` соответствующей сборки. Для проверки контрольной суммы выполните `shasum -a 256 -c` с именем файла `.deb.sha256` в каталоге, где находятся оба файла. Совпадение контрольной суммы подтверждает целостность, а не совместимость с конкретным устройством.

## Проверка обновлений Eevee

Версия Eevee, ревизия Git и контрольная сумма архива задаются в [prepare_eevee.py](../scripts/prepare_eevee.py). Сборка использует закреплённые исходники. Проверить новую версию до переключения можно без Xcode на распакованных исходниках Eevee:

```sh
python3 scripts/prepare_eevee.py --check-source /path/to/EeveeSpotifyReincarnated
python3 scripts/prepare_eevee.py --check-source /path/to/EeveeSpotifyReincarnated --native
python3 -m unittest discover -s tests -p 'test_*.py'
```

Первые две команды проверяют встраивание в отдельной временной копии для IPA и DEB. Третья проверяет в том числе разметку пакетов на локальных тестовых данных. Для проверки DEB нужен `dpkg-deb`. При изменении обязательной точки подключения выводятся имя файла и проблемный фрагмент. Для IPA с Pixie обязательны интерфейсы списка загрузок и метаданных. При их отсутствии сборка останавливается. Для DEB предусмотрена работа без этих интерфейсов. Компиляция и тест на устройстве выполняются отдельно.

Все обращения к интерфейсу загрузок Eevee собраны в [EACLibrary.m](../Sources/EACLibrary.m). Модуль читает только список скачанных треков и метаданные. Доступность проверяется по ответу на запрос списка, без обращения к меню. Он не загружает дополнительный модуль, не управляет его настройками и не обращается к файлам Spotify. Перед упаковкой выполняются проверки обоих вариантов подключения, отмены и повторных ответов. Готовая библиотека проверяется на отсутствие обязательной зависимости от Pixie.

## Компоненты

| Компонент | Роль в сборке |
| --- | --- |
| [EeveeSpotifyReincarnated 7.6.0](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/tree/741d761624f18db948d0f7fff11d8681d6712b31) | Основа твика, функции воспроизведения, интерфейса и загрузок. [Лицензия](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/741d761624f18db948d0f7fff11d8681d6712b31/LICENSE). |
| [Theos](https://github.com/theos/theos/tree/bdd2cd1d2fb7b749d43e4bd97df2e36fa2343bdd) и [RootHide Theos](https://github.com/roothide/theos/tree/34f8cfeed8276626a5fcc55b205b10c9f0f1b7fc) | Сборка твика и пакетов соответствующих схем. |
| [Orion](https://github.com/theos/orion) | Eevee 7.6.0 включает Orion в DEB. Для IPA используется та же версия из Cyan. Контрольные суммы проверяет [prepare_orion.py](../scripts/prepare_orion.py). |
| [Apple SwiftProtobuf](https://github.com/apple/swift-protobuf) | Библиотека собирается под именем `EeveeSwiftProtobuf`, чтобы избежать конфликта с Spotify. |
| [Facebook fishhook](https://github.com/facebook/fishhook) | Копия из Eevee входит в zxPluginsInject для Patched. |
| [Cyan](https://github.com/asdfzxcvbn/pyzule-rw) и [ipapatch](https://github.com/asdfzxcvbn/ipapatch) | Инструменты сборки IPA. |

Закреплённые версии зависимостей и контрольные суммы указаны в [macos_package.sh](../scripts/macos_package.sh), [prepare_eevee.py](../scripts/prepare_eevee.py) и сценариях Actions. Источники записей перечислены в [README](../README.md#разработка-и-источники). Минимальная заявленная версия системы — iOS 16.1; значения меньших версий в параметрах отдельных модулей не означают совместимость всей сборки с ними.

## Проверка исходников

Перед сборкой сценарий выполняет проверки исходников и регрессионные тесты. Для локального теста ядра нужны C11 и libm. Для подготовки исходников нужен Python с `tarfile.data_filter`. Для проверки интерфейса нужны Clang, Swift и iPhoneOS SDK. На Linux переменная `IOS_SDK` должна содержать абсолютный путь к SDK.

```sh
mkdir -p .build
cc -std=c11 -O2 -Wall -Wextra -Werror -I Sources Sources/EACSync.c tests/sync.c -lm -o .build/sync
.build/sync
cc -std=c11 -O2 -Wall -Wextra -Werror -I Sources tests/player.c -lm -o .build/player
.build/player
swiftc Sources/EACUpdates.swift tests/updates.swift -o .build/updates-test
.build/updates-test
rev=$(python3 scripts/prepare_eevee.py --revision)
curl -fsSL "https://codeload.github.com/SideloadLabs/EeveeSpotifyReincarnated/tar.gz/$rev" -o .build/eevee.tar.gz
python3 scripts/prepare_eevee.py .build/eevee.tar.gz --output .build/staged
bash scripts/check_ios_sources.sh .build/staged
bash scripts/check_observer.sh .build/staged
python3 tests/render.py .build/staged
```

Для отдельной проверки поиска на macOS:

```sh
clang -fobjc-arc -framework Foundation -I Sources Sources/EACCatalog.m tests/catalog.m -o .build/catalog-test
.build/catalog-test
clang -fobjc-arc -framework Foundation -I Sources Sources/EACStorage.m tests/storage.m -o .build/storage-test
.build/storage-test
```

Проверки офлайн-хранилища и интерфейса загрузок — [tests/offline.m](../tests/offline.m) и [tests/library.m](../tests/library.m). Дополнительные сценарии — в [tests](../tests). Для проверки отображения на локальном снимке каталога:

```sh
clang -fobjc-arc -framework Foundation -I Sources Sources/EACCatalog.m tests/rows.m -o .build/rows
.build/rows .build/data/merged.json .build/data/spotify-matches.json .build/data
```

Проверка использует метаданные без аудио. Она не воспроизводит прокрутку UIKit. Для оценки спорных совпадений тест подставляет длительности из каталога, которые могут отличаться от времени Spotify. Для объединённого каталога в папку со снимком также помещаются README.md и list_v2.json из обеих баз с префиксами `Hazzz895-` и `fcensor-data-`. Последний аргумент можно пропустить для проверки только Add-ons.

На Linux сценарий проверки Swift отделяет модули iOS SDK от Linux Dispatch. Наблюдатель и обработчик состояния проверяются с протоколами Eevee и интерфейсом EAC. Для журнала, текстов песен, жестов и настроек скорости используются тестовые функции. Orion и линковка в эту проверку не входят.

Тест вывода компилирует обработчик из подготовленного дерева с моделью аудиобуферов, проверяет PCM S16, S32 и Float32 на двух частотах с раздельными и чередующимися каналами, смену очереди и несовпадение сигнала. Обычные нули в музыке и системный флаг тишины проверяются отдельно. Эмуляция не проверяет работу очереди Spotify, фонового режима и физических устройств.

## Как устроена синхронизация звука

Модуль подключается к исходникам Eevee 7.6.0. Он получает состояние и очередь через существующий наблюдатель, подбирает записи по каталогам и декодирует их вне аудиопотока. В штатном обработчике Eevee он сверяет стереосигнал с декодированной записью. После синхронизации модуль отсчитывает позицию по обработанным аудиокадрам. При различии монтажа или длительности возможен сдвиг до следующей синхронизации. Перемотка, пауза, смена трека и аудиовыхода сбрасывают синхронизацию. Пока совпадение не найдено, звучит Spotify. Подмена происходит перед эквалайзером. Поддерживаются частоты 44,1 и 48 кГц, скорость 1×. Управление воспроизведением остаётся у Spotify.

После паузы или перемотки модуль с первого подтверждённого фрагмента применяет тот же уровень подмены, который звучал до остановки. Сначала он сверяет звук в точке остановки. При расхождении ищет новую позицию. Громкость iPhone, в том числе изменённая на паузе, остаётся под управлением iOS. Уровень хранится в памяти для текущей пары записей, аудиовыхода и частоты.

Дисковый кеш замен по умолчанию занимает до 256 МБ; лимит можно увеличить до 4 ГБ. При нехватке места первыми удаляются старые файлы; текущая запись и замены для первых трёх позиций очереди защищены. С beta.17 отдельно сохраняются офлайн-замены, которые не входят в лимит кеша. Подробности — в [FEATURES.md](FEATURES.md).
