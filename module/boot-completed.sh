#!/system/bin/sh
# KernelSU вызывает этот скрипт после BOOT_COMPLETED (из корня модуля).
# Вендорные хуки иногда сбрасывают disable-user — фиксируем состояние ещё раз.
MOD=/data/adb/modules/vendorguard
[ -f "$MOD/core.sh" ] || exit 0
[ -f "$MOD/disable" ] && exit 0
. "$MOD/core.sh"
ensure_dirs
wait_pm || exit 0
sleep 5
apply_all
a=$?
health_check
h=$?
[ "$a" = "0" ] && rm -f "$PENDING"
log "boot-completed: apply=$a health=$h"
