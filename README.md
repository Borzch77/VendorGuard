# Vendor Guard v4.2.1

KernelSU-модуль для Infinix X6710: блокирует вендорскую телеметрию, облако и
«безопасность», не ломая полезные функции (поворот экрана, экономию энергии,
Smart Panel, жесты, трансляцию, Palm Store). Управление — WebUI в KernelSU
Manager; сторонние приложения не затрагиваются.

Текущий релиз: **v4.2.1 (versionCode 412)**. Готовый zip —
[`releases/VendorGuard-v4.2.1.zip`](releases/VendorGuard-v4.2.1.zip),
SHA256 `15a9e4469eea5fbf449ff156d3a8b915601b35f69071193008c76b396e3955b0`
(см. `SHA256SUMS`).

## Новое в v4.2.1

- **Собственная сетевая цепочка `VG_OUTPUT`**: правила IPv4/IPv6 модуля
  изолированы от остального firewall; очистка устаревших правил не затрагивает
  чужие записи. Старые правила модуля аккуратно переносятся из `OUTPUT`.
- **Надёжные selective и rollback**: снимки компонентов сохраняют исходно
  отключённые записи, блокировки не дают операциям пересекаться, а watchdog
  выполняет полный откат даже при потере `applied.tsv`.
- **Исправленный WebUI Phone Master**: корректно показываются активный точечный
  профиль, состояние компонентов и ошибки операций; уточнены подсказки пресетов.

## Установка

1. Установить KernelSU и открыть KernelSU Manager.
2. Добавить модуль из `releases/VendorGuard-v4.2.1.zip` (или скопировать zip на
   устройство и выбрать «Install from storage»).
3. Перезагрузить устройство.
4. Открыть WebUI модуля в KernelSU Manager и выбрать пресет.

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
- `docs/TECHNICAL_SPEC.md` — техническое описание.
- `.github/workflows/ci.yml` — проверка синтаксиса, гигиены архива и контрольной суммы.
- `SHA256SUMS` — контрольные суммы релизов.
