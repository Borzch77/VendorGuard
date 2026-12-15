# Vendor Guard — состояние проекта

Документ описывает состояние кода и релиза, а не состояние какого-либо
конкретного устройства.

## Версия и релиз
- Актуальная версия: v4.2 (versionCode 411).
- Готовый архив: `releases/VendorGuard-v4.2.zip`,
  SHA256 `1b4ae42be3b654e99b46cf181ea189193bf4aff37aa1b60f53a89e51cc7b5839`.
- Исходники модуля: `module/` в этом репозитории. Сборка: `sh build-vendorguard.sh`.

## Что изменилось в v4.2
- PhoneMaster больше не блокируется полностью: точечно отключаются 51
  рекламный/аналитический/облачный компонент (Hisavana, Facebook, GMS Ads,
  Firebase, push, autoclean, health-scan, рекомендации).
- Работают автозапуск, белый список памяти, Smart Panel, поворот, батарея,
  жесты, трансляция, Palm Store.
- Профиль phonemaster `0|0|0|0` в optimal/maximal/extreme; `selective.tsv`
  применяется в этих пресетах и проверяется health-check. Автозапуск, белый
  список памяти, основные сервисы, receivers и providers остаются включёнными.
- В telemetry компоненты остаются включёнными (только network/appops).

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
