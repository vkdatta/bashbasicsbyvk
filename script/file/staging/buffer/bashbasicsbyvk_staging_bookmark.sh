
# Apply: create a .swlink file at $dest for every path in $file.
# _swlink_write is defined in bashbasicsbyvk_track.sh and is always
# sourced before this is called.
# $3 = names-csv: only those named sets (d- set1).
staging_bookmark_apply() {
  local file="$1" dest="$2"

  local -a list=()
  _sp_load_apply list "$file" "${3:-}"
  [ ${#list[@]} -eq 0 ] && return 0

  local -a live=()
  local missing=0 p
  for p in "${list[@]}"; do
    if [ -e "$p" ]; then
      live+=("$p")
    else
      missing=$((missing+1))
      echo "  🔴  Skipping missing item (no longer exists): $p"
    fi
  done

  if [ ${#live[@]} -eq 0 ]; then
    echo "📜  Bookmark buffer had no valid items to apply"
    return 0
  fi

  echo "🔧 Creating bookmark links ($(_bvk_n ${#live[@]} item)) → $dest"
  local ovrc
  _ov_begin
  for p in "${live[@]}"; do _OV_PLAN+=("$dest/${p##*/}.swlink"); done
  for p in "${live[@]}"; do
    local display_name
    display_name=$(basename "$p")
    mkdir -p -- "$dest" 2>/dev/null
    _ov_resolve "$dest/${display_name}.swlink" file; ovrc=$?          # Settings > Others > Overrides
    (( ovrc == 2 )) && { echo "🚫 Cancelled"; return 1; }
    (( ovrc == 1 )) && continue
    _swlink_write "$dest" "$p" "$display_name" "$_OV_TARGET" >/dev/null; _ov_done $?
    echo "  🔖 Bookmarked: $display_name  →  $p"
  done
}
