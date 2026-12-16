#!/system/bin/sh
# Vendor Guard — общее ядро. Не запускается само, только подключается скриптами.
MOD=/data/adb/modules/vendorguard
CONF="$MOD/config.tsv"
STATE="$MOD/state"
APPLIED="$STATE/applied.tsv"
APPLIED_BAK="$STATE/applied.bak"
LOG="$MOD/module.log"
PENDING="$STATE/pending_reboot"
SBIN=/system/bin
UIDMAP="$STATE/uidmap.tsv"
UIDCOUNT="$STATE/uidcount.tsv"
MISSING="$STATE/missing.list"
HEALTH="$STATE/health.tsv"
UPDATE_BLOCK="$STATE/update_block"
UPDATE_PKGS="com.transsion.systemupdate com.transsion.plat.appupdate"
MON="$STATE/monitor.txt"
MONRUN="$STATE/monitor.running"
TCPDUMP=/data/adb/ksu/bin/tcpdump

APP_OPS="RUN_IN_BACKGROUND RUN_ANY_IN_BACKGROUND WAKE_LOCK START_FOREGROUND ACCESS_NOTIFICATIONS POST_NOTIFICATION READ_DEVICE_IDENTIFIERS GET_ACCOUNTS"

# Точечная блокировка: список пакетов и отключаемых компонентов.
SELECTIVE="$MOD/selective.tsv"
PRESETS="$MOD/presets"
PROTECTED_FREEZE="com.scorpio.securitycom tech.palm.id tech.palm.find"
# Явное состояние точечной блокировки: пакеты, у которых сейчас отключены компоненты.
SELSTATE="$STATE/selective.list"
# Копия активного конфига, переживает обновление zip-модуля.
CONFSAVE="$STATE/config.saved.tsv"

# Сетевые правила модуля живут только в собственной цепочке.
NETCHAIN=VG_OUTPUT

# Куда положить болванку в systemless-оверлее для данного APK.
# Magisk/KernelSU: $MOD/system -> /system, $MOD/vendor -> /vendor и т.д.
stub_root() {
    case "$1" in
        /vendor/*)     echo "$MOD/vendor" ;;
        /product/*)    echo "$MOD/product" ;;
        /system_ext/*) echo "$MOD/system_ext" ;;
        /odm/*)        echo "$MOD/odm" ;;
        *)             echo "$MOD/system" ;;
    esac
}

stub_dest() {
    apk="$1"
    case "$apk" in
        /system/*)     echo "$MOD/system/${apk#/system/}" ;;
        /vendor/*)     echo "$MOD/vendor/${apk#/vendor/}" ;;
        /product/*)    echo "$MOD/product/${apk#/product/}" ;;
        /system_ext/*) echo "$MOD/system_ext/${apk#/system_ext/}" ;;
        /odm/*)        echo "$MOD/odm/${apk#/odm/}" ;;
        *)             echo "$MOD/system/${apk#/}" ;;
    esac
}

ensure_dirs() {
    mkdir -p "$STATE/stubs" "$MOD/system"
    [ -f "$CONF" ] || {
        echo '#pkg|freeze|network|appops|stub' > "$CONF"
    }
    [ -f "$APPLIED" ] || : > "$APPLIED"
    # applied.tsv мог потеряться/обнулиться — восстанавливаем из копии.
    if [ ! -s "$APPLIED" ] && [ -s "$APPLIED_BAK" ]; then
        cp -f "$APPLIED_BAK" "$APPLIED" 2>/dev/null
    fi
    touch "$LOG"
}

log() {
    ensure_dirs
    if [ "$(wc -c < "$LOG" | tr -d ' ')" -gt 200000 ]; then
        tail -n 200 "$LOG" > "$LOG.1" 2>/dev/null
        : > "$LOG"
    fi
    printf '%s %s\n' "$(date '+%m-%d %H:%M:%S')" "$*" >> "$LOG"
}

# Один писатель за раз: service.sh и service.d могут стартовать параллельно.
lock_acquire() {
    n=0
    while ! mkdir "$STATE/lock" 2>/dev/null; do
        n=$((n + 1))
        if [ -f "$STATE/lock/ts" ]; then
            ts=$(cat "$STATE/lock/ts" 2>/dev/null)
            case "$ts" in ''|*[!0-9]*) ts=0 ;; esac
            if [ $(( $(date '+%s') - ts )) -gt 240 ]; then
                rm -rf "$STATE/lock"
                continue
            fi
        elif [ "$n" -ge 5 ]; then
            # Писатель мог умереть между mkdir и созданием ts.
            rm -rf "$STATE/lock"
            continue
        fi
        [ "$n" -ge 240 ] && return 1
        sleep 1
    done
    date '+%s' > "$STATE/lock/ts"
    LOCK_HELD=1
    return 0
}

lock_release() {
    [ "$LOCK_HELD" = "1" ] && rm -rf "$STATE/lock"
    LOCK_HELD=0
}

wait_pm() {
    i=0
    while [ "$i" -lt 60 ]; do
        "$SBIN/pm" list packages >/dev/null 2>&1 < /dev/null && return 0
        i=$((i + 1))
        sleep 1
    done
    return 1
}

# Кэш пакетов: один вызов pm на весь цикл. UID не считается постоянным.
refresh_pkg_cache() {
    "$SBIN/pm" list packages -U 2>/dev/null < /dev/null \
        | sed 's/^package://; s/ uid:/ /' > "$UIDMAP.tmp"
    mv "$UIDMAP.tmp" "$UIDMAP"
    "$SBIN/pm" list packages 2>/dev/null < /dev/null \
        | sed 's/^package://' > "$STATE/installed.list"
    awk '{c[$2]++} END { for (u in c) print u, c[u] }' "$UIDMAP" > "$UIDCOUNT"
}

get_uid() {
    [ -s "$UIDMAP" ] || refresh_pkg_cache
    u=$(awk -v p="$1" '$1 == p { print $2; exit }' "$UIDMAP")
    # Кэш мог обновиться в момент disable/enable — спрашиваем pm напрямую.
    if [ -z "$u" ]; then
        u=$("$SBIN/pm" list packages -U 2>/dev/null < /dev/null \
            | awk -v p="package:$1 " 'index($0,p)==1 { sub("uid:","",$2); print $2; exit }')
    fi
    echo "$u"
}

is_installed() {
    [ -s "$STATE/installed.list" ] || refresh_pkg_cache
    grep -qx "$1" "$STATE/installed.list"
}

uid_count() {
    awk -v u="$1" '$1 == u { print $2; exit }' "$UIDCOUNT"
}

# UID годится для network-патча только если он личный и не системный.
uid_unique_ok() {
    uid="$1"
    [ -n "$uid" ] || return 1
    [ "$uid" -ge 10000 ] 2>/dev/null || return 1
    cnt=$(uid_count "$uid")
    [ -n "$cnt" ] || cnt=$("$SBIN/pm" list packages -U 2>/dev/null < /dev/null | grep -c "uid:$uid$")
    [ "$cnt" = "1" ]
}

_presence_scan() {
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        is_installed "$pkg" || is_hidden "$pkg" || echo "$pkg" >> "$MISSING"
    done < "$CONF"
}

presence_check() {
    : > "$MISSING"
    _presence_scan
    # pm list packages иногда отдаёт неполный список сразу после boot.
    if [ -s "$MISSING" ]; then
        refresh_pkg_cache
        : > "$MISSING"
        _presence_scan
    fi
}

desired_network_uids() {
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        [ "$n" = "1" ] || continue
        is_installed "$pkg" || continue
        uid=$(get_uid "$pkg")
        uid_unique_ok "$uid" && echo "$uid"
    done < "$CONF" | sort -u
}

# Старые версии писали правила прямо в OUTPUT. Удаляем только UID, которые
# модуль реально записывал как свои; чужие firewall-правила не трогаем.
legacy_network_uids() {
    awk -F'|' '$2 == "network" && $3 ~ /^[0-9]+$/ { print $3 }' \
        "$APPLIED" "$APPLIED_BAK" 2>/dev/null | sort -u
}

delete_legacy_uid_rules() {
    uid="$1"
    [ -n "$uid" ] || return 0
    for fw in iptables ip6tables; do
        i=0
        while [ "$i" -lt 20 ]; do
            "$SBIN/$fw" -w -C OUTPUT -m owner --uid-owner "$uid" -j REJECT 2>/dev/null || break
            "$SBIN/$fw" -w -D OUTPUT -m owner --uid-owner "$uid" -j REJECT >/dev/null 2>&1
            i=$((i + 1))
        done
    done
}

ensure_network_chains() {
    for fw in iptables ip6tables; do
        "$SBIN/$fw" -w -S "$NETCHAIN" >/dev/null 2>&1 \
            || "$SBIN/$fw" -w -N "$NETCHAIN" >/dev/null 2>&1 || return 1
        "$SBIN/$fw" -w -C OUTPUT -j "$NETCHAIN" 2>/dev/null \
            || "$SBIN/$fw" -w -I OUTPUT 1 -j "$NETCHAIN" >/dev/null 2>&1 || return 1
    done
    return 0
}

migrate_legacy_network_rules() {
    [ -f "$STATE/.network_migrated" ] && return 0
    for uid in $(legacy_network_uids); do
        delete_legacy_uid_rules "$uid"
    done
    date '+%s' > "$STATE/.network_migrated"
}

remove_network_chains() {
    for fw in iptables ip6tables; do
        i=0
        while [ "$i" -lt 4 ] && "$SBIN/$fw" -w -C OUTPUT -j "$NETCHAIN" 2>/dev/null; do
            "$SBIN/$fw" -w -D OUTPUT -j "$NETCHAIN" >/dev/null 2>&1
            i=$((i + 1))
        done
        "$SBIN/$fw" -w -F "$NETCHAIN" >/dev/null 2>&1
        "$SBIN/$fw" -w -X "$NETCHAIN" >/dev/null 2>&1
    done
}

# В своей цепочке можно безопасно убирать UID, которых больше нет в конфиге.
reconcile_network_rules() {
    desired=$(mktemp 2>/dev/null || echo "$STATE/.desired")
    desired_network_uids > "$desired"
    for fw in iptables ip6tables; do
        current=$("$SBIN/$fw" -w -S "$NETCHAIN" 2>/dev/null \
            | sed -n 's/.*--uid-owner \([0-9][0-9]*\) -j REJECT.*/\1/p' | sort -u)
        for u in $current; do
            grep -qx "$u" "$desired" && continue
            i=0
            while [ "$i" -lt 20 ]; do
                "$SBIN/$fw" -w -C "$NETCHAIN" -m owner --uid-owner "$u" -j REJECT 2>/dev/null || break
                "$SBIN/$fw" -w -D "$NETCHAIN" -m owner --uid-owner "$u" -j REJECT >/dev/null 2>&1
                i=$((i + 1))
            done
            log "reconcile: убрано stale-правило uid=$u ($fw/$NETCHAIN)"
        done
    done
    rm -f "$desired" 2>/dev/null
}

conf_line() {
    awk -F'|' -v p="$1" '$1 == p { print; exit }' "$CONF" 2>/dev/null
}

set_conf() {
    pkg="$1"; f="$2"; n="$3"; a="$4"; s="$5"
    awk -v p="$pkg" -v v="$f|$n|$a|$s" '
        BEGIN { FS = OFS = "|" }
        $1 == p { $0 = p OFS v; found = 1 }
        { print }
        END { if (!found) print p OFS v }
    ' "$CONF" > "$CONF.tmp" && mv "$CONF.tmp" "$CONF"
    save_conf
    log "config: $pkg freeze=$f network=$n appops=$a stub=$s"
}

# Копия конфига для восстановления после обновления модуля через zip.
save_conf() {
    [ -f "$CONF" ] && cp -f "$CONF" "$CONFSAVE" 2>/dev/null
}

save_applied() {
    cp -f "$APPLIED" "$APPLIED_BAK" 2>/dev/null
}

has_applied() {
    awk -F'|' -v p="$1" -v q="$2" '
        $1 == p && $2 == q { found = 1; exit }
        END { exit found ? 0 : 1 }
    ' "$APPLIED" 2>/dev/null
}

record() {
    awk -F'|' -v p="$1" -v q="$2" '!( $1 == p && $2 == q )' "$APPLIED" > "$APPLIED.tmp" 2>/dev/null
    mv "$APPLIED.tmp" "$APPLIED"
    printf '%s|%s|%s\n' "$1" "$2" "$3" >> "$APPLIED"
    save_applied
}

unrecord() {
    awk -F'|' -v p="$1" -v q="$2" '!( $1 == p && $2 == q )' "$APPLIED" > "$APPLIED.tmp" 2>/dev/null
    mv "$APPLIED.tmp" "$APPLIED"
    save_applied
}

applied_detail() {
    awk -F'|' -v p="$1" -v q="$2" '$1 == p && $2 == q { print $3; exit }' "$APPLIED" 2>/dev/null
}

# Пакет установлен глобально, но скрыт для пользователя 0 (pm uninstall -k).
pkg_hidden_for_user() {
    is_installed "$1" && return 1
    "$SBIN/pm" list packages -u 2>/dev/null < /dev/null | grep -qx "package:$1"
}

# Пакет скрыт для пользователя 0 (fallback для PERSISTENT).
is_hidden() {
    [ "$(applied_detail "$1" freeze)" = "hidden" ] && return 0
    # Запись applied могла потеряться: пакет есть в pm -u, но не виден user 0.
    [ "$(conf_line "$1" | cut -d'|' -f2)" = "1" ] || return 1
    was_pre_disabled "$1" && return 1
    pkg_hidden_for_user "$1"
}

# Все процессы пакета, включая pkg:service.
pkg_proc_count() {
    ps -A -o NAME 2>/dev/null \
        | awk -v p="$1" '$0 == p || index($0, p ":") == 1 { n++ } END { print n + 0 }'
}

pkg_running() {
    [ "$(pkg_proc_count "$1")" -gt 0 ]
}

kill_pkg() {
    ps -A -o PID,NAME 2>/dev/null \
        | awk -v p="$1" '$2 == p || index($2, p ":") == 1 { print $1 }' \
        | while read -r pid; do
            [ -n "$pid" ] && kill -9 "$pid" 2>/dev/null
        done
}

# PERSISTENT-процесс система перезапускает после force-stop.
is_persistent() {
    "$SBIN/dumpsys" package "$1" 2>/dev/null < /dev/null \
        | grep -m1 'flags=\[' | grep -q 'PERSISTENT'
}

mark_pending() {
    touch "$PENDING"
    log "требуется перезагрузка"
}

# Сохраняем список пакетов, которые были уже disabled до установки модуля.
# Сканируем один раз: иначе после потери applied.tsv модуль примет собственные
# отключения за «было до установки».
remember_pre_disabled() {
    seen="$STATE/pre_seen.list"
    if [ -f "$STATE/.pre_scanned" ] && [ ! -f "$seen" ]; then
        # Миграция: старый первичный скан уже охватил тогдашний конфиг.
        while IFS='|' read -r pkg f n a s; do
            case "$pkg" in ''|\#*) continue ;; esac
            is_installed "$pkg" && echo "$pkg"
        done < "$CONF" > "$seen"
    fi
    if [ -f "$STATE/.pre_scanned" ] && [ ! -s "$STATE/pre_disabled.list" ] && [ -s "$STATE/pre_disabled.original.list" ]; then
        cp "$STATE/pre_disabled.original.list" "$STATE/pre_disabled.list"
    fi
    : >> "$STATE/pre_disabled.list"
    : >> "$seen"
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        grep -qx "$pkg" "$seen" 2>/dev/null && continue
        if has_applied "$pkg" freeze || is_hidden "$pkg"; then
            echo "$pkg" >> "$seen"
            continue
        fi
        # Отсутствующий пакет проверим снова, когда появится.
        is_installed "$pkg" || continue
        state=$("$SBIN/dumpsys" package "$pkg" 2>/dev/null < /dev/null | grep -m1 'User 0:' | sed -n 's/.*enabled=\([0-9]\).*/\1/p')
        if [ "$state" = "3" ]; then
            echo "$pkg" >> "$STATE/pre_disabled.list"
            log "pre-disabled: $pkg уже был disabled (state=3)"
        fi
        echo "$pkg" >> "$seen"
    done < "$CONF"
    sort -u "$STATE/pre_disabled.list" -o "$STATE/pre_disabled.list" 2>/dev/null || true
    sort -u "$seen" -o "$seen" 2>/dev/null || true
    cp "$STATE/pre_disabled.list" "$STATE/pre_disabled.original.list"
    date '+%s' > "$STATE/.pre_scanned"
}

was_pre_disabled() {
    grep -qx "$1" "$STATE/pre_disabled.list" 2>/dev/null
}

# Пользователь явно вернул пакет в работу — больше не считаем его pre-disabled.
forget_pre_disabled() {
    for f in "$STATE/pre_disabled.list" "$STATE/pre_disabled.original.list"; do
        [ -f "$f" ] || continue
        awk -v p="$1" '$0 != p' "$f" > "$f.tmp" 2>/dev/null && mv "$f.tmp" "$f"
    done
}

apply_freeze() {
    pkg="$1"; force="${2:-0}"
    case " $PROTECTED_FREEZE " in
        *" $pkg "*) LAST_MSG="защищённый пакет — заморозка запрещена"
                    log "freeze BLOCKED $pkg (protected)"; return 1 ;;
    esac
    if ! is_installed "$pkg" && ! is_hidden "$pkg"; then LAST_MSG="пакет не установлен"; return 1; fi
    
    # Проверяем, был ли пакет уже disabled до установки модуля.
    # force=1 — явное действие пользователя (переключатель обновлений).
    if was_pre_disabled "$pkg" && [ "$force" != "1" ]; then
        LAST_MSG="уже был отключен до установки модуля — оставляем как есть"
        record "$pkg" freeze "pre-disabled"
        log "freeze SKIP $pkg (pre-disabled)"
        return 0
    fi
    
    # Уже скрыт: если пакет восстановился — скрываем снова, иначе гасим процесс.
    if is_hidden "$pkg"; then
        if is_installed "$pkg"; then
            "$SBIN/pm" uninstall -k --user 0 "$pkg" >/dev/null 2>&1 < /dev/null
            sleep 1
            reapply_shared_appops
        fi
        kill_pkg "$pkg"
        sleep 1
        if is_installed "$pkg" || pkg_running "$pkg"; then
            LAST_MSG="система удерживает процесс — включите подмену APK"
            log "freeze FAIL $pkg (hidden, still alive)"
            return 1
        fi
        LAST_MSG="скрыт"
        return 0
    fi

    "$SBIN/pm" disable-user --user 0 "$pkg" >/dev/null 2>&1 < /dev/null
    rc=$?
    if [ "$rc" -eq 0 ] || "$SBIN/dumpsys" package "$pkg" 2>/dev/null < /dev/null | grep -m1 'User 0:' | grep -q 'enabled=3'; then
        "$SBIN/am" force-stop --user 0 "$pkg" >/dev/null 2>&1 < /dev/null
        # PERSISTENT-пакеты система перезапускает сразу. Тогда скрываем пакет
        # для пользователя 0 — это обратимо через pm install-existing.
        persistent=0
        is_persistent "$pkg" && persistent=1
        if [ "$persistent" = "0" ]; then
            sleep 2
            pkg_running "$pkg" && persistent=1
        fi
        if [ "$persistent" = "1" ]; then
            "$SBIN/pm" uninstall -k --user 0 "$pkg" >/dev/null 2>&1 < /dev/null
            sleep 1
            kill_pkg "$pkg"
            sleep 1
            # Скрытие пакета с UID 1000 сбрасывает AppOps у соседей — возвращаем.
            reapply_shared_appops
            if pkg_running "$pkg"; then
                LAST_MSG="система удерживает процесс — включите подмену APK"
                log "freeze FAIL $pkg (persistent, hide did not stop)"
                return 1
            fi
            record "$pkg" freeze "hidden"
            LAST_MSG="скрыт (системный процесс не остановить обычным способом)"
            log "freeze HIDE $pkg"
            return 0
        fi
        record "$pkg" freeze ""
        LAST_MSG="заморожен (disable-user)"
        log "freeze ON $pkg"
        return 0
    fi
    LAST_MSG="vendor не дал заморозить — используйте болванку"
    log "freeze FAIL $pkg"
    return 1
}

remove_freeze() {
    pkg="$1"; force="${2:-0}"
    
    # Если пакет был pre-disabled, не включаем его обратно.
    # force=1 — пользователь явно разблокировал обновления.
    if was_pre_disabled "$pkg" && [ "$force" != "1" ]; then
        unrecord "$pkg" freeze
        LAST_MSG="пакет был отключен до установки модуля — оставляем отключенным"
        log "freeze KEEP OFF $pkg (pre-disabled)"
        return 0
    fi

    # Скрытый пакет возвращаем на место (в т.ч. если запись applied потеряна).
    if [ "$(applied_detail "$pkg" freeze)" = "hidden" ] || pkg_hidden_for_user "$pkg"; then
        "$SBIN/pm" install-existing --user 0 "$pkg" >/dev/null 2>&1 < /dev/null
        "$SBIN/pm" enable --user 0 "$pkg" >/dev/null 2>&1 < /dev/null
        unrecord "$pkg" freeze
        LAST_MSG="пакет возвращён и включён"
        log "freeze UNHIDE $pkg"
        reapply_shared_appops
        return 0
    fi

    # Пакет реально удалён — просто чистим запись, ничего не включаем.
    if ! is_installed "$pkg"; then
        unrecord "$pkg" freeze
        LAST_MSG="пакет не установлен — запись снята"
        log "freeze MISSING $pkg"
        return 0
    fi

    "$SBIN/pm" enable --user 0 "$pkg" >/dev/null 2>&1 < /dev/null
    unrecord "$pkg" freeze
    LAST_MSG="заморозка снята"
    log "freeze OFF $pkg"
    return 0
}

apply_network() {
    pkg="$1"
    uid=$(get_uid "$pkg")
    if [ -z "$uid" ]; then LAST_MSG="нет UID — пакет не установлен"; return 1; fi
    if [ "$uid" -lt 10000 ] 2>/dev/null; then
        LAST_MSG="UID $uid общий системный — сеть недоступна, используйте заморозку"
        log "network SKIP $pkg uid=$uid (system shared)"
        return 1
    fi
    cnt=$(uid_count "$uid")
    if [ "$cnt" != "1" ]; then
        LAST_MSG="UID $uid общий для $cnt пакетов — сеть недоступна, используйте заморозку"
        log "network SKIP $pkg uid=$uid (shared by $cnt)"
        return 1
    fi
    dbuid=$("$SBIN/dumpsys" package "$pkg" 2>/dev/null < /dev/null | sed -n 's/.*userId=\([0-9][0-9]*\).*/\1/p' | head -n1)
    if [ -n "$dbuid" ] && [ "$dbuid" != "$uid" ]; then
        LAST_MSG="UID не совпал (pm=$uid, dumpsys=$dbuid)"
        log "network SKIP $pkg uid mismatch"
        return 1
    fi
    ensure_network_chains || { LAST_MSG="не удалось подготовить $NETCHAIN"; return 1; }
    for fw in iptables ip6tables; do
        "$SBIN/$fw" -w -C "$NETCHAIN" -m owner --uid-owner "$uid" -j REJECT 2>/dev/null \
            || "$SBIN/$fw" -w -I "$NETCHAIN" 1 -m owner --uid-owner "$uid" -j REJECT 2>/dev/null
        if ! "$SBIN/$fw" -w -C "$NETCHAIN" -m owner --uid-owner "$uid" -j REJECT 2>/dev/null; then
            LAST_MSG="не удалось поставить правило $fw/$NETCHAIN для uid $uid"
            log "network FAIL $pkg uid=$uid fw=$fw"
            return 1
        fi
    done
    record "$pkg" network "$uid"
    LAST_MSG="интернет закрыт (uid $uid)"
    log "network ON $pkg uid=$uid"
    return 0
}

remove_network() {
    pkg="$1"
    uid=$(applied_detail "$pkg" network)
    owned="$uid"
    [ -z "$uid" ] && uid=$(get_uid "$pkg")
    if [ -n "$uid" ]; then
        for fw in iptables ip6tables; do
            i=0
            while [ "$i" -lt 12 ] && "$SBIN/$fw" -w -C "$NETCHAIN" -m owner --uid-owner "$uid" -j REJECT 2>/dev/null; do
                "$SBIN/$fw" -w -D "$NETCHAIN" -m owner --uid-owner "$uid" -j REJECT >/dev/null 2>&1
                i=$((i + 1))
            done
        done
    fi
    # До одноразовой миграции старое правило удаляем только по записи владения.
    if [ -n "$owned" ] && [ ! -f "$STATE/.network_migrated" ]; then
        delete_legacy_uid_rules "$owned"
    fi
    unrecord "$pkg" network
    LAST_MSG="разрешён доступ в сеть"
    log "network OFF $pkg uid=$uid"
    return 0
}

apply_appops() {
    pkg="$1"
    if ! is_installed "$pkg"; then LAST_MSG="пакет не установлен"; return 1; fi
    backup="$STATE/appops_${pkg}.txt"
    if [ ! -s "$backup" ]; then
        "$SBIN/appops" get "$pkg" 2>/dev/null < /dev/null \
            | awk -F'[:;]' '/^[A-Z0-9_]+:/ {
                op=$1; md=$2;
                gsub(/^[ \t]+|[ \t]+$/, "", op);
                gsub(/^[ \t]+|[ \t]+$/, "", md);
                if (op != "" && md != "") print op "|" md
              }' > "$backup"
    fi
    for op in $APP_OPS; do
        "$SBIN/appops" set "$pkg" "$op" ignore >/dev/null 2>&1
    done
    # POST_NOTIFICATION у части protected-пакетов живёт в UID-режиме.
    uid=$(get_uid "$pkg")
    if uid_unique_ok "$uid"; then
        "$SBIN/appops" set --uid "$uid" POST_NOTIFICATION ignore >/dev/null 2>&1
    fi
    record "$pkg" appops "$backup"
    LAST_MSG="AppOps ограничены"
    log "appops ON $pkg"
    return 0
}

remove_appops() {
    pkg="$1"
    backup="${2:-$(applied_detail "$pkg" appops)}"
    if [ -n "$backup" ] && [ -f "$backup" ]; then
        while IFS='|' read -r op md; do
            [ -n "$op" ] && "$SBIN/appops" set "$pkg" "$op" "$md" >/dev/null 2>&1
        done < "$backup"
    else
        for op in $APP_OPS; do
            "$SBIN/appops" set "$pkg" "$op" default >/dev/null 2>&1
        done
    fi
    uid=$(get_uid "$pkg")
    if uid_unique_ok "$uid"; then
        "$SBIN/appops" set --uid "$uid" POST_NOTIFICATION default >/dev/null 2>&1
    fi
    unrecord "$pkg" appops
    LAST_MSG="AppOps восстановлены"
    log "appops OFF $pkg"
    return 0
}

# Скрытие/возврат пакета с общим UID 1000 сбрасывает AppOps у соседей. Возвращаем.
reapply_shared_appops() {
    while IFS='|' read -r p f n a s; do
        case "$p" in ''|\#*) continue ;; esac
        [ "$a" = "1" ] || continue
        [ "$(get_uid "$p")" = "1000" ] || continue
        is_installed "$p" || continue
        apply_appops "$p" >/dev/null 2>&1
    done < "$CONF"
}

# Пакеты в selective.tsv, у которых есть реальные компоненты (не "-").
selective_has_components() {
    [ -f "$SELECTIVE" ] || return 1
    awk -F'|' -v p="$1" '$1 == p && $3 != "" && $3 != "-" { found = 1 } END { exit found ? 0 : 1 }' "$SELECTIVE"
}

selective_snap() {
    echo "$STATE/components_$1.tsv"
}

# Сохраняем, что было disabled до модуля. Для старой установки, где selective
# уже применён без снимка, используем health как признак владения изменением.
snapshot_selective_one() {
    pkg="$1"
    snap=$(selective_snap "$pkg")
    [ -f "$SELECTIVE" ] || return 0
    [ -f "$snap" ] && return 0
    legacy=0
    grep -q "^$pkg|selective|" "$HEALTH" 2>/dev/null && legacy=1
    dis=$(disabled_components "$pkg")
    : > "$snap.tmp"
    while IFS='|' read -r p keep comps; do
        [ "$p" = "$pkg" ] || continue
        for c in $(echo "$comps" | tr ',' ' '); do
            [ "$c" = "-" ] && continue
            was=0
            if [ "$legacy" != "1" ]; then
                short=${c#*/}
                echo "$dis" | awk -v c="$short" '$0 == c { f = 1 } END { exit f ? 0 : 1 }' && was=1
            fi
            echo "$c|$was" >> "$snap.tmp"
        done
    done < "$SELECTIVE"
    mv "$snap.tmp" "$snap"
}

# Отключаем только перечисленные компоненты и проверяем результат.
apply_selective_one() {
    pkg="$1"
    [ -f "$SELECTIVE" ] || return 0
    snapshot_selective_one "$pkg" || return 1
    while IFS='|' read -r p keep comps; do
        [ "$p" = "$pkg" ] || continue
        for c in $(echo "$comps" | tr ',' ' '); do
            [ "$c" = "-" ] && continue
            "$SBIN/pm" disable --user 0 "$c" >/dev/null 2>&1 < /dev/null
        done
    done < "$SELECTIVE"
    dis=$(disabled_components "$pkg")
    failed=""
    while IFS='|' read -r p keep comps; do
        [ "$p" = "$pkg" ] || continue
        for c in $(echo "$comps" | tr ',' ' '); do
            [ "$c" = "-" ] && continue
            short=${c#*/}
            echo "$dis" | awk -v c="$short" '$0 == c { f = 1 } END { exit f ? 0 : 1 }' \
                || failed="$failed $short"
        done
    done < "$SELECTIVE"
    [ -z "$failed" ] && return 0
    LAST_MSG="не отключены:$failed"
    log "selective FAIL $pkg:$failed"
    return 1
}

remove_selective_one() {
    pkg="$1"
    [ -f "$SELECTIVE" ] || return 0
    snap=$(selective_snap "$pkg")
    while IFS='|' read -r p keep comps; do
        [ "$p" = "$pkg" ] || continue
        for c in $(echo "$comps" | tr ',' ' '); do
            [ "$c" = "-" ] && continue
            if [ -f "$snap" ]; then
                was=$(awk -F'|' -v x="$c" '$1 == x { print $2; exit }' "$snap")
                # 1 — был disabled до нас; пусто — модуль его не трогал.
                [ "$was" = "0" ] || continue
            fi
            "$SBIN/pm" enable --user 0 "$c" >/dev/null 2>&1 < /dev/null
        done
    done < "$SELECTIVE"
}

selective_is_on() {
    grep -qx "$1" "$SELSTATE" 2>/dev/null
}

selective_state_add() {
    ensure_dirs
    grep -qx "$1" "$SELSTATE" 2>/dev/null || echo "$1" >> "$SELSTATE"
    sort -u "$SELSTATE" -o "$SELSTATE" 2>/dev/null || true
}

selective_state_remove() {
    [ -f "$SELSTATE" ] || return 0
    awk -v p="$1" '$0 != p' "$SELSTATE" > "$SELSTATE.tmp" 2>/dev/null \
        && mv "$SELSTATE.tmp" "$SELSTATE"
}

# Ожидаемый набор точечных пакетов для пресета.
selective_expected() {
    name="$1"
    case "$name" in
        telemetry) return 0 ;;
    esac
    f="$PRESETS/$name.tsv"
    [ -f "$f" ] || return 0
    [ -f "$SELECTIVE" ] || return 0
    while IFS='|' read -r p keep comps; do
        case "$p" in ''|\#*) continue ;; esac
        [ -z "$comps" ] && continue
        fr=$(awk -F'|' -v x="$p" '$1 == x { print $2; exit }' "$f")
        [ "$fr" = "1" ] && continue
        echo "$p"
    done < "$SELECTIVE"
}

# Старое поведение для custom: все не полностью замороженные selective-пакеты.
selective_all_active() {
    [ -f "$SELECTIVE" ] || return 0
    while IFS='|' read -r p keep comps; do
        case "$p" in ''|\#*) continue ;; esac
        [ -z "$comps" ] && continue
        fr=$(conf_line "$p" | cut -d'|' -f2)
        [ "$fr" = "1" ] && continue
        echo "$p"
    done < "$SELECTIVE"
}

# Первый запуск без state/selective.list: сохраняем прежнее поведение.
init_selective_state() {
    [ -f "$SELSTATE" ] && return 0
    p=$(preset_detect)
    case "$p" in
        telemetry)
            # v3 всегда выключал компоненты; при переходе на явное состояние
            # возвращаем их для режима «только телеметрия».
            remove_selective_components
            : > "$SELSTATE" ;;
        extreme|optimal|maximal) selective_expected "$p" | sort -u > "$SELSTATE" ;;
        *) selective_all_active | sort -u > "$SELSTATE" ;;
    esac
}

# Применяем только пакеты из явного списка; остальные не трогаем.
apply_selective_components() {
    [ -f "$SELSTATE" ] || return 0
    failed=""
    while IFS= read -r pkg; do
        case "$pkg" in ''|\#*) continue ;; esac
        is_installed "$pkg" || continue
        # Если пакет заблокирован целиком — компоненты не трогаем.
        [ "$(conf_line "$pkg" | cut -d'|' -f2)" = "1" ] && continue
        apply_selective_one "$pkg" || failed="$failed $pkg"
    done < "$SELSTATE"
    SELECTIVE_FAILED="$failed"
    log "selective components OFF${failed:+ failures:$failed}"
    [ -z "$failed" ]
}

remove_selective_components() {
    if [ -f "$SELSTATE" ]; then
        while IFS= read -r pkg; do
            case "$pkg" in ''|\#*) continue ;; esac
            remove_selective_one "$pkg"
        done < "$SELSTATE"
    elif [ -f "$SELECTIVE" ]; then
        # v3 не хранил состояние — возвращаем все профили.
        while IFS='|' read -r pkg keep comps; do
            case "$pkg" in ''|\#*) continue ;; esac
            remove_selective_one "$pkg"
        done < "$SELECTIVE"
    fi
    log "selective components ON"
}

# Финальный проход AppOps: enable/disable пакетов может сбросить ограничения.
reapply_all_appops() {
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        [ "$a" = "1" ] || continue
        is_installed "$pkg" || continue
        apply_appops "$pkg" >/dev/null 2>&1
    done < "$CONF"
    log "appops re-applied"
}

# Пресеты: сравнение текущего конфига/точечного состояния и применение набора.
preset_detect() {
    cur=$(grep -v '^#' "$CONF" 2>/dev/null \
        | grep -vE '^(com\.transsion\.systemupdate|com\.transsion\.plat\.appupdate)\|' | sort)
    sel=""
    if [ -f "$SELSTATE" ]; then
        sel=$(grep -v '^#' "$SELSTATE" 2>/dev/null | sed '/^$/d' | sort -u)
    fi
    for n in telemetry optimal maximal extreme; do
        f="$PRESETS/$n.tsv"
        [ -f "$f" ] || continue
        p=$(grep -v '^#' "$f" | sort)
        [ "$cur" = "$p" ] || continue
        if [ -f "$SELSTATE" ]; then
            exp=$(selective_expected "$n" | sed '/^$/d' | sort -u)
            [ "$sel" = "$exp" ] || continue
        fi
        echo "$n"; return 0
    done
    echo custom
}

preset_apply() {
    name="$1"
    f="$PRESETS/$name.tsv"
    [ -f "$f" ] || { LAST_MSG="пресет не найден"; return 1; }
    ensure_dirs
    lock_acquire || { LAST_MSG="занято другим действием"; return 1; }
    old_sel=$(cat "$SELSTATE" 2>/dev/null)
    upd=$(grep -E '^(com\.transsion\.systemupdate|com\.transsion\.plat\.appupdate)\|' "$CONF" 2>/dev/null)
    {
        echo "#pkg|freeze|network|appops|stub"
        grep '^#' "$f" || true
        grep -v '^#' "$f"
        [ -n "$upd" ] && printf '%s\n' "$upd"
    } > "$CONF.tmp"
    mv "$CONF.tmp" "$CONF"
    save_conf
    selective_expected "$name" | sort -u > "$SELSTATE"
    for p in $old_sel; do
        grep -qx "$p" "$SELSTATE" 2>/dev/null || remove_selective_one "$p"
    done
    apply_all_body
    rc=$?
    lock_release
    log "preset $name (apply rc=$rc)"
    return $rc
}

# Совместимость со старым действием aggressive.
aggressive_on() { preset_apply extreme; }
aggressive_off() { preset_apply optimal; }

apply_stub() {
    pkg="$1"
    if ! is_installed "$pkg"; then LAST_MSG="пакет не установлен"; return 1; fi
    paths="$STATE/stubs/${pkg}.paths"
    mkdir -p "$STATE/stubs"
    "$SBIN/pm" path "$pkg" 2>/dev/null < /dev/null | sed -n 's/^package://p' > "$paths"
    [ -s "$paths" ] || { LAST_MSG="не найден APK"; return 1; }
    # APK в /data (обновлённое приложение) systemless-оверлеем не подменить.
    if grep -q '^/data/' "$paths"; then
        rm -f "$paths"
        LAST_MSG="APK в /data — болванка невозможна, используйте заморозку"
        log "stub UNSUPPORTED $pkg (APK in /data)"
        return 1
    fi
    while IFS= read -r apk; do
        [ -z "$apk" ] && continue
        dest=$(stub_dest "$apk")
        mkdir -p "$(dirname "$dest")"
        printf 'VOID' > "$dest"
        chmod 644 "$dest" 2>/dev/null
    done < "$paths"
    record "$pkg" stub "$paths"
    mark_pending
    LAST_MSG="болванка подготовлена — нужна перезагрузка"
    log "stub ON $pkg"
    return 0
}

remove_stub() {
    pkg="$1"
    paths="${2:-$(applied_detail "$pkg" stub)}"
    if [ -n "$paths" ] && [ -f "$paths" ]; then
        while IFS= read -r apk; do
            [ -z "$apk" ] && continue
            dest=$(stub_dest "$apk")
            root=$(stub_root "$apk")
            # Убираем и новый путь, и старый ошибочный ($MOD/system/<полный путь>).
            rm -f "$dest" "$MOD/system/${apk#/}" 2>/dev/null
            d=$(dirname "$dest")
            while [ "$d" != "$root" ] && [ "$d" != "/" ] && [ "$d" != "$MOD" ]; do
                rmdir "$d" 2>/dev/null || break
                d=$(dirname "$d")
            done
        done < "$paths"
        rm -f "$paths" 2>/dev/null
    fi
    unrecord "$pkg" stub
    mark_pending
    LAST_MSG="болванка убрана — нужна перезагрузка"
    log "stub OFF $pkg"
    return 0
}

apply_patch() {
    pkg="$1"; patch="$2"
    # iptables-правила и force-stop не переживают перезагрузку, AppOps система
    # может сбросить — поэтому всё, кроме болванки (ей нужен ребут), применяем
    # заново при каждом запуске. Все функции идемпотентны.
    if [ "$patch" = "stub" ]; then
        has_applied "$pkg" "$patch" && { LAST_MSG="уже применено"; return 0; }
    fi
    case "$patch" in
        freeze)  apply_freeze "$pkg" ;;
        network) apply_network "$pkg" ;;
        appops)  apply_appops "$pkg" ;;
        stub)    apply_stub "$pkg" ;;
        *) LAST_MSG="неизвестный патч"; return 1 ;;
    esac
}

remove_patch() {
    pkg="$1"; patch="$2"
    if ! has_applied "$pkg" "$patch"; then
        # Запись могла потеряться (например, после агрессивного режима).
        # Скрытый для пользователя пакет всё равно возвращаем.
        if [ "$patch" = "freeze" ] && ! is_installed "$pkg" && ! was_pre_disabled "$pkg"; then
            remove_freeze "$pkg"
            return $?
        fi
        LAST_MSG="патч не был применён"; return 0
    fi
    case "$patch" in
        freeze)  remove_freeze "$pkg" ;;
        network) remove_network "$pkg" ;;
        appops)  remove_appops "$pkg" ;;
        stub)    remove_stub "$pkg" ;;
        *) LAST_MSG="неизвестный патч"; return 1 ;;
    esac
}

enabled_state() {
    "$SBIN/dumpsys" package "$1" 2>/dev/null < /dev/null \
        | grep -m1 'User 0:' | sed -n 's/.*enabled=\([0-9]\).*/\1/p'
}

appops_ok() {
    pkg="$1"
    out=$("$SBIN/appops" get "$pkg" 2>/dev/null < /dev/null)
    for op in $APP_OPS; do
        echo "$out" | grep -qE "(^|: )$op: ignore" || return 1
    done
    return 0
}

delete_uid_rules() {
    uid="$1"
    [ -n "$uid" ] || return 0
    for fw in iptables ip6tables; do
        i=0
        while [ "$i" -lt 20 ]; do
            "$SBIN/$fw" -w -C "$NETCHAIN" -m owner --uid-owner "$uid" -j REJECT 2>/dev/null || break
            "$SBIN/$fw" -w -D "$NETCHAIN" -m owner --uid-owner "$uid" -j REJECT >/dev/null 2>&1
            i=$((i + 1))
        done
    done
}

# Компоненты, отключённые для пакета (короткие имена из dumpsys).
disabled_components() {
    "$SBIN/dumpsys" package "$1" 2>/dev/null < /dev/null | awk '
        /disabledComponents:/ { f = 1; next }
        f && /:/ { exit }
        f { gsub(/^[ \t]+|[ \t]+$/, ""); if ($0 != "") print }
    '
}

stub_overlay_ok() {
    paths=$(applied_detail "$1" stub)
    [ -n "$paths" ] && [ -s "$paths" ] || return 1
    while IFS= read -r apk; do
        [ -n "$apk" ] || continue
        dest=$(stub_dest "$apk")
        [ -s "$dest" ] || return 1
        [ "$(cat "$dest" 2>/dev/null)" = "VOID" ] || return 1
    done < "$paths"
    return 0
}

# Однократная проверка эффективности. Пишет state/health.tsv.
health_check() {
    ensure_dirs
    lock_acquire || { LAST_MSG="занято другим действием"; log "health: занято"; return 1; }
    refresh_pkg_cache
    presence_check
    tmp="$HEALTH.tmp"; lines="$HEALTH.lines"
    : > "$lines"
    ok=0; bad=0; uns=0
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        if is_hidden "$pkg"; then
            pc=$(pkg_proc_count "$pkg")
            if [ "$pc" = "0" ]; then
                echo "$pkg|freeze|OK|скрыт для пользователя" >> "$lines"; ok=$((ok + 1))
            else
                echo "$pkg|freeze|FAIL|скрыт, но процесс ещё работает" >> "$lines"; bad=$((bad + 1))
            fi
            continue
        fi
        if ! is_installed "$pkg"; then
            echo "$pkg|all|MISSING|пакет не установлен" >> "$lines"
            uns=$((uns + 1))
            continue
        fi
        for pair in "freeze:$f" "network:$n" "appops:$a" "stub:$s"; do
            patch=${pair%%:*}; val=${pair##*:}
            [ "$val" = "1" ] || continue
            case "$patch" in
                freeze)
                    st=$(enabled_state "$pkg")
                    inst=$("$SBIN/dumpsys" package "$pkg" 2>/dev/null < /dev/null \
                        | grep -m1 'User 0:' | sed -n 's/.*installed=\([a-z]*\).*/\1/p')
                    pc=$(pkg_proc_count "$pkg")
                    if [ "$pc" = "0" ] && { [ "$st" = "3" ] || [ "$inst" = "false" ]; }; then
                        if [ "$inst" = "false" ]; then
                            echo "$pkg|freeze|OK|скрыт для пользователя" >> "$lines"
                        else
                            echo "$pkg|freeze|OK|отключён" >> "$lines"
                        fi
                        ok=$((ok + 1))
                    else
                        echo "$pkg|freeze|FAIL|процесс ещё работает (enabled=$st, процессов $pc)" >> "$lines"; bad=$((bad + 1))
                    fi ;;
                network)
                    uid=$(get_uid "$pkg")
                    if ! uid_unique_ok "$uid"; then
                        echo "$pkg|network|UNSUPPORTED|UID $uid общий/системный" >> "$lines"; uns=$((uns + 1))
                    elif "$SBIN/iptables" -w -C "$NETCHAIN" -m owner --uid-owner "$uid" -j REJECT 2>/dev/null \
                        && "$SBIN/ip6tables" -w -C "$NETCHAIN" -m owner --uid-owner "$uid" -j REJECT 2>/dev/null; then
                        echo "$pkg|network|OK|uid=$uid" >> "$lines"; ok=$((ok + 1))
                    else
                        echo "$pkg|network|FAIL|uid=$uid правило отсутствует" >> "$lines"; bad=$((bad + 1))
                    fi ;;
                appops)
                    if appops_ok "$pkg"; then
                        echo "$pkg|appops|OK|ignore" >> "$lines"; ok=$((ok + 1))
                    else
                        echo "$pkg|appops|FAIL|не все AppOps ignore" >> "$lines"; bad=$((bad + 1))
                    fi ;;
                stub)
                    if stub_overlay_ok "$pkg"; then
                        echo "$pkg|stub|OK|оверлей подготовлен" >> "$lines"; ok=$((ok + 1))
                    else
                        echo "$pkg|stub|UNSUPPORTED|ждёт ребута/не применён" >> "$lines"; uns=$((uns + 1))
                    fi ;;
            esac
        done
    done < "$CONF"

    # Точечные компоненты из явного списка.
    if [ -f "$SELSTATE" ]; then
        while IFS= read -r spkg; do
            case "$spkg" in ''|\#*) continue ;; esac
            is_installed "$spkg" || continue
            [ "$(conf_line "$spkg" | cut -d'|' -f2)" = "1" ] && continue
            comps=$(awk -F'|' -v p="$spkg" '$1 == p { print $3; exit }' "$SELECTIVE")
            [ -z "$comps" ] || [ "$comps" = "-" ] && continue
            dis=$(disabled_components "$spkg")
            miss=""
            for c in $(echo "$comps" | tr ',' ' '); do
                short=${c#*/}
                echo "$dis" | awk -v c="$short" '$0 == c { f = 1 } END { exit f ? 0 : 1 }' \
                    || miss="$miss $short"
            done
            if [ -z "$miss" ]; then
                echo "$spkg|selective|OK|компоненты отключены" >> "$lines"; ok=$((ok + 1))
            else
                echo "$spkg|selective|FAIL|не отключены:$miss" >> "$lines"; bad=$((bad + 1))
            fi
        done < "$SELSTATE"
    fi

    # Pre-disabled должны оставаться отключёнными.
    if [ -f "$STATE/pre_disabled.list" ]; then
        while IFS= read -r ppkg; do
            case "$ppkg" in ''|\#*) continue ;; esac
            is_installed "$ppkg" || continue
            pst=$(enabled_state "$ppkg")
            [ "$pst" = "3" ] || {
                echo "$ppkg|pre_disabled|FAIL|снова включён (enabled=$pst)" >> "$lines"
                bad=$((bad + 1))
            }
        done < "$STATE/pre_disabled.list"
    fi

    if [ "$bad" -gt 0 ]; then status=FAIL
    elif [ "$uns" -gt 0 ]; then status=PARTIAL
    else status=OK; fi
    {
        printf 'META|%s|%s|ok=%s|unsupported=%s|fail=%s|missing=%s\n' \
            "$(date '+%Y-%m-%d %H:%M:%S')" "$status" "$ok" "$uns" "$bad" "$(wc -l < "$MISSING" | tr -d ' ')"
        cat "$lines"
    } > "$tmp"
    mv "$tmp" "$HEALTH"
    rm -f "$lines" 2>/dev/null
    log "health: $status ok=$ok unsupported=$uns fail=$bad"
    lock_release
}

# Обновления фактически заблокированы: флаг, конфиг или pre-disabled апдейтер.
update_blocked() {
    [ -f "$UPDATE_BLOCK" ] && return 0
    for pkg in $UPDATE_PKGS; do
        [ "$(conf_line "$pkg" | cut -d'|' -f2)" = "1" ] && return 0
        if was_pre_disabled "$pkg" && [ "$(enabled_state "$pkg")" = "3" ]; then
            return 0
        fi
    done
    return 1
}

update_block_on() {
    lock_acquire || { LAST_MSG="занято другим действием"; return 1; }
    touch "$UPDATE_BLOCK"
    for pkg in $UPDATE_PKGS; do
        line=$(conf_line "$pkg"); [ -n "$line" ] || continue
        s=$(echo "$line" | cut -d'|' -f5)
        set_conf "$pkg" 1 1 1 "$s"
        # Явное действие пользователя: игнорируем pre-disabled.
        apply_freeze "$pkg" 1
        apply_network "$pkg"
        apply_appops "$pkg"
    done
    log "update block ON"
    lock_release
}

update_block_off() {
    lock_acquire || { LAST_MSG="занято другим действием"; return 1; }
    rm -f "$UPDATE_BLOCK"
    for pkg in $UPDATE_PKGS; do
        line=$(conf_line "$pkg"); [ -n "$line" ] || continue
        s=$(echo "$line" | cut -d'|' -f5)
        set_conf "$pkg" 0 0 0 "$s"
        remove_freeze "$pkg" 1
        remove_network "$pkg"
        remove_appops "$pkg"
        # Если апдейтер точно включён, он больше не pre-disabled.
        [ "$(enabled_state "$pkg")" = "1" ] && forget_pre_disabled "$pkg"
    done
    log "update block OFF"
    lock_release
}

# Ручной монитор: за N секунд показывает попытки блокировок, сеть/CPU и DNS.
monitor_run() {
    sec="$1"
    case "$sec" in ''|*[!0-9]*) sec=20 ;; esac
    [ "$sec" -gt 60 ] && sec=60
    echo "$(date '+%s') $sec" > "$MONRUN" 2>/dev/null
    trap 'rm -f "$MONRUN"' EXIT INT TERM
    ensure_dirs
    refresh_pkg_cache
    presence_check
    t0="$STATE/.mon-ipt0"; t1="$STATE/.mon-ipt1"
    b0="$STATE/.mon-bs0"; b1="$STATE/.mon-bs1"
    ensure_network_chains
    snap_ipt() {
        "$SBIN/iptables" -w -v -x -n -L "$NETCHAIN" 2>/dev/null \
            | awk '/REJECT/ { u=""; for (i=1;i<=NF;i++) if ($i=="match") u=$(i+1); if (u!="") print u, $1, $2 }' \
            | sort -u
    }
    snap_ipt > "$t0"
    "$SBIN/dumpsys" batterystats --checkin > "$b0" 2>/dev/null
    ps -A -o NAME > "$STATE/.mon-proc0" 2>/dev/null
    if [ -x "$TCPDUMP" ]; then
        timeout "$sec" "$TCPDUMP" -i any -n -c 200 'udp port 53' > "$STATE/monitor-dns.txt" 2>&1
    else
        sleep "$sec"
        echo "tcpdump недоступен" > "$STATE/monitor-dns.txt"
    fi
    snap_ipt > "$t1"
    "$SBIN/dumpsys" batterystats --checkin > "$b1" 2>/dev/null

    {
        echo "=== МОНИТОР ${sec}с · $(date '+%Y-%m-%d %H:%M:%S') ==="
        echo "Сеть/CPU по UID (только личные UID; UID 1000 не измеряется попакетно):"
        while IFS='|' read -r pkg f n a s; do
            case "$pkg" in ''|\#*) continue ;; esac
            [ "$n" = "1" ] || continue
            uid=$(get_uid "$pkg")
            if ! uid_unique_ok "$uid"; then
                echo "  $pkg — UID $uid общий, сеть не измеряется"
                continue
            fi
            n0=$(awk -F, -v u="$uid" '$2==u && $4=="nt"{print $5+$6+$11}' "$b0")
            n1=$(awk -F, -v u="$uid" '$2==u && $4=="nt"{print $5+$6+$11}' "$b1")
            c0=$(awk -F, -v u="$uid" '$2==u && $4=="cpu"{print $5+$6}' "$b0")
            c1=$(awk -F, -v u="$uid" '$2==u && $4=="cpu"{print $5+$6}' "$b1")
            traffic="счётчик сброшен/нет данных"; cpu="счётчик сброшен/нет данных"
            case "$n0" in ''|*[!0-9]*) ;; *) case "$n1" in ''|*[!0-9]*) ;; *) [ "$n1" -ge "$n0" ] && traffic="$((n1-n0)) Б" ;; esac ;; esac
            case "$c0" in ''|*[!0-9]*) ;; *) case "$c1" in ''|*[!0-9]*) ;; *) [ "$c1" -ge "$c0" ] && cpu="$((c1-c0)) мс" ;; esac ;; esac
            echo "  $pkg — трафик $traffic, CPU $cpu"
        done < "$CONF"
        echo
        echo "Отклонённые попытки (iptables REJECT):"
        awk 'NR==FNR{a[$1]=$2;b[$1]=$3;next}
             {d=$2-a[$1];e=$3-b[$1]; if(d>0||e>0) print "  uid "$1": пакетов "d", байт "e}' "$t0" "$t1"
        echo
        echo "Процессы у отключённых (должно быть 0):"
        while IFS='|' read -r pkg f n a s; do
            case "$pkg" in ''|\#*) continue ;; esac
            [ "$f" = "1" ] || continue
            c=$(pkg_proc_count "$pkg")
            [ "$c" != "0" ] && echo "  $pkg: процессов $c"
        done < "$CONF"
        echo
        echo "DNS за период:"
        q=$(grep -cE ' (A|AAAA)\? ' "$STATE/monitor-dns.txt" 2>/dev/null)
        echo "  всего запросов: ${q:-0}"
        grep -Eo '([a-z0-9-]+\.)+(twibida|shalltry|transsion|palm|infinix|itel)[a-z0-9.-]*' \
            "$STATE/monitor-dns.txt" 2>/dev/null | sort | uniq -c | sort -rn | head -10 \
            | sed 's/^/  /'
        echo
        echo "Примечание: для UID 1000 виден только процесс/CPU, не отдельный трафик."
    } > "$MON" 2>&1
    rm -f "$t0" "$t1" "$b0" "$b1" "$STATE/.mon-proc0" 2>/dev/null
    log "monitor ${sec}s done"
}

apply_all() {
    ensure_dirs
    lock_acquire || { LAST_MSG="занято другим действием"; log "apply_all: занято"; return 1; }
    apply_all_body
    rc=$?
    lock_release
    return $rc
}

# Вызывается с захваченным lock; preset_apply использует тот же проход.
apply_all_body() {
    refresh_pkg_cache
    presence_check
    remember_pre_disabled
    init_selective_state
    rm -f "$STATE/watchdog.reverted"
    failed=""
    ensure_network_chains || failed="$failed $NETCHAIN"
    migrate_legacy_network_rules
    reconcile_network_rules
    log "apply_all start"
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        for pair in "freeze:$f" "network:$n" "appops:$a" "stub:$s"; do
            patch=${pair%%:*}; val=${pair##*:}
            if [ "$val" = "1" ]; then
                if ! apply_patch "$pkg" "$patch"; then
                    if ! is_installed "$pkg" && ! is_hidden "$pkg"; then
                        : # MISSING отражается в health, это не сбой применения.
                    elif [ "$patch" = "network" ] && ! uid_unique_ok "$(get_uid "$pkg")"; then
                        : # Общий/системный UID — ожидаемое UNSUPPORTED.
                    else
                        failed="$failed $pkg|$patch"
                    fi
                fi
            else
                remove_patch "$pkg" "$patch"
                log "skip $pkg $patch (0 в config)"
            fi
        done
    done < "$CONF"
    apply_selective_components || failed="$failed selective$SELECTIVE_FAILED"
    reapply_all_appops
    if [ -n "$failed" ]; then
        LAST_MSG="ошибки применения:$failed"
        log "apply_all done with failures:$failed"
        return 1
    fi
    log "apply_all done"
    return 0
}

revert_all() {
    ensure_dirs
    lock_acquire || { LAST_MSG="занято другим действием"; log "revert_all: занято"; return 1; }
    log "revert_all start"
    cp "$APPLIED" "$APPLIED.tmp" 2>/dev/null
    while IFS='|' read -r pkg patch detail; do
        [ -z "$pkg" ] && continue
        remove_patch "$pkg" "$patch"
    done < "$APPLIED.tmp"
    rm -f "$APPLIED.tmp" 2>/dev/null
    : > "$APPLIED"
    save_applied
    remove_selective_components
    # Fallback при потере applied.tsv: backup-файлы являются записями модуля.
    for backup in "$STATE"/appops_*.txt; do
        [ -f "$backup" ] || continue
        pkg=${backup##*/appops_}; pkg=${pkg%.txt}
        remove_appops "$pkg" "$backup" >/dev/null 2>&1
    done
    for paths in "$STATE"/stubs/*.paths; do
        [ -f "$paths" ] || continue
        pkg=${paths##*/}; pkg=${pkg%.paths}
        remove_stub "$pkg" "$paths" >/dev/null 2>&1
    done
    # Гарантируем снятие правил даже если applied.tsv потерян.
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        [ "$n" = "1" ] || continue
        uid=$(get_uid "$pkg")
        uid_unique_ok "$uid" && delete_uid_rules "$uid"
    done < "$CONF"
    # Вернуть скрытые пакеты, даже если запись applied потеряна.
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        if ! is_installed "$pkg" && ! was_pre_disabled "$pkg"; then
            remove_freeze "$pkg"
        fi
    done < "$CONF"
    remove_network_chains
    touch "$STATE/watchdog.reverted"
    log "revert_all done"
    lock_release
    return 0
}