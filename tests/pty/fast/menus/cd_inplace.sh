#!/usr/bin/env bash
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
python3 -I "$ROOT/tests/pty/fast/menus/cd_inplace/pty_test.py" "$ROOT"
