open_help() {
  local HELP_FILE

  # Search the install prefix (when the package manager sets one), the user's home, /usr/local and /usr
  HELP_FILE="$(find "${PREFIX:-/nonexistent}" "$HOME/.local" /usr/local /usr -type f -name "bashbasicsbyvk_help.txt" 2>/dev/null | head -n 1)"

  if [ -z "$HELP_FILE" ] || [ ! -f "$HELP_FILE" ]; then
    echo "❌ bashbasicsbyvk_help.txt not found"
    return 1
  fi

  echo "📖 Opening command index: $HELP_FILE"

  _rf_view "$HELP_FILE"          # the machine's desktop opens it, or it is shown right here (a server, Docker, Cloud Shell ...)
}
