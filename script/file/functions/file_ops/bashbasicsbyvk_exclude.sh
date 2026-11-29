#!/usr/bin/env bash
# bashbasicsbyvk_exclude.sh — THE exclude list (xe): one engine and one screen for Recents and for the = / == filters
# ════════════════════════════════════════════════════════════════════════════
#  xe opens   🚫 Exclude List for Recents     (typed in sw → Recents)       scope  recents
#             🚫 Exclude List for Filters     (typed in a folder view)      scope  filter
#
#      [🎯 Specific] [🌏 General]              two tabs (tabmenu, ← / → or a tap)
#       1) 📁 foldername equals .git  [x] [e]  one row per rule
#
#  Two lists per scope, never mixed with the other scope:
#    general   a file on disk (recents_exclude.conf / filter_exclude.conf): kept for every search
#    specific  a temp file: applies only to THIS search (filters) / THIS visit to Recents, then it is erased
#              filters  : erased when the search is cleared, or when the folder it was used in is left   (filter.sh calls _xe_spec_end)
#              recents  : erased when the Switch screen closes                                         (switch.sh calls _xe_spec_end)
#
#  Keys on the screen:   N        the rule: Edit Rule / Remove Rule        e-N or a tap on [e]   the same
#                        x-N      switch the rule on / off (x-1,3 · x-a)    a tap on [x]          the same
#                        a add · r remove · e edit the rules file by hand
#
#  A rule file line is  <kind>  <value>.  A rule that is switched off is  !<kind>  <value>  (a reader that does not know the "!"
#  ignores it, so an old build never applies a rule the person switched off).  Kinds: see _xe_label.
#
#  The matcher (_xe_rules + _xe_hit) is read by recents (track.sh _rc_excluded), by the flat and grouped filter (filter.sh) and, as
#  the same rules in python, by the recursive == scan (filter.sh _filter_rec_scan reads the same files).
#  Needs: bashbasicsbyvk_track.sh (_RC_EXCLUDE_FILE, _TRK_HOME), bashbasicsbyvk_filter.sh (_XE_FILTER_FILE)
# ════════════════════════════════════════════════════════════════════════════

declare -gA _XE_SPECF=()                 # scope → the temp file of its specific list (made on the first rule)
declare -g  _XE_SCOPE=recents _XE_TAB=specific _XE_F="" _XE_MSG="" _XE_HL=0
declare -g  _XE_NW=8 _XE_DW=2 _XE_C0=0   # the row geometry (the tap hit-test)
declare -ga _XE_K=() _XE_V=() _XE_ON=() _XE_LN=() _XE_ROW=()      # the rules of the CURRENT tab: kind · value · on(1/0) · line in the file · "icon words value"
declare -ga _XER_K=() _XER_V=()            # the ENABLED rules of a scope (general + specific): what _xe_hit reads

# ── Tabs: defined once in the master template (bashbasicsbyvk_tabmenu.sh) ──
_tm_define xe _XE_TAB "🚫 Exclude List" "Exclude List" specific:"🎯 Specific" general:"🌏 General"

# ── the kinds: ONE table.  The matcher, the screens and the rules files all read it.
#   file rules    filename (equals) · filename-contains · filename-starts · filename-ends · filepath (from path)
#   folder rules  foldername (equals) · foldername-contains · foldername-starts · foldername-ends · dirpath (from path)
_xe_label() {                          # KIND -> the words and icon a screen shows  (empty + rc 1 = not a kind)
  case "${1,,}" in
    filename)            echo "📄 filename equals" ;;
    filename-contains)   echo "📄 filename contains" ;;
    filename-starts)     echo "📄 filename starts with" ;;
    filename-ends)       echo "📄 filename ends with" ;;
    filepath)            echo "📄 filename from path" ;;
    foldername)          echo "📁 foldername equals" ;;
    foldername-contains) echo "📁 foldername contains" ;;
    foldername-starts)   echo "📁 foldername starts with" ;;
    foldername-ends)     echo "📁 foldername ends with" ;;
    dirpath)             echo "📁 foldername from path" ;;
    *) return 1 ;;
  esac
}

# ── the files ────────────────────────────────────────────────────────────────────────────────
_xe_noun() { case "$1" in filter) echo "Filters" ;; *) echo "Recents" ;; esac; }

_xe_general_file() { case "$1" in filter) echo "$_XE_FILTER_FILE" ;; *) echo "$_RC_EXCLUDE_FILE" ;; esac; }

_xe_files() {                          # SCOPE -> the existing rule files, one per line (the recursive scan reads them in python)
  local g s="${_XE_SPECF[$1]:-}"
  g="$(_xe_general_file "$1")"
  [ -s "$g" ] && printf '%s\n' "$g"
  [ -n "$s" ] && [ -s "$s" ] && printf '%s\n' "$s"
  return 0
}

_xe_ensure() {                         # SCOPE: the general file exists (with its help text)
  local f; f="$(_xe_general_file "$1")"
  [ -f "$f" ] && return 0
  mkdir -p "${f%/*}" 2>/dev/null
  cat > "$f" << EXCL_TEMPLATE
# $(basename "$f") — files/folders to hide from $(_xe_noun "$1")
#
# Syntax:  <type>  <value>        (the xe screen writes these for you; a leading ! switches a rule off)
#   filename             NAME      — file named exactly NAME, in any directory
#   filename-contains    TEXT      — file whose name contains TEXT
#   filename-starts      TEXT      — file whose name starts with TEXT
#   filename-ends        TEXT      — file whose name ends with TEXT
#   filepath             /abs/path — this exact file only
#   foldername           NAME      — everything inside any folder named exactly NAME
#   foldername-contains  TEXT      — ... any folder whose name contains TEXT
#   foldername-starts    TEXT      — ... any folder whose name starts with TEXT
#   foldername-ends      TEXT      — ... any folder whose name ends with TEXT
#   dirpath              /abs/path — everything under this directory
#
# Examples:
#   filename   .env
#   foldername .git
#   !foldername node_modules        (switched off)
#   filepath   /home/user/notes/secret.txt
#   dirpath    /home/user/work/private
EXCL_TEMPLATE
}

_xe_file() {                           # SCOPE TAB -> _XE_F  (the specific file is made on first use)
  if [ "$2" = general ]; then _XE_F="$(_xe_general_file "$1")"; return 0; fi
  [ -n "${_XE_SPECF[$1]:-}" ] && [ -f "${_XE_SPECF[$1]}" ] || _XE_SPECF[$1]="$(_bvk_tmp "xe-$1")"
  _XE_F="${_XE_SPECF[$1]}"
}

# _xe_spec_end SCOPE   the search / visit is over: the specific list is erased
_xe_spec_end() {
  local f="${_XE_SPECF[$1]:-}"
  [ -n "$f" ] && : > "$f"
  printf -v "_XE_SPEC_LIVE_$1" '%s' 0
  printf -v "_XE_SPEC_USED_$1" '%s' 0
  return 0
}

# ── reading a rule line:  [!]kind  value  →  _XEP_K _XEP_V _XEP_ON   (rc 1 = blank, comment, or no value)
_xe_parse() {
  local l="$1"
  l="${l#"${l%%[![:space:]]*}"}"
  { [ -z "$l" ] || [ "${l:0:1}" = "#" ]; } && return 1
  _XEP_ON=1
  [ "${l:0:1}" = "!" ] && { _XEP_ON=0; l="${l:1}"; }
  _XEP_K="${l%%[[:space:]]*}"
  l="${l#"$_XEP_K"}"
  l="${l#"${l%%[![:space:]]*}"}"; l="${l%"${l##*[![:space:]]}"}"
  _XEP_V="$l"; _XEP_K="${_XEP_K,,}"
  [ -n "$_XEP_K" ] && [ -n "$_XEP_V" ]
}

# ── the matcher ──────────────────────────────────────────────────────────────────────────────
# _xe_rules SCOPE   the enabled rules of general + specific → _XER_K / _XER_V ;  rc 1 = none (nothing to check)
_xe_rules() {
  _XER_K=(); _XER_V=()
  local f line
  while IFS= read -r f; do
    [ -r "$f" ] || continue
    while IFS= read -r line || [ -n "$line" ]; do
      _xe_parse "$line" && [ "$_XEP_ON" = 1 ] && { _XER_K+=("$_XEP_K"); _XER_V+=("$_XEP_V"); }
    done < "$f"
  done < <(_xe_files "$1")
  (( ${#_XER_K[@]} ))
}

_xe_dirpart() {                        # KIND PATH VALUE: does the VALUE rule match a folder name above PATH (or PATH itself when it is a folder)?
  local d part
  if [ -d "$2" ]; then d="$2"; else d="${2%/*}"; fi
  local -a parts=()
  IFS=/ read -ra parts <<< "$d"
  for part in "${parts[@]}"; do
    [ -n "$part" ] || continue
    case "$1" in
      foldername-contains) [[ "$part" == *"$3"* ]] && return 0 ;;
      foldername-starts)   [[ "$part" == "$3"* ]] && return 0 ;;
      foldername-ends)     [[ "$part" == *"$3" ]] && return 0 ;;
    esac
  done
  return 1
}

# _xe_hit PATH   0 when an enabled rule of the last _xe_rules call hides PATH
_xe_hit() {
  local p="$1" i k v
  for i in "${!_XER_K[@]}"; do
    k="${_XER_K[$i]}"; v="${_XER_V[$i]}"
    case "$k" in
      filename)          [ "${p##*/}" = "$v" ] && return 0 ;;
      filename-contains) [[ "${p##*/}" == *"$v"* ]] && return 0 ;;
      filename-starts)   [[ "${p##*/}" == "$v"* ]] && return 0 ;;
      filename-ends)     [[ "${p##*/}" == *"$v" ]] && return 0 ;;
      foldername-contains|foldername-starts|foldername-ends) _xe_dirpart "$k" "$p" "$v" && return 0 ;;
      foldername)        [[ "$p/" == *"/$v/"* ]] && return 0 ;;
      filepath)          [ "$p" = "${v/#\~/$HOME}" ] && return 0 ;;
      dirpath)           v="${v/#\~/$HOME}"; [[ "$p/" == "${v%/}/"* ]] && return 0 ;;
    esac
  done
  return 1
}

# ── the rows of one tab (the screen, the remove list and the rule box all read these) ────────────────
_xe_load() {                           # SCOPE TAB
  _XE_K=(); _XE_V=(); _XE_ON=(); _XE_LN=(); _XE_ROW=()
  [ "$2" = general ] && _xe_ensure "$1"
  _xe_file "$1" "$2"
  [ -r "$_XE_F" ] || return 0
  local line ln=0 lab
  while IFS= read -r line || [ -n "$line" ]; do
    ln=$(( ln + 1 ))
    _xe_parse "$line" || continue
    _XE_K+=("$_XEP_K"); _XE_V+=("$_XEP_V"); _XE_ON+=("$_XEP_ON"); _XE_LN+=("$ln")
    lab="$(_xe_label "$_XEP_K")" || lab="❓ $_XEP_K"
    _XE_ROW+=("$lab $_XEP_V")
  done < "$_XE_F"
}

_xe_rewrite() {                        # FILE LINE [NEW TEXT]   replace one line (no text = delete it); pure bash, so no character needs escaping
  local f="$1" n="$2" l i=0 tmp="$1.$$.tmp"
  { while IFS= read -r l || [ -n "$l" ]; do
      i=$(( i + 1 ))
      if [ "$i" = "$n" ]; then (( $# >= 3 )) && printf '%s\n' "$3"; else printf '%s\n' "$l"; fi
    done < "$f"; } > "$tmp" && mv -f -- "$tmp" "$f" || rm -f -- "$tmp"
}

_xe_spec_mark() { [ "$_XE_TAB" = specific ] && printf -v "_XE_SPEC_LIVE_$_XE_SCOPE" '%s' 1; return 0; }

# ── add · remove · edit · switch ─────────────────────────────────────────────────────────────────
# Add one rule: question 1 = Exclude What? (kind of rule), question 2 = the text for that kind.
_xe_add() {
  _xe_file "$_XE_SCOPE" "$_XE_TAB"; [ "$_XE_TAB" = general ] && _xe_ensure "$_XE_SCOPE"
  local pick kind lab value what
  _bvk_menu pick -t "Exclude What?" -i "🚫" -n \
    "@h:For files" \
    "1:filename contains" "2:filename equals" "3:filename from path" "4:filename starts with" "5:filename ends with" \
    "@h:For folders (everything inside is hidden too)" \
    "6:foldername contains" "7:foldername equals" "8:foldername from path" "9:foldername starts with" "10:foldername ends with" \
    || { echo "🔙 Back"; return 0; }      # u / q = back out (AGENTS rule 6: a fixed-answer question is a _bvk_menu)
  case "$pick" in
    1) kind="filename-contains"   ; what="Name contains" ;;
    2) kind="filename"            ; what="Exact name" ;;
    3) kind="filepath"            ; what="Full path of the file" ;;
    4) kind="filename-starts"     ; what="Name starts with" ;;
    5) kind="filename-ends"       ; what="Name ends with" ;;
    6) kind="foldername-contains" ; what="Name contains" ;;
    7) kind="foldername"          ; what="Exact name" ;;
    8) kind="dirpath"             ; what="Full path of the folder" ;;
    9) kind="foldername-starts"   ; what="Name starts with" ;;
    10) kind="foldername-ends"    ; what="Name ends with" ;;
    *) echo "Cancelled."; return 0 ;;
  esac
  lab="$(_xe_label "$kind")"
  echo
  echo "🚫 Exclude What? › ${lab#* }"
  _bvk_read value "$what: " -I || return 0
  _xe_value_check "$kind" || return 0
  value="$_XE_VAL"
  if grep -qxF -- "$kind  $value" "$_XE_F" 2>/dev/null; then
    echo "📜  Rule already exists: ${lab#* } $value"
    return 0
  fi
  printf '%s  %s\n' "$kind" "$value" >> "$_XE_F"
  _xe_spec_mark
  echo "💫 Added: ${lab#* } $value"
  echo "   (applies at once)"
}

# the text a person typed for a rule of KIND (in $value) → _XE_VAL, trimmed and made absolute for a path; rc 1 = refused (said why)
_xe_value_check() {
  local kind="$1" v="$value"
  v="${v#"${v%%[![:space:]]*}"}"; v="${v%"${v##*[![:space:]]}"}"        # trim the ends, keep spaces inside a name
  [ -z "$v" ] && { echo "Cancelled — empty value."; return 1; }
  case "$kind" in
    filepath|dirpath)
      v="${v/#\~/$HOME}"                                               # ~ → home; a relative path is taken from here
      [[ "$v" == /* ]] || v="$PWD/$v" ;;
    *) [[ "$v" == */* ]] && { echo "🔴  A name has no / in it. Use \"from path\" for a place."; return 1; } ;;
  esac
  _XE_VAL="$v"
}

# Remove rule i (index into _XE_K, from _xe_load)
_xe_drop() {
  local i="$1"
  [ -n "${_XE_LN[$i]:-}" ] || return 1
  _xe_rewrite "$_XE_F" "${_XE_LN[$i]}"
  echo "🚮 Removed: ${_XE_ROW[$i]}"
}

# r: pick a rule, it goes; the list stays open until it is empty or u.
_xe_remove() {
  local pick i
  while true; do
    _xe_load "$_XE_SCOPE" "$_XE_TAB"
    if [ "${#_XE_K[@]}" -eq 0 ]; then echo "No rules to remove."; return 0; fi
    local -a items=()
    for i in "${!_XE_ROW[@]}"; do items+=("$(( i + 1 )):${_XE_ROW[$i]}"); done
    _bvk_menu pick -t "Remove from exclude list" -i "🚫" -n -p "${items[@]}" || return 0       # u = back to the exclude list, q = quit (the caller reads _bvk_back)
    [[ "$pick" =~ ^[0-9]+$ ]] || return 0
    _xe_drop $(( pick - 1 )) || return 0
  done
}

# A rule was picked in the list: Edit Rule (change its text) or Remove Rule.
_xe_rule() {
  local i="$1" act value kind="${_XE_K[$1]}"
  _bvk_menu act -t "${_XE_ROW[$i]}" -i "🚫" -n -p "e:Edit Rule" "r:Remove Rule" || return 0
  case "$act" in
    r) _xe_drop "$i" ;;
    e) echo
       _bvk_read value "New text: " -I || return 0
       _xe_value_check "$kind" || return 0
       value="$_XE_VAL"
       _xe_rewrite "$_XE_F" "${_XE_LN[$i]}" "$([ "${_XE_ON[$i]}" = 1 ] || printf '!')$kind  $value"
       echo "💫 Changed: $(_xe_label "$kind" | cut -d' ' -f2-) $value" ;;
  esac
}

# x-N: switch rule i on / off  (the rule stays in the file, a leading ! marks it off)
_xe_flip() {
  local i="$1"
  [ -n "${_XE_LN[$i]:-}" ] || return 1
  if [ "${_XE_ON[$i]}" = 1 ]; then _xe_rewrite "$_XE_F" "${_XE_LN[$i]}" "!${_XE_K[$i]}  ${_XE_V[$i]}"; _XE_MSG="💫 Off: ${_XE_ROW[$i]}"
  else                             _xe_rewrite "$_XE_F" "${_XE_LN[$i]}" "${_XE_K[$i]}  ${_XE_V[$i]}";  _XE_MSG="💫 On: ${_XE_ROW[$i]}"; fi
}

# Open the rules file of this tab in $EDITOR / nano / vi
_xe_edit_file() {
  _xe_file "$_XE_SCOPE" "$_XE_TAB"; [ "$_XE_TAB" = general ] && _xe_ensure "$_XE_SCOPE"
  _xe_spec_mark
  local ed="${EDITOR:-}"
  if [ -z "$ed" ]; then
    command -v nano &>/dev/null && ed="nano" || ed="vi"
  fi
  echo "📝 Opening $_XE_F in $ed"
  "$ed" "$_XE_F"
  echo "   (applies at once)"
}

# ── the screen: an _xui_loop screen named xe (xe_build / xe_row / xe_header / xe_footer, handler _xe_cmd) ──
xe_build() {
  _xe_load "$_XE_SCOPE" "$_XE_TAB"
  _xui_begin_items "${_XE_ROW[@]}"
  local cnt=${#_XE_K[@]} i w max=4
  _XE_DW=${#cnt}; (( _XE_DW < 2 )) && _XE_DW=2
  for i in "${!_XE_ROW[@]}"; do _bvk_dispw "${_XE_ROW[$i]}"; (( _BVK_W > max )) && max=$_BVK_W; done
  _vp_usable
  _XE_NW=$(( _vp_usable_w - (_XE_DW + 3) - 2 - 7 ))
  (( _XE_NW > max )) && _XE_NW=$max
  (( _XE_NW < 4 )) && _XE_NW=4
  _XE_C0=$(( _XE_DW + 3 + _XE_NW + 2 ))
  (( _XE_HL > cnt )) && _XE_HL=$cnt
  _hl_index=$_XE_HL
  return 0
}
xe_row() {
  _xui_slot "$1"
  local k=$_XUI_SLOT i=$1 name pad mark="[ ]"
  [ "${_XE_ON[$k]}" = 1 ] && mark="[x]"
  name="${_XE_ROW[$k]}"
  (( ${#name} > _XE_NW )) && name="${name:0:_XE_NW-1}…"
  _bvk_dispw "$name"
  printf -v pad '%*s' $(( _XE_NW > _BVK_W ? _XE_NW - _BVK_W : 0 )) ''
  printf -v _vp_line ' %*d) %s%s  %s [e]' "$_XE_DW" "$i" "$name" "$pad" "$mark"
}
xe_header() {
  local note
  _vp_usable
  note="Files and folders that match a rule below never show up in $([ "$_XE_SCOPE" = filter ] && echo "the Filters" || echo "Recents"). Pick a rule by its number to edit or remove it; tap [x] or type x-N to switch it on or off."
  note="$(printf '%s' "$note" | fold -s -w "$(( _vp_usable_w > 20 ? _vp_usable_w : 20 ))")"
  [ -n "$_XE_MSG" ] && note+=$'\n'"$_XE_MSG"
  _tm_head -t "🚫 Exclude List for $(_xe_noun "$_XE_SCOPE")" -n "$note" xe
}
xe_footer() { _tm_footer "|" "a:add" "r:remove" "e:edit"; }

# a tap on a row at column _MS_X: on [x] it switches the rule (x-N), on [e] it opens the rule (e-N); 1 = anything else (the row is picked as usual)
_xe_click() {
  local c=$(( _MS_X - 1 - _XE_C0 ))
  (( c >= 0 )) || return 1
  if   (( c <= 2 )); then _buf="x-$_MS_ITEM"
  elif (( c >= 4 && c <= 6 )); then _buf="e-$_MS_ITEM"
  else return 1; fi
  _pos=${#_buf}
  return 0
}

_xe_cmd() {                            # the _xui_loop handler: 0 redraw · 1 nothing · 3 redraw in place · 9 not mine
  local c="$1" n idx slot spec
  case "$c" in
    __sw_tab_right__|__sw_tab_left__)
      _XE_MSG=""; _tm_key xe "$c" nowrap || return 1
      _XE_HL=0; return 3 ;;
    a) _xe_add; return 0 ;;
    r) _xe_remove; return 0 ;;
    e) _xe_edit_file; return 0 ;;
    x-*)
      spec="${c#*-}"; _XE_MSG=""
      [ "$spec" = a ] && spec="1-${#items[@]}"
      local -a flips=()
      for idx in $(parse_selection "$spec" "${#items[@]}"); do
        _xui_row "$idx" || continue
        flips+=("$_XUI_SLOT")
      done
      (( ${#flips[@]} )) || { _bvk_invalid; return 0; }
      for slot in "${flips[@]}"; do _xe_flip "$slot"; done
      (( ${#flips[@]} > 1 )) && _XE_MSG="💫 Switched ${#flips[@]} rules"
      _XE_HL=${_hl_index:-0}
      return 3 ;;
    e-*|[0-9]*)
      n="${c#e-}"
      [[ "$n" =~ ^[0-9]+$ ]] || { _bvk_invalid; return 0; }
      _xui_row $(( 10#$n )) || { _bvk_invalid; return 0; }
      _XE_MSG=""; _XE_HL=$(( 10#$n ))
      _xe_rule "$_XUI_SLOT"
      return 0 ;;
    *) return 9 ;;
  esac
}

# _xe_run SCOPE   open the exclude screen (scope: recents | filter).  u = back, q = close to the main loop.
_xe_run() {
  _XE_SCOPE="$1"; _XE_TAB=specific; _XE_MSG=""; _XE_HL=0
  _xui_enter
  _xui_screen xe
  _vp_click_fn=_xe_click
  _xui_loop _xe_cmd
  _xui_leave
  return 0
}

handle_xe() { _xe_run filter; }          # xe typed in a folder view (script/o): the exclude list of the = and == filters
