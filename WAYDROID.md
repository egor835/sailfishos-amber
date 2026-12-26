# Waydroid на Amber07

Waydroid устанавливается отдельно. На Amber06 проверялись Waydroid 1.5.4 Hybris, Android 13 / LineageOS 20 VANILLA, HALIUM_11, графика Adreno, сеть и звук. Проверка нового режима devpts на телефоне с Amber07 ещё нужна.

Если Waydroid уже работал на Amber06, сначала попробуй обычный запуск после update. Не запускай принудительную переинициализацию. Обновление узнаёт прежний `init.rc` по SHA-256, восстанавливает `lxc.pty.max = 10`, убирает только известную подмену devpts и сохраняет Android-данные.

Для новой установки скопируй `scripts/amber-waydroid.py` на телефон. Из терминала с правами root (`devel-su`):

```sh
zypper ar -p 120 https://repo.sailfishos.org/obs/sailfishos:/chum:/testing/5.2_aarch64/ amber-chum-testing
zypper ref amber-chum-testing
zypper in waydroid waydroid-gbinder-config-hybris waydroid-settings waydroid-runner waydroid-sensors
zypper mr -d amber-chum-testing
waydroid init
```

Это сторонний тестовый репозиторий с изменяемым составом. Метаданные проверенной сборки были без подписи. Если zypper отклоняет их, проверь источник и пакеты, не отключай проверку глобально. Для скрипта нужны Python 3, `debugfs` и `lxc-info`. Проверь `vendor_type = HALIUM_11` в `/var/lib/waydroid/waydroid.cfg` и наличие `/dev/anbox-{binder,hwbinder,vndbinder}`.

Останови сессию из терминала обычного пользователя (`systemctl --user stop waydroid-session`), затем от root:

```sh
systemctl stop waydroid-container
python3 /путь/к/amber-waydroid.py
systemctl start waydroid-container
```

Скрипт читает исходный `system.img`, исключает из `hosthals.xml` отсутствующий сервис вибратора и настраивает `rp_filter` только для контейнера. Если существующий overlay отличается, скрипт останавливается. После обновления образов перепроверь overlay и конфигурацию LXC.

Запускай `waydroid-runner` от обычного пользователя в графической сессии. Проверки: `waydroid status`, `waydroid app list`, от root — `waydroid shell getprop sys.boot_completed` (ожидается `1`). При зависании посмотри `waydroid log` и `waydroid shell -- logcat -d`.
