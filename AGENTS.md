# AGENTS.md — read first, follow exactly

Stuck or a rule seems wrong? **Stop and ask the owner. Never improvise.** Rules are cited as `R14`, `W3`, `M` (= "rule 14" in code, tests and corpus notes). Link, do not repeat (→R23).

```
AGENTS.md
├─ OWNER      who may edit this file
├─ W1-W5      workflow: do all → DELIVER → test once → fix on base → DELIVER
├─ M          decision matrix: which test (static first)
├─ P1-P3      principle: search · reuse · share · dedupe
├─ R1-R25     rules   (a/b suffix = same rule, continued)
│   files     R1 R2 R4 · source R3 · corpus R5 R5a · dead files R10
│   prompts   R6 R6a R15 R16 R16a R17 R17a R17b R18
│   load/time R7 R7a R13 R13a · deps R12 · GitHub R11
│   commands  R14 R14a R22 R22a · F1 F1a footer · A1 A2 advert
│   misc      R8 settings text · R9 generated lists · R19 picker guide · R20 icons · R21 notices · R23 how rules are written · R24 results survive · R25 one job, one home
├─ T1-T3      tests: run · write static · write pty
├─ I1-I3      install · add/rename/delete a file · checks
├─ R26        UX: read the guide before changing what a person sees
└─ F1 F1a · A1 A2   footer and cc · advert (declare once)
```

**OWNER · Owner-only files.** `AGENTS.md`, `CLAUDE.md`, `GEMINI.md` and `tests/static/baseline/*` belong to the owner.
- Edit, rewrite, "tidy" or add rules ONLY when a human permits it in the current conversation ("update AGENTS.md" counts; a rule you find useful does not).
- Think a rule is wrong, old or missing? Say so in one line in your reply; change nothing.
- Never run `bash tests/run.sh baseline` on your own: the owner accepts known findings.
- `CLAUDE.md`, `GEMINI.md`, `.github/copilot-instructions.md` are 3-line bridges to this file and hold no rule (→R1).

## W — Workflow (owner's rule; overrides every other mention of tests, tokens or "run")

**W1 · Deliver first, test after, deliver again after every fix.**
- Why: an agent that spends its budget on tests leaves the owner with nothing until the usage limit resets. Tests must never be the reason there is no output.
- Order: do ALL tasks → DELIVER (W2) → run the ONE test M picks (W3) → fix on the base → DELIVER again.
- No test before the first delivery.
- MINOR change (M): no tests; deliver `<task name> (tests: none needed, minor change)` and stop.
- Check: none. This is the owner's order of work.

**W2 · A delivery is the finished work, complete and usable as it stands.**
- Chat or no shell on the owner's machine: send ONE archive of the WHOLE repo with the file tool: same name and layout as the one the owner sent, every fix applied, corpus included. Never only the changed files. No archive was sent: paste each changed file in full (a diff only if huge). A summary alone is not a delivery.
- Terminal agent: the files are already in the working tree; no commit or push unless asked; PRINT the summary.
- First line: `<task name> (tests: x/y/n)`, then 3-6 lines: what changed, which files, which test runs next and why.
- `<task name>` = the owner's task or PR name (else a 3-6 word name you pick); the SAME on every later delivery.
- `x/y/n` = passed / completed / total of what you chose. Before any test: `0/0/<n>` + "not started". Static n = suites in the `RESULT:` line; pty n = tests named. A skipped test is not completed and never passed.

**W3 · Run the test M picks ONCE; red means fix on the BASE.**
- There is ONE working copy, the base. Read the failing finding first, fix the code THERE, rerun the same command once.
- Never patch the copy you delivered, stack a patch on a patch, or hand over a diff against an earlier delivery.
- DELIVER AGAIN: the whole current base (the full archive, →W2), the same task name, the new `x/y/n`, one line on the fix.
- Stop and deliver as it stands (honest status line + names of the red findings) when: your budget or context runs low · one finding survives 3 fix rounds · the cause is outside your change.
- A delivered copy with a true label beats a perfect copy that never arrives.

**W4 · Choosing and running tests.**
- Static first, always (about 95% of tasks end there). A pty test needs one line in the delivery: `pty: <why static cannot show it>`.
- Unsure whether a change is minor or logic? Ask in one line; never run tests to find out. The owner's prompt wins ("no tests", "full suite").
- Run `bash tests/run.sh` ONCE per round: not before and after, not again on green, not twice at once (it is parallel and capped).
- Output is at most 40 lines: one per NEW finding. `known` = the owner's baseline, not yours. A NEW finding is yours: fix the code; a false positive means fix the suite and say so; never add to a baseline.

**W5 · Never.**
- Run tests before AND after a change, again after green, or "to double-check".
- Rerun a whole tier after a red; add a `sleep`, a retry loop or a polyglot scan on your own.
- Print whole test logs into the conversation (tokens are the owner's money).
- Write a pty test for something a static suite can check.
- Run `pty slow` in full unless the owner says so.
- Why: a rerun hides the first finding and burns tokens; a red test is read, then fixed once (→W3).
- Check: none (owner's rule, with W1-W4).

### The test folders (two, only two)
```
tests/
  static/  DEFAULT. Reads code + command maps. No terminal, no app start, no sleep. 30 s cold, ~1 s warm.
  pty/     fast/ (menus terminal engine: seconds-minutes) · slow/ (input apps: minutes; release or owner asks)
           lib/ (ptyapp.py vt.py wait_lib.sh e2e_common.sh bg.sh)   pty.list = name|folder|timeout|command|needs
```
`bash tests/run.sh` (static) · `... pty fast [name..]` · `... pty slow [name..]` · `... pty list` · `... list` (static suites).

### M — Decision matrix: decided by what you changed
Question: can I find the cause or confirm the fix by READING the scripts and static findings? Yes → static. No → pty.

| Changed / needed | Run | Why |
|---|---|---|
| **MINOR**: comments, descriptions, hint/help/prompt wording, labels, headers, footers, colours, spacing, key/alias rename (no new code), README / llms*.txt / corpus notes, formatting | **nothing**; free checks only: `bash -n` (`py_compile`, `node --check`), and `bash tests/pty/fast/menus/cmd_docs.sh --write` if a command was added/renamed/re-described | the app does nothing new |
| **LOGIC**, any size: functions, conditions, parsing, a command/menu/key added, renamed or removed, a map or footer line, a handler, an input loop, file ops, network code | **`bash tests/run.sh`** once | wiring, maps, cc/footer truth, accepted words, dead/undefined functions, EOF, shell hazards, replay of the real app from a pipe |
| New command or menu | declare it (→R22a), run `bashbasicsbyvk_mapgen`, then static | suites derive everything from the maps; no test file to write |
| New class of bug to guard | one `tests/static/t_<name>.py` (→T2) + `suites.list`, run static | one more suite, no terminal |
| Cannot find it by reading: timing, race, redraw, cursor, "works once then not" | `pty fast <name>` (the covering test; `pty list`) | needs a live terminal |
| Must SEE the screen: layout, wrapping, colours | `pty fast` (`vt.py` renders; print rows, not logs) | needs rendered output |
| Mouse, bracketed paste, resize, wide chars, loading-bar timer, transfers, GitHub, installs | `pty slow <name>` | cannot be simulated |
| Release, or the owner says "full suite" | static → `pty fast` → `pty slow` | owner decides |

## P — Principle: dedupe · reuse · share · integrate

**P1 · Search, reuse, share: before you write anything, find what exists.**
- Grep first: `grep -rn <keyword> script tests` (function names, distinctive commands, messages). A bug? Read the corpus index first (→R5).
- An existing function does the job: call it. It almost does: extend it so every current caller behaves as before (read all callers). No lookalike beside it.
- Logic needed in two places lives in ONE helper both call. Never paste a block and edit it.
- Test helpers: `tests/pty/lib/` (`e2e_common.sh`, `wait_lib.sh`, `ptyapp.py`); node tools: `bashbasicsbyvk_staging_jslib.js` via `_bb_jslib`.
- Check: `t_dupes.py` on every static run (→R25); I3 (polyglot) only for a dedupe prompt.

**P2 · Dedupe what you meet; never regress.**
- Found a duplicate, near-duplicate, drift (copies that now differ) or regression? Do not walk past it: merge into ONE helper, prove old and new behave the same (run both, compare), record it per R5.
- A reuse/dedupe change must not change behaviour. LOGIC change: run the tier M picks once, after delivering. MINOR: none.
- HOW DID YOU DEBUG (R5) says what you ran and what you did not.
- Real copies found by polyglot: never edit the copies in step; move the code to one helper that `o` or an import file loads earlier (→I3).

**P3 · Reuse a screen by feeding it DATA; never print a lookalike list.**
- A list of paths is shown by `_results_view` (`script/file/engine/ui/bashbasicsbyvk_results.sh`): same viewport, header, footer as the folder view. The caller only fills `_RES_LIST` (paths), `_RES_NOTE[path]`, `_RES_HDR`, `_RES_APPLY` (extra `a` key) and reads `_RES_CHOICE` / `_RES_PICK`. Example: `_fr_results_fill` + `_results_view -p handle_selection`.
- Steps of a switch: (1) find what the target screen is made of (`grep` the strings the person sees) and call THAT; (2) wire its typed words (→R14; every footer key really handled; a state-only key uses `_dp_when`, →A); (3) delete the old display in the SAME task with its settings, descriptions and tests (→R10); (4) test through a pty (template `tests/pty/fast/menus/results/pty_test.py`).
- Needs one more thing? Extend the shared function for every caller; never patch the caller's own printing (BB-171120261240-1).

## R — Rules (numbers are stable: code and notes cite them; add new rules at the end)

**R1 · Every file lives under `script/` and is named `bashbasicsbyvk_*`.**
- All of it: py, c, h, txt, md, map, list, Makefile, extension-less python/node/bash tools. Exceptions: the entry point `script/o` and import files (→R2). Directories are not prefixed.
- No new files in the repo root. Root exceptions: `AGENTS.md` (the one real copy of these rules), the 3-line bridges `CLAUDE.md`, `GEMINI.md`, `.github/copilot-instructions.md` (a bridge never holds a rule; change the rule here), and `corpus/` (→R5: not installed, notes named by timestamp).
- Install is flat, so every basename is unique across `script/` (→I1).
- Check: I2 checks 1 and 4.

**R2 · `_3bvk_` is reserved for import files of stand-alone tools.**
- An import file is a `.sh` whose only job is to `source` other files, named `_3bvk_import_<topic>.sh` (e.g. `_3bvk_import_cmd_copy.sh`).
- The app has none: `o` loads through the load mapper (→R13).
- Nothing else may start with `_3bvk_`: no helper, lib, python module or tool (those use `bashbasicsbyvk_`).
- An import file holds only plain `source "bashbasicsbyvk_x.sh"` lines (→R3).
- A stand-alone import that sources a file calling the typed-line engine sources `bashbasicsbyvk_viewport.sh` first (→R17b).
- Check: I2 checks 2 and 4 (`grep -rnI '_3bvk_'` must show only `_3bvk_import_`).

**R3 · `source` (and `.`) only in `o`, in the loader `bashbasicsbyvk_loadmap.sh`, and in import files.**
- Keeps the dependency graph in one place and free of cycles. Not libs, not scripts, not config files.
- File A needs B at load time (top-level code or a variable B sets)? B loads EARLIER (the mapper checks, →R13). A never loads B; inside a function that reads B's variables use `_lm_need B`.
- Config and data files (settings) are parsed (`_bvk_settings_read`), never sourced.
- Own-process tools (`script/cmd/*`) cannot inherit `o`'s functions: they source exactly ONE thing, their `_3bvk_import_cmd_*.sh` (plain lines, no `_lt_*`).
- Infinity Stones tools are NOT stand-alone: a bash tool is a function the mapper loads, started with `_inf_sub`; a python tool starts with `_inf_py` and asks through `bashbasicsbyvk_qbridge.py`. Never `bash tool` / `python tool` from the menu.
- Check: I2 check 3.

**R4 · Name a file for what it does; no `_core` / `_main` suffix unless really necessary.**
- Good: `bashbasicsbyvk_gitpush.sh`, `bashbasicsbyvk_recover`. Folder by feature; name `bashbasicsbyvk_<what_it_does>.<ext>`.
- `main` is allowed only as the name of the MAIN MENU: `bashbasicsbyvk_main.map`, `bashbasicsbyvk_maincommands.sh`.
- Menu files keep the suffixes the command map searches for: `bashbasicsbyvk_<menu>.map` and `bashbasicsbyvk_<menu>menucommands.sh` (what `bashbasicsbyvk_mapgen` writes).
- Built binaries `bvk-<engine>-<os>-<arch>` are build output and keep that name (→I1).
- Renaming? Grep the old name across the WHOLE repo and fix every hit (→I2).
- Check: I2 checks 1 and 4.

**R5 · Use the corpus before you fix a bug; add to it after.** The corpus is the repo's memory of past fixes.
- Layout: notes `corpus/fixed_issues_ref/YYYY/MM/DD/DDMMYYYYHHMM.txt` (zero-padded folders) + ONE index `corpus/fixed_issues_index.jsonl` (JSON Lines: one record per line). Repo root, not installed.
- BEFORE a bug fix: `grep -i <keyword> corpus/fixed_issues_index.jsonl` (or by field, e.g. `grep '"issue_category":"Input & Paste"'`), then read the notes in `path`: earlier fixes of the same symptom, file or function. Keep every earlier fix working. A follow-up names the old `issue_id`.
- AFTER the fix: ONE note per task, named by the local date-time of the fix (minute taken → next free minute; create folders). Format → R5a.
- Several issues in one task: one file, the four sections repeated with `1.` `2.` prefixes.
- Old notes are history: never rename or rewrite them.
- Check: I2 check 6.

**R5a · Note and index format.**
- Four sections, in this order, headings in capitals: `ISSUE IN BRIEF` (your words: what is wrong or wanted, where, the symptom; 1-3 neutral sentences, no quotes) · `HOW DID YOU DEBUG` (what you read and ran; say if verified by reading only) · `CAUSE` (root cause, not symptom) · `FIX` (files, functions, what changed, lessons).
- One index line per issue, appended in date order, compact JSON (no spaces after `:` `,`), keys in this order: `issue_id` = `BB-<note id>-<n>` · `issue_category` · `issue_type` · `issue` (= ISSUE IN BRIEF) · `path`.
- Categories: Input & Paste · Menus & Navigation · Command Map & Drift · File Transfer & Pending · Cloud Backend · Google Drive · Platform Compatibility · Code Health · Repo Process & Docs · Data Safety.
- Types: Bug · Regression · Platform Bug · Data Safety · Performance · Resilience · Scalability · UX Change · Enhancement · Refactor · Not Reproduced.
- New category/type only if none fits; add it HERE.

**R6 · Ask with the shared choice menu; keep emoji off the caret's line.** (Follow-up of BB-211020261500-1.)
- Typed prompts: `_bvk_read` / `bashbasicsbyvk_ask`, never a bare `read` (→R16).
- No emoji in any `read ... -p` prompt or the variable behind it: terminals disagree on width and the caret lands wrong. Emoji stay in headers, `echo` lines, menu icons. Check: `tests/pty/fast/terminal/width` (the `_bvk_noemoji` shim is a net, not the fix).
- Fixed answers: never `read -p "(y/N)"`, never a hand-made key row. Use `script/file/engine/ui/bashbasicsbyvk_choose.sh`: `_bvk_yn VAR "Question" [-c]` (y/n/c) and `_bvk_menu VAR [-t Title] [-i Icon] [-q Question] [-d key] [-m] key:Label ...`.
- A yes/no question has NO default: nothing highlighted, bare Enter does nothing (`_bvk_yn` ignores `-d`).
- On `u`/`q` both return 1, VAR empty: stop the flow.
- Own-process tools: `bashbasicsbyvk_yn` / `_choose` / `_ask` (→R18); dependencies: →R12.

**R6a · Menu shape and marks.**
- Shape (do not invent another): `{emoji} Title`, rule, numbered rows `N) [ ] Label`, rule, common footer (→F), optional answer-keys line (`y) Yes   n) No   c/x) Cancel`), `Select:`. Answer = number, tap/click, or arrows + Enter. Only yes/no boxes also take their printed keys.
- Numbered rows need NO second way to answer: no typed word, letter or printed key line (`usd`, `c) copy`), no `-k`, no `key|alt` alias, no second footer line. The `key` in `key:Label` is only the value `_bvk_menu` returns to code. (BB-251120261625-1)
- **What is on the screen decides the marks (owner's rule).** Ask ONE question about every menu you draw: *what is being shown?*
  - **Files, folders, items to browse** → a **display list**: numbered rows with **no** `[ ]`.
  - **Options** the person chooses from → a **display option** menu: every numbered row starts with `[ ]`; the person turns one on (`[o]`, pick one) or several (`[x]`, pick many).
  - Say it with the TAG, never by typing marks: `isDisplayOption _tpl_row 3 "Copy"` / `isDisplayList _tpl_row_prefix "$i"` (`script/file/templates/bashbasicsbyvk_tpl.sh`). The tag wraps the call that draws the row and is scoped to it. The shared menu helpers already carry it (`_mc_options`/`_mc_menu`/`_mc_run_loop` = options, the file viewport and pickers = list, `_bvk_menu` = options, `-p` = a list of items). A new menu uses a helper or tags its own rows; it never prints `[ ]`, `[o]` or `[x]` itself, and never decides "marks or not" any other way. `[o]` follows the highlight and `[x]` shows the selection: the smart-menu layer paints them, no menu code does. `tests/static/t_display.py` fails a row-gutter call without a tag.
- Marks: `[o]` radio = exactly one on (follows the highlight) · `[x]` checkbox = any number on · `[ ]` off. Settings rows use the same (`_st_add r` radio, `_st_add t` checkbox). Never `[x]` for a radio or `[o]` for a checkbox.
- Tests: `tests/pty/slow/input/choose`; `tests/pty/slow/input/yn/yn_test.py` lints plain y/n prompts.

**R7 · Never wire a loading bar by hand: smartload draws it.** (`script/file/engine/ui/bashbasicsbyvk_smartload.sh`)
- A wait starts at the person's Enter/tap (`_lt_enter`) and ends at the next prompt (`_lt_ready`, the `read` shim, `_st_draw`, `_vp_render_fresh`, `_cm_text_read`). Over 0.5 s on a quiet screen, the bar appears on the cursor's row. A new command, menu or function that waits gets it with NO code.
- Never: a `_lb_run`-style wrapper, spinner, `\r` progress text, or own bar around a slow call (`_lb_*` is gone).
- Engine code that `builtin printf`s during a wait: `[ "${_SL_WANT:-0}" = 1 ] && _sl_pulse` first. Code that draws its OWN progress: `_sl_hold` / `_sl_release`.
- ONE delay for everything (`VK_SMARTLOAD_GRACE_MS=500`); never a "light" or "slow" variant. `VK_SMARTLOAD=0` = off.
- Every `_lt_enter` names the choice (2nd argument).
- Debug: `VK_SMARTLOAD_DEBUG=1` (`VK_SMARTLOAD_DEBUG_FILE`) logs each decision; read it before changing a smartload rule.

**R7a · Progress bars, full-screen programs, child programs.**
- Loading bar (unknown wait) ≠ progress bar (real numbers: fileapi, rclone, git). Never both: a progress bar wipes the loading bar.
- Every fileapi call that lets a transfer tool draw its bar sits between `_bb_progress_begin` and `_bb_progress_end` (`bashbasicsbyvk_fileapi_lib.sh`, outside any `$( )`). Check: `tests/pty/fast/terminal/smartload`.
- Full-screen programs (nano, vim, less, htop): add the name to the list at the end of `smartload.sh`; never a hand `_sl_hold`.
- A child that draws on the terminal (gitpush, bvk-xfer, rclone, git) is detected by `_sl_owned` via /proc: exec'd, stdout/stderr is the terminal, and it wrote something. A silent helper still gets the bar. Never add a tool name to a list to "fix" it.
- Never put `exec ... 2>/dev/null` in app code: with no command, the redirect becomes permanent (it hides prompts and progress bars).

**R8 · Every Settings screen and row explains itself.**
- `script/file/settings/core/bashbasicsbyvk_settings_desc.sh` holds one plain-words text per screen and per row.
- Key: `<screen title>|<row tag>`; `<screen title>|*` for the screen; `<parent>›<title>|<tag>` when two screens share a title.
- `_st_draw` shows the screen text in the header (between the title and the first rule); the row text is read with `?` on the highlighted row.
- A new Settings row or screen adds its line in the SAME change, written for a person who has never heard of the feature.
- Settings builds its whole screen in one write and draws its prompt through `_bvk_draw_input` (→R17).
- Check: none; a row without text is a defect (→R10 for removing a feature with its text).

**R9 · A list that exists twice is generated from one source; a test fails when a copy goes stale.** Add to this list; never hand-copy.
- **Footer keys:** generic keys (`u` `q` `z` `rf`) go to `_mc_footer` / `_mc_footer_register` as the BARE key; the label comes from `_MC_KEYLABEL` (`script/file/engine/ui/bashbasicsbyvk_menuchrome.sh`), never `key:Label`. `u` = ALWAYS `Up`, `q` = ALWAYS `Quit`. A new meaning = a NAMED variant in the table (`u.up`). Check: `tests/pty/fast/menus/cmd_drift.sh`.
- **ADF actions:** `_fx_adf_register_fx LABEL FN`, never a typed path (`adf_registry.sh`).
- **Command reference:** `o --map-doc` from `cmd_def`; pasted into `llms-full.txt` §9 between `cmd-ref:start/end`. After a command change: `tests/pty/fast/menus/cmd_docs.sh --write`.
- **CPU→binary map:** only `_bvk_engine_target` (`engine/native/`); `setup.py` asks it. Checks: `engine_target.sh`, `wheel_target.sh` (`tests/pty/fast/engine/`).
- **Sub-command lists in help:** `_cm_family_help STEM` (→R22a).

**R10 · No dead files, no exceptions lists.**
- A file that nothing loads (not in the load mapper →R13, not run as a process) is DELETED, not left "untouched" or listed as legacy.
- Removing a feature removes its settings, descriptions, tests, map lines and `cmd_def`s in the SAME change (→P3, →R22a).
- A test with an exceptions list is where drift hides: `tests/pty/fast/menus/adf_registry.sh` has none. Fix the code, not the list.
- A file that depends on another loads it itself or degrades without it (`settings_ui.sh` works without `settings_desc.sh`: stand-alone callers and tests source it alone).
- Check: I2 check 7 (`loadmap_gen --check`: a file without a line, a line without a file).

**R11 · GitHub talks through ONE engine and ONE helper file.** (`fx → github → open github`, and the `-u` upgrade loop.)
- All GitHub API/git work: `script/file/loops/iloop/fx/github_fx/gh/bashbasicsbyvk_github` (python). Screens (`.../open_github/bashbasicsbyvk_adf_github.sh`) only ask and show.
- Parsing releases/tags/commits, tag order, body printing: `script/file/functions/github/bashbasicsbyvk_ghlib.sh`, shared with `bashbasicsbyvk_upgrade.sh`. Never parse the GitHub JSON a second time.
- GitHub screens follow R6-R9: no hand loading bar (`git clone` with its own progress: `_sl_hold`/`_sl_release`), bare footer keys, `-d none` on every delete question.
- A loop the generator cannot read gets `block()` in its map, never "keep or block". A list screen reading keys itself (`_st_run`) lets a word through `_st_cm_gate`.
- Tests: `tests/pty/slow/apps/github/` (mock server). The upgrade loop output stays byte-identical to `.../fixtures/upgrade_golden.txt`.

**R12 · Every external dependency goes through ONE registry and ONE installer.** (`script/file/engine/deps/bashbasicsbyvk_deps.list`, `.sh`, `.py`)
- Declare a program/package ONCE as a `D` line (detect, package per manager, purpose); the menu/command needing it gets an `F` line (that file IS the dependency map). Pip family = `G` line; multi-step install = `@recipe` in the engine.
- Ask the engine: app/import tools `_dep_need -c "what" <feature|id>... || return` (installs) or `_dep_have` (silent); bash tools `bashbasicsbyvk_deps.sh -c "..." <feature|id> || exit 1`; python `deps.ensure("feature", "?optional_id", context="...")`. Background jobs: `_dep_have` or quiet mode (`-q` / `quiet=True`).
- Forbidden: a private `command -v X || echo "install X"` that exits; a private `pkg/apt/pip/npm install` recipe; a package-name table; a retry file; a hand-made "install now? y/n".
- Scripted runs: `BVK_DEPS_ASSUME=yes|no`, `--dry-run`. Check: `bash tests/pty/fast/engine/deps/deps_test.sh`.

**R13 · Every file passes through the load mapper; nothing loads outside it.** (`script/file/loadmap/`: `bashbasicsbyvk_loadmap.list`, `.sh`, `_gen`, generated `_stubs.sh`)
- Why: first paint once waited for ~130 files it never calls; every byte in `[fg]` costs it.
- One line per file, `file|needs|with|note` (the note says WHY): `[fg]` before first paint, in order: ONLY what the first screen needs · `[bg]` after first paint, one file at a time while no key waits (`_lm_idle`); `@call fn args` lines run start-ups · `[no]` never loaded unless a function of it is called (generated one-line stubs load it on first call); python/C/data/tools and `*.map` are `[no]`.
- A new file = ONE mapper line; default `[no]`; `[bg]` if likely used in the first seconds; `[fg]` ONLY if the first paint needs it (say why).
- `BVK_LOADMAP=all` loads everything (tells a load-order bug from a real one). Measure with `loadtime` and `bashbasicsbyvk_loadmap_gen --report`.
- Details and code rules → R13a.

**R13a · After any file or function change; code in `[fg]`.**
- Run `python3 script/file/loadmap/bashbasicsbyvk_loadmap_gen --write`, then `--check` (or `bash tests/pty/fast/engine/loadmap.sh`). It fails on: a file without a line or the reverse; an `[fg]` file needing a later or non-`[fg]` file; a `[bg]` file needing a `[no]` file; stale stubs; a top-level `declare` without `-g`.
- `[fg]` code never assumes a `[bg]`/`[no]` variable exists: `${VAR:-default}`, or call a function of that file first, or `_lm_need bashbasicsbyvk_x.sh` at the top of the function.
- Guard optional features with their own flag (`[ "${_GD_ACTIVE:-0}" = 1 ] && _gd_...`), never `declare -F` (a stub makes it true and loads the whole file).
- A file filling a registry another file reads goes in that file's WITH column; one wrapping another's functions at load time (`gdrive.sh`) lists them in NEEDS.

**R14 · Every screen that reads a typed word is WIRED; a typed word always goes through the command layer.** (`script/file/cmdmap/`, `engine/commands/bashbasicsbyvk_cmdmap.sh`)
- A plain word is a command (`q`, `s`, `h`, own `r`, `rf`); `@word` is that text, literal. In a menu the screen's own key beats the main command; in a question the main command wins and a blocked one cancels the flow.
- The table is chosen by the NAME of the function that reads the word (`_cm_ctx_find`: a `.map`'s `@func`, or `xui_<prefix>`). An unclaimed screen silently inherits another table and its own keys are blocked or swallowed; `o --map-lint` cannot see it.
- A new `_xui_screen X` + `_xui_loop` handler = a new `script/file/cmdmap/xui_X/` in the same change: copy `xui_ghr` (`.map` + `...menucommands.sh`), one `cmd_def` per key the handler or footer uses (`local`, `exact`/`prefix`), two `[no]` loadmap lines, `loadmap_gen --write`.
- Check: `tests/pty/fast/menus/xui_wiring.sh`. Gates → R14a.

**R14a · Gates; no second dispatcher.**
- A list screen never gets its own `read` / `case` for typed words. The gates: `_cm_gate_choice` (list loops), `_cm_gate_sm` (smart menus), `_cm_gate_dispatch` (text, boxes), `_st_cm_gate` (`_st_run`). A new kind of screen uses one of them.
- A `cmd_fn` of `_st_run` (5th argument) returns 1 for EVERY word it does not own; returning 0 for "anything else" swallows commands (the hint says `s -> Settings` and Enter drops it: that was `_bc_cmd`). In choice boxes `_bc_word` decides.
- A typed-word prompt is read with `_bvk_read` (→R16).
- Check: `tests/pty/slow/input/choose/typed_test.py` types a command into a question.
- Every typed word has its own `cmd_def` (→R22).

**R15 · `u` is "go back ONE step", everywhere.** (`engine/ui/bashbasicsbyvk_menuchrome.sh`: `_mc_steps`, `_mc_read`; `bashbasicsbyvk_cmdmap.sh`: `_CM_BACKED`)
- `u` at a prompt cancels only that prompt (empty answer, no abort flag). `_mc_read` returns 1 = back, 3 = cancel/EOF; `_mc_select`, `_mc_text`, `_mc_review` pass it on. A blocked command still aborts the whole flow (`_CM_ABORT`).
- A flow with 2+ questions runs them with `_mc_steps`: rc 1 = the question before (rc 1 on the first = caller goes up one level); rc 5 = not applicable, skipped in the direction of travel. Never `|| return` after the first `u`.
- A text prompt in a flow is a step: `_bvk_read ... || return $(( $? == 1 ? 1 : 3 ))`. Enforced by `tests/static/t_chain.py`. "Enter = default" never takes the default on `u`.
- Choice boxes (`_bvk_yn` / `_bvk_menu`) follow the same contract: `u` leaves that box only.
- Check: `tests/pty/slow/input/nav_back/`.

**R16 · ONE typed-line prompt: never `read`, `input()` or `getpass` yourself.** (`_bvk_read` in `engine/ui/bashbasicsbyvk_smartmenu.sh`; `bashbasicsbyvk_ask` + `.py`)
- Why: a prompt with its own `read` is a copy of the editor; later fixes (selection, paste, undo, tap) reach only prompts using the ONE editor (`_cm_line_edit`, `bashbasicsbyvk_textedit.sh`).
- App: `_bvk_read VAR "Prompt: " [-i INITIAL] [-I] [-s] [-1]` (`-I` keeps spaces, `-s` secret, `-1` one key). Returns what `read` returned (0 line, 1 back/EOF, 3 cancelled flow). The prompt is ONE argument, no emoji (→R6); never `printf` a prompt then call a prompt-less `read`.
- Own-process tool: bash `ans=$(bashbasicsbyvk_ask "Prompt: " [-i text] [-s])` (exit 0 line, 2 none, 3 not installed); python `bvk.ask("Prompt: ")` (raises `EOFError`). Fixed answers → R18.
- To change how typing behaves: change `_bvk_edit_run` (→R17) or `bashbasicsbyvk_textedit.sh` ONCE; never patch one prompt or write a second editor.

**R16a · When a raw `read` is allowed.**
- (a) In the key-loop files that ARE the editors (`ENGINE_ALLOW` in `tests/pty/slow/input/prompt_template/read_lint.py`: viewport, browse, mouse, smartmenu, cmdmap, settings_ui, textedit, smartload, loadmap), for KEY reads only (`-n -N -t -d -u`); a `read -p` there is a typed line and uses `_bvk_read`.
- (b) When it reads DATA: `< file`, `<<< "$x"`, a pipe, a `while read` loop.
- (c) On a line ending `# bvk-read-ok: <why>`: the plain last fallback beside `bashbasicsbyvk_yn` / `_ask` for a broken install. A new marker needs a real reason; a new `ENGINE_ALLOW` file needs the owner's say.
- Never add `read -p`, `read -e`, `read VAR`, `input(`, `getpass`, `sys.stdin.readline` or an `ENGINE_ALLOW` entry to turn a lint green.
- Check: `python3 tests/pty/slow/input/prompt_template/read_lint.py` (also in `pty fast`).

**R17 · ONE typed-line LOOP and ONE DRAWER: `_bvk_edit_run` and `_bvk_draw_input`** (`engine/ui/bashbasicsbyvk_viewport.sh`) are the only code that reads and paints a typed line.
- Main `Select:`, pickers, smart menus, Settings and `_bvk_read` / `bashbasicsbyvk_ask` all run them, supplying only HOOKS (`_ED_REDRAW`, `_ED_CLICK`, `_ED_NAV`, `_ED_BYTE`; contract: comment above `_bvk_edit_run`).
- Everything the person can DO to the line (keys, paste, limit, mouse, tap, tick, WINCH, raw teardown) lives in the engine: add a behaviour THERE.
- Everything PAINTED is `_bvk_draw_input` (cursor, selection, long text rows); the suggestion sits ABOVE the prompt (`_bvk_hint_area_on`, `_input_hint_sync`, `_bvk_hint_paint`).
- Never: a `read -rsn1` key loop; `_te_begin` with a registered editor; paste/mouse reports switched on by hand (`_bvk_tty_raw`); `_bvk_row_multi` / `_te_cursor` / `_bvk_prompt_tap` outside engine and drawer.
- Check: `prompt_template/drift.sh` (`PENDING` stays EMPTY).

**R17a · Footer taps, notices, one-line answers.**
- A tap on a FOOTER key is the engine's (`_bvk_edit_press` → `_bvk_edit_footer` → `_bvk_mouse_ftr_tap`): one tap does nothing; a DOUBLE tap types the key and presses Enter (via `_ED_PEND`); a key with a placeholder (`x-N`) types only its prefix. A loop's `_ED_CLICK` never reads `_MS_FACT` / `_MS_FTEXT`.
- A loop only says where its footer is: `_ED_FTR_HIT=_bvk_mouse_ftr_hit` (viewport), `_st_ftr_hit` (Settings), or `_bvk_mouse_no_footer`. Checks: `drift.sh` (2b), `tests/pty/slow/input/mouse/mouse_test.py`.
- ONE notice, ONE wording: notices go in the suggestion rows above the prompt; the sentence lives once in `_bvk_too_large_text`.
- A typed-line answer is ONE line: pasted line breaks are SHOWN as rows but returned joined by spaces; `-m` (`multiline=True`) only when the caller wants rows (a commit message). Never `mkdir "$name"` on an answer that may hold a newline.

**R17b · Chained questions in a stand-alone tool; new prompt kinds.**
- `bashbasicsbyvk_ask`, `_yn`, `_choose` take `-b`: `u` exits 4 = one question back; `q` / Ctrl-D exit 2. A tool with 2+ questions makes each a step on `_mc_steps` (see `bashbasicsbyvk_gitpush`, `bashbasicsbyvk_delete`); never `|| die` after the first `u`, never read `u` as an answer.
- Python: `bashbasicsbyvk_ask.steps(...)`; `bashbasicsbyvk_choose.ask(..., back=True)` raises `Back` (an `EOFError`); a step returns `False` when it had nothing to ask.
- A question asked again after `u` passes `-S` / `select=True` (old answer starts selected). `drift.sh` `PENDING_CHAIN` is EMPTY.
- A tool with `set -u` sources only `bashbasicsbyvk_menuchrome.sh`, never the engine import (it hooks echo/printf).
- A new prompt kind = a new set of hooks around `_bvk_edit_run` + one opener in `prompt_template/prompt_test.py` (OPENERS); no opener = not covered.

**R18 · ONE menu layout for the whole project: no hand-drawn menus, no legacy, no exemption for stand-alone tools.** (`_bvk_menu` in `engine/ui/bashbasicsbyvk_choose.sh`; doors `_choose` + `.py`, `_yn`, `_ask`)
- Fixed answers are asked through the menu. App: `_bvk_menu` / `_bvk_yn` (→R6) or `_mc_select`. Own-process tool: `answer=$(bashbasicsbyvk_choose "Question?" [-t Title] [-i emoji] [-d key] [-m] [-b] key:Label ...)` (exit 0 + key, 2 none, 3 missing, 4 `u` with `-b`); `-m` rows: `parse_selection`. Python: `choose.ask("Q?", [("1","Label")], multi=False, back=False)`. Yes/no: `bashbasicsbyvk_yn`.
- Forbidden: `echo "1) ..."` rows, a hand-made `Select:` prompt, hand-drawn rules (`━━━`), a hand-typed `u) Up   q) Quit...` row, an `(a/b)` typed question.
- Migrate legacy in the SAME change; answer keys keep their old values.
- Check: `tests/pty/fast/menus/menu_templates.sh` (scans every file under `script/`); exceptions: `tests/known_failing.txt` WITH reason and date.

**R19 · The file picker's agent guide stays true: change the picker, update `script/agents_guide/client_facing/filepicker.txt` in the SAME change.**
- A user's own AI agent reads it for "use the bashbasicsbyvk filepicker"; a stale guide makes it call the picker wrongly.
- "Anything" = a command word or kind (`allow`, `block`, `.ext`), an option (`-s`, `-f`), an exit code, a Python name, a message shown, picker keys, or any change to `bashbasicsbyvk_filepicker`, `.py`, `bashbasicsbyvk_qbridge.py`, `bashbasicsbyvk_pickfilter.sh`, `local_navigator` in `bashbasicsbyvk_transfer.sh`.
- Every example sits between `--- example: NAME ---` and `--- end example ---` and must pass the real parser (`_pf_parse`). Keep `llms.txt` and `llms-full.txt` true (File picker section) and add a corpus note (→R5).
- A guide-only edit is MINOR (→M); a code change is not.
- Check: `tests/pty/fast/engine/filepicker_guide.sh` (red = the guide is stale: fix the guide, not the test).

**R20 · Every icon is a 2-cell emoji: never a 1-cell (text-default) emoji, with or without U+FE0F.** (Owner's rule, 2026-11-28: ⚙️ drew with a gap on one device only.)
- Why: text-default emoji (⚙ ☁ 🗑 🗄 ⚠ ℹ ✏ ✂ 👁 🖥 ▶ ◀ ⏸ ⏱ ↩...) is 1 cell in `_vp_cpw` but some terminals paint it 2 once U+FE0F follows; row, highlight and caret then disagree. Wide emoji (`Emoji_Presentation=Yes`) are 2 cells everywhere.
- Do: pick an icon `_vp_cpw` measures as 2, write it bare, one space after (`🔧 Executing`). Never add spaces or teach the width table.
- Replacements made (use these): ⚙→🔧 🛠→🔨 ⚠→❗ ☁🌤→⛅ ☀→🌞 🗑→🚮 🗄→💾 🗂→📂 🗃→📇 🗜→📦 ✏✍→📝 ✂→🔪 ✉→📧 ℹ→💡 👁→👀 🖥→💻 🛡→🔰 🛰→📡 🛋→🪑 🕊→🐦 🏷→🔖 🗺→🌍 🗝→🔑 ✳→✨ ▶⏭→⏩ ◀→⏪ ⏸→⏳ ⏹→🛑 ⏱→⏰ ⬇→⏬ ⬆→⏫ ⬅→👈 ➡→👉 ↩→🔙 ↪→🔀. A new one: add the pair here.
- Stay 1 cell (not icons): typographic marks in text/tables (→ ← ↑ ↓ ↳ ▲ ▼ ✓ ✗ ★ − ≥ ≤ ≠ ≈ ↔ ⇥ ↵ ⏎ ■ ©), the `▶ ` smart-menu cursor, loadtime `◀`/`▶`.
- Check: `tests/static/t_icons.py` (suite `icons`).

**R21 · Nothing is drawn inside a screen that stays on display. Finished-work messages: print once, send to Notifications, redraw fresh.** (Owner's rule, 2026-11-29: `Workflow '3bvk' finished` shifted every row and a tap on 2 selected 1.)
- Why: one extra printed row under a live block makes every later repaint and tap land a row off.
- Finished or failed on its own (workflow, job, daemon): `_bvk_notify -k done|fail|info "line"...` (`loops/iloop/rbam/bashbasicsbyvk_notify.sh`): stored in Notifications (`[🔔 Notifications N]`, `nf`), queued so `_vp_render_fresh` prints it ONCE above the next fresh screen. Inside `_read_choice_raw`: `_vp_redraw_in_place ROWS_BELOW`. Never `echo` in a hook.
- A handler in a loop that keeps a screen up and printed anything (a refusal, `df -h`): `{ $_x_fresh || _bvk_screen_dirty; } && redraw`. A new loop that can skip its redraw MUST ask `_bvk_screen_dirty`. Refusals: printed, redrawn, not stored.
- Check: `tests/static/t_notice.py` (suite `notice`).

**R22 · Every word a person can type has its OWN `cmd_def`: sub-commands and aliases too. A `case` label is never the only place a command exists.** (BB-091220260701-1: 26 sub-commands + 8 aliases of `gd .dm .s .us .d` ran, yet cc and docs never showed them and every test passed.)
- Hides because a `word` command matches `STEM`, `STEM args`, `STEM.anything` (`_cm_match`): the loop hands every `STEM.x` to ONE handler, maybe in another file. cc, hint, footer and docs are built from `cmd_def`; no registry proves completeness, so `t_undeclared.py` reads the real handlers (loops, sub-command case labels, xui screens, footers) and compares them with the `cmd_def`s.
- Forbidden: a word with no `cmd_def`; `STEM.*) handler` + private undeclared verbs; hand-typed sub-command lists; an allowlist or baseline entry for `undeclared` (it has none).
- Audit from what the CODE accepts (every `case` label of every handler), then compare with cc. Before delivering: every non-glob label is a `cmd_def` id.
- Check: `t_undeclared.py` (suite `undeclared`, #1, FATAL: no normal findings, uncapped report, `run.sh` stops and exits 3). Steps → R22a.

**R22a · New command, sub-command or alias: all steps, same change.**
- 1. DECLARE one `cmd_def` per typed word in the menu's `*commands.sh` (main: `bashbasicsbyvk_maincommands.sh`): the command, each `STEM.verb`, each alias (description `"Same as X"`). Kind: `exact` bare · `word` takes arguments (`gd.export NAME`) · `prefix` `x-N`. Description starts with the family (`"Drive: ..."`); add an example for arguments.
- 2. HANDLE exactly the declared words. A catch-all `STEM.*` is ONLY for grammar, not commands (`.s.ext`), documented in the help; its fallback prints `_cm_family_help STEM`.
- 3. STATE-DEPENDENT? `_dp_when MENU WHEN_FN KEY...` beside the `cmd_def` (example: `_gd_is_open` at the end of `bashbasicsbyvk_maincommands.sh`); a WHEN_FN reads a flag only.
- 4. HELP lists come from `_cm_family_help STEM` (→R9), never a hand-typed `echo`.
- 5. WIRE: `python3 script/file/cmdmap/bashbasicsbyvk_mapgen`, `cmd_docs.sh --write` (→R9), then `bash tests/run.sh` once (→W4).

**R23 · How a rule in this file is written.** (Owner's rule, 2026-12-09: a 70,000-char file costs an agent most of its context.)
- Length: 500-1000 chars per rule (a/b suffix = the same rule continued). Over 1000? Split it, or move detail into the header comment of the file or test it names and link it.
- Shape: **bold one-line rule**, then bullets: Do · Never · Why (one line) · Check (the test or file). No paragraph longer than 2 lines.
- Prefer mind maps, trees, tables and bullets to prose.
- Link, never repeat: say a thing ONCE, cite it as `→R14` / `→W3` / a path. Restating another rule's content is drift.
- Every rule names its check, or says `Check: none`.
- Numbers are stable (code and notes cite them): never renumber; add at the end; extend an existing rule before adding one (grep this file first).
- Check: I2 check 9 (rule lengths).

**R24 · A screen that shows results survives everything done from it.** (Owner's rule, 2026-12-10: Find hits vanished after Edit and back; `.s.show` emptied on a row number. BB-101220261340-1/-2.)
- Do: a list of hits, a preview or a selection stays on screen, with its header, count, filter and highlighted row, after a row's file menu, editor, run, info or any other action returns. Only `u` / `q` on THAT screen, a folder hit, or an unwind (home, go to parent) release it.
- Do: show a list through `_results_view` (→P3): `-p HANDLER` opens a row and the list comes back; `-k` for a read-only list. A deleted or renamed hit drops out and the count follows.
- Never: call a screen again in a loop to "keep" it (it clears its data on return); wipe a list after a handler; draw a lookalike that skips this.
- Why: people expect a result list to wait until they close it.
- Check: `tests/pty/fast/menus/results/pty_test.py` sections 9-11. A new results screen adds its case there.

**R25 · One job, one home: a second copy fails the static run.** (`tests/static/t_dupes.py`, table `tests/static/lib/single_source.txt`)
- Before writing: read the table; a job listed there is CALLED from its owner, never rewritten.
- Needed twice? Move it to ONE function with the difference as an argument (verb, noun, tab, columns), then add its table row in the SAME change.
- "Same as X, but..." is the signal: a new menu, service, tab or verb passes DATA to X. Never "copy X and edit"; only command-map folders are copied (→R14), never handlers.
- Never: an allowlist, a baseline, a renamed local or reworded message to slip past the suite.
- Why: copies drift (one gets the fix or the cleanup, its twin does not), and an opt-in scan (→I3) never ran in time.
- Check: suite `dupes`: `clone` (same body) · `second` (job outside its owner) · `stale` (row no longer matches).

**R26 · Read the UX guide before you change anything a person sees.** (`script/agents_guide/admin_facing/ux_guide.txt`)
- When: adding or editing a prompt, question, menu, footer label, message or count; reviewing for UX.
- Do: follow it; walk the flow with 0, 1 and many items before delivering.
- Do: counts through `_bvk_n`, targets through `_bvk_what` (`bashbasicsbyvk_menuchrome.sh`); batches name their targets with `_ov_plan_into`.
- Never: `item(s)`, "apply to all" with nothing else to apply to, a vague "Are you sure?".
- New kind of UX mistake found? Add one line to the guide in the same change.
- Why: each of these reached people and passed every test.
- Check: none (read the guide).
- Where guides live: `script/agents_guide/client_facing/` = read by a user's own AI agent (how to USE the app's tools); `admin_facing/` = read by agents changing this repo. A new guide goes in one of the two.

## T — Tests: seconds, not half an hour

**T1 · Running tests.** Static suites are the way: read code, no terminal, no sleep. pty only for what a live terminal alone shows (→M).
- `bash tests/run.sh` = static: `undeclared` (#1, FATAL; →R22) · `structure` · `lint` · `footer` · `intent` · `readloop` · `shell` · `advert` · `replay` (real app, stdin from a pipe) · `icons` (→R20) · `notice` (→R21) · `dupes` (→R25) + more (`run.sh list`). Each suite's header says what it checks.
- Findings have stable ids; those in `tests/static/baseline/<suite>.txt` are `known` (the owner's); the rest are `NEW` and yours.
- `bash tests/run.sh pty fast|slow [name..]` runs `tests/pty/pty.list`. A pty test that cannot run here (needs `tmux`, node, `../fileapi`) is **SKIP = NOT verified**, never a pass. `tests/pty/known_failing.txt` = already red; other failures are yours.
- Long commands: never `sleep` over 30 s; use `tests/pty/lib/bg.sh start <name> <cmd>` then `bg.sh wait <name> [max-secs]`.

**T2 · Writing a STATIC test (the default).**
- File `tests/static/t_<name>.py`; report with `lib/bvk.py` `Report`: stable ids `kind:where:what`, `R.check()` per thing checked, `R.add(id, text)` per finding, `sys.exit(R.finish())`. Register it in `tests/static/suites.list`.
- Read data, never start the app per check. Resolver answers: `lib/dump_resolve.sh` via `bvk.dump_all` (cached per map hash). A scripted app run: `t_replay.py` (one stdin line per prompt, EOF = `q`).
- Budget: under 1 s warm, under 10 s cold. A false positive means the suite is wrong: fix the suite, never the baseline.
- A test must be able to FAIL: break the code on purpose, see red, restore; state in HOW DID YOU DEBUG that you did (example: `t_undeclared.py` on the old code reports `clr` of nf and exits 3, on the fix = 0).
- A new guard needs NO allowlist (→R10, R22).

**T3 · Writing a PTY test (only when M says so).**
- WAIT for a condition, never a time. bash: `tests/pty/lib/wait_lib.sh` (`wait_until <secs> "<what>" <cmd..>`, `wait_file`, `wait_gone`, `wait_port`, `wait_grep`, `wait_count`, `tmx_*`). python: `tests/pty/lib/ptyapp.py` (`PtyApp`) + `vt.py`. Ready = its prompt, not 4 s. No new pty/VT driver.
- A timeout is a failure WITH evidence (what it waited for, what was on screen); no `sleep` then assert; no retry loop hiding a failure. `lint_waits.sh` (`tests/pty/fast/engine/`) rejects `sleep N` (N > 0.1), `time.sleep`, blind `pump(N >= 0.5)`; a wait that IS the behaviour is marked `# lint-wait-ok: <why>`.
- Keep every assertion; speed comes from how it waits, never what it checks. No network or clock ticks (mock servers, `touch -d`). Start the app once per file. Find files by name (`bvk_need`, `find_script`).
- Register in `tests/pty/pty.list`; file under `tests/pty/<fast|slow>/<topic>/`. Helpers: `tests/pty/lib/`; grep first.

## I — Install, file changes, checks

**I1 · How install works (why names matter).** `setup.py` installs every file under `script/` FLAT into one `bin/` on `PATH` (only `*.txt`/`*.xlsx` go to the data dir; `bvk-ls/` is build-only).
- Every basename is unique across `script/`; files are found by bare name (`source "bashbasicsbyvk_x.sh"`, `command -v`), never a relative path.
- The command map finds `*commands.sh` / `*.map` by suffix (→R4).
- Built `bvk-<engine>-<os>-<arch>` binaries (engines `ls fr xfer`; os `android linux darwin freebsd`; arch `amd64 arm64 arm 386`) are build output; they keep that name.
- A wheel carries the binaries of ONE machine and is tagged `py3-none-<platform>`, never `any`; `BVK_TARGET=<os>-<arch>` builds for another (CI). A carried install is healed by `_bvk_engine_heal` (called from `o`).
- Checks: `tests/pty/fast/engine/wheel_target.sh`, `engine_heal.sh`.

**I2 · When you add, rename or delete a file.**
- Folder by feature; name per R4. Shell code `o` may need: ONE line in the load mapper (→R13) + `loadmap_gen --write`; everything else (python, data, tools) gets a `[no]` line. Never source it elsewhere (→R3).
- Renaming: grep the old name across the WHOLE repo (`script/`, `tests/`, README, `llms*.txt`, `SECURITY.md`, `setup.py`, `MANIFEST.in`, python `import`s, comments, messages). Python modules import by file stem.
- Then run the checks below. Checks 1-4, 6, 7, 9 are cheap: run them on every add/rename/delete of a file or note. 1-4 print nothing; 6 prints `[] [] [] []`.

```bash
# 1 naming: only o, bashbasicsbyvk_*, _3bvk_import_*.sh under script/
find script -type f ! -name 'bashbasicsbyvk_*' ! -name '_3bvk_import_*.sh' ! -path script/o
# 2 _3bvk_ only for import files
find script -name '_3bvk_*' ! -name '_3bvk_import_*.sh'
# 3 source only in o, the loader, import files
grep -rnE '(^|[;&|({]|[[:space:]])(source|\.)[[:space:]]+["$]' script | grep -vE '^script/o:|_3bvk_import_|bashbasicsbyvk_loadmap.sh:'
# 4 no basename collisions, no stale names
find script -type f -printf '%f\n' | sort | uniq -d
grep -rnI '_3bvk_' script tests setup.py MANIFEST.in README.md | grep -v '_3bvk_import_'
# 5 ONLY when the prompt asks to dedupe: duplicate-function candidates (see I3)
PYTHONPATH=script/file/engine BVK_DEPS_ASSUME=yes python3 script/file/infinity/tools/polyglot/bashbasicsbyvk_polyglot . --no-xlsx --plain --exclude sample_project -o /tmp/polyglot_report.json
# 6 corpus index: valid lines, unique ids, every note indexed, every note in its YYYY/MM/DD folder
python3 - <<'EOF'
import glob, json, os
R = [json.loads(l) for l in open('corpus/fixed_issues_index.jsonl', encoding='utf-8') if l.strip()]
P = {r['path'] for r in R}
n = lambda p: os.path.basename(p)[:-4]
print([r['issue_id'] for r in R if sum(x['issue_id'] == r['issue_id'] for x in R) > 1],
      [p for p in P if not os.path.isfile(p)],
      [p for p in glob.glob('corpus/fixed_issues_ref/*/*/*/*.txt') if p not in P],
      [p for p in P if p.split('/')[-4:-1] != [n(p)[4:8], n(p)[2:4], n(p)[0:2]]])
EOF
# 7 load mapper: every file mapped, no impossible [fg], stubs current (R13)
python3 script/file/loadmap/bashbasicsbyvk_loadmap_gen --check
# 8 no bare typed-line read (R16); also in `bash tests/run.sh pty fast`
python3 tests/pty/slow/input/prompt_template/read_lint.py
# 9 AGENTS.md: every rule block 500-1000 chars (R23); prints nothing when fine
python3 - <<'EOF'
import re
for b in re.split(r'\n\n', open('AGENTS.md', encoding='utf-8').read()):
    m = re.match(r'\*\*([A-Z]+\d*[a-z]?) ·', b)
    if m and not 500 <= len(b) <= 1000: print(m.group(1), len(b))
EOF
```

**I3 · Check 5 (polyglot) is NOT routine.** It scans the whole repo and installs numpy/tree-sitter on first run: minutes for nothing on an ordinary job.
- Run it ONLY when the prompt asks to dedupe, find duplicates or clean up copies. Otherwise `grep -rn <keyword> script tests` (→P1).
- It lists CANDIDATES, not proven copies: it can miss real copies and flag look-alikes. Run before and after; read every cluster your change touches or adds; say in HOW DID YOU DEBUG how you judged each. Your change must not ADD a real copy; existing clusters are not yours unless the task says so.
- A real copy: move the code into ONE helper loaded earlier (→P2). Scripted runs: `BVK_DEPS_ASSUME=yes`; `--no-install` forbids installing.

## F — Footer and cc housekeeping (owner's rule; every menu, every new one)

**F1 · One common footer, one budgeted menu footer (every menu, every new one).**
- Every screen except the main menu prints exactly `u) Up   q) Quit   h) Home   cc) Cheat codes` as its FIRST footer line, from ONE place: `_MC_FOOTERS[std_nav]` (`engine/ui/bashbasicsbyvk_menuchrome.sh`), `_AD_STD_LINE` (Settings). Built only by `_mc_footer_std`, `_tm_footer`, `_tpl_footer ID @std_nav`; never `Back`, `Close`, `↑↓) Move` or a hand-built line (→R9).
- A menu's OWN keys go on their own line(s) BELOW it (`ux) Export   ui) Import`). Budget 50 = five commands (`_AD_BUDGET`, 10 each); highest PRIO wins; the rest stay in cc.
- `rf`, `=`, `clr` (`_AD_GENERAL_KEYS`) are cc-only, never in a footer.

**F1a · No second footer profile; cc order.**
- No second profile (`std_nav_back`, `back_quit`, `back_only`, `file_menu`, `infinity`, `tabmenu_back`, `_mc_std_items`, `_st_f*_custom` are deleted): an extra key goes on the menu line. Only the main menu (`browse_main`, `results_apply`, `browse_gd`) differs.
- cc rows are alphabetical by typed key (`_ad_cc_rows`, byte order); never declaration order.
- A footer or cc change is a LOGIC change (static run). Check: `tests/pty/fast/menus/menu_templates.sh` fails when a retired profile or override reappears.

## A — Advert: what a menu accepts is declared once; cc and the footer only render it (`engine/commands/bashbasicsbyvk_advert.sh`)

**A1 · Declare, never type a footer.**
- A menu declares its commands into the registry: `_ad_open`, `_ad_accept KEY "desc" [PRIO] [SHOWN] [FREE] [SHORT]`, `_ad_free` (u q z rf h cc), or the helpers `_ad_from_map`, `_ad_from_cmdfn` (a screen's `"$cmdfn --cc"` prints `key|description|prio|shown|short`), `_ad_from_footer_items`.
- cc lists EVERY declared command (cost 0). The footer prints the free keys + the declared commands the budget buys (→F1); it is always a subset of cc. Neither looks anything up or parses a screen.
- Never type a footer string by hand; never add a typed command a menu takes without declaring it (a screen's `cmdfn` must answer `--cc`). That includes sub-commands and aliases of a delegated handler (→R22).
- A new command is added in ONE place: the menu's declaration.

**A2 · Dispatcher acceptor and tests.**
- `_dp_accept MENU KEY HANDLER "desc" [FOOT_PRIO] [SHOWN] [WHEN_FN]` tells the dispatcher what a menu accepts (FOOT_PRIO > 0 = show in footer); `_dp_when MENU WHEN_FN KEY...` marks keys that exist only while WHEN_FN is true (a tab, a mode, an open Drive); `_dp_accepts` judges, `_dp_run` runs. cc and footers pick these up through `_ad_from_dispatcher`.
- A state-dependent command MUST use `_dp_when`, or cc advertises it where the menu refuses it (→R22a step 3).
- Tests (static, no terminal): `advert` (registry unit) · `footer` (every footer key accepted and in cc) · `undeclared` (handled or printed vs declared, FATAL; →R22) · `intent` (every word through the real resolver).
- The live typing cross-check (`advert_pty.py`, about an hour) is retired to `tests/pty/retired/`. A test never types `kl` (`kill -9 -1`).
