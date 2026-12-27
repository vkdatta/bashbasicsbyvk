# bashbasicsbyvk_colorpick.sh — THE COLOUR PICKER: one shared screen, any function opens it.
#
#   _bvk_color_pick VAR [-t WHAT] [-i HEX] [-w HEX] [-n NAME] [-r bg|text]
#       VAR  receives the chosen colour as RRGGBB (upper case, no "#")
#       -t   what is being chosen, shown on the screen            ("Background color")
#       -i   the colour to start from (any 6- or 3-digit hex)      (default: a blue)
#       -w   the colour this one is read against: the screen shows the contrast LIVE (4.5 : 1 is the least that stays readable)
#       -n   what that other colour is called                      ("text color")
#       -r   the part the picked colour plays against -w: bg = it is a background, text = it is a text colour (a live sample is drawn)
#       rc 0 = a colour was chosen · rc 1 = left without choosing (u, q: VAR stays empty; q also stays pending for the caller's own loop)
#   The picker only PICKS.  It never applies anything and never refuses a colour: what a colour may be used for (the 4.5 : 1 rule of Settings >
#   Colors) is the caller's business (colors.sh _col_set).  Without a terminal (a pipe, a test) it falls back to asking for the hex.
#   Example, Settings > Colors:   _bvk_color_pick c -t "Background color" -i "$terminal_bg_color" -w "$terminal_text_color" -r bg && _col_set bg "$c"
#
#   The screen is an ordinary _st_run screen (settings_ui.sh): the footer, the cc list, the suggestion row and the mouse come from the engine.
#   Its own typed commands are declared in _cpk_cmd --cc and in cmdmap/colorpick (R22); none is a single letter, so none can meet an app
#   command (h = Home, q = Quit, c = Create, r = Rename ...):
#       hue    the arrow keys turn the hue           pick   the arrow keys move on the spectrum (the start)
#       hex    type a hex colour (hex 1e1e2e)        rgb    type red, green, blue (rgb 30,30,46)       copy   put #RRGGBB on the clipboard
#   Keys   arrows = one square on the spectrum (or one step of hue after `hue`) · PgUp / PgDn = hue · Enter = use this colour
#   Mouse  tap / drag on the spectrum or on the hue bar (a swipe on a phone arrives as a wheel with the finger's position: it works the same)
#
#   Colours are hue 0-3599 (tenths of a degree), saturation / brightness 0-1000, the units of colormath.sh.

_CPK_HUE=2400; _CPK_SAT=900; _CPK_VAL=900     # the picker's position
_CPK_EXACT=""; _CPK_EXACT_KEY=""              # a typed / given colour is returned exactly as given, not as the nearest hsv round trip of it
_CPK_MODE=pick                                # pick | hue: what the arrow keys move
_CPK_OUT=""; _CPK_WHAT=""; _CPK_WITH=""; _CPK_WITHNAME=""; _CPK_ROLE=""
_CPK_X0=4                                     # the column (1-based) of the first square: three spaces of indent
_CPK_GW=20; _CPK_GH=8; _CPK_COMPACT=0         # the spectrum's size in squares (two columns each) and whether the small layout is in use
_CPK_GROW0=0; _CPK_HROW=0                     # the index of the spectrum's first row and of the hue bar in the screen's rows
_CPK_SELX=0; _CPK_SELY=0                      # the square the picker sits on
_CPK_DRAG=""                                  # where a press began: grid | hue, so a drag that leaves it keeps steering it
_CPK_KEY=""; declare -ga _CPK_CELL=() _CPK_PLAIN=() _CPK_HCELL=()
_CPK_MARKFG=""

# ── the current colour: exactly what was typed while nothing moved, else computed from the position  → _CPK_HEX _CPK_R _CPK_G _CPK_B
_cpk_color() {
  if [ -n "$_CPK_EXACT" ] && [ "$_CPK_EXACT_KEY" = "$_CPK_HUE.$_CPK_SAT.$_CPK_VAL" ]; then _cx_parse "$_CPK_EXACT"
  else _cx_hsv2rgb "$_CPK_HUE" "$_CPK_SAT" "$_CPK_VAL"; _cx_hex_of "$_CX_R" "$_CX_G" "$_CX_B"; fi
  _CPK_HEX="$_CX_HEX"; _CPK_R=$_CX_R; _CPK_G=$_CX_G; _CPK_B=$_CX_B
}
# put the picker on an exact colour  (rc 1 = not a colour).  A grey or black keeps the hue it had: a hue is meaningless there and the bar should not jump.
_cpk_set_rgb() {   # R G B
  _cx_rgb2hsv "$1" "$2" "$3"
  (( _CX_S > 0 && _CX_V > 0 )) && _CPK_HUE=$_CX_H
  _CPK_SAT=$_CX_S; _CPK_VAL=$_CX_V
  _cx_hex_of "$1" "$2" "$3"; _CPK_EXACT="$_CX_HEX"; _CPK_EXACT_KEY="$_CPK_HUE.$_CPK_SAT.$_CPK_VAL"
}

# ── the size: the spectrum takes what the screen leaves (a phone is ~25 rows): a heading and the swatch row go first when it gets tight
_cpk_size() {
  local rows cols avail fixed
  if [ "${_vp_rows_now:-0}" -gt 0 ] 2>/dev/null; then rows=$_vp_rows_now; cols=$_vp_cols_now; else rows=24; cols=80; fi
  declare -F _st_desc_prepare >/dev/null 2>&1 && _st_desc_prepare           # the description's height first (it shares the screen): _st_draw does the same
  avail=$(( rows - 12 - ${_ST_DESC_N:-0} - 1 ))
  fixed=7; [ -n "$_CPK_WITH" ] && fixed=8
  _CPK_GH=$(( avail - fixed )); _CPK_COMPACT=0
  if (( _CPK_GH < 6 )); then _CPK_COMPACT=1; _CPK_GH=$(( avail - ( fixed - 4 ) )); fi
  (( _CPK_GH > 14 )) && _CPK_GH=14; (( _CPK_GH < 3 )) && _CPK_GH=3
  _CPK_GW=$(( (cols - 4) / 2 )); (( _CPK_GW > 40 )) && _CPK_GW=40; (( _CPK_GW < 6 )) && _CPK_GW=6
}

# ── the squares: one background colour per square for the CURRENT hue, kept until the hue or the size changes (a move on the spectrum costs nothing)
_cpk_cells() {
  local tc=0 key W=$_CPK_GW H=$_CPK_GH hh=$_CPK_HUE yy xx s v reg f p q t r g b i=0 line
  _cx_truecolor && tc=1
  key="$hh|$W|$H|$tc"
  [ "$key" = "$_CPK_KEY" ] && return 0
  _CPK_KEY="$key"; _CPK_CELL=(); _CPK_PLAIN=()
  reg=$(( hh / 600 )); f=$(( hh % 600 ))
  for (( yy = 0; yy < H; yy++ )); do
    v=$(( 1000 - yy * 1000 / (H - 1) )); line="   "
    for (( xx = 0; xx < W; xx++ )); do
      s=$(( xx * 1000 / (W - 1) ))
      p=$(( v * (1000 - s) / 1000 )); q=$(( v * (1000 - s * f / 600) / 1000 )); t=$(( v * (1000 - s * (600 - f) / 600) / 1000 ))
      case $reg in 0) r=$v g=$t b=$p ;; 1) r=$q g=$v b=$p ;; 2) r=$p g=$v b=$t ;; 3) r=$p g=$q b=$v ;; 4) r=$t g=$p b=$v ;; *) r=$v g=$p b=$q ;; esac
      r=$(( (r * 255 + 500) / 1000 )); g=$(( (g * 255 + 500) / 1000 )); b=$(( (b * 255 + 500) / 1000 ))
      if (( tc )); then _CPK_CELL[i]="48;2;$r;$g;$b"; else _cx_sgr 48 "$r" "$g" "$b"; _CPK_CELL[i]="$_CX_SGR"; fi
      line+=$'\033['"${_CPK_CELL[i]}"$'m  '; i=$(( i + 1 ))
    done
    _CPK_PLAIN[yy]="$line"$'\033[0m'
  done
  _CPK_HCELL=()
  for (( xx = 0; xx < W; xx++ )); do
    _cx_hsv2rgb $(( xx * 3600 / W )) 1000 1000; _cx_sgr 48 "$_CX_R" "$_CX_G" "$_CX_B"; _CPK_HCELL[xx]="$_CX_SGR"
  done
}
# the row of squares with the marker in it: the colour of the marked square decides whether the marker is drawn dark or light
_cpk_marked_row() {   # ROW → _CPK_LINE
  local W=$_CPK_GW xx i=$(( $1 * _CPK_GW )) line="   " mr
  _cx_hsv2rgb "$_CPK_HUE" $(( _CPK_SELX * 1000 / (W - 1) )) $(( 1000 - $1 * 1000 / (_CPK_GH - 1) ))
  if (( (299 * _CX_R + 587 * _CX_G + 114 * _CX_B) / 1000 > 140 )); then _cx_sgr 38 0 0 0; else _cx_sgr 38 255 255 255; fi
  mr="$_CX_SGR"
  for (( xx = 0; xx < W; xx++ )); do
    if (( xx == _CPK_SELX )); then line+=$'\033['"${_CPK_CELL[i+xx]};${mr}"$'m[]'
    else line+=$'\033['"${_CPK_CELL[i+xx]}"$'m  '; fi
  done
  _CPK_LINE="$line"$'\033[0m'
}

# ── the rows of the screen (the engine calls this before every draw)
_cpk_build() {
  local yy xx line sx hx sw r1 txt cols=${_vp_cols_now:-80}
  _cpk_size; _cpk_cells; _cpk_color
  _CPK_SELX=$(( (_CPK_SAT * (_CPK_GW - 1) + 500) / 1000 )); _CPK_SELY=$(( ((1000 - _CPK_VAL) * (_CPK_GH - 1) + 500) / 1000 ))
  _st_reset
  (( _CPK_COMPACT )) || _st_add h "${_CPK_WHAT:-Pick a color}" 0 "" what
  txt="HEX #$_CPK_HEX   RGB $_CPK_R, $_CPK_G, $_CPK_B"
  (( cols >= 56 )) && txt+="   HSV $(( _CPK_HUE / 10 ))°, $(( _CPK_SAT / 10 ))%, $(( _CPK_VAL / 10 ))%"
  _st_add i "$txt" 0 "" ""
  if [ -n "$_CPK_WITH" ]; then
    _cx_contrast "$_CPK_HEX" "$_CPK_WITH"; _cx_ratio_text "$_CX_RATIO"
    if (( _CX_RATIO >= _CX_MIN )); then txt="Against the $_CPK_WITHNAME #$_CPK_WITH: $_CX_RT : 1  ✓ readable"
    else txt="Against the $_CPK_WITHNAME #$_CPK_WITH: $_CX_RT : 1  ✗ under 4.5 : 1, you will be asked first"; fi
    _st_add i "$txt" 0 "" ""
  fi
  (( _CPK_COMPACT )) || _st_add h "Saturation across, brightness down" 0 "" ""
  _CPK_GROW0=${#_st_lbl[@]}
  for (( yy = 0; yy < _CPK_GH; yy++ )); do
    if (( yy == _CPK_SELY )); then _cpk_marked_row "$yy"; line="$_CPK_LINE"; else line="${_CPK_PLAIN[yy]}"; fi
    _st_add g "$line" 0 "" "grid"
  done
  (( _CPK_COMPACT )) || _st_add h "Hue  ($([ "$_CPK_MODE" = hue ] && echo "the arrow keys turn it" || echo "PgUp / PgDn turn it"))" 0 "" ""
  _CPK_HROW=${#_st_lbl[@]}
  hx=$(( _CPK_HUE * _CPK_GW / 3600 )); (( hx > _CPK_GW - 1 )) && hx=$(( _CPK_GW - 1 ))
  line="   "
  for (( xx = 0; xx < _CPK_GW; xx++ )); do
    if (( xx == hx )); then line+=$'\033['"${_CPK_HCELL[xx]}"$';30;1m||'; else line+=$'\033['"${_CPK_HCELL[xx]}"$'m  '; fi
  done
  _st_add g "$line"$'\033[0m' 0 "" "hue"
  if (( ! _CPK_COMPACT )); then                                                  # the swatch (and, against another colour, a live sample of how it reads)
    _cx_sgr 48 "$_CPK_R" "$_CPK_G" "$_CPK_B"; sw=$'\033['"$_CX_SGR"$'m        \033[0m'
    line="   Selected  $sw  #$_CPK_HEX"
    if [ -n "$_CPK_WITH" ] && [ -n "$_CPK_ROLE" ] && (( cols >= 56 )); then
      _cx_parse "$_CPK_WITH"; r1="$_CX_R;$_CX_G;$_CX_B"
      if [ "$_CPK_ROLE" = bg ]; then _cx_sgr 48 "$_CPK_R" "$_CPK_G" "$_CPK_B"; txt="$_CX_SGR"; _cx_sgr 38 "$_CX_R" "$_CX_G" "$_CX_B"
      else _cx_sgr 48 "$_CX_R" "$_CX_G" "$_CX_B"; txt="$_CX_SGR"; _cx_sgr 38 "$_CPK_R" "$_CPK_G" "$_CPK_B"; fi
      line+=$'   \033['"$txt;$_CX_SGR"$'m  Sample text, as it will read  \033[0m'
    fi
    _st_add g "$line" 0 "" "swatch"
  fi
  _st_add a "Use this color" 0 "#$_CPK_HEX" use
}
_cpk_act() { case "${_st_tag[$1]}" in use) _cpk_use ;; esac; }
_cpk_use() { _cpk_color; _CPK_OUT="$_CPK_HEX"; _st_back=1; }

# ── the arrow keys (the engine's _ST_NAVFN): one square of the spectrum, or one step of the hue bar in hue mode
_cpk_step() {   # the value (0-1000) one square further (DIR = 1 | -1), on a grid of N squares; always lands ON a square
  local cell=$(( ($1 * ($3 - 1) + 500) / 1000 )) d=$2
  cell=$(( cell + d )); (( cell < 0 )) && cell=0; (( cell > $3 - 1 )) && cell=$(( $3 - 1 ))
  _CPK_NEW=$(( cell * 1000 / ($3 - 1) ))
}
_cpk_nav() {   # KEY
  local d=0
  case "$1" in
    pgup) _CPK_HUE=$(( (_CPK_HUE + 3600 / _CPK_GW) % 3600 )); return 0 ;;
    pgdn) _CPK_HUE=$(( (_CPK_HUE - 3600 / _CPK_GW + 3600) % 3600 )); return 0 ;;
    left|right|up|down) ;;
    *) return 1 ;;
  esac
  if [ "$_CPK_MODE" = hue ]; then
    case "$1" in left|down) d=-1 ;; *) d=1 ;; esac
    _CPK_HUE=$(( (_CPK_HUE + d * 3600 / _CPK_GW + 3600) % 3600 ))
    return 0
  fi
  case "$1" in
    left)  _cpk_step "$_CPK_SAT" -1 "$_CPK_GW"; _CPK_SAT=$_CPK_NEW ;;
    right) _cpk_step "$_CPK_SAT"  1 "$_CPK_GW"; _CPK_SAT=$_CPK_NEW ;;
    up)    _cpk_step $(( 1000 - _CPK_VAL )) -1 "$_CPK_GH"; _CPK_VAL=$(( 1000 - _CPK_NEW )) ;;
    down)  _cpk_step $(( 1000 - _CPK_VAL ))  1 "$_CPK_GH"; _CPK_VAL=$(( 1000 - _CPK_NEW )) ;;
  esac
  return 0
}

# ── a touch, a swipe or a drag (the engine's _ST_POINTFN).  ROW = the touched row of the screen; _MS_X = the column.  A drag that leaves the
# spectrum keeps steering the part it began on (its edge), as a slider does.
_cpk_point() {   # ACT ROW [DIR]
  local act="$1" row="$2" part="" col gr
  need=1
  if   (( row >= _CPK_GROW0 && row < _CPK_GROW0 + _CPK_GH )); then part=grid
  elif (( row == _CPK_HROW )); then part=hue; fi
  if [ "$act" = press ]; then _CPK_DRAG="$part"
  elif [ "$act" = drag ]; then part="$_CPK_DRAG"
  else _CPK_DRAG=""; fi                                                         # a wheel event is a one-off position (a phone's swipe)
  [ -n "$part" ] || return 0
  col=$(( (_MS_X - _CPK_X0) / 2 )); (( _MS_X < _CPK_X0 )) && col=0
  (( col > _CPK_GW - 1 )) && col=$(( _CPK_GW - 1 ))
  if [ "$part" = grid ]; then
    gr=$(( row - _CPK_GROW0 )); (( gr < 0 )) && gr=0; (( gr > _CPK_GH - 1 )) && gr=$(( _CPK_GH - 1 ))
    _CPK_SAT=$(( col * 1000 / (_CPK_GW - 1) )); _CPK_VAL=$(( 1000 - gr * 1000 / (_CPK_GH - 1) ))
  else
    _CPK_HUE=$(( col * 3600 / _CPK_GW )); (( _CPK_HUE > 3599 )) && _CPK_HUE=3599
  fi
  return 0
}

# ── the typed commands (the engine's cmd_fn).  Enter on an empty line uses the colour (the highlight sits on no row, so Enter is free for it).
_cpk_cmd() {   # TYPED
  local w="$1" arg="" a b c
  case "$w" in
    --cc)
      echo "hue|The arrow keys turn the hue|10"
      echo "pick|The arrow keys move on the spectrum|10"
      echo "hex|Type a hex color  (hex 1e1e2e)|10"
      echo "rgb|Type red, green, blue  (rgb 30,30,46)|10"
      echo "copy|Copy #RRGGBB to the clipboard|10"
      return 1 ;;
    "") _cpk_use; return 0 ;;
    hue)  _CPK_MODE=hue;  _st_msg="The arrow keys now turn the hue  (pick = back to the spectrum)"; return 0 ;;
    pick) _CPK_MODE=pick; _st_msg="The arrow keys now move on the spectrum"; return 0 ;;
    hex|hex\ *|rgb|rgb\ *)
      arg="${w#* }"; [ "$arg" = "$w" ] && arg=""
      if [ -z "$arg" ]; then
        _cpk_color; local _ST_LIVE=1                                            # the block is still on screen: _st_ask wipes it, asks, and puts the keys back
        if [ "${w%% *}" = hex ]; then _st_ask "Hex color (e.g. 1e1e2e)" "#$_CPK_HEX" || return 0
        else _st_ask "Red, green, blue (e.g. 30,30,46)" "$_CPK_R,$_CPK_G,$_CPK_B" || return 0; fi
        arg="$_st_in"
      fi
      if [ "${w%% *}" = hex ]; then
        if _cx_parse "$arg"; then _cpk_set_rgb "$_CX_R" "$_CX_G" "$_CX_B"; _st_msg="Color set to #$_CX_HEX"
        else _st_msg="🔴 Needs 3 or 6 hex digits, like 1e1e2e"; fi
      else
        read -r a b c _ <<< "${arg//[,;]/ }"
        if [[ "$a" =~ ^[0-9]+$ && "$b" =~ ^[0-9]+$ && "$c" =~ ^[0-9]+$ ]] && (( 10#$a <= 255 && 10#$b <= 255 && 10#$c <= 255 )); then
          _cpk_set_rgb $(( 10#$a )) $(( 10#$b )) $(( 10#$c )); _cx_hex_of $(( 10#$a )) $(( 10#$b )) $(( 10#$c )); _st_msg="Color set to #$_CX_HEX"
        else _st_msg="🔴 Needs three numbers from 0 to 255, like 30,30,46"; fi
      fi
      return 0 ;;
    copy)
      _cpk_color
      if printf '%s' "#$_CPK_HEX" | bashbasicsbyvk_copy >/dev/null 2>&1; then _st_msg="Copied #$_CPK_HEX"; else _st_msg="Clipboard unavailable: #$_CPK_HEX"; fi
      return 0 ;;
  esac
  return 1
}

# ── the helper itself
_bvk_color_pick() {
  local _cp_var="$1" _cp_rc=1 _cp_live=0 _cp_init=""; shift
  _CPK_WHAT="Pick a color"; _CPK_WITH=""; _CPK_WITHNAME="other color"; _CPK_ROLE=""; _CPK_OUT=""; _CPK_MODE=pick; _CPK_KEY=""; _CPK_DRAG=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -t) _CPK_WHAT="$2"; shift 2 ;;
      -i) _cp_init="$2"; shift 2 ;;
      -w) _cx_parse "$2" && _CPK_WITH="$_CX_HEX"; shift 2 ;;
      -n) _CPK_WITHNAME="$2"; shift 2 ;;
      -r) _CPK_ROLE="$2"; shift 2 ;;
      *)  shift ;;
    esac
  done
  if _cx_parse "$_cp_init"; then _cpk_set_rgb "$_CX_R" "$_CX_G" "$_CX_B"; else _cx_parse 3B82F6; _cpk_set_rgb "$_CX_R" "$_CX_G" "$_CX_B"; fi
  printf -v "$_cp_var" '%s' ""
  if ! declare -F _st_run >/dev/null 2>&1 || [ ! -t 0 ] || [ ! -t 1 ]; then       # no screen to draw on: ask for the hex like Settings always did
    local _cp_in
    while _bvk_read _cp_in "  $_CPK_WHAT: hex color (e.g. 1e1e2e)  (u = back): "; do
      case "${_cp_in,,}" in u|"") return 1 ;; esac
      if _cx_parse "$_cp_in"; then printf -v "$_cp_var" '%s' "$_CX_HEX"; return 0; fi
      echo "  Needs 3 or 6 hex digits"
    done
    return 1
  fi
  # a Settings row that is switched in place still has its block on screen: take it down first, exactly as _st_ask does
  if [ "${_ST_LIVE:-0}" = 1 ]; then _cp_live=1; _st_wipe; _st_tty_cooked; fi
  local _st_icon="🎨" _st_crumb="${_st_crumb-Settings}"
  _st_run "Pick a color" _cpk_build _cpk_act "" _cpk_cmd "" _cpk_nav _cpk_point
  (( _cp_live )) && _st_tty_raw
  if [ -n "$_CPK_OUT" ]; then printf -v "$_cp_var" '%s' "$_CPK_OUT"; _cp_rc=0; fi
  return $_cp_rc
}

# ── the door for programs that are not the app: ONE reader of the arguments for bashbasicsbyvk_colorpicker (and its .py) and for a python tool the
#   app runs (_inf_q_colorpicker).  The picker itself is _bvk_color_pick above; nothing is drawn or parsed anywhere else.
#   _cpk_door_args [-t WHAT] [-i HEX] [-w HEX] [-n NAME] [-r bg|text] [-f WHO]   → _CPK_DA (the arguments _bvk_color_pick takes) · rc 64 = wrong: _CPK_DOOR_ERR
#       -f   who is asking, shown in the title (a program's name): "Pick a color for WHO"; with -t:  "WHAT  (WHO)"
#   _cpk_door_run  (the same arguments)  → rc 0 = chosen: _CPK_DOOR_OUT = #RRGGBB (upper case) · rc 2 = nothing chosen (u, q, Ctrl-D) · rc 64 = wrong arguments
#   A colour the caller gives (-i / -w) must be 3 or 6 hex digits, with or without #: a wrong one is refused here, never replaced by a blue.
declare -g _CPK_DOOR_OUT="" _CPK_DOOR_ERR=""
declare -ga _CPK_DA=()
_cpk_door_args() {
  local _d_t="" _d_i="" _d_w="" _d_n="" _d_r="" _d_f=""
  _CPK_DOOR_ERR=""; _CPK_DA=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -t) _d_t="${2-}"; shift $(( $# >= 2 ? 2 : 1 )) ;;
      -i) _d_i="${2-}"; shift $(( $# >= 2 ? 2 : 1 )) ;;
      -w) _d_w="${2-}"; shift $(( $# >= 2 ? 2 : 1 )) ;;
      -n) _d_n="${2-}"; shift $(( $# >= 2 ? 2 : 1 )) ;;
      -r) _d_r="${2-}"; shift $(( $# >= 2 ? 2 : 1 )) ;;
      -f) _d_f="${2-}"; shift $(( $# >= 2 ? 2 : 1 )) ;;
      *) _CPK_DOOR_ERR="not understood: '$1'  (use -t WHAT · -i HEX · -w HEX · -n NAME · -r bg|text · -f WHO)"; return 64 ;;
    esac
  done
  if [ -n "$_d_i" ]; then _cx_parse "$_d_i" || { _CPK_DOOR_ERR="-i '$_d_i' is not a color (3 or 6 hex digits, like 1e1e2e)"; return 64; }; _d_i="$_CX_HEX"; fi
  if [ -n "$_d_w" ]; then _cx_parse "$_d_w" || { _CPK_DOOR_ERR="-w '$_d_w' is not a color (3 or 6 hex digits, like ffffff)"; return 64; }; _d_w="$_CX_HEX"; fi
  case "$_d_r" in
    ""|bg|text) ;;
    *) _CPK_DOOR_ERR="-r '$_d_r': use bg or text"; return 64 ;;
  esac
  [ -z "$_d_r" ] || [ -n "$_d_w" ] || { _CPK_DOOR_ERR="-r needs -w (the color this one is read against)"; return 64; }
  [ -z "$_d_n" ] || [ -n "$_d_w" ] || { _CPK_DOOR_ERR="-n needs -w (the color it names)"; return 64; }
  if   [ -n "$_d_f" ] && [ -n "$_d_t" ]; then _d_t="$_d_t  ($_d_f)"
  elif [ -n "$_d_f" ];                   then _d_t="Pick a color for $_d_f"
  elif [ -z "$_d_t" ];                   then _d_t="Pick a color"; fi
  _CPK_DA=(-t "$_d_t")
  [ -z "$_d_i" ] || _CPK_DA+=(-i "$_d_i")
  [ -z "$_d_w" ] || _CPK_DA+=(-w "$_d_w")
  [ -z "$_d_n" ] || _CPK_DA+=(-n "$_d_n")
  [ -z "$_d_r" ] || _CPK_DA+=(-r "$_d_r")
  return 0
}
_cpk_door_run() {
  local _d_c=""
  _CPK_DOOR_OUT=""
  _cpk_door_args "$@" || return 64
  local _st_crumb=""                                                             # not a Settings screen: no "Settings ›" in front of the title
  _bvk_color_pick _d_c "${_CPK_DA[@]}" || return 2
  _CPK_DOOR_OUT="#$_d_c"
  return 0
}
