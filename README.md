# Sailfish OS для Яндекс.Телефона

Неофициальный порт для **YNDX-000SB (Amber, Snapdragon 630)**. Amber07: Sailfish OS 5.2.0.23 Finlayson, aarch64, Android 11 / Hybris 18.1, Linux 4.4.205. Загрузка постоянная, слот A.

[Скачать Amber07](https://github.com/egor835/sailfishos-amber/releases/tag/amber07) · [Сборка и патчи](BUILD.md) · [Waydroid](WAYDROID.md)

**Предварительный выпуск.** На реальном телефоне подтверждены чистая установка Amber07 через TWRP и работа Waydroid. Обновление и откат проверены на виртуальных разделах.

| ZIP | Когда выбирать | Что меняет |
|---|---|---|
| `*-install.zip` | Первая установка | Распаковывает Sailfish на userdata, при необходимости пишет `system_a`, `vendor_a`, последним `boot_a`. База Android уже внутри. |
| `*-update.zip` | Установлена именно Amber06 5.2.0.23 | Обновляет ядро и модули, добавляет ожидание служб датчиков, переносит известные настройки Waydroid. Сохраняет старые файлы. |
| `*-rollback.zip` | Вернуться с этого обновления на Amber06 | Восстанавливает файлы и `boot_a` из локального резерва. После чистой установки резерва нет. |

### Перед прошивкой

1. Разблокированный загрузчик, штатная разметка Amber, активен **A**. Сохрани данные и копии `boot_a`, `system_a`, `vendor_a` вне телефона. ZIP не переключают слоты и не пишут в B. `userdata` общая для обоих слотов.
2. Скачай нужные ZIP и `SHA256SUMS` в одну папку. Проверь `sha256sum --ignore-missing -c SHA256SUMS` и убедись, что каждый нужный файл отмечен `OK`. Ключ подписи ZIP — публичный Android testkey. Он не подтверждает авторство. В TWRP отключи проверку подписи ZIP, если ключ не входит в доверенные.
3. Используй **временную** загрузку TWRP для Amber. Целевой образ: `twrp-3.4.0-9-20201105-Amber.img`, SHA-256 `4abe3bf56be321a6385feaa9a608b0aad6e3155d40b131a235306dc29d555f92`. В bootloader проверь `fastboot getvar current-slot`, затем `fastboot boot twrp-3.4.0-9-20201105-Amber.img`. Если Linux fastboot зависает, используй рабочий fastboot под Windows. Не прошивай TWRP поверх постоянного boot.
4. В TWRP проверь `adb shell getprop ro.product.device` → `Amber`, `adb shell getprop ro.boot.slot_suffix` → `_a`. В Mount сними System и Vendor. Нужна незашифрованная ext4 userdata. ZIP можно класть в `/data/media/0/` после монтирования Data или на microSD.

### Установлена Amber06

**Не делай Wipe или Format Data.** Оставь минимум 512 МиБ свободными после копирования ZIP. Держи rollback под рукой на компьютере или карте памяти.

```sh
adb push SailfishOS-5.2.0.23-Amber-07-TWRP-update.zip /data/media/0/
adb push SailfishOS-5.2.0.23-Amber-07-TWRP-rollback.zip /data/media/0/
```

В TWRP выбери **Install → update → Swipe**. Дождись сообщения `Amber07 installed`, затем **Reboot → System**, без установки приложения TWRP. Не добавляй rollback в очередь. Домашний каталог, приложения и Android-данные Waydroid сохраняются. Это точечное обновление файлов: версии RPM в базе останутся прежними. Не переустанавливай пакеты старого ядра поверх Amber07.

При ошибке сохрани `adb pull /tmp/recovery.log`. Если обновление прервалось после создания `/data/.stowaways/.amber06-before-07/ready` или новая система не стартует, снова загрузи TWRP в A и установи **rollback** без вайпа. Он возвращает прежнее состояние затронутых файлов и расходует резерв. Не удаляй резерв вручную. При отказе из-за другой Android-базы или неизвестного boot проверь версии, не заменяй update чистой установкой.

### Первая установка

1. При переходе с Android после резервирования выбери **Wipe → Format Data → yes**. Это удаляет все пользовательские данные, включая внутреннюю память. Перезагрузи recovery временно, проверь ext4 и смонтируй Data. Если Data уже чистая и незашифрованная ext4, форматировать повторно не требуется.
2. Оставь 9 ГиБ свободными **после** копирования. `adb push SailfishOS-5.2.0.23-Amber-07-TWRP-install.zip /data/media/0/`
3. Выбери **Install → install → Swipe**. Распаковка и чтение разделов для SHA-256 занимают время. После сообщения об успехе — **Reboot → System**. Установщик не удаляет существующий корень `/data/.stowaways/sailfishos`. При прерывании на финальной записи boot тот же ZIP можно запустить повторно.

### Angelfish и экранная клавиатура

С подключённым [Chum Testing для 5.2 aarch64](https://repo.sailfishos.org/obs/sailfishos:/chum:/testing/5.2_aarch64/) выполни от root (`devel-su`):

```sh
zypper in angelfish qt6-qtwayland kf6-qqc2-breeze-style qt6-sfos-maliit-platforminputcontext
```

Для запуска нужен `qt-runner`. Если его нет в Chum 5.2, [отдельный RPM из Chum 5.1](https://repo.sailfishos.org/obs/sailfishos:/chum/5.1_aarch64/aarch64/qt-runner-0.4.6-1.9.2.bso.aarch64.rpm) на 5.2 пока не проверен.

Закрой браузер. В **Qt Runner → Angelfish** задай **Override DPI → 320**, включи **Override keyboard handling** и **Reduce window when keyboard is shown**. Перезапусти Angelfish — окно будет уменьшаться при появлении клавиатуры.

### Состояние порта

На предыдущих сборках проверены графика Adreno, сенсор, подсветка, звонки, LTE, звук и разъём 3,5 мм, Wi-Fi, Bluetooth, OBEX, MTP, обе камеры, запись 4K, автоповорот, сканер отпечатков и запуск Android через Waydroid. GNSS выдаёт NMEA, приём спутников пока не подтверждён. NFC обнаруживает карты, но MIFARE Classic ограничен стеком Sailfish. Переключение данных между двумя SIM на 5.2 требует проверки.

Amber07 включает `NETFILTER_XT_TARGET_CHECKSUM` и `DEVPTS_MULTIPLE_INSTANCES` в ядро. Поэтому больше не нужны отдельный `xt_CHECKSUM.ko` и ручное монтирование devpts в Android. Для автоповорота sensorfwd ждёт обе службы Qualcomm до 25 секунд.

**Android в меню Sailfish:** [Amber Cards и настройка Waydroid](WAYDROID.md#cards). Экспериментальное дополнение даёт приложениям собственные иконки и карточки. В инструкции также есть исправления конфликта DNS, двух одинаковых ярлыков Waydroid и перезапуска Android при удалении APK. Перепрошивка не нужна.

Это независимая адаптация сообщества. Исходные лицензии Linux, Android, Hybris и остальных проектов сохраняются. Sailfish OS и компоненты производителей принадлежат их правообладателям.
