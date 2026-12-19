#!/usr/bin/env bash
# bashbasicsbyvk_action_confirm_key.sh — the ONE "type this 6-digit number to continue" gate.
# ════════════════════════════════════════════════════════════════════════════
#  Shared by every action that must not happen by accident:
#    • Git Push           (bashbasicsbyvk_gitpush — every confirm + the force-push gate)
#    • Deleting locked items (bashbasicsbyvk_lock.sh, l-n / ul-n)
#
#  Usage (sourced):
#      action_confirm_key "<heading>" ["<detail line>" ...]   → 0 = number typed
#                                                                 correctly, 1 = cancelled (q / end of input),
#                                                                 2 = u (back: the question before)
#  Usage (run as a command, e.g. from another process):
#      bash bashbasicsbyvk_action_confirm_key.sh "<heading>" ["<detail line>" ...]; echo $?
#
#  A wrong or empty number does NOT cancel: "Wrong key entered, please re-enter
#  the following" and a NEW number is shown, as often as needed. Only u (back),
#  q or the end of input leave the gate (rc 2 / rc 1), so rc 1 = cancelled.
#  The function never exits the shell and never calls die — the caller decides
#  what a cancel means (abort, ...).
# ════════════════════════════════════════════════════════════════════════════

# Prints a fresh 6-digit number (100000-999999, never a leading zero).
_ack_new_key() {
  local k=""
  if command -v shuf >/dev/null 2>&1; then
    k="$(shuf -i 100000-999999 -n 1 2>/dev/null)"
  fi
  if ! [[ "$k" =~ ^[1-9][0-9]{5}$ ]]; then
    k="$(od -An -N4 -tu4 /dev/urandom 2>/dev/null | tr -d ' \n')"
    k=$(( 100000 + ${k:-$RANDOM$RANDOM} % 900000 ))
  fi
  printf '%s' "$k"
}

action_confirm_key() {
  local heading="${1:-This action cannot be undone.}"; shift 2>/dev/null
  local key typed line retry=0
  key="$(_ack_new_key)"

  echo
  echo "============================================================"
  echo "🔴  $heading"
  for line in "$@"; do echo "$line"; done
  echo "============================================================"
  echo
  local _WF_MUTE="${_WF_MUTE:-0}"
  _CM_BACKED=0
  while true; do
    if [ "$retry" = 1 ]; then
      echo "🔴  Wrong key entered, please re-enter the following:"
    else
      echo "Type this number exactly to continue:"
    fi
    echo
    echo "  $key"
    echo
    _CM_BACKED=0
    if [ "$retry" = 0 ] && [ -n "${BVK_WF_DIR:-}" ] && declare -F _wf_confirm >/dev/null 2>&1 && _wf_confirm play; then
      echo "OK: Confirmed by the workflow."; return 0
    fi
    _WF_MUTE=1                                                   # the number itself is never recorded
    if declare -F _bvk_read >/dev/null 2>&1; then                # inside the app
      _bvk_read typed "Confirmation number: " || { _WF_MUTE=0; [ "${_CM_BACKED:-0}" = 1 ] && { _CM_BACKED=0; return 2; }; return 1; }
    else                                                         # a tool that runs as its own process (gitpush): THE ask door, u = back (exit 4), q = no
      local _ack_rc=0
      typed="$(bashbasicsbyvk_ask "Confirmation number: " -b)" || _ack_rc=$?
      case "$_ack_rc" in
        0) ;;
        4) _WF_MUTE=0; return 2 ;;
        3) read -e -r -p "Confirmation number: " typed || { _WF_MUTE=0; return 1; } ;;   # bvk-read-ok: fallback of a broken install (no bashbasicsbyvk_ask)
        *) _WF_MUTE=0; return 1 ;;
      esac
    fi

    if [[ "$typed" == "$key" ]]; then
      echo "OK: Confirmation accepted."
      _WF_MUTE=0; [ -n "${BVK_WF_DIR:-}" ] && declare -F _wf_confirm >/dev/null 2>&1 && _wf_confirm record
      return 0
    fi
    key="$(_ack_new_key)"                                        # wrong or empty: a fresh number, ask again
    retry=1
    echo
  done
}

# Run directly (not sourced): behave as a command.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  action_confirm_key "$@"
  exit $?
fi
