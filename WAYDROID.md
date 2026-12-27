# Waydroid на Amber07

На телефоне с Amber07 проверены Waydroid 1.5.4 Hybris, Android 13 / LineageOS 20 VANILLA, HALIUM_11, изолированные devpts, сеть и сенсорный ввод. Waydroid ставится отдельно. Если он уже работает, сначала примени [обход сбоя Wi-Fi](#tso), затем переходи к [карточкам](#cards).

## Файлы

Скачай [Amber Cards 6 ARM64](https://github.com/egor835/sailfishos-amber/releases/download/amber07/amber-cards-6-aarch64.tar.gz) и [SHA-256](https://github.com/egor835/sailfishos-amber/releases/download/amber07/amber-cards-6-aarch64.tar.gz.sha256) в `Downloads`. В терминале Sailfish от обычного пользователя:

```sh
cd ~/Downloads
sha256sum -c amber-cards-6-aarch64.tar.gz.sha256 && tar xzf amber-cards-6-aarch64.tar.gz
```

В `amber-cards/` лежат скрипты настройки и установщик карточек. Сохрани каталог для удаления.

С версии 6 установщик APK и уведомления Amber Cards используют язык Sailfish: русский для локалей `ru`, английский для остальных. Названия приложений задаёт Android. При обновлении с настроенной версии 5 повторно применять исправления Android не нужно.

## Установка Waydroid

Если Waydroid уже работал на Amber06, сначала попробуй обычный запуск после update. Не запускай принудительную переинициализацию. Обновление узнаёт прежний `init.rc` по SHA-256, восстанавливает `lxc.pty.max = 10`, убирает только известную подмену devpts и сохраняет Android-данные.

Для новой установки от root (`devel-su`):

```sh
zypper ar -p 120 https://repo.sailfishos.org/obs/sailfishos:/chum:/testing/5.2_aarch64/ amber-chum-testing
zypper ref amber-chum-testing
zypper in waydroid waydroid-gbinder-config-hybris waydroid-settings waydroid-sensors qt5-qtwayland-wayland_egl
zypper mr -d amber-chum-testing
waydroid init
```

Это сторонний тестовый репозиторий с изменяемым составом. Метаданные проверенной сборки были без подписи. Если zypper отклоняет их, проверь источник и пакеты, не отключай проверку глобально. Для скрипта нужны Python 3, `debugfs` и `lxc-info`. Проверь `vendor_type = HALIUM_11` в `/var/lib/waydroid/waydroid.cfg` и наличие `/dev/anbox-{binder,hwbinder,vndbinder}`.

Закрой Runner и карточки. От обычного пользователя выполни `waydroid session stop`, затем от root:

```sh
systemctl stop waydroid-container
python3 /home/defaultuser/Downloads/amber-cards/amber-waydroid.py
systemctl enable --now waydroid-container
```

Скрипт читает исходный `system.img`, исключает из `hosthals.xml` отсутствующий сервис вибратора и настраивает `rp_filter` только для контейнера. Если существующий overlay отличается, скрипт останавливается. После обновления образов перепроверь overlay и конфигурацию LXC.

<a id="tso"></a>
## Обход перезагрузки при работе Waydroid по Wi-Fi

На Amber07 при сетевой нагрузке зафиксирована паника ядра 4.4.205: `__qdf_nbuf_get_tso_info` → `swiotlb_map_page` → `BUG_ON(!nslots)` в `lib/swiotlb.c:462`. Обход отключает TCP segmentation offload на `eth0` внутри Waydroid при каждом запуске, до старта Android. На `wlan0` Sailfish настройка сохраняется. Сам драйвер Qualcomm остаётся прежним.

Скачай отдельно [amber-tso.py](https://github.com/egor835/sailfishos-amber/releases/download/amber07/amber-tso.py) и [SHA-256](https://github.com/egor835/sailfishos-amber/releases/download/amber07/amber-tso.py.sha256). После `waydroid init` и настройки выше останови сессию через **Настройки → Waydroid → Stop daemon**. В терминале:

```sh
cd ~/Downloads
sha256sum -c amber-tso.py.sha256
# Только после успешной проверки:
devel-su python3 -I /home/defaultuser/Downloads/amber-tso.py install
```

Запусти **Start daemon**. Проверено с LXC 6.0.6. Если хук не может отключить TSO, запуск контейнера прерывается. Для удаления при остановленной сессии замени `install` на `remove`. После пересоздания конфигурации LXC повтори установку. Повторный `waydroid init` для этого исправления не нужен.

## Запуск и два одинаковых ярлыка

С Amber Cards 2 и новее управление идёт через настройки. Прямой `waydroid show-full-ui` занимает сессию и на Amber не принимает касания. При закрытой сессии от root скрой прямой ярлык и старый обработчик APK, удали Runner, если он установлен:

```sh
cd /usr/share/applications
test ! -f waydroid.desktop || mv -n waydroid.desktop waydroid.desktop.amber-disabled
test ! -f waydroid.app.install.desktop || mv -n waydroid.app.install.desktop waydroid.app.install.desktop.amber-disabled
update-desktop-database /usr/share/applications
rpm -q waydroid-runner && rpm -e waydroid-runner
```

Для возврата поменяй пути `mv` местами и обнови базу ещё раз. После обновления пакета дубль может появиться снова.

Если после перезагрузки `waydroid log` показывает `192.168.240.1: Address already in use`, проверь `systemctl is-active dnsmasq systemd-resolved`. На Amber07 с DNS через `systemd-resolved` (`127.0.0.53`) отключи конфликтующую системную службу от root:

```sh
systemctl disable --now dnsmasq.service
```

Waydroid запустит свой dnsmasq. После запуска проверь `waydroid status`, `waydroid prop get sys.boot_completed` (ожидается `1`) и `waydroid app list`.

<a id="cards"></a>
## Amber Cards: приложения в меню Sailfish

Версия 4 обновляет текстуру только отрисовываемой карточки. В версии 3 при перерисовке фоновых окон наблюдалось падение Qt Quick в `QSGOpaqueTextureMaterial::compare`. Обход [перезагрузки по Wi-Fi](#tso) ставится отдельно.

Распакуй [архив](#файлы). Закрой старые карточки и Runner. При переходе с версии 2 тоже [скрой старый обработчик APK](#запуск-и-два-одинаковых-ярлыка). Установка и обновление **без root**:

```sh
waydroid session stop
cd ~/Downloads/amber-cards
sh install.sh
```

Для удаления APK через крестик в меню с версии 5 до запуска сессии выполни также [настройку удаления](#uninstall).

1. **Настройки → Waydroid → Start daemon**. Через несколько десятков секунд появятся ярлыки `· Android`. Автозапуск при включении телефона настраивается отдельно.
2. Открывай приложения из меню и переключайся через сетку Sailfish. Сворачивание сохраняет задачу. Начиная с версии 3 закрытие карточки через `xdg_toplevel.close` убирает соответствующую задачу Android. Сама сессия продолжает работать. Android может кэшировать процесс, а приложение — восстанавливать собственные сохранённые данные.
3. **Stop daemon** завершает сессию и убирает ярлыки. Эквивалент в терминале: `systemctl --user stop waydroid-session` (для запуска замени `stop` на `start`).

**Установка APK:** после появления ярлыков открой скачанный `.apk` в загрузках браузера или файловом менеджере, выбери **Install in Waydroid** и подтверди установку. Для обычных APK, не наборов split APK. Диагностика из терминала: `~/.local/bin/amber-apps install "$HOME/Downloads/имя.apk"` устанавливает файл сразу.

На калькуляторе и Jelly проверены касания и сохранение состояния при переключении. Интеграция экспериментальная: одна карточка на пакет, приложения с несколькими задачами могут отображаться некорректно. Если раньше включал многооконность, при работающем Android выполни `waydroid prop set persist.waydroid.multi_windows false`, затем Stop и Start daemon.

`amber-apps.service` следит за сессией и иконками. Если ярлык не обновился, при работающем Android выполни `~/.local/bin/amber-apps sync`. Диагностика: `systemctl --user status amber-apps.service`, от root — `journalctl -b -t amber-cards`.

Удаление: закрой карточки и выполни `sh ~/Downloads/amber-cards/install.sh remove` от обычного пользователя. Удаляются служба, программы интеграции и созданные ими ярлыки. Android-приложения и данные сохраняются.

Исходники: [cards/](cards/). Для сборки нужны Qt Quick, D-Bus, QtCompositor 5.6 и заголовки Wayland (`wayland-devel` в target). В рабочей копии каталога `cards` на хосте со стабильным `xdg-shell.xml` из wayland-protocols:

```sh
xml=/usr/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml
wayland-scanner server-header "$xml" xdg-server.h
wayland-scanner private-code "$xml" xdg-protocol.c
mb2 -t yandex52-amber-aarch64 build-shell bash -ec 'qmake cards.pro; make'
```

<a id="uninstall"></a>
## Удаление APK крестиком в меню Sailfish

Для Amber Cards 5 и новее на `20-20260927-VANILLA-waydroid_arm64` останови Waydroid через **Stop daemon**. Выполни от root (`devel-su`), в том числе при обновлении с версии 4:

```sh
cd /home/defaultuser/Downloads/amber-cards
python3 -I amber-netstats.py
python3 -I amber-uninstall.py install
```

Оба скрипта проверяют исходные JAR по SHA-256 и создают отдельные файлы в overlay. Если версия не поддерживается, остановись. `amber-uninstall.py` добавляет `FLAG_IMMUTABLE` при создании `PendingIntent` в `WayDroidService.removeApp`. Для отката при остановленной сессии выполни `python3 -I amber-uninstall.py remove`.

После **Start daemon** удерживай ярлык установленного APK, нажми крестик и дождись конца отсчёта. «Отменить» доступно до отправки команды. `amber-apps` отслеживает в пользовательской шине D-Bus вызов `removePackageByDesktopFile` от Lipstick, проверяет путь и метки ярлыка Amber и вызывает удаление пакета в Android **вместе с его данными**. Встроенные приложения проверенного образа исключены. Остановка сессии просто скрывает ярлыки.

## Перезапуск Android при удалении APK

Признак в `waydroid shell -- logcat -d -b crash` от root: `NetworkStatsService.deleteKernelTagData` и `UID_REMOVED`. На Android 13 `20-20260927-VANILLA-waydroid_arm64` отсутствует таблица BPF. [Скрипт](scripts/amber-netstats.py) пропускает очистку отсутствующей таблицы, сохраняя очистку статистики Android. Он проверяет SHA-256 исходного JAR и не меняет `system.img`.

Останови сессию через Stop daemon. Затем от root:

```sh
python3 /home/defaultuser/Downloads/amber-cards/amber-netstats.py
```

При `Unsupported` не применяй исправление к другой версии. Запусти Android как обычно. Проверено двойным удалением тестового APK через `waydroid shell -- pm uninstall org.amber.cards.test`: `system_server` сохранил PID, ярлык исчез автоматически.

Для отката **перед обновлением образа** или при проблемах с загрузкой останови сессию и от root убери только созданный скриптом файл:

```sh
jar=/var/lib/waydroid/overlay/system/apex/com.android.tethering/javalib/service-connectivity.jar
echo "41f28c54349ed7f26767408f3a051d7650cc52d4c873a1f3206af73ea3a63b0f  $jar" | sha256sum -c - && rm "$jar"
```
