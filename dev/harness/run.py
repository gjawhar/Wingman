"""Runs harness/test.lua against Wingman/core.lua with a real Lua (lupa).

    pip3 install lupa
    python3 harness/run.py
"""
import os
import sys

try:
    import lupa.lua54 as lupa   # the radio runs Lua 5.4; plain `import lupa` is 5.5
except ImportError:
    import lupa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(os.path.join(ROOT, "Wingman"))
lua = lupa.LuaRuntime(unpack_returned_tuples=True)
test = open(os.path.join(ROOT, "harness", "test.lua"), encoding="utf-8").read()
try:
    lua.execute(test)
except lupa.LuaError as e:
    print(e)
    sys.exit(1)
