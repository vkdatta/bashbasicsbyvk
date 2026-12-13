#!/usr/bin/env bash
# bashbasicsbyvk_xui_xlmenucommands.sh — commands of the Exclude List screen (it runs inside _xui_loop, handler _xe_cmd).
# Hand-kept: the screen shares _xui_loop with the other xui screens, so bashbasicsbyvk_mapgen cannot harvest it.
# A row number and the ←/→ tab keys are not words of the command layer: _xe_cmd reads them itself.
cmd_def a      exact   -  local  "Add a rule to this tab"
cmd_def r      exact   -  local  "Remove a rule from this tab"
cmd_def e      exact   -  local  "Edit the rules file of this tab by hand"
