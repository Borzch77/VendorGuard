#!/system/bin/sh
# Ранний запуск: сеть и AppOps можно ставить до полной готовы PackageManager.
MOD=/data/adb/modules/vendorguard
[ -f "$MOD/disable" ] && exit 0
. "$MOD/core.sh"
ensure_dirs
wait_pm || { log "service.sh: PackageManager не готов"; exit 0; }
if apply_all; then
    rm -f "$PENDING"
    log "service.sh: патчи применены"
else
    log "service.sh: apply_all не завершён (занято/ошибка), pending сохранён"
fi