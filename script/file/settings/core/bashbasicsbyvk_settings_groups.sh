# bashbasicsbyvk_settings_groups.sh — the Settings menu, grouped
# ════════════════════════════════════════════════════════════════════════════
#     🔧 Settings
#      1) Display
#      2) Filters
#      3) Colors
#      4) Files & archives
#      (Find & replace — see bashbasicsbyvk_findsettings.sh)
#      (Rename — see bashbasicsbyvk_renamesettings.sh)
#      (Change mode — see bashbasicsbyvk_chmodsettings.sh)
#      5) File API          
#      6) Menu specific       (sort order of Links, Backup, Saved Surf, Cloud Surf, Snapshots, Pending)
#      7) System
#      8) Reset all settings
#
#  Every group is one more screen of the same kind (_st_run); the leaf screens (sort order, nuke time, …) are the
#  ones that always existed. File API holds everything that talks to the cloud, in sub-groups:
#      Credits · Links (up- / c2c-) · Cloud Surf shares (ux-) · Backup · Saved Surf (save-) · Snapshots
#  The "=" filter finds a group by the words in its name, e.g.  =nuke  =sort  =snapshot.
#
#  Needs: bashbasicsbyvk_settings_ui.sh (_st_run _st_add _st_eq _st_ask _st_note), bashbasicsbyvk_settings.sh (save_settings).
# ════════════════════════════════════════════════════════════════════════════

# ── two generic leaf screens: one-of-N choice, and a duration (presets + custom) ─────────────────────────
_ST_CH_VAR=""; _ST_CH_HEAD=""; _ST_CH_VALS=(); _ST_CH_LABELS=(); _ST_CH_DONE=""
_st_ch_build() {
  local i
  _st_reset
  _st_add h "$_ST_CH_HEAD"
  for i in "${!_ST_CH_VALS[@]}"; do
    _st_eq "${_ST_CH_VALS[$i]}" "${!_ST_CH_VAR}"
    _st_add r "${_ST_CH_LABELS[$i]}" "$_o" "" "v:${_ST_CH_VALS[$i]}"
  done
}
_st_ch_act() {
  local tag="${_st_tag[$1]}"
  case "$tag" in
    v:*) printf -v "$_ST_CH_VAR" '%s' "${tag#v:}"; save_settings
         [ -n "$_ST_CH_DONE" ] && _st_note "$_ST_CH_DONE" ;;
  esac
}
# _st_choice_open <title> <variable> <heading> <note-after-change> <value> <label> [<value> <label>]...
_st_choice_open() {
  _ST_CH_VAR="$2"; _ST_CH_HEAD="$3"; _ST_CH_DONE="$4"; _ST_CH_VALS=(); _ST_CH_LABELS=()
  local t="$1"; shift 4
  while [ $# -ge 2 ]; do _ST_CH_VALS+=("$1"); _ST_CH_LABELS+=("$2"); shift 2; done
  _st_run "$t" _st_ch_build _st_ch_act
}

_ST_DU_VAR=""; _ST_DU_HEAD=""; _ST_DU_MIN=60; _ST_DU_MAX=2592000; _ST_DU_NOTE=""; _ST_DU_PRESETS=(); _ST_DU_LABELS=()
_st_du_build() {
  local i custom=1 cur="${!_ST_DU_VAR}"
  _st_reset
  _st_add h "$_ST_DU_HEAD"
  for i in "${!_ST_DU_PRESETS[@]}"; do
    _st_eq "${_ST_DU_PRESETS[$i]}" "$cur"
    [ "$_o" = 1 ] && custom=0
    _st_add r "${_ST_DU_LABELS[$i]}" "$_o" "" "p:${_ST_DU_PRESETS[$i]}"
  done
  _st_add h "Anything else  ($(_bb_fmt_duration "$_ST_DU_MIN") – $(_bb_fmt_duration "$_ST_DU_MAX"))"
  if [ "$custom" = 1 ]; then _st_add r "Custom" 1 "$(_bb_fmt_duration "$cur")" custom
  else _st_add a "Custom…" 0 "" custom; fi
}
_st_du_act() {
  local tag="${_st_tag[$1]}" secs
  case "$tag" in
    p:*) printf -v "$_ST_DU_VAR" '%s' "${tag#p:}"; save_settings ;;
    custom)
      _st_ask "Time, e.g. 90m · 1 day · 2d12h · 1 week" "$(_bb_fmt_duration "${!_ST_DU_VAR}")" || return
      if ! secs=$(_bb_parse_duration "$_st_in"); then
        _st_note "🔴  Could not read '$_st_in' — use a number with a unit (s, m, h, d, w), e.g. 90m or 3 days."; return
      fi
      if [ "$secs" -lt "$_ST_DU_MIN" ] || [ "$secs" -gt "$_ST_DU_MAX" ]; then
        _st_note "🔴  Must be between $(_bb_fmt_duration "$_ST_DU_MIN") and $(_bb_fmt_duration "$_ST_DU_MAX")."; return
      fi
      printf -v "$_ST_DU_VAR" '%s' "$secs"; save_settings
      _st_note "💫 $(_bb_fmt_duration "$secs")${_ST_DU_NOTE:+ — $_ST_DU_NOTE}" ;;
  esac
}
# _st_duration_open <title> <variable> <heading> <min> <max> <note> <seconds> <label> [<seconds> <label>]...
_st_duration_open() {
  local t="$1"; _ST_DU_VAR="$2"; _ST_DU_HEAD="$3"; _ST_DU_MIN="$4"; _ST_DU_MAX="$5"; _ST_DU_NOTE="$6"
  _ST_DU_PRESETS=(); _ST_DU_LABELS=()
  shift 6
  while [ $# -ge 2 ]; do _ST_DU_PRESETS+=("$1"); _ST_DU_LABELS+=("$2"); shift 2; done
  _st_run "$t" _st_du_build _st_du_act
}

# ── File API › Credits
#  The price check before an upload / backup / save / extension.  Cost of 1 credit is never asked about.
credit_prompt_settings() {
  _st_choice_open "Credits" credit_prompts "Before spending credits on a fileapi operation" "" \
    show "Ask first  (default) — cost 1: just go; more: continue · reduce · increase · stop" \
    skip "Don't ask — no price check (the server still stops you when short)"
}

# ── File API › Backup
backup_type_settings() {
  _st_choice_open "Backup type" backup_type "Where the copy goes before a destructive action (delete, erase, find & replace, replace with clipboard)" "" \
    none    "No Backup  —  change things without a copy" \
    offline "Offline  —  a copy in the recovery bin on this device" \
    both    "Both Offline and FileAPI  (default)" \
    fileapi "FileAPI  —  an encrypted copy in the cloud"
}
backup_mode_settings() {
  _st_choice_open "Ask before cloud backup" backup_mode "How the cloud copy of a backup is made" "" \
    yes "No question  (default)  —  you only name the backup" \
    ask "Ask every time"
}
# THE "how long is it kept" picker: _st_keep_open TITLE VAR QUESTION NOTE
_st_keep_open() {
  _st_duration_open "$1" "$2" "$3" 60 2592000 "$4" \
    86400 "1 day" 604800 "7 days" 1209600 "14 days" 2592000 "30 days  (default, maximum)"
}
snapshot_type_settings() {
  _st_choice_open "Snapshot type" snapshot_type "Where background snapshots go" "" \
    offline "Offline  —  copies in ~/.bashbasicsbyvk/snapshots on this device" \
    both    "Both Offline and FileAPI  (default)" \
    fileapi "FileAPI  —  encrypted copies in the cloud"
}
backup_nuke_settings() { _st_keep_open "Backup keep time" backup_nuke_time_seconds "How long a backup is kept before it is nuked" "new backups are kept this long (extend / shorten later in Backup)"; }
_st_grp_backup_build() {
  _st_reset
  _st_add a "Backup type"          0 "$backup_type" type
  _st_add a "Ask before cloud backup" 0 "$backup_mode" mode
  _st_add a "Default nuke time"    0 "$(_bb_fmt_duration "$backup_nuke_time_seconds")" keep
}
_st_grp_backup_act() { case "${_st_tag[$1]}" in type) backup_type_settings ;; mode) backup_mode_settings ;; keep) backup_nuke_settings ;; esac; }
backup_group_settings() { _st_run "Backup" _st_grp_backup_build _st_grp_backup_act; }

# ── File API › Saved Surf
saved_nuke_settings() { _st_keep_open "Saved Surf keep time" saved_nuke_time_seconds "How long an item saved with save- is kept before it is nuked" "new saves are kept this long (extend / shorten later in Saved Surf)"; }

# ── File API › Snapshots
#  Interval: 1 minute is the floor.  Every snapshot costs credits, so a short interval on a changing folder adds up.
snapshot_enabled_settings() {
  _st_choice_open "Snapshots" snapshot_enabled "Background snapshots (only while o is running)" "" \
    on  "On  (default)  —  watched files/folders are snapshotted every interval while o runs" \
    off "Off  —  paused; your list is kept and resumes when you switch it on"
}
snapshot_interval_settings() {
  _st_duration_open "Snapshot interval" snapshot_interval_seconds "How often a changed file/folder is snapshotted while o runs  (never below 1 minute)" 60 2592000 "takes effect on the next pass" \
    60 "1 minute  (minimum)" 300 "5 minutes" 900 "15 minutes" 1800 "30 minutes" 3600 "1 hour  (default)" 86400 "1 day" 604800 "1 week"
}
snapshot_keep_settings() {
  _st_duration_open "Snapshot keep time" snapshot_keep_seconds "How long each snapshot is kept before it is nuked (paid up front, per snapshot)" 60 2592000 "new snapshots are kept this long" \
    86400 "1 day" 604800 "7 days  (default)" 1209600 "14 days" 2592000 "30 days  (maximum)"
}
_st_grp_snap_build() {
  _st_reset
  _st_add a "Snapshots"      0 "$snapshot_enabled"                                    on
  _st_add a "Snapshot type"  0 "$snapshot_type"                                       stype
  _st_add a "Interval"       0 "$(_bb_fmt_duration "$snapshot_interval_seconds")"     interval
  _st_add a "Keep time"      0 "$(_bb_fmt_duration "$snapshot_keep_seconds")"         keep
}
_st_grp_snap_act() { case "${_st_tag[$1]}" in stype) snapshot_type_settings ;; on) snapshot_enabled_settings ;; interval) snapshot_interval_settings ;; keep) snapshot_keep_settings ;; esac; }
snapshot_group_settings() { _st_run "Snapshots" _st_grp_snap_build _st_grp_snap_act; }

# ── File API › Links / Cloud Surf shares
_st_grp_links_build() {
  _st_reset
  _st_add a "Nuke time (up-/c2c-)" 0 "$(_bb_fmt_duration "$nuke_time_seconds")" nuke
  _st_add a "Upload hidden (up-)"  0 "$(_hidden_mode_label "$upload_hidden_mode")" uphidden
}
_st_grp_links_act() { case "${_st_tag[$1]}" in nuke) nuke_time_settings ;; uphidden) upload_hidden_settings ;; esac; }
links_group_settings() { _st_run "Links (up- / c2c-)" _st_grp_links_build _st_grp_links_act; }

_st_grp_shares_build() {
  _st_reset
  _st_add a "Nuke time (ux-)"      0 "$(_bb_fmt_duration "$ux_nuke_time_seconds")" uxnuke
  _st_add a "Upload hidden (ux-)"  0 "$(_hidden_mode_label "$ux_hidden_mode")"     uxhidden
}
_st_grp_shares_act() { case "${_st_tag[$1]}" in uxnuke) ux_nuke_time_settings ;; uxhidden) ux_hidden_settings ;; esac; }
shares_group_settings() { _st_run "Cloud Surf shares (ux-)" _st_grp_shares_build _st_grp_shares_act; }

# ── File API
_st_grp_api_build() {
  local cp="ask first"; [ "$credit_prompts" = skip ] && cp="don't ask"
  _st_reset
  _st_add a "Credits (price check)"   0 "$cp"                                                                   credits
  _st_add a "Links (up- / c2c-)"      0 "$(_bb_fmt_duration "$nuke_time_seconds")"                               links
  _st_add a "Cloud Surf shares (ux-)" 0 "$(_bb_fmt_duration "$ux_nuke_time_seconds")"                            shares
  _st_add a "Backup"                  0 "$backup_type · $(_bb_fmt_duration "$backup_nuke_time_seconds")"          backup
  _st_add a "Saved Surf (save-)"      0 "$(_bb_fmt_duration "$saved_nuke_time_seconds")"                          saved
  _st_add a "Snapshots"               0 "$snapshot_enabled · every $(_bb_fmt_duration "$snapshot_interval_seconds")" snapshots
  _st_add a "Transfer speed (up- / do-)" 0 "${xfer_chunk_mb} MB x ${xfer_streams} streams"                          xfer
}
_st_grp_api_act() {
  case "${_st_tag[$1]}" in
    credits)   credit_prompt_settings ;;
    links)     links_group_settings ;;
    shares)    shares_group_settings ;;
    backup)    backup_group_settings ;;
    saved)     saved_nuke_settings ;;
    snapshots) snapshot_group_settings ;;
    xfer)      xfer_speed_settings ;;
  esac
}
fileapi_group_settings() { _st_run "File API" _st_grp_api_build _st_grp_api_act; }

# ── Display
_st_grp_display_build() {
  local i sl="$sort_mode" gv="off" sx="${display_suffix_set:-none}" hf="hide"
  for i in "${!_ST_SORT_MODES[@]}"; do [ "${_ST_SORT_MODES[$i]}" = "$sort_mode" ] && sl="${_ST_SORT_LABELS[$i]}"; done
  (( ${#group_view_levels[@]} > 0 )) && gv="${group_view_levels[*]}"
  [ "$show_hidden_files" = true ] && hf="show"
  _st_reset
  _st_add a "Hidden files"     0 "$hf"                    hidden
  _st_add a "Sort order"       0 "$sl"                    sort
  _st_add a "File details"     0 "$sx"                    details
  _st_add a "Group by"         0 "$gv"                    group
  _st_add a "Big-folder limit" 0 "$index_mode_threshold"  index
  _st_add a "Animation"        0 "$anim"        anim
  _st_add a "Mouse / touch"    0 "$mouse_mode"            mouse
  _st_add a "Going back lands on"    0 "$( [ "$nav_back_place" = first ] && echo "row 1" || echo "where I was" )"   backplace
  _st_add a "Pick screens start on"  0 "$( [ "$nav_pick_place" = first ] && echo "row 1" || echo "where I was" )"   pickplace
}
_st_grp_display_act() {
  case "${_st_tag[$1]}" in
    hidden) hidden_file_settings ;;   sort)  sort_order_settings ;;   details) display_suffix_settings ;;
    group)  group_view_settings ;;    index) index_mode_threshold_settings ;;   anim) animation_settings ;;
    mouse)  mouse_mode_settings ;;   backplace) nav_back_place_settings ;;   pickplace) nav_pick_place_settings ;;
  esac
}
# Typed from INSIDE a menu-specific screen (that screen sets  local _MS_CTX=<menu>), Display holds that screen's own
# settings only; everywhere else it is the general (file browser) Display.
display_group_settings() {
  if [ -n "${_MS_CTX:-}" ] && [ -n "${_MS_NAME[$_MS_CTX]:-}" ]; then menu_context_display_settings
  else _st_run "Display" _st_grp_display_build _st_grp_display_act; fi
}

# ── Mouse / touch
mouse_mode_settings() {
  _st_choice_open "Mouse / touch" mouse_mode "Click or tap an item number in a list" "" \
    on  "On  (default) — click / tap selects, double click / double tap opens, wheel / swipe scrolls  (text selection needs Shift)" \
    off "Off — keyboard only; the terminal keeps its own mouse and text selection"
}

# ── Where a list opens (browse.sh: _bvk_place_restore, _bvk_pick_place)
nav_back_place_settings() {
  _st_choice_open "Going back lands on" nav_back_place "Where the folder list opens when you come back to it" "" \
    entered "Where I was (default) — u lands on the folder you came from; after a command the list opens on the row you were on" \
    first   "Row 1 — the list always opens at the top with nothing highlighted"
}
nav_pick_place_settings() {
  _st_choice_open "Pick screens start on" nav_pick_place "Where Delete, Rename, Transfer and the other pick screens open" "" \
    here  "Where I was (default) — the pick screen opens on the row you were on, and its first arrow key starts there" \
    first "Row 1 — the pick screen always opens at the top"
}

# ── Filters
_st_grp_filters_build() {
  local dv="off" fv="$filter_mode"
  if declare -F _disp_load >/dev/null 2>&1 && _disp_load; then dv="on"; fi
  [ "$filter_recursive" = true ] && fv="$filter_mode · recursive"
  _st_reset
  _st_add a "Display filter (.d)" 0 "$dv" dfilter
  _st_add a "Search filter (=)"   0 "$fv" filter
}
_st_grp_filters_act() { case "${_st_tag[$1]}" in dfilter) display_filter_settings ;; filter) filter_mode_settings ;; esac; }
filters_group_settings() { _st_run "Filters" _st_grp_filters_build _st_grp_filters_act; }

# ── Colors
_st_grp_colors_build() {
  _st_reset
  _st_add a "Background color" 0 "#$terminal_bg_color"   bg
  _st_add a "Text color"       0 "#$terminal_text_color" fg
}
_st_grp_colors_act() { case "${_st_tag[$1]}" in bg) terminal_bg_color_settings ;; fg) terminal_text_color_settings ;; esac; }
colors_group_settings() { _st_run "Colors" _st_grp_colors_build _st_grp_colors_act; }

# ── Files & archives
_st_grp_files_build() {
  _st_reset
  _st_add a "Compress format" 0 "${_ARC_LABEL[$compress_format]:-ask}"                                  compress
  _st_add a "Zip hidden (z-)" 0 "$(_hidden_mode_label "$zip_hidden_mode")"          ziphidden
}
_st_grp_files_act() { case "${_st_tag[$1]}" in compress) compress_format_settings ;; ziphidden) zip_hidden_settings ;; esac; }
files_group_settings() { _st_run "Files & archives" _st_grp_files_build _st_grp_files_act; }

# ── Buffers (c- m- k- b- s-)
#  One rule per buffer for the case  c-1,3 as set1  when a set called set1 is ALREADY in that buffer:
#     add     = put the new items into the existing set        replace = the new items take the old set's place
#     deny    = keep the existing set, do nothing              ask     = ask every time (default; also lets you pick another name)
#  (v- → open a buffer → n renames a set.)
_buffer_conflict_label() {
  case "$1" in
    add)     echo "add to it" ;;
    replace) echo "replace it" ;;
    deny)    echo "deny" ;;
    *)       echo "ask every time" ;;
  esac
}
_st_buf_open() {              # <op> <title>
  _st_choice_open "$2" "buffer_conflict_$1" "$2: when a set with the same name already exists" "💫 Saved" \
    add     "Add to it — the new items join the existing set" \
    replace "Replace it — the new items take the existing set's place" \
    deny    "Deny — keep the existing set, change nothing" \
    ask     "Ask every time (default)"
}
_st_grp_buffers_build() {
  _st_reset
  _st_add a "Copy buffer (c-)"     0 "$(_buffer_conflict_label "$buffer_conflict_cp")" cp
  _st_add a "Move buffer (m-)"     0 "$(_buffer_conflict_label "$buffer_conflict_mv")" mv
  _st_add a "Shortcut buffer (k-)" 0 "$(_buffer_conflict_label "$buffer_conflict_sc")" sc
  _st_add a "Bookmark buffer (b-)" 0 "$(_buffer_conflict_label "$buffer_conflict_bm")" bm
  _st_add a "Select buffer (s-)"   0 "$(_buffer_conflict_label "$buffer_conflict_sl")" sl
}
_st_grp_buffers_act() {
  case "${_st_tag[$1]}" in
    cp) _st_buf_open cp "Copy buffer (c-)" ;;
    mv) _st_buf_open mv "Move buffer (m-)" ;;
    sc) _st_buf_open sc "Shortcut buffer (k-)" ;;
    bm) _st_buf_open bm "Bookmark buffer (b-)" ;;
    sl) _st_buf_open sl "Select buffer (s-)" ;;
  esac
}
buffers_group_settings() { _st_run "Buffers — same name twice  (c- m- k- b- s-)" _st_grp_buffers_build _st_grp_buffers_act; }

# ── System
_st_grp_system_build() {
  local _tzabbr; printf -v _tzabbr '%(%Z)T' -1
  _st_reset
  _st_add a "Timezone"             0 "${app_timezone:-system} · $_tzabbr" timezone
  _st_add a "Import nano settings" 0 ""                                    nano
  _st_add a "Nano text wrap"       0 "$(_nano_wrap_label)"                 nanowrap
}
_nano_wrap_label() { case "${nano_wrap:-nowrap}" in wrap) printf 'wrap long lines' ;; *) printf 'no wrap' ;; esac; }
_st_grp_system_act() {
  case "${_st_tag[$1]}" in
    timezone) timezone_settings ;;
    nano)     import_nanorc_settings; _st_note "💫 nano settings added" ;;
    nanowrap) _st_choice_open "Nano text wrap" nano_wrap "Nano: long lines" "" \
                wrap "Wrap — long lines continue on the next screen row (breaks at blanks)" \
                nowrap "No wrap — one line stays one row, the screen scrolls sideways (default)"
              bvk_nano_wrap_apply && _st_note "💫 nano: $(_nano_wrap_label) — written to $(_get_nanorc_file)" ;;
  esac
}
system_group_settings() { _st_run "System" _st_grp_system_build _st_grp_system_act; }

# ── Others > Overrides (read by _ov_resolve: what happens when the name is already taken)
_override_label() { case "$1" in new) echo "keep new" ;; old) echo "keep old" ;; both) echo "keep both" ;; *) echo "ask every time" ;; esac; }
_st_ov_open() {              # <file|dir> <title>
  _st_choice_open "$2" "override_$1" "$2: when the name is already taken" "💫 Saved" \
    new  "Keep new — remove the existing one, replace it with the new one" \
    old  "Keep old — skip that one" \
    both "Keep both — write the new one with a suffix" \
    ask  "Ask every time (default)"
}
_st_grp_overrides_build() {
  _st_reset
  _st_add a "File overrides"   0 "$(_override_label "$override_file")" file
  _st_add a "Folder overrides" 0 "$(_override_label "$override_dir")" dir
}
_st_grp_overrides_act() { case "${_st_tag[$1]}" in file) _st_ov_open file "File overrides" ;; dir) _st_ov_open dir "Folder overrides" ;; esac; }
overrides_group_settings() { _st_run "Overrides" _st_grp_overrides_build _st_grp_overrides_act; }
_st_grp_others_build() { _st_reset; _st_add a "Overrides" 0 "" overrides; }
_st_grp_others_act() { case "${_st_tag[$1]}" in overrides) overrides_group_settings ;; esac; }
others_group_settings() { _st_run "Others" _st_grp_others_build _st_grp_others_act; }

# ── top level
_st_top_build() {
  _st_reset
  _st_add a "Display"             0 "" display
  _st_add a "Filters"             0 "" filters
  _st_add a "Colors"              0 "" colors
  _st_add a "Files & archives"    0 "" files
  _st_add a "Buffers (c- m- k- b- s-)" 0 "" buffers
  _st_add a "Find & replace"      0 "" findrep
  _st_add a "Rename"              0 "" rename
  _st_add a "Change mode (chmod-)" 0 "" chmod
  _st_add a "File API"            0 "" fileapi
  _st_add a "Menu specific"       0 "" menuspec
  _st_add a "System"              0 "" system
  _st_add a "Others"              0 "" others
  _st_add a "Reset all settings"  0 "" reset
}

_st_top_act() {
  case "${_st_tag[$1]}" in
    display) display_group_settings ;;
    filters) filters_group_settings ;;
    colors)  colors_group_settings ;;
    files)   files_group_settings ;;
    buffers) buffers_group_settings ;;
    findrep) find_group_settings ;;
    rename)  rename_group_settings ;;
    chmod)   chmod_group_settings ;;
    fileapi) fileapi_group_settings ;;
    menuspec) menu_specific_settings ;;
    system)  system_group_settings ;;
    others)  others_group_settings ;;
    reset)   restore_all_defaults ;;
  esac
}
