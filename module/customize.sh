#!/system/bin/sh
# KernelSU/Magisk: выполняется при установке zip.
# $MODPATH при установке указывает на каталог модуля.
MODDIR="${MODPATH:-/data/adb/modules/vendorguard}"
OLD=/data/adb/modules/vendorguard

# Обновление поверх установленного модуля: переносим state и активный конфиг,
# иначе zip перезапишет config.tsv дефолтным пресетом.
if [ "$MODDIR" != "$OLD" ] && [ -d "$OLD" ]; then
    mkdir -p "$MODDIR/state"
    cp -a "$OLD/state/." "$MODDIR/state/" 2>/dev/null
    # Старый конфиг на случай, если saved-копии ещё нет.
    if [ ! -s "$MODDIR/state/config.saved.tsv" ] && [ -s "$OLD/config.tsv" ] && grep -q '|' "$OLD/config.tsv"; then
        cp -f "$OLD/config.tsv" "$MODDIR/state/config.saved.tsv" 2>/dev/null
    fi
    # Старые stub-оверлеи больше не нужны.
    rm -rf "$OLD/system" "$OLD/vendor" "$OLD/product" "$OLD/system_ext" "$OLD/odm" 2>/dev/null
fi

# state/ не входит в zip, поэтому saved-конфиг переживает и прямую распаковку.
if [ -s "$MODDIR/state/config.saved.tsv" ] && grep -q '|' "$MODDIR/state/config.saved.tsv"; then
    cp -f "$MODDIR/state/config.saved.tsv" "$MODDIR/config.tsv" 2>/dev/null
fi
rm -rf "$MODDIR/state/lock" 2>/dev/null

mkdir -p "$MODDIR/state/stubs" "$MODDIR/system"
[ -f "$MODDIR/state/applied.tsv" ] || : > "$MODDIR/state/applied.tsv"

# Чистим старые/ошибочные оверлеи (v1 писал APK не в те корни) и записи stub.
rm -rf "$MODDIR/system" "$MODDIR/vendor" "$MODDIR/product" "$MODDIR/system_ext" "$MODDIR/odm"
mkdir -p "$MODDIR/system"
rm -f "$MODDIR/state/stubs/"*.paths 2>/dev/null
# Устаревшие кэши v2 (полный список пакетов устройства).
rm -f "$MODDIR/state/.pminst" "$MODDIR/state/.pmuids" 2>/dev/null
if [ -f "$MODDIR/state/applied.tsv" ]; then
    awk -F'|' '$2 != "stub"' "$MODDIR/state/applied.tsv" > "$MODDIR/state/applied.tsv.tmp" 2>/dev/null \
        && mv "$MODDIR/state/applied.tsv.tmp" "$MODDIR/state/applied.tsv"
fi
cp -f "$MODDIR/state/applied.tsv" "$MODDIR/state/applied.bak" 2>/dev/null
rm -f "$MODDIR/state/.selective_migrated" 2>/dev/null
# Сохраняем восстановленный конфиг для следующих обновлений.
if [ -f "$MODDIR/config.tsv" ]; then
    cp -f "$MODDIR/config.tsv" "$MODDIR/state/config.saved.tsv" 2>/dev/null
fi

# Права: скрипты должны быть исполняемыми, иначе service.sh не запустится.
chown -R 0:0 "$MODDIR" 2>/dev/null
chmod 0755 "$MODDIR" 2>/dev/null
chmod 0755 "$MODDIR"/*.sh "$MODDIR"/scripts/*.sh 2>/dev/null
chmod 0644 "$MODDIR"/module.prop "$MODDIR"/config.tsv "$MODDIR"/webroot/* 2>/dev/null
find "$MODDIR/system" -type d -exec chmod 0755 {} \; 2>/dev/null
find "$MODDIR/system" -type f -exec chmod 0644 {} \; 2>/dev/null

# Откат при выключении модуля. boot-completed.sh KernelSU запускает сам из
# корня модуля; старый service.d-дубликат удаляем.
mkdir -p /data/adb/service.d
rm -f /data/adb/service.d/zz-vendorguard-boot.sh 2>/dev/null
cp -f "$MODDIR/watchdog.sh" /data/adb/service.d/zz-vendorguard-cleanup.sh 2>/dev/null
chown 0:0 /data/adb/service.d/zz-vendorguard-cleanup.sh 2>/dev/null
chmod 0755 /data/adb/service.d/zz-vendorguard-cleanup.sh 2>/dev/null

echo "- Vendor Guard установлен: $MODDIR"
