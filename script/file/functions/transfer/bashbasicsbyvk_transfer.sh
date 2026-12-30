_GCLOUD_SOCKET=""
_GCLOUD_SSH_HOST=""
_GCLOUD_SSH_PORT=""
_GCLOUD_SSH_USER=""
_GCLOUD_SSH_KEY=""

_gcloud_init_master() {
  if [ -n "$_GCLOUD_SOCKET" ] && ssh -O check -o ControlPath="$_GCLOUD_SOCKET" dummy 2>/dev/null; then
    return 0
  fi

  echo "⛅ Connecting to Cloud Shell (one-time)..."

  local raw_ssh_cmd
  raw_ssh_cmd=$(gcloud cloud-shell ssh --authorize-session --dry-run 2>/dev/null | tail -1)

  if [ -z "$raw_ssh_cmd" ]; then
    echo "❌ Could not determine SSH connection details"
    return 1
  fi

  local _tmp_dir="${TMPDIR:-${PREFIX:-}/tmp}"
  _GCLOUD_SOCKET="${_tmp_dir}/gcloud_cm_$(date +%s).sock"

  _GCLOUD_SSH_HOST=$(echo "$raw_ssh_cmd" | grep -oP '(?<=@)[^ ]+')
  _GCLOUD_SSH_PORT=$(echo "$raw_ssh_cmd" | grep -oP '(?<=-p )\d+')
  _GCLOUD_SSH_USER=$(echo "$raw_ssh_cmd" | grep -oP '\w+(?=@)')
  _GCLOUD_SSH_KEY=$(echo "$raw_ssh_cmd" | grep -oP '(?<=-i )[^ ]+')

  [ -z "$_GCLOUD_SSH_PORT" ] && _GCLOUD_SSH_PORT=22

  ssh -fNM \
    -o ControlMaster=yes \
    -o ControlPath="$_GCLOUD_SOCKET" \
    -o ControlPersist=120 \
    -o ServerAliveInterval=5 \
    -o ServerAliveCountMax=24 \
    -o TCPKeepAlive=yes \
    -o IPQoS=throughput \
    -o GSSAPIAuthentication=no \
    -o Compression=yes \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -o LogLevel=ERROR \
    -o ConnectTimeout=15 \
    ${_GCLOUD_SSH_KEY:+-i "$_GCLOUD_SSH_KEY"} \
    -p "$_GCLOUD_SSH_PORT" \
    "$_GCLOUD_SSH_USER@$_GCLOUD_SSH_HOST" 2>/dev/null

  if [ $? -ne 0 ]; then
    echo "❌ ControlMaster failed to start"
    _GCLOUD_SOCKET=""
    return 1
  fi

  echo "💫 SSH tunnel established"
  return 0
}

_gcloud_cmd() {
  if [ -n "$_GCLOUD_SOCKET" ] && ssh -O check -o ControlPath="$_GCLOUD_SOCKET" dummy 2>/dev/null; then
    ssh \
      -o ControlMaster=no \
      -o ControlPath="$_GCLOUD_SOCKET" \
      -o StrictHostKeyChecking=no \
      -o UserKnownHostsFile=/dev/null \
      -o LogLevel=ERROR \
      ${_GCLOUD_SSH_KEY:+-i "$_GCLOUD_SSH_KEY"} \
      -p "$_GCLOUD_SSH_PORT" \
      "$_GCLOUD_SSH_USER@$_GCLOUD_SSH_HOST" "$1" 2>/dev/null
  else
    gcloud cloud-shell ssh --authorize-session \
      --ssh-flag="-o ServerAliveInterval=5" \
      --ssh-flag="-o ServerAliveCountMax=24" \
      --ssh-flag="-o TCPKeepAlive=yes" \
      --ssh-flag="-o IPQoS=throughput" \
      --ssh-flag="-o GSSAPIAuthentication=no" \
      --ssh-flag="-o Compression=yes" \
      --ssh-flag="-o StrictHostKeyChecking=no" \
      --ssh-flag="-o UserKnownHostsFile=/dev/null" \
      --ssh-flag="-o LogLevel=ERROR" \
      --ssh-flag="-o ConnectTimeout=15" \
      --command "$1" 2>/dev/null
  fi
}

_in_selection() {
  local item="$1"; shift
  # 'existing' MUST be local. Bash uses dynamic scoping, so without this the
  # loop writes into any caller variable of the same name -- _sp_append() in
  # bashbasicbyvk_staging.sh keeps its buffer in `local -a existing`, and
  # this loop was silently overwriting existing[0] on every call, dropping the
  # first staged item whenever 3+ items were staged at once.
  local existing
  for existing in "$@"; do
    [[ "$existing" == "$item" ]] && return 0
  done
  return 1
}

nav_last_browsed_path=""

# The selection review is the shared MC-04 template (menuchrome.sh: _mc_review): title, rows in the body, c) Confirm / x) Remove
# + the standard u q h cc in the FOOTER, prompt "Select:".   Returns  0 confirmed · 1 back · 2 quit (_BVK_TO_MAIN is up) · 3 cancelled.
# The caller MUST look at the status: q used to come back as a plain 1 ("back"), the navigator drew itself again and the
# smart-loading bar ran for the whole redraw.
_view_selections_menu() { _mc_review "$1"; }

# _nav_review_leave <rc of _view_selections_menu>  → 0 = the navigator must return now (rc for the caller in $_nav_leave_rc)
_nav_review_leave() {
  case "$1" in
    0) _nav_leave_rc=0; return 0 ;;     # confirmed
    2|3) _nav_leave_rc=1; return 0 ;;   # quit / cancelled: unwind, never draw the navigator again
  esac
  return 1                              # back: stay in the navigator
}

# ── input helpers shared by the local and the gcloud navigator
# THE prefix convention of every "pick items / go inside" list (the transfer navigators, and the fx <action>.selected.items picker):
#     5        a folder → go INSIDE it · a file → select it
#     s-5      SELECT the item (a folder is taken whole, not entered)
#     s-a      select everything on the list          s-a-1,2,3-10   everything except those      s-6,7-9 · s-2-4   several
#     1,3 · 2-4   (no prefix) also select several
# _nav_parse_select <typed>  → is_select (true when it starts with s-, or has a , or - : "pick several") and cleaned_input (the typed text
# without the s-) in the CALLER's variables.  The caller checks cleaned_input with _nav_sel_ok and expands it with _nav_sel_expand.
_nav_parse_select() {
  is_select=false; cleaned_input="$1"
  if [[ "${1,,}" =~ ^s-(.*)$ ]]; then is_select=true; cleaned_input="${BASH_REMATCH[1]}"
  elif [[ "$1" =~ [,\-] ]]; then is_select=true; fi
  return 0
}
# _nav_sel_ok <cleaned>  → 0 when it is a row list  3 · 1,3-5 · a · a-1,2   (a number, a range, a list, or all / all-except)
_nav_sel_ok() { [[ "${1,,}" =~ ^([0-9,\-]+|a(-[0-9,\-]+)?)$ ]]; }
# _nav_sel_expand <cleaned> <count>  → prints the picked row numbers, one line "1 3 4 5"  (a = all · a-1,2 = all except 1 and 2 · else parse_selection)
_nav_sel_expand() {
  local s="${1,,}"
  if   [ "$s" = a ];           then seq 1 "$2" | tr '\n' ' '; echo
  elif [[ "$s" =~ ^a-(.+)$ ]]; then _sp_parse_all_except "${BASH_REMATCH[1]}" "$2"
  else                              parse_selection "$s" "$2"; fi
}
# _nav_index_ok <typed> <count>  → 0 when <typed> is a row number 1..<count>
_nav_index_ok() { [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le "$2" ]; }

# _nav_add_range <cleaned-input like "1,3-5"> <items-array> <selected-array> [<dir>]
# The multi-select of both navigators (local and GCloud): appends every picked item that is not selected yet to <selected-array>
# and prints the summary.  With <dir> the stored path is  <dir>/<item without its trailing />  (GCloud: names are relative), else the item itself.
_nav_add_range() {
  local -n _ar_items="$2" _ar_sel="$3"
  local indices idx item added=0 skipped=0 refused=0 msg
  indices=($(_nav_sel_expand "$1" "${#_ar_items[@]}"))
  if [ ${#indices[@]} -eq 0 ]; then echo "🔴  No valid numbers"; return 0; fi
  for idx in "${indices[@]}"; do
    item="${_ar_items[$((idx-1))]}"
    [ $# -ge 4 ] && item="$4/${item%/}"
    if [ -n "${_PF_ACTIVE:-}" ] && ! _pf_allows "$item"; then     # a python filepicker call: its allow / block rules (pickfilter.sh)
      refused=$((refused+1))
    elif _in_selection "$item" "${_ar_sel[@]}"; then
      skipped=$((skipped+1))
    else
      _ar_sel+=("$item")
      added=$((added+1))
    fi
  done
  msg="➕ Added $(_bvk_n $added item)"
  [ $skipped -gt 0 ] && msg="$msg (skipped $(_bvk_n $skipped duplicate))"
  [ $refused -gt 0 ] && msg="$msg (not allowed here: $refused)"
  echo "$msg — total selected: ${#_ar_sel[@]}  (v to review)"
}

# The picker lists a folder EXACTLY like the main list does (o): mode priority ⭐ favourites > 📂 big-folder groups > 📁 normal, with  fs  (show every item),
# ns  (pause / resume favourite mode),  fa  (add favourites)  and  u  peeling the typed group letters one by one.  It reuses the main list's own functions
# (_fav_begin, _fav_build_items, handle_force_show_guarded, handle_normal_show, handle_fav_add), which read $path / $force_show / $items / $imaginary_mode:
# the wrapper gives them the picker's folder in LOCAL copies, so the main list's own state is never touched.
local_navigator() {
  local path="$PWD" force_show=false imaginary_mode=false total=""                 # shadows of the main list's globals (dynamic scope), gone on return
  local _ln_ns="${_ns_on:-false}" _ln_lp="${_fav_last_path:-}" _ln_rc
  _fav_last_path=""                                                                 # a new visit: favourite mode starts on in every folder
  _local_navigator_run "$@"; _ln_rc=$?
  _ns_on="$_ln_ns"; _fav_last_path="$_ln_lp"
  _fav_on=false; _fav_has=false; _fav_banner=""; _FAV_LABEL=()                       # the main list runs _fav_begin again on its next turn
  return "$_ln_rc"
}

# fs / ns / fa typed in the picker.  Runs on the picker's own folder: it reads and sets the nav_* locals of _local_navigator_run (dynamic scope) and
# hands the main list's handlers the picker's list.  rc 0 = it was one of the three (the loop draws again), 1 = not ours.
_nav_mode_cmd() {
  case "$1" in
    fs|FS)
      force_show="$nav_force_show"; imaginary_mode="$nav_imaginary"
      handle_force_show_guarded; nav_force_show="$force_show"
      [ "$nav_force_show" = true ] && nav_prefix="" ;;
    ns|NS) handle_normal_show ;;
    fa|FA|fa\ *|FA\ *)
      items=("${nav_items[@]}"); imaginary_mode="$nav_imaginary"
      handle_fav_add "fa${1:2}" ;;
    *) return 1 ;;
  esac
  return 0
}

_local_navigator_run() {
  local mode="$1"
  local start_path="${2:-$HOME}"
  local nav_path="$start_path"
  local nav_prefix=""
  local nav_force_show=false
  local -a items=()                                               # the builders fill $items: keep the main list's own array out of it
  nav_result_path=""
  nav_selected_items=()

  while true; do
    nav_last_browsed_path="$nav_path"
    path="$nav_path"; force_show="$nav_force_show"; imaginary_mode=false
    local nav_fav=false
    if declare -F _fav_begin >/dev/null 2>&1; then
      total=$(count_items_in_path "$nav_path" 2>/dev/null)
      _fav_begin                                                  # sets _fav_on / _fav_banner / _FAV_LABEL for this folder
      _fav_banner="${_fav_banner//   sw → ⭐ tab = manage/}"       # sw does not exist inside the picker
      $_fav_on && nav_fav=true
    fi
    # ONE pick screen (browse.sh): the same header, rows, icons and 🔒 marks as the folder view
    if [ "$mode" == "source" ]; then _pick_header -s ${_PF_NOUN:+-n "$_PF_NOUN"} "Items" "${_PF_JOB:-Transfer}" "$nav_path" "$nav_prefix" "${_PF_DESC:-}"
    else _pick_header "Destination" "Transfer" "$nav_path" "$nav_prefix"; fi

    local nav_imaginary=false
    local nav_items=()

    if $nav_fav; then
      _fav_build_items                                            # the folder's live favourites, sorted like any view
      nav_items=("${items[@]}")
      echo "$_fav_banner"
    else
      [ -n "${_fav_banner:-}" ] && echo "$_fav_banner"             # favourites paused (ns): say how to bring them back
      _bvk_index_decide "$nav_path" "$nav_prefix" "$nav_force_show"
      case "$_bvk_ix_kind" in
        groups) nav_imaginary=true; display_imaginary_groups "$nav_path" "$_bvk_ix_pfx" "$_bvk_ix_count" ;;
        flat)   nav_items=("${_bvk_pfx_items[@]}") ;;
      esac
    fi

    if ! $nav_imaginary; then
      if $nav_fav; then :                                         # already built above
      elif [ ${#nav_items[@]} -eq 0 ] && [ -n "$nav_prefix" ]; then
        build_items_for_prefix "$nav_path" "$nav_prefix"
        nav_items=("${items[@]}")
      elif [ ${#nav_items[@]} -eq 0 ]; then
        build_all_items "$nav_path"
        nav_items=("${items[@]}")
      fi
      [ -n "${_PF_ACTIVE:-}" ] && _pf_filter_items nav_items      # a python filepicker call: hide the files its rules refuse (pickfilter.sh)
      _pick_rows "${nav_items[@]}"
    fi

    if [ "$mode" == "source" ]; then
      _mc_footer_std -T MG2374 "v:View selections"
    else
      _mc_footer_std -T MG2374 "n:New folder" "c:Confirm destination"
    fi

    _mc_read nav_choice "${_TPL_ACCEPTOR} " || { _mc_unwind; return 1; }       # rc != 0: the flow was cancelled → leave at once

    _nav_mode_cmd "$nav_choice" && continue                       # fs / ns / fa: the main list's own handlers (wired in transfer.map)
    case "$nav_choice" in
      q|Q) nav_selected_items=(); _bvk_quit; return 1 ;;
      h|H|cc|CC) _mc_std_key "$nav_choice"; _mc_unwind && return 1 ;;
      u|U)
        if [ -n "$nav_prefix" ]; then                  # a typed group letter is peeled first, like the main list
          nav_prefix="${nav_prefix%?}"
          nav_force_show=false
        elif [ "$nav_path" != "/" ]; then
          nav_path=$(dirname "$nav_path")
          nav_prefix=""
          nav_force_show=false
        else
          return 1                     # already at the top: u steps back out of the picker (z, the old cancel, is gone)
        fi
        ;;
      n|N)
        if [ "$mode" == "dest" ]; then
          _bvk_read new_dir_name "New folder name: "
          if [ -n "$new_dir_name" ] && _bvk_name_too_long "$new_dir_name"; then
            _bvk_name_refuse "$new_dir_name" "Folder"
          elif [ -n "$new_dir_name" ]; then
            mkdir -p "$nav_path/$new_dir_name"
            echo "💫 Created: $nav_path/$new_dir_name"
            nav_path="$nav_path/$new_dir_name"
          fi
        else
          _bvk_invalid
        fi
        ;;
      v|V)
        if [ "$mode" == "source" ]; then
          _view_selections_menu nav_selected_items
          _nav_review_leave $? && return "$_nav_leave_rc"
        else
          _bvk_invalid
        fi
        ;;
      c|C)
        if [ "$mode" == "dest" ]; then
          nav_result_path="$nav_path"
          echo "💫 Destination confirmed: $nav_result_path"
          return 0
        else
          echo "🔴  Use v) to view and confirm your selections"
        fi
        ;;
      *)
        if $nav_imaginary; then
          local matched=false
          local ch=""
          if _nav_index_ok "$nav_choice" "${#imaginary_map[@]}"; then
            ch="${imaginary_map[$((nav_choice-1))]}"
            matched=true
          elif [[ ${#nav_choice} -eq 1 ]]; then
            ch="${nav_choice^^}"
            for gc in "${group_chars[@]}"; do
              [[ "$gc" == "$ch" ]] && matched=true && break
            done
            [[ "$matched" == false && "$nav_choice" == "#" ]] && ch="#" && matched=true
          fi
          if $matched; then
            [ "$ch" == "#" ] && nav_prefix="${nav_prefix}#" || nav_prefix="${nav_prefix}${ch,,}"
            nav_force_show=false
          else
            _bvk_invalid
          fi
        else
          if [ "$mode" == "source" ]; then
            local is_select cleaned_input
            _nav_parse_select "$nav_choice"

            if _nav_sel_ok "$cleaned_input"; then
              if $is_select; then
                _nav_add_range "$cleaned_input" nav_items nav_selected_items
              else
                if _nav_index_ok "$cleaned_input" "${#nav_items[@]}"; then
                  local sel="${nav_items[$((cleaned_input-1))]}"
                  if [ -d "$sel" ]; then
                    nav_path="$sel"
                    nav_prefix=""
                    nav_force_show=false
                  else
                    if _in_selection "$sel" "${nav_selected_items[@]}"; then
                      echo "🔴  Already selected: $(basename "$sel") — skipped"
                    else
                      nav_selected_items+=("$sel")
                      echo "➕ Selected: $(basename "$sel") — total: ${#nav_selected_items[@]}  (v to review)"
                    fi
                  fi
                else
                  _bvk_invalid
                fi
              fi
            else
              echo "🔴  Invalid input"
            fi
          else
            if _nav_index_ok "$nav_choice" "${#nav_items[@]}"; then
              local sel="${nav_items[$((nav_choice-1))]}"
              if [ -d "$sel" ]; then
                nav_path="$sel"
                nav_prefix=""
                nav_force_show=false
              else
                echo "🔴  Select a folder (📁) to navigate into, or c) to confirm this location"
              fi
            else
              _bvk_invalid
            fi
          fi
        fi
        ;;
    esac
  done
}

gcloud_navigator() {
  local mode="$1"
  gcloud_nav_result_path=""
  gcloud_nav_selected_items=()
  local -a _nav_history=()

  _gcloud_init_master || return 1

  local remote_path
  remote_path=$(_gcloud_cmd "echo \$HOME" | tail -1)
  [ -z "$remote_path" ] && remote_path="$HOME"

  while true; do
    if [ "$mode" == "source" ]; then _pick_header -s "Items" "Transfer (GCloud)" "gcloud:$remote_path"
    else _pick_header "Destination" "Transfer (GCloud)" "gcloud:$remote_path"; fi

    local listing
    listing=$(_gcloud_cmd "ls -1Ap '$remote_path' 2>/dev/null")

    local -a remote_items=()
    while IFS= read -r line; do
      [ -z "$line" ] && continue
      remote_items+=("$line")
    done <<< "$listing"

    if [ ${#remote_items[@]} -eq 0 ]; then
      echo "🛑 Remote directory is empty or inaccessible"
    else
      local -a _g_rows=(); local _g_it
      for _g_it in "${remote_items[@]}"; do
        if [[ "$_g_it" == */ ]]; then item_icon["${remote_path%/}/${_g_it%/}"]=dir; else item_icon["${remote_path%/}/$_g_it"]=file; fi
        _g_rows+=("${remote_path%/}/${_g_it%/}")
      done
      _pick_rows -r "${_g_rows[@]}"
    fi

    if [ "$mode" == "source" ]; then
      _mc_footer_std -T MG2374 "v:View selections"
    else
      _mc_footer_std -T MG2374 "n:New folder" "c:Confirm destination"
    fi

    _mc_read gnav_choice "${_TPL_ACCEPTOR} " || { _mc_unwind; return 1; }

    case "$gnav_choice" in
      q|Q) gcloud_nav_selected_items=(); _bvk_quit; return 1 ;;      # the SAME quit as the local navigator
      h|H|cc|CC) _mc_std_key "$gnav_choice"; _mc_unwind && return 1 ;;
      u|U)
        if [ "$remote_path" != "/" ]; then remote_path=$(dirname "$remote_path")
        else return 1; fi              # already at the top: u steps back out of the picker (z, the old cancel, is gone)
        ;;
      n|N)
        if [ "$mode" == "dest" ]; then
          _bvk_read new_rdir "New remote folder name: "
          if [ -n "$new_rdir" ]; then
            _gcloud_cmd "mkdir -p '$remote_path/$new_rdir'"
            echo "💫 Created remote: $remote_path/$new_rdir"
            remote_path="$remote_path/$new_rdir"
          fi
        else
          _bvk_invalid
        fi
        ;;
      v|V)
        if [ "$mode" == "source" ]; then
          _view_selections_menu gcloud_nav_selected_items
          _nav_review_leave $? && return "$_nav_leave_rc"
        else
          _bvk_invalid
        fi
        ;;
      c|C)
        if [ "$mode" == "dest" ]; then
          gcloud_nav_result_path="$remote_path"
          echo "💫 GCloud destination confirmed: $gcloud_nav_result_path"
          return 0
        else
          echo "🔴  Use v) to view and confirm your selections"
        fi
        ;;
      *)
        if [ "$mode" == "source" ]; then
          local is_select cleaned_input
          _nav_parse_select "$gnav_choice"

          if _nav_sel_ok "$cleaned_input"; then
            if $is_select; then
              _nav_add_range "$cleaned_input" remote_items gcloud_nav_selected_items "$remote_path"
            else
              if _nav_index_ok "$cleaned_input" "${#remote_items[@]}"; then
                local sel="${remote_items[$((cleaned_input-1))]}"
                if [[ "$sel" == */ ]]; then
                  _nav_history+=("$remote_path")
                  remote_path="$remote_path/${sel%/}"
                else
                  local full_path="$remote_path/$sel"
                  if _in_selection "$full_path" "${gcloud_nav_selected_items[@]}"; then
                    echo "🔴  Already selected: $sel — skipped"
                  else
                    gcloud_nav_selected_items+=("$full_path")
                    echo "➕ Selected: $sel — total: ${#gcloud_nav_selected_items[@]}  (v to review)"
                  fi
                fi
              else
                _bvk_invalid
              fi
            fi
          else
            echo "🔴  Invalid input"
          fi
        else
          if _nav_index_ok "$gnav_choice" "${#remote_items[@]}"; then
            local sel="${remote_items[$((gnav_choice-1))]}"
            if [[ "$sel" == */ ]]; then
              _nav_history+=("$remote_path")
              remote_path="$remote_path/${sel%/}"
            else
              echo "🔴  Select a folder (📁) to navigate into, or c) to confirm this location"
            fi
          else
            _bvk_invalid
          fi
        fi
        ;;
    esac
  done
}

# Compact result line for copy/move: "Moved x out of n item(s)" + failed items only.
# Usage: _transfer_report <Verb> <ok> <total> <dest> [failed-line ...]
_transfer_report() {
  local verb="$1" ok="$2" total="$3" dest="$4"
  shift 4
  local icon="💫"
  [ $# -gt 0 ] && icon="🔴 "
  echo "$icon $verb $ok out of $(_bvk_n $total item) → $dest"
  if [ $# -gt 0 ]; then
    echo "❌ Failed ($#):"
    local f
    for f in "$@"; do echo "  • $f"; done
  fi
}

# ── override drivers for the remote places (the engine is _ov_resolve in viewport.sh; Settings > Others > Overrides)
# _ovg_* = Google Cloud Shell (through _gcloud_cmd) · _ovr_* = a rclone remote (Google Drive)
_ovg_exists() { local r; r=$(_gcloud_cmd "if [ -d $(printf '%q' "$1") ]; then echo d; elif [ -e $(printf '%q' "$1") ]; then echo f; fi" 2>/dev/null)
  case "$r" in *d) _OV_XKIND=dir ;; *f) _OV_XKIND=file ;; *) return 1 ;; esac; }
_ovg_aside() { local hold="${1%/*}/.bvk-old.$$.$RANDOM"
  _gcloud_cmd "mkdir -p $(printf '%q' "$hold") && mv -- $(printf '%q' "$1") $(printf '%q' "$hold")/" >/dev/null 2>&1 || return 1
  _OV_ASIDE="$hold"; }
_ovg_drop() { _gcloud_cmd "rm -rf -- $(printf '%q' "$1")" >/dev/null 2>&1; }
_ovg_back() { _gcloud_cmd "rm -rf -- $(printf '%q' "$2"); mv -- $(printf '%q' "$1/${2##*/}") $(printf '%q' "$2") && rmdir $(printf '%q' "$1")" >/dev/null 2>&1; }
_ovr_exists() { local j; j=$(rclone lsjson --stat "$1" 2>/dev/null) || return 1
  if grep -q '"IsDir": *true' <<<"$j"; then _OV_XKIND=dir; else _OV_XKIND=file; fi; return 0; }
_ovr_aside() { local hold="${1%/*}/.bvk-old.$$.$RANDOM"; rclone moveto "$1" "$hold/${1##*/}" >/dev/null 2>&1 || return 1; _OV_ASIDE="$hold"; }
_ovr_drop() { rclone purge "$1" >/dev/null 2>&1; }
_ovr_back() { rclone purge "$2" >/dev/null 2>&1; rclone moveto "$1/${2##*/}" "$2" >/dev/null 2>&1 && rclone purge "$1" >/dev/null 2>&1; }

_OV_DRIVER_FNS[_ovg]="_ovg_exists _ovg_aside _ovg_drop _ovg_back"; _OV_DRIVER_FNS[_ovr]="_ovr_exists _ovr_aside _ovr_drop _ovr_back"

perform_copy() {
  local dest="$1"
  shift
  local src_items=("$@")
  local total=${#src_items[@]} ok=0
  local -a failed=()
  local item err
  _lk_load
  _ov_begin
  _ov_plan_into "$dest" "${src_items[@]}"
  for item in "${src_items[@]}"; do
    if [ ! -e "$item" ]; then
      failed+=("$(basename -- "$item") — not found")
      continue
    fi
    _ov_put cp "$item" "$dest"
    case $? in
      0) ok=$((ok+1)); _carry_copy "$item" "$_OV_TARGET" ;;   # copy of a locked item is locked; copied shortcuts are indexed
      3) failed+=("$(basename -- "$item") — ${_OV_ERR:-copy failed}") ;;
      *) failed+=("$(basename -- "$item") — left as it was (override rule)") ;;
    esac
  done
  _dsize_invalidate 2>/dev/null                 # folder sizes are no longer true
  _transfer_report "Copied" "$ok" "$total" "$dest" "${failed[@]}"
  (( ${#failed[@]} )) && [ -n "${BVK_WF_DIR:-}" ] && _wf_trip "some items were not copied (listed above)"
  return 0
}

perform_move() {
  local dest="$1"
  shift
  local src_items=("$@")
  local total=${#src_items[@]} ok=0
  local -a failed=()
  local item
  _ov_begin
  _ov_plan_into -m "$dest" "${src_items[@]}"
  _carry_begin                              # locks + shortcuts: synced once after the loop
  for item in "${src_items[@]}"; do
    if [ ! -e "$item" ] && [ ! -L "$item" ]; then
      failed+=("$(basename -- "$item") — not found")
      continue
    fi
    _ov_put mv "$item" "$dest"
    case $? in
      0) ok=$((ok+1)); _carry_move "$item" "$_OV_TARGET" ;;   # lock moves; shortcuts to it re-point
      3) failed+=("$(basename -- "$item") — ${_OV_ERR:-move failed}") ;;
      *) failed+=("$(basename -- "$item") — left as it was (override rule)") ;;
    esac
  done
  _carry_end
  _dsize_invalidate 2>/dev/null                 # folder sizes are no longer true (source and destination both changed)
  _transfer_report "Moved" "$ok" "$total" "$dest" "${failed[@]}"
  (( ${#failed[@]} )) && [ -n "${BVK_WF_DIR:-}" ] && _wf_trip "some items were not moved (listed above)"
  return 0
}

_shortcut_read_field() {
  local sc_file="$1"
  local field="$2"
  [ ! -f "$sc_file" ] && return 1
  local val
  val=$(grep -m1 "^${field}=" "$sc_file" 2>/dev/null | cut -d'=' -f2-)
  printf '%s' "$val"
}

_shortcut_write() {
  local dest_dir="$1"
  local target="$2"
  local display_name="$3"

  local sc_type="file"
  [ -d "$target" ] && sc_type="dir"

  local sc_path="${4:-$dest_dir/${display_name}.shortcut}"      # the caller already answered "that name is taken" (_ov_resolve)

  {
    printf 'SHORTCUT_TARGET=%s\n' "$target"
    printf 'SHORTCUT_TYPE=%s\n'   "$sc_type"
    printf 'SHORTCUT_NAME=%s\n'   "$display_name"
    printf 'SHORTCUT_CREATED=%s\n' "$(date +%s)"
  } > "$sc_path"

  _scr_add "$sc_path"            # index it, so later renames / moves of the target are carried
  printf '%s' "$sc_path"
}

_shortcut_resolve() {
  local sc_file="$1"
  local target
  target=$(_shortcut_read_field "$sc_file" "SHORTCUT_TARGET")
  if [ -z "$target" ]; then
    echo "❌ Shortcut has no target recorded" >&2
    return 1
  fi
  if [ ! -e "$target" ]; then
    echo "🔴  Shortcut target no longer exists: $target" >&2
    return 1
  fi
  printf '%s' "$target"
  return 0
}

perform_shortcut() {
  local dest="$1"
  shift
  local src_items=("$@")

  if [ ! -d "$dest" ]; then
    echo "❌ Destination is not a directory: $dest"
    return 1
  fi

  _ov_begin
  for item in "${src_items[@]}"; do item="${item%/}"; _OV_PLAN+=("$dest/${item##*/}.shortcut"); done
  for item in "${src_items[@]}"; do
    if [ ! -e "$item" ]; then
      echo "  🔴  Skipped (not found): $item"
      continue
    fi

    local abs_target
    if [ -d "$item" ]; then
      abs_target=$(cd -- "$item" && pwd)
    else
      abs_target=$(cd -- "$(dirname "$item")" && pwd)/$(basename -- "$item")
    fi

    local display_name
    display_name=$(basename -- "$abs_target")

    local sc_path
    _ov_resolve "$dest/${display_name}.shortcut" file; local _scrc=$?
    (( _scrc == 2 )) && { echo "🚫 Cancelled"; return 1; }
    (( _scrc == 1 )) && { echo "  📜  Shortcut for ${display_name} left as it was"; continue; }
    sc_path=$(_shortcut_write "$dest" "$abs_target" "$display_name" "$_OV_TARGET"); _ov_done $?

    local sc_icon
    [ -d "$item" ] && sc_icon="🔑" || sc_icon="🔑"
    echo "  💫 Shortcut created: ${sc_icon} ${display_name} → $dest/$(basename "$sc_path")"
  done
}

_get_mime_type() {
  local file="$1"
  local base ext mime
  base="${file##*/}"

  # Dotfile rule: an extension only exists if there is a non-empty prefix
  # before the LAST dot, and that prefix is not itself made up entirely of
  # leading dots. e.g.:
  #   name        -> no dot at all          -> no extension
  #   .name       -> leading dot, no prefix -> no extension (whole thing is the filename)
  #   ..name      -> still no real prefix   -> no extension
  #   prefix.ext  -> real prefix before dot -> extension is "ext"
  #   archive.tar.gz -> prefix "archive.tar", extension "gz"
  local stripped="$base"
  while [[ "$stripped" == .* ]]; do
    stripped="${stripped#.}"
  done
  if [[ "$stripped" != *.* ]]; then
    ext=""
  else
    ext="${base##*.}"
  fi
  ext="${ext,,}"

  case "$ext" in
    js|mjs)       mime="application/javascript" ;;
    ts)           mime="application/typescript" ;;
    py)           mime="application/x-python" ;;
    sh|bash)      mime="text/x-shellscript" ;;
    json)         mime="application/json" ;;
    html|htm)     mime="application/html" ;;
    css)          mime="application/css" ;;
    md|markdown)  mime="text/markdown" ;;
    txt)          mime="text/plain" ;;
    csv)          mime="text/csv" ;;
    xml)          mime="application/xml" ;;
    pdf)          mime="application/pdf" ;;
    png)          mime="image/png" ;;
    jpg|jpeg)     mime="image/jpeg" ;;
    gif)          mime="image/gif" ;;
    svg)          mime="image/svg+xml" ;;
    webp)         mime="image/webp" ;;
    mp3)          mime="audio/mpeg" ;;
    mp4)          mime="video/mp4" ;;
    zip)          mime="application/zip" ;;
    tar)          mime="application/x-tar" ;;
    gz|tgz)       mime="application/gzip" ;;
    sql)          mime="application/sql" ;;
    java)         mime="text/x-java-source" ;;
    c)            mime="application/x-c" ;;
    cpp|cc|cxx)   mime="application/x-c++" ;;
    wasm)         mime="application/wasm" ;;
    wat)          mime="application/wat" ;;
    asm|s)        mime="application/x-asm" ;;
    go)           mime="text/x-go" ;;
    rs)           mime="text/x-rust" ;;
    php)          mime="application/x-httpd-php" ;;
    rb)           mime="text/x-ruby" ;;
    kt|kts)       mime="text/x-kotlin" ;;
    dart)         mime="application/dart" ;;
    lua)          mime="text/x-lua" ;;
    r)            mime="text/x-r" ;;
    yaml|yml)     mime="text/yaml" ;;
    toml)         mime="text/x-toml" ;;
    ini|cfg|conf) mime="text/plain" ;;
    "")
      # No extension at all (covers .name, ..name, and plain "name").
      if [ -d "$file" ]; then
        mime="inode/directory"
      else
        mime="application/octet-stream"
      fi
      ;;
    *)
      if command -v file >/dev/null 2>&1; then
        mime=$(file --mime-type -b "$file" 2>/dev/null)
      fi
      [ -z "$mime" ] && mime="application/octet-stream"
      ;;
  esac

  echo "$mime"
}

# Transfer is a wizard of four steps (mode, source, destination, action).  Each is one step for _mc_steps: u = back to the step before,
# q = leave.  They fill transfer_menu's locals.  (Inside a navigator u means one folder up; at the top folder it steps back.)
_t_s_mode() {
  _mc_select t_mode "📦 TRANSFER — Step 1: Choose mode" \
    "Intra-location (Current CLI → Current CLI [Up Down])" \
    "Intra-location (Current CLI → Current CLI [Down Up])" \
    "Current CLI To Drive (Via rclone)" \
    "Local To GCloud (Run from Local)" \
    "GCloud To Local (Run from Local)" || return $(( $? == 2 ? 2 : 1 ))
  return 0
}
_t_s_source() {
  local _t_nrc
  step2_ok=false
  if [ "$t_mode" == "5" ]; then
    if ! command -v gcloud >/dev/null 2>&1; then echo "❌ gcloud not found in PATH."; return 3; fi
    gcloud_navigator "source"; _t_nrc=$?
    _mc_unwind && return 2                 # q in the navigator or in a screen below it: leave, say nothing more
    [ $_t_nrc -eq 0 ] && [ ${#gcloud_nav_selected_items[@]} -gt 0 ] && step2_ok=true
  elif $imaginary_mode; then
    select_imaginary_items_common "$path" "$group_prefix" && step2_ok=true
    _mc_unwind && return 2
  else
    local_navigator "source" "$path"; _t_nrc=$?
    _mc_unwind && return 2
    if [ $_t_nrc -eq 0 ] && [ ${#nav_selected_items[@]} -gt 0 ]; then selected_items=("${nav_selected_items[@]}"); step2_ok=true; fi
  fi
  $step2_ok || return 1                    # u at the top / nothing selected: back to Step 1
  return 0
}
_t_s_dest() {
  local _t_nrc
  dest_ok=false; final_dest=""
  case "$t_mode" in
    1) local_navigator "dest" "$HOME"; _t_nrc=$?; _mc_unwind && return 2
       [ $_t_nrc -eq 0 ] && { final_dest="$nav_result_path"; dest_ok=true; } ;;
    2) local_navigator "dest" "${nav_last_browsed_path:-$path}"; _t_nrc=$?; _mc_unwind && return 2
       [ $_t_nrc -eq 0 ] && { final_dest="$nav_result_path"; dest_ok=true; } ;;
    3) _dep_need -c "Transfer to Google Drive" rclone || return 3
       final_dest="gdrive:/rclone"
       echo "📍 Destination: Google Drive ($final_dest)"
       return 5 ;;                         # nothing to ask here: skipped in both directions
    4) _dep_need -c "Transfer to Google Cloud Storage" gcloud || return 3
       gcloud_navigator "dest"; _t_nrc=$?; _mc_unwind && return 2
       [ $_t_nrc -eq 0 ] && { final_dest="$gcloud_nav_result_path"; dest_ok=true; } ;;
    5) local_navigator "dest" "$HOME"; _t_nrc=$?; _mc_unwind && return 2
       [ $_t_nrc -eq 0 ] && { final_dest="$nav_result_path"; dest_ok=true; } ;;
  esac
  $dest_ok && [ -n "$final_dest" ] || return 1     # u at the top / nothing chosen: back to Step 2
  return 0
}
_t_s_action() {
  local -a _t_rows=("c|Copy|c" "m|Move|m")
  [[ "$t_mode" == "1" || "$t_mode" == "2" ]] && _t_rows+=("s|Shortcut|s")
  _mc_select -k t_action "📦 TRANSFER — Step 4: Action" "${_t_rows[@]}" || return $(( $? == 2 ? 2 : 1 ))
  case "$t_action" in
    c|C) t_op="copy" ;;
    m|M) t_op="move" ;;
    s|S)
      if [[ "$t_mode" == "1" || "$t_mode" == "2" ]]; then t_op="shortcut"
      else echo "❌ Shortcut is only available for intra-location transfers. Transfer cancelled."; return 3; fi ;;
    *) echo "❌ Invalid action. Transfer cancelled."; return 3 ;;
  esac
  return 0
}

transfer_menu() {
  local t_mode step2_ok=false dest_ok=false final_dest="" t_action t_op rc
  _mc_steps _t_s_mode _t_s_source _t_s_dest _t_s_action; rc=$?
  case "$rc" in 0) ;; 2) return 1 ;; *) return 0 ;; esac      # 1 = u on Step 1: back to where transfer was opened from

  echo
  echo "🔧 Executing $t_op..."

  case "$t_mode" in
  u|U) return ;;
  q|Q) _bvk_quit; return 1 ;;
    1|2)
      if [ "$t_op" == "copy" ]; then
        perform_copy "$final_dest" "${selected_items[@]}"
      elif [ "$t_op" == "move" ]; then
        perform_move "$final_dest" "${selected_items[@]}"
      else
        perform_shortcut "$final_dest" "${selected_items[@]}"
        echo "💫 Shortcuts created → $final_dest"
      fi
      ;;
    3)
      local _mapper_script="${TMPDIR:-/tmp}/_rclone_mime_mapper.py"
      cat > "$_mapper_script" << 'MAPPER_EOF'
#!/usr/bin/env python3
import sys, json

# Mirrors _get_mime_type()'s extension table and dotfile rule:
#   name        -> no dot at all          -> no extension
#   .name       -> leading dot, no prefix -> no extension (whole thing is filename)
#   ..name      -> still no real prefix   -> no extension
#   prefix.ext  -> real prefix before dot -> extension is "ext"
EXT_MAP = {
    "js": "application/javascript", "mjs": "application/javascript",
    "ts": "application/typescript",
    "py": "application/x-python",
    "sh": "text/x-shellscript", "bash": "text/x-shellscript",
    "json": "application/json",
    "html": "application/html", "htm": "application/html",
    "css": "application/css",
    "md": "text/markdown", "markdown": "text/markdown",
    "txt": "text/plain",
    "csv": "text/csv",
    "xml": "application/xml",
    "pdf": "application/pdf",
    "png": "image/png",
    "jpg": "image/jpeg", "jpeg": "image/jpeg",
    "gif": "image/gif",
    "svg": "image/svg+xml",
    "webp": "image/webp",
    "mp3": "audio/mpeg",
    "mp4": "video/mp4",
    "zip": "application/zip",
    "tar": "application/x-tar",
    "gz": "application/gzip", "tgz": "application/gzip",
    "sql": "application/sql",
    "java": "text/x-java-source",
    "c": "application/x-c",
    "cpp": "application/x-c++", "cc": "application/x-c++", "cxx": "application/x-c++",
    "wasm": "application/wasm",
    "wat": "application/wat",
    "asm": "application/x-asm", "s": "application/x-asm",
    "go": "text/x-go",
    "rs": "text/x-rust",
    "php": "application/x-httpd-php",
    "rb": "text/x-ruby",
    "kt": "text/x-kotlin", "kts": "text/x-kotlin",
    "dart": "application/dart",
    "lua": "text/x-lua",
    "r": "text/x-r",
    "yaml": "text/yaml", "yml": "text/yaml",
    "toml": "text/x-toml",
    "ini": "text/plain", "cfg": "text/plain", "conf": "text/plain",
}

def mime_for(name, is_dir):
    if is_dir:
        return "inode/directory"
    base = name.rsplit("/", 1)[-1]
    stripped = base.lstrip(".")
    if "." not in stripped:
        return "application/octet-stream"
    ext = base.rsplit(".", 1)[-1].lower()
    return EXT_MAP.get(ext, "application/octet-stream")

def main():
    data = json.load(sys.stdin)
    is_dir = bool(data.get("IsDir", False))
    name = data.get("Remote") or data.get("Name") or ""
    mt = mime_for(name, is_dir)
    meta = data.get("Metadata") or {}
    if not is_dir:
        meta["content-type"] = mt
    data["Metadata"] = meta
    json.dump(data, sys.stdout)

if __name__ == "__main__":
    main()
MAPPER_EOF
      chmod +x "$_mapper_script"

      _lk_load
      _ov_begin; _OV_DRV=_ovr            # a name already taken on the Drive is answered by Settings > Others > Overrides
      _ov_plan_into "$final_dest" "${selected_items[@]}"
      for item in "${selected_items[@]}"; do
        local base
        base=$(basename "$item")
        local is_dir=false
        [ -d "$item" ] && is_dir=true

        local _op="$t_op" _trc _rrc
        if [ "$_op" == "move" ] && _lk_is_protected "$item"; then
          _op=copy; echo "🔒 $base is locked$($is_dir && echo " (or holds locked items)") — copying, local original kept"
        fi
        _ov_resolve "$final_dest/$base" "$($is_dir && echo dir || echo file)" "$item"; _trc=$?
        (( _trc == 2 )) && { echo "🚫 Cancelled"; break; }
        (( _trc == 1 )) && continue
        local target_path="$_OV_TARGET"
        if $is_dir; then
          echo "📤 rclone $_op (dir, single call): $base → $target_path/"
          if [ "$_op" == "copy" ]; then
            rclone copy "$item" "$target_path" --progress \
              --metadata \
              --metadata-mapper "python3 $_mapper_script"
          else
            rclone move "$item" "$target_path" --progress \
              --metadata \
              --metadata-mapper "python3 $_mapper_script"
          fi
        else
          echo "📤 rclone $_op (file): $base → $target_path"
          if [ "$_op" == "copy" ]; then
            rclone copyto "$item" "$target_path" --progress \
              --metadata \
              --metadata-mapper "python3 $_mapper_script"
          else
            rclone moveto "$item" "$target_path" --progress \
              --metadata \
              --metadata-mapper "python3 $_mapper_script"
          fi
        fi
        _rrc=$?; _ov_done "$_rrc"
      done

      rm -f "$_mapper_script"
      echo "💫 Drive transfer complete"
      ;;
    4)
      echo "⛅ Transferring to GCloud Shell..."
      _ov_begin; _OV_DRV=_ovg            # a name already taken in Cloud Shell is answered by Settings > Others > Overrides
      _ov_plan_into "$final_dest" "${selected_items[@]}"
      for item in "${selected_items[@]}"; do
        local base _trc _grc
        base=$(basename "$item")
        _ov_resolve "$final_dest/$base" "$([ -d "$item" ] && echo dir || echo file)" "$item"; _trc=$?
        (( _trc == 2 )) && { echo "🚫 Cancelled"; break; }
        (( _trc == 1 )) && continue
        echo "📤 Sending $base → GCloud:$_OV_TARGET"
        gcloud cloud-shell scp --recurse "localhost:$item" "cloudshell:$_OV_TARGET"
        _grc=$?; _ov_done "$_grc"
        if [ $_grc -eq 0 ] && [ "$t_op" == "move" ]; then
          _lk_load
          if _lk_is_protected "$item"; then
            echo "  🔒 Kept local (locked, or holds locked items): $item  — copied, not moved"
          else
            rm -rf -- "$item" && _carry_forget "$item"
            echo "  🚮 Removed local: $item"
          fi
        fi
      done
      echo "💫 Transfer to GCloud complete"
      ;;
    5)
      echo "⛅ Transferring from GCloud Shell to local..."
      _ov_begin                          # the destination is this device: a name already taken is answered by Settings > Others > Overrides
      for remote_item in "${gcloud_nav_selected_items[@]}"; do _OV_PLAN+=("$final_dest/${remote_item##*/}"); done
      for remote_item in "${gcloud_nav_selected_items[@]}"; do
        local base _trc _grc
        base=$(basename "$remote_item")
        _ov_resolve "$final_dest/$base" file; _trc=$?
        (( _trc == 2 )) && { echo "🚫 Cancelled"; break; }
        (( _trc == 1 )) && continue
        echo "📥 Pulling $base → $_OV_TARGET"
        gcloud cloud-shell scp --recurse "cloudshell:$remote_item" "localhost:$_OV_TARGET"
        _grc=$?; _ov_done "$_grc"
        if [ $_grc -eq 0 ] && [ "$t_op" == "move" ]; then
          _gcloud_cmd "rm -rf '$remote_item'"
          echo "  🚮 Removed from GCloud: $remote_item"
        fi
      done
      echo "💫 Transfer from GCloud complete"
      ;;
  esac

  selected_items=()
}
