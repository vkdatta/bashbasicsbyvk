#!/usr/bin/env bash
declare -F _lt_b >/dev/null 2>&1 || { _lt_b(){ :; }; _lt_e(){ :; }; _lt_enter(){ :; }; _lt_ready(){ :; }; _lt_mark(){ :; }; }   # loadtime hooks: no-ops when the recorder is not loaded
#  SMART MENU  —  universal interactive-menu highlighter
#
#  Retrofits arrow-key navigation, background highlighting and
#  PgUp/PgDn/Home/End onto EVERY menu in the project without
#  touching a single menu function, present or future.
#
#  How it works
#  ------------
#  Shell functions take precedence over builtins, so this file
#  shims three builtins:
#
#    echo / printf  record whatever they emit into a small ring
#                   buffer, then emit it unchanged.
#    read           when called as `read -p "..." var` on a tty,
#                   it looks back at the ring buffer. If the
#                   lines just printed look like a numbered menu
#                   it erases them, re-renders them through the
#                   viewport engine (highlight + scrolling), and
#                   returns the chosen option. Otherwise it hands
#                   straight over to the real builtin.
#
#  So any function that prints "1) ...\n2) ..." and then calls
#  read -p gets the full treatment for free. Nothing to register,
#  no per-menu wiring, and new menus are picked up automatically.
#
#  Disable at any time with:  export VK_SMART_MENUS=0

# THE minimum number of rows the viewport takes over (rules, highlight, scrolling).  ONE row is a list too (owner's rule).
# Everything that prints its own rules when the viewport does NOT take a list over (_mc_options, _mc_keyed, _pick_rule_open) reads this same
# constant, so a list is drawn by exactly one party.  tests/static/t_rows.py fails when a literal count appears next to _mc_managed.
declare -g _VP_TAKEOVER_MIN=1
# ...for NUMBERED rows.  A LETTERED line is a key hint (the footer is made of them: "u) Back", "c) Confirm   x) Remove"), so a lettered list needs two
# rows (_mc_keyed reads this one); with a minimum of 1 an empty list or a text prompt would take its own footer for a one-row menu.
declare -g _VP_TAKEOVER_MIN_KEYED=2

_sm_enabled=true
[ "${VK_SMART_MENUS:-1}" = "0" ] && _sm_enabled=false
# _sm_on is the single hot-path flag: 1 only when capture is both
# enabled and not suspended. Kept as a plain int so the shims can
# test it and the tty in one [[ ]] compound.
_sm_on=1
$_sm_enabled || _sm_on=0
_sm_sync_on() {
  if $_sm_enabled && ! $_sm_active; then _sm_on=1; else _sm_on=0; fi
}

declare -ga _sm_lines=()
_sm_partial=""
_sm_max=400
_sm_keep=250
_sm_active=false          # re-entrancy guard
_sm_result=""
_sm_tok=""

_sm_reset() { _sm_lines=(); _sm_partial=""; _BVK_STREAM_ROLLED=0; }

# capture
_sm_record() {
  # Callers have already established that output is reaching a tty
  # and that capture is enabled; see the shims below.
  local rest="$1"

  # a screen clear invalidates everything above it
  case "$rest" in
    *$'\033'"[2J"*) _sm_reset; _BVK_SCR_RAW=""; _BVK_SCR_EXTRA=""; rest="${rest##*$'\033'\[2J}" ;;
  esac
  # print: plain output after the last drawn frame (capped, so a huge listing cannot grow it forever)
  if (( ${#_BVK_SCR_EXTRA} < 60000 )); then _BVK_SCR_EXTRA+="$rest"; fi

  while [[ "$rest" == *$'\n'* ]]; do
    _sm_partial+="${rest%%$'\n'*}"
    _sm_lines+=("$_sm_partial")
    _sm_partial=""
    rest="${rest#*$'\n'}"
  done
  _sm_partial+="$rest"

  if [ "${#_sm_lines[@]}" -gt "$_sm_max" ]; then
    _sm_lines=("${_sm_lines[@]: -$_sm_keep}")
  fi
  return 0
}

echo() {
  # Fast path: if nothing is going to the screen there is nothing
  # worth capturing, so hand straight to the builtin. This keeps
  # bulk output (item listings, subshells, redirects) at native cost.
  [[ ${_CM_MUTE:-0} == 1 && -t 1 ]] && return 0      # a cancelled flow says nothing more
  [[ ${_SL_WANT:-0} == 1 && -t 1 ]] && _sl_pulse     # smartload: a loading bar on screen is wiped before text appears
  [[ $_sm_on == 1 && -t 1 ]] || { builtin echo "$@"; return $?; }
  local __n=0 __e=0 __s
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -n)      __n=1; shift ;;
      -e)      __e=1; shift ;;
      -E)      __e=0; shift ;;
      -ne|-en) __n=1; __e=1; shift ;;
      *) break ;;
    esac
  done
  __s="$*"
  [ "$__e" -eq 1 ] && builtin printf -v __s '%b' "$__s"
  [ "$__n" -eq 1 ] || __s+=$'\n'
  builtin printf '%s' "$__s"
  _sm_record "$__s"
  return 0
}

printf() {
  if [ "$1" = "-v" ]; then builtin printf "$@"; return $?; fi
  [[ ${_CM_MUTE:-0} == 1 && -t 1 ]] && return 0      # a cancelled flow says nothing more
  [[ ${_SL_WANT:-0} == 1 && -t 1 ]] && _sl_pulse     # smartload (see echo)
  if [[ $_sm_on != 1 || ! -t 1 ]]; then
    builtin printf "$@"
    return $?
  fi
  local __s __rc
  builtin printf -v __s "$@"
  __rc=$?
  builtin printf '%s' "$__s"
  _sm_record "$__s"
  return $__rc
}

clear() {
  [[ ${_SL_WANT:-0} == 1 ]] && _sl_pulse
  command clear "$@"
  local __rc=$?
  _sm_reset
  return $__rc
}

# menu detection
# An option line is "  1) Label", "3. Label" or "cd) Label".
# Non-numeric tokens must use ')' so prose like "Note. blah"
# is not mistaken for a menu entry.
_sm_is_option() {
  local plain
  if declare -F _vp_strip_ansi >/dev/null 2>&1; then
    _vp_strip_ansi "$1"; plain="$_vp_plain"
  else
    plain="$1"
  fi
  if [[ "$plain" =~ ^[[:space:]]{0,4}([0-9]+)[\).][[:space:]] ]]; then
    _sm_tok="${BASH_REMATCH[1]}"; return 0
  fi
  if [[ "$plain" =~ ^[[:space:]]{0,4}([A-Za-z0-9_-]{1,4})\)[[:space:]] ]]; then
    _sm_tok="${BASH_REMATCH[1]}"; return 0
  fi
  return 1
}

# A FOOTER line is several "key) Label" cells on one line ("c) Confirm   x) Remove   u) Back   q) Quit").  One lettered option
# per line is a row; a line of cells is never a row.  Only used to tell the footer of a ONE-row list from its rows.
_sm_is_footer_line() {
  local plain
  if declare -F _vp_strip_ansi >/dev/null 2>&1; then _vp_strip_ansi "$1"; plain="$_vp_plain"; else plain="$1"; fi
  [[ "$plain" =~ ^[[:space:]]{0,4}[A-Za-z0-9_-]{1,4}\)[[:space:]].*[[:space:]]{2,}[A-Za-z0-9_-]{1,4}\)[[:space:]] ]]
}

_sm_plain_len() {
  if declare -F _vp_strip_ansi >/dev/null 2>&1; then
    _vp_strip_ansi "$1"; _sm_len=${#_vp_plain}
  else
    _sm_len=${#1}
  fi
}

# Display width of a line in terminal cells (emoji / CJK count 2, variation
# selectors and joiners 0).  Fast path: pure ASCII is just its length.
_sm_cells() { _vp_cells "$1"; _sm_w=$_vp_w; }   # width logic lives ONLY in the viewport

# physical rows a logical line occupies at the CURRENT terminal width.
# (_vp_cols is only refreshed by the viewport geometry, i.e. AFTER the erase
#  count is made, so it can be stale/default 80 — read the live size instead.)
# A line of exactly `cols` cells still occupies ONE row (deferred wrap).
_sm_phys_rows() {
  _vp_usable; local cols=$(( _vp_usable_w + _vp_width_margin ))   # live physical width
  _sm_cells "$1"
  if (( _sm_w <= 0 )); then _sm_rows_of=1
  else _sm_rows_of=$(( (_sm_w + cols - 1) / cols )); fi
}

# Fills _sm_hdr / _sm_rows_text / _sm_rows_token / _sm_ftr / _sm_erase
_sm_detect() {
  local n=${#_sm_lines[@]} i limit last=-1 first gap=0
  (( n == 0 )) && return 1
  limit=$(( n - 60 )); (( limit < 0 )) && limit=0

  for ((i=n-1; i>=limit; i--)); do
    if _sm_is_option "${_sm_lines[$i]}"; then last=$i; break; fi
  done
  (( last < 0 )) && return 1

  first=$last
  for ((i=last-1; i>=limit; i--)); do
    if _sm_is_option "${_sm_lines[$i]}"; then
      first=$i; gap=0
    else
      gap=$(( gap + 1 ))
      (( gap > 2 )) && break
    fi
  done

  _sm_rows_text=(); _sm_rows_token=(); _sm_hdr=(); _sm_ftr=()
  local -a blk_text=() blk_tok=()
  for ((i=first; i<=last; i++)); do
    if _sm_is_option "${_sm_lines[$i]}"; then
      blk_text+=("${_sm_lines[$i]}")
      blk_tok+=("$_sm_tok")
    else
      blk_text+=("${_sm_lines[$i]}")
      blk_tok+=("")
    fi
  done

  # A menu is either numeric (1,2,3…) or lettered (a,b,q…). Real
  # menus mix the two only as "numbered data rows + lettered action
  # row" (e.g. a buffer list with r/x/q at the bottom). Decide the
  # dominant kind; if numeric dominates, any trailing lettered
  # options are actions and belong in the footer, not the row set.
  local numc=0 altc=0 t
  for t in "${blk_tok[@]}"; do
    [ -z "$t" ] && continue
    if [[ "$t" =~ ^[0-9]+$ ]]; then numc=$(( numc + 1 )); else altc=$(( altc + 1 )); fi
  done

  # ONE numbered row + a footer line of cells ("1) askclaude" / "c) Confirm   x) Remove   u) Back ...") is a one-row list with a
  # footer, not a two-row menu: without this the footer was drawn INSIDE the body (the cells are cut off into the footer below).
  local _ftr_only=0 _fi
  if (( numc == 1 && altc >= 1 )); then
    _ftr_only=1
    for ((_fi=0; _fi<${#blk_tok[@]}; _fi++)); do
      t="${blk_tok[$_fi]}"
      [ -z "$t" ] || [[ "$t" =~ ^[0-9]+$ ]] && continue
      _sm_is_footer_line "${blk_text[$_fi]}" || { _ftr_only=0; break; }
    done
  fi

  local cut=${#blk_tok[@]}   # index (exclusive) where rows end
  if (( (numc >= 2 && numc >= altc) || _ftr_only )); then
    # walk back over any trailing lettered/blank lines
    local j
    for ((j=${#blk_tok[@]}-1; j>=0; j--)); do
      t="${blk_tok[$j]}"
      if [ -z "$t" ]; then cut=$j; continue; fi
      if [[ "$t" =~ ^[0-9]+$ ]]; then break; fi
      cut=$j                      # a lettered action → push into footer
    done
  fi

  # A footer is never rows, whatever the menu kind (numbered, lettered, one row or many): in the trailing run of lettered / blank lines the footer
  # starts at the first blank row or the first line of key cells (the chrome puts a linebreak above every footer).  This is what keeps
  # "u) Back" (ONE cell) and "u) Up   q) Quit ..." (cells) out of the body of a one-row list and of a lettered (_mc_keyed) list.
  local _fk _fs=$cut
  for ((_fk=cut-1; _fk>=0; _fk--)); do
    t="${blk_tok[$_fk]}"
    [[ "$t" =~ ^[0-9]+$ ]] && break
    _fs=$_fk
  done
  for ((_fk=_fs; _fk<cut; _fk++)); do
    _sm_plain_len "${blk_text[$_fk]}"
    if (( _sm_len == 0 )) || _sm_is_footer_line "${blk_text[$_fk]}"; then cut=$_fk; break; fi
  done

  # trailing blanks just before the cut are spacing, not rows
  while (( cut > 0 )); do
    _sm_plain_len "${blk_text[$((cut-1))]}"
    [ "$_sm_len" -eq 0 ] || break
    cut=$(( cut - 1 ))
  done

  for ((i=0; i<cut; i++)); do
    _sm_rows_text+=("${blk_text[$i]}")
    _sm_rows_token+=("${blk_tok[$i]}")
  done
  # Recompute where the rows actually end in the original buffer.
  # Everything from here to end-of-buffer is picked up by the footer
  # loop below, so trailing lettered actions land in the footer once.
  last=$(( first + cut - 1 ))

  # at least _VP_TAKEOVER_MIN numbered rows (one row is a list: it gets its rules and its highlight) or _VP_TAKEOVER_MIN_KEYED lettered ones
  local real=0 realnum=0
  for i in "${_sm_rows_token[@]}"; do
    [ -n "$i" ] || continue
    real=$(( real + 1 )); [[ "$i" =~ ^[0-9]+$ ]] && realnum=$(( realnum + 1 ))
  done
  (( realnum < _VP_TAKEOVER_MIN && real < _VP_TAKEOVER_MIN_KEYED )) && return 1

  # the options must still be adjacent to the prompt; if a pile of
  # other output came after them, this read is not that menu's read
  # (blank lines are layout, not "other output": only non-blank lines count)
  local _after=0
  for ((i=last+1; i<n; i++)); do
    _sm_plain_len "${_sm_lines[$i]}"
    [ "$_sm_len" -gt 0 ] && _after=$(( _after + 1 ))
  done
  (( _after > 3 )) && return 1

  # title lines immediately above the first option (max 6, stop at 2nd blank)
  local h_start=$first blanks=0
  for ((i=first-1; i>=limit && i>=first-6; i--)); do
    _sm_plain_len "${_sm_lines[$i]}"
    if [ "$_sm_len" -eq 0 ]; then
      blanks=$(( blanks + 1 ))
      (( blanks > 1 )) && break
    fi
    h_start=$i
  done
  for ((i=h_start; i<first; i++)); do _sm_hdr+=("${_sm_lines[$i]}"); done
  for ((i=last+1; i<n; i++)); do _sm_ftr+=("${_sm_lines[$i]}"); done

  # how many physical rows to erase before re-rendering
  declare -F _vp_probe_size >/dev/null 2>&1 && _vp_probe_size
  _sm_erase=0
  for i in "${_sm_hdr[@]}" "${_sm_rows_text[@]}" "${_sm_ftr[@]}"; do
    _sm_phys_rows "$i"
    _sm_erase=$(( _sm_erase + _sm_rows_of ))
  done
  return 0
}

# viewport hooks
_sm_count()   { _vp_n=${#_sm_rows_text[@]}; }
declare -gA _VP_NUMBERED
_VP_NUMBERED[_sm_rowtext]=1; _VP_NUMBERED[_sm_rowtext_multi]=1      # their text is the printed row, gutter included
_sm_rowtext() { _vp_line="${_sm_rows_text[$(($1-1))]}"; }

# In multi/command mode a row can be in two independent states:
# selected (in _msel_set) and/or under the cursor (_hl_index). We
# show selection with reverse video (via _vp_hl_fn) and the cursor
# with a leading marker baked into the row text, so both are visible
# at once without needing a second highlight channel in the engine.
_sm_rowtext_multi() {
  local i="$1" base="${_sm_rows_text[$((i-1))]}" mark="  "
  [ "$i" -eq "${_hl_index:-0}" ] && _sm_row_selectable "$i" && mark="▶ "
  if [ -n "${_msel_set[$i]:-}" ]; then      # a pick-many options menu: the checkbox shows the selection
    local _p=') [ ] ' _r=') [x] '; base="${base/"$_p"/$_r}"
  fi
  _vp_line="${mark}${base}"
}
_sm_header_fn() { local l; for l in "${_sm_hdr[@]}"; do builtin echo "$l"; done; return 0; }
_sm_footer_fn() {
  local l
  for l in "${_sm_ftr[@]}"; do builtin echo "$l"; done
  case "$_sm_mode" in
    multi)   builtin echo "  ↑↓ move · Space select · type 1,3-5 · Enter confirm" ;;
    command) builtin echo "  ↑↓ move · Space add to list · type e.g. c-1,3 · Enter run" ;;
  esac
  return 0
}

# selection mode
# A menu can want one of three input styles, inferred from its
# prompt text so no menu code has to declare anything:
#
#   single   pick one option            (default)
#   multi    pick several: 1,3 or 2-4   (delete/rename philosophy)
#   command  a letter/word prefix plus a selection, e.g. c-1-4,
#            m--2,5 — the free-text head is preserved verbatim and
#            only the trailing number list drives the highlight
#
# _sm_mode is set by _sm_classify_mode from _sm_prompt (+ footer
# hints picked up in detection). Override per-call if ever needed
# by exporting VK_MENU_MODE before the read.
_sm_mode="single"

# does the prompt or nearby help text invite a multi/range pick?
# We must NOT trip on a plain choice label like "[1-9]" or "[0-2]",
# which denotes the valid single-choice span, not a range example.
_sm_looks_multi() {
  local hay="$1"
  # blank out any "[...]" range label before pattern-matching
  local scrubbed="${hay//\[+([0-9])-+([0-9])\]/}"
  # (the extglob form above only works with extglob; do it safely)
  scrubbed="$hay"
  while [[ "$scrubbed" =~ \[[0-9]+-[0-9]+\] ]]; do
    scrubbed="${scrubbed/${BASH_REMATCH[0]}/}"
  done
  case "$scrubbed" in
    *[Nn]umber\(s\)*|*[Nn]umbers*|*separated\ by*|*comma*|*ranges*) return 0 ;;
    *[Oo]rder:*) return 0 ;;
    *[0-9],[0-9]*) return 0 ;;               # a literal "1,3" example
    *[0-9]-[0-9]*) return 0 ;;               # a literal "2-4" example (label already scrubbed)
  esac
  return 1
}

# Does the surrounding menu advertise a command-prefix grammar?
# Two shapes are recognised:
#   dashed  — c-1,3 / m--2-4  (staging staging)
#   bare    — w1-5 / w1,3     (transfer "prefix w to select")
# We look at help text for either a literal "letter-digit" example
# or an explicit "prefix <x>" tip, and remember which letters are
# valid command prefixes so the splitter can strip exactly those.
_sm_cmd_letters=""

_sm_looks_command() {
  _sm_cmd_letters=""
  local l ch
  # regexes live in variables: quoting inside [[ =~ ]] is fragile
  local re_dash="(^|[[:space:]'\"(·/|])([A-Za-z]{1,2})-{1,2}([0-9]|N)"
  local re_pfx="[Pp]refix[[:space:]]+['\"]?([A-Za-z])['\"]?([[:space:]]|\$)"
  # Only the FOOTER (where menus print their hints) is read. The header and the option rows carry
  # user data (file names, folder names): "File selected: IMG-2026.jpg" is not a command grammar.
  for l in "${_sm_ftr[@]}"; do
    # dashed grammar as a standalone word of 1-2 letters: c-1,3   m--2-4   c-N
    if [[ "$l" =~ $re_dash ]]; then
      ch="${BASH_REMATCH[2]}"
      [[ "$_sm_cmd_letters" == *"$ch"* ]] || _sm_cmd_letters+="$ch"
    fi
    # bare grammar advertised as:  use prefix 'w'  /  prefix w
    if [[ "$l" =~ $re_pfx ]]; then
      ch="${BASH_REMATCH[1]}"
      [[ "$_sm_cmd_letters" == *"$ch"* ]] || _sm_cmd_letters+="$ch"
    fi
  done
  [ -n "$_sm_cmd_letters" ]
}

_sm_classify_mode() {
  if [ -n "${VK_MENU_MODE:-}" ]; then _sm_mode="$VK_MENU_MODE"; return; fi
  local hint="$_sm_prompt ${_sm_ftr[*]}"
  if _sm_looks_command; then
    _sm_mode="command"
  elif _sm_looks_multi "$hint"; then
    _sm_mode="multi"
  else
    _sm_mode="single"
  fi
}

# ── multi-select highlight set
# _msel_set maps 1-based row -> 1 for every row the current buffer
# selects. Built by parsing the numeric part of the buffer through
# the same grammar delete/rename uses.
declare -gA _msel_set=()

# Strip a command prefix off the buffer, leaving just the selection
# list. Handles both  c-1,3 / m--2-4  (dashed) and  w1-5  (bare, when
# 'w' was advertised as a prefix). Sets _sm_cmd_prefix, _sm_sel_body.
_sm_split_command() {
  local b="$1"
  _sm_cmd_prefix=""; _sm_sel_body="$b"
  # dashed form first: one or more letters then one/two dashes
  if [[ "$b" =~ ^([A-Za-z][A-Za-z0-9]*-{1,2})([0-9]|a($|-[0-9])).*$|^([A-Za-z][A-Za-z0-9]*-{1,2})$ ]]; then
    [[ "$b" =~ ^([A-Za-z][A-Za-z0-9]*-{1,2})(.*)$ ]]
    _sm_cmd_prefix="${BASH_REMATCH[1]}"
    _sm_sel_body="${BASH_REMATCH[2]}"
    return
  fi
  # bare form: a single advertised command letter immediately
  # followed by a digit, e.g. w1-5  (only strip letters we know are
  # command prefixes, so a stray leading digit is never touched)
  if [ -n "$_sm_cmd_letters" ] && [[ "$b" =~ ^([A-Za-z])([0-9].*)$ ]]; then
    local lead="${BASH_REMATCH[1]}"
    if [[ "$_sm_cmd_letters" == *"$lead"* ]]; then
      _sm_cmd_prefix="$lead"
      _sm_sel_body="${BASH_REMATCH[2]}"
    fi
  fi
}

# expand "1,3-5" -> set bits, clamped to row count. Pure bash, no
# subshell, so it is cheap to call on every keystroke.
_sm_compute_msel() {
  _msel_set=()
  local body="$1" n=${#_sm_rows_text[@]} part a z i
  local IFS=','
  local -a parts
  if [[ "$body" == a ]]; then                    # s-a: every selectable row
    for ((i=1; i<=n; i++)); do _sm_row_selectable "$i" && _msel_set[$i]=1; done
    return 0
  elif [[ "$body" =~ ^a-([0-9][0-9,-]*)$ ]]; then  # s-a-1,2: every selectable row except those
    for i in $(_sp_parse_all_except "${BASH_REMATCH[1]}" "$n"); do _sm_row_selectable "$i" && _msel_set[$i]=1; done
    return 0
  fi
  read -ra parts <<< "$body"
  for part in "${parts[@]}"; do
    part="${part// /}"
    [ -z "$part" ] && continue
    if [[ "$part" =~ ^([0-9]+)-([0-9]+)$ ]]; then
      a=$((10#${BASH_REMATCH[1]})); z=$((10#${BASH_REMATCH[2]}))
      (( a > z )) && { i=$a; a=$z; z=$i; }
      for ((i=a; i<=z; i++)); do
        (( i>=1 && i<=n )) && _msel_set[$i]=1
      done
    elif [[ "$part" =~ ^[0-9]+$ ]]; then
      i=$((10#$part))
      (( i>=1 && i<=n )) && _msel_set[$i]=1
    fi
  done
}

_sm_is_hl_multi() { [ -n "${_msel_set[$1]+x}" ]; }

_sm_input_fn() {
  _BVK_SCR_PROMPT="${_sm_prompt##*$'\n'}"
  _bvk_draw_input "$_sm_prompt" "$_buf" "$_pos"
}

# rows that are only spacing are not selectable
_sm_row_selectable() { [ -n "${_sm_rows_token[$(($1-1))]}" ]; }

_sm_next_selectable() {
  local i="$1" dir="$2" n=${#_sm_rows_text[@]} guard=0
  while (( guard++ < n )); do
    (( i < 1 )) && i=$n
    (( i > n )) && i=1
    _sm_row_selectable "$i" && { builtin echo "$i"; return 0; }
    i=$(( i + dir ))
  done
  builtin echo "$1"
}

# map the typed buffer onto the row whose token matches, so a
# menu numbered 0..2 highlights correctly (single-select mode)
# A picker that takes s-N (_MC_PICK_SEL, set by _pick_suggest) keeps the single-pick look and keys, and only adds the live highlight of an
# s- selection: s-3 · s-a · s-a-1,2 · s-2-4 highlight their rows as they are typed, exactly as on the main list (_msel_set, _sm_is_hl_pick).
_sm_is_hl_pick() { [ "$1" -eq "${_hl_index:-0}" ] || [ -n "${_msel_set[$1]+x}" ]; }
_sm_pick_sync() {
  local -A _old=(); local k
  for k in "${!_msel_set[@]}"; do _old[$k]=1; done
  _msel_set=()
  [[ "$_buf" =~ ^s-{1,2}(.+)$ ]] && _sm_compute_msel "${BASH_REMATCH[1]}"
  for k in "${!_old[@]}";      do [ -z "${_msel_set[$k]+x}" ] && _vp_repaint_row "$k"; done
  for k in "${!_msel_set[@]}"; do [ -z "${_old[$k]+x}" ]      && _vp_repaint_row "$k"; done
  (( ${#_msel_set[@]} > 0 ))
}
_sm_sync_from_buf() {
  if [ "${_MC_PICK_SEL:-0}" = 1 ] && _sm_pick_sync; then _hl_typed_clear; return 0; fi    # an s- selection: its rows are lit, no single row is
  [ -z "$_buf" ] && { _hl_typed_clear; return 0; }     # typed text erased: drop the highlight that typing put there
  local i n=${#_sm_rows_token[@]} old="${_hl_index:-0}"
  (( ${#_buf} > ${_CM_LIVE_MAX:-56} )) && { _hl_typed_clear; return 0; }   # longer than any token/command: no live lookup (Enter is the fallback)
  for ((i=0; i<n; i++)); do
    if [ "${_sm_rows_token[$i]}" = "$_buf" ]; then
      if [ "$(( i + 1 ))" -ne "$old" ]; then
        _hl_index=$(( i + 1 ))
        _vp_goto "$old" "$_hl_index"
      fi
      _HL_TYPED=$(( i + 1 ))
      return 0
    fi
  done
  _hl_typed_clear                                        # no row has that token (any more)
  return 0
}

# the index of the digit-run the cursor currently sits in — used to
# scroll the window to whichever number is being edited, exactly as
# the delete/rename prompt does
_sm_cursor_number() {
  local s=$_pos e=$_pos
  while [ "$s" -gt 0 ] && [[ "${_buf:s-1:1}" =~ [0-9] ]]; do s=$((s-1)); done
  while [ "$e" -lt "${#_buf}" ] && [[ "${_buf:e:1}" =~ [0-9] ]]; do e=$((e+1)); done
  [ "$s" -eq "$e" ] && return 1
  builtin echo "$(( 10#${_buf:s:e-s} ))"
}

# multi/command mode: rebuild the selection set, repaint only what
# changed, and scroll to the number under the cursor
_sm_sync_multi() {
  local -A _old=()
  local k body target
  for k in "${!_msel_set[@]}"; do _old[$k]=1; done

  if [ "$_sm_mode" = "command" ]; then
    _sm_split_command "$_buf"; body="$_sm_sel_body"
  else
    body="$_buf"
  fi
  _sm_compute_msel "$body"

  target=$(_sm_cursor_number)
  if [ -n "$target" ] && _vp_ensure_visible "$target"; then
    _vp_rerender
    return 0
  fi

  local -A _chg=()
  for k in "${!_old[@]}";      do [ -z "${_msel_set[$k]+x}" ] && _chg[$k]=1; done
  for k in "${!_msel_set[@]}"; do [ -z "${_old[$k]+x}"      ] && _chg[$k]=1; done
  for k in "${!_chg[@]}"; do _vp_repaint_row "$k"; done

  _sm_input_fn
  return 0
}

# unified dispatch: single vs multi/command
_sm_after_edit() {
  if [ "$_sm_mode" = "single" ]; then
    _sm_input_fn
    _sm_sync_from_buf
  else
    _sm_sync_multi
  fi
}

_sm_set_index() {
  local old="${_hl_index:-0}" new="$1"
  _hl_index="$new"
  _buf="${_sm_rows_token[$((new-1))]}"
  _pos=${#_buf}
  if [ "$new" -eq "$old" ]; then _sm_input_fn; else _vp_goto "$old" "$new"; fi
}

# In multi/command mode the arrows do not replace the buffer — they
# just move a "cursor row" and toggling is done with space/enter.
# _sm_cursor_row tracks that highlighted-but-not-yet-selected row.
_sm_move_cursor() {
  local old="${_hl_index:-0}" new="$1"
  _hl_index="$new"
  # the caret lives in the row text, so both rows must be re-rendered
  unset "_vp_rowcache[$old]" "_vp_rowcache[$new]"
  if _vp_ensure_visible "$new"; then
    _vp_rerender
  else
    _vp_repaint_row "$old"
    _vp_repaint_row "$new"
    _sm_input_fn
  fi
}

# toggle the cursor row into/out of the typed buffer, keeping the
# buffer human-readable (sorted, de-duped, ranges collapsed)
_sm_toggle_cursor() {
  local row="${_hl_index:-0}"
  (( row < 1 )) && return 0
  local body
  if [ "$_sm_mode" = "command" ]; then
    _sm_split_command "$_buf"; body="$_sm_sel_body"
  else
    _sm_cmd_prefix=""; body="$_buf"
  fi
  _sm_compute_msel "$body"
  if [ -n "${_msel_set[$row]+x}" ]; then
    unset '_msel_set[$row]'
  else
    _msel_set[$row]=1
  fi
  _buf="${_sm_cmd_prefix}$(_sm_render_set)"
  _pos=${#_buf}
  _sm_sync_multi
}

# render the current _msel_set back to a compact "1-3,7" string
# _sm_render_set: compresses _msel_set keys into a compact range string, e.g. "1,3-5,7".
# Python heredoc replaces:
#   - one printf|sort-n pipeline  (2 subprocess spawns)
#   - one $(_sm_range …) subshell per contiguous-range boundary (N more spawns)
# All sorting and range compression now runs in a single Python process.
# Estimated speedup: 3-5x over the bash original.
# Requires: python3 on PATH (standard on any modern Linux/macOS).
_sm_render_set() {
  local -a keys=()
  local k
  for k in "${!_msel_set[@]}"; do keys+=("$k"); done
  (( ${#keys[@]} == 0 )) && { builtin echo ""; return; }
  python3 - "${keys[@]}" <<'PYEOF'
import sys
keys = sorted(int(k) for k in sys.argv[1:])
parts = []
start = prev = keys[0]
for v in keys[1:]:
    if v == prev + 1:
        prev = v
    else:
        parts.append(str(start) if start == prev else f"{start}-{prev}")
        start = prev = v
parts.append(str(start) if start == prev else f"{start}-{prev}")
print(','.join(parts))
PYEOF
}
# _sm_range kept for external compatibility; no longer called by _sm_render_set.
_sm_range() { if [ "$1" = "$2" ]; then builtin echo "$1"; else builtin echo "$1-$2"; fi; }

# mouse / touch (see bashbasicsbyvk_mouse.sh)
# click a row: single menu = select it (its token is typed), double click = and Enter.  multi / command menu = move the cursor row
# there and toggle it like Space; double click = make sure it is in, and Enter.  ▲ / ▼ / wheel scroll.   returns 2 = accept now.
_sm_click() {      # called by _bvk_edit_run for a press that is not on the typed text (_MS_KIND / _MS_ITEM are set)
  local rc=0 it
  case "$_MS_KIND" in
    item)
      it="$_MS_ITEM"
      _sm_row_selectable "$it" || { _sm_input_fn; return 0; }
      _bvk_mouse_dbl "s:$it" && rc=2
      if [ "$_sm_mode" = single ]; then
        _sm_set_index "$it"
      else
        _sm_move_cursor "$it"
        if (( rc == 2 )); then
          [ -n "${_msel_set[$it]+x}" ] || _sm_toggle_cursor          # a double click never switches an item OFF
        else _sm_toggle_cursor; fi
      fi
      return $rc ;;
    pgup) _BVK_LAST_ITEM=""; _bvk_mouse_scroll $(( - _vp_page )) ;;
    pgdn) _BVK_LAST_ITEM=""; _bvk_mouse_scroll "$_vp_page" ;;
    *)
      _BVK_LAST_ITEM="" ;;                                       # (a footer key is the engine's: _bvk_edit_footer)
  esac
  _sm_input_fn
  return $rc
}
# at the first / last row, or with the touch outside the block, the wheel goes back to the terminal (see _bvk_mouse_pass)
_sm_wheel() {   # $1 = -1 up · 1 down
  if [ "$_sm_mode" = single ]; then
    _bvk_blk_park
    _bvk_mouse_wheel_outside && return 0
    local n=${#_sm_rows_text[@]} h=${_hl_index:-0} before=${_hl_index:-0}
    h=$(( h + $1 * _BVK_WHEEL_STEP )); (( h < 1 )) && h=1; (( h > n )) && h=$n
    h=$(_sm_next_selectable "$h" "$1"); _sm_set_index "$h"
    [ "${_hl_index:-0}" = "$before" ] && _bvk_mouse_pass
  else
    _bvk_mouse_wheel_window "$1"; _sm_input_fn
  fi
}

# the interactive loop
# cc types a command into this menu's prompt
_sm_type_key() {
  local key="$1"
  _is_ctrl_char "$key" && return 0
  _te_insert _buf _pos "$key"; _sm_after_edit
}
_sm_type_text() { _buf="$1"; _pos=${#_buf}; _sm_after_edit; }
# a paste: ONE insert, ONE redraw

_sm_start() { _lt_ready smart; [ -n "${_CC_PREFILL:-}" ] && _cc_replay _sm_type_key _sm_type_text; return 0; }
_sm_tick()  { if _vp_check_resize; then _vp_cache_reset; _vp_redraw_in_place; _vp_poll_active; fi; return 0; }
_sm_wheel_hook() { _sm_wheel "$([ "$1" = up ] && echo -1 || echo 1)"; }
# arrows: a multi / command menu moves a cursor row (they do NOT overwrite the buffer); a single menu moves the selection
_sm_nav() {
  local n="$_SM_N" mv=_sm_set_index
  $_SM_MULTI && mv=_sm_move_cursor
  case "$1" in
    up)   $mv "$(_sm_next_selectable $(( ${_hl_index:-1} <= 1 ? n : _hl_index - 1 )) -1)" ;;
    down) $mv "$(_sm_next_selectable $(( ${_hl_index:-0} >= n ? 1 : _hl_index + 1 )) 1)" ;;
    pgup) $mv "$(_sm_next_selectable $(( ${_hl_index:-1} - ${_vp_page_step:-10} < 1 ? 1 : _hl_index - _vp_page_step )) 1)" ;;
    pgdn) $mv "$(_sm_next_selectable $(( ${_hl_index:-0} + ${_vp_page_step:-10} > n ? n : _hl_index + _vp_page_step )) -1)" ;;
    home) $mv "$(_sm_next_selectable 1 1)" ;;
    end)  $mv "$(_sm_next_selectable "$n" -1)" ;;
  esac
  return 0
}
# the bytes the editing keys did not take: Space (toggles the cursor row in a multi menu), Ctrl-A / Ctrl-E on an empty line
_sm_byte() {
  local n="$_SM_N" __i
  case "$1" in
    ' ') $_SM_MULTI || return 2; _sm_toggle_cursor; return 0 ;;
    $'\x01')   # first item (single) / select-all rows (multi); with text Ctrl-A selects all of it (bashbasicsbyvk_textedit.sh)
      if $_SM_MULTI; then
        _msel_set=()
        for ((__i=1; __i<=n; __i++)); do _sm_row_selectable "$__i" && _msel_set[$__i]=1; done
        _sm_cmd_prefix=""
        [ "$_sm_mode" = "command" ] && { _sm_split_command "$_buf"; }
        _buf="${_sm_cmd_prefix}$(_sm_render_set)"; _pos=${#_buf}
        _sm_sync_multi
      else _sm_set_index "$(_sm_next_selectable 1 1)"; fi
      return 0 ;;
    $'\x05') $_SM_MULTI || _sm_set_index "$(_sm_next_selectable "$n" -1)"; return 0 ;;
  esac
  return 2
}

_sm_run() {
  local key _rc n
  _buf=""; _pos=0; _hl_index=0
  _can_nav=true
  _vp_mode="generic"
  _vp_count_fn=_sm_count
  _vp_rowtext_fn=_sm_rowtext
  _vp_header_fn=_sm_header_fn
  _vp_footer_fn=_sm_footer_fn
  _vp_input_fn=_sm_input_fn
  _vp_start=1
  _vp_cache_reset

  _sm_classify_mode
  local multi=false
  [ "$_sm_mode" != "single" ] && multi=true
  if $multi; then
    _vp_hl_fn=_sm_is_hl_multi
    _vp_rowtext_fn=_sm_rowtext_multi
    _msel_set=()
  else
    _vp_hl_fn=_vp_is_hl_single
    [ "${_MC_PICK_SEL:-0}" = 1 ] && { _vp_hl_fn=_sm_is_hl_pick; _msel_set=(); }
    _vp_rowtext_fn=_sm_rowtext
  fi

  # wipe the already-printed copy of the menu, then draw our own
  local up="$_sm_erase" rows
  rows=$(_term_rows)
  (( up > rows - 1 )) && up=$(( rows - 1 ))
  if (( up > 0 )); then
    builtin printf '\r\033[%dA\033[J' "$up"
  else
    builtin printf '\r\033[J'
  fi

  # a list the Transfer picker has just rolled in itself is only swapped for the viewport's copy (pop); any other menu is drawn by the viewport and rolls (carpet)
  (( ${_BVK_STREAM_ROLLED:-0} )) && _vp_force_pop=1
  _BVK_STREAM_ROLLED=0
  _vp_render_fresh
  _vp_force_pop=0
  _sm_count
  n="$_vp_n"

  # multi/command modes show a moving cursor row from the start, so
  # Space has something to toggle immediately and the first row is
  # visibly highlighted the moment the menu appears
  if $multi && [ "$n" -ge 1 ]; then
    _hl_index="$(_sm_next_selectable 1 1)"
    _vp_repaint_row "$_hl_index"
    _sm_input_fn
  fi

  _SM_N="$n"; _SM_MULTI=$multi
  local $_BVK_ED_HOOKS
  local _ED_BUF=_buf _ED_POS=_pos _ED_MODE=list _ED_REDRAW=_sm_input_fn _ED_EDITED=_sm_after_edit
  local _ED_START=_sm_start _ED_TICK=_sm_tick _ED_CLICK=_sm_click _ED_WHEEL=_sm_wheel_hook _ED_FTR_HIT=_bvk_mouse_ftr_hit _ED_NAV=_sm_nav _ED_NAVPARK=1 _ED_BYTE=_sm_byte _ED_STTY="${_orig_stty:-}"
  _bvk_edit_run
  _bvk_blk_leave
  if [ "${_vp_hint_row:-0}" = 1 ] && [ -n "${_hint_cur:-}" ]; then _hint_cur=""; _bvk_hint_leave; fi
  builtin echo

  if $multi; then
    # buffer already carries the full selection (with any command
    # prefix). If the user toggled nothing and typed nothing, fall
    # back to the cursor row so a bare Enter still picks something.
    if [ -n "$_buf" ]; then
      _sm_result="$_buf"
    elif [ "${_hl_index:-0}" -ge 1 ]; then
      _sm_result="${_hl_index}"
    else
      _sm_result=""
    fi
  else
    if [ -n "$_buf" ]; then
      _sm_result="$_buf"
    elif [ "${_hl_index:-0}" -ge 1 ]; then
      _sm_result="${_sm_rows_token[$((_hl_index-1))]}"
    else
      _sm_result=""
    fi
  fi
  # the loading bar's label: the name of the row that was picked (a number or a bare Enter would only say "Working")
  local __sl_l="" __sl_i
  if [ -n "${_SL_ON:-}" ] && ! $multi; then
    for (( __sl_i=0; __sl_i < ${#_sm_rows_token[@]}; __sl_i++ )); do
      [ -n "$_sm_result" ] && [ "${_sm_rows_token[$__sl_i]}" = "$_sm_result" ] && { __sl_l="${_sm_rows_text[$__sl_i]}"; break; }
    done
  fi
  _lt_enter "$_sm_result" "$__sl_l"
  return 0
}

# the read shim
# Plain-text prompt (no menu on screen): handed to the command layer's line editor so the
# live hint row and the command / @-escape rules apply to every prompt in the app.
# $1 = ok(1|0)  $2 = prompt  $3 = initial text  $4 = variable  $5 = tab-complete(1|0)  then the original read args
_cm_read_fallback() {
  local __cmf_ok="$1" __cmf_p="$2" __cmf_i="$3" __cmf_v="$4" __cmf_c="$5" __cmf_rc __cmf_lab="" __cmf_a
  shift 5
  for __cmf_a in "$@"; do [[ "$__cmf_a" == -[!-]* && "$__cmf_a" == *s* ]] && { __cmf_lab="Working"; break; }; done   # read -s (also a bare -s, -rs, -sp ...): what is typed is a secret, the loading bar must not print it
  _lt_ready text
  if [ "$__cmf_ok" = 1 ] && [ -t 0 ] && [ -t 1 ] && [ "${VK_CMD_EDITOR:-1}" != 0 ] \
     && declare -F _cm_text_read >/dev/null 2>&1; then
    _cm_text_read "$__cmf_p" "$__cmf_i" "$__cmf_v" "$__cmf_c"; __cmf_rc=$?
    if [ "$__cmf_rc" -ne 99 ]; then
      builtin printf -v "$__cmf_v" '%s' "$_CM_RESULT"
      _lt_enter "$_CM_RESULT" "" "$__cmf_lab"
      return "$__cmf_rc"
    fi
  fi
  IFS="${_SMR_IFS-$IFS}" builtin read "$@"; __cmf_rc=$?      # the CALLER's IFS (read shim: IFS= read keeps the spaces), not the shim's
  _lt_enter "${!__cmf_v:-}" "" "$__cmf_lab"
  return "$__cmf_rc"
}

# _bvk_noemoji VAR — drop emoji from the text in VAR (the "read -p" prompt line has none: a wrong width table or a terminal
# that disagrees about an emoji's width puts the caret in the wrong cell, and emoji-free text can not disagree).
# Arrows, dashes, dots and other one-cell symbols stay. Only text with a non-ASCII character is looked at.
_bvk_noemoji() {
  local -n __ne_ref="$1"
  [[ "$__ne_ref" == *[![:ascii:]]* ]] || return 0
  local __ne_in="$__ne_ref" __ne_out="" __ne_c __ne_n __ne_drop=0 __ne_i
  for ((__ne_i=0; __ne_i<${#__ne_in}; __ne_i++)); do
    __ne_c="${__ne_in:__ne_i:1}"
    printf -v __ne_n '%d' "'$__ne_c" 2>/dev/null || __ne_n=0
    if (( (__ne_n>=0x231a && __ne_n<=0x23ff) || __ne_n==0x24c2 || (__ne_n>=0x25aa && __ne_n<=0x25fe) || (__ne_n>=0x2600 && __ne_n<=0x27bf) \
       || __ne_n==0x2934 || __ne_n==0x2935 || (__ne_n>=0x2b05 && __ne_n<=0x2b55) || __ne_n==0x3030 || __ne_n==0x303d \
       || __ne_n==0xfe0f || __ne_n==0x200d || __ne_n>=0x1f000 )); then __ne_drop=1; continue; fi
    if (( __ne_drop )) && [ "$__ne_c" = " " ]; then continue; fi       # the spaces that followed the emoji go with it
    [ "$__ne_c" != " " ] && __ne_drop=0
    __ne_out+="$__ne_c"
  done
  __ne_ref="$__ne_out"
}

# _bvk_read — THE typed-line prompt: every place that waits for the person to TYPE calls this, never `read` itself
#   _bvk_read VAR "Prompt: " [-i INITIAL] [-I] [-s] [-1]
#     VAR        the variable that gets the answer (no emoji in the prompt: rule 6; _bvk_noemoji strips them as a net)
#     -i TEXT    the line starts with TEXT (the person edits it)
#     -I         keep leading / trailing spaces of the answer (the old `IFS= read`)
#     -s         a SECRET (a key, a token): nothing is echoed, so there is nothing to select or tap; the only prompt that skips the editor
#     -1         ONE key, no Enter ("Press any key ...")
#   Returns exactly what `read` returned (0 a line · 1 u / back, EOF · 3 a cancelled flow), so a caller's `|| return N` is unchanged.
#   Everything below goes through the `read` shim and from there to ONE editor (_cm_line_edit, textedit.sh): selection, Shift / Ctrl keys, cut / copy /
#   paste, undo, the highlight / cursor fixes, the command layer.  A change to how a typed line behaves is made THERE, once, and every prompt gets it.
#   `tests/pty/slow/input/prompt_template/read_lint.sh` fails on a bare `read` anywhere else (AGENTS.md rule 16).
_bvk_read() {
  local __br_v="$1" __br_p="$2"; shift 2
  local -a __br_f=(-r); local __br_ifs=0 __br_e=1 _CE_MULTI=0          # _CE_MULTI: read by the line editor: 1 = the answer keeps its line breaks
  local __br_nc=0
  shopt -q nocasematch && { __br_nc=1; shopt -u nocasematch; }         # the xui loops run handlers with nocasematch: -i and -I are DIFFERENT options here (-I matched -i and looped forever)
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -i) __br_f+=(-i "${2-}"); shift 2 || shift ;;
      -I) __br_ifs=1; shift ;;
      -m) _CE_MULTI=1; shift ;;                     # a multi-line answer (a commit message): the default is ONE line, a pasted line break becomes a space
      -s) __br_f+=(-s); __br_e=0; shift ;;          # a secret / one key: the plain silent read (nothing is drawn, so nothing to edit)
      -1) __br_f+=(-s -n1); __br_e=0; shift ;;
      *)  shift ;;
    esac
  done
  (( __br_nc )) && shopt -s nocasematch
  (( __br_e )) && __br_f+=(-e)
  if (( __br_ifs )); then IFS= read "${__br_f[@]}" -p "$__br_p" "$__br_v"; else read "${__br_f[@]}" -p "$__br_p" "$__br_v"; fi   # bvk-read-ok: the body of _bvk_read itself: the ONE place -p is passed, into the read shim and on to the editor
}

read() {
  # a flow that is being cancelled (blocked command / "back"): every prompt answers at once
  if [ "${_CM_ABORT:-0}" = 1 ] && [ -t 0 ] && declare -F _cm_abort_swallow >/dev/null 2>&1 && _cm_abort_swallow; then
    local __a __v=""
    for __a in "$@"; do [[ "$__a" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] && __v="$__a"; done
    builtin printf -v "${__v:-REPLY}" '%s' ""
    return 1
  fi

  # smartload: the terminal is about to be read, so the wait is over (before anything is drawn)
  [[ ${_SL_WANT:-0} == 1 && -t 0 ]] && _sl_ready

  # fast path: anything without -p is never a menu prompt
  case "$*" in
    *-p*) ;;
    *) builtin read "$@"; return $? ;;
  esac

  # `IFS= read -p ...` (_bvk_read -I) calls THIS function, so IFS is empty for everything below: every unquoted split (the width tables, `local $_BVK_ED_HOOKS` ...)
  # broke ("16#: invalid integer constant").  The body runs with the default IFS; the caller's IFS goes only to the builtin read of the fallback (_SMR_IFS).
  local _SMR_IFS="$IFS" IFS=$' \t\n'

  # locals here also snapshot the outer values, which makes
  # nested menus (a submenu opened from a menu) re-entrant
  local _sm_prompt="" _sm_var="" _sm_ok=1 _sm_rc=0 _cm_ok=1 _cm_init="" _cm_edit=0
  local _buf _pos _hl_index _can_nav _esc _kname
  local _vp_mode _vp_start _vp_end _vp_n _vp_page _vp_R _vp_gv
  local _vp_count_fn _vp_rowtext_fn _vp_header_fn _vp_footer_fn
  local _vp_hl_fn _vp_input_fn _blk_h _vp_erase
  local -a _sm_hdr=() _sm_ftr=() _sm_rows_text=() _sm_rows_token=()
  local _sm_erase=0 _sm_len=0 _sm_rows_of=0
  local _sm_mode="single" _sm_cmd_prefix="" _sm_sel_body="" _sm_cmd_letters=""
  local -A _msel_set=()

  local -a __smr_a=("$@")
  local __smr_i __smr_c __smr_f __smr_rest __smr_n=${#__smr_a[@]}
  for ((__smr_i=0; __smr_i<__smr_n; __smr_i++)); do
    __smr_f="${__smr_a[$__smr_i]}"
    case "$__smr_f" in
      --) ;;
      -*)
        __smr_rest="${__smr_f#-}"
        while [ -n "$__smr_rest" ]; do
          __smr_c="${__smr_rest:0:1}"; __smr_rest="${__smr_rest:1}"
          case "$__smr_c" in
            r) ;;
            e) _cm_edit=1 ;;     # -e only matters for the builtin fallback (readline arrows)
            p)
              if [ -n "$__smr_rest" ]; then _sm_prompt="$__smr_rest"; __smr_rest=""
              else __smr_i=$(( __smr_i + 1 )); _sm_prompt="${__smr_a[$__smr_i]}"; fi
              ;;
            i)   # initial text: still a plain text prompt, but never a menu
              _sm_ok=0
              if [ -n "$__smr_rest" ]; then _cm_init="$__smr_rest"; __smr_rest=""
              else __smr_i=$(( __smr_i + 1 )); _cm_init="${__smr_a[$__smr_i]}"; fi
              ;;
            *) _sm_ok=0; _cm_ok=0; __smr_rest="" ;;    # -s -a -d -n -t -u ...
          esac
        done
        ;;
      *) [ -z "$_sm_var" ] && _sm_var="$__smr_f" ;;
    esac
  done
  [ -z "$_sm_var" ] && _sm_var="REPLY"
  _bvk_noemoji _sm_prompt          # no emoji on the line the caret sits on (see _bvk_noemoji)

  # workflows (bashbasicsbyvk_wf.sh): answer this question, or note what the person answers.  Secrets (-s) are neither.
  local _WF_WATCH=0 _WF_MENU=0
  if [ -n "${BVK_WF_DIR:-}" ] && declare -F _wf_prompt >/dev/null 2>&1 && [[ "$_sm_var" != _wf_* ]]; then
    case " $* " in
      *" -s -n1 "*) _wf_mode && [ "$_WF_M" = play ] && { _sm_reset; return 0; } ;;     # "press any key"
      *" -s "*) ;;
      *) _WF_WATCH=1
         _sm_detect && _WF_MENU=1
         if _wf_prompt play "${_sm_partial}${_sm_prompt}"; then _sm_reset; builtin printf -v "$_sm_var" '%s' "$_WF_ANSWER"; return 0; fi ;;
    esac
  fi

  # A read consumes whatever was printed above it, so the capture
  # is reset on every path out of here. Without this, a menu printed
  # before an unrelated prompt would still be sitting in the buffer
  # and could be re-rendered over the wrong question.
  # The target name must not collide with any local held by this
  # function, or printf -v would write to our local instead of the
  # caller's variable.
  case "$_sm_var" in
    _sm_*|_vp_*|__smr_*|_cm_*|__cmf_*|_CM_*|_buf|_pos|_hl_index|_can_nav|_esc|_kname|_blk_h|REPLY_sm) _sm_ok=0; _cm_ok=0 ;;
  esac

  if ! $_sm_enabled || [ "$_sm_ok" -eq 0 ] || $_sm_active \
     || [ ! -t 0 ] || [ ! -t 1 ] \
     || ! declare -F _vp_render_fresh >/dev/null 2>&1; then
    $_sm_active && _cm_ok=0
    _cm_read_fallback "$_cm_ok" "${_sm_partial}${_sm_prompt}" "$_cm_init" "$_sm_var" "$_cm_edit" "$@"; _sm_rc=$?
    (( _WF_WATCH && _sm_rc == 0 )) && _wf_prompt record "${_sm_partial}${_sm_prompt}" "${!_sm_var}"
    _sm_reset; return $_sm_rc
  fi

  if ! _sm_detect; then
    _cm_read_fallback "$_cm_ok" "${_sm_partial}${_sm_prompt}" "$_cm_init" "$_sm_var" "$_cm_edit" "$@"; _sm_rc=$?
    (( _WF_WATCH && _sm_rc == 0 )) && _wf_prompt record "${_sm_partial}${_sm_prompt}" "${!_sm_var}"
    _sm_reset; return $_sm_rc
  fi

  local __smr_rows
  __smr_rows=$(_term_rows)
  if [ "$__smr_rows" -lt 8 ]; then
    _cm_read_fallback "$_cm_ok" "${_sm_partial}${_sm_prompt}" "$_cm_init" "$_sm_var" "$_cm_edit" "$@"; _sm_rc=$?
    (( _WF_WATCH && _sm_rc == 0 )) && _wf_prompt record "${_sm_partial}${_sm_prompt}" "${!_sm_var}"
    _sm_reset; return $_sm_rc
  fi

  # a partially written line becomes part of the prompt
  [ -n "$_sm_partial" ] && _sm_prompt="$_sm_partial$_sm_prompt"

  # command layer: which keys does THIS menu print itself, and which map owns it?
  declare -F _cm_local_collect >/dev/null 2>&1 && { _cm_ctx_find; _cm_local_collect; }

  local __smr_g=0
  while :; do
    _sm_active=true; _sm_sync_on
    _sm_run
    _sm_active=false; _sm_sync_on
    __smr_g=0
    if declare -F _cm_gate_sm >/dev/null 2>&1; then _cm_gate_sm; __smr_g=$?; fi
    case "$__smr_g" in
      1) _sm_erase=0 ;;           # a command ran (settings, help ...): draw this menu again below it
      *) break ;;
    esac
  done
  (( _WF_WATCH && __smr_g != 2 )) && { _WF_MENU=1; _wf_prompt record "$_sm_prompt" "$_sm_result"; }
  _sm_reset
  declare -F _cm_local_clear >/dev/null 2>&1 && _cm_local_clear

  builtin printf -v "$_sm_var" '%s' "$_sm_result"
  [ "$__smr_g" = 2 ] && return 1
  return 0
}
