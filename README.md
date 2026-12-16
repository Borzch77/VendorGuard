# Vendor Guard v5.0.0

KernelSU-модуль для Infinix X6710: блокирует вендорскую телеметрию, облако,
«безопасность» и bloat-компоненты Infinix/Transsion, не ломая полезные функции
(поворот экрана, экономию энергии, Smart Panel, жесты, трансляцию, Palm Store).
Управление — WebUI в KernelSU Manager; сторонние приложения не затрагиваются.

Текущий релиз: **v5.0.0 (versionCode 500)**. Готовый zip —
[`releases/VendorGuard-v5.0.0.zip`](releases/VendorGuard-v5.0.0.zip),
SHA256 `d70a2bee56fe25eaaa6d016a85459bcaa2cbfc88cfd960215fa10c9fd7896d9e`
(см. `SHA256SUMS`).

## Новое в v5.0.0

- **Расширенный блоклист вендорского bloat-софта Infinix/Transsion** — добавлены
  12 пакетов:
  - реклама/аналитика: `com.rlk.weathers`, `com.transsion.carlcare`,
    `com.transsion.hamal`;
  - рекомендации/новости: `com.transsion.kolun.assistant`,
    `com.transsion.magazineservice.xos`, `com.trassion.infinix.xclub`;
  - темы/дублирующие/инженерные: `com.transsion.agingfunction`,
    `com.transsion.aisettings`, `com.transsion.livewallpaper.magictouch`,
    `com.transsion.magicfont`, `com.transsion.magicshow`,
    `com.transsion.manualguide`.
- Для добавленных пакетов включены `freeze + appops`; для уникальных UID также
  `network`. Пакеты с общим UID 1000 получают `freeze + appops` без `network`.
- В `config.tsv` и `presets/*.tsv` добавлены секции-комментарии по категориям;
  при применении пресета комментарии сохраняются.
- В `module.log` добавлено логирование пропусков выключенных патчей:
  `skip <pkg> <patch> (0 в config)`.
- Линейка **v4** (v4.2.1) остаётся без этих дополнительных компонентов;
  **v5.0.0** — версия с расширенным блоклистом.
- Метод блокировки и защита критических пакетов не менялись: SMS, FM-радио,
  игровой центр, здоровье, OTA и апдейтер не добавлены в блоклист.
- При обновлении с v4 активный конфиг сохраняется; чтобы применить новый
  блоклист, выберите пресет в WebUI.

## Установка

1. Установить KernelSU и открыть KernelSU Manager.
2. Добавить модуль из `releases/VendorGuard-v5.0.0.zip` (или скопировать zip на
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
