"""bashbasicsbyvk_colorpicker - the python door to THE colour picker (bashbasicsbyvk_colorpicker, the app's own picker: spectrum, hue bar, hex / rgb typed).

    import bashbasicsbyvk_colorpicker as cp

    color = cp.pick("Background color")                                # "#1E1E2E"; None when nothing was chosen
    color = cp.pick("Background color", initial="1e1e2e")              # start from this colour
    color = cp.pick("Text color", against="1e1e2e", against_name="background", role="text")   # shows the contrast with #1E1E2E live and a sample of the text
    r, g, b = cp.to_rgb(color)                                         # (30, 30, 46)

pick(what=None, initial=None, against=None, against_name=None, role=None, strict=False)
    what          what is being chosen, shown on the screen          initial       the colour to start from (3 or 6 hex digits, with or without #)
    against       a colour this one is read against: the contrast is shown live (4.5 : 1 is the least that stays readable)
    against_name  what that colour is called                        role          bg = the colour is a background, text = it is a text colour (needs against)
    strict        False: nothing chosen returns None.  True: nothing chosen raises EOFError.
The picker only picks: it never applies or refuses a colour.  The answer is always "#RRGGBB" in upper case.
Wrong arguments raise ValueError.  The picker is drawn on the terminal even when this process's stdin / stdout are pipes.
In the picker: arrows move on the spectrum (hue = the arrow keys turn the hue), hex 1e1e2e or rgb 30,30,46 type a colour, Enter uses it, u / q leave.
"""
import os
import sys

import bashbasicsbyvk_qbridge as _qb      # inside the app the question is asked by the app itself (see bashbasicsbyvk_qbridge.py)

CLI_NAME = "bashbasicsbyvk_colorpicker"


def _title_name():
    try:
        return os.path.basename(sys.argv[0]) or "your code"
    except (AttributeError, IndexError):
        return "your code"


def pick(what=None, initial=None, against=None, against_name=None, role=None, strict=False):
    """Open the picker; -> "#RRGGBB" (None = nothing chosen; EOFError with strict=True)."""
    cli = _qb.find_cli(__file__, CLI_NAME)
    if not (cli or _qb.active()):
        raise RuntimeError("bashbasicsbyvk is not installed: bashbasicsbyvk_colorpicker was not found")
    tail = []
    for flag, value in (("-t", what), ("-i", initial), ("-w", against), ("-n", against_name), ("-r", role)):
        if value is not None:
            tail += [flag, str(value)]
    tail += ["-f", _title_name()]
    try:
        rc, raw = _qb.run("colorpicker", tail, cli)
    except OSError as e:
        raise RuntimeError("the color picker could not be started: %s" % e)
    if rc == 0:
        return raw.decode("utf-8", "replace").strip()
    if rc in (130, -2):                               # Ctrl-C inside the picker: the same as at input()
        raise KeyboardInterrupt
    if rc == 64:
        raise ValueError("bashbasicsbyvk_colorpicker did not understand the arguments: initial / against must be 3 or 6 hex digits, role must be bg or text, "
                         "role and against_name need against  (what=%r initial=%r against=%r against_name=%r role=%r)" % (what, initial, against, against_name, role))
    if rc == 3:
        raise RuntimeError("the color picker is not installed (reinstall bashbasicsbyvk)")
    if strict:
        raise EOFError("no color was chosen")
    return None


def to_rgb(color):
    """'#1E1E2E' (or '1e1e2e', '#fff') -> (30, 30, 46)."""
    h = str(color).lstrip("#")
    if len(h) == 3:
        h = "".join(c * 2 for c in h)
    if len(h) != 6:
        raise ValueError("not a color: %r" % (color,))
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
