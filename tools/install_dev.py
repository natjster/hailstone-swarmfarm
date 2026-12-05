#!/usr/bin/env python3
"""Copies addon/ into a Hailstone folder as the test script `swarmfarm-dev`.

    python tools/install_dev.py <hailstone-folder>
    (or set HAILSTONE_DIR and give no folder)

Then, in game: `/lua run swarmfarm-dev`. The test copy says "Loaded v<version>-dev" when it starts.
Stop it with `/swarmfarm unload`. If SwarmFarm is also installed through Add-ons, switch that one off
first: both copies claim /swarmfarm.

The test copy runs as a script put in by hand, which has every permission. Before publishing, install
the signed release through Add-ons to check SwarmFarm with only the permissions it asks for.

It goes in scripts/lua/ when the client has that folder (newer clients), else in scripts/. Each run
replaces the test copy completely, so files removed from addon/ go too. The add-on Hailstone
installed through Add-ons is never touched, and neither are SwarmFarm's saved settings.
"""

import argparse
import os
import re
import shutil
import sys

NAME = "swarmfarm-dev"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "addon")


def fail(msg):
    sys.exit("error: " + msg)


def main():
    p = argparse.ArgumentParser(description="Install addon/ as the test script swarmfarm-dev.")
    p.add_argument("hailstone", nargs="?", default=os.environ.get("HAILSTONE_DIR"),
                   help="the Hailstone folder (the one holding scripts/); default: $HAILSTONE_DIR")
    args = p.parse_args()
    if not args.hailstone:
        fail("give the Hailstone folder (the one holding scripts/), or set HAILSTONE_DIR")
    scripts = os.path.join(os.path.abspath(args.hailstone), "scripts")
    if not os.path.isdir(scripts):
        fail("there is no scripts folder there; is that the Hailstone folder?")
    if os.path.isdir(os.path.join(scripts, "lua")):
        scripts = os.path.join(scripts, "lua")
    if not os.path.isfile(os.path.join(SOURCE, "init.lua")):
        fail("addon/init.lua is missing; run this from a hailstone-swarmfarm checkout")

    dest = os.path.join(scripts, NAME)
    stage = dest + ".new"
    if os.path.exists(stage):
        shutil.rmtree(stage)
    shutil.copytree(SOURCE, stage, ignore=shutil.ignore_patterns(".*"))

    # Mark the copy, so its "Loaded v..." line says which SwarmFarm is running.
    constants = os.path.join(stage, "constants.lua")
    with open(constants, "rb") as f:
        text = f.read().decode("utf-8")
    text, n = re.subn(r'(M\.VERSION = ")([^"]+)(")', r'\g<1>\g<2>-dev\g<3>', text, count=1)
    if n != 1:
        shutil.rmtree(stage)
        fail("M.VERSION not found in addon/constants.lua")
    with open(constants, "wb") as f:
        f.write(text.encode("utf-8"))

    if os.path.exists(dest):
        shutil.rmtree(dest)
    os.replace(stage, dest)

    count = sum(len(files) for _, _, files in os.walk(dest))
    print("Installed %d files as scripts/%s%s" % (count, "lua/" if scripts.endswith("lua") else "", NAME))
    print("In game: /lua run " + NAME)


if __name__ == "__main__":
    main()
