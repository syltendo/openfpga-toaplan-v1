#!/usr/bin/env python3
"""No-autostart regression guard (Syl, 2026-12-27).

"Retire le bypass partout, garde Start Stage": changing
Start Stage/Loop reboots to the original warning/title and
the player coins and starts by hand. No Down/Coin/Start
sequence may ever be injected on joy0/joy1 again, in any
game or alternative. This replaces the old
tb_truxton_autostart unit test: the module is deleted, and
this guard fails if it (or any joy injection) comes back.

Run: python3 sim/check_no_autostart.py
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
errors = []


def check(cond, what):
    print(("ok   " if cond else "FAIL ") + what)
    if not cond:
        errors.append(what)


check(not (ROOT / "hdl/truxton_autostart.v").exists(),
      "hdl/truxton_autostart.v is deleted")
check(not (ROOT / "sim/tb_truxton_autostart.v").exists(),
      "sim/tb_truxton_autostart.v is deleted")

top = (ROOT / "hdl/truxton_top.v").read_text()
check("truxton_autostart" not in top,
      "no truxton_autostart instance in truxton_top")
check("autostart_inject" not in top,
      "no autostart_inject signal in truxton_top")
check(re.search(r"joy0_final\s*=\s*joy0_core\s*;", top) is not None,
      "joy0 reaches the game uninjected (joy0_final = joy0_core)")
check(re.search(r"\.joy1\s*\(\s*joy1_core\s*\)", top) is not None,
      "joy1 reaches the game uninjected")
check(not re.search(r"joy[01][^\n]*\|\s*\w*inject", top),
      "no inject mask ORed into joy0/joy1")
# The reboot on a Stage/Loop change must stay: it is what
# makes the chosen stage apply at the next manual start.
check("truxton_reset u_reset" in top and "stage_loop_watch" in top,
      "Stage/Loop change still reboots via truxton_reset")

for rel in ("syn/pocket.qsf", "sim/Makefile"):
    text = (ROOT / rel).read_text()
    check("truxton_autostart" not in text,
          f"no truxton_autostart reference in {rel}")

# No other HDL file may define or instantiate an autostart.
for path in sorted((ROOT / "hdl").glob("*.v")):
    text = path.read_text()
    check("module truxton_autostart" not in text
          and "truxton_autostart " not in text,
          f"no autostart module/instance in hdl/{path.name}")

if errors:
    print(f"FAIL check_no_autostart: {len(errors)} errors")
    sys.exit(1)
print("PASS check_no_autostart")
