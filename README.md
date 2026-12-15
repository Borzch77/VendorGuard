# Vendor Guard v4.2

KernelSU-модуль для Infinix X6710: блокирует вендорскую телеметрию, облако и
«безопасность», не ломая полезные функции (поворот экрана, экономию энергии,
Smart Panel, жесты, трансляцию, Palm Store). Управление — WebUI в KernelSU
Manager; сторонние приложения не затрагиваются.

Текущий релиз: **v4.2 (versionCode 411)**. Готовый zip —
[`releases/VendorGuard-v4.2.zip`](releases/VendorGuard-v4.2.zip),
SHA256 `1b4ae42be3b654e99b46cf181ea189193bf4aff37aa1b60f53a89e51cc7b5839`
(см. `SHA256SUMS`).

## Новое в v4.2

- **PhoneMaster больше не блокируется полностью**: пакет остаётся включённым.
  Работают автозапуск, белый список памяти, Smart Panel, поворот, батарея,
  жесты, трансляция, Palm Store.
- Точечно отключаются 51 рекламный/аналитический/облачный компонент
  (Hisavana, Facebook, GMS Ads, Firebase, push, autoclean, health-scan,
  рекомендации); профиль PhoneMaster не замораживается в optimal/maximal/extreme
  (`0|0|0|0`).
- Точечный режим из `selective.tsv` применяется в optimal/maximal/extreme и
  проверяется health-check; автозапуск, белый список памяти, основные сервисы,
  receivers и providers остаются включёнными.

## Установка

1. Установить KernelSU и открыть KernelSU Manager.
2. Добавить модуль из `releases/VendorGuard-v4.2.zip` (или скопировать zip на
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

Конфиг и состояние сохраняются в `state/` на устройстве и переживают
обновление модуля; `state/applied.bak` восстанавливает записи при потере
основного файла. Переключатель обновлений реально включает/выключает апдейтеры.

## Health

Команда/кнопка health проверяет компоненты, stub-оверлеи и pre-disabled.
Формат: `META|<время>|PARTIAL|ok=<n>|unsupported=<n>|fail=<n>|missing=<n>`.
`unsupported` — это общий UID 1000, не ошибки.

## Структура репозитория

- `module/` — исходники KernelSU-модуля (`core.sh`, `customize.sh`, `scripts/`,
  `webroot/`, `presets/`, `module.prop`, `config.tsv`, `selective.tsv`).
- `releases/` — готовые zip-архивы релизов.
- `docs/STATE.md` — состояние кода и релиза, версия, ограничения.
- `docs/PLAYBOOK.md` — команды, пресеты, порядок изменений и выпуска.
- `docs/AGENTS.md` — правила работы с проектом.
- `docs/TECHNICAL_SPEC.md` — техническое описание.
- `build-vendorguard.sh` — сборка и публикация архива.
- `.github/workflows/ci.yml` — проверка синтаксиса, гигиены архива и контрольной суммы.

## Правила выпуска

Версию и `versionCode` поднимать и публиковать релиз только после явного
одобрения. Архив обязан исключать `state/*`, `module.log*` и системные разделы.
Полное описание состояния кода и релиза — в `docs/STATE.md`.
