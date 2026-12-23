# bashbasicsbyvk_localhost.sh - Localhost server, a function of the app (Infinity Stones, 6).  Runs INSIDE the app: see bashbasicsbyvk_gitpush.sh.

bvk_localhost() { _inf_sub "" _lh_body "$@"; }

_lh_body() {
clear

echo "=============================================="
echo "      Localhost Server"
echo "=============================================="
echo
echo "Valid TCP Port Range : 1 - 65535"
echo

echo "Busy Ports:"
echo "-----------"

if command -v lsof >/dev/null 2>&1; then

    lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null \
        | awk 'NR>1{split($9,a,":");print a[length(a)]"\t"$1}' \
        | sort -n | uniq

elif command -v ss >/dev/null 2>&1; then

    ss -ltnp 2>/dev/null \
        | awk 'NR>1{split($4,a,":");print a[length(a)]}' \
        | sort -n | uniq

elif command -v netstat >/dev/null 2>&1; then

    netstat -ltn 2>/dev/null \
        | awk 'NR>2{split($4,a,":");print a[length(a)]}' \
        | sort -n | uniq

else

    echo "Unable to detect busy ports."

fi

echo

# A plain line only if the menu is not installed.
    ask_yes() {
    local ans=""
    if _bvk_yn ans "$1" -t "Localhost" -i "🌐"; then
        [ "$ans" = y ] && return 0
        return 1
    fi
    if [ "${2:-}" = -b ] && _bvk_back; then return 4; fi
    _mc_unwind && return 2                              # q: close up to the main loop
    return 1
    }

    # The truth is a real bind: on Android lsof / ss / netstat often cannot see a listener, and said "free" for a port Python then refused.
    port_busy() {                      # PORT -> 0 = the server could not take it
    ! "$_LH_PY" -c 'import socket,sys
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", int(sys.argv[1])))' "$1" 2>/dev/null
    }

    port_pids() {                      # PORT -> pids to stop, one per line (never this app)
    local p=$1 d pid cmd re
    {
        command -v lsof  >/dev/null 2>&1 && lsof -t -iTCP:"$p" -sTCP:LISTEN 2>/dev/null
        command -v fuser >/dev/null 2>&1 && fuser "$p"/tcp 2>/dev/null | tr -s ' ' '\n'
        # no socket list (Android): our own processes whose command line names this port
        re="(http\.server( .*)? $p|--port[ =]$p| (localhost|127\.0\.0\.1|0\.0\.0\.0):$p)( |\$)"
        [ "$p" = 8000 ] && re="$re|http\.server *\$"
        local srv='^([^ ]*/)?(python[0-9.]*|node|php|ruby|deno|bun|busybox|npm|npx) '     # server programs only: never a shell or an editor
        for d in /proc/[0-9]*; do
            [ -O "$d" ] || continue
            cmd=$(tr '\0' ' ' 2>/dev/null < "$d/cmdline"); cmd=${cmd% }
            [[ $cmd =~ $srv && $cmd =~ $re ]] && echo "${d#/proc/}"
        done
    } | sort -un | while read -r pid; do
        [[ $pid =~ ^[0-9]+$ ]] && [ "$pid" != "$$" ] && [ "$pid" != "$BASHPID" ] && [ "$pid" != "$PPID" ] && echo "$pid"
    done
    }

    kill_port() {                      # PORT -> 0 only when the port can really be taken now
    local sig pids
    echo
    echo "Attempting to free port $1..."
    for sig in TERM KILL; do           # KILL also ends a server suspended with Ctrl+Z
        pids=$(port_pids "$1")
        [ -n "$pids" ] || break
        echo "Stopping (SIG$sig): ${pids//$'\n'/ }"
        kill -"$sig" $pids 2>/dev/null
        sleep 1
    done
    port_busy "$1" && return 1
    echo "Port $1 freed."
    }

    next_free_port() {                 # PORT -> the next one the server can take
    local p
    for ((p = $1 + 1; p <= $1 + 50 && p <= 65535; p++)); do port_busy "$p" || { echo "$p"; return 0; }; done
    return 1
    }

# Step 1: the port.  rc 0 answered · 1 u · 2 q · 3 not a usable port (the message is printed here)
    _lh_s_port() {
    local _CE_SELECT=0                                  # the port typed before starts selected when u comes back here
    [ -n "${PORT:-}" ] && _CE_SELECT=1
    echo
    _mc_footer_std
    _CM_BACKED=0
    if ! _bvk_read PORT "Enter localhost port: " -i "${PORT:-}"; then
        [ "${_CM_BACKED:-0}" = 1 ] && return 1
        _mc_unwind && return 2                          # q: close up to the main loop
        return 3
    fi
    if ! [[ "$PORT" =~ ^[0-9]+$ ]]; then
        echo; echo "Invalid port."; return 3
    fi
    if ((PORT < 1 || PORT > 65535)); then
        echo; echo "Port must be between 1 and 65535."; return 3
    fi
    return 0
    }

# The holder cannot be stopped from here (another Android app or user owns it): offer the next free port, or leave.
    _lh_other_port() {
    local alt
    echo
    echo "Port $PORT is held by a process this app cannot see or stop (often another Android app)."
    alt=$(next_free_port "$PORT") || { echo "No free port nearby."; exit 1; }
    ask_yes "Use port $alt instead?" || { echo; echo "Operation cancelled."; exit 0; }
    PORT=$alt
    }

# Step 2: "Force it?" - asked only when the port is busy (a free port: nothing to ask, also when u comes back here from a later step)
    _lh_s_force() {
    local rc=0
    port_busy "$PORT" || return 0
    echo
    ask_yes "Port $PORT is already in use. Force it?" -b || rc=$?
    case "$rc" in
        0) kill_port "$PORT" && return 0
           _lh_other_port; return 0 ;;
        4) return 1 ;;
        2) exit 42 ;;                                   # q: close up to the main loop
    esac
    echo
    echo "Operation cancelled."
    exit 0
    }

if command -v python3 >/dev/null 2>&1; then
    _LH_PY="python3"
elif command -v python >/dev/null 2>&1; then
    _LH_PY="python"
else
    _dep_need -c "Local web server" python3 || exit 1
    _LH_PY="python3"
fi

_lh_rc=0
_mc_steps _lh_s_port _lh_s_force || _lh_rc=$?
case "$_lh_rc" in
    0) ;;
    1) echo; echo "Operation cancelled."; exit 0 ;;      # u on the FIRST question: out of the tool, back to the menu it was opened from
    2) exit 42 ;;                                      # q: close up to the main loop
    *) exit 1 ;;
esac

echo
echo "=============================================="
echo "Localhost created."
echo
echo "View at:"
echo
echo "    http://localhost:$PORT/"
echo
echo "Press CTRL+C to stop."
echo "=============================================="
echo

"$_LH_PY" -m http.server "$PORT" --bind 127.0.0.1
}
