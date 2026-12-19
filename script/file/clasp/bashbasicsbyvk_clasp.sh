#!/usr/bin/env bash
# bashbasicsbyvk_clasp.sh — the clasp bootstrapper: runs Apps Script code AS THE GOOGLE ACCOUNT OF THE OPEN DRIVE
# ════════════════════════════════════════════════════════════════════════════
#  Why: Google Docs / Sheets / Slides / Forms are pointers in the Drive mirror (no content), so nothing local can read or change
#  their text.  Google can: a small Apps Script runs inside the person's own Google account and does the work there.
#
#  One OPERATION = one folder of this repo  script/file/clasp/<op>/  holding
#       bashbasicsbyvk_clasp_<op>_appsscript.json    the manifest (scopes)      → appsscript.json in the account's copy
#       bashbasicsbyvk_clasp_<op>_code.gs            the code                   → Code.gs        in the account's copy
#  (R1 wants every repo file called bashbasicsbyvk_*; clasp wants the fixed names, so the copy is renamed.)
#  The operation's wrapper (<op>/bashbasicsbyvk_clasp_<op>.sh) only asks questions and shows results; this file does the rest:
#       _clasp_ready <op>   everything a run needs: Drive open · node + clasp installed just in time (the dependency engine,
#                           AGENTS.md R12) · signed in for THIS Drive profile · the operation pushed once
#       _clasp_run <op> <function> <params-json>     run it; the result lands in $_CL_TMP (stat, hits.tsv ...)
#
#  ONE ACCOUNT = ONE FOLDER.  Everything clasp keeps (its sign-in token, the script id, the pushed code) lives under
#       ~/.bashbasicsbyvk/clasp/accounts/<drive profile>/        (HOME of every clasp call is  <that>/home)
#  and is never shared: another Drive profile (session 2, account B) has its own sign-in, its own scripts, its own code, so code
#  made for account A can never run in account B, and back.  If the Drive profile is re-authorised (rclone "reconnect", maybe as
#  somebody else) the fingerprint of its token changes and the clasp side is signed out and rebuilt before anything runs.
#
#  One-time, per machine: a Google OAuth client (Desktop app) file  ~/.bashbasicsbyvk/clasp/oauth_client.json  — Google requires one
#  for `clasp run-function`; the first run explains the few clicks and asks for the file.  One-time, per account and operation: the
#  script is linked to that Cloud project (a Google setting no tool can change), the first run shows where.
#
#  Needs: _dep_need (deps engine), _bvk_yn _bvk_read (prompts), _GD_ACTIVE _GD_PROFILE _GD_REMOTE (the open Drive).
# ════════════════════════════════════════════════════════════════════════════

_bvk_d="${BASH_SOURCE[0]}"; case "$_bvk_d" in */*) _bvk_d="${_bvk_d%/*}" ;; *) _bvk_d=. ;; esac
_CL_SRC_DIR="$(cd -- "$_bvk_d" && pwd)"; unset _bvk_d
declare -g _CL_BASE="${HOME}/.bashbasicsbyvk/clasp"
declare -g _CL_PROFILE="" _CL_DIR="" _CL_HOME="" _CL_OP="" _CL_TMP="" _CL_EMAIL="" _CL_PID="" _CL_PNUM="" _CL_SHOWN=""

# _clasp_file OP NAME → the path of one file of an operation (source tree: clasp/<op>/NAME · flat install: next to this file)
_clasp_file() {
  local f
  for f in "$_CL_SRC_DIR/$1/$2" "$_CL_SRC_DIR/$2"; do [ -r "$f" ] && { printf '%s' "$f"; return 0; }; done
  f="$(command -v "$2" 2>/dev/null)"; [ -n "$f" ] && [ -r "$f" ] && { printf '%s' "$f"; return 0; }
  return 1
}

_clasp_tool() { _clasp_file "" bashbasicsbyvk_clasp_tool.py; }

# every operation's manifest (the sign-in asks for the union of their scopes, so one sign-in serves all operations)
_clasp_manifests() {
  local f
  for f in "$_CL_SRC_DIR"/*/bashbasicsbyvk_clasp_*_appsscript.json "$_CL_SRC_DIR"/bashbasicsbyvk_clasp_*_appsscript.json; do
    [ -r "$f" ] && printf '%s\n' "$f"
  done
}

_clasp_tmp() { [ -n "$_CL_TMP" ] && [ -d "$_CL_TMP" ] && return 0; _CL_TMP="$(mktemp -d "${TMPDIR:-/tmp}/bvkclasp.XXXXXX" 2>/dev/null)" || _CL_TMP="$(mktemp -d)"; }
_clasp_cleanup() { [ -n "$_CL_TMP" ] && rm -rf -- "$_CL_TMP"; _CL_TMP=""; }

# _clasp_cli DIR clasp-args...  — clasp with THIS account's HOME (its sign-in, nothing of any other account), started in DIR
_clasp_cli() {
  local d="$1"; shift
  ( cd "$d" && HOME="$_CL_HOME" XDG_CONFIG_HOME="$_CL_HOME/.config" clasp "$@" )
}

# _clasp_account → the open Drive profile decides which account folder is used (rc 1 + message when no Drive is open)
_clasp_account() {
  if [ "${_GD_ACTIVE:-0}" != 1 ] || [ -z "${_GD_PROFILE:-}" ]; then
    echo "❗ Open a Google Drive first (fx → google drive): the Apps Script runs as that Drive's Google account."
    return 1
  fi
  _CL_PROFILE="$_GD_PROFILE"
  _CL_DIR="$_CL_BASE/accounts/$_CL_PROFILE"
  _CL_HOME="$_CL_DIR/home"
  mkdir -p "$_CL_HOME" && chmod 700 "$_CL_BASE" "$_CL_BASE/accounts" "$_CL_DIR" "$_CL_HOME" 2>/dev/null
  return 0
}

# the fingerprint of the Drive profile's own sign-in: it changes only when the profile is re-authorised
_clasp_drive_fp() {
  command rclone config show "${_GD_REMOTE:-}" 2>/dev/null | grep -o '"refresh_token":"[^"]*"' | head -1 | cksum
}

# the Drive profile was re-authorised since clasp was signed in: forget this account's clasp side completely
_clasp_identity() {
  local fp old
  fp="$(_clasp_drive_fp)"
  old="$(cat "$_CL_DIR/drive.fp" 2>/dev/null)"
  if [ -n "$old" ] && [ "$old" != "$fp" ]; then
    echo "🔰 Drive profile '$_CL_PROFILE' was signed in again, maybe as another Google account:"
    echo "   its Apps Script sign-in and scripts are removed and made again for the account in use now."
    rm -rf -- "$_CL_HOME" "$_CL_DIR"/login "$_CL_DIR"/login.scopes "$_CL_DIR"/account.email
    local d; for d in "$_CL_DIR"/*/; do [ -f "${d}.clasp.json" ] && rm -rf -- "$d"; done
    mkdir -p "$_CL_HOME"; chmod 700 "$_CL_HOME" 2>/dev/null
  fi
  printf '%s' "$fp" > "$_CL_DIR/drive.fp"
}

_clasp_node_ok() {
  local v; v="$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null)"
  [ "${v:-0}" -ge 20 ] 2>/dev/null && return 0
  echo "❌ clasp needs Node.js 20 or newer (found: ${v:-none}). Update Node.js, then try again."
  return 1
}

# the OAuth client file Google requires for `clasp run-function` (one per machine, shared by all accounts: it identifies the app, not a person)
_clasp_creds() {
  local f="$_CL_BASE/oauth_client.json" p in info
  [ -r "$f" ] && python3 "$(_clasp_tool)" creds "$f" >/dev/null 2>&1 && return 0
  echo ""
  echo "🔑 One-time setup (this machine): Google needs an OAuth client to let clasp run code for you."
  echo "   Step 1: https://console.cloud.google.com → pick or create a project"
  echo "   Step 2: APIs & Services → Library → enable  Apps Script API"
  echo "   Step 3: OAuth consent screen → External → add your Google account(s) as test users"
  echo "   Step 4: Credentials → Create credentials → OAuth client ID → Desktop app → Download JSON"
  echo "   Also switch on  https://script.google.com/home/usersettings  (Google Apps Script API) for each Google account."
  _bvk_read in "Path of the downloaded JSON file: " || return 1
  in="${in/#\~/$HOME}"; in="${in//\'/}"
  [ -r "$in" ] || { echo "❌ No file at: $in"; return 1; }
  info="$(python3 "$(_clasp_tool)" creds "$in")" || { echo "❌ That is not a Google OAuth client file (Desktop app)."; return 1; }
  mkdir -p "$_CL_BASE"; cp -f "$in" "$f" && chmod 600 "$f" || return 1
  printf '%s\n' "$info" > "$_CL_BASE/oauth_client.info"
  return 0
}

# project id and number of the OAuth client's Cloud project: _clasp_project_info → _CL_PID _CL_PNUM
_clasp_project_info() {
  local l
  l="$(cat "$_CL_BASE/oauth_client.info" 2>/dev/null)"
  [ -n "$l" ] || l="$(python3 "$(_clasp_tool)" creds "$_CL_BASE/oauth_client.json" 2>/dev/null)"
  _CL_PID="${l%%$'\t'*}"; l="${l#*$'\t'}"; _CL_PNUM="${l%%$'\t'*}"
}

# sign in this Drive profile's account (once; again only when an operation needs a permission the token lacks)
_clasp_signin() {
  local want have ld="$_CL_DIR/login"
  local -a mf=()
  mapfile -t mf < <(_clasp_manifests)
  [ "${#mf[@]}" -gt 0 ] || { echo "❌ No clasp operation found next to bashbasicsbyvk_clasp.sh."; return 1; }
  want="$(cat "${mf[@]}" | cksum)"; have="$(cat "$_CL_DIR/login.scopes" 2>/dev/null)"
  if [ -s "$_CL_HOME/.clasprc.json" ] && [ "$want" = "$have" ]; then return 0; fi
  _clasp_creds || return 1
  mkdir -p "$ld"
  python3 "$(_clasp_tool)" login "$ld/appsscript.json" "${mf[@]}" || return 1
  [ -n "$have" ] && echo "🔑 A new operation needs one more Google permission: sign in once more."
  echo "🔑 Sign in to Apps Script for Drive profile '$_CL_PROFILE': choose the SAME Google account as that Drive."
  _clasp_cli "$ld" login --creds "$_CL_BASE/oauth_client.json" --use-project-scopes || { echo "❌ The Google sign-in did not finish."; return 1; }
  [ -s "$_CL_HOME/.clasprc.json" ] || { echo "❌ The Google sign-in did not finish."; return 1; }
  printf '%s' "$want" > "$_CL_DIR/login.scopes"
  chmod 600 "$_CL_HOME/.clasprc.json" 2>/dev/null
  return 0
}

# the account name shown above every run, so the person sees WHICH Google account the code runs as
_clasp_email() {
  _CL_EMAIL="$(python3 "$(_clasp_tool)" email "$_CL_HOME/.clasprc.json" 2>/dev/null)"
  [ -n "$_CL_EMAIL" ] || _CL_EMAIL="(signed in for Drive profile $_CL_PROFILE)"
  local old; old="$(cat "$_CL_DIR/account.email" 2>/dev/null)"
  if [ -n "$old" ] && [ "$old" != "$_CL_EMAIL" ]; then
    echo "🔰 This profile's Apps Script account changed ($old → $_CL_EMAIL): its old scripts are removed."
    local d; for d in "$_CL_DIR"/*/; do [ -f "${d}.clasp.json" ] && rm -rf -- "$d"; done
  fi
  printf '%s' "$_CL_EMAIL" > "$_CL_DIR/account.email"
}

# the one thing no tool can do: link the new script to the Cloud project of the OAuth client (Google offers it only in the editor)
_clasp_link_guide() {
  local d="$1" sid ok
  sid="$(grep -o '"scriptId"[^,}]*' "$d/.clasp.json" | head -1 | sed 's/.*: *"\([^"]*\)".*/\1/')"
  _clasp_project_info
  echo ""
  echo "🔗 One-time step for this script (Google allows it only in the editor):"
  echo "   Step 1: open  https://script.google.com/home/projects/$sid/settings"
  echo "   Step 2: Google Cloud Platform (GCP) Project → Change project → enter the project number  $_CL_PNUM"
  _bvk_yn ok "Done?" || return 1
  [ "$ok" = y ] || return 1
  : > "$d/.bvk_linked"
  return 0
}

# _clasp_op_prepare OP → _CL_OP = the account's own folder of the operation, created and pushed once (again when the template changed)
_clasp_op_prepare() {
  local op="$1" d="$_CL_DIR/$1" m c h new=0
  m="$(_clasp_file "$op" "bashbasicsbyvk_clasp_${op}_appsscript.json")" && c="$(_clasp_file "$op" "bashbasicsbyvk_clasp_${op}_code.gs")" \
    || { echo "❌ The files of clasp operation '$op' are missing (reinstall bashbasicsbyvk)."; return 1; }
  mkdir -p "$d"; _CL_OP="$d"
  h="$(cat "$m" "$c" | cksum)"
  if [ -s "$d/.clasp.json" ] && [ -f "$d/.bvk_linked" ] && [ "$(cat "$d/.bvk_pushed" 2>/dev/null)" = "$h" ]; then return 0; fi
  cp -f "$m" "$d/appsscript.json" && cp -f "$c" "$d/Code.gs" || return 1
  if [ ! -s "$d/.clasp.json" ]; then
    echo "🔧 Making the Apps Script '$op' in your Google account (once)…"
    _clasp_cli "$d" create-script --type standalone --title "bashbasicsbyvk $op" \
      || _clasp_cli "$d" create --type standalone --title "bashbasicsbyvk $op" \
      || { echo "❌ clasp could not create the script. Is the Apps Script API on?  https://script.google.com/home/usersettings"; return 1; }
    new=1
  fi
  _clasp_project_info
  [ -n "$_CL_PID" ] && python3 "$(_clasp_tool)" project "$d/.clasp.json" "$_CL_PID"
  _clasp_cli "$d" push --force || { echo "❌ clasp could not upload the code."; return 1; }
  printf '%s' "$h" > "$d/.bvk_pushed"
  [ -f "$d/.bvk_linked" ] || _clasp_link_guide "$d" || return 1
  return 0
}

# _clasp_ready OP → 0 when a run can start.  Prints what it does; installs clasp just in time.
_clasp_ready() {
  _clasp_account || return 1
  _dep_need -c "Apps Script (clasp)" gdrive.clasp || return 1       # THE installer (R12): asks, installs node + clasp, re-checks
  _clasp_node_ok || return 1
  _clasp_identity
  _clasp_signin || return 1
  _clasp_email
  _clasp_op_prepare "$1" || return 1
  [ "$_CL_SHOWN" = "$_CL_PROFILE|$_CL_EMAIL" ] || echo "🔰 Apps Script account: $_CL_EMAIL"      # said once per account, not on every call
  _CL_SHOWN="$_CL_PROFILE|$_CL_EMAIL"
  return 0
}

# _clasp_run OP FUNCTION PARAMS-JSON → rc 0: _CL_TMP/stat hits.tsv errors.tsv skipped.tsv are filled · rc 1: the reason is printed
_clasp_run() {
  local fn="$2" params="$3" try rc api short err
  _clasp_tmp
  for try in 1 2; do
    : > "$_CL_TMP/stat"
    _clasp_cli "$_CL_OP" run-function "$fn" --params "$params" > "$_CL_TMP/run.out" 2> "$_CL_TMP/run.err"
    python3 "$(_clasp_tool)" parse "$_CL_TMP/run.out" "$_CL_TMP"; rc=$?
    if [ "$rc" -eq 0 ] && grep -qx 'ok=1' "$_CL_TMP/stat"; then return 0; fi
    if grep -qx 'error=api_disabled' "$_CL_TMP/stat" && [ "$try" -eq 1 ]; then
      api="$(sed -n 's/^api=//p' "$_CL_TMP/stat")"; short="${api%%.*}"
      echo "🔧 Switching on the Google API '$api' for the Cloud project…"
      _clasp_cli "$_CL_OP" enable-api "$api" >/dev/null 2>&1 || _clasp_cli "$_CL_OP" enable-api "$short" >/dev/null 2>&1 \
        || { _clasp_project_info; echo "❗ Could not switch it on by itself: https://console.cloud.google.com/apis/library/$api?project=$_CL_PID"; return 1; }
      continue
    fi
    break
  done
  err="$(cat "$_CL_TMP/run.err" "$_CL_TMP/run.out" 2>/dev/null)"
  if grep -qx 'error=folder_not_found' "$_CL_TMP/stat"; then
    echo "❌ That folder was not found in Google Drive (renamed or moved just now? press rf and try again)."
  elif grep -qiE 'entity was not found|Requested entity' <<<"$err"; then
    rm -f "$_CL_OP/.bvk_linked"
    echo "❌ Google cannot find the script for this Cloud project: it is not linked yet (or the Apps Script API is off)."
    _clasp_link_guide "$_CL_OP" && echo "   Try the same command again."
  elif grep -qiE 'insufficient|scope|PERMISSION_DENIED|invalid_grant|unauthor' <<<"$err"; then
    rm -f "$_CL_DIR/login.scopes"
    echo "❌ Google refused the sign-in (expired or missing permission). Run the same command again: it signs in once more."
  else
    echo "❌ The Apps Script did not return a result.$(grep -x 'error=.*' "$_CL_TMP/stat" | head -1 | sed 's/^error=/ /')"
    head -c 400 <<<"$err"; echo
  fi
  return 1
}
