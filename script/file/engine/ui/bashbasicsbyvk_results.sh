#!/usr/bin/env bash
# bashbasicsbyvk_results.sh — ONE screen for "here is a list of paths": it shows them exactly the way the recursive  ==  filter shows its hits.
# ════════════════════════════════════════════════════════════════════════════
#  Nothing here draws a row. The screen borrows the main folder view (xui_enter / xui_leave) and fills the SAME three things  ==  fills:
#     items[]        the paths, numbered from 1, scrolled by the viewport ("▼ N more below"): every hit is reachable
#     _REC_LABEL     the text shown for a path (its name relative to the search folder, plus the engine's extra text)
#     the header     _menu_header_flat (status row, cd path, nav path + $_RES_HDR) and the footer _menu_footer_lines
#  Keys are read by _read_choice_filtered, so the arrows, tap / click, scrolling, the hint row, cc, h, s, -h and the "=" filter are the main list's own.
#
#  in :  _RES_LIST[]     the paths, in order                    _RES_NOTE[path]   text after the name ("→ new name", "(3 matches)")  (optional)
#        _RES_ROOT       the folder the names are shown relative to (default $path)
#        _RES_HDR        what the nav-path row says after the path, e.g.  "🔍 find: abc  (861 results)"
#        _RES_APPLY      1 = a preview: the key  a  (apply to ALL) is accepted and the footer prints it
#  call: _results_view [-p HANDLER]     HANDLER "N" runs INSIDE the screen when a row number is entered (Find passes handle_selection: open it)
#       _results_view -k                a row number opens nothing; the list just stays (a read-only list: .s.show, the shortcut registry). Returns 1 (u) or 2 (q) only.
#        Never call it again in a loop to "keep" a list: it clears _RES_LIST when it returns (the second call shows "(no items)").
#        The screen SURVIVES the handler: a file's menu / editor / run and back (u) shows the same hits again, same row highlighted.
#        It is released only by  u  /  q  on this screen, by a hit that is a FOLDER (the handler moved $path: you went there), or by
#        an unwind (home, go to parent folder). A hit that no longer exists (deleted, renamed) drops out of the list and the count.
#  out:  rc 0 a row (or  a)  was chosen:  _RES_CHOICE = the typed word,  _RES_PICK = that row's path     1 = u (back one step)     2 = q (the unwind flag is up)
#  Wiring: the typed words are the map  results  (cmdmap/results/); a new key of this screen is a line there.
# ════════════════════════════════════════════════════════════════════════════

declare -ga _RES_LIST=()
declare -gA _RES_NOTE=()
declare -g  _RES_ROOT="" _RES_HDR="" _RES_APPLY=0 _RES_CHOICE="" _RES_PICK=""

# a preview adds  a) Apply to ALL  to the main footer; a plain results screen has exactly the main footer
_mc_footer_register results_apply a:Apply_to_ALL u.up cd:Change_directory q '|' h:Home s:Settings -h:Help -u:Upgrade
_mc_footer_register results_apply_one a:Apply u.up cd:Change_directory q '|' h:Home s:Settings -h:Help -u:Upgrade
# the key  a  exists only in a preview: cc and the footer (ADVERT, engine/bashbasicsbyvk_advert.sh) advertise it only while this is true
_results_is_preview() { [ "${_RES_APPLY:-0}" = 1 ]; }
_dp_when results _results_is_preview a

_results_footer() { if [ "${_RES_APPLY:-0}" = 1 ]; then if [ "${#_RES_LIST[@]}" -eq 1 ]; then _tpl_footer JR9TZ5 @results_apply_one; else _tpl_footer JR9TZ5 @results_apply; fi; else _menu_footer_lines; fi; }

_results_view() {
  local handler="" stay=0 c rc=0 n p p0 i pi hl=0 reload=0 gone root="${_RES_ROOT:-$path}"
  local -a keep=()
  [ "${1:-}" = -p ] && handler="${2:-}"
  [ "${1:-}" = -k ] && stay=1
  local _has_group_view=false                     # the folder view's group banner does not belong here
  _RES_CHOICE=""; _RES_PICK=""
  _xui_enter
  # (re)load the screen's own state into the shared viewport: rows, labels, hooks, highlight $hl.  Runs once at the start and again after
  # a handler returns (a file's menu / editor / run may have used the viewport meanwhile): ONE block, so the two can never drift.
  reload=1
  shopt -s nullglob
  while true; do
    if (( reload )); then
      reload=0
      _filter_reset_state                         # a "=" filter typed here is put back by _read_choice_filtered (_filter_keep_*) onto this fresh list
      items=("${_RES_LIST[@]}"); _all_items=(); _filter_src=()
      _REC_LABEL=()
      for p in "${items[@]}"; do _REC_LABEL["$p"]="${p#"${root%/}"/}${_RES_NOTE[$p]:+  ${_RES_NOTE[$p]}}"; done
      _filter_rec_active=true
      _hl_index="$hl"; _win_lo=0; _win_hi=0; _meta_loaded=false
      _vp_mode="items"; _vp_header_fn=_menu_header_flat; _vp_footer_fn=_results_footer
      _vp_hl_fn=_vp_is_hl_single; _msel_set=(); _vp_input_fn=_print_input_line; _vp_rowtext_fn=""
      _buf=""; _pos=0
      _vp_render_from_top
    fi
    _read_choice_filtered
    while [ "${choice,,}" = cd ] && _bvk_cd_inplace; do _read_choice_filtered; done      # cd: only the "cd path" row changes; the results stay as they are
    c="$choice"
    shopt -s nocasematch
    case "$c" in
      u)  rc=1; break ;;
      q)  _bvk_quit; rc=2; break ;;
      cd) _bvk_cd_shell; _vp_render_from_top ;;      # fallback only (no terminal / row not on screen)
      -u) _inner_run upg
          if [ "${_BVK_TO_MAIN:-0}" = 1 ]; then rc=2; break; fi
          _vp_render_from_top ;;
      a)  if [ "${_RES_APPLY:-0}" = 1 ]; then _RES_CHOICE=a; rc=0; break; fi
          _bvk_invalid; _vp_render_from_top ;;
      __*) ;;
      *)  if [[ "$c" =~ ^[0-9]+$ ]] && (( 10#$c >= 1 && 10#$c <= ${#items[@]} )); then
            n=$(( 10#$c )); _RES_CHOICE="$c"; _RES_PICK="${items[n-1]}"
            if (( stay )); then hl=$(( n - 1 )); shopt -u nocasematch; reload=1; continue; fi    # -k: nothing to open, the same list again (a "=" filter comes back by itself)
            [ -z "$handler" ] && { rc=0; break; }
            p0="$path"
            "$handler" "$c"
            [ "${_BVK_TO_MAIN:-0}" = 1 ] && { rc=2; break; }      # home / go to parent folder: leave the whole screen
            [ "$path" != "$p0" ] && { rc=0; break; }              # a folder hit: you went there, the results are released
            # a file hit: its menu / editor / run is over (u): the SAME results come back, nothing lost.
            # A hit that is gone (deleted / renamed there) drops out; the "(N result(s))" in the header follows.
            # n is a row of what was ON SCREEN (a "=" filter may have narrowed it): find the hit by its path in the full list
            pi=0; for p in "${_RES_LIST[@]}"; do [ "$p" = "$_RES_PICK" ] && break; pi=$(( pi + 1 )); done
            keep=(); gone=0; i=0
            for p in "${_RES_LIST[@]}"; do
              if [ -e "$p" ] || [ -L "$p" ]; then keep+=("$p"); elif (( i < pi )); then gone=$(( gone + 1 )); fi
              i=$(( i + 1 ))
            done
            if (( ${#keep[@]} != ${#_RES_LIST[@]} )); then
              _RES_LIST=("${keep[@]}")
              [[ "$_RES_HDR" =~ \([0-9]+\ results?\) ]] && _RES_HDR="${_RES_HDR/"${BASH_REMATCH[0]}"/($(_bvk_n ${#keep[@]} result))}"
            fi
            (( ${#_RES_LIST[@]} )) || { rc=1; break; }            # nothing left to show: back one step
            hl=$(( pi - gone )); (( hl < 0 )) && hl=0; (( hl >= ${#_RES_LIST[@]} )) && hl=$(( ${#_RES_LIST[@]} - 1 ))
            shopt -u nocasematch; reload=1; continue
          fi
          _bvk_invalid; _vp_render_from_top ;;
    esac
    shopt -u nocasematch
    [ "${_BVK_TO_MAIN:-0}" = 1 ] && { rc=2; break; }
  done
  shopt -u nocasematch
  _xui_leave
  _RES_LIST=(); _RES_NOTE=(); _RES_HDR=""; _RES_APPLY=0; _RES_ROOT=""
  return "$rc"
}
