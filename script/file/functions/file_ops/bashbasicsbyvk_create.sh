create_files() { _create_names file "File" "Enter filenames (separated by ,): "; }
create_dirs() { _create_names dir "Folder" "Enter folder names (separated by ,): "; }

_create_names() {               # KIND(file|dir) NOUN PROMPT
  local kind=$1 noun=$2 list name newname made skipped=0
  local -a names=()
  _bvk_read list "$3" || return 3     # u = back to Create:
  IFS=',' read -ra names <<< "$list"
  _ov_begin
  for name in "${names[@]}"; do
    name="${name#"${name%%[![:space:]]*}"}"; name="${name%"${name##*[![:space:]]}"}"
    [ -n "$name" ] && _OV_PLAN+=("$path/$name")
  done
  for name in "${names[@]}"; do
    name="${name#"${name%%[![:space:]]*}"}"; name="${name%"${name##*[![:space:]]}"}"      # "a, b" makes "a" and "b", not "a" and " b"
    [ -z "$name" ] && continue
    if _bvk_name_too_long "$name"; then _bvk_name_refuse "$name" "$noun"; skipped=$((skipped+1)); continue; fi
    _ov_resolve "$path/$name" "$kind" || continue
    newname="${_OV_TARGET##*/}"; made=0
    if [ "$kind" = dir ]; then mkdir -p -- "$path/$newname" 2>/dev/null || made=1
    else touch -- "$path/$newname" 2>/dev/null || made=1; fi
    _ov_done "$made"
    if [ "$made" = 0 ]; then echo "💫 Created ${noun,,}: $newname"
    else echo "🔴 Could not create ${noun,,}: $newname (no permission, or the folder is read-only)"; fi
  done
  _dsize_invalidate 2>/dev/null
  [ "$skipped" -gt 0 ] && echo " $skipped ${noun,,}(s) not created because their names exceed 255 bytes (the accepted standard)."
  return 0
}

handle_create() {
  local rc
  while true; do
    _mc_select cr "Create:" "New folders" "New files" || return $(( $? == 2 ? 1 : 0 ))
    case "$cr" in
      1) create_dirs ;;
      2) create_files ;;
      *) _bvk_invalid ;;
    esac
    rc=$?
    _mc_unwind && return 1
    [ "$rc" -eq 3 ] && continue                  # u at the name prompt: the Create: menu again
    return "$rc"
  done
}
