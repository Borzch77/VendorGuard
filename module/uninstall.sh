#!/system/bin/sh
# Полный откат при удалении модуля.
MOD=/data/adb/modules/vendorguard
if [ -f "$MOD/core.sh" ]; then
    . "$MOD/core.sh"
    revert_all
fi
rm -f /data/adb/service.d/zz-vendorguard-cleanup.sh \
      /data/adb/service.d/zz-vendorguard-boot.sh 2>/dev/null
/system/bin/log -t VendorGuard "uninstalled, changes reverted" 2>/dev/null
exit 0