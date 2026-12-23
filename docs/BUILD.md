[← EeveeAntiCensor](../README.md)

# Сборка EeveeAntiCensor

Номер версии берётся из [VERSION](../VERSION). Для beta.17 предусмотрены два отдельных направления: готовые IPA (Patched / NoPatch) и DEB для джейлбрейка (Rootless / RootHide).

| Вариант | Назначение | Функция загрузок Eevee |
| --- | --- | --- |
| Patched IPA | Подпись сертификатом, TrollStore | Включается при сборке IPA |
| NoPatch IPA | SideStore | Включается при сборке IPA |
| Rootless DEB | Джейлбрейк Rootless | Не входит |
| RootHide DEB | Джейлбрейк RootHide | Не входит |

Пакеты для джейлбрейка включают Eevee и AntiCensor, но не предназначены для встраивания в IPA. Промежуточный пакет для сборки IPA не публикуется как установочный DEB. См. [установку](INSTALL.md).

## GitHub Actions

Сценарии запускаются вручную владельцем основного публичного репозитория в ветке `main`. Артефакты хранятся три дня; для скачивания нужен вход в GitHub. Публикация в Releases выполняется отдельно, после успешного завершения сборки.

- [Build IPA](https://github.com/Roylax1337/EeveeAntiCensor/actions/workflows/ipa.yml) — обе версии IPA для Spotify 9.2.2, контрольные суммы и отдельные отчёты сборки. На вход подаётся прямая HTTPS-ссылка на чистую совместимую IPA, на использование которой есть необходимые права.
- [Build DEB (Rootless + RootHide)](https://github.com/Roylax1337/EeveeAntiCensor/actions/workflows/builddeb.yml) — отдельная сборка и проверка пакетов каждой схемы, два артефакта при успешном завершении обоих заданий.

Для IPA [build_ipa.sh](../scripts/build_ipa.sh) использует одну закреплённую ревизию Eevee, создаёт оба варианта, включает функцию загрузок Eevee (Pixie Manager 1.4) для Spotify 9.2.2 и вызывает [verify_ipa.py](../scripts/verify_ipa.py) для каждой IPA. Patched отличается подключением `zxPluginsInject.dylib`. Простое удаление этой библиотеки из готовой Patched IPA не заменяет сборку NoPatch.

Для DEB [macos_package.sh](../scripts/macos_package.sh) использует соответствующую схему Theos. [verify_package.py](../scripts/verify_package.py) проверяет состав, архитектуру, версию, идентификатор пакета и зависимости. Пакеты используют идентификатор `com.roylax1337.eeveeanticensor`, архитектуры `iphoneos-arm64` (Rootless) и `iphoneos-arm64e` (RootHide). Проверка пакета не заменяет тест на iPhone.

## На Mac

Нужны полный Xcode 26.3 с iPhoneOS SDK, Metal Toolchain, Git, Homebrew и Python 3.12+ с поддержкой `tarfile.data_filter`. Перед сборкой завершите первый запуск Xcode. Путь к проекту должен быть без пробелов.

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
```

Проверка применяет изменения к временной копии. Если изменилась обязательная точка подключения, выводится имя файла и проблемный фрагмент. Если изменился только интерфейс загрузок, сборка отключает чтение списка загрузок Eevee и выдаёт предупреждение. Обычная подмена и сохранение при прослушивании работают самостоятельно. Если изменился только интерфейс метаданных, поиск по точным ID остаётся доступным. Такой прогон проверяет структуру исходников; компиляция и тестирование на устройстве выполняются отдельно.

Все обращения к интерфейсу загрузок Eevee собраны в [EACLibrary.m](../Sources/EACLibrary.m). Модуль читает только список скачанных треков и метаданные. Доступность проверяется по ответу на запрос списка, без обращения к меню. Он не загружает дополнительный модуль, не управляет его настройками и не обращается к файлам Spotify. Перед упаковкой выполняются проверки обоих вариантов подключения, отмены и повторных ответов. Готовая библиотека проверяется на отсутствие обязательной зависимости от Pixie.

## Компоненты

| Компонент | Роль в сборке |
| --- | --- |
| [EeveeSpotifyReincarnated 7.5.1](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/tree/f733e46063398fd64e86e7e520cb51652aead8af) | Основа твика, функции воспроизведения, интерфейса и загрузок. [Лицензия](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/f733e46063398fd64e86e7e520cb51652aead8af/LICENSE). |
| [Theos](https://github.com/theos/theos/tree/bdd2cd1d2fb7b749d43e4bd97df2e36fa2343bdd) и [RootHide Theos](https://github.com/roothide/theos/tree/34f8cfeed8276626a5fcc55b205b10c9f0f1b7fc) | Сборка твика и пакетов соответствующих схем. |
| [Orion](https://github.com/theos/orion) | Подключение Swift-кода к интерфейсу; для DEB предусмотрена зависимость `dev.theos.orion`. |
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

На Linux сценарий проверки Swift отделяет модули iOS SDK от Linux Dispatch. Наблюдатель и обработчик состояния проверяются с протоколами Eevee и интерфейсом EAC. Журнал, тексты песен и жесты заменены тестовыми функциями. Orion и линковка в эту проверку не входят.

Тест вывода компилирует обработчик из подготовленного дерева с моделью аудиобуферов, проверяет PCM S16, S32 и Float32 на двух частотах с раздельными и чередующимися каналами, смену очереди и несовпадение сигнала. Обычные нули в музыке и системный флаг тишины проверяются отдельно. Эмуляция не проверяет работу очереди Spotify, фонового режима и физических устройств.

## Как устроена синхронизация звука

Модуль подключается к исходникам Eevee 7.5.1. Он получает состояние и очередь через существующий наблюдатель, подбирает записи по каталогам и декодирует их вне аудиопотока. В штатном обработчике Eevee он сверяет стереосигнал с декодированной записью. После синхронизации модуль отсчитывает позицию по обработанным аудиокадрам. При различии монтажа или длительности возможен сдвиг до следующей синхронизации. Перемотка, пауза, смена трека и аудиовыхода сбрасывают синхронизацию. Пока совпадение не найдено, звучит Spotify. Подмена происходит перед эквалайзером. Поддерживаются частоты 44,1 и 48 кГц, скорость 1×. Управление воспроизведением остаётся у Spotify. Для специальной пары «Кайфоград» используется поиск по транзиентам в пределах ±8 секунд и подтверждение по 32 окнам по 1024 кадра (около 0,68 с при 48 кГц), чтобы уменьшить риск захвата повторяющегося короткого бита. Это проверяется синтетическими регрессионными тестами; окончательная оценка требует прослушивания реальной пары Spotify/замены на устройстве.

После паузы или перемотки модуль с первого подтверждённого фрагмента применяет тот же уровень подмены, который звучал до остановки. Сначала он сверяет звук в точке остановки. При расхождении ищет новую позицию. Громкость iPhone, в том числе изменённая на паузе, остаётся под управлением iOS. Уровень хранится в памяти для текущей пары записей, аудиовыхода и частоты.

Дисковый кеш замен по умолчанию занимает до 256 МБ; лимит можно увеличить до 4 ГБ. При нехватке места первыми удаляются старые файлы; текущая запись и замены для первых трёх позиций очереди защищены. С beta.17 отдельно сохраняются офлайн-замены, которые не входят в лимит кеша. Подробности — в [FEATURES.md](FEATURES.md).
