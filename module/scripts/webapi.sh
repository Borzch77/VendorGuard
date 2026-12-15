#!/system/bin/sh
# Единая точка входа для WebUI. Вывод — простой секционированный текст.
MOD=/data/adb/modules/vendorguard
. "$MOD/core.sh"
ensure_dirs

ACTION="$1"
shift

case "$ACTION" in
status)
    echo "SECTION module"
    if [ -f "$MOD/disable" ]; then echo disabled; else echo enabled; fi

    echo "SECTION pending"
    if [ -f "$PENDING" ]; then echo 1; else echo 0; fi

    refresh_pkg_cache
    presence_check

    echo "SECTION config"
    grep -v '^#' "$CONF" 2>/dev/null

    echo "SECTION applied"
    cat "$APPLIED" 2>/dev/null

    echo "SECTION uid"
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        uid=$(get_uid "$pkg")
        [ -n "$uid" ] && printf '%s %s\n' "$pkg" "$uid"
    done < "$CONF"

    echo "SECTION uidinfo"
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        uid=$(get_uid "$pkg")
        [ -n "$uid" ] || continue
        cnt=$(uid_count "$uid"); [ -n "$cnt" ] || cnt=0
        uniq=0
        if [ "$uid" -ge 10000 ] 2>/dev/null && [ "$cnt" = "1" ]; then uniq=1; fi
        printf '%s %s %s %s\n' "$pkg" "$uid" "$cnt" "$uniq"
    done < "$CONF"

    echo "SECTION installed"
    while IFS='|' read -r pkg f n a s; do
        case "$pkg" in ''|\#*) continue ;; esac
        if is_installed "$pkg" || is_hidden "$pkg"; then printf '%s 1\n' "$pkg"; else printf '%s 0\n' "$pkg"; fi
    done < "$CONF"

    echo "SECTION missing"
    cat "$MISSING" 2>/dev/null || true

    echo "SECTION pre_disabled"
    cat "$STATE/pre_disabled.list" 2>/dev/null || true

    echo "SECTION update_block"
    if update_blocked; then echo 1; else echo 0; fi

    echo "SECTION preset"
    preset_detect

    echo "SECTION selective"
    cat "$SELECTIVE" 2>/dev/null || true

    echo "SECTION selective_on"
    cat "$SELSTATE" 2>/dev/null || true

    echo "SECTION health"
    cat "$HEALTH" 2>/dev/null || true

    echo "SECTION monitor"
    cat "$MON" 2>/dev/null || true

    echo "SECTION log"
    tail -n 60 "$LOG" 2>/dev/null
    ;;

set)
    pkg="$1"; patch="$2"; val="$3"
    case "$val" in 0|1) ;; *) echo "ERR значение должно быть 0 или 1"; exit 1 ;; esac
    case "$patch" in freeze|network|appops|stub) ;; *) echo "ERR неизвестный патч"; exit 1 ;; esac
    lock_acquire || { echo "ERR занято другим действием"; exit 1; }
    line=$(conf_line "$pkg")
    if [ -z "$line" ]; then
        lock_release
        echo "ERR неизвестный пакет"
        exit 1
    fi
    of=$(echo "$line" | cut -d'|' -f2)
    on=$(echo "$line" | cut -d'|' -f3)
    oa=$(echo "$line" | cut -d'|' -f4)
    os=$(echo "$line" | cut -d'|' -f5)
    f="$of"; n="$on"; a="$oa"; s="$os"
    case "$patch" in
        freeze)  f="$val" ;;
        network) n="$val" ;;
        appops)  a="$val" ;;
        stub)    s="$val" ;;
    esac
    set_conf "$pkg" "$f" "$n" "$a" "$s"
    if [ "$val" = "1" ]; then
        if ! apply_patch "$pkg" "$patch"; then
            set_conf "$pkg" "$of" "$on" "$oa" "$os"
            lock_release
            echo "ERR $LAST_MSG"
            exit 1
        fi
    else
        remove_patch "$pkg" "$patch" || true
    fi
    lock_release
    echo "OK"
    echo "MSG $LAST_MSG"
    if [ -f "$PENDING" ]; then echo "PENDING 1"; else echo "PENDING 0"; fi
    ;;

apply)
    if apply_all; then
        echo "OK"; echo "MSG применены все включённые патчи"
    else
        echo "ERR ${LAST_MSG:-не удалось применить патчи}"; exit 1
    fi
    if [ -f "$PENDING" ]; then echo "PENDING 1"; else echo "PENDING 0"; fi
    ;;

revert)
    if revert_all; then
        echo "OK"; echo "MSG все патчи откачены"
    else
        echo "ERR ${LAST_MSG:-не удалось откатить патчи}"; exit 1
    fi
    if [ -f "$PENDING" ]; then echo "PENDING 1"; else echo "PENDING 0"; fi
    ;;

health|check)
    if health_check; then
        echo "OK"; echo "MSG проверка завершена"
    else
        echo "ERR ${LAST_MSG:-проверка занята другим действием}"; exit 1
    fi
    ;;

monitor)
    monitor_run "${1:-20}"
    echo "OK"
    echo "MSG монитор завершён"
    ;;

monitorstart)
    # Запускаем отдельный процесс с отвязанными потоками, чтобы WebUI не ждал.
    nohup sh "$MOD/scripts/webapi.sh" monitor "${1:-20}" </dev/null >/dev/null 2>&1 &
    echo "OK"
    echo "MSG монитор запущен"
    ;;

monitorstate)
    if [ -f "$MONRUN" ]; then
        started=$(cut -d' ' -f1 "$MONRUN" 2>/dev/null)
        case "$started" in ''|*[!0-9]*) started=0 ;; esac
        age=$(( $(date '+%s') - started ))
        if [ "$age" -ge 120 ]; then rm -f "$MONRUN"; echo "DONE"; else echo "RUN"; fi
    else
        echo "DONE"
    fi
    ;;

updateblock)
    mode="$1"
    if [ "$mode" = "on" ]; then
        if update_block_on; then
            echo "OK"; echo "MSG блокировка обновлений включена"
        else
            echo "ERR ${LAST_MSG:-не удалось включить блокировку}"; exit 1
        fi
    else
        if update_block_off; then
            echo "OK"; echo "MSG блокировка обновлений выключена"
        else
            echo "ERR ${LAST_MSG:-не удалось выключить блокировку}"; exit 1
        fi
    fi
    if [ -f "$PENDING" ]; then echo "PENDING 1"; else echo "PENDING 0"; fi
    ;;

aggressive)
    mode="$1"
    if [ "$mode" = "off" ]; then
        if aggressive_off; then
            echo "OK"; echo "MSG точечная блокировка восстановлена"
        else
            echo "ERR применить пресет не удалось"; exit 1
        fi
    else
        if aggressive_on; then
            echo "OK"; echo "MSG агрессивная блокировка включена"
        else
            echo "ERR применить пресет не удалось"; exit 1
        fi
    fi
    if [ -f "$PENDING" ]; then echo "PENDING 1"; else echo "PENDING 0"; fi
    ;;

preset)
    if preset_apply "$1"; then
        echo "OK"; echo "MSG пресет применён"
    else
        echo "ERR ${LAST_MSG:-не удалось применить пресет}"; exit 1
    fi
    if [ -f "$PENDING" ]; then echo "PENDING 1"; else echo "PENDING 0"; fi
    ;;

selective)
    pkg="$1"
    if ! grep -q "^${pkg}|" "$SELECTIVE" 2>/dev/null; then
        echo "ERR нет точечного профиля для пакета"; exit 1
    fi
    if ! selective_has_components "$pkg"; then
        echo "ERR у пакета нет отключаемых компонентов"; exit 1
    fi
    lock_acquire || { echo "ERR занято другим действием"; exit 1; }
    if ! is_installed "$pkg"; then
        lock_release
        echo "ERR пакет не установлен"; exit 1
    fi
    s=$(conf_line "$pkg" | cut -d'|' -f5)
    set_conf "$pkg" 0 0 0 "$s"
    remove_patch "$pkg" freeze
    remove_patch "$pkg" network
    remove_patch "$pkg" appops
    if ! apply_selective_one "$pkg"; then
        lock_release
        echo "ERR ${LAST_MSG:-не удалось отключить компоненты}"; exit 1
    fi
    selective_state_add "$pkg"
    lock_release
    echo "OK"; echo "MSG точечная блокировка включена"
    if [ -f "$PENDING" ]; then echo "PENDING 1"; else echo "PENDING 0"; fi
    ;;

unselective)
    pkg="$1"
    if ! selective_has_components "$pkg"; then
        echo "ERR у пакета нет отключаемых компонентов"; exit 1
    fi
    lock_acquire || { echo "ERR занято другим действием"; exit 1; }
    remove_selective_one "$pkg"
    selective_state_remove "$pkg"
    lock_release
    echo "OK"; echo "MSG точечная блокировка выключена"
    if [ -f "$PENDING" ]; then echo "PENDING 1"; else echo "PENDING 0"; fi
    ;;

module)
    mode="$1"
    if [ "$mode" = "off" ]; then
        touch "$MOD/disable"
        if revert_all; then
            echo "OK"; echo "MSG модуль выключен, изменения откачены"
        else
            echo "ERR ${LAST_MSG:-не удалось откатить изменения}"; exit 1
        fi
    else
        rm -f "$MOD/disable"
        if apply_all; then
            echo "OK"; echo "MSG модуль включён, патчи применены"
        else
            echo "ERR ${LAST_MSG:-не удалось применить патчи}"; exit 1
        fi
    fi
    if [ -f "$PENDING" ]; then echo "PENDING 1"; else echo "PENDING 0"; fi
    ;;

reboot)
    echo "OK"
    ( "$SBIN/reboot" >/dev/null 2>&1 & )
    ;;

# Фоновый запуск любого действия: WebUI не ждёт выполнение и не зависает.
jobstart)
    name="$1"; shift
    [ -n "$name" ] || { echo "ERR нет действия"; exit 1; }
    rm -f "$STATE/job.out" "$STATE/job.done"
    date '+%s' > "$STATE/job.running"
    (
        sh "$MOD/scripts/webapi.sh" "$name" "$@" > "$STATE/job.out" 2>&1
        echo "$?" > "$STATE/job.done"
        rm -f "$STATE/job.running"
    ) >/dev/null 2>&1 &
    echo "OK"
    echo "MSG выполняется"
    ;;

jobstate)
    if [ -f "$STATE/job.running" ]; then
        started=$(cat "$STATE/job.running" 2>/dev/null)
        case "$started" in ''|*[!0-9]*) started=0 ;; esac
        if [ $(( $(date '+%s') - started )) -ge 300 ]; then
            rm -f "$STATE/job.running"; echo "DONE"; echo 2
        else
            echo "RUN"
        fi
    elif [ -f "$STATE/job.done" ]; then
        echo "DONE"; cat "$STATE/job.done"
    else
        echo "DONE"; echo 0
    fi
    ;;

jobout)
    cat "$STATE/job.out" 2>/dev/null
    ;;

log)
    tail -n 120 "$LOG" 2>/dev/null
    ;;

*)
    echo "ERR неизвестное действие"
    exit 1
    ;;
esac