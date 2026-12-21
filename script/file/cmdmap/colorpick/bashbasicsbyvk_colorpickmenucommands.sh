#!/usr/bin/env bash
# bashbasicsbyvk_colorpickmenucommands.sh — commands that exist ONLY in the 'colorpick' menu (handler '-' = its own loop).
# Edit the descriptions: they are the live suggestion text.
cmd_def hue   exact  -  local  "Colors: the arrow keys turn the hue"
cmd_def pick  exact  -  local  "Colors: the arrow keys move on the spectrum"
cmd_def hex   word   -  local  "Colors: type a hex color" "hex 1e1e2e"
cmd_def rgb   word   -  local  "Colors: type red, green, blue" "rgb 30,30,46"
cmd_def copy  exact  -  local  "Colors: copy #RRGGBB to the clipboard"
