"""Runs the addon under Lua 5.1 with a fake game client. Needs: pip install lupa
The import string is made by GoodBot's own export code (GOODBOT, default C:/project/GoodBot)."""
import base64, json, os, subprocess, zlib
from pathlib import Path
from lupa import lua51

here = Path(__file__).resolve().parent
addon = here.parent / "GoodLoot"
goodbot = os.environ.get("GOODBOT", "C:/project/GoodBot")
rows = [dict(player=p, **{"class": c}, itemID=str(i)) for p, c, i in [
    ("cline", "warrior", 100), ("Ada Vale", "mage", 100), ("savagerandy", "rogue", 100),
    ("Ghost", "priest", 101), ("Ada Vale", "mage", 102), ("Dup", "druid", 103), ("ÉLan", "druid", 104)]]
export = subprocess.run(
    ["node", "-e", "const r=require('./functions/reserves.js');process.stdout.write(r.gargulExport({id:'goodbot-42'},JSON.parse(process.argv[1])))", json.dumps(rows)],
    cwd=goodbot, capture_output=True, text=True, check=True).stdout

lua = lua51.LuaRuntime(encoding="latin-1", unpack_returned_tuples=True)
raw = lambda s: s.encode("latin-1")
def to_lua(v):
    if isinstance(v, dict): return lua.table_from({k: to_lua(x) for k, x in v.items()})
    if isinstance(v, list): return lua.table_from([to_lua(x) for x in v])
    return v.encode("utf-8").decode("latin-1") if isinstance(v, str) else v
g = lua.globals()
g.py_b64 = lambda s: base64.b64decode(raw(s), validate=True).decode("latin-1")
g.py_inflate = lambda s: zlib.decompress(raw(s)).decode("latin-1")
g.py_json = lambda s: to_lua(json.loads(raw(s).decode("utf-8")))
g.EXPORT = export
lua.execute((here / "client.lua").read_bytes().decode("latin-1"))
ns = lua.table()
load = lua.eval("function(src, name, ns) return assert(loadstring(src, name))('GoodLoot', ns) end")
for line in (addon / "GoodLoot.toc").read_text().splitlines():
    if line.strip().endswith(".lua"):
        load((addon / line.strip()).read_bytes().decode("latin-1"), "@" + line.strip(), ns)
g.ns = ns
lua.execute((here / "tests.lua").read_bytes().decode("latin-1"))
