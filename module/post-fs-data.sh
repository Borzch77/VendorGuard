#!/system/bin/sh
# Systemless-оверлеи поднимаются ядром KSU из папки system/ до загрузки framework.
MOD=/data/adb/modules/vendorguard
[ -f "$MOD/disable" ] && exit 0
. "$MOD/core.sh"
ensure_dirs
log "post-fs-data: overlays готовы"