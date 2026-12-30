#!/usr/bin/env bash
# bashbasicsbyvk_clasp_findreplace.sh — clasp operation "findreplace": the questions and the results of  f  inside an open Google Drive
# ════════════════════════════════════════════════════════════════════════════
#  Why: in a Drive the files are placeholders (Google Docs / Sheets / Slides / Forms are only pointers), so the local engine finds
#  nothing in them.  Here the SAME Find menu (f) asks the SAME questions, plus one more, and an Apps Script does the work inside the
#  Google account of the open Drive (bashbasicsbyvk_clasp.sh runs it; the code is bashbasicsbyvk_clasp_findreplace_code.gs).
#
#  Flow (called by find_menu for the choices 2 3 5 6 while a Drive is open):
#     1. which kinds of files?   .gdoc · .gsheet · .gslides · .gform · .txt · all other editable files   (pick any number)
#     2. the usual questions of the Find & replace settings (where, case, pattern type, whole words), text to find, replace with
#     3. one run in Google over the CURRENT folder (this folder only, or all sub-folders: the same "Where?" question)
#     4. the hits on the shared results screen (_results_view), a replace first shows the preview and  a) Apply to ALL
#  Names are not touched here (the local engine renames Drive items already): choices 1 and 4 stay as they are.
#
#  Needs: bashbasicsbyvk_clasp.sh, find.sh (_find_resolve_options and the shared steps), results.sh (_results_view), gdrive.sh.
# ════════════════════════════════════════════════════════════════════════════

declare -g _CLF_KINDS="" _CLF_ACT=""
declare -ga _CLF_PATHS=()
declare -gA _CLF_ID=() _CLF_N=() _CLF_NOTE=() _CLS=()

# _clasp_fr_flow <2|3|5|6>  — the choice number of the Find menu.   rc 0 finished · 3 u = back to the Find menu · 1 quit
_clasp_fr_flow() {
  local ftype="$1" rc
  case "$ftype" in 2|3) _CLF_ACT=find ;; *) _CLF_ACT=replace ;; esac
  if ! _gd_in_tree "$path"; then echo "❗ This folder is not inside the open Google Drive."; return 3; fi
  if [ "$ftype" = 3 ] || [ "$ftype" = 6 ]; then
    echo "💡 In Google Drive this looks inside the files; for names use the names-only choices."
  fi
  if [ "$_CLF_ACT" = find ]; then
    _find_resolve_options contents _clasp_fr_step_kinds -- _find_step_pattern _clasp_fr_step_results
  else
    _find_resolve_options contents _clasp_fr_step_kinds -- _find_step_pattern _find_step_replacement _clasp_fr_step_preview
  fi
  rc=$?
  _clasp_cleanup
  _find_flow_rc "$rc"
}

# the extra question: which kinds of files.  rc 0 answered · 1 u · 2 q · 3 nothing picked
_clasp_fr_step_kinds() {
  local t="Find in Google Drive"
  [ "$_CLF_ACT" = replace ] && t="Find & replace in Google Drive"
  _CLF_KINDS=""
  _bvk_menu _CLF_KINDS -m -t "$t" -i "🔍" -q "Which kinds of files?" \
    gdoc:".gdoc  Google Docs" gsheet:".gsheet  Google Sheets" gslides:".gslides  Google Slides" gform:".gform  Google Forms" \
    txt:".txt  text files" other:"All other editable files (code, markdown, csv, json, html ...)" \
    || { _mc_unwind && return 2; return 1; }
  [ -n "$_CLF_KINDS" ] || { echo "Nothing selected."; return 3; }
  _CLF_KINDS="${_CLF_KINDS// /,}"
  return 0
}

# _clasp_fr_exec <find|apply> [ONLY-FILE-IDS comma separated]  — one run in Google, over the current folder.  rc 1 = reason printed
_clasp_fr_exec() {
  local mode="$1" only="${2:-}" rel rid params rec=0 ic=0
  _clasp_ready findreplace || return 1
  rel="${_fr_root:-$path}"; rel="${rel#"$_GD_ROOT"}"; rel="${rel#/}"
  rid="$(command rclone config show "$_GD_REMOTE" 2>/dev/null | sed -n 's/^root_folder_id *= *//p' | head -1)"
  [ "$_fo_depth" = rec ] && rec=1
  [ "$_fo_case" = any ] && ic=1
  params="$(python3 "$(_clasp_tool)" req --mode "$mode" --kinds "$_CLF_KINDS" --rel "$rel" --root-id "$rid" --recursive "$rec" \
    --find="${_fr_finds[0]}" --rep="${_fr_reps[0]}" --regex "$_fo_regex" --icase "$ic" --word "$_fo_word" --only "$only")" || return 1
  _clasp_run findreplace "$params" || return 1
  _clasp_fr_load
  return 0
}

# what the run returned → _CLS (numbers) and _CLF_* (one entry per hit, keyed by its path in the mirror)
_clasp_fr_load() {
  local k v id rp kind n note p
  _CLS=(); _CLF_PATHS=(); _CLF_ID=(); _CLF_N=(); _CLF_NOTE=()
  while IFS='=' read -r k v; do [ -n "$k" ] && _CLS[$k]="$v"; done < "$_CL_TMP/stat"
  while IFS=$'\t' read -r id rp kind n note; do
    [ -n "$id" ] || continue
    p="$_GD_ROOT/$rp"
    _CLF_PATHS+=("$p"); _CLF_ID["$p"]="$id"; _CLF_N["$p"]="$n"; _CLF_NOTE["$p"]="$note"
  done < "$_CL_TMP/hits.tsv"
}

# the numbers of the last run in one phrase
_clasp_fr_summary() { printf '%s match(es) in %s file(s)' "${_CLS[occurrences]:-0}" "${_CLS[hits]:-0}"; }

# _clasp_fr_results_fill HEADER — hands the hits to the shared results screen (DATA only: nothing is drawn here, →P3)
_clasp_fr_results_fill() {
  local p n dn miss=0 listed=0
  local -A seen=()
  _RES_LIST=(); _RES_NOTE=(); _RES_ROOT="${_fr_root:-$path}"; _RES_HDR="$1"
  for p in "${_CLF_PATHS[@]}"; do          # a hit in a folder the mirror has not listed yet: list that folder once, so the row opens
    [ -e "$p" ] && continue
    dn="${p%/*}"
    [ -n "${seen[$dn]:-}" ] || [ "$listed" -ge 15 ] && continue
    seen["$dn"]=1; listed=$((listed + 1)); _gd_sync "$dn" force >/dev/null 2>&1
  done
  for p in "${_CLF_PATHS[@]}"; do
    if [ -e "$p" ]; then
      _RES_LIST+=("$p")
      n="${_CLF_N[$p]}"
      _RES_NOTE["$p"]="($n match$([ "$n" = 1 ] || echo es))${_CLF_NOTE[$p]:+  ${_CLF_NOTE[$p]}}"
    else
      miss=$((miss + 1))
    fi
  done
  [ "$miss" -gt 0 ] && echo "📜  $(_bvk_n $miss hit) not in the local list yet (press rf, then look in their folders)."
  return 0
}

# warnings the person must not miss: files that were skipped or could not be read / changed
_clasp_fr_notes() {
  local n p w
  n="${_CLS[skipped]:-0}"
  if [ "$n" -gt 0 ]; then
    echo "📜  $(_bvk_n $n file) skipped:"
    while IFS=$'\t' read -r p w; do echo "      $p: $w"; done < <(head -3 "$_CL_TMP/skipped.tsv")
  fi
  n="${_CLS[errors]:-0}"
  if [ "$n" -gt 0 ]; then
    echo "❗ $(_bvk_n $n file) could not be read or changed:"
    while IFS=$'\t' read -r p w; do echo "      $p: $w"; done < <(head -3 "$_CL_TMP/errors.tsv")
  fi
  return 0
}

# Find (choices 2 3): run and list the hits.  u = back to the question before (the text to find)
_clasp_fr_step_results() {
  local pat="$_fo_pat"
  _fr_finds=("$pat"); _fr_reps=("")
  echo "⏳ Searching Google Drive…"
  _clasp_fr_exec find || return 0
  if [ "${_CLS[hits]:-0}" -eq 0 ]; then echo "No results."; _clasp_fr_notes; return 0; fi
  _clasp_fr_notes
  _clasp_fr_results_fill "🔍 find: $pat  ($(_bvk_n ${#_CLF_PATHS[@]} result))"
  _results_view -p handle_selection             # the same screen "==" gives: a number opens that hit (file: its menu)
  case $? in 1) return 1 ;; 2) return 2 ;; esac
  return 0
}

# Find & replace (choices 5 6): preview, choose what to apply (a row = that file only, a = all), apply.  u = back to "Replace with:"
_clasp_fr_step_preview() {
  local pat="$_fo_pat" rep="$_fo_rep" only=""
  _fr_finds=("$pat"); _fr_reps=("$rep")
  if [ "$find_confirm_mode" != direct ]; then
    echo "⏳ Looking in Google Drive…"
    _clasp_fr_exec find || return 0
    if [ "${_CLS[hits]:-0}" -eq 0 ]; then echo "No matches found."; _clasp_fr_notes; return 0; fi
    _clasp_fr_notes
    _clasp_fr_results_fill "🔍 find: $pat → $rep  ($(_clasp_fr_summary))"
    _RES_APPLY=1                                 # the preview rows ARE the numbered choices; a) Apply to ALL joins the standard keys
    _results_view
    case $? in 1) return 1 ;; 2) return 2 ;; esac
    case "$_RES_CHOICE" in
      a|A) ;;
      *)   only="${_CLF_ID[$_RES_PICK]:-}"; [ -n "$only" ] || { echo "Nothing was changed."; return 0; } ;;
    esac
  fi
  echo "⏳ Applying in Google Drive…"
  _clasp_fr_exec apply "$only" || return 0
  _clasp_fr_notes
  if [ "${_CLS[hits]:-0}" -gt 0 ]; then
    echo "💫 Replaced $(_bvk_n ${_CLS[occurrences]:-0} occurrence) in $(_bvk_n ${_CLS[hits]} file) in Google Drive."
    echo "   Google keeps each file's version history: File → Version history brings the old text back."
    # text files changed in Google: the mirror's size and date are stale until the folder is listed again
    if [ "${_CLS[kind_txt]:-0}" -gt 0 ] || [ "${_CLS[kind_other]:-0}" -gt 0 ]; then _gd_refresh >/dev/null 2>&1; fi
  else
    echo "Nothing was changed."
  fi
  return 0
}
