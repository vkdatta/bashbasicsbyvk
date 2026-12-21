_get_rc_file() {
    local current_shell
    current_shell="$(basename "${SHELL:-bash}")"
    case "$current_shell" in
        zsh)  echo "$HOME/.zshrc" ;;
        fish) echo "$HOME/.config/fish/config.fish" ;;
        *)    echo "$HOME/.bashrc" ;;
    esac
}

_MARKER_BEGIN="# bashbasicsbyvk colors BEGIN"
_MARKER_END="# bashbasicsbyvk colors END"

# no forks: bash upper-cases it itself (every fork is ~20 ms on a phone).  _nh sets $_NH, no subshell.
_nh() { _NH="${1#\#}"; _NH="${_NH^^}"; }
_normalize_hex() {
    _nh "$1"; printf '%s\n' "$_NH"
}

_valid_hex() {
    _nh "$1"
    [[ "$_NH" =~ ^[0-9A-F]{6}$ ]]
}


apply_colors() {
    if [ -n "$terminal_bg_color" ] && _valid_hex "$terminal_bg_color"; then
        _nh "$terminal_bg_color"
        printf "\e]11;#%s\a" "$_NH"
    fi
    if [ -n "$terminal_text_color" ] && _valid_hex "$terminal_text_color"; then
        _nh "$terminal_text_color"
        printf "\e]10;#%s\a" "$_NH"
    fi
    if [ -n "$terminal_bg_color" ] || [ -n "$terminal_text_color" ]; then
        printf "\e[2J\e[H"
    fi
}

_apply_bg_color() {
    _nh "$1"
    terminal_bg_color="$_NH"
    save_settings
    _persist_colors_to_rc
    apply_colors
}

_apply_text_color() {
    _nh "$1"
    terminal_text_color="$_NH"
    save_settings
    _persist_colors_to_rc
    apply_colors
}

# both at once (a change that drags the other colour along): one save, one rc rewrite, one repaint
_apply_color_pair() {   # BG TEXT
    _nh "$1"; terminal_bg_color="$_NH"
    _nh "$2"; terminal_text_color="$_NH"
    save_settings
    _persist_colors_to_rc
    apply_colors
}

# ── The "dim" text colour (descriptions, suggestions, headings).  The terminal's faint mode (ESC[2m) lowers the text colour by a rule that
# cannot be read from here, and on green or grey text it falls under 4.5 : 1.  So the colour is worked out (colormath.sh: _cx_dim) from the
# background + text colour and kept until either changes.  _BVK_DIM = the escape, _BVK_DIM_P = its parameters (for ESC[...m).
# Callers:  _bvk_dim_get; out+="${_BVK_DIM}text${RESET}".  Cost after the first call: one string compare.
_BVK_DIM=$'\033[2m'; _BVK_DIM_P=2; _BVK_DIM_KEY=""
_bvk_dim_get() {
    local bgc="${terminal_bg_color:-$DEFAULT_TERMINAL_BG_COLOR}" fgc="${terminal_text_color:-$DEFAULT_TERMINAL_TEXT_COLOR_NORMAL}"
    [ "$bgc/$fgc" = "$_BVK_DIM_KEY" ] && return 0
    _BVK_DIM_KEY="$bgc/$fgc"
    if _cx_dim "$bgc" "$fgc"; then _BVK_DIM_P="$_CX_SGR"; else _BVK_DIM_P=2; fi      # an unreadable hex in an old settings file: the terminal's own faint
    _BVK_DIM=$'\033['"${_BVK_DIM_P}m"
    return 0
}

# ── The readability guard: text on a background must reach 4.5 : 1.  A change that would fall under it is NOT simply applied (the whole
# terminal would turn unreadable, and with it the screen the person needs to undo it): they are asked, and if they go ahead the OTHER colour is
# changed with it, to a colour of the same family that reads at 7 : 1 (where the background is so mid-toned that 7 : 1 does not exist: the best
# there is, never under 4.58 : 1).  Presets, the picker and typed hex all come through here.
# _col_ask_yn VAR "question" "title": a yes / no box that is safe to open from a Settings row that is still on screen
_col_ask_yn() {
    _lm_need bashbasicsbyvk_settings_ui.sh
    local _live=0 _rc
    if [ "${_ST_LIVE:-0}" = 1 ]; then _live=1; _st_wipe; _st_tty_cooked; fi       # the same hand-over _st_ask does
    _bvk_yn "$1" "$2" -t "$3" -i "🔴"; _rc=$?
    (( _live )) && _st_tty_raw
    return $_rc
}
# _col_set bg|text HEX → rc 0 = applied (maybe with the other colour changed too) · rc 1 = not applied (the person said no, or left)
_col_set() {
    local which="$1" new other fixed rnew rfix q ans
    _nh "$2"; new="$_NH"
    if [ "$which" = bg ]; then other="${terminal_text_color:-$DEFAULT_TERMINAL_TEXT_COLOR_NORMAL}"
    else                       other="${terminal_bg_color:-$DEFAULT_TERMINAL_BG_COLOR}"; fi
    _nh "$other"; other="$_NH"
    if ! _cx_contrast "$new" "$other" || (( _CX_RATIO >= _CX_MIN )); then       # readable (or the other colour is not a colour at all: nothing to protect)
        if [ "$which" = bg ]; then _apply_bg_color "$new"; else _apply_text_color "$new"; fi
        return 0
    fi
    _cx_ratio_text "$_CX_RATIO"; rnew="$_CX_RT"
    _cx_fix "$new" "$other" "$_CX_GOOD"; fixed="$_CX_FIXED"; _cx_ratio_text "$_CX_FIXED_RATIO"; rfix="$_CX_RT"    # the new colour stays; the OTHER one moves (closest to what it was)
    if [ "$which" = bg ]; then
        q="With the background #$new the text color #$other reads at only $rnew : 1 (4.5 : 1 is the least that stays readable), so this background is not allowed as it is. Use it anyway? The text color then changes by itself to #$fixed ($rfix : 1)."
    else
        q="The text color #$new on the background #$other reads at only $rnew : 1 (4.5 : 1 is the least that stays readable), so this text color is not allowed as it is. Use it anyway? The background then changes by itself to #$fixed ($rfix : 1)."
    fi
    _col_ask_yn ans "$q" "Hard to read" || return 1
    [ "$ans" = y ] || return 1
    if [ "$which" = bg ]; then _apply_color_pair "$new" "$fixed"; else _apply_color_pair "$fixed" "$new"; fi
    return 0
}

_persist_colors_to_rc() {
    local rc_file
    rc_file="$(_get_rc_file)"
    touch "$rc_file"

    _remove_colors_from_rc

    local block=""
    block+="$_MARKER_BEGIN\n"

    if [ -n "$terminal_bg_color" ] && _valid_hex "$terminal_bg_color"; then
        local hex
        hex="$(_normalize_hex "$terminal_bg_color")"
        block+="printf \"\\e]11;#${hex}\\a\"\n"
    fi

    if [ -n "$terminal_text_color" ] && _valid_hex "$terminal_text_color"; then
        local hex
        hex="$(_normalize_hex "$terminal_text_color")"
        block+="printf \"\\e]10;#${hex}\\a\"\n"
    fi

    if [ -n "$terminal_bg_color" ] || [ -n "$terminal_text_color" ]; then
        block+="printf \"\\e[2J\\e[H\"\n"
    fi

    block+="$_MARKER_END"

    printf "\n%b\n" "$block" >> "$rc_file"
}

_remove_colors_from_rc() {
    local rc_file
    rc_file="$(_get_rc_file)"
    [ -f "$rc_file" ] || return

    local tmp_file="${rc_file}.bbvk_tmp"

    awk '
    /^# bashbasicsbyvk colors BEGIN$/ {skip=1}
    !skip {print}
    /^# bashbasicsbyvk colors END$/ {skip=0}
    ' "$rc_file" > "$tmp_file"

    mv "$tmp_file" "$rc_file"
}


# ── Settings screens: pick a preset, or choose Custom… and pick the colour on the spectrum (the picker: colorpick.sh)
_st_bg_build() {
  _st_reset
  _st_eq "$terminal_bg_color" "$DEFAULT_TERMINAL_BG_COLOR"
  _st_add r "Black (default)" "$_o" "#$DEFAULT_TERMINAL_BG_COLOR" default
  (( _o )) && _o=0 || _o=1
  _st_add r "Custom…" "$_o" "$( (( _o )) && echo "#$terminal_bg_color" )" custom
}
_st_bg_act() {
  _lm_need bashbasicsbyvk_settings_ui.sh      # a settings callback: reads _st_tag
  case "${_st_tag[$1]}" in
    default) _col_set bg "$DEFAULT_TERMINAL_BG_COLOR" ;;
    custom)
      local picked
      if _bvk_color_pick picked -t "Background color" -i "$terminal_bg_color" -w "$terminal_text_color" -n "text color"; then _col_set bg "$picked"; fi ;;
  esac
}
terminal_bg_color_settings() { _st_run "Background color" _st_bg_build _st_bg_act; }

_st_fg_build() {
  _st_reset
  local n=0 c=0 e=0
  _st_eq "$terminal_text_color" "$DEFAULT_TERMINAL_TEXT_COLOR_NORMAL";   n=$_o
  _st_eq "$terminal_text_color" "$DEFAULT_TERMINAL_TEXT_COLOR_CODER";    c=$_o
  _st_eq "$terminal_text_color" "$DEFAULT_TERMINAL_TEXT_COLOR_ELECTRIC"; e=$_o
  _st_add r "White (normal)" "$n" "#$DEFAULT_TERMINAL_TEXT_COLOR_NORMAL" normal
  _st_add r "Green (coder)"  "$c" "#$DEFAULT_TERMINAL_TEXT_COLOR_CODER"  coder
  _st_add r "Electric blue"  "$e" "#$DEFAULT_TERMINAL_TEXT_COLOR_ELECTRIC" electric
  local cu=0; (( n || c || e )) || cu=1
  _st_add r "Custom…" "$cu" "$( (( cu )) && echo "#$terminal_text_color" )" custom
}
_st_fg_act() {
  _lm_need bashbasicsbyvk_settings_ui.sh      # a settings callback: reads _st_tag
  case "${_st_tag[$1]}" in
    normal) _col_set text "$DEFAULT_TERMINAL_TEXT_COLOR_NORMAL" ;;
    coder)  _col_set text "$DEFAULT_TERMINAL_TEXT_COLOR_CODER" ;;
    electric) _col_set text "$DEFAULT_TERMINAL_TEXT_COLOR_ELECTRIC" ;;
    custom)
      local picked
      if _bvk_color_pick picked -t "Text color" -i "$terminal_text_color" -w "$terminal_bg_color" -n "background"; then _col_set text "$picked"; fi ;;
  esac
}
terminal_text_color_settings() { _st_run "Text color" _st_fg_build _st_fg_act; }

apply_colors
