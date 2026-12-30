
# ─────────────────────────────────────────────
#  handle_staging_map  —  p- prefix entry point
#
#  Syntax (mirrors c- / m- / s- conventions):
#
#    p-a          Create path of ALL items in current view
#    p-1,6        Create path for items 1 and 6 only
#    p-1-5        Create path for items 1 through 5
#    p-a-1,6      Create path for ALL items EXCEPT 1 and 6
#    p-a-1-5,7    Create path for ALL items EXCEPT 1–5 and 7
#
#  Before the tree is built the app asks how many levels to print (only when a
#  folder is among the items):  0 = the items themselves, 1 = + their direct
#  children, 2 = + the next level ... any whole number; a = all levels.
#  A wrong answer is asked again; u = back, nothing is printed.
#
#  After generating the tree, the user chooses:
#    1) Copy to clipboard
#    2) Save to txt file
# ─────────────────────────────────────────────

handle_staging_map() {
  local raw="$1"         # the full token typed by the user, e.g. "p-a" or "p-1,6"
  local itemlist="${raw:2}"   # strip leading "p-"

  # ── Guard: need something after p-
  if [ -z "$itemlist" ]; then
    echo "🔴  Usage:"
    echo "     p-a          → map all items"
    echo "     p-1,6        → map items 1 and 6"
    echo "     p-1-5        → map items 1 through 5"
    echo "     p-a-1,6      → map all items EXCEPT 1 and 6"
    return 0
  fi

  # ── Guard: imaginary mode has no direct indices
  if $imaginary_mode; then
    echo "🔴  Too many items to index directly — narrow the view (group filter or fs) before using p- shortcuts."
    return 0
  fi

  # ── Resolve which items to map
  local -a target_paths=()

  if [ "$itemlist" = "a" ]; then
    # p-a → all items
    target_paths=("${items[@]}")

  elif [[ "$itemlist" =~ ^a-(.+)$ ]]; then
    # p-a-<exclusions> → all except
    local excl_spec="${BASH_REMATCH[1]}"
    local indices
    indices=($(_sp_parse_all_except "$excl_spec" "${#items[@]}"))
    if [ ${#indices[@]} -eq 0 ]; then
      echo "❌ All-except filter excluded every item (spec: '$excl_spec')"
      return 0
    fi
    for idx in "${indices[@]}"; do
      target_paths+=("${items[$((idx-1))]}")
    done

  else
    # p-<list>  →  explicit selection
    local indices
    indices=($(parse_selection "$itemlist" "${#items[@]}"))
    if [ ${#indices[@]} -eq 0 ]; then
      echo "❌ No valid item numbers in '$itemlist'"
      return 0
    fi
    for idx in "${indices[@]}"; do
      target_paths+=("${items[$((idx-1))]}")
    done
  fi

  if [ ${#target_paths[@]} -eq 0 ]; then
    echo "❌ No items resolved — nothing to map"
    return 0
  fi

  _map_run "${target_paths[@]}"
}

#  _map_run <path>...   THE one map flow: p-, fx map.selected.items and fx map.select.items.csv all end here
#    1) asks how many levels (only when a folder is among the paths)  2) builds the tree  3) copy / save (_map_deliver)
_map_run() {
  local _MAP_DEPTH=""            # read by _map_generate_for_paths; empty = every level
  local _mp_item _mp_dirs=0
  for _mp_item in "$@"; do [ -d "$_mp_item" ] && { _mp_dirs=1; break; }; done
  if [ "$_mp_dirs" = 1 ]; then
    _map_ask_levels || return 0
  fi
  local map_output
  map_output=$(_map_generate_for_paths "$@")
  _map_deliver "$map_output"
}

#  _map_ask_levels   asks how many levels to print and sets _MAP_DEPTH (the caller's local)
#    0, 1, 2 ... any whole number = that many levels below each folder · a = all levels
#    anything else is refused and asked again; u / q / EOF = rc 1 (nothing is printed)
_map_ask_levels() {
  local _ml_ans
  echo
  echo "🌳 How many levels shall be printed?"
  echo "   0 = only the items themselves · 1 = plus what is directly inside · 2 = one more level ... · a = all levels"
  while true; do
    _bvk_read _ml_ans "Levels (0, 1, 2 ... or a): " || return 1
    _ml_ans="${_ml_ans//[[:space:]]/}"
    case "$_ml_ans" in
      a|A) _MAP_DEPTH=""; return 0 ;;
      *[!0-9]*|"") echo "❌ '$_ml_ans' is not valid — type a whole number from 0 up, or a for all levels." ;;
      *)
        _ml_ans="${_ml_ans#"${_ml_ans%%[!0]*}"}"            # 007 → 7, 000 → empty
        _ml_ans="${_ml_ans:-0}"
        if [ "${#_ml_ans}" -gt 9 ]; then _MAP_DEPTH=""      # deeper than any real folder tree: same as all
        else _MAP_DEPTH="$_ml_ans"; fi
        return 0 ;;
    esac
  done
}

#  _map_deliver <map-text>
#  Shared output step (p-, fx map.select.items.csv, fx map.selected.items):
#    1) Copy to clipboard   2) Save to txt file
_map_deliver() {
  local map_output="$1" suggest="${2:-}"
  echo
  local choice
  _mc_select choice "" "Copy to clipboard" "Save to txt file" || return $(( $? == 2 ? 1 : 0 ))
  _map_put "$choice" "$map_output" "$suggest"
}

# _map_put 1|2 TEXT [NAME]   1 = clipboard · 2 = txt file
_map_put() {
  local choice="$1" map_output="$2" suggest="${3:-}"
  case "$choice" in
    1)
      printf "%s" "$map_output" | bashbasicsbyvk_copy
      if [ -n "$suggest" ]; then echo "💫 Copied to clipboard"; else echo "💫 Map copied to clipboard"; fi
      ;;
    2)
      local filename
      if [ -n "$suggest" ]; then
        _bvk_read filename "Enter file name [$suggest]: " || return      # u = back, never "use the suggestion"
        filename="${filename:-$suggest}"
      else
        _bvk_read filename "Enter file name: " || return   # chain-ok: other branch of an if
      fi
      if [ -z "$filename" ]; then
        echo "🚫 Cancelled — no file name entered."
      elif _bvk_name_too_long "$filename"; then
        _bvk_name_refuse "$filename" "File"
      else
        local target="$path/$filename"
        case "$filename" in /*) target="$filename" ;; "~"/*) target="$HOME/${filename#\~/}" ;; esac
        local _mrc; _ov_begin; _ov_resolve "$target" file; _mrc=$?          # Settings > Others > Overrides
        case "$_mrc" in 1|2) return 0 ;; esac
        target="$_OV_TARGET"
        if [ -n "$suggest" ]; then printf "%s\n" "$map_output" > "$target"; else printf "%s" "$map_output" > "$target"; fi
        _ov_done $?
        if [ -n "$suggest" ]; then echo "💫 Saved as $target"; else echo "💫 Map saved as $target"; fi
      fi
      ;;
    *)
      _bvk_invalid
      ;;
  esac
}

#  Internal: generate the tree text for the
#  given list of absolute paths.
#
#  Strategy:
#    • For directory entries, recurse with `find` (same as the old mapper)
#    • For file entries, just list the basename
#    • Results are printed under a header showing the target dir
#    • _MAP_DEPTH (set by p-, see _map_ask_levels): how many levels below each
#      folder to print; empty / unset = every level

_map_generate_for_paths() {
  local -a paths=("$@")
  local output=""

  for p in "${paths[@]}"; do
    local bn="${p##*/}"

    if [ -d "$p" ]; then
      # Directory → recursive tree rooted at this entry
      local subtree
      subtree=$(
        cd "$p" || exit
        local -a find_args=(".")
        [ -n "${_MAP_DEPTH:-}" ] && find_args+=(-maxdepth "$_MAP_DEPTH")
        $show_hidden_files || find_args+=(-not -path '*/.*')
        find "${find_args[@]}" | sed \
          -e '1d' \
          -e 's|^\./||' \
          -e 's|[^/]*/|│   |g' \
          -e 's|│   \([^│]\)|├── \1|'
      )
      if [ -n "$subtree" ]; then
        output+="${bn}/${subtree:+$'\n'$subtree}"$'\n'
      else
        output+="${bn}/"$'\n'
      fi
    else
      # Plain file → just its name
      output+="${bn}"$'\n'
    fi
  done

  # Trim trailing newline
  printf "%s" "${output%$'\n'}"
}
