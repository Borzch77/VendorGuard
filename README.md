# Vendor Guard v4.1

KernelSU-модуль для Infinix X6710: блокирует вендорскую телеметрию, облако и
«безопасность», не ломая полезные функции (поворот экрана, экономию энергии,
Smart Panel, жесты, трансляцию, Palm Store). Управление — WebUI в KernelSU
Manager; сторонние приложения не затрагиваются.

Текущий релиз: **v4.1 (versionCode 410)**. Готовый zip —
[`releases/VendorGuard-v4.1.zip`](releases/VendorGuard-v4.1.zip),
SHA256 `1e9970506749cdb9acec6046fab3c72137656f2a161120b374cbc1f7da148df5`
(см. `SHA256SUMS`).

## Установка

1. Установить KernelSU и открыть KernelSU Manager.
2. Добавить модуль из `releases/VendorGuard-v4.1.zip` (или скопировать zip на
   устройство и выбрать «Install from storage»).
3. Перезагрузить устройство.
4. Открыть WebUI модуля в KernelSU Manager и выбрать пресет.

Сборка из исходников: `sh build-vendorguard.sh` (создаёт zip из `module/` без
`state/*`, логов и системных разделов).

## Управление и конфигурация

WebUI в KernelSU → страница модуля. Доступны пресеты и точечная блокировка:

| Пресет | Что делает |
| --- | --- |
| `telemetry` | только телеметрия, остальное включено |
| `optimal` | полная блокировка imagesearch, overlaysuw, questionnaire, mol, nephilim, cloudserver; точечно smartpanel, zahooc, batterylab, phonemaster |
| `maximal` | optimal + полная блокировка smartpanel, microintelligence, zahooc, connectx.mirror.source, com.transsnet.store; точечно batterylab, iotservice, phonemaster |
| `extreme` | всё, кроме защищённых scorpio / palm.id / palm.find; точечно phonemaster |
| `custom` | создаётся при ручном изменении настроек |

Текущее состояние на устройстве: `preset=maximal`, точечно включены
`batterylab`, `iotservice`, `phonemaster`; 14 пакетов уже были отключены до
установки (pre-disabled) и остаются выключёнными.

Конфиг и состояние сохраняются в `state/` на устройстве и переживают
обновление модуля; `state/applied.bak` восстанавливает записи при потере
основного файла. Переключатель обновлений реально включает/выключает апдейтеры.

## Health

Команда/кнопка health проверяет компоненты, stub-оверлеи и pre-disabled.
Пример: `META|2026-12-14 21:49:52|PARTIAL|ok=48|unsupported=9|fail=0|missing=0`.
`unsupported` — это общий UID 1000, не ошибки.

## Структура репозитория

- `module/` — исходники KernelSU-модуля (`core.sh`, `customize.sh`, `scripts/`,
  `webroot/`, `presets/`, `module.prop`, `config.tsv`, `selective.tsv`).
- `releases/` — готовые zip-архивы релизов.
- `docs/STATE.md` — текущее состояние, версия, health, ограничения.
- `docs/PLAYBOOK.md` — команды, пресеты, порядок изменений и выпуска.
- `docs/AGENTS.md` — правила работы с проектом.
- `docs/TECHNICAL_SPEC.md` — техническое описание.
- `build-vendorguard.sh` — сборка и публикация архива.
- `.github/workflows/ci.yml` — проверка синтаксиса, гигиены архива и контрольной суммы.

## Правила выпуска

Версию и `versionCode` поднимать и публиковать релиз только после явного
одобрения. Архив обязан исключать `state/*`, `module.log*` и системные разделы.
Полное состояние и незавершённые проверки — в `docs/STATE.md`.
