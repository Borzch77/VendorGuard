#!/system/bin/sh
# Ставится в /data/adb/service.d/ при установке.
# Если модуль выключен через Manager, но после перезагрузки остались applied-патчи — откатываем.
MOD=/data/adb/modules/vendorguard
[ -f "$MOD/disable" ] || exit 0
[ -s "$MOD/state/applied.tsv" ] || exit 0
[ -f "$MOD/core.sh" ] || exit 0
. "$MOD/core.sh"
log "watchdog: модуль выключен — выполняю откат"
revert_all
exit 0