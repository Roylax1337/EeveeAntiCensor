[← EeveeAntiCensor](../README.md)

# Сборка EeveeAntiCensor

Готовый пакет `EeveeAntiCensor-1.0.0-beta.16.deb` включает Eevee и зависимости. Промежуточный `EeveeAntiCensor-native.deb` для установки не подходит.

Номер версии для настроек, пакета и архива Actions берётся из файла VERSION. Для проверки выбора релиза на Mac или Linux со Swift доступны команды ниже.

~~~sh
mkdir -p .build
swiftc Sources/EACUpdates.swift tests/updates.swift -o .build/updates-test
.build/updates-test
~~~

## Варианты IPA

Пакет из этого репозитория рассчитан на вариант **Patched** под сертификат. В [сценарии Eevee 7.5.1](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/85d61ac2efffbdc5e0c5298e692fca74ef797f63/.github/workflows/build-and-release-yourself.yml#L139-L145) к копии обычной IPA подключается `zxPluginsInject.dylib`.

Для обычной IPA под SideStore пропускается подключение `zxPluginsInject.dylib` при создании IPA. Обе зависимости `Orion.framework` и `EeveeSwiftProtobuf.framework` остаются. Простое удаление библиотеки из уже собранной Patched IPA может привести к вылету при запуске.

Установка релизного `.deb` на устройстве с джейлбрейком через менеджер пакетов не поддерживается. В нём нет фильтров загрузки твика и декларации зависимостей для такого способа установки.

## GitHub Actions

1. [Actions → EeveeAntiCensor](https://github.com/Roylax1337/EeveeAntiCensor/actions/workflows/feather.yml) → **Run workflow → main → Run workflow**. Задание выполняется только при запуске владельцем основного публичного репозитория.
2. После успешной сборки в разделе **Artifacts** доступен ZIP с пакетом и контрольной суммой. Срок хранения — три дня. Для скачивания нужен вход в GitHub.
3. [Установка пакета](INSTALL.md). Публикация в Releases выполняется отдельно.

В форках задание пропускается. Локальная сборка не требует доступа на запись в GitHub, IPA и сертификата.

## На Mac

Нужны полный Xcode 26.3 с iPhoneOS SDK, Metal Toolchain, Git, Homebrew и Python 3.12+ с поддержкой `tarfile.data_filter`. Перед сборкой требуется завершить первый запуск Xcode. Путь к проекту должен быть без пробелов.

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

Путь к Xcode задаёт переменная `DEVELOPER_DIR`. Для повторной сборки нужен новый каталог. Сценарий сам его создаст.

```sh
mkdir -p .build
out="$PWD/.build/feather-$(date +%Y%m%d-%H%M%S)"
bash scripts/macos_package.sh "$out"
ls -lh "$out/verified/"
```

[Сценарий сборки](../scripts/macos_package.sh) загружает закреплённые версии Eevee и Theos. [Подготовка исходников](../scripts/prepare_eevee.py) сверяет SHA-256 архива и добавляет AntiCensor в отдельную копию Eevee. Затем сценарий проверяет исходники, собирает библиотеки и [упаковывает их для Feather](../scripts/feather_package.py). Проверки включают архитектуру arm64, состав архива и пути загрузки библиотек.

Проверка контрольной суммы выполняется в папке с обоими файлами. При локальной сборке она находится в `$out/verified`.

```sh
shasum -a 256 -c EeveeAntiCensor-1.0.0-beta.16.deb.sha256
```

Результат `OK` подтверждает целостность пакета перед [установкой на iPhone](INSTALL.md). IPA и ключи подписи остаются у владельца устройства.

## Компоненты

| Компонент | Роль в сборке |
| --- | --- |
| [EeveeSpotifyReincarnated 7.5.1](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/tree/85d61ac2efffbdc5e0c5298e692fca74ef797f63) | Основа твика и [zxPluginsInject](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/tree/85d61ac2efffbdc5e0c5298e692fca74ef797f63/modules/zxPluginsInject) для совместимости при подписи. [Лицензия Eevee](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/85d61ac2efffbdc5e0c5298e692fca74ef797f63/LICENSE). |
| [Theos](https://github.com/theos/theos/tree/bdd2cd1d2fb7b749d43e4bd97df2e36fa2343bdd) | Сборка твика и модулей. |
| [Orion 1.0.2](https://github.com/theos/orion/tree/f9a1b2d194849da9d4769ed08526d985fdaf1f0c) | Подключение Swift-кода к интерфейсу. Готовая библиотека берётся из [Cyan](https://github.com/asdfzxcvbn/pyzule-rw/tree/740d3716dcd98c20c000f12cdb88f1f0b2a533a4/cyan/extras/Orion.framework) с проверкой SHA-256. |
| [Apple SwiftProtobuf 1.29.0](https://github.com/apple/swift-protobuf/tree/1.29.0) | Собирается под именем `EeveeSwiftProtobuf`, чтобы избежать конфликта с библиотекой Spotify. |
| [Facebook fishhook](https://github.com/facebook/fishhook) | [Копия из Eevee](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/tree/85d61ac2efffbdc5e0c5298e692fca74ef797f63/modules/fishhook) входит в zxPluginsInject. |
| [Feather](https://github.com/claration/feather/blob/dcd33d8483120d6c59cf20add4993e9920c39226/Feather/Utilities/Handlers/TweakHandler.swift) и [ElleKit](https://github.com/tealbathingsuit/ellekit) | При подписи чистой IPA Feather добавляет ElleKit как CydiaSubstrate. |

Тексты лицензий и уведомления Eevee, Orion, SwiftProtobuf и fishhook упакованы в `EeveeSpotify.bundle/Licenses`. В `Sources.txt` указаны изменения, дата сборки и ссылка на исходники. Для сборки из GitHub Actions ссылка ведёт на точный коммит. Источники записей перечислены в [основном описании](../README.md#источники).

Минимальная версия беты определяется [требованиями Eevee](https://github.com/SideloadLabs/EeveeSpotifyReincarnated/blob/85d61ac2efffbdc5e0c5298e692fca74ef797f63/control). Значения 14.0 и 15.0 в параметрах компиляции относятся к отдельным модулям. Совместимость всей установки с iOS 14 или 15 не заявлена.

<details>
<summary><strong>Как проверить исходники без сборки пакета</strong></summary>

Перед сборкой пакета скрипт автоматически проверяет синхронизацию, выбор обложки и предзагрузку из очереди. Если проверка не прошла, сборка останавливается. Тест с ложными совпадениями проверяет, что короткие похожие фрагменты не сдвигают позицию поиска до подтверждения.

Для локального теста ядра нужны C11 и libm. Для подготовки исходников нужен Python с поддержкой `tarfile.data_filter`. Для проверки интерфейса нужны Clang, Swift и iPhoneOS SDK. На Linux переменная `IOS_SDK` должна содержать абсолютный путь к SDK.

```sh
mkdir -p .build
cc -std=c11 -O2 -Wall -Wextra -Werror -I Sources Sources/EACSync.c tests/sync.c -lm -o .build/sync
.build/sync
cc -std=c11 -O2 -Wall -Wextra -Werror -I Sources tests/player.c -lm -o .build/player
.build/player
curl -fsSL https://codeload.github.com/SideloadLabs/EeveeSpotifyReincarnated/tar.gz/85d61ac2efffbdc5e0c5298e692fca74ef797f63 -o .build/eevee.tar.gz
python3 scripts/prepare_eevee.py .build/eevee.tar.gz --output .build/staged
bash scripts/check_ios_sources.sh .build/staged
bash scripts/check_observer.sh .build/staged
python3 tests/render.py .build/staged
```

Для отдельной проверки поиска на macOS доступна команда `clang -fobjc-arc -framework Foundation -I Sources Sources/EACCatalog.m tests/catalog.m -o .build/catalog-test && .build/catalog-test`.

Проверка отображения на локальном снимке каталога сравнивает поиск для плеера с восемью вариантами текста строки. Отдельно проверяются подтверждённые и отклонённые Spotify ID, совместные треки с исполнителями в одной строке и написание Skryptonite. Для записей с полем `v` тест восстанавливает пометки версии из каталога Add-ons 1.3.2. Для объединённого каталога в папку со снимком также помещаются README.md и list_v2.json из обеих баз с префиксами `Hazzz895-` и `fcensor-data-`. Последний аргумент можно пропустить для проверки только Add-ons.

~~~sh
clang -fobjc-arc -framework Foundation -I Sources Sources/EACCatalog.m tests/rows.m -o .build/rows
.build/rows .build/data/merged.json .build/data/spotify-matches.json .build/data
~~~

Проверка использует метаданные без аудио. Она не воспроизводит прокрутку UIKit. Для оценки спорных совпадений тест подставляет длительности из каталога, которые могут отличаться от времени Spotify.

На Linux сценарий проверки Swift отделяет модули iOS SDK от Linux Dispatch. Он получает официальный Dispatch.apinotes с проверкой SHA-256. Наблюдатель и обработчик состояния проверяются с настоящими протоколами Eevee и интерфейсом EAC. Журнал, тексты песен и жесты заменены тестовыми функциями. Orion и линковка в эту проверку не входят.

Сценарий подготовки сверяет SHA-256 архива и создаёт новый каталог. Для повторного запуска укажите свободный путь. В Git хранятся только собственные исходники и сценарии.

Тест вывода компилирует обработчик из подготовленного дерева с моделью аудиобуферов. Он проверяет PCM S16, S32 и Float32 на двух частотах с раздельными и чередующимися каналами. Для буфера в 480 кадров проверяются 960 вариантов перехода на двух частотах, смена очереди и несовпадение сигнала. Обычные нули в музыке и системный флаг тишины проверяются отдельно. Эмуляция не проверяет работу очереди Spotify, фонового режима и физических устройств.

Проверка кеша на macOS запускается командой `clang -fobjc-arc -framework Foundation -I Sources Sources/EACStorage.m tests/storage.m -o .build/storage-test && .build/storage-test`.

</details>

<details>
<summary><strong>Как устроена синхронизация звука</strong></summary>

Модуль подключается к исходникам Eevee 7.5.1. Он получает состояние и очередь через существующий наблюдатель, подбирает записи по каталогам Add-ons и F_ckCensor и декодирует их вне аудиопотока. В штатном обработчике Eevee он сверяет стереосигнал с декодированной записью. Для записи, заранее декодированной в памяти, подмена возможна с первого буфера от 256 кадров в первые полсекунды трека. Нужны однозначное смещение и совпадение обоих каналов в четырёх частях буфера. В остальных случаях обработчик ждёт четыре совпавших буфера подряд. После синхронизации модуль отсчитывает позицию по обработанным аудиокадрам. Различия в вокале, басах и громкости больше не прерывают подмену посреди трека. Если версии различаются по монтажу или длительности, возможен сдвиг до следующей синхронизации. Перемотка, пауза, смена трека и аудиовыхода сбрасывают синхронизацию. Пока совпадение не найдено, звучит Spotify. Подмена происходит перед эквалайзером. Поддерживаются частоты 44,1 и 48 кГц, скорость 1×. Управление воспроизведением остаётся у Spotify.

После паузы или перемотки модуль с первого подтверждённого фрагмента применяет тот же уровень подмены, который звучал до остановки. Сначала он сверяет звук в точке остановки. При расхождении ищет новую позицию. Пока совпадения нет, звучит Spotify. Громкость iPhone, в том числе изменённая на паузе, остаётся под управлением iOS.

Уровень хранится только в памяти для текущей пары записей, аудиовыхода и частоты. Другой трек или устройство получают собственный уровень. При первом запуске без сохранённого уровня модуль может один раз скорректировать его, если первые 0,5 с содержат плавное нарастание звука.

Если в одном буфере встречаются два трека, обработчик сверяет конец текущей записи и начало следующей по обоим каналам. Он может использовать до 250 мс заранее подготовленного звука, пока плеер обновляет ID. При смене очереди этот фрагмент теряет силу. Участки короче 64 кадров остаются без изменений. Если перед записью есть до 100 мс тишины или слабого шума (до 8 единиц PCM S16 в обоих каналах), модуль проверяет соответствующее смещение по сигналу. Для шумного вступления сначала проверяется вариант без сдвига. Наложение треков не поддерживается.

После перемотки модуль ищет совпадение вблизи позиции плеера. При расхождении до восьми секунд в обе стороны он использует индекс, подготовленный при декодировании. Дальнее совпадение нужно подтвердить на четырёх буферах. При смене выхода модуль отменяет старую подмену и повторно проверяет частоту. После прерывания он ждёт сообщения плеера о воспроизведении.

У «Кайфограда» различается звучание низких частот. Для этой пары записей модуль дополнительно сравнивает резкие изменения звука в пределах примерно секунды от позиции плеера. Подмена начинается, когда несколько участков подряд подтверждают одно и то же смещение. После этого запись идёт непрерывно, даже если на месте отдельных слов в Spotify звучит вставка.

Дисковый кеш замен по умолчанию занимает до 256 МБ. В настройках можно увеличить лимит до 4 ГБ. Оценка вместимости использует средний размер сохранённых аудиофайлов, а пока их меньше пяти, расчёт идёт по 4 МБ на трек. Размер кеша не влияет на лимит оперативной памяти.

Контейнер MP4 определяется по заголовку `ftyp`. При первом обращении к такой записи из старого кеша расширение меняется с `.mp3` на `.m4a`. Фрагментированные записи читает `AVAssetReader`, обычные MP3 по-прежнему читает `ExtAudioFile`. При возможном повреждении файла модуль один раз скачивает его заново. Превышение лимита 20 МБ для скачанного файла или 64 МБ для декодированного звука не вызывает повторную загрузку.

При нехватке места в кеше первыми удаляются старые файлы. В beta.15 от вытеснения защищены текущая запись и замены для первых трёх позиций очереди. После временного сбоя сети модуль повторяет загрузку через 2, 8 и 30 секунд, пока запись нужна.

</details>
