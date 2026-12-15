# Vendor Guard v4.1 — KernelSU module

1. Read `STATE.md` first; `PLAYBOOK.md` only by section (`grep -n` + offset). Skip `module.log*`, zips, `state/*` dumps.
2. Source: `VendorGuard_v3.0/module`; live: `/data/adb/modules/vendorguard`; build: `sh build-vendorguard.sh`; releases: `/data/media/0/Documents/VendorGuard/<ver>/`.
3. No whole-project scan; `rg`/`grep -n` + small ranges. Never read archives/logs/dumps unless asked.
4. Keep `STATE.md` ≤60ln; rewrite at milestones, no history.
5. Validate: `sh -n core.sh`, `sh -n scripts/webapi.sh`, inline JS `node --check`.
6. Release/version bump only with approval; zip must exclude `state/`.
7. Keep rotation, battery, Smart Panel, gestures, transfer, Palm Store working.
8. Report: status, changed files, checks, next step. No full logs/diffs.
