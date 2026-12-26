# Сборка Amber07

Контрольные файлы выпуска: [полный конфиг ядра](reference/amber07.config) и [список пакетов MIC с версиями](reference/amber07.packages). Для сравнения после сборки: `diff -u reference/amber07.config kernel-amber07/.config` и `diff -u reference/amber07.packages android/*-amber07/*.packages`.

Хост — Linux x86_64, файловая система с учётом регистра, без пробелов в пути. Нужны Docker, sudo, Git и Git LFS, `repo`, Python ≥3.11, GNU tar, bsdtar, cpio, gzip, kmod, OpenSSL, binutils, `mkbootimg` и `unpack_bootimg` с поддержкой `--format=mkbootimg`. Оставь несколько сотен ГиБ. Все команды, кроме `cd`, выполняются из корня клона. Для Android и Platform SDK использованы отдельные окружения.

## 1. Исходники

```bash
mkdir amber-work && cd amber-work
git clone https://github.com/egor835/sailfishos-amber.git sailfish
cd sailfish
docker build --build-arg UID="$(id -u)" --build-arg GID="$(id -g)" -t los18-build .
mkdir android && cd android
repo init -u https://github.com/egor835/sailfishos-amber.git -b main -m default.xml \
    --depth=1 --git-lfs --no-clone-bundle
repo sync -c -j4 --no-tags --no-clone-bundle
cd ..
bash scripts/prepare.sh
```

Для конкретного выпуска используй его тег и в `git checkout`, и в `repo init -b refs/tags/amber07`. `default.xml` — закреплённый manifest `mer-hybris/android` (hybris-18.1, `7038420aaaef5c162469a632afd44d5fd3b43f7e`) с деревом Amber и vendor. Если upstream больше не отдаёт старую ревизию при shallow sync, синхронизируй её с полной историей. `sources.lock` закрепляет дополнительные репозитории и middleware.

Каждый `patches/<путь>.patch` применяется внутри `android/<путь>` поверх исходного HEAD. Патчи уже включают серию `hybris-patches` и совместимые правки из android12-amber. **Не запускай** `apply-patches.sh` повторно. `overlay/` содержит RPM spec, patterns, настройки оборудования и systemd. `prepare.sh` копирует их поверх дерева Android; свои изменения храни в overlay.

* `kernel/yandex/sdm660` — defconfig, DTS, initramfs, Bluetooth, ELAN и исправления сборки. VT выключен из-за сброса устройства. Флаги Waydroid добавляет `scripts/kernel.sh`.
* `bionic`, `external/scudo`, `system/core`, `frameworks/*`, `hardware/libhardware`, `build/*` — Hybris, TLS, Android init, графика и камера.
* `external/droidmedia` — совместимость ABI, видеокодек и профили записи; `rpm/dhd` — Binder, пространства имён linker и 32-битная CameraService для minimedia.
* `hybris/hybris-boot` — разметка, NCM, слот A. `recovery/build.py` создаёт финальный initramfs без отладочного telnet. Промежуточный `hybris-boot.img` прошивать не нужно.

## 2. Android HAL и ядро

Нужен Linux x86_64 Clang 12.0.7 `clang-r416183b1` из [AOSP prebuilts](https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+/refs/heads/android12-release/clang-r416183b1/). Подойдёт каталог с `bin/clang`, `lib64` и остальным содержимым toolchain. SHA-256 использованного tar.gz — `6364d0820a18d0a5996f70ad7056e8a2d9a1e9e1152ad4128133d11876c53d1c`; Gitiles может перепаковать архив.

```bash
mkdir -p clang-r416183b1
tar xzf clang-r416183b1.tar.gz -C clang-r416183b1
bash scripts/hal.sh
bash scripts/kernel.sh amber07
cat kernel-amber07/include/config/kernel.release  # 4.4.205-lineageos+
```

Ожидаются 9 модулей в `kernel-amber07/stage/`. Ядро требует подписанные модули: не смешивай разные сборки и не публикуй `certs/signing_key.pem`. У boot должны быть `--os_version 11.0.0 --os_patch_level 2024-02` для Keymaster.

## 3. Platform SDK и MIC

Установи [Platform SDK](https://docs.sailfishos.org/Tools/Platform_SDK/Installation/) в `$PWD/sdk` так, чтобы существовал `sdk/sdks/sfossdk/sdk-chroot`. Следуй [HADK](https://docs.sailfishos.org/Develop/HADK/) для binfmt/QEMU. Скачай из архивов SDK в `sdk/downloads/` два файла с точными именами из команд ниже. Для SDK требуется доступ к репозиториям Sailfish. `scripts/sdk.sh` входит в chroot и задаёт `DEVICE=amber`, `HABUILD_DEVICE=Amber`, `PORT_ARCH=aarch64`. Значения для 5.2 передаются явно.

```bash
bash scripts/sdk.sh bash -se <<'SDK'
sudo zypper ref
sudo zypper in android-tools-hadk kmod createrepo_c
cd "$ANDROID_ROOT/../sdk/downloads"
sdk-assistant -y create SailfishOS-5.2.0 "$PWD/Sailfish_OS-5.2.0.23-Sailfish_SDK_Tooling-i486.tar.7z"
sdk-assistant -y create yandex52-amber-aarch64 "$PWD/Sailfish_OS-5.2.0.23-Sailfish_SDK_Target-aarch64.tar.7z"
sdk-assistant list
SDK

pkg() {
    bash scripts/sdk.sh env VENDOR=yandex52 RELEASE=5.2.0.23 EXTRA_NAME=-amber07 \
        rpm/dhd/helpers/build_packages.sh -o "$@"
}
pkg -d
pkg -c
pkg -m
pkg -g
pkg -v
bash scripts/amber05-build.sh amber07
```

Название последнего скрипта историческое. Он повторно собирает HAL RPM с подстановкой отдельного ядра и модулей через приватный mount namespace, сверяет содержимое RPM и вызывает MIC. Повторно после правок sparse или DroidMedia: пересобери изменённый HAL, выполни `pkg -c -g` и последнюю команду. При выпуске Amber07 использовались также уже собранные на SDK 5.1 middleware и version RPM. Полная пересборка на свежем SDK может дать отличающиеся версии. Битового совпадения сборок не ожидается.

## 4. База и три TWRP ZIP

Бинарная зависимость — разделы LineageOS `18.1-20261105-UNOFFICIAL-Amber`, не 19.1. Проще всего взять их из проверенного install ZIP этого выпуска:

```bash
python3 scripts/base.py /путь/к/SailfishOS-5.2.0.23-Amber-07-TWRP-install.zip
```

Вместо этого можно положить исходные raw `system.img` (4 ГиБ) и `vendor.img` (800 МиБ) именно этой сборки в `../los18img/` и запустить `python3 scripts/base.py` без аргументов. Скрипт удаляет из VINTF объявление отсутствующего `android.hardware.radio.config`, заполняет остаток пробелами и сверяет оба образа по SHA-256. Это не сборка Android-разделов из HAL. Произвольные чужие образы не подходят.

```bash
mic=android/SailfishOScommunity-release-5.2.0.23-amber-amber07
grep -E 'droid-hal-amber-kernel-modules|droid-config-amber\.|networking-multisim' "$mic"/*.packages
export AMBER07_ROOTFS_SHA256=$(sha256sum "$mic"/sfe-amber-5.2.0.23-amber07.tar.bz2 | cut -d' ' -f1)
python3 recovery/build.py amber07
python3 scripts/verify.py ../release/sailfish-amber07/*.zip
(cd ../release/sailfish-amber07 && sha256sum -c SHA256SUMS)
```

Проверяй состав `.packages` по правилам HADK перед распространением. AVB1 проверяется до дополнения boot до 64 МиБ, CMS — по AOSP testkey. ZIP update принимает только известные SHA-256 исходных boot и init Amber06. Распространяй update и rollback **парой из одного запуска**: rollback сверяет версию нового boot. `scripts/verify.py` проверяет формат подписи и CRC, для проверки происхождения сверяй опубликованные SHA-256.
