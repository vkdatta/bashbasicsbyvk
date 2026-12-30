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
#       _clasp_run <op> <request-json>               run it; the result lands in $_CL_TMP (stat, hits.tsv ...)
#
#  ONE ACCOUNT = ONE FOLDER.  Everything clasp keeps (its sign-in token, the script id, the pushed code) lives under
#       ~/.bashbasicsbyvk/clasp/accounts/<drive profile>/        (HOME of every clasp call is  <that>/home)
#  and is never shared: another Drive profile (session 2, account B) has its own sign-in, its own scripts, its own code, so code
#  made for account A can never run in account B, and back.  If the Drive profile is re-authorised (rclone "reconnect", maybe as
#  somebody else) the fingerprint of its token changes and the clasp side is signed out and rebuilt before anything runs.
#
#  Sign-in is the plain  `clasp login`  (npm i -g @google/clasp is installed just in time).  No OAuth client file, no Cloud project.
#  The operation is deployed as a WEB APP that runs as the account that deployed it and answers only that account (executeAs
#  USER_DEPLOYING, access MYSELF); it is called with the access token made from clasp's own sign-in.  One-time, per account and
#  operation: open the script's link once in a browser and press Allow (Google asks the owner to authorize a new script; no tool can).
#
#  Needs: _dep_need (deps engine), _bvk_yn (prompts), _GD_ACTIVE _GD_PROFILE _GD_REMOTE (the open Drive), curl-free: python3 makes the call.
# ════════════════════════════════════════════════════════════════════════════

_bvk_d="${BASH_SOURCE[0]}"; case "$_bvk_d" in */*) _bvk_d="${_bvk_d%/*}" ;; *) _bvk_d=. ;; esac
_CL_SRC_DIR="$(cd -- "$_bvk_d" && pwd)"; unset _bvk_d
declare -g _CL_BASE="${HOME}/.bashbasicsbyvk/clasp"
declare -g _CL_PROFILE="" _CL_DIR="" _CL_HOME="" _CL_OP="" _CL_TMP="" _CL_EMAIL="" _CL_SHOWN=""

# _clasp_file OP NAME → the path of one file of an operation (source tree: clasp/<op>/NAME · flat install: next to this file)
_clasp_file() {
  local f
  for f in "$_CL_SRC_DIR/$1/$2" "$_CL_SRC_DIR/$2"; do [ -r "$f" ] && { printf '%s' "$f"; return 0; }; done
  f="$(command -v "$2" 2>/dev/null)"; [ -n "$f" ] && [ -r "$f" ] && { printf '%s' "$f"; return 0; }
  return 1
}

_clasp_tool() { _clasp_file "" bashbasicsbyvk_clasp_tool.py; }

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

# sign in this Drive profile's account: the plain  clasp login  (once per Drive profile; the browser asks which Google account)
_clasp_signin() {
  [ -s "$_CL_HOME/.clasprc.json" ] && return 0
  echo "🔑 Sign in to Apps Script for Drive profile '$_CL_PROFILE': choose the SAME Google account as that Drive."
  _clasp_tmp
  _clasp_cli "$_CL_DIR" login 2>&1 | tee "$_CL_TMP/login.out"
  [ -s "$_CL_HOME/.clasprc.json" ] || { echo "❌ The Google sign-in did not finish."; return 1; }
  grep -oE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]+' "$_CL_TMP/login.out" | tail -1 > "$_CL_DIR/login.email"   # "You are logged in as <address>."
  chmod 600 "$_CL_HOME/.clasprc.json" 2>/dev/null
  return 0
}

# the account name shown above a run, so the person sees WHICH Google account the code runs as
_clasp_email() {
  _CL_EMAIL="$(python3 "$(_clasp_tool)" email "$_CL_HOME/.clasprc.json" 2>/dev/null)"
  [ -n "$_CL_EMAIL" ] || _CL_EMAIL="$(cat "$_CL_DIR/login.email" 2>/dev/null)"
  [ -n "$_CL_EMAIL" ] || _CL_EMAIL="$(_clasp_cli "$_CL_DIR" show-authorized-user 2>/dev/null | grep -oE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]+' | head -1)"
  [ -n "$_CL_EMAIL" ] || _CL_EMAIL="(signed in for Drive profile $_CL_PROFILE)"
  local old; old="$(cat "$_CL_DIR/account.email" 2>/dev/null)"
  if [ -n "$old" ] && [ "$old" != "$_CL_EMAIL" ]; then
    echo "🔰 This profile's Apps Script account changed ($old → $_CL_EMAIL): its old scripts are removed."
    local d; for d in "$_CL_DIR"/*/; do [ -f "${d}.clasp.json" ] && rm -rf -- "$d"; done
  fi
  printf '%s' "$_CL_EMAIL" > "$_CL_DIR/account.email"
}

# the one thing no tool can do: Google asks the OWNER to authorize a new script once.  The editor's Run button does it for ANY script,
# whatever its web app address says.
_clasp_authorize() {
  local d="$1" sid ok au=""
  sid="$(grep -o '"scriptId"[^,}]*' "$d/.clasp.json" | head -1 | sed 's/.*: *"\([^"]*\)".*/\1/')"
  [[ "$_CL_EMAIL" == *@* ]] && au="?authuser=$_CL_EMAIL"
  echo ""
  echo "🔗 One-time step for this script: let it use your Google Drive."
  echo "   Step 1: open  https://script.google.com/d/$sid/edit$au"
  echo "   Step 2: in the toolbar choose the function  doGet  and press Run."
  echo "   Step 3: Review permissions → choose the account → Advanced → Go to the script → Allow."
  _bvk_yn ok "Finished step 3 (Allow)?" || return 1
  [ "$ok" = y ] || return 1
  return 0
}

# _clasp_probe URL → asks the web app (an empty request: it answers "empty find text" in our own format) and reads WHAT Google answered.
#   rc 0 the script answered · 1 Google wants the one-time permission · 2 Google says the address is not a web app · 3 anything else
#   _CL_PCODE _CL_PTITLE = the HTTP status and the page title of the answer (for the diagnosis)
declare -g _CL_PCODE="" _CL_PTITLE=""
_clasp_probe() {
  local tool; tool="$(_clasp_tool)"; _clasp_tmp
  printf '{}' > "$_CL_TMP/probe.json"
  _CL_PCODE="$(python3 "$tool" call --auth "$_CL_HOME/.clasprc.json" --url "$1" --body "$_CL_TMP/probe.json" --out "$_CL_TMP/probe.out" 2>"$_CL_TMP/probe.err")"
  [ -n "$_CL_PCODE" ] || { _CL_PCODE="no answer"; _CL_PTITLE="$(head -c 120 "$_CL_TMP/probe.err")"; return 3; }
  _CL_PTITLE="$(grep -aoiE '<title>[^<]*' "$_CL_TMP/probe.out" | head -1 | sed 's/<[Tt][Ii][Tt][Ll][Ee]>//')"
  grep -aq 'BVKJSON:' "$_CL_TMP/probe.out" && return 0
  grep -aqi 'unable to open the file' "$_CL_TMP/probe.out" && return 2
  grep -aqiE 'authoriz|review permissions|ServiceLogin|accounts.google.com' "$_CL_TMP/probe.out" && return 1
  return 3
}

# _clasp_connect DIR OP → DIR/.bvk_url = a web app address that ANSWERS (found by asking, not assumed); rc 1 = the diagnosis is printed
_clasp_connect() {
  local d="$1" op="$2" out head ver u pass r tried="" authorized=0
  local -a cands=()
  if [ -s "$d/.bvk_url" ] && _clasp_probe "$(cat "$d/.bvk_url")"; then return 0; fi
  rm -f "$d/.bvk_url" "$d/.bvk_exec"
  out="$(_clasp_cli "$d" list-deployments 2>&1)"
  head="$(grep '@HEAD' <<<"$out" | grep -oE 'AKfycb[A-Za-z0-9_-]+' | head -1)"          # the test deployment: /dev, always the latest pushed code
  ver="$(grep -v '@HEAD' <<<"$out" | grep -oE 'AKfycb[A-Za-z0-9_-]+' | head -1)"        # a versioned deployment: /exec
  if [ -z "$ver" ]; then
    out="$(_clasp_cli "$d" deploy --description "bashbasicsbyvk $op" 2>&1)"
    ver="$(grep -oE 'AKfycb[A-Za-z0-9_-]+' <<<"$out" | head -1)"
  fi
  if [ -n "$ver" ]; then       # a versioned deployment serves the version it was made from: bring it to the code just pushed
    _clasp_cli "$d" update-deployment "$ver" --description "bashbasicsbyvk $op" >/dev/null 2>&1 \
      || _clasp_cli "$d" deploy --deploymentId "$ver" --description "bashbasicsbyvk $op" >/dev/null 2>&1
  fi
  [ -n "$head" ] && cands+=("https://script.google.com/macros/s/$head/dev")
  [ -n "$ver" ]  && cands+=("https://script.google.com/macros/s/$ver/exec")
  [ "${#cands[@]}" -gt 0 ] || { echo "❌ clasp lists no deployment of this script:"; head -c 400 <<<"$out"; echo; return 1; }
  for pass in 1 2; do
    tried=""
    for u in "${cands[@]}"; do
      _clasp_probe "$u"; r=$?
      if [ "$r" -eq 0 ]; then
        printf '%s' "$u" > "$d/.bvk_url"; [[ "$u" == */exec ]] && : > "$d/.bvk_exec"
        return 0
      fi
      tried+="      ${u##*/macros/s/}"$'\n'"        → HTTP $_CL_PCODE · page: ${_CL_PTITLE:-(none)}"$'\n'
    done
    if [ "$pass" -eq 1 ]; then _clasp_authorize "$d" || return 1; fi      # nothing answered: the script may only need its one-time permission
  done
  echo "❌ No web app address of this script answers. What Google said:"
  printf '%s' "$tried"
  echo "   Script folder: $d   (send me the lines above)"
  return 1
}

# _clasp_op_prepare OP → _CL_OP = the account's own folder of the operation: script created, pushed, and a web app address found that
# answers.  Pushed again when the template changed (a /dev address runs the latest push; a versioned /exec one is deployed again).
_clasp_op_prepare() {
  local op="$1" d="$_CL_DIR/$1" m c h id
  m="$(_clasp_file "$op" "bashbasicsbyvk_clasp_${op}_appsscript.json")" && c="$(_clasp_file "$op" "bashbasicsbyvk_clasp_${op}_code.gs")" \
    || { echo "❌ The files of clasp operation '$op' are missing (reinstall bashbasicsbyvk)."; return 1; }
  mkdir -p "$d"; _CL_OP="$d"
  h="$(cat "$m" "$c" | cksum)"
  # .bvk_fmt: an older version of this file pushed Google's default manifest (see below), so its script and deployments are not web apps
  if [ "$(cat "$d/.bvk_fmt" 2>/dev/null)" != 2 ]; then rm -f "$d/.bvk_pushed" "$d/.bvk_url" "$d/.bvk_exec" "$d/.bvk_served"; fi
  if [ -s "$d/.clasp.json" ] && [ -s "$d/.bvk_url" ] && [ "$(cat "$d/.bvk_pushed" 2>/dev/null)" = "$h" ] \
     && { [ ! -f "$d/.bvk_exec" ] || [ "$(cat "$d/.bvk_served" 2>/dev/null)" = "$h" ]; }; then return 0; fi
  if [ "$(cat "$d/.bvk_pushed" 2>/dev/null)" != "$h" ] || [ ! -s "$d/.clasp.json" ]; then
    if [ ! -s "$d/.clasp.json" ]; then
      echo "🔧 Making the Apps Script '$op' in your Google account (once)…"
      _clasp_cli "$d" create-script --type standalone --title "bashbasicsbyvk $op" \
        || _clasp_cli "$d" create --type standalone --title "bashbasicsbyvk $op" \
        || { echo "❌ clasp could not create the script. Is the Apps Script API on?  https://script.google.com/home/usersettings"; return 1; }
    fi
    # AFTER create-script: it downloads Google's default appsscript.json into the folder, over anything copied before
    cp -f "$m" "$d/appsscript.json" && cp -f "$c" "$d/Code.gs" || return 1
    grep -q '"webapp"' "$d/appsscript.json" || { echo "❌ The manifest to push has no web app section."; return 1; }
    _clasp_cli "$d" push --force || { echo "❌ clasp could not upload the code."; return 1; }
    printf '%s' "$h" > "$d/.bvk_pushed"; printf '2' > "$d/.bvk_fmt"
  fi
  _clasp_connect "$d" "$op" || return 1
  if [ -f "$d/.bvk_exec" ] && [ "$(cat "$d/.bvk_served" 2>/dev/null)" != "$h" ]; then      # /exec serves the version it was made from
    id="$(sed 's#.*/s/\([^/]*\)/exec#\1#' "$d/.bvk_url")"
    _clasp_cli "$d" update-deployment "$id" --description "bashbasicsbyvk $op" >/dev/null 2>&1 \
      || _clasp_cli "$d" deploy --deploymentId "$id" --description "bashbasicsbyvk $op" >/dev/null 2>&1 \
      || { echo "❌ clasp could not update the web app deployment."; return 1; }
    printf '%s' "$h" > "$d/.bvk_served"
  fi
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

# _clasp_run OP REQUEST-JSON → rc 0: _CL_TMP/stat hits.tsv errors.tsv skipped.tsv are filled · rc 1: the reason is printed
_clasp_run() {
  local op="$1" req="$2" try code rc tool
  tool="$(_clasp_tool)"
  _clasp_tmp
  printf '%s' "$req" > "$_CL_TMP/req.json"
  for try in 1 2; do
    : > "$_CL_TMP/stat"
    code="$(python3 "$tool" call --auth "$_CL_HOME/.clasprc.json" --url "$(cat "$_CL_OP/.bvk_url")" \
            --body "$_CL_TMP/req.json" --out "$_CL_TMP/run.out" 2> "$_CL_TMP/run.err")"; rc=$?
    if [ "$rc" -eq 0 ] && python3 "$tool" parse "$_CL_TMP/run.out" "$_CL_TMP" && grep -qx 'ok=1' "$_CL_TMP/stat"; then return 0; fi
    if grep -qx 'error=folder_not_found' "$_CL_TMP/stat"; then
      local part at kids
      part="$(sed -n 's/^part=//p' "$_CL_TMP/stat" | head -1)"; at="$(sed -n 's/^at=//p' "$_CL_TMP/stat" | head -1)"; kids="$(sed -n 's/^children=//p' "$_CL_TMP/stat" | head -1)"
      if [ -n "$at" ]; then at="inside '$at'"; else at="at the top level"; fi
      echo "❌ Google Drive, as ${_CL_EMAIL:-the signed-in account}, has no folder '$part' $at."
      echo "   Folders there: ${kids:-(none)}"
      echo "   Nothing like your folders? Then clasp is signed in as another Google account than this Drive: remove ~/.bashbasicsbyvk/clasp/accounts/$_CL_PROFILE/home and sign in again as the Drive's account."
      return 1
    fi
    [ "$rc" -eq 0 ] && grep -q '^error=' "$_CL_TMP/stat" && ! grep -qx 'error=no result came back' "$_CL_TMP/stat" \
      && { echo "❌ The Apps Script stopped: $(sed -n 's/^error=//p' "$_CL_TMP/stat" | head -1)"; return 1; }
    if [ "$rc" -eq 0 ] && [ "$try" -eq 1 ]; then          # HTTP answer without a result: Google shows its consent / sign-in page instead
      echo "❌ Google did not run the script (HTTP $code, page: $(grep -aoiE '<title>[^<]*' "$_CL_TMP/run.out" | head -1 | sed 's/<[Tt][Ii][Tt][Ll][Ee]>//')): checking the address again."
      rm -f "$_CL_OP/.bvk_url" "$_CL_OP/.bvk_exec"
      _clasp_connect "$_CL_OP" "$op" && continue
      return 1
    fi
    break
  done
  if [ "$rc" -ne 0 ]; then
    echo "❌ Could not reach the script: $(head -c 200 "$_CL_TMP/run.err")"
    [ "$rc" -eq 2 ] && echo "   Sign in again: remove ~/.bashbasicsbyvk/clasp/accounts/$_CL_PROFILE/home and repeat the command."
  else
    echo "❌ The Apps Script did not return a result (HTTP $code). If Google refused the sign-in token, sign in again (remove ~/.bashbasicsbyvk/clasp/accounts/$_CL_PROFILE/home)."
  fi
  return 1
}
