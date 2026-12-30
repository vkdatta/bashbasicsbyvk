#!/usr/bin/env bash
# bashbasicsbyvk_adf_github.sh
# adf-staging='github/open.github.self'  and  'github/open.github.others'
# ════════════════════════════════════════════════════════════════════════════
#  ADF — github → open.github.self / open.github.others   (the screens; the work lives in bashbasicsbyvk_github, helpers in bashbasicsbyvk_ghlib.sh)
#
#  fx → github → open.github.others    other people's projects, READ ONLY (info + download, the same screens and actions as below):
#       c   add GitHub user names: type them comma separated, or choose file(s) that hold them comma separated  (saved on this machine)
#       x   remove saved user names
#       the list is the saved USERS (nothing is fetched yet); pick a user → only THAT user's public repos load; pick a repo →
#       Stable / Tags / Branches tabs with  g (download)  i-N (info)  rf  u  only.
#  Every repo screen has a Branches tab: a repo that keeps no tags or releases is downloaded by branch (clone --branch).
#
#  fx → github → open.github.self      YOUR repos (everything below)
#    1. finds your GitHub key on this machine (environment, ~/.bashrc and the secrets files it sources, gh CLI, git-credentials,
#       netrc). None found → says so and tells you to put  export GITHUB_TOKEN="..."  in ~/.bashrc (or the secrets file it sources).
#    2. shows ALL your repos (always read live from GitHub; rf reads them again).  Pick one → two tabs, like the upgrade loop:   📦 Stable   🔖 Tags      (←/→)
#    3. on a tab, pick rows:   N · 1,3-5 · a (all) · a-2 (all except 2)   → an action menu, or type the action directly:
#         c        create a stable release (Stable tab) / a tag (Tags tab)
#         e[-SEL]  edit: title, notes, tag message, commit message — one item (editor) or many (set / find+replace / prepend / append)
#         r[-SEL]  rename: prefix, suffix, find+replace, regex, or each by hand — every new name is checked for conflicts first
#         d[-SEL]  delete: release only / release + tag (Stable) · tag only / tag + release (Tags)
#         g[-SEL]  download = clone at that tag, with a depth or the full history, optionally with the release notes and files
#         i-N      info      rf  reload      u  back
#
#  Your key is never typed, shown, stored or put on a command line: the engine reads it itself (see its header).
# ════════════════════════════════════════════════════════════════════════════

_GHX_LOGIN=""; _GHX_SRC=""; _GHX_MSG=""; _GHX_NAV=""
_GHX_REPO=""; _GHX_TAB="stable"
declare -ga _GHX_R_NAME=() _GHX_R_VIS=() _GHX_R_FLAGS=() _GHX_R_PUSHED=() _GHX_R_DESC=()
declare -ga _GHX_S_TAG=() _GHX_S_NAME=() _GHX_S_DATE=() _GHX_S_FLAGS=()
declare -ga _GHX_T_TAG=() _GHX_T_TYPE=() _GHX_T_SHA=() _GHX_T_STATE=()
declare -gA _GHX_S_HAS=()
declare -ga _GHX_PICK=()
_GHX_BUSY=""
_GHX_RO=0                                                  # 1 = other people's repos: no create / edit / rename / delete anywhere
declare -ga _GHX_USERS=()
_GHX_USER=""                                               # the saved user whose repos are open
declare -ga _GHX_B_NAME=() _GHX_B_SHA=() _GHX_B_FLAG=(); _GHX_B_FOR=""; _GHX_B_ERR=""   # branches of _GHX_REPO (loaded when the tab is first drawn)

# ── key
_ghx_no_key_help() {
  echo
  echo "🔑 No GitHub key was found on this machine."
  echo "   Put a token in your ~/.bashrc, or in the secrets file your ~/.bashrc sources:"
  echo
  echo "       export GITHUB_TOKEN=\"ghp_xxxxxxxxxxxxxxxxxxxx\""
  echo
  echo "   then open a new shell (or run  source ~/.bashrc ) and start  o  again."
  echo "   Make one at GitHub → Settings → Developer settings → Personal access tokens"
  echo "   (classic: scope 'repo' · fine-grained: Contents + Metadata, read and write)."
  echo
  echo "   Looked at:"
  local f; for f in "$@"; do echo "     • $f"; done
}

_ghx_sign_in() {                 # sets _GHX_LOGIN / _GHX_SRC and exports BVK_GH_PICK, or leaves a message in _GHX_MSG
  local out kind
  local -a f=()
  _GHX_MSG=""
  out="$(_gh_run auth 2>/dev/null)"
  IFS="$_GH_US" read -r -a f <<<"$out"
  kind="${f[0]:-}"
  case "$kind" in
    OK)       _GHX_LOGIN="${f[1]}"; _GHX_SRC="${f[2]}"; export BVK_GH_PICK="${f[3]}"; return 0 ;;
    NONE)     _GHX_MSG="none"; _GHX_NONE=("${f[@]:1}"); return 1 ;;
    REJECTED) _GHX_MSG="GitHub rejected the key it found (${f[1]:-expired or revoked}). Put a fresh token in ~/.bashrc or the secrets file it sources, then start o again."; return 1 ;;
    *)        _GHX_MSG="${f[1]:-could not reach GitHub (offline?)}"; return 1 ;;
  esac
}

# ── data
# _ghx_fetch_repos   key check + repo list, live, in ONE engine run. Sets _GHX_LOGIN / _GHX_SRC, exports BVK_GH_PICK;
# on failure leaves the reason in _GHX_MSG.
_ghx_fetch_repos() {
  local out n v fl p d
  local -a f=()
  _GHX_MSG=""
  out="$(_gh_run open "${#_GHX_R_NAME[@]}" 2>/dev/null)"
  IFS="$_GH_US" read -r -a f <<<"${out%%$'\n'*}"
  case "${f[0]:-}" in
    OK)       _GHX_LOGIN="${f[1]}"; _GHX_SRC="${f[2]}"; export BVK_GH_PICK="${f[3]}" ;;
    NONE)     _GHX_MSG="none"; _GHX_NONE=("${f[@]:1}"); return 1 ;;
    REJECTED) _GHX_MSG="GitHub rejected the key it found (${f[1]:-expired or revoked}). Put a fresh token in ~/.bashrc or the secrets file it sources, then start o again."; return 1 ;;
    *)        _GHX_MSG="${f[1]:-could not reach GitHub (offline, or API rate limit)}"; return 1 ;;
  esac
  _GHX_R_NAME=(); _GHX_R_VIS=(); _GHX_R_FLAGS=(); _GHX_R_PUSHED=(); _GHX_R_DESC=()
  while IFS="$_GH_US" read -r n v fl p d; do
    [ -n "$n" ] && [ -n "$v" ] || continue
    _GHX_R_NAME+=("$n"); _GHX_R_VIS+=("$v"); _GHX_R_FLAGS+=("$fl"); _GHX_R_PUSHED+=("$p"); _GHX_R_DESC+=("$d")
  done <<<"${out#*$'\n'}"
  return 0
}

_ghx_load_repo() {               # releases (stable) + tags of $_GHX_REPO
  local rel tags t n d id fl b ty sha rid st
  rel="$(_gh_run releases "$_GHX_REPO" 2>/dev/null)" || { _GHX_MSG="could not read the releases of $_GHX_REPO (offline, no access, or API rate limit)"; return 1; }
  tags="$(_gh_run tags "$_GHX_REPO" 2>/dev/null)"    || { _GHX_MSG="could not read the tags of $_GHX_REPO"; return 1; }
  _GHX_S_TAG=(); _GHX_S_NAME=(); _GHX_S_DATE=(); _GHX_S_FLAGS=(); _GHX_S_HAS=()
  _GHX_T_TAG=(); _GHX_T_TYPE=(); _GHX_T_SHA=(); _GHX_T_STATE=(); _GHX_B_FOR=""; _GHX_B_ERR=""
  while IFS="$_GH_US" read -r t n d id fl b; do
    [ -n "$t" ] || continue
    _GHX_S_TAG+=("$t"); _GHX_S_NAME+=("$n"); _GHX_S_DATE+=("$d"); _GHX_S_FLAGS+=("$fl"); _GHX_S_HAS["$t"]=1
  done <<<"$rel"
  while IFS="$_GH_US" read -r t ty sha rid st; do
    [ -n "$t" ] || continue
    _GHX_T_TAG+=("$t"); _GHX_T_TYPE+=("$ty"); _GHX_T_SHA+=("$sha"); _GHX_T_STATE+=("$st")
  done <<<"$tags"
  return 0
}

_ghx_load_branches() {           # the Branches tab: read once per repo, on first draw (the other tabs never wait for it)
  local out n sha df pr
  _GHX_B_NAME=(); _GHX_B_SHA=(); _GHX_B_FLAG=(); _GHX_B_ERR=""; _GHX_B_FOR="$_GHX_REPO"
  out="$(_gh_run branches "$_GHX_REPO" 2>/dev/null)" || { _GHX_B_ERR="could not read the branches of $_GHX_REPO (rf tries again)"; return 1; }
  while IFS="$_GH_US" read -r n sha df pr; do
    [ -n "$n" ] || continue
    _GHX_B_NAME+=("$n"); _GHX_B_SHA+=("$sha"); _GHX_B_FLAG+=("$df${pr:+ $pr}")
  done <<<"$out"
  return 0
}

_ghx_reload() {
  _ghx_load_repo || echo "❌ ${_GHX_MSG:-reload failed}"
}

# ── repos screen
ghp_build() {
  local i rows=()
  for i in "${!_GHX_R_NAME[@]}"; do rows+=("${_GHX_R_NAME[$i]} ${_GHX_R_VIS[$i]} ${_GHX_R_DESC[$i]}"); done
  _xui_begin_items "${rows[@]}"
}

_ghx_repo_tags() {           # SLOT -> _GHX_TAGS ("  fork  archived"): the repo lists (ghp, ghu)
  _GHX_TAGS=""
  case "${_GHX_R_FLAGS[$1]}" in *F*) _GHX_TAGS+="  fork" ;; esac
  case "${_GHX_R_FLAGS[$1]}" in *A*) _GHX_TAGS+="  archived" ;; esac
}
ghp_row() {
  _xui_slot "$1"; local s="$_XUI_SLOT" ic="📂" tag=""
  [ "${_GHX_R_VIS[$s]}" = private ] && ic="🔒"
  _ghx_repo_tags "$s"; tag=$_GHX_TAGS
  printf -v _vp_line '%s %-34s %s%s' "$ic" "$(_xui_trunc "${_GHX_R_NAME[$s]}" 34)" "${_GHX_R_PUSHED[$s]:-—}" "$tag"
}

ghp_header() {                                     # template 7P68NA
  _tpl_list_header "🐙 GitHub   $(_bvk_n ${#_GHX_R_NAME[@]} repo) · signed in as ${_GHX_LOGIN}" "🔑 key: $_GHX_SRC"$'\n'"📂 downloads go to: $_GHX_NAV"
}

ghp_footer() { _mc_footer_std -T 7P68NA "#Select a number to open that repo"; }

_ghp_cmd() {
  case "$1" in
    rf) _ghx_fetch_repos || echo "❌ ${_GHX_MSG:-Reload failed.}"; return 0 ;;
    [0-9]*) _ghx_pick_repo "$1" || return 1
      _xui_enter
      _xui_screen ghr
      _xui_loop _ghr_cmd
      _xui_leave
      return 0 ;;
    fx|sw|api|.r|-u) echo "🔙 Go back with  u  first."; return 1 ;;
    *) return 9 ;;
  esac
}

# a typed row number of a repo list → _GHX_REPO + its releases and tags loaded (the caller then opens ghr or ghq)
_ghx_pick_repo() {
  _xui_row "$1" || { _bvk_invalid; return 1; }
  _GHX_REPO="${_GHX_R_NAME[$_XUI_SLOT]}"; _GHX_TAB="stable"
  if ! _ghx_load_repo; then echo "❌ $_GHX_MSG"; return 1; fi
  [ "${#_GHX_S_TAG[@]}" -eq 0 ] && [ "${#_GHX_T_TAG[@]}" -eq 0 ] && _GHX_TAB="branches"    # no releases, no tags: the branches are all there is
  return 0
}

# ── repo screen: Stable / Tags
# Tabs: defined once in the master template (bashbasicsbyvk_tabmenu.sh); the title is the repo's name, so the header passes it
_tm_define ghr _GHX_TAB "🐙 repo" "GitHub" stable:"📦 Stable" tags:"🔖 Tags" branches:"🌿 Branches"

ghr_build() {
  local i rows=()
  if [ "$_GHX_TAB" = stable ]; then
    for i in "${!_GHX_S_TAG[@]}"; do rows+=("${_GHX_S_TAG[$i]} ${_GHX_S_NAME[$i]}"); done
  elif [ "$_GHX_TAB" = branches ]; then
    [ "$_GHX_B_FOR" = "$_GHX_REPO" ] || _ghx_load_branches
    for i in "${!_GHX_B_NAME[@]}"; do rows+=("${_GHX_B_NAME[$i]} ${_GHX_B_FLAG[$i]}"); done
  else
    for i in "${!_GHX_T_TAG[@]}"; do rows+=("${_GHX_T_TAG[$i]} ${_GHX_T_TYPE[$i]} ${_GHX_T_STATE[$i]}"); done
  fi
  _xui_begin_items "${rows[@]}"
}

ghr_row() {
  _xui_slot "$1"; local s="$_XUI_SLOT" line
  if [ "$_GHX_TAB" = stable ]; then
    printf -v line '📦 %-18s' "$(_xui_trunc "${_GHX_S_TAG[$s]}" 18)"
    [ -n "${_GHX_S_DATE[$s]}" ] && line+="  ${_GHX_S_DATE[$s]}"
    [ -n "${_GHX_S_NAME[$s]}" ] && [ "${_GHX_S_NAME[$s]}" != "${_GHX_S_TAG[$s]}" ] && line+="  — $(_xui_trunc "${_GHX_S_NAME[$s]}" 22)"
    [ "$s" -eq 0 ] && line+="  (latest)"
  elif [ "$_GHX_TAB" = branches ]; then
    printf -v line '🌿 %-26s %s' "$(_xui_trunc "${_GHX_B_NAME[$s]}" 26)" "${_GHX_B_SHA[$s]}"
    [ -n "${_GHX_B_FLAG[$s]}" ] && line+="  ${_GHX_B_FLAG[$s]}"
  else
    printf -v line '🔖 %-18s %-11s' "$(_xui_trunc "${_GHX_T_TAG[$s]}" 18)" "${_GHX_T_TYPE[$s]}"
    case "${_GHX_T_STATE[$s]}" in stable) line+=" ✓ stable" ;; pre) line+=" pre-release" ;; draft) line+=" draft" ;; esac
    [ "$s" -eq 0 ] && line+="  (newest)"
  fi
  _vp_line="$line"
}

_ghx_empty_note() {          # STABLE TAGS BRANCHES texts -> _GHX_NOTE for the open tab, "" when it has rows
  _GHX_NOTE=""
  [ "${#items[@]}" -eq 0 ] || return 0
  case "$_GHX_TAB" in stable) _GHX_NOTE=$1 ;; tags) _GHX_NOTE=$2 ;; branches) _GHX_NOTE=$3 ;; esac
}
ghr_header() {                                     # template V3PX4Y: the title is the repo (GitHub|stable · tags)
  _ghx_empty_note \
    "No stable releases yet — c creates one, or open the Tags / Branches tab." \
    "No tags yet — c creates one, or download a branch (Branches tab)." \
    "${_GHX_B_ERR:-No branches (an empty repo).}"
  local _n=$_GHX_NOTE
  _tm_head -t "🐙 $_GHX_REPO" -n "$_n" ghr
}

ghr_footer() { _tm_footer; }                    # u q h cc: every other key (c e r d g i-N rf, N · 1,3-5 · a · a-2) is listed by cc

# the picked display rows (_XUI_SEL) → tag names in _GHX_PICK
_ghx_pick_names() {
  _GHX_PICK=(); local r
  for r in "${_XUI_SEL[@]}"; do
    _xui_slot "$r"
    case "$_GHX_TAB" in
      stable)   _GHX_PICK+=("${_GHX_S_TAG[$_XUI_SLOT]}") ;;
      branches) _GHX_PICK+=("${_GHX_B_NAME[$_XUI_SLOT]}") ;;
      *)        _GHX_PICK+=("${_GHX_T_TAG[$_XUI_SLOT]}") ;;
    esac
  done
}

_ghx_show_picked() {
  local t n=0
  for t in "${_GHX_PICK[@]}"; do
    n=$((n+1)); [ "$n" -le 12 ] && echo "     • $t"
  done
  [ "$n" -gt 12 ] && echo "     … and $((n-12)) more"
}

# a job folder: plain files, so nothing a person typed is ever quoted, evaluated or put on a command line
_ghx_job_new() {
  _GHX_JOB="$(mktemp -d 2>/dev/null)" || { echo "❌ no temp folder"; return 1; }
  printf '%s' "$_GHX_REPO" > "$_GHX_JOB/repo"
}
_ghx_job_tags() {                # the picked names → the job: tags, or (Branches tab) branches
  local t f=tags; [ "$_GHX_TAB" = branches ] && f=branches
  : > "$_GHX_JOB/$f"; for t in "${_GHX_PICK[@]}"; do printf '%s\n' "$t" >> "$_GHX_JOB/$f"; done
}
_ghx_job_run_keep() {            # _ghx_job_run_keep <engine command> [extra]   runs it, leaves the job folder (the caller reads its results, then removes it)
  local cmd="$1"; shift
  echo
  declare -F _sl_hold >/dev/null 2>&1 && _sl_hold            # git prints its own progress: smartload stays out of the way
  _gh_run "$cmd" --job "$_GHX_JOB" "$@"; local rc=$?
  declare -F _sl_release >/dev/null 2>&1 && _sl_release
  echo
  return $rc
}
_ghx_job_run() {                 # _ghx_job_run <engine command> [extra]
  _ghx_job_run_keep "$@"; local rc=$?
  rm -rf "$_GHX_JOB"; _GHX_JOB=""
  return $rc
}

# text in the editor (notes and messages are several lines); keeps every byte, trailing newlines included
_ghx_editor() {                  # _ghx_editor <initial-text>  → $_GHX_TEXT ; rc 1 = nothing saved
  local f x; f="$(mktemp 2>/dev/null)" || return 1
  printf '%s' "$1" > "$f"
  _rl_editor "$f"
  x="$(cat "$f"; printf x)"; rm -f "$f"
  _GHX_TEXT="${x%x}"
  return 0
}

_ghx_current() {                 # _ghx_current <tag> <field>  → raw text on stdout
  _gh_run get "$_GHX_REPO" "$1" "$2" 2>/dev/null
}

_ghx_field_name() { case "$1" in t) echo "release title" ;; n) echo "release notes" ;; m) echo "tag message" ;; c) echo "commit message" ;; esac; }
_ghx_field_file() { case "$1" in t) echo title ;; n) echo body ;; m) echo tag_message ;; c) echo commit_message ;; esac; }

# ask what to do with ONE field of every picked item → writes <field>.mode/.a/.b into the job
_ghx_ask_field() {
  local k="$1" name file mode cur new a b multi=0
  name="$(_ghx_field_name "$k")"; file="$(_ghx_field_file "$k")"
  [[ "$k" == [nmc] ]] && multi=1
  if [ "${#_GHX_PICK[@]}" -eq 1 ]; then
    cur="$(_ghx_current "${_GHX_PICK[0]}" "$file"; printf x)"; cur="${cur%x}"
    if [ "$multi" = 1 ]; then
      echo "   📝 $name of ${_GHX_PICK[0]} — the editor opens; save and close it."
      _ghx_editor "$cur" || return 1; new="$_GHX_TEXT"
    else
      _bvk_read new "   New $name: " -i "$cur" -I || return 1
    fi
    if [ "$new" = "$cur" ]; then echo "   (the $name is unchanged — skipped)"; return 2; fi
    printf '%s' set > "$_GHX_JOB/$file.mode"; printf '%s' "$new" > "$_GHX_JOB/$file.a"
    return 0
  fi
  _bvk_menu mode -t "How to change the $name of ${#_GHX_PICK[@]} items" -i "📝" \
    "s:Set it to one new text for all" "f:Find and replace a piece of text" "p:Add text at the start" "a:Add text at the end" || return 1
  local hint=""; [ "$multi" = 1 ] && hint="  (type \\n for a new line)"
  case "$mode" in
    s) if [ "$multi" = 1 ]; then echo "   📝 the editor opens: write the text every item gets."; _ghx_editor "" || return 1; a="$_GHX_TEXT"
       else _bvk_read a "   New $name for all: " -I || return 1; fi
       printf '%s' set > "$_GHX_JOB/$file.mode"; printf '%s' "$a" > "$_GHX_JOB/$file.a" ;;
    f) _bvk_read a "   Find$hint: " -I || return 1; [ -n "$a" ] || { echo "   (nothing to find)"; return 2; }
       _bvk_read b "   Replace with (empty = remove it)$hint: " -I || return 1
       [ "$multi" = 1 ] && { a="$(printf '%b' "$a")"; b="$(printf '%b' "$b")"; }
       printf '%s' replace > "$_GHX_JOB/$file.mode"; printf '%s' "$a" > "$_GHX_JOB/$file.a"; printf '%s' "$b" > "$_GHX_JOB/$file.b" ;;
    p|a) _bvk_read a "   Text to add (used exactly as typed — include a space or \\n yourself)$hint: " -I || return 1
       [ -n "$a" ] || return 2
       [ "$multi" = 1 ] && a="$(printf '%b' "$a")"
       [ "$mode" = p ] && printf '%s' prepend > "$_GHX_JOB/$file.mode" || printf '%s' append > "$_GHX_JOB/$file.mode"
       printf '%s' "$a" > "$_GHX_JOB/$file.a" ;;
  esac
  return 0
}

# ── actions
# Every wizard below is a step list (_mc_steps: u = ONE QUESTION BACK, never out of the whole wizard).  A step returns
#   0 answered · 1 u (back) · 3 cancelled (message printed) · 5 not asked now.   The steps share the wizard's locals.
# _ghx_yes_rc RC [ANS]: the rc of a yes/no step from _bvk_ask's rc and the answer (yes → 0, no → "Cancelled" 3, u → 1)
_ghx_yes_rc() {
  case "$1" in 1) return 1 ;; 0) case "${2:-}" in [yY]|[yY][eE][sS]) return 0 ;; esac ;; esac
  echo "🚫 Cancelled"; return 3
}

# ── edit
_ghx_s_ed_fields() {
  _bvk_menu fields -m -t "Edit $(_bvk_n ${#_GHX_PICK[@]} item)" -i "📝" -q "What do you want to change?" \
    "t:Release title" "n:Release notes" "m:Tag message" "c:Commit message" || { _bvk_back && return 1; return 3; }
  [ -n "$fields" ] || { echo "🚫 Nothing chosen."; return 3; }
  return 0
}
_ghx_s_ed_ask() {                # one question per chosen field; u at any of them = the field menu again
  local k rc
  any=0
  [ -n "${_GHX_JOB:-}" ] && rm -rf "$_GHX_JOB"; _GHX_JOB=""
  _ghx_job_new || return 3
  for k in $fields; do
    _ghx_ask_field "$k"; rc=$?
    [ "$rc" = 1 ] && return 1
    [ "$rc" = 0 ] && any=1
  done
  [ "$any" = 1 ] || { echo "📜  Nothing to change."; return 3; }
  _ghx_job_tags
  echo; echo "📝 Change:"
  for k in t n m c; do [ -f "$_GHX_JOB/$(_ghx_field_file "$k").mode" ] && echo "   • $(_ghx_field_name "$k")  ($(<"$_GHX_JOB/$(_ghx_field_file "$k").mode"))"; done
  echo "   on:"; _ghx_show_picked
  return 0
}
_ghx_s_ed_move() {
  [ -f "$_GHX_JOB/commit_message.mode" ] || return 5
  echo
  echo "❗ A commit cannot be edited in place: this makes a NEW commit with the same files and parents"
  echo "   (signatures are lost) and moves the tag(s) to it. Branches keep the old commit unless you say so."
  local rc; rm -f "$_GHX_JOB/move_branch"
  _bvk_ask ans "Also move any branch that ends exactly at the old commit?"; rc=$?
  (( rc == 0 )) && { case "$ans" in [yY]*) printf '1' > "$_GHX_JOB/move_branch" ;; esac; return 0; }
  (( rc == 1 )) && return 1
  echo "🚫 Cancelled"; return 3
}
_ghx_s_ed_apply() {
  local rc
  if [ -f "$_GHX_JOB/tag_message.mode" ]; then echo "   📜 A tag message change replaces the tag (same commit); a lightweight tag becomes annotated."; fi
  _bvk_ask ans "Apply to $(_bvk_n ${#_GHX_PICK[@]} item)?"; rc=$?
  _ghx_yes_rc "$rc" "$ans"
}
_ghx_edit() {
  local fields="" ans="" any=0 rc
  _mc_steps _ghx_s_ed_fields _ghx_s_ed_ask _ghx_s_ed_move _ghx_s_ed_apply; rc=$?
  if (( rc )); then [ -n "${_GHX_JOB:-}" ] && rm -rf "$_GHX_JOB"; _GHX_JOB=""; return 1; fi
  _ghx_job_run edit
  _ghx_reload
}

# ── rename
_ghx_s_rn_rule() {
  [ "${#_GHX_PICK[@]}" -eq 1 ] && { rule=m; return 5; }
  _bvk_menu rule -t "Rename ${#_GHX_PICK[@]} items" -i "🔤" \
    "p:Add a prefix to every name" "s:Add a suffix to every name" "f:Find and replace text in every name" "x:Regex replace (\\1 = a group)" "m:Type each new name" || { _bvk_back && return 1; return 3; }
  return 0
}
_ghx_s_rn_a() {                  # prefix / suffix / the text to find / the pattern
  local q
  case "$rule" in
    p) q="Prefix" ;; s) q="Suffix" ;; f) q="Find" ;; x) q='Pattern (python regex, e.g.  ^v(.*)$ )' ;; *) return 5 ;;
  esac
  _xui_ask "$q" || return 1
  a="$_XUI_IN"
  case "$rule" in
    p) printf '%s' prefix > "$_GHX_JOB/rule.mode"; printf '%s' "$a" > "$_GHX_JOB/rule.a" ;;
    s) printf '%s' suffix > "$_GHX_JOB/rule.mode"; printf '%s' "$a" > "$_GHX_JOB/rule.a" ;;
  esac
  return 0
}
_ghx_s_rn_b() {                  # the replacement of find / regex (empty = remove it)
  case "$rule" in
    f) _bvk_read b "   Replace with (empty = remove it): " -I || return 1
       printf '%s' replace > "$_GHX_JOB/rule.mode" ;;
    x) _bvk_read b "   Replacement (e.g.  release-\\1 ): " -I || return 1
       printf '%s' regex > "$_GHX_JOB/rule.mode" ;;
    *) return 5 ;;
  esac
  printf '%s' "$a" > "$_GHX_JOB/rule.a"; printf '%s' "$b" > "$_GHX_JOB/rule.b"
  return 0
}
_ghx_s_rn_map() {                # type each new name
  [ "$rule" = m ] || return 5
  local t new
  printf '%s' manual > "$_GHX_JOB/rule.mode"; : > "$_GHX_JOB/map"
  for t in "${_GHX_PICK[@]}"; do
    _bvk_read new "   $t → " -i "$t" -I || return 1
    printf '%s\t%s\n' "$t" "$new" >> "$_GHX_JOB/map"
  done
  return 0
}
_ghx_s_rn_ok() {
  local rc
  echo; echo "🔤 Checking every new name against the tags and releases of $_GHX_REPO …"
  _gh_run rename --job "$_GHX_JOB" --plan || { echo; return 3; }
  echo "   Releases follow their tags; a release title that equals the old tag name is renamed too."
  _bvk_ask ans "Rename now?"; rc=$?
  _ghx_yes_rc "$rc" "$ans"
}
_ghx_rename() {
  local rule="" a="" b="" ans="" rc
  _ghx_job_new || return 1
  _ghx_job_tags
  _mc_steps _ghx_s_rn_rule _ghx_s_rn_a _ghx_s_rn_b _ghx_s_rn_map _ghx_s_rn_ok; rc=$?
  (( rc )) && { rm -rf "$_GHX_JOB"; _GHX_JOB=""; return 1; }
  _ghx_job_run rename
  _ghx_reload
}

# ── delete
_ghx_s_del_what() {
  if [ "$_GHX_TAB" = stable ]; then
    _bvk_menu what -t "Delete $(_bvk_n ${#_GHX_PICK[@]} "stable release" "stable releases")" -i "🚮" \
      "r:Delete the release only (the git tag stays)" "b:Delete the release AND its git tag" || { _bvk_back && return 1; return 3; }
  else
    _bvk_menu what -t "Delete $(_bvk_n ${#_GHX_PICK[@]} tag)" -i "🚮" \
      "t:Delete the tag only (a release on it becomes a draft on GitHub)" "b:Delete the tag AND its release" || { _bvk_back && return 1; return 3; }
  fi
  return 0
}
_ghx_s_del_ok() {
  local rc
  echo; echo "🚮 Delete from $_GHX_REPO  (cannot be undone from here):"; _ghx_show_picked
  case "$what" in r) echo "   → release only" ;; t) echo "   → tag only" ;; b) echo "   → release and tag" ;; esac
  _bvk_ask ans "Delete $(_bvk_n ${#_GHX_PICK[@]} item)?" -d none; rc=$?
  _ghx_yes_rc "$rc" "$ans"
}
_ghx_delete() {
  local what="" ans=""
  _mc_steps _ghx_s_del_what _ghx_s_del_ok || return 1
  _ghx_job_new || return 1; _ghx_job_tags
  case "$what" in r) printf 1 > "$_GHX_JOB/release" ;; t) printf 1 > "$_GHX_JOB/tag" ;; b) printf 1 > "$_GHX_JOB/release"; printf 1 > "$_GHX_JOB/tag" ;; esac
  _ghx_job_run delete
  _ghx_reload
}

# ── download
_ghx_s_dl_how() {
  _bvk_menu how -t "Download $(_bvk_n ${#_GHX_PICK[@]} item) — clone at the $([ "$_GHX_TAB" = branches ] && echo branch || echo tag)" -i "⏬" \
    "d:With depth — only the last N commits (fast, small)" "f:Without depth — the full history" || { _bvk_back && return 1; return 3; }
  return 0
}
_ghx_s_dl_depth() {
  depth=0
  [ "$how" = d ] || return 5
  _xui_ask "Depth (number of commits)" 1 || return 1
  [[ "$_XUI_IN" =~ ^[0-9]+$ ]] && [ "$_XUI_IN" -ge 1 ] || { echo "❌ Depth must be a number, 1 or more."; return 3; }
  depth="$_XUI_IN"
  return 0
}
_ghx_s_dl_rel() {
  [ "$_GHX_TAB" = branches ] && return 5                     # a branch has no release notes / files
  local rc
  _bvk_ask withrel "Also download the release notes and files (assets) of tags that have a release?"; rc=$?
  (( rc == 0 )) && return 0
  (( rc == 1 )) && return 1
  echo "🚫 Cancelled"; return 3
}
_ghx_s_dl_dest() {
  _bvk_dest_pick "$_GHX_NAV"; local rc=$?          # asks only when the nav path and the cd path differ
  (( rc )) && return $rc
  dest="$_BVK_DEST"
  return 0
}
# Every target folder goes through the override matrix BEFORE git runs (Settings > Others > Overrides): the engine only writes where it is told.
_ghx_dl_plan() {                 # → $_GHX_JOB/targets ; arrays _GHX_DL_* hold what to finish after the run. rc 0 · 2 cancelled
  local kind item name tgt rc i=0 line; local -a plan=()
  mapfile -t plan < <(_gh_run clone-names --job "$_GHX_JOB")      # read first: the questions below must read the keyboard, not this list
  _ov_begin; _GHX_DL_KEY=(); _GHX_DL_ASIDE=(); _GHX_DL_TGT=(); : > "$_GHX_JOB/targets"
  for line in "${plan[@]}"; do
    IFS=$'\t' read -r kind item name <<<"$line"
    _OV_PLAN+=("$dest/$name")
    [ "$kind" = t ] && [[ "$withrel" == [yY]* ]] && _OV_PLAN+=("$dest/$name-release")
  done
  for line in "${plan[@]}"; do
    IFS=$'\t' read -r kind item name <<<"$line"
    _ov_resolve "$dest/$name" dir; rc=$?
    (( rc == 2 )) && return 2
    (( rc == 1 )) && continue
    printf '%s\t%s\t%s\n' "$kind" "$item" "$_OV_TARGET" >> "$_GHX_JOB/targets"
    _GHX_DL_KEY[i]="$kind:$item"; _GHX_DL_ASIDE[i]="$_OV_ASIDE"; _GHX_DL_TGT[i]="$_OV_TARGET"; i=$((i+1))
    if [ "$kind" = t ] && [[ "$withrel" == [yY]* ]]; then       # the release folder beside it (only if the tag has a release: finished by the engine's report)
      _ov_resolve "$_OV_TARGET-release" dir; rc=$?
      (( rc == 2 )) && return 2
      (( rc == 1 )) && continue
      printf 'r\t%s\t%s\n' "$item" "$_OV_TARGET" >> "$_GHX_JOB/targets"
      _GHX_DL_KEY[i]="r:$item"; _GHX_DL_ASIDE[i]="$_OV_ASIDE"; _GHX_DL_TGT[i]="$_OV_TARGET"; i=$((i+1))
    fi
  done
  return 0
}
_ghx_dl_finish() {               # a replaced folder is dropped when its new one arrived, put back when it did not
  local i k res rc
  res="$(cat "$_GHX_JOB/results" 2>/dev/null)"
  for i in "${!_GHX_DL_KEY[@]}"; do
    k="${_GHX_DL_KEY[i]}"; rc=1
    case "$k" in
      r:*) grep -qE $'^rel\tr\t'"${k#r:}"'$' <<<"$res" && rc=0 ;;
      *)   grep -qE $'^ok\t'"${k%%:*}"$'\t'"${k#*:}"'$' <<<"$res" && rc=0 ;;
    esac
    _ov_finish "${_GHX_DL_ASIDE[i]}" "${_GHX_DL_TGT[i]}" "$rc"
  done
}
_ghx_download() {
  local how="" depth=0 withrel="" ans="" dest="" rc
  _mc_steps _ghx_s_dl_how _ghx_s_dl_depth _ghx_s_dl_rel _ghx_s_dl_dest || return 1
  _ghx_job_new || return 1; _ghx_job_tags
  printf '%s' "$dest" > "$_GHX_JOB/dest"; printf '%s' "$depth" > "$_GHX_JOB/depth"
  [[ "$withrel" == [yY]* ]] && printf 1 > "$_GHX_JOB/with_release"
  echo; echo "⏬ $(_bvk_n ${#_GHX_PICK[@]} item) → $dest/$(_xui_trunc "${_GHX_REPO#*/}" 30)-<tag>/   ($([ "$depth" -gt 0 ] && echo "depth $depth" || echo "full history")$([[ "$withrel" == [yY]* ]] && echo ", with release notes and files"))"
  mkdir -p -- "$dest" 2>/dev/null
  _ghx_dl_plan || { local i; for i in "${!_GHX_DL_KEY[@]}"; do _ov_finish "${_GHX_DL_ASIDE[i]}" "${_GHX_DL_TGT[i]}" 1; done   # cancelled: put every set-aside folder back
                    rm -rf "$_GHX_JOB"; _GHX_JOB=""; echo "🚫 Cancelled"; return 3; }
  _ghx_job_run_keep clone; rc=$?
  _ghx_dl_finish
  rm -rf "$_GHX_JOB"; _GHX_JOB=""
  return $rc
}

# ── create a tag / a stable release
_ghx_s_cr_tag() {
  local t
  _xui_ask "Tag name (e.g. v1.2.0)" || return 1
  tag="$_XUI_IN"; exists=0
  for t in "${_GHX_T_TAG[@]}"; do [ "$t" = "$tag" ] && exists=1; done
  if [ "$exists" = 1 ]; then
    if [ "$_GHX_TAB" = tags ]; then echo "❌ The tag '$tag' already exists."; return 3; fi
    echo "   '$tag' is an existing tag — the release is attached to it."
  fi
  return 0
}
_ghx_s_cr_target() {
  [ "$exists" = 1 ] && return 5
  _bvk_read target "   Branch, tag or commit to build it from (Enter = the default branch): " -I || return 1       # u = back, never "use the default"
  return 0
}
_ghx_s_cr_tagmsg() {
  [ "$exists" = 1 ] && return 5
  local rc; msg=""
  _bvk_ask ans "Make it an annotated tag with a message?"; rc=$?
  (( rc == 1 )) && return 1
  (( rc == 0 )) || { echo "🚫 Cancelled"; return 3; }
  case "$ans" in [yY]*) echo "   📝 the editor opens: write the tag message."; _ghx_editor "" && msg="$_GHX_TEXT" ;; esac
  return 0
}
_ghx_s_cr_title() {
  _bvk_read title "   Release title (Enter = the tag name): " -I || return 1       # u = back, never "use the default"
  return 0
}
_ghx_s_cr_notes() {
  local rc; body=""
  _bvk_ask ans "Write the release notes now (opens the editor)?"; rc=$?
  (( rc == 1 )) && return 1
  (( rc == 0 )) || { echo "🚫 Cancelled"; return 3; }
  case "$ans" in [yY]*) _ghx_editor "" && body="$_GHX_TEXT" ;; esac
  return 0
}
_ghx_create() {
  local tag="" target="" title="" ans="" msg="" body="" exists=0 rc
  if [ "$_GHX_TAB" = stable ]; then echo; echo "📦 New stable release in $_GHX_REPO"; else echo; echo "🔖 New tag in $_GHX_REPO"; fi
  if [ "$_GHX_TAB" = tags ]; then
    _mc_steps _ghx_s_cr_tag _ghx_s_cr_target _ghx_s_cr_tagmsg || return 1
    _ghx_job_new || return 1
    printf '%s' "$tag" > "$_GHX_JOB/tag"; printf '%s' "$target" > "$_GHX_JOB/target"; printf '%s' "$msg" > "$_GHX_JOB/tag_message"
    _ghx_job_run create-tag && {
      _bvk_ask ans "Also publish a stable release for it?"
      case "$ans" in [yY]*) _ghx_create_release_for "$tag" ;; esac; }
    _ghx_reload; return 0
  fi
  _mc_steps _ghx_s_cr_tag _ghx_s_cr_target _ghx_s_cr_tagmsg _ghx_s_cr_title _ghx_s_cr_notes || return 1
  _ghx_job_new || return 1
  printf '%s' "$tag" > "$_GHX_JOB/tag"; printf '%s' "$target" > "$_GHX_JOB/target"; printf '%s' "$msg" > "$_GHX_JOB/tag_message"
  printf '%s' "$title" > "$_GHX_JOB/title"; printf '%s' "$body" > "$_GHX_JOB/body"
  _ghx_job_run create-release
  _ghx_reload
}

_ghx_create_release_for() {      # a tag that was just made → its stable release (title, then notes: u = one back)
  local title="" body="" ans=""
  _mc_steps _ghx_s_cr_title _ghx_s_cr_notes || return 1
  _ghx_job_new || return 1
  printf '%s' "$1" > "$_GHX_JOB/tag"; printf '%s' "$title" > "$_GHX_JOB/title"; printf '%s' "$body" > "$_GHX_JOB/body"
  _ghx_job_run create-release
}

_ghx_actions() {                 # rows picked (_XUI_SEL) → what to do with them
  local act
  _ghx_pick_names
  if [ "$_GHX_TAB" = branches ]; then                        # branches: download and info (nobody edits them here)
    _bvk_menu act -t "$(_bvk_n ${#_GHX_PICK[@]} branch branches) in $_GHX_REPO" -i "🌿" "g:Download (clone the branch)" "i:Info" || return 1
  elif [ "$_GHX_RO" = 1 ]; then                              # other people's repo: read only = download and info
    _bvk_menu act -t "${#_GHX_PICK[@]} selected in $_GHX_REPO (read only)" -i "🐙" "g:Download (clone at the tag)" "i:Info" || return 1
  else
    _bvk_menu act -t "${#_GHX_PICK[@]} selected in $_GHX_REPO" -i "🐙" \
      "e:Edit title, notes, tag message, commit message" "r:Rename" "d:Delete" "g:Download (clone at the tag)" "i:Info" || return 1
  fi
  _ghx_run_action "$act"
}

_ghx_run_action() {
  case "$1" in e|r|d) [ "$_GHX_RO" = 1 ] && { echo "🔒 Read only: $_GHX_REPO is not yours."; return 1; }
    [ "$_GHX_TAB" = branches ] && { echo "🌿 Branches can be downloaded (g) or inspected (i), not edited here."; return 1; } ;; esac
  case "$1" in
    e) _ghx_edit ;;
    r) _ghx_rename ;;
    d) _ghx_delete ;;
    g) _ghx_download ;;
    i) local t cmd=info; [ "$_GHX_TAB" = branches ] && cmd=branch-info
       for t in "${_GHX_PICK[@]}"; do _gh_run "$cmd" "$_GHX_REPO" "$t"; echo; done ;;
  esac
}

_ghr_cmd() {
  case "$1" in
    __sw_tab_right__|__sw_tab_left__)
      _tm_key ghr "$1"
      return 3 ;;
    rf) _ghx_reload; return 0 ;;
    c)  [ "$_GHX_TAB" = branches ] && { echo "🌿 Create a tag or a release on the Tags / Stable tab."; return 1; }; _ghx_create; return 0 ;;
    i-*)
      _xui_parse_sel "${1#*-}" || return 1
      _ghx_pick_names; _ghx_run_action i; _bvk_info_wait; return 0 ;;      # info mode: any key, then the list is drawn again
    e|e-*|r|r-*|d|d-*|g|g-*)
      local t="🚮 Delete"
      case "${1:0:1}" in [eE]) t="📝 Edit" ;; [rR]) t="🔤 Rename" ;; [gG]) t="⏬ Download" ;; esac
      _xui_pick_rows "$t" "$1" || return 0
      _ghx_pick_names; _ghx_run_action "${1:0:1}"; return 0 ;;
    [0-9]*|a|a-*)
      _xui_parse_sel "$1" || return 1
      _ghx_actions; return 0 ;;
    fx|sw|api|.r|-u) return 9 ;;
    *) return 9 ;;
  esac
}

# ── other people (open.github.others): saved user names → their repos, read only
# The saved names are one file of plain lines, read as DATA (never sourced): one GitHub user / org name per line.
_ghx_users_file() { printf '%s' "${XDG_CONFIG_HOME:-$HOME/.config}/bashbasicsbyvk/github/others.txt"; }

_ghx_users_load() { _bvk_lines_load _GHX_USERS "$(_ghx_users_file)"; }

_ghx_users_save() { _bvk_lines_save _GHX_USERS "$(_ghx_users_file)"; }

# _ghx_users_add "a, b,c"  → adds every valid new name (case-insensitive duplicates skipped), says what it did; rc 0 when something was added
_ghx_users_add() {
  local raw="$1" n u have added=0 bad=() dup=()
  local -a want=()
  IFS=',' read -r -a want <<<"${raw//$'\n'/,}"
  for n in "${want[@]}"; do
    _csv_trim n
    n="${n#@}"
    [ -n "$n" ] || continue
    if [[ ! "$n" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,38})$ ]]; then bad+=("$n"); continue; fi
    have=0; for u in "${_GHX_USERS[@]}"; do [ "${u,,}" = "${n,,}" ] && have=1; done
    if [ "$have" = 1 ]; then dup+=("$n"); continue; fi
    _GHX_USERS+=("$n"); added=$((added+1))
  done
  [ "$added" -gt 0 ] && echo "   ✅ added $(_bvk_n $added "user name" "user names")"
  [ "${#dup[@]}" -gt 0 ] && echo "   (already saved: ${dup[*]})"
  [ "${#bad[@]}" -gt 0 ] && echo "   ❌ not a GitHub user name, skipped: ${bad[*]}  (letters, digits and - only, up to 39)"
  [ "$added" -gt 0 ]
}

# c: type names, or choose file(s) holding them (every comma separated value of every line)
_ghx_users_c() {
  local how="" f line again="" changed=0
  _bvk_menu how -t "Add GitHub user names" -i "🐙" \
    "t:Type user names (comma separated)" "f:Choose file(s) with user names (comma separated)" || return 1
  case "$how" in
    t) _xui_ask "User names, comma separated (e.g. torvalds,gvanrossum)" || return 1
       _ghx_users_add "$_XUI_IN" && changed=1 ;;
    f) while :; do
         _file_picker "csv txt" _GHX_UFILE || break
         [ -n "$_GHX_UFILE" ] || break
         line="$(cat -- "$_GHX_UFILE" 2>/dev/null)"
         if [ -z "$line" ]; then echo "   (the file is empty)"; else _ghx_users_add "$line" && changed=1; fi
         _bvk_yn again "Choose another file?" || break
         [ "$again" = y ] || break
       done ;;
    *) return 1 ;;
  esac
  [ "$changed" = 1 ] && _ghx_users_save
  return 0
}

# x: remove saved names (many-of-many menu, then a yes / no with no default)
_ghx_users_x() {
  local picked="" ans="" i k keep=() rows=() n
  [ "${#_GHX_USERS[@]}" -gt 0 ] || { echo "📜  No saved user names."; return 1; }
  for i in "${!_GHX_USERS[@]}"; do rows+=("$((i+1)):${_GHX_USERS[$i]}"); done
  _bvk_menu picked -m -t "Remove GitHub user names" -i "🚮" -q "Which user names do you want to remove?" "${rows[@]}" || return 1
  [ -n "$picked" ] || { echo "🚫 Nothing chosen."; return 1; }
  n=0; for k in $picked; do n=$((n+1)); done
  _bvk_ask ans "Remove $(_bvk_n $n "user name" "user names")? Their repos disappear from this list." -d none; _ghx_yes_rc $? "$ans" || return 1
  for i in "${!_GHX_USERS[@]}"; do
    case " $picked " in *" $((i+1)) "*) ;; *) keep+=("${_GHX_USERS[$i]}") ;; esac
  done
  _GHX_USERS=("${keep[@]}")
  _ghx_users_save
}

_ghx_fetch_user() {              # ONE saved user's public repos → the _GHX_R_* lists the repo list draws (only this user: that is the load time saved)
  local out n v fl p d
  _GHX_R_NAME=(); _GHX_R_VIS=(); _GHX_R_FLAGS=(); _GHX_R_PUSHED=(); _GHX_R_DESC=(); _GHX_MSG=""
  out="$(_gh_run user-repos "$_GHX_USER" 2>/dev/null)" || { _GHX_MSG="could not read the repos of $_GHX_USER (offline, or API rate limit)"; return 1; }
  while IFS="$_GH_US" read -r n v fl p d; do
    [ -n "$n" ] || continue
    if [ "$n" = "!" ]; then _GHX_MSG="$v: $fl"; return 1; fi
    _GHX_R_NAME+=("$n"); _GHX_R_VIS+=("$v"); _GHX_R_FLAGS+=("$fl"); _GHX_R_PUSHED+=("$p"); _GHX_R_DESC+=("$d")
  done <<<"$out"
  return 0
}

# level 1 (gho): the saved users, nothing fetched
gho_build()  { _xui_begin_items "${_GHX_USERS[@]}"; }
gho_row()    { _xui_slot "$1"; printf -v _vp_line '👤 %s' "${_GHX_USERS[$_XUI_SLOT]}"; }
gho_header() { _tpl_list_header "🐙 GitHub others   $(_bvk_n ${#_GHX_USERS[@]} user) · read only" "📂 downloads go to: $_GHX_NAV"; }
gho_footer() { _mc_footer_std -T 7P68NA "#Select a number to open that user's projects" "c:Add users" "x:Remove users"; }

_gho_cmd() {
  case "$1" in
    c)  _ghx_users_c; return 0 ;;
    x)  _ghx_users_x; return 0 ;;
    [0-9]*)
      _xui_row "$1" || { _bvk_invalid; return 1; }
      _GHX_USER="${_GHX_USERS[$_XUI_SLOT]}"
      _ghx_fetch_user || { echo "❌ $_GHX_MSG"; return 1; }
      _xui_enter
      _xui_screen ghu
      _xui_loop _ghu_cmd
      _xui_leave
      return 0 ;;
    fx|sw|api|.r|-u) echo "🔙 Go back with  u  first."; return 1 ;;
    *) return 9 ;;
  esac
}

# level 2 (ghu): the projects of the one chosen user (the repo list ghp draws, without the owner in front)
ghu_build()  { ghp_build; }
ghu_row() {
  _xui_slot "$1"; local s="$_XUI_SLOT" tag=""
  _ghx_repo_tags "$s"; tag=$_GHX_TAGS
  printf -v _vp_line '📂 %-34s %s%s' "$(_xui_trunc "${_GHX_R_NAME[$s]#*/}" 34)" "${_GHX_R_PUSHED[$s]:-—}" "$tag"
}
ghu_header() { _tpl_list_header "🐙 $_GHX_USER   $(_bvk_n ${#_GHX_R_NAME[@]} project) · read only" "📂 downloads go to: $_GHX_NAV"; }
ghu_footer() { _mc_footer_std -T 7P68NA "#Select a number to open that project"; }

_ghu_cmd() {
  case "$1" in
    rf) _ghx_fetch_user || echo "❌ $_GHX_MSG"; return 0 ;;
    [0-9]*) _ghx_pick_repo "$1" || return 1
      _xui_enter
      _xui_screen ghq
      _xui_loop _ghq_cmd
      _xui_leave
      return 0 ;;
    fx|sw|api|.r|-u) echo "🔙 Go back with  u  first."; return 1 ;;
    *) return 9 ;;
  esac
}

# one repo of someone else: the Stable / Tags screen (ghr) with read-only keys only: g download · i-N info · rf
_tm_define ghq _GHX_TAB "🐙 repo" "GitHub" stable:"📦 Stable" tags:"🔖 Tags" branches:"🌿 Branches"
ghq_build()  { ghr_build; }
ghq_row()    { ghr_row "$@"; }
ghq_header() {
  _ghx_empty_note \
    "No stable releases — open the Tags / Branches tab." \
    "No tags — download a branch (Branches tab)." \
    "${_GHX_B_ERR:-No branches (an empty repo).}"
  local _n=$_GHX_NOTE
  _tm_head -t "🐙 $_GHX_REPO  (read only)" -n "$_n" ghq
}
ghq_footer() { _tm_footer; }

_ghq_cmd() {
  case "$1" in
    __sw_tab_right__|__sw_tab_left__)
      _tm_key ghq "$1"
      return 3 ;;
    rf) _ghx_reload; return 0 ;;
    i-*)
      _xui_parse_sel "${1#*-}" || return 1
      _ghx_pick_names; _ghx_run_action i; _bvk_info_wait; return 0 ;;
    g|g-*)
      _xui_pick_rows "⏬ Download" "$1" || return 0
      _ghx_pick_names; _ghx_run_action g; return 0 ;;
    [0-9]*|a|a-*)
      _xui_parse_sel "$1" || return 1
      _ghx_actions; return 0 ;;
    *) return 9 ;;
  esac
}

# ── the buttons
_ghx_prepare() {                 # what both buttons need first: the dependency, the download folder, the engine
  _dep_need -c "GitHub" github || return 1
  _GHX_NAV="${_fx_outer_path:-$path}"                       # the navigation path, NOT $PWD
  if ! _gh_locate; then echo "❌ GitHub needs Python 3 and bashbasicsbyvk_github (the engine) — not found."; return 1; fi
  _GHX_NONE=()
}

_ghx_start() {
  _ghx_prepare || return 1
  if ! _ghx_sign_in; then
    if [ "$_GHX_MSG" = none ]; then _ghx_no_key_help "${_GHX_NONE[@]}"; else echo "❌ $_GHX_MSG"; fi
    return 1
  fi
  return 0
}

_fx_adf_github_self() {
  _GHX_RO=0
  _ghx_prepare || return 1
  echo "🐙 Reading your repos from GitHub …"
  if ! _ghx_fetch_repos; then
    if [ "$_GHX_MSG" = none ]; then _ghx_no_key_help "${_GHX_NONE[@]}"; else echo "❌ $_GHX_MSG"; fi
    return 1
  fi
  if [ "${#_GHX_R_NAME[@]}" -eq 0 ]; then echo "📜  GitHub shows no repo for $_GHX_LOGIN."; return 1; fi
  _xui_enter
  _xui_screen ghp
  _xui_loop _ghp_cmd
  _xui_leave
  unset BVK_GH_PICK
}

_fx_adf_github_others() {
  _GHX_RO=1
  _ghx_start || { _GHX_RO=0; return 1; }
  _ghx_users_load
  if [ "${#_GHX_USERS[@]}" -eq 0 ]; then                    # nothing saved yet: ask for names first (u = leave)
    echo "👥 No GitHub user names saved yet."
    _ghx_users_c
    [ "${#_GHX_USERS[@]}" -gt 0 ] || { _GHX_RO=0; unset BVK_GH_PICK; return 1; }
  fi
  _xui_enter
  _xui_screen gho
  _xui_loop _gho_cmd
  _xui_leave
  _GHX_RO=0
  unset BVK_GH_PICK
}

_fx_adf_register "open.github.self"   "_fx_adf_github_self"   "github/open.github.self"
_fx_adf_register "open.github.others" "_fx_adf_github_others" "github/open.github.others"
