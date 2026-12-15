# Vendor Guard — state

## Now
- Source and live: v4.1 (410). Audit items 1–14 fixed; v4.1 is the release build.
- Live: preset=maximal, selective=[batterylab, iotservice, phonemaster], pre_disabled=14.
- Live health: `META|2026-12-14 21:49:52|PARTIAL|ok=48|unsupported=9|fail=0|missing=0`.
  `unsupported` = shared UID 1000, not errors.
- PhoneMaster (unreleased change): config freeze=0; selective.tsv disables 51
  ad/analytics/Firebase/push/autoclean/health-scan/recommendation components.
  Autostart/whitelist UI, core services/receivers/providers stay enabled.
  Live package enabled; AutoStartActivity works; os_whitelist_provider and
  deviceidle whitelist intact; whitelist files restored to pre-test contents.
- `autostartlist.xml` is 0 bytes and is a legacy mirror; on Android 14
  (`ro.proc_mgr.support=1`) the live autostart list is in ActivityManager.
- update_block shows 1 because both updaters were disabled before install;
  `updateblock off` force-enables them and clears their pre-disabled entries.
- Release: `Documents/VendorGuard/v4.1/VendorGuard-v4.1.zip`
  SHA256 `1e9970506749cdb9acec6046fab3c72137656f2a161120b374cbc1f7da148df5`.
- Source: `~/vendorguard/VendorGuard_v3.0/module`
- Build: `sh ~/vendorguard/build-vendorguard.sh`

## What changed in 4.0–4.1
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

## Behavior
- Presets: telemetry / optimal / maximal / extreme / custom.
- optimal: full freeze imagesearch, overlaysuw, questionnaire, mol, nephilim,
  cloudserver; selective smartpanel, zahooc, batterylab, phonemaster.
- maximal: optimal + full freeze smartpanel, microintelligence, zahooc,
  connectx.mirror.source, com.transsnet.store; selective batterylab, iotservice,
  phonemaster.
- extreme: full freeze all except protected scorpio/palm.id/palm.find and
  selective phonemaster.
- pre-disabled stay green and disabled on module off/uninstall.
- systemupdate/plat.appupdate only via updateblock toggle.

## Constraints
- No release without explicit user approval; bump patch version + versionCode.
- Zip must exclude `state/*` and `module.log*`.
- Keep rotation, battery, Smart Panel, gestures, transfer, Store working by default.
- Pre-disabled (14): systemupdate, plat.appupdate, hoffnung, sru,
  statisticalsales, trancare, tranengine, uxdetector, overlaysuw, questionnaire,
  cloudserver, kolun.aiservice, mol, nephilim.

## Next
- Reboot-test selective state/AutoStartActivity; release only with approval.
