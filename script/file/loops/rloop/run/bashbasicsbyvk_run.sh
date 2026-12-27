_SP_BUFFER_DIR="${HOME}/.bashbasicsbyvk/buffers"

copy_to_clipboard() {
    local content="$1"

    printf "%s" "$content" | bashbasicsbyvk_copy
}

# the run loop of a file.  A saved workflow (wf) is a file too: same actions, only its name and what Run does differ.
handle_file() {
    local file="$1" lab_run lab_lock action kind icon shown wf

    while true; do
        kind="File"; icon="📄"; shown="${file##*/}"; wf=false
        if _wfv_is "$file"; then kind="Workflow"; icon="🔮"; shown="${shown%.xlr8}"; wf=true; fi
        lab_run="Run";       $wf || { _arc_detect "$file" && lab_run="Extract"; }          # an archive is extracted, anything else is run
        lab_lock="Lock File"; _lk_file_locked "$file" && lab_lock="Unlock File"   # one row: it does whichever applies
        _mc_run_loop action "$icon $kind selected: $shown" "What would you like to do with the ${kind,,}?" \
                     "$lab_run" "View" "Edit" "Copy Content" "Delete File" \
                     "Erase Content" "Replace With Clipboard Content" \
                     "Rename File" "Share" "$lab_lock" "Copy Name" \
                     "Copy File Path" "Go To Parent Folder" "Info" || return 1     # EOF (the terminal closed): leave, never spin on "invalid"

        case "$action" in
            0) if $wf; then _wf_run_here "$shown"; else run_file "$file"; fi; return 1 ;;
            1) _rf_view "$file"; return 1 ;;
            2) _hf_tracked "$file" _hf_edit "$file"; $wf && _wf_check "$file"; return 1 ;;
            3) bashbasicsbyvk_copy "$file"; return 1 ;;
            4) if $wf; then _fa_delete "${file%/*}"; else _fa_delete "$file"; fi; return 1 ;;     # a workflow is deleted with its folder (steps + settings)
            5) _hf_tracked "$file" _fa_erase "$file"; return 1 ;;
            6) _hf_tracked "$file" _fa_overwrite "$file"; return 1 ;;
            7) _RN_NEW_PATH=""; if $wf; then _wf_rename "$file"; else rename_item "$file"; fi; [ -n "$_RN_NEW_PATH" ] && _rc_record "$_RN_NEW_PATH"; return 1 ;;
            8) _rf_share "$file"; return 1 ;;
            9) _lk_file_toggle "$file"; return 1 ;;
            10) copy_to_clipboard "${file##*/}"; return 1 ;;
            11) _file_abs_path "$file"; copy_to_clipboard "$_FILE_ABS"; return 1 ;;
            12) _file_goto_parent "$file"; return 1 ;;
            13) _hf_info "$file"; return 1 ;;
            u|U) return 1 ;;
            h|H) home_menu; return 1 ;;
            q|Q) _bvk_quit; return 1 ;;
            *)
                _bvk_invalid
                ;;
        esac
    done
}

# "Info": the same screen as the i- command (info printed, then save in Excel / copy it) for this one file.
_hf_info() {
    _file_abs_path "$1"
    _fi_show "$_FILE_ABS"
}

_hf_edit() { if command -v nano >/dev/null 2>&1; then nano "$1"; else "${EDITOR:-vi}" "$1"; fi; }

# _hf_tracked FILE cmd args...   run the action; when it really changed FILE (opening the editor and leaving again does not), FILE joins Recents.
# Used more than 5 times, it gets locked for good (bashbasicsbyvk_track.sh).
_hf_tracked() {
    local f="$1" before after; shift
    before=$(_fav_mtime "$f")
    "$@"
    after=$(_fav_mtime "$f")
    [ "$before" != "$after" ] && [ -e "$f" ] && _rc_record "$f"
    return 0
}

# _file_abs_path <file> → _FILE_ABS  (absolute, no forks)
_file_abs_path() {
    _FILE_ABS="$1"
    [[ "$_FILE_ABS" == /* ]] || _FILE_ABS="$PWD/$_FILE_ABS"
}

# "Go To Parent Folder": the list moves to the folder that holds the file. From an inner loop (find, switch, fx) it also
# closes back to the main loop, which is where the list lives; `o <file>` carries on into the main loop instead of exiting.
_file_goto_parent() {
    local d
    _file_abs_path "$1"
    d="${_FILE_ABS%/*}"; [ -n "$d" ] || d="/"
    if [ ! -d "$d" ]; then echo "❌ Folder not found: $d"; return 1; fi
    path="$(get_abs_path "$d")" || return 1
    group_prefix=""; force_show=false
    _BVK_GO_PARENT=1
    _bvk_quit
}

# _rf_mime <file>   the MIME type in _RF_MIME ("" when unknown); `file` is optional, so no tool = unknown
_rf_mime() {
    _RF_MIME=""
    if command -v file >/dev/null 2>&1; then _RF_MIME=$(file --mime-type -b -- "$1" 2>/dev/null); fi
    return 0
}

# _rf_is_text <file>   0 when the file is readable text (or empty): by its MIME type, else by looking for binary bytes (grep -I)
_rf_is_text() {
    _rf_mime "$1"
    case "$_RF_MIME" in
        text/*|inode/x-empty|application/x-empty|application/json|application/xml|application/javascript) return 0 ;;
        ?*) return 1 ;;
    esac
    [ ! -s "$1" ] || LC_ALL=C grep -qIm1 '' -- "$1" 2>/dev/null
}

# _rf_page <file>   shows a text file in $PAGER (default less); plain cat when no pager is installed
_rf_page() {
    local p="${PAGER:-less}"
    if command -v "${p%% *}" >/dev/null 2>&1; then $p "$1"; else cat -- "$1"; fi
}

# _rf_hold   what was just printed stays until a key is pressed (the list redraws over it afterwards)
_rf_hold() {
    local _a
    _bvk_read _a "  Press any key to go back… " -1; echo
}

# _rf_is_elf <file>   0 when the first four bytes are the ELF magic (a compiled program)
_rf_is_elf() {
    local _m=""    # builtin read, no head | od | tr (3 processes, ~75 ms on a phone); the magic has no NUL byte, so read keeps it whole
    [ -f "$1" ] && [ -r "$1" ] || return 1
    LC_ALL=C read -r -N4 _m < "$1" 2>/dev/null
    [ "$_m" = $'\x7fELF' ]
}

# _rf_shebang <file>   reads the first line (at most 256 bytes: a binary has no "line"; NUL and CR are dropped, so no bash warning and a CRLF script works)
# and splits "#!/usr/bin/env -S python3 -u" into _RF_EXE=python3 and _RF_ARGS=(-u).  Returns 1 when there is no usable shebang.
_rf_shebang() {
    local first tok
    local -a parts=()
    _RF_EXE=""; _RF_ARGS=()
    LC_ALL=C IFS= read -r -n 256 first < "$1" 2>/dev/null    # builtin: no head | head | tr (3 processes); stops at the first newline, drops NUL
    first="${first//$'\r'/}"
    [[ "$first" == '#!'* ]] || return 1
    read -r -a parts <<< "${first#\#!}"
    [ "${#parts[@]}" -gt 0 ] || return 1
    _RF_EXE="${parts[0]##*/}"
    parts=("${parts[@]:1}")
    if [ "$_RF_EXE" = env ]; then                   # "env" only looks the real program up: skip its options and NAME=value words
        _RF_EXE=""
        for tok in "${parts[@]}"; do
            if [ -z "$_RF_EXE" ]; then
                [[ "$tok" == -* || "$tok" == *=* ]] && continue
                _RF_EXE="$tok"
            else
                _RF_ARGS+=("$tok")
            fi
        done
    else
        _RF_ARGS=("${parts[@]}")
    fi
    [ -n "$_RF_EXE" ]
}

# ── View, Share and Run on a document.  How a machine hands a file to its screen is bashbasicsbyvk_handoff's business (phone, Mac, WSL, Linux with a screen);
# this file only passes the file on:
#   a machine with a desktop       the default app shows it (or the share sheet / file manager takes it, for Share);
#   a machine with no screen       (a server, Docker, Cloud Shell, an ssh session) the file goes through up-, and the bashbasicsbyvk viewer shows it from the link.
# Nothing is rendered here: a 1000-page PDF is never converted to text in a terminal.

# _rf_gui <file>   hands the file to the machine's desktop.  rc 0 handed over, 3 this machine has no desktop to hand it to, 4 it did not take the file
_rf_gui() {
    local rc
    bashbasicsbyvk_handoff "$1"; rc=$?
    [ "$rc" = 127 ] && rc=3                     # the tool itself is not installed: the same as "no desktop"
    return $rc
}

# _rf_upload <file>   the no-screen route: the same encrypted upload as up- (sign-in, credits, "no credit" messages and the link are all up-'s own)
_rf_upload() {
    _file_abs_path "${1#./}"
    echo "⛅ No screen on this machine: sending ${1##*/} to the viewer (encrypted upload, up-)"
    _up_do_multipart_upload "$_FILE_ABS"
    _rf_hold
}

# View
_rf_view() {
    local file="$1" rc
    if [ ! -e "$file" ]; then
        echo "❌ File not found: $file"
        return 1
    fi
    [[ "$file" == */* ]] || file="./$file"       # a bare name would be read as an option
    _rf_gui "$file"; rc=$?
    case "$rc" in
        0) return 0 ;;
        4) echo "❗ This machine's desktop did not open ${file##*/}."; _rf_hold; return 1 ;;      # a screen exists: never upload behind the person's back
    esac
    _rf_upload "$file"
}

# Share: a phone hands the file to its share sheet, a machine with a file manager shows the file there, a machine with neither sends it through up-.
_rf_share() {
    local file="$1" rc
    if [ ! -e "$file" ]; then
        echo "❌ File not found: $file"
        return 1
    fi
    _file_abs_path "$file"
    bashbasicsbyvk_handoff --share "$_FILE_ABS"; rc=$?
    [ "$rc" = 0 ] && return 0
    if [ "$rc" = 4 ]; then echo "❗ The share sheet did not take ${file##*/}."; _rf_hold; return 1; fi
    bashbasicsbyvk_handoff --reveal "$_FILE_ABS" && return 0
    _rf_upload "$file"
}

# Every program run_file starts (a script, a binary, a compiled file) goes through here.  It is not our app's environment: the loading bar covers only its
# start-up, up to its first write, and never draws over what the program shows (see _sl_launch in smartload.sh).
_rf_go() {
    if declare -F _sl_launch >/dev/null 2>&1; then _sl_launch "${_RF_NAME:-}" "$@"; else "$@"; fi
}

# _rf_build_run <source> <compiler and its options...>   builds  "<compiler...> -o <temp> <source>", runs the result through _rf_go, always removes it,
# and returns the program's status (a failed build returns the compiler's)
_rf_build_run() {
    local src="$1" tmp rc
    shift
    tmp=$(mktemp "${TMPDIR:-$HOME}/bvk_exec.XXXXXX") || { echo "❌ Cannot create a temporary file"; return 1; }
    if "$@" -o "$tmp" "$src"; then
        chmod +x "$tmp"
        _rf_go "$tmp"; rc=$?
    else
        rc=$?
    fi
    rm -f -- "$tmp"
    return $rc
}

# _rf_image <file>   Run on a picture: drawn in the terminal by bashbasicsbyvk_imgview (half-block colours, shrunk to fit, never enlarged), then one key
# takes the person back.  The tool asks the central installer for Pillow itself (feature run.image).  When it cannot draw the file
# (not a real picture, Pillow declined) the file is viewed like any other: the machine's desktop, or up- on a machine with no screen.
_rf_image() {
    if _rf_go bashbasicsbyvk_imgview "$1"; then
        _rf_hold
    else
        _rf_view "$1"
    fi
}

run_file() {
    local file="$1" _RF_NAME="${1##*/}"          # _RF_NAME: the label of the start-up bar (_rf_go)
    local rc name ext classname out
    if [ ! -e "$file" ]; then
        echo "❌ File not found: $file"
        return 1
    fi
    [[ "$file" == */* ]] || file="./$file"       # a bare name would be looked up on PATH (and "-x.py" read as an option)
    if _arc_detect "$file"; then            # an archive is opened, never run: extracted next to itself
        local _ab="${file%/*}"; [ "$_ab" = "$file" ] && _ab="$PWD"; [ -n "$_ab" ] || _ab="/"
        _arc_dest_base="$_ab" _decompress_paths "$file"
        return $?
    fi
    # No questions: the person chose Run, so the file's own nature decides.
    # 1) a script with a shebang runs with that interpreter (same result as running it directly, and it also works on shared storage, which cannot execute files)
    if _rf_shebang "$file"; then
        if command -v "$_RF_EXE" >/dev/null 2>&1; then
            _rf_go "$_RF_EXE" "${_RF_ARGS[@]}" "$file"
            return $?
        fi
        echo "❗ The shebang names '$_RF_EXE', which is not installed: trying the file's extension instead"
    fi
    # 2) a compiled program (ELF) runs directly; without the executable bit it cannot run
    if _rf_is_elf "$file"; then
        if [ ! -x "$file" ]; then
            echo "❌ '${file##*/}' is a program but is not executable (chmod +x it first)"
            return 1
        fi
        _rf_go "$file"; rc=$?
        [ "$rc" = 126 ] && echo "❌ Cannot execute here (this folder does not allow running programs): copy the file into your home folder first"
        return $rc
    fi
    name="${file##*/}"; ext=""
    [[ "$name" == *.* ]] && ext="${name##*.}"
    ext="${ext,,}"                             # .PY .SH .JPG ...
    case "$ext" in
        py)
            if command -v python3 >/dev/null 2>&1; then _rf_go python3 -u "$file"; elif command -v python >/dev/null 2>&1; then _rf_go python -u "$file"; elif _dep_need -c "Running a .py file" python3; then _rf_go python3 -u "$file"; fi
            ;;
        pyc)
            echo "❌ A .pyc file cannot be run directly here: it needs the same Python version that compiled it (python3 file.pyc)"
            ;;
        js|mjs|cjs)
            if command -v node >/dev/null 2>&1; then _rf_go node "$file"; elif command -v deno >/dev/null 2>&1; then _rf_go deno run "$file"; elif _dep_need -c "Running a JavaScript file" nodejs; then _rf_go node "$file"; fi
            ;;
        ts)
            if command -v deno >/dev/null 2>&1; then _rf_go deno run "$file"; elif command -v ts-node >/dev/null 2>&1; then _rf_go ts-node "$file"; else echo "❌ ts-node/deno not found"; fi
            ;;
        sh|bash)
            if command -v bash >/dev/null 2>&1; then _rf_go bash "$file"; else _rf_go sh "$file"; fi
            ;;
        zsh)
            if command -v zsh >/dev/null 2>&1 || _dep_need -c "Running a .zsh file" zsh; then _rf_go zsh "$file"; fi
            ;;
        php)
            if command -v php >/dev/null 2>&1 || _dep_need -c "Running a .php file" php; then _rf_go php "$file"; fi
            ;;
        pl)
            if command -v perl >/dev/null 2>&1 || _dep_need -c "Running a .pl file" perl; then _rf_go perl "$file"; fi
            ;;
        rb)
            if command -v ruby >/dev/null 2>&1 || _dep_need -c "Running a .rb file" ruby; then _rf_go ruby "$file"; fi
            ;;
        jar)
            if command -v java >/dev/null 2>&1; then _rf_go java -jar "$file"; else echo "❌ java not found"; fi
            ;;
        class)
            if command -v java >/dev/null 2>&1; then classname="$(basename "${file%.*}")"; _rf_go java -cp "$(dirname "$file")" "$classname"; else echo "❌ java not found"; fi
            ;;
        java)
            if command -v javac >/dev/null 2>&1 && command -v java >/dev/null 2>&1; then
                javac "$file" && classname="$(basename "${file%.*}")" && _rf_go java -cp "$(dirname "$file")" "$classname"
            else
                echo "❌ javac/java not found"
            fi
            ;;
        c)
            if command -v gcc >/dev/null 2>&1; then _rf_build_run "$file" gcc; else echo "❌ gcc not found"; fi
            ;;
        cpp|cc|cxx|c++)
            if command -v g++ >/dev/null 2>&1; then _rf_build_run "$file" g++; else echo "❌ g++ not found"; fi
            ;;
        go)
            if command -v go >/dev/null 2>&1; then _rf_go go run "$file"; else echo "❌ go not found"; fi
            ;;
        rs)
            if command -v rustc >/dev/null 2>&1; then
                _rf_build_run "$file" rustc
            elif command -v cargo >/dev/null 2>&1; then
                echo "📜 For cargo projects use cargo run inside the project"
            else
                echo "❌ rustc/cargo not found"
            fi
            ;;
        swift)
            if command -v swift >/dev/null 2>&1; then _rf_go swift "$file"; elif command -v swiftc >/dev/null 2>&1; then _rf_build_run "$file" swiftc; else echo "❌ swift not found"; fi
            ;;
        kts)
            if command -v kotlinc >/dev/null 2>&1; then _rf_go kotlinc -script "$file"; else echo "❌ kotlinc not found"; fi
            ;;
        kt|kotlin)
            if command -v kotlinc >/dev/null 2>&1 && command -v java >/dev/null 2>&1; then
                out=$(mktemp "${TMPDIR:-$HOME}/bvk_kt.XXXXXX.jar") || { echo "❌ Cannot create a temporary file"; return 1; }
                kotlinc "$file" -include-runtime -d "$out" && _rf_go java -jar "$out"
                rm -f -- "$out"
            else
                echo "❌ kotlinc/java not found"
            fi
            ;;
        r)
            if command -v Rscript >/dev/null 2>&1; then _rf_go Rscript "$file"; else echo "❌ Rscript not found"; fi
            ;;
        jl)
            if command -v julia >/dev/null 2>&1; then _rf_go julia "$file"; else echo "❌ julia not found"; fi
            ;;
        lua)
            if command -v lua >/dev/null 2>&1; then _rf_go lua "$file"; else echo "❌ lua not found"; fi
            ;;
        hs)
            if command -v runhaskell >/dev/null 2>&1; then _rf_go runhaskell "$file"; elif command -v ghc >/dev/null 2>&1; then _rf_build_run "$file" ghc; else echo "❌ runhaskell/ghc not found"; fi
            ;;
        coffee)
            if command -v coffee >/dev/null 2>&1; then _rf_go coffee "$file"; else echo "❌ coffee not found"; fi
            ;;
        dart)
            if command -v dart >/dev/null 2>&1; then _rf_go dart run "$file"; else echo "❌ dart not found"; fi
            ;;
        scala)
            if command -v scala >/dev/null 2>&1; then _rf_go scala "$file"; else echo "❌ scala not found"; fi
            ;;
        md|markdown)
            if command -v glow >/dev/null 2>&1; then glow "$file"; else _rf_page "$file"; fi
            ;;
        txt|log|cfg|conf)
            _rf_page "$file"
            ;;
        zip|tar|gz|tgz|bz2|xz|7z|zst|lz4|skill)
            echo "📦 '${file##*/}' is not a readable archive ($_ARC_WHY) — nothing to extract."
            ;;
        pdf|epub|mobi|azw3)
            _rf_view "$file"
            ;;
        png|jpg|jpeg|jpe|gif|bmp|webp|tif|tiff|ico|ppm|pgm|svg|svgz)
            _rf_image "$file"
            ;;
        doc|docx|xls|xlsx|ppt|pptx)
            _rf_view "$file"
            ;;
        *)
            if _rf_is_text "$file"; then
                if [ -x "$file" ]; then _rf_go bash "$file"; else _rf_page "$file"; fi      # an executable text file with no shebang and no known extension is a shell script
            else
                _rf_view "$file"
            fi
            ;;
    esac
}
