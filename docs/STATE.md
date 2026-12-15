# Vendor Guard — состояние проекта

Документ описывает состояние кода и релиза, а не состояние какого-либо
конкретного устройства.

## Версия и релиз
- Актуальная версия: v4.1 (versionCode 410). Аудит пунктов 1–14 закрыт.
- Готовый архив: `releases/VendorGuard-v4.1.zip`,
  SHA256 `1e9970506749cdb9acec6046fab3c72137656f2a161120b374cbc1f7da148df5`.
- Исходники модуля: `module/` в этом репозитории. Сборка: `sh build-vendorguard.sh`.
- Изменение по PhoneMaster (точечная блокировка компонентов) подготовлено, но
  не выпущено; перед релизом нужен reboot-тест.

## Что изменилось в 4.0–4.1
- Explicit selective state `state/selective.list`; `selective`/`unselective`
  toggle it. Presets include every non-frozen profile, including domain-only
  ones (`iotservice` has no component control and shows as enabled).
- `telemetry` no longer disables components; restores them on migration.
- Update toggle force-overrides pre-disabled updaters in both directions.
- Active config saved to `state/config.saved.tsv`; restored on zip install.
- `state/applied.bak` restores applied records if the main file is lost.
- Hidden detection uses `pm list packages -u`: a real uninstall is now MISSING.
- Process checks include `pkg:service`; `kill_pkg` завершает все процессы.
- WebAPI returns ERR/rc on busy lock or failed apply/revert/preset/health.
- Health also checks selective components, stub overlay files, pre-disabled.
- `service.sh`/boot-completed clear `pending_reboot` only after success.
- Module files are root-owned; uninstall removes both service.d scripts.
- Published `source/` and zip exclude `state/*`, logs and stub overlays.
- Dead code removed; protected packages cannot be frozen.

## Поведение
- Presets: telemetry / optimal / maximal / extreme / custom.
- optimal: полная блокировка imagesearch, overlaysuw, questionnaire, mol,
  nephilim, cloudserver; точечно smartpanel, zahooc, batterylab, phonemaster.
- maximal: optimal + полная блокировка smartpanel, microintelligence, zahooc,
  connectx.mirror.source, com.transsnet.store; точечно batterylab, iotservice,
  phonemaster.
- extreme: всё, кроме защищённых scorpio / palm.id / palm.find; точечно phonemaster.
- Packages disabled before install (pre-disabled) stay disabled after module
  off/uninstall.
- systemupdate/plat.appupdate управляются только переключателем updateblock.

## Ограничения
- Без явного одобрения версию и `versionCode` не поднимать, релиз не публиковать.
- Архив обязан исключать `state/*` и `module.log*`.
- По умолчанию остаются рабочими: поворот экрана, экономия энергии, Smart Panel,
  жесты, трансляция, Palm Store.

## Диагностика
- Health проверяет компоненты, stub-оверлеи и pre-disabled.
- Формат строки: `META|<время>|PARTIAL|ok=<n>|unsupported=<n>|fail=<n>|missing=<n>`.
- `unsupported` означает общий UID 1000, а не ошибки; `fail` должен быть 0.
