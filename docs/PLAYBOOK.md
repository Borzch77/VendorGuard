# Vendor Guard — playbook

Компактная операционная памятка. Читать только нужный раздел.

## Paths
- Live module: `/data/adb/modules/vendorguard`
- Source: `~/vendorguard/VendorGuard_v3.0/module`
- Build/publish: `~/vendorguard/build-vendorguard.sh`
- Releases: `/data/media/0/Documents/VendorGuard/<version>/`
- Checksums: `/data/media/0/Documents/VendorGuard/SHA256SUMS`
- WebUI: `module/webroot/index.html` (inline JS)
- Backend: `module/scripts/webapi.sh`, logic: `module/core.sh`
- Config: `module/config.tsv` (`pkg|freeze|network|appops|stub`)
- Presets: `module/presets/{telemetry,optimal,maximal,extreme}.tsv`
- Selective: `module/selective.tsv` (`pkg|label|component,component,...`)
- State: `module/state/` (never ship in zip): `applied.tsv` + `applied.bak`,
  `selective.list`, `config.saved.tsv`, `pre_disabled.list`, `health.tsv`.

## Quick commands
```sh
su -c 'sh /data/adb/modules/vendorguard/scripts/webapi.sh status'
su -c 'sh /data/adb/modules/vendorguard/scripts/webapi.sh health'
su -c 'sh /data/adb/modules/vendorguard/scripts/webapi.sh preset optimal'
su -c 'sh /data/adb/modules/vendorguard/scripts/webapi.sh selective com.transsion.smartpanel'
su -c 'sh /data/adb/modules/vendorguard/scripts/webapi.sh updateblock on'
su -c 'dumpsys package com.transsion.smartpanel | grep -m1 "User 0:"'
```

- `status` prints sections: module/config/applied/installed/missing/pre_disabled/
  update_block/preset/selective/health/monitor/log.
- `health|check` writes `state/health.tsv`; first line matters.
- `set <pkg> <freeze|network|appops|stub> <0|1>` toggles one patch.
- `selective <pkg>` / `unselective <pkg>` явно включают/выключают точечный профиль.
- `aggressive on|off` are legacy aliases for `preset extreme|optimal`.

## Presets
- `telemetry`: nothing frozen; packages that were frozen get `network=1,appops=1`.
- `optimal`: full freeze of service packages without user features; selective
  profiles for packages with useful features. Updates excluded.
- `maximal`: optimal + full freeze smartpanel, microintelligence, zahooc,
  connectx.mirror.source, com.transsnet.store, nephilim.
- `extreme`: all non-update packages frozen, except protected
  `com.scorpio.securitycom`, `tech.palm.id`, `tech.palm.find` (network only)
  and `com.transsion.phonemaster` (selective extras only).
- `com.transsion.phonemaster` is never frozen by optimal/maximal/extreme:
  freeze=0, only ad/analytics/Firebase/push/autoclean/health-scan/recommendation
  components from `selective.tsv` are disabled. Autostart
  (`AutoStartActivity`, `AutoStartPermissionGuideActivity`), memory whitelist
  (`MemoryAccelerateWhitelistActivity2`), core services/receivers and providers
  stay enabled. Telemetry keeps components enabled (network/appops only).
  `files/autostartlist.xml` is a legacy mirror not used on Android 14
  (`ro.proc_mgr.support=1`); the live autostart list is in ActivityManager.
- Manual edits auto-detect `custom`.
- `com.transsion.systemupdate` and `com.transsion.plat.appupdate` are never
  changed by presets; only `updateblock on|off`. Toggle is explicit: `on`
  force-disables even a pre-disabled updater, `off` force-enables it and clears
  its pre-disabled entry.

## Pre-disabled
- `state/pre_disabled.list` — packages already `enabled=3` before first apply.
- `state/pre_disabled.original.list` — snapshot used if the list is lost.
- They stay disabled when the module is disabled/uninstalled and show green ✓.
- Do not delete entries just because a preset "needs" the package.
- Исключение: `updateblock off` явно включает апдейтер и убирает его из списка.

## Selective mode
- Package stays `enabled=1`; only listed components are disabled.
- Active set is explicit: `state/selective.list` (one package per line).
- `selective <pkg>` clears freeze/network/appops and enables the component list.
- `unselective <pkg>` removes the package from the list and re-enables components.
- Presets set the list: optimal/maximal/extreme = every non-frozen profile
  with components, including domain-only (`-`) profiles such as iotservice
  where present; telemetry = empty.
- Domain-only profiles have no component control in UI; they show as selective
  enabled because telemetry is cut at the DNS/hosts level.
- Examples: smartpanel (Ask AI, Game Mode, translate, Turbo/videocall),
  zahooc (TpmsService, TpmsUninstallService, RepairModeActivity),
  batterylab (`SmartPowerCloudControlReceiver`), mol (`CollectReceiver`).

## Change workflow
1. Read `STATE.md`; inspect only the affected function with `grep -n`.
2. Edit source under `~/vendorguard/VendorGuard_v3.0/module`.
3. Check:
   ```sh
   sh -n module/core.sh
   sh -n module/scripts/webapi.sh
   awk '/<script>/{f=1;next}/<\/script>/{f=0}f' module/webroot/index.html > /tmp/vg.js
   node --check /tmp/vg.js
   ```
4. Test on live without touching config/state: copy only changed files
   (`core.sh`, `scripts/webapi.sh`, `webroot/index.html`, `selective.tsv`,
   `presets/*.tsv`, `module.prop`) to `/data/adb/modules/vendorguard/`.
5. Run `health`; expect `fail=0`, `missing=0`.
6. Bump `version` and `versionCode` in `module.prop` only with user approval.
7. Build and publish:
   ```sh
   sh ~/vendorguard/build-vendorguard.sh
   cd /data/media/0/Documents/VendorGuard
   sha256sum v*/VendorGuard-*.zip > SHA256SUMS
   chmod 0664 SHA256SUMS; chown 10232:1023 SHA256SUMS
   ```
8. Verify zip:
   ```sh
   unzip -p vX/VendorGuard-vX.zip module.prop | grep version=
   unzip -l vX/VendorGuard-vX.zip | grep -E 'presets/|selective.tsv'
   unzip -l vX/VendorGuard-vX.zip | grep -c 'state/'   # must be 0
   find /data/media/0/Documents/VendorGuard/vX/source -name state -o -name 'module.log*'  # empty
   ```

## UI rules (`index.html`)
- Pre-disabled => green check, label "Отключён до установки модуля".
- Yellow only for real warnings (pending reboot, missing, module disabled).
- Update packages: per-package buttons locked; only the update toggle.
- Selective packages: button reflects `state/selective.list`; toggle is on/off.
- Network button only for unique UID; AppOps available for every package.
- `PRESET_NOTES` / `PRESET_CONFIRM` must describe actual behavior.
- Descriptions are built from real patches; do not claim functions are kept if
  the package is frozen.
- Inline JS must pass `node --check` after every edit.

## Health
- Good: `PARTIAL|ok=...|unsupported=...|fail=0|missing=0`.
- `unsupported` = shared UID 1000 (overlaysuw, smartpanel, microintelligence,
  zahooc, tabe, succ, mol, nephilim, kolun.aiservice); network cannot be
  per-package.
- `applied` count depends on preset; do not compare across presets.
- Health also checks selective components, stub overlay files and that
  pre-disabled packages are still `enabled=3`; these add OK/FAIL rows.
- Check rotation: `settings get system accelerometer_rotation` = 1.
- Check battery: `settings put global low_power 0` returns without error.

## Pitfalls
- `su -c '...'` quoting: keep the whole command in single quotes.
- Never ship `state/*`; it contains local package state and pre-disabled lists.
- Do not overwrite live `config.tsv`/`state/` when only testing code.
- Do not change the system update toggle without user request.
- Do not release without explicit approval.