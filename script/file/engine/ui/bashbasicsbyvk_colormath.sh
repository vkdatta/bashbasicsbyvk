# bashbasicsbyvk_colormath.sh — colour maths and the readability rule (4.5 : 1), in plain bash integers: no forks (a fork is ~20 ms on a phone)
#
#   The rule      text on a background must reach 4.5 : 1 (WCAG AA, normal text).  Below that the screen is hard or impossible to read.
#                 An automatic correction aims higher (7 : 1, AAA); where the background is so mid-toned that no colour can reach 7 : 1
#                 it takes the best that exists (black or white: never below 4.58 : 1).
#   Who uses it   colors.sh (the guard of Settings > Colors, the dim text colour) and colorpick.sh (the picker's live contrast row).
#
#   Units         R G B 0-255 · hue H 0-3599 (tenths of a degree) · S V 0-1000 (tenths of a percent) · luminance 0-1000000 ·
#                 a RATIO is x1000  (4500 = 4.5 : 1).  Every function SETS _CX_* variables and returns 0 (1 = bad input); none prints.
#
#     _cx_parse HEX            _CX_R _CX_G _CX_B _CX_HEX (6 digits, upper case; "#" and 3-digit codes accepted)
#     _cx_hex_of R G B         _CX_HEX
#     _cx_lum R G B            _CX_L          relative luminance (WCAG, sRGB)
#     _cx_ratio L1 L2          _CX_RATIO      contrast of two luminances (either order)
#     _cx_contrast HEX HEX     _CX_RATIO
#     _cx_ratio_text RATIO     _CX_RT         "4.6" (cut, never rounded up: 4.49 never reads as 4.5)
#     _cx_hsv2rgb H S V        _CX_R _CX_G _CX_B          _cx_rgb2hsv R G B   _CX_H _CX_S _CX_V
#     _cx_fix BASE KEEP MIN    _CX_FIXED _CX_FIXED_RATIO  the colour closest to KEEP that reads on BASE at MIN or better
#     _cx_truecolor            rc 0 when the terminal paints 24-bit colour (else the 256-colour cube is used)
#     _cx_sgr 38|48 R G B      _CX_SGR ("38;2;R;G;B" or "38;5;N") and _CX_AR _CX_AG _CX_AB = the colour the terminal really shows
#     _cx_dim BG FG            _CX_SGR        the colour of "dim" text: FG blended towards BG, never below 4.5 : 1 on BG

declare -ga _CX_LIN=(
  0 304 607 911 1214 1518 1821 2125
  2428 2732 3035 3347 3677 4025 4391 4777
  5182 5605 6049 6512 6995 7499 8023 8568
  9134 9721 10330 10960 11612 12286 12983 13702
  14444 15209 15996 16807 17642 18500 19382 20289
  21219 22174 23153 24158 25187 26241 27321 28426
  29557 30713 31896 33105 34340 35601 36889 38204
  39546 40915 42311 43735 45186 46665 48172 49707
  51269 52861 54480 56128 57805 59511 61246 63010
  64803 66626 68478 70360 72272 74214 76185 78187
  80220 82283 84376 86500 88656 90842 93059 95307
  97587 99899 102242 104616 107023 109462 111932 114435
  116971 119538 122139 124772 127438 130136 132868 135633
  138432 141263 144128 147027 149960 152926 155926 158961
  162029 165132 168269 171441 174647 177888 181164 184475
  187821 191202 194618 198069 201556 205079 208637 212231
  215861 219526 223228 226966 230740 234551 238398 242281
  246201 250158 254152 258183 262251 266356 270498 274677
  278894 283149 287441 291771 296138 300544 304987 309469
  313989 318547 323143 327778 332452 337164 341914 346704
  351533 356400 361307 366253 371238 376262 381326 386429
  391572 396755 401978 407240 412543 417885 423268 428690
  434154 439657 445201 450786 456411 462077 467784 473531
  479320 485150 491021 496933 502886 508881 514918 520996
  527115 533276 539479 545724 552011 558340 564712 571125
  577580 584078 590619 597202 603827 610496 617207 623960
  630757 637597 644480 651406 658375 665387 672443 679542
  686685 693872 701102 708376 715694 723055 730461 737910
  745404 752942 760525 768151 775822 783538 791298 799103
  806952 814847 822786 830770 838799 846873 854993 863157
  871367 879622 887923 896269 904661 913099 921582 930111
  938686 947307 955973 964686 973445 982251 991102 1000000
)
_CX_MIN=4500          # the least a person may end up with (4.5 : 1)
_CX_GOOD=7000         # what an automatic correction aims for (7 : 1)
_CX_TC=""             # 1 = 24-bit colour, 0 = 256 colours (decided once, _cx_truecolor)

_cx_parse() {
  local h="${1#\#}"; h="${h^^}"
  [[ "$h" =~ ^[0-9A-F]{3}$ ]] && h="${h:0:1}${h:0:1}${h:1:1}${h:1:1}${h:2:1}${h:2:1}"
  [[ "$h" =~ ^[0-9A-F]{6}$ ]] || return 1
  _CX_R=$(( 16#${h:0:2} )); _CX_G=$(( 16#${h:2:2} )); _CX_B=$(( 16#${h:4:2} )); _CX_HEX="$h"
  return 0
}
_cx_hex_of() { printf -v _CX_HEX '%02X%02X%02X' "$1" "$2" "$3"; }

_cx_lum() { _CX_L=$(( (2126 * _CX_LIN[$1] + 7152 * _CX_LIN[$2] + 722 * _CX_LIN[$3]) / 10000 )); }
_cx_ratio() {
  local hi=$1 lo=$2 t
  (( hi < lo )) && { t=$hi; hi=$lo; lo=$t; }
  _CX_RATIO=$(( (hi + 50000) * 1000 / (lo + 50000) ))
}
_cx_contrast() {
  local l1
  _cx_parse "$1" || return 1; _cx_lum "$_CX_R" "$_CX_G" "$_CX_B"; l1=$_CX_L
  _cx_parse "$2" || return 1; _cx_lum "$_CX_R" "$_CX_G" "$_CX_B"
  _cx_ratio "$l1" "$_CX_L"
}
_cx_ratio_text() { printf -v _CX_RT '%d.%d' $(( $1 / 1000 )) $(( ($1 % 1000) / 100 )); }

_cx_hsv2rgb() {   # H S V
  local h=$(( ($1 % 3600 + 3600) % 3600 )) s=$2 v=$3 reg f p q t r g b
  reg=$(( h / 600 )); f=$(( h % 600 ))
  p=$(( v * (1000 - s) / 1000 ))
  q=$(( v * (1000 - s * f / 600) / 1000 ))
  t=$(( v * (1000 - s * (600 - f) / 600) / 1000 ))
  case $reg in
    0) r=$v g=$t b=$p ;;
    1) r=$q g=$v b=$p ;;
    2) r=$p g=$v b=$t ;;
    3) r=$p g=$q b=$v ;;
    4) r=$t g=$p b=$v ;;
    *) r=$v g=$p b=$q ;;
  esac
  _CX_R=$(( (r * 255 + 500) / 1000 )); _CX_G=$(( (g * 255 + 500) / 1000 )); _CX_B=$(( (b * 255 + 500) / 1000 ))
}
_cx_rgb2hsv() {   # R G B
  local r=$1 g=$2 b=$3 mx mn d h
  mx=$r; (( g > mx )) && mx=$g; (( b > mx )) && mx=$b
  mn=$r; (( g < mn )) && mn=$g; (( b < mn )) && mn=$b
  d=$(( mx - mn ))
  _CX_V=$(( (mx * 1000 + 127) / 255 ))
  if (( mx == 0 )); then _CX_S=0; else _CX_S=$(( (d * 1000 + mx / 2) / mx )); fi
  if   (( d == 0 )); then h=0
  elif (( mx == r )); then h=$(( 600 * (g - b) / d ))
  elif (( mx == g )); then h=$(( 1200 + 600 * (b - r) / d ))
  else                     h=$(( 2400 + 600 * (r - g) / d )); fi
  _CX_H=$(( (h % 3600 + 3600) % 3600 ))
}

# The colour nearest to KEEP (same hue as far as it goes) that reads on BASE at MIN : 1 or better.  KEEP is walked towards black or white,
# whichever reads better on BASE, two percent at a time; the first step that passes wins, KEEP itself when it already does.
# When even the pure black / white falls short of MIN (a mid-toned BASE cannot reach 7 : 1), that best one is taken: it is the most that exists.
_cx_fix() {   # BASE KEEP MIN
  local bl kr kg kb tr tg tb t r g b lw lb
  _cx_parse "$1" || return 1; _cx_lum "$_CX_R" "$_CX_G" "$_CX_B"; bl=$_CX_L
  _cx_parse "$2" || return 1; kr=$_CX_R; kg=$_CX_G; kb=$_CX_B
  _cx_ratio 1000000 "$bl"; lw=$_CX_RATIO              # white on BASE
  _cx_ratio 0 "$bl";       lb=$_CX_RATIO              # black on BASE
  if (( lw >= lb )); then tr=255 tg=255 tb=255; else tr=0 tg=0 tb=0; fi
  for (( t = 0; t <= 100; t += 2 )); do
    r=$(( kr + (tr - kr) * t / 100 )); g=$(( kg + (tg - kg) * t / 100 )); b=$(( kb + (tb - kb) * t / 100 ))
    _cx_lum "$r" "$g" "$b"; _cx_ratio "$_CX_L" "$bl"
    (( _CX_RATIO >= $3 )) && break
  done
  (( t > 100 )) && { r=$tr; g=$tg; b=$tb; _cx_lum "$r" "$g" "$b"; _cx_ratio "$_CX_L" "$bl"; }
  _cx_hex_of "$r" "$g" "$b"; _CX_FIXED="$_CX_HEX"; _CX_FIXED_RATIO=$_CX_RATIO
  return 0
}

# ── what the terminal can paint
_cx_truecolor() {
  if [ -z "$_CX_TC" ]; then
    case "${VK_TRUECOLOR:-}" in
      1) _CX_TC=1 ;;
      0) _CX_TC=0 ;;
      *) case "${COLORTERM:-}:${TERM:-}" in
           truecolor:*|24bit:*|*:*-direct|*:*truecolor*) _CX_TC=1 ;;
           *) if [ -n "${TERMUX_VERSION:-}" ]; then _CX_TC=1; else _CX_TC=0; fi ;;
         esac ;;
    esac
  fi
  (( _CX_TC == 1 ))
}
_cx_q256() {   # R G B -> _CX_Q (palette number) and _CX_AR _CX_AG _CX_AB (what that palette entry looks like)
  local r=$1 g=$2 b=$3 ri gi bi cr cg cb av gx gl dc dg
  ri=$(( r < 48 ? 0 : r < 115 ? 1 : (r - 35) / 40 )); gi=$(( g < 48 ? 0 : g < 115 ? 1 : (g - 35) / 40 )); bi=$(( b < 48 ? 0 : b < 115 ? 1 : (b - 35) / 40 ))
  cr=$(( ri == 0 ? 0 : 55 + 40 * ri )); cg=$(( gi == 0 ? 0 : 55 + 40 * gi )); cb=$(( bi == 0 ? 0 : 55 + 40 * bi ))
  av=$(( (r + g + b) / 3 )); gx=$(( (av - 3) / 10 )); (( gx < 0 )) && gx=0; (( gx > 23 )) && gx=23; gl=$(( 8 + 10 * gx ))
  dc=$(( (r - cr) * (r - cr) + (g - cg) * (g - cg) + (b - cb) * (b - cb) ))
  dg=$(( (r - gl) * (r - gl) + (g - gl) * (g - gl) + (b - gl) * (b - gl) ))
  if (( dg < dc )); then _CX_Q=$(( 232 + gx )); _CX_AR=$gl; _CX_AG=$gl; _CX_AB=$gl
  else _CX_Q=$(( 16 + 36 * ri + 6 * gi + bi )); _CX_AR=$cr; _CX_AG=$cg; _CX_AB=$cb; fi
}
_cx_sgr() {   # 38 (text) | 48 (background)  R G B
  if _cx_truecolor; then _CX_SGR="$1;2;$2;$3;$4"; _CX_AR=$2; _CX_AG=$3; _CX_AB=$4
  else _cx_q256 "$2" "$3" "$4"; _CX_SGR="$1;5;$_CX_Q"; fi
}

# The colour of "dim" text (descriptions, suggestions, headings).  The terminal's own "faint" mode (ESC[2m) halves the text colour by a rule
# nobody can read from here, and on a green or a grey text it is below 4.5 : 1.  So the colour is worked out instead: FG moves from half way
# to BG (what faint usually shows) up to FG itself, in steps of five percent, and the first one that reads at 4.5 : 1 on BG is the dim colour.
# In a 256-colour terminal every candidate is first snapped to the palette entry the terminal will really show, and THAT is measured.
_cx_dim() {   # BG FG
  local br bg bb fr fg fb bl a r g b
  _cx_parse "$1" || return 1; br=$_CX_R; bg=$_CX_G; bb=$_CX_B; _cx_lum "$br" "$bg" "$bb"; bl=$_CX_L
  _cx_parse "$2" || return 1; fr=$_CX_R; fg=$_CX_G; fb=$_CX_B
  for (( a = 50; a <= 100; a += 5 )); do
    r=$(( br + (fr - br) * a / 100 )); g=$(( bg + (fg - bg) * a / 100 )); b=$(( bb + (fb - bb) * a / 100 ))
    _cx_sgr 38 "$r" "$g" "$b"
    _cx_lum "$_CX_AR" "$_CX_AG" "$_CX_AB"; _cx_ratio "$_CX_L" "$bl"
    (( _CX_RATIO >= _CX_MIN )) && return 0
  done
  return 0          # not even the text colour itself reads (an old, unreadable pair): the last try IS the text colour, the best there is
}
