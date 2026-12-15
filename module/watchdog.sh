#!/system/bin/sh
# Ставится в /data/adb/service.d/ при установке.
# После выключения через Manager делаем один полный откат, включая selective,
# AppOps и stub — даже если applied.tsv пуст или потерян.
MOD=/data/adb/modules/vendorguard
DONE="$MOD/state/watchdog.reverted"
if [ ! -f "$MOD/disable" ]; then
    rm -f "$DONE"
    exit 0
fi
[ -f "$DONE" ] && exit 0
[ -f "$MOD/core.sh" ] || exit 0
. "$MOD/core.sh"
log "watchdog: модуль выключен — выполняю откат"
if revert_all; then
    touch "$DONE"
fi
exit 0