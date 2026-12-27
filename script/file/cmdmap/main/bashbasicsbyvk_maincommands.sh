#!/usr/bin/env bash
# bashbasicsbyvk_maincommands.sh — EVERY main-menu command, defined once.
#
#   cmd_def ID  KIND  HANDLER  CLASS  "description"  ["example"]
#
#   KIND    exact | prefix | word      (see bashbasicsbyvk_cmdmap.sh)
#   HANDLER bvk_main_exec  → can be run from any menu / prompt (nav, util)
#           -              → handled by the list loop itself (act, filter)
#   CLASS   nav | util | tool | act | filter | danger
#           tool = works at EVERY prompt, even inside a flow (p, loadtime)
#
# Menus never copy these. A menu's .map either wires an ID from here
# ("p-  .mapto()  p-  from bashbasicsbyvk_maincommands.sh"), replaces it with its own, or blocks it.

# ── go somewhere ───────────────────────────────────────────────
cmd_def q        exact  bvk_main_exec  nav    "Close the app"
cmd_def u        exact  -              act    "Up one folder / back"
cmd_def h        exact  bvk_main_exec  nav    "Home — recents, bookmarks, favourites"
cmd_def s        exact  bvk_main_exec  nav    "Settings"
cmd_def i        exact  bvk_main_exec  nav    "Infinity stones — extra tools"
cmd_def -h       exact  bvk_main_exec  nav    "Help"
cmd_def -u       exact  -              act    "Upgrade loop"
cmd_def -auth    exact  bvk_main_exec  nav    "Account, billing, credits"
cmd_def cd       exact  -              act    "Open a shell in this folder"
cmd_def goto     word   -              act    "Go to a path — asks where; the list moves there"  "goto /sdcard/Download"
# ── inner loops
cmd_def sw       exact  -              act    "Switch — recents & tabs"
cmd_def fx       exact  -              act    "Functions (fx) — CSV-driven actions"
cmd_def api      exact  -              act    "Links manager (FileAPI)"
cmd_def bk       exact  -              act    "Backups"
cmd_def sv       exact  -              act    "Saved surf"
cmd_def sn       exact  -              act    "Snapshots"
cmd_def pn       exact  -              act    "Pending uploads — continue, pause, resume, stop"
cmd_def rbam     exact  -              act    "Roles & access"
cmd_def nf       exact  -              act    "Notifications"
cmd_def cs       exact  -              act    "Cloud surf"
cmd_def gd       word   -              act    "Google Drive — the Drive menu: status, quota, commands"
cmd_def gdx      exact  -              act    "Leave Google Drive"
#   gd.*  — every word handle_gd_cmd (gdrive.sh) takes is declared here, aliases too: a sub-command that is only a `case` label is invisible to cc
#   (BB-091220260701-1; tests/static/t_undeclared.py fails on one).  They exist only while a Drive is open: _dp_when at the end of this file.
cmd_def gd.info      exact  -   act    "Same as gd (the Drive menu)"
cmd_def gd.i         exact  -   act    "Same as gd.info"
cmd_def gd.rf        exact  -   act    "Drive: list this folder again from Google"
cmd_def gd.refresh   exact  -   act    "Same as gd.rf"
cmd_def gd.scan      exact  -   act    "Drive: list the whole Drive below this folder (folder counts become real)"
cmd_def gd.clean     exact  -   act    "Drive: free disk — downloaded, unchanged files become placeholders again"
cmd_def gd.push      exact  -   act    "Drive: push pending changes now"
cmd_def gd.export    word   -   act    "Drive: Google converts a Doc / Sheet / Slides to docx xlsx pptx pdf (Drive copy untouched)"  "gd.export Report pdf"
cmd_def gd.ex        word   -   act    "Same as gd.export"  "gd.ex Report pdf"
cmd_def gd.recover   exact  -   act    "Drive: read-only scan for damaged .docx / .xlsx / .pptx and where the good copy is"
cmd_def gd.sw        exact  -   act    "Drive: switch to another profile"
cmd_def gd.switch    exact  -   act    "Same as gd.sw"
cmd_def gd.q         exact  -   act    "Drive: storage quota"
cmd_def gd.quota     exact  -   act    "Same as gd.q"
cmd_def gd.x         exact  -   act    "Same as gd.exit"
cmd_def gd.exit      exact  -   act    "Same as gdx (leave Google Drive)"
# ── act on the files listed here
cmd_def c        exact  -              act    "Create files / folders"
cmd_def d        exact  -              act    "Delete items"
cmd_def r        exact  -              act    "Rename items"
cmd_def t        exact  -              act    "Transfer — copy / move, Google Drive"
cmd_def f        exact  -              act    "Find"
cmd_def z        exact  -              act    "Organise by year, month, extension…"
cmd_def fs       exact  -              act    "Force-show every item (big folder)"
cmd_def ns       exact  -              act    "Back to the normal listing"
cmd_def fa       word   -              act    "Favourite — add an alias"  "fa 3"
cmd_def xl       exact  -              act    "Exclude list"
cmd_def rf       exact  bvk_main_exec  util   "Refresh — the main list reloads the shell, every other screen redraws"
cmd_def l-       prefix -              act    "Lock items"               "l-1,3"
cmd_def ul-      prefix -              act    "Unlock items"             "ul-1,3"
cmd_def z-       prefix -              act    "Zip items"                "z-1,3"
cmd_def uz-      prefix -              act    "Unzip items"              "uz-2"
cmd_def p-       prefix -              act    "Project map of a path"    "p-1"
cmd_def eb-      prefix -              act    "Exact bytes of items (binary + data units) — copy or save to Excel"  "eb-1-5"
cmd_def chmod-   prefix -              act    "Change mode — switch read, write, execute of items for owner, group, others (interactive chmod)"  "chmod-1,3"
cmd_def xtr-     prefix -              act    "Extract lines / words / characters / bytes from files (files only)"  "xtr-1,3"
cmd_def i-       prefix -              act    "Info of files (size, words, lines, dates…) — files only, copy or save to Excel"  "i-1,3"
# ── staging
cmd_def c-       prefix -              act    "Stage COPY"               "c-1,3"
cmd_def m-       prefix -              act    "Stage MOVE"               "m-1,3"
cmd_def k-       prefix -              act    "Stage SHORTCUT"           "k-1,3"
cmd_def b-       prefix -              act    "Stage BOOKMARK"           "b-1,3"
cmd_def s-       prefix -              act    "Stage SELECT (a set for fx → <action>.selected.items)" "s-1,3 as set1"
cmd_def d-       word   -              act    "Apply staged items HERE   (d- set1 = only that set)" "d- set1"
cmd_def v-       exact  -              act    "View staged items and sets"
# ── FileAPI
cmd_def do-      exact  -              act    "Download from a link"
cmd_def c2c-     prefix -              act    "Cloud-to-cloud upload"    "c2c-1"
cmd_def up-      prefix -              act    "Upload — expiring link"   "up-1"
cmd_def ux-      prefix -              act    "Share with a user"        "ux-1"
cmd_def save-    prefix -              act    "Save upload"              "save-1"
cmd_def snap-    prefix -              act    "Add to snapshots"         "snap-1"
cmd_def scr-sync exact  -              act    "Sync the shortcut registry"
# ── selection & display rules
cmd_def =        prefix -              filter "Filter the list live (== searches sub-folders)" "=png"
cmd_def .s       word   -              act    "Select by expression"     ".s.ext png"
cmd_def .us      word   -              act    "Un-select by expression"  ".us.ext png"
cmd_def .r       word   -              act    "Rule book"
cmd_def .d       word   -              act    "Display only what matches" ".d.ext py"
cmd_def .dm      word   -              act    "Background daemon"
cmd_def .ai      word   -              act    "Ask the AI for a command" ".ai delete all pyc"
#   the sub-commands of .s .us .d .dm — declared one by one, aliases too (BB-091220260701-1); their expression clauses (.s.ext, .d.size ...) are grammar, in .s.help / .d.help
cmd_def .s.show     word   -   act    "Selection: show what is selected"
cmd_def .s.shown    exact  -   act    "Selection: select everything displayed here"
cmd_def .s.clr      exact  -   act    "Selection: empty the whole selection"
cmd_def .s.set      word   -   act    "Selection: replace the whole selection"  ".s.set .s.ext png"
cmd_def .s.add      word   -   act    "Same as .s (add to the selection)"  ".s.add .s.ext png"
cmd_def .s.sub      word   -   act    "Same as .us (remove from the selection)"  ".s.sub .s.ext png"
cmd_def .s.rec      word   -   act    "Selection: the current selection, recursively (skips folders with more than N files)"  ".s.rec 20"
cmd_def .s.help     exact  -   act    "Selection: every expression .s understands"
cmd_def .us.clr     exact  -   act    "Same as .s.clr"
cmd_def .us.help    exact  -   act    "Un-select: how .us is used"
cmd_def .d.clr      exact  -   act    "Display filter: off — show everything again"
cmd_def .d.save     word   -   act    "Display filter: keep it as a preset"  ".d.save small .d.size <1mb"
cmd_def .d.run      word   -   act    "Display filter: apply a saved preset"  ".d.run small"
cmd_def .d.refresh  exact  -   act    "Display filter: re-scan this folder"
cmd_def .d.help     exact  -   act    "Display filter: every expression .d understands"
cmd_def .dm.warm    exact  -   act    "Daemon: warm folder sizes and duplicate hashes now"
cmd_def .dm.sync    exact  -   act    "Daemon: re-attach favourites, bookmarks, recents, locks and shortcuts now"
cmd_def .dm.roots   exact  -   act    "Daemon: edit the folders it indexes"
cmd_def .dm.restart exact  -   act    "Daemon: restart the local daemon"
cmd_def .dm.alien   exact  -   act    "Daemon: status of the snapshot (alien) daemon"
cmd_def .dm.alien.restart exact  -   act    "Daemon: restart the snapshot (alien) daemon"
# ── workflows (xlr8)
cmd_def wf       word   -              act    "Workflows — wf lists them, wf NAME [text] runs one"  "wf deploy"
cmd_def set      exact  -              act    "Workflows: replace the settings of this workflow with your current settings (inside a workflow's folder)"
cmd_def set-     prefix -              act    "Workflows: replace the settings of the workflows on the list with your current settings"  "set-1,3"
cmd_def start_record exact bvk_main_exec tool "Record what you do as a workflow"
cmd_def stop_record  exact bvk_main_exec tool "Finish recording and name the workflow"
# ── tools
cmd_def health   exact  bvk_main_exec  util   "What is active on this machine"
cmd_def lang     exact  bvk_main_exec  util   "Which engines run: Drill (C or Python) · FileAPI (Go or Node) · Find & Replace (C or Python)"
cmd_def disk     exact  bvk_main_exec  util   "Disk usage"
cmd_def ram      exact  bvk_main_exec  util   "Memory usage"
cmd_def clear    exact  bvk_main_exec  util   "Forget the command cache (hash -r)"
cmd_def sast     exact  bvk_main_exec  util   "Static security scan"
cmd_def sys      exact  bvk_main_exec  util   "System information: OS, device, CPU, memory, disk, battery"
cmd_def p        exact  bvk_main_exec  tool   "Print what is on screen — copy it or save as txt (p; not p-N, the path map)"
cmd_def tidy     exact  bvk_main_exec  tool   "🧶 Template ID of this menu — copy it or save as txt"
cmd_def loadtime word   bvk_main_exec  tool   "Load time: what each screen change cost (loadtime 2 · loadtime all)"
cmd_def cc       exact  bvk_main_exec  tool   "Cheat codes — pick a command, it lands in the prompt"
cmd_def kl       exact  bvk_main_exec  util   "Kill every process of this user (kill -9 -1)"

# ── commands that exist only in one state (AGENTS.md ADVERT: a state-dependent command MUST use _dp_when, or cc advertises it where it is refused)
_gd_is_open() { [ "${_GD_ACTIVE:-0}" = 1 ]; }           # a Drive is open (gdrive.sh sets _GD_ACTIVE); [fg]-safe: reads only the flag
_wf_view_open() { [ -n "${_WF_HOME:-}" ] && [[ "$path" == "$_WF_HOME" || "$path" == "$_WF_HOME"/* ]]; }          # the list is the workflows folder or one workflow's folder: reads only variables
declare -F _dp_when >/dev/null 2>&1 && _dp_when main _wf_view_open set set-
declare -F _dp_when >/dev/null 2>&1 && _dp_when main _gd_is_open gdx gd.info gd.i gd.rf gd.refresh gd.scan gd.clean gd.push gd.export gd.ex gd.recover gd.sw gd.switch gd.q gd.quota gd.x gd.exit
