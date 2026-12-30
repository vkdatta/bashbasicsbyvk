#!/usr/bin/env bash
# bashbasicsbyvk_adf_filter.sh
# adf-staging='file/filter/filter.selected.items'  and  'file/filter/filter.select.items.csv'
# ════════════════════════════════════════════════════════════════════════════
#  ADF — filter.selected.items · filter.select.items.csv
#  Choose WHERE the = / == filters search.  The chosen folders and files become the filter scope: from then on a query looks ONLY inside them
#  (a folder is searched through, a file is matched by its own name), not at every item of the folder on screen.  Two ways to choose, like every
#  other file action:
#    filter.selected.items      the items picked with the .s commands (named sets too)
#    filter.select.items.csv    a CSV file, col1 = filename or absolute path
#  The scope stays on until it is cleared: run either action again and pick Clear.  The exclude list (xl) still applies inside the scope.
#  Reuses: _fx_sel_need (adf_selection.sh), open_csv_menu / _csv_resolve_report (csv.sh), _sel_summary, _filter_scope_* (filter.sh).
# ════════════════════════════════════════════════════════════════════════════

# While a scope is on: Set a new one, or Clear it.  rc 0 = go on and choose the new paths; rc 1 = done (cleared, or backed out).
_fx_adf_filter_ask() {
  local what
  _filter_scope_on || return 0
  _bvk_menu what -t "Filter scope is on (${#_FILTER_SCOPE[@]} paths)" -i "🔍" -n \
    "s:Choose a new scope" "c:Clear it (filters search everywhere again)" || return 1
  case "$what" in
    c) _filter_scope_clear; echo "💫 Filter scope cleared: = and == search the folder on screen again"; return 1 ;;
    s) return 0 ;;
  esac
  return 1
}

# _fx_adf_filter_scope PATH...   set the scope and say what it means
_fx_adf_filter_scope() {
  _filter_scope_set "$@"
  if _filter_scope_on; then
    echo "🔍 Filter scope: $(_bvk_n ${#_FILTER_SCOPE[@]} path). = and == now search ONLY inside them, wherever you are."
    echo "   Clear it: fx > file > filter, same action, then Clear."
  else
    echo "❌ None of those paths exists — the filters search everywhere as before."
  fi
}

_fx_adf_filter_selected() {
  local -a sel=()
  _fx_adf_filter_ask || return 0
  _fx_sel_need || return
  _sel_summary sel "🔍 Filter will search only in"
  _fx_adf_filter_scope "${sel[@]}"
}

_fx_adf_filter_select_csv() {
  _fx_adf_filter_ask || return 0
  open_csv_menu || return
  [ -z "$csv_file" ] && return
  _csv_resolve_report "Filter will search only in" || return
  _fx_adf_filter_scope "${selected_items[@]}"
}

_fx_adf_register_fx "filter.selected.items" "_fx_adf_filter_selected"
_fx_adf_register_fx "filter.select.items.csv" "_fx_adf_filter_select_csv"
