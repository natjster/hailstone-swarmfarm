#!/usr/bin/env python3
"""Runs the offline tests under Lua 5.5 through Python's lupa (pip install lupa), for a computer
without a `lua` on PATH, after a syntax check of every .lua file in addon/ and tests/.

    python tools/run_tests.py

Exit status 0 when every file compiles and every test passes.
"""

import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    try:
        from lupa import lua55 as lupa_mod
    except ImportError:
        sys.exit("error: needs lupa 2.x with Lua 5.5 (pip install lupa)")

    os.chdir(ROOT)
    lua = lupa_mod.LuaRuntime(unpack_returned_tuples=True)
    if "5.5" not in str(lua.eval("_VERSION")):
        sys.exit("error: expected Lua 5.5, got " + str(lua.eval("_VERSION")))

    compile_ = lua.eval('function(src, name) local f, err = load(src, "=" .. name, "t") return f ~= nil, err end')
    bad = 0
    files = 0
    for top in ("addon", "tests"):
        for dirpath, _, names in os.walk(top):
            for n in sorted(names):
                if not n.endswith(".lua"):
                    continue
                path = os.path.join(dirpath, n).replace("\\", "/")
                with open(path, "rb") as f:
                    src = f.read().decode("utf-8")
                files += 1
                ok, err = compile_(src, path)
                if not ok:
                    bad += 1
                    print("SYNTAX " + str(err))
    print("Syntax: %d files, %d with errors" % (files, bad))
    if bad:
        sys.exit(1)

    with open("tests/run_tests.lua", "rb") as f:
        runner = f.read().decode("utf-8")
    try:
        lua.execute(runner)
    except Exception as e:  # the runner raises when a test failed
        print(str(e))
        sys.exit(1)


if __name__ == "__main__":
    main()
