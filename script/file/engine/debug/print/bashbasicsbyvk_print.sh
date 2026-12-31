#!/usr/bin/env bash
# ============================================================
#  PRINT  —  "what is on my screen right now?"  as plain text
#
#  Typed at any prompt:   p      (p-N is something else: the project map of a path)
#  gives the screen exactly as the last menu drew it (header, rows, footer, the "Select:" line)
#  and offers the same two options as  p- :  1) copy to clipboard   2) save as txt
#
#  How it works
#  ------------
#  Every menu is drawn by ONE of four code paths, and each keeps a copy of what it just drew:
#     _vp_emit          the viewport (main list, switch, fx, upgrade, rules, api, smart menus …)
#     _st_draw          the Settings / Home screens
#     echo / printf     plain text printed between menus (recorded by the smart-menu layer)
#     the prompt line   "Select:" or the text of a question
#  Nothing is copied while you navigate: the copy is a single variable assignment per redraw.
#  The ANSI colour / cursor codes are stripped only when  p  is typed.
# ============================================================

_BVK_SCR_RAW=""        # the last frame a menu drew (with its escape codes)
_BVK_SCR_EXTRA=""      # plain output printed after that frame (messages, a question's text)
_BVK_SCR_PROMPT=""     # the prompt line that was waiting for the answer, e.g. "Select:"

# escape codes / cursor moves / carriage returns → plain text
_bvk_scr_plain() {
  local esc=$'\033'
  printf '%s' "$1" | sed -E \
    -e "s#${esc}\\][^${esc}]*(${esc}\\\\|\\x07)##g" \
    -e "s#${esc}\\[[0-9;?<=>]*[ -/]*[@-~]##g" \
    -e "s#${esc}[()][0-9A-Za-z]##g" \
    -e 's/.*\r//' 2>/dev/null
}

# the screen as plain text (stdout)
_bvk_scr_text() {
  local body extra prompt
  body="$(_bvk_scr_plain "$_BVK_SCR_RAW")"
  extra="$(_bvk_scr_plain "$_BVK_SCR_EXTRA")"
  prompt="${_BVK_SCR_PROMPT%"${_BVK_SCR_PROMPT##*[![:space:]]}"}"
  [ -n "$prompt" ] || prompt="Select:"
  # trailing blank lines are noise
  body="${body#"${body%%[![:space:]]*}"}"
  body="${body%"${body##*[![:space:]]}"}"
  extra="${extra%"${extra##*[![:space:]]}"}"
  extra="${extra#"${extra%%[![:space:]]*}"}"
  printf '%s\n' "$body"
  [ -n "$extra" ] && printf '%s\n' "$extra"
  printf '%s\n' "$prompt"
}

# the list rows alone → stdout.  visible = the rows on screen · all = also the ones scrolled away
_bvk_scr_rows() {
  local r i lo hi
  if [ -n "${_BVK_SCR_VP:-}" ] && [ "$_BVK_SCR_RAW" = "$_BVK_SCR_VP" ]; then
    lo=${_BVK_SCR_LO:-1}; hi=${_BVK_SCR_HI:-0}
    [ "$1" = all ] && { lo=1; hi=${_vp_R:-0}; }
    for (( r=lo; r<=hi; r++ )); do
      i=$r
      if (( ${_vp_gv:-0} )); then i="${_gv_row[$((r-1))]}"; [[ "$i" == H* ]] && { _bvk_scr_plain "${i:1}"; echo; continue; }; fi
      if [ -n "${_vp_rowtext_fn:-}" ]; then _vp_rowtext_run "$i"
      elif [ "${_vp_mode:-}" = imaginary ]; then _vp_line="${imaginary_lines[$((i-1))]}"
      else
        if ${_vp_lazy_rows:-false} && declare -F _load_window >/dev/null 2>&1; then _load_window "$i"; fi
        _item_line_text_v "$i"; _vp_line="$_ilt_out"
      fi
      _vp_mark_sel "$i" && _vp_line="$_smk_out"
      _bvk_scr_plain "$_vp_line"; echo
    done
  else                                   # a screen without a scrolling viewport: its numbered rows
    _bvk_scr_plain "$_BVK_SCR_RAW" | grep -E '^[+ ]*[0-9]+[.)] '
  fi
}

# the capture menu: three things to take, two places to put each
_bvk_scr_menu() {
  local ans n text
  while true; do
    _mc_header ""
    _mc_group "Entire Menu";                           isDisplayOption _tpl_row 1 "Copy to clipboard"; isDisplayOption _tpl_row 2 "Save to txt file"
    _mc_group "Entire Menu Lists excluding scrolls";   isDisplayOption _tpl_row 3 "Copy to clipboard"; isDisplayOption _tpl_row 4 "Save to txt file"
    _mc_group "Entire Menu Lists including scrolls";   isDisplayOption _tpl_row 5 "Copy to clipboard"; isDisplayOption _tpl_row 6 "Save to txt file"
    _mc_footer_std
    _mc_read ans "${_TPL_ACCEPTOR:-Select:} " || return 0
    case "$ans" in
      [1-6]) break ;;
      u|q|h) _mc_nav "$ans"; return 0 ;;
      *) _bvk_invalid ;;
    esac
  done
  n=$ans
  case $n in 1|2) text="$1" ;; 3|4) text="$(_bvk_scr_rows visible)" ;; *) text="$(_bvk_scr_rows all)" ;; esac
  [ -n "$text" ] || { echo "📜  This screen has no list rows."; return 0; }
  declare -F _lm_need >/dev/null && _lm_need bashbasicsbyvk_staging_map.sh
  _map_put "$(( (n - 1) % 2 + 1 ))" "$text" "bvk-screen-$(date +%Y%m%d-%H%M%S).txt"
}

# `print` — capture, then copy / save
bvk_print_cmd() {
  declare -F _lt_tool_begin >/dev/null 2>&1 && _lt_tool_begin
  local text lines
  text="$(_bvk_scr_text)"
  lines=$(printf '%s\n' "$text" | wc -l)
  builtin printf '📸 Captured the screen (%s lines)\n' "${lines//[[:space:]]/}"
  declare -F _sm_reset >/dev/null 2>&1 && _sm_reset
  _bvk_scr_menu "$text"
  declare -F _lt_tool_end >/dev/null 2>&1 && _lt_tool_end
  return 0
}
