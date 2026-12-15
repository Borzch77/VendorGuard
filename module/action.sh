#!/system/bin/sh
# Кнопка действия в KernelSU Manager: применить сейчас.
MOD=/data/adb/modules/vendorguard
[ -f "$MOD/disable" ] && { echo "Модуль выключен"; exit 0; }
. "$MOD/core.sh"
ensure_dirs
apply_all
health_check
echo "Готово. Health: $(head -n1 "$HEALTH" 2>/dev/null | cut -d'|' -f3). Лог: $MOD/module.log"