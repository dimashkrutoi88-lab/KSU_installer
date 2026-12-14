# KSU Installer + RootHide

Установщик **KernelSU** для Samsung-устройств с уязвимым ядром
(CVE-2026-99491), запускающий эксплойт через **Shizuku** от имени
`shell` (uid 2000), плюс KernelSU-модуль **`roothide`** для жёсткого
скрытия следов root от непривилегированных приложений.

> Только для собственных устройств и исследовательских целей.
> Использование эксплойта может привести к нестабильности системы.

---

## Возможности

- Установка KernelSU без разблокировки загрузчика и без компьютера
- Эксплойт выполняется в процессе `shell` через Shizuku UserService
- Late-load `kernelsu-patched.ko` через `ksud` без перезагрузки
- Кнопка проверки состояния root
- Модуль `roothide`: скрывает `/data/local/tmp`, `/data/adb` и
  установщик из `/sdcard/Download`
- Всё собирается на самом устройстве (Termux) без Gradle и Android Studio

## Как это работает

```
KSUInstaller.apk
      │  Shizuku.bindUserService()
      ▼
UserService (pid shell, uid 2000)
      │  /data/local/tmp/cred_slot_ksu        (CVE-2026-99491)
      ▼
uid 0 → /data/local/tmp/ksud late-load
      ▼
kernelsu-patched.ko → /data/adb/ksu, su (u:r:ksu:s0)
```

1. Приложение просит у Shizuku разрешение и поднимает UserService,
   который исполняется от имени `shell`.
2. Payload из `assets/` копируется в `/data/local/tmp`.
3. `cred_slot_ksu` получает root через уязвимость ядра.
4. `ksud` загружает `kernelsu-patched.ko` (late-load) — появляется
   `/data/adb/ksu`, `/system/bin/su` и обычный root.

> Root живёт до перезагрузки: модуль ядра загружается вручную.
> После ребута просто запустите установку ещё раз (Shizuku должен быть
> запущен заново через «Отладку по Wi-Fi»).

## Требования

- Samsung SM-X216B (протестировано: Android 16, ядро
  `6.1.172-android14-11-32532371-abX216BXXSEEZK3`)
- Shizuku 11+ с включённой беспроводной отладкой
- У `shell` должен быть доступ к `/dev/uhid` (на этой прошивке есть)
- Для сборки: JDK, Android SDK build-tools (`aapt2`, `d8`,
  `zipalign`, `apksigner`), `keytool`

Эксплойт и `kernelsu-patched.ko` привязаны к конкретной сборке ядра.
На других устройствах/ядрах нужна пересборка `.ko` и адаптация payload.

## Использование

1. Запустите Shizuku (беспроводная отладка).
2. Установите `KSUInstaller.apk` и откройте его.
3. Выдайте разрешение Shizuku и нажмите **«Установить root»**.
4. Дождитесь `MODULE_LOADED` в логе.
5. Проверка: кнопка **«Проверить root»** или `su -c id`.

Если после установки root не появился — перезагрузите устройство и
повторите (защита от повторной загрузки модуля уже встроена:
`ALREADY_LOADED`).

## Сборка

```bash
export ANDROID_JAR=/path/to/android.jar        # можно не задавать, если путь ниже существует
bash build.sh
```

По умолчанию `build.sh` использует
`~/.cache/floatcam-sdk35/android.jar` и библиотеки Shizuku из `lib/`
(AAR-файлы уже в репозитории).

Результат: `build/KSUInstaller.apk`. При первом запуске автоматически
создаётся тестовый keystore `ksu-installer.keystore` — для релиза
сгенерируйте свой и не коммитьте его (см. `.gitignore`).

## Модуль `roothide`

Исходники: [`modules/roothide`](modules/roothide). Установка: zip
(с `module.prop` в корне) через **KernelSU Manager → Модули →
Установить из файла**.

Что делает модуль (`post-fs-data.sh` + `service.sh`, идемпотентно):

- `/data/local/tmp` → `0770`, все файлы внутри → `0700` —
  непривилегированные приложения получают `EACCES`
- `/data/adb` → `0700` (root-only)
- `KSUInstaller.apk` и `ksu*.apk` из `/sdcard/Download` переносятся
  в `/data/adb/roothide_backup` с правами `0600`
- `rmdir /debug_ramdisk` (на read-only rootfs — no-op)

Модуль не зависит от susfs. На протестированном ядре susfs
отсутствует (`prctl` отвечает `SUSFS operation not supported`),
поэтому скрытие построено на правах доступа и путях.

### Что уже скрыто на уровне KernelSU/ядра

| Вектор | untrusted_app |
| --- | --- |
| `/proc/modules` | `EACCES` |
| `/proc/kallsyms` | `EACCES` |
| `/sys/module` | `EACCES` |
| `/system/bin/su`, `/system/xbin/su`, `/sbin/su` | отсутствуют (mount ns) |
| `/data/adb`, `/data/adb/*` | `EACCES` |
| `/data/local/tmp/*` | `EACCES` (после `roothide`) |
| `/sdcard/Download/KSUInstaller.apk` | нет файла (после `roothide`) |

Остаётся: пакет `me.weishu.kernelsu` виден приложениям с
`QUERY_ALL_PACKAGES` (без Zygisk-хука не скрыть), `/debug_ramdisk`
существует в ramdisk (пустой, стоковый).

## Структура

```
.
├── AndroidManifest.xml
├── build.sh
├── assets/                  # payload для установки (входят в APK)
│   ├── cred_slot_ksu        # эксплойт CVE-2026-99491
│   ├── kernelsu-patched.ko  # модуль ядра KernelSU
│   └── ksud                 # userspace KernelSU
├── lib/                     # Shizuku SDK (AAR)
├── src/ab/c/                # Java-исходники приложения
│   ├── MainActivity.java
│   ├── IUserService.java
│   └── UserService.java
└── modules/roothide/        # исходники KernelSU-модуля
```

## Ограничения

- Root не переживает перезагрузку — это late-load, а не постоянная
  интеграция в boot.
- Эксплойт зависит от версии ядра и прошивки.
- `roothide` не скрывает от детекторов сам установщик KernelSU
  (пакет `me.weishu.kernelsu`) — для этого нужен Zygisk/Shamiko.
- Приложения с `MANAGE_EXTERNAL_STORAGE` и `QUERY_ALL_PACKAGES`
  могут детектировать manager; модуль закрывает файловые векторы,
  а не межпроцессные.

## Лицензия

GPL-3.0 — см. [LICENSE](LICENSE).

Сторонние компоненты:

- **KernelSU** — GPL-3.0 (https://github.com/tiann/KernelSU)
- **Shizuku API** — Apache-2.0 (https://github.com/RikkaApps/Shizuku-API)
- `cred_slot_ksu` — исследовательский PoC для CVE-2026-99491,
  права принадлежат авторам оригинального PoC

## Благодарности

- tiann / KernelSU
- RikkaApps / Shizuku
- авторам публичных PoC CVE-2026-99491
