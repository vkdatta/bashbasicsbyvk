#!/usr/bin/env bash
# nf — Notifications  (Home → Notifications, or type  nf)
# ════════════════════════════════════════════════════════════════════════════
#  What other people did that needs you, or that you should know about:
#
#    rbam_give      "a person with mail … and diseps … has given you receive access … Do you want to become receiver? 1. Yes 2. No"
#    rbam_ask       they ask to receive from you — Yes makes you their sender and sends them your dinons (sealed)
#    share_offer    they shared files with you via ux- — Yes puts it in your Cloud Surf (cs)
#    info only      accepted · declined · removed · access taken away · nuked      (read it, it clears itself)
#    local          what the APP finished or failed on its own (a workflow ended, a background job) — sent here by _bvk_notify,
#                   kept on this machine, no account needed
#
#    N     open / answer      r-N   dismiss (1,3-5 · a)      u   back
#
#  THE RULE (owner's, 2026-11-29): a message about finished work is NEVER drawn inside a screen that stays on display (it shifted the rows
#  and the next tap landed on the wrong one).  It goes  1. printed once ABOVE the next freshly drawn screen,  2. into this section
#  (the [🔔 Notifications N] button counts it),  3. the screen is redrawn fresh.   _bvk_notify does 1 + 2; the caller's loop does 3.
# ════════════════════════════════════════════════════════════════════════════

declare -ga _NF_ID=() _NF_KIND=() _NF_REF=() _NF_AT=() _NF_MAIL=() _NF_D30=() _NF_ALIAS=() _NF_BYTES=() _NF_FILES=() _NF_NUKED=() _NF_ROLE=() _NF_TXT=()
_NF_LOADED=0

# ── LOCAL notifications: what the app itself finished or failed (a workflow, a background job).  One tiny file, one line each:
#    ID <US> KIND <US> TEXT   (KIND: done · fail · info).  Capped, so reading it on every header draw costs nothing.
declare -g _NF_LOCAL_F="${XDG_STATE_HOME:-$HOME/.local/state}/bashbasicsbyvk/local_notices"
declare -g _NF_US=$'\x1f' _NF_LOCAL_N=0 _NF_LOCAL_MAX=100
declare -ga _BVK_NOTE_Q=()          # notices waiting to be printed once, above the next fresh screen (kind<US>line1<NL>line2 ...)
_nf_local_count() {                 # -> _NF_LOCAL_N  (no fork: mapfile is a builtin)
  local -a _l=(); _NF_LOCAL_N=0
  [ -r "$_NF_LOCAL_F" ] || return 0
  mapfile -t _l < "$_NF_LOCAL_F"; _NF_LOCAL_N=${#_l[@]}
  return 0
}
_nf_icon() { case "$1" in done) _NF_I="✅" ;; fail) _NF_I="❌" ;; *) _NF_I="📜" ;; esac; }
# _bvk_notify [-k done|fail|info] LINE [LINE...]  — THE way to tell the person that work finished or failed.
#   1. stores it in the Notifications section (the header button counts it; Home → Notifications, or  nf, lists it);
#   2. in a terminal it is NOT printed now: it waits in _BVK_NOTE_Q and _vp_render_fresh prints it once ABOVE the next fresh screen
#      (the caller's loop redraws; where a screen is on display and no loop will redraw, the caller uses _vp_redraw_in_place).
#      With no terminal (a pipe, a test) there is no screen to protect: the lines are printed at once.
#   Each LINE is one printed row; the stored text joins them with " · ".  The text carries no emoji: _nf_icon adds one by KIND.
_bvk_notify() {
  local kind=info; [ "${1:-}" = -k ] && { kind="$2"; shift 2; }
  local line flat="" printed="" id
  for line in "$@"; do
    line="${line//$_NF_US/ }"
    printed+="${printed:+$'\n'}$line"
    line="${line#"${line%%[![:space:]]*}"}"; [ -n "$line" ] && flat+="${flat:+ · }$line"
  done
  [ -n "$flat" ] || return 0
  id="${EPOCHSECONDS:-$(date +%s)}-$RANDOM"
  mkdir -p "${_NF_LOCAL_F%/*}" 2>/dev/null
  builtin printf '%s%s%s%s%s\n' "$id" "$_NF_US" "$kind" "$_NF_US" "$flat" >> "$_NF_LOCAL_F" 2>/dev/null
  _nf_local_count
  if (( _NF_LOCAL_N > _NF_LOCAL_MAX )); then   # drop the oldest
    local -a _all=(); mapfile -t _all < "$_NF_LOCAL_F"
    builtin printf '%s\n' "${_all[@]: -$_NF_LOCAL_MAX}" > "$_NF_LOCAL_F" 2>/dev/null; _NF_LOCAL_N=$_NF_LOCAL_MAX
  fi
  _nf_icon "$kind"
  if [ -t 1 ]; then _BVK_NOTE_Q+=("$kind$_NF_US$_NF_I ${printed//$'\n'/$'\n'   }")
  else builtin printf '%s %s\n' "$_NF_I" "${printed//$'\n'/$'\n'   }"; fi
  return 0
}
_bvk_notice_flush() {               # called by _vp_render_fresh, before it draws: print what is waiting, once
  local q
  for q in "${_BVK_NOTE_Q[@]}"; do echo "${q#*$_NF_US}"; done
  _BVK_NOTE_Q=()
  return 0
}
_nf_local_del() {                   # ID | all
  [ -r "$_NF_LOCAL_F" ] || return 0
  if [ "$1" = all ]; then : > "$_NF_LOCAL_F"; return 0; fi
  local -a _all=() _keep=(); local l
  mapfile -t _all < "$_NF_LOCAL_F"
  for l in "${_all[@]}"; do [ "${l%%"$_NF_US"*}" = "$1" ] || _keep+=("$l"); done
  if (( ${#_keep[@]} )); then builtin printf '%s\n' "${_keep[@]}" > "$_NF_LOCAL_F"; else : > "$_NF_LOCAL_F"; fi
}

# ── the notification COUNT for the header row (⏰ N)
# The header is redrawn all the time, so it never asks the server itself: it reads a tiny cache file ("<epoch> <count>")
# written by _nf_load (every time nf opens / reloads) and refreshed in a silent background process at most once a minute.
_nf_cnt_file() { printf '%s' "${XDG_STATE_HOME:-$HOME/.local/state}/bashbasicsbyvk/nf_count"; }
_nf_cnt_store() {
  local f; f=$(_nf_cnt_file); mkdir -p "${f%/*}" 2>/dev/null || return 0
  printf '%s %s\n' "${EPOCHSECONDS:-$(date +%s)}" "$1" > "$f" 2>/dev/null; return 0
}
_nf_cnt_refresh() { _nf_load >/dev/null 2>&1; }     # runs in a subshell: _nf_load stores the count itself
_NF_CNT=""
_nf_cnt_get() {   # -> _NF_CNT  the header number: the server's notifications + the local ones ("–" only while the server count is unknown and there are no local ones)
  _nf_cnt_srv; _nf_local_count
  if [[ "$_NF_CNT" =~ ^[0-9]+$ ]]; then _NF_CNT=$(( _NF_CNT + _NF_LOCAL_N ))
  elif (( _NF_LOCAL_N > 0 )); then _NF_CNT=$_NF_LOCAL_N; fi
  return 0
}
_nf_cnt_srv() {   # -> _NF_CNT  (the server part: a number, or "–" while nothing is known yet)
  local f at n now lock age
  _NF_CNT="–"
  [ -s "${XDG_CONFIG_HOME:-$HOME/.config}/bashbasicsbyvk/auth/active" ] || { _NF_CNT=0; return 0; }   # no -auth user: nothing can be waiting
  f=$(_nf_cnt_file); now=${EPOCHSECONDS:-$(date +%s)}
  if [ -r "$f" ]; then read -r at n < "$f"; [[ "$n" =~ ^[0-9]+$ ]] && _NF_CNT=$n; else at=0; fi
  [[ "$at" =~ ^[0-9]+$ ]] || at=0
  if (( now - at >= 90 )); then
    lock="$f.lock"; age=999
    [ -e "$lock" ] && { read -r age < "$lock" 2>/dev/null; [[ "$age" =~ ^[0-9]+$ ]] && age=$(( now - age )) || age=999; }
    if (( age >= 60 )) && command -v curl >/dev/null 2>&1; then
      mkdir -p "${f%/*}" 2>/dev/null; printf '%s\n' "$now" > "$lock" 2>/dev/null
      ( _nf_cnt_refresh >/dev/null 2>&1 </dev/null & ) 2>/dev/null
    fi
  fi
  return 0
}

_nf_cloud_on() { [ -s "${XDG_CONFIG_HOME:-$HOME/.config}/bashbasicsbyvk/auth/active" ]; }   # an -auth user is active: the server can have notifications for it
_nf_load() {
  _NF_ID=(); _NF_KIND=(); _NF_REF=(); _NF_AT=(); _NF_MAIL=(); _NF_D30=(); _NF_ALIAS=(); _NF_BYTES=(); _NF_FILES=(); _NF_NUKED=(); _NF_ROLE=(); _NF_TXT=()
  local id kind ref at mail d30 alias bytes files nuked role srv_bad=0 l
  if _nf_cloud_on; then
    if _ux_http GET /notifications && _ux_ok; then
      while IFS=$'\x1f' read -r id kind ref at mail d30 alias bytes files nuked role; do
        [ -n "$id" ] || continue
        _NF_ID+=("$id"); _NF_KIND+=("$kind"); _NF_REF+=("$ref"); _NF_AT+=("$at"); _NF_MAIL+=("$mail"); _NF_D30+=("$d30")
        _NF_ALIAS+=("$alias"); _NF_BYTES+=("$bytes"); _NF_FILES+=("$files"); _NF_NUKED+=("$nuked"); _NF_ROLE+=("$role"); _NF_TXT+=("")
      done < <(_ux_core tsv notifs <<<"$_UX_BODY")
      _nf_cnt_store "${#_NF_ID[@]}"                 # the header's cache holds the SERVER part only; the local ones are counted by _nf_cnt_get
    else
      srv_bad=1; _ux_ok || _ux_fail >&2
    fi
  fi
  # the local ones (what the app itself finished or failed), newest first
  if [ -r "$_NF_LOCAL_F" ]; then
    local -a _all=(); local i
    mapfile -t _all < "$_NF_LOCAL_F"
    for (( i=${#_all[@]}-1; i>=0; i-- )); do
      l="${_all[$i]}"; [ -n "$l" ] || continue
      id="${l%%"$_NF_US"*}"; l="${l#*"$_NF_US"}"; kind="${l%%"$_NF_US"*}"; l="${l#*"$_NF_US"}"
      _NF_ID+=("l:$id"); _NF_KIND+=("local:$kind"); _NF_REF+=(""); _NF_AT+=(""); _NF_MAIL+=(""); _NF_D30+=(""); _NF_ALIAS+=("")
      _NF_BYTES+=(""); _NF_FILES+=(""); _NF_NUKED+=(""); _NF_ROLE+=(""); _NF_TXT+=("$l")
    done
  fi
  (( srv_bad )) && (( ${#_NF_ID[@]} == 0 )) && return 1
  _NF_LOADED=1
}

# slot -> _NF_T (the sentence)  _NF_ACT (1 = needs an answer)
_nf_text() {
  local k="$1" who nm
  who="a person with mail ${_NF_MAIL[$k]} and diseps ${_NF_D30[$k]}"
  nm="“${_NF_ALIAS[$k]:-a share}”"
  _NF_ACT=0
  case "${_NF_KIND[$k]}" in
    rbam_give)     _NF_T="$who has given you receive access to their cloud environment. Do you want to become receiver?"; _NF_ACT=1 ;;
    rbam_ask)      _NF_T="$who is asking to receive access to your cloud environment. Do you want to become their sender (your dinons are sent to them, sealed)?"; _NF_ACT=1 ;;
    rbam_accepted) _NF_T="${_NF_MAIL[$k]} (${_NF_D30[$k]}) accepted — the link is active." ;;
    rbam_rejected) _NF_T="${_NF_MAIL[$k]} (${_NF_D30[$k]}) declined." ;;
    rbam_removed)  _NF_T="${_NF_MAIL[$k]} (${_NF_D30[$k]}) ended the link; access between you is gone." ;;
    share_offer)   _NF_T="$who has shared $nm with you (${_NF_FILES[$k]:-?} files, $(_xui_hsize "${_NF_BYTES[$k]:-0}")). Do you want to accept it into your Cloud Surf?"; _NF_ACT=1 ;;
    local:*)       _nf_icon "${_NF_KIND[$k]#local:}"; _NF_T="${_NF_TXT[$k]}" ;;
    share_revoked) if [ "${_NF_NUKED[$k]}" = 1 ]; then _NF_T="${_NF_MAIL[$k]} nuked $nm — it is gone for everyone."
                   else _NF_T="${_NF_MAIL[$k]} took your access to $nm away."; fi ;;
    *)             _NF_T="(${_NF_KIND[$k]})" ;;
  esac
}

nf_build() {
  [ "$_NF_LOADED" = 1 ] || _nf_load
  local -a lab=() i
  for i in "${!_NF_ID[@]}"; do _nf_text "$i"; lab+=("$_NF_T"); done
  _xui_begin_items "${lab[@]}"
}
nf_row() {
  _xui_slot "$1"; local k=$_XUI_SLOT icon="📜 "
  _nf_text "$k"
  [ "$_NF_ACT" = 1 ] && icon="📨"
  case "${_NF_KIND[$k]}" in local:*) _nf_icon "${_NF_KIND[$k]#local:}"; icon="$_NF_I" ;; esac
  printf -v _vp_line '%s %s' "$icon" "$(_xui_trunc "$_NF_T" 100)"
}
nf_header() {                                      # template 7P68NA
  local _n=""; [ "${#items[@]}" -eq 0 ] && _n="   Nothing new."
  _tpl_list_header "🔔 Notifications" "$_n"
}
nf_footer() { _mc_footer_std -T 7P68NA "N:open / answer" "r-N:dismiss" "clr:Dismiss all"; }

# ── answers
_nf_rbam_respond() {                         # rid true|false   (also used by the rbam list)
  local rid="$1" acc="$2"
  [ "$acc" = true ] && { _ux_ensure_seal || return 1; }
  _ux_http POST /rbam/respond "{\"rid\":$rid,\"accept\":$acc}" || return 1
  if ! _ux_ok; then _ux_fail; return 1; fi
  if [ "$acc" = true ]; then
    echo "💫 Done — the link is active."
    _ux_sync_dinons force "$rid"                # does something only when I am the sender
  else echo "💫 Declined."; fi
}

_nf_dismiss() {
  case "$1" in l:*) _nf_local_del "${1#l:}"; return 0 ;; esac      # a local one: just forget it
  _ux_http POST "/notifications/$1/dismiss" "{}"
  _ux_ok
}

_nf_open() {
  local k="$1" a kind="${_NF_KIND[$1]}"
  _nf_text "$k"
  echo; echo "   🔔 $_NF_T"
  if [ "$_NF_ACT" = 1 ]; then
    echo "      1. Yes   2. No   (anything else: decide later)"
    _bvk_read a "   ${_TPL_ACCEPTOR} "
    case "$a" in
      1|y|Y) a=true ;; 2|n|N) a=false ;; *) echo "🕒 Left for later."; return 0 ;;
    esac
    case "$kind" in
      rbam_give|rbam_ask) _nf_rbam_respond "${_NF_REF[$k]}" "$a" ;;
      share_offer)
        _ux_http POST "/ux/${_NF_REF[$k]}/respond" "{\"accept\":$a}" || return 1
        if _ux_ok; then
          [ "$a" = true ] && echo "💫 Accepted — find it in Cloud Surf (cs), tab “Shared with me”." || echo "💫 Declined."
        else _ux_fail; fi ;;
    esac
  else
    _nf_dismiss "${_NF_ID[$k]}" >/dev/null 2>&1
  fi
}

_nf_cmd() {
  case "$1" in
    nf) echo "🔙 Closing notifications"; return 2 ;;
    rf) _NF_LOADED=0; return 0 ;;
    clr)
      [ ${#_NF_ID[@]} -gt 0 ] || { echo "📜  Nothing to clear."; return 0; }
      local ans i
      local q="Dismiss all ${#_NF_ID[@]} notifications?"; [ ${#_NF_ID[@]} -eq 1 ] && q="Dismiss this notification?"
      _bvk_yn ans "$q" -d none || return 0
      [[ "${ans,,}" == y* ]] || { echo "🚫 Nothing dismissed."; return 0; }
      for i in "${!_NF_ID[@]}"; do _nf_dismiss "${_NF_ID[$i]}" >/dev/null 2>&1; done
      echo "💫 Cleared."; _NF_LOADED=0; return 0 ;;
    r-*)
      _xui_select_rows "DISMISS" "🚮 Dismiss which notifications?" "$1" || return 1
      local r k
      for r in "${_XUI_SEL[@]}"; do _xui_slot "$r"; k=$_XUI_SLOT; _nf_dismiss "${_NF_ID[$k]}"; done
      echo "💫 Dismissed ${#_XUI_SEL[@]}."; _NF_LOADED=0; return 0 ;;
    [0-9]*)
      _xui_row "$1" || { _bvk_invalid; return 0; }
      _nf_open "$_XUI_SLOT"; _NF_LOADED=0; return 0 ;;
    *) return 9 ;;
  esac
}

notify_menu() {
  _nf_local_count
  if _nf_cloud_on || (( _NF_LOCAL_N == 0 )); then _ux_need || return 1; fi      # no account and nothing local: say what is missing, as before
  _NF_LOADED=0
  _nf_cloud_on && { _ux_sync_dinons auto 2>/dev/null || true; }       # people who accepted you as sender since last time
  _xui_enter
  _xui_screen nf
  _xui_loop _nf_cmd
  _xui_leave
}
