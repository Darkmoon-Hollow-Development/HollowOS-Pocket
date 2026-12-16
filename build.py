"""Bundles the hollow/ folder into a single installer.lua for CC: Tweaked."""
import os, re

ROOT = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(ROOT, "hollow")

def long_string(s):
    level = 0
    while ("]" + "=" * level + "]") in s:
        level += 1
    eq = "=" * level
    return f"[{eq}[\n{s}]{eq}]"

files = []
for dirpath, _, names in sorted(os.walk(SRC)):
    for n in sorted(names):
        full = os.path.join(dirpath, n)
        rel = "hollow/" + os.path.relpath(full, SRC).replace(os.sep, "/")
        if rel.startswith("hollow/data/"):
            continue
        files.append((rel, open(full, encoding="latin-1").read()))
files.append(("startup.lua", open(os.path.join(ROOT, "startup.lua"), encoding="latin-1").read()))

# The compact copies (dist/): the same code without comments, indentation or spare spaces, on the same
# lines (tools/minify.py), and only the latest releases in the changelog. They're what gets installed:
# a ComputerCraft computer only has about 1 MB.
import sys, shutil
sys.path.insert(0, os.path.join(ROOT, "tools"))
from minify import minify
KEEP_RELEASES = 15
def trim_changelog(text):
    starts = [m.start() for m in re.finditer(r"\n  \{\n    version = ", text)]
    if len(starts) <= KEEP_RELEASES: return text
    return text[:starts[KEEP_RELEASES]] + "\n}\n"
def compact(rel, data):
    if rel == "hollow/lib/changelog.lua": data = trim_changelog(data)
    return minify(data) if rel.endswith(".lua") else data
dist = [(rel, compact(rel, d)) for rel, d in files]
DIST = os.path.join(ROOT, "dist")
if os.path.isdir(DIST): shutil.rmtree(DIST)
for rel, d in dist:
    full = os.path.join(DIST, rel)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    open(full, "w", encoding="latin-1", newline="\n").write(d)
print("dist: %d KB -> %d KB" % (sum(len(d) for _, d in files) // 1024, sum(len(d) for _, d in dist) // 1024))

# an edition (HollowOS Pocket) has hollow/profile.lua with its own name and version
PROFILE = os.path.join(SRC, "profile.lua")
prof = open(PROFILE).read() if os.path.exists(PROFILE) else ""
NAME = (re.search(r'name\s*=\s*"([^"]+)"', prof) or [None, "HollowOS"])[1]
DISPLAY_FILE = os.path.join(ROOT, "hollow-display.lua")
display_src = open(DISPLAY_FILE, encoding="latin-1").read() if os.path.exists(DISPLAY_FILE) else ""

version = (re.search(r'version\s*=\s*"([^"]+)"', prof) or re.search(r'local VERSION = "([^"]+)"', open(os.path.join(SRC, "boot.lua")).read())).group(1)

body = ",\n".join(f'  {{ path = "{p}", data = {long_string(d)} }}' for p, d in dist)

installer = f'''-- {NAME} {version} installer  |  Darkmoon Hollow Development
-- Usage:  installer            install or update HollowOS
--         installer display    set this computer up as a HollowOS Display (remote monitors)
--         installer uninstall  remove HollowOS (keeps your other files)

local VERSION = "{version}"
local FILES = {{
{body}
}}

local DISPLAY = {long_string(display_src)}

local args = {{ ... }}
local function col(c) if term.isColour() then term.setTextColour(c) end end

if term.isColour() then
  term.setPaletteColour(colours.purple, 0x8656F3)
  term.setPaletteColour(colours.lightBlue, 0xBFD3FF)
end
term.clear(); term.setCursorPos(1, 1)
col(colours.purple); print("Darkmoon Hollow")
col(colours.lightBlue); print("{NAME} " .. VERSION .. " installer")
col(colours.white); print()

local function keepStartup(marker)
  if fs.exists("/startup.lua") then
    local f = fs.open("/startup.lua", "r"); local s = f.readAll(); f.close()
    if not s:find(marker, 1, true) then
      if fs.exists("/startup.old.lua") then fs.delete("/startup.old.lua") end
      fs.move("/startup.lua", "/startup.old.lua")
      col(colours.lightGrey); print("Your old startup.lua was saved as startup.old.lua")
    end
  end
end

if args[1] == "display" then
  print("This sets up HollowOS Display: this computer shows the status boards a HollowOS computer sends it, on its own monitors. It needs a wireless or ender modem.")
  write("Install? (y/n) ")
  if read():lower():sub(1, 1) ~= "y" then print("Cancelled."); return end
  keepStartup("hollow-display")
  local f = fs.open("/hollow-display.lua", "w"); f.write(DISPLAY); f.close()
  f = fs.open("/startup.lua", "w"); f.write('shell.run("/hollow-display.lua")\\n'); f.close()
  col(colours.lime); print("HollowOS Display installed.")
  col(colours.white)
  write("Start it now? (y/n) ")
  if read():lower():sub(1, 1) == "y" then shell.run("/hollow-display.lua") end
  return
end

if args[1] == "uninstall" then
  write("Remove HollowOS from this computer? (y/n) ")
  if read():lower():sub(1, 1) ~= "y" then print("Cancelled."); return end
  fs.delete("/hollow")
  if fs.exists("/startup.lua") then
    local f = fs.open("/startup.lua", "r"); local s = f.readAll(); f.close()
    if s:find("hollow/boot.lua", 1, true) then fs.delete("/startup.lua") end
  end
  if fs.exists("/startup.old.lua") and not fs.exists("/startup.lua") then fs.move("/startup.old.lua", "/startup.lua") end
  col(colours.lime); print("HollowOS removed. Reboot to finish.")
  return
end

if not term.isColour() then
  col(colours.white)
  print("HollowOS needs an Advanced Computer (gold).")
  return
end

local updating = fs.exists("/hollow/boot.lua")
print(updating and "This updates HollowOS. Your settings and password are kept."
               or "This installs HollowOS and makes it start when the computer boots.")
write((updating and "Update" or "Install") .. "? (y/n) ")
if read():lower():sub(1, 1) ~= "y" then print("Cancelled."); return end

-- keep an existing, non-HollowOS startup program
keepStartup("hollow/boot.lua")
-- an old update's backup and leftover downloads only take up disk space
for _, p in ipairs({{ "/hollow/.backup", "/hollow/.update" }}) do if fs.exists(p) then fs.delete(p) end end

local w = term.getSize()
local _, y = term.getCursorPos()
for i, file in ipairs(FILES) do
  local f = fs.open("/" .. file.path, "w")
  f.write(file.data)
  f.close()
  term.setCursorPos(1, y)
  term.clearLine()
  col(colours.lightGrey)
  write(("[%d/%d] %s"):format(i, #FILES, file.path):sub(1, w))
end
fs.makeDir("/hollow/data")
print(); print()
col(colours.lime); print("{NAME} " .. VERSION .. " installed.")
col(colours.white)
write("Reboot now? (y/n) ")
if read():lower():sub(1, 1) == "y" then os.reboot() end
'''

# manifest.lua: what the updater compares against (repo root)
import hashlib
def entry(rel, data, small):
    # path/size/sha256: the file as it is (what older HollowOS versions download);
    # dpath/dsize/dsha256: its compact copy in dist/ (what's installed now)
    b, c = data.encode("latin-1"), small.encode("latin-1")
    return '    { path = "%s", size = %d, sha256 = "%s", dpath = "dist/%s", dsize = %d, dsha256 = "%s" },' % (
        rel, len(b), hashlib.sha256(b).hexdigest(), rel, len(c), hashlib.sha256(c).hexdigest())
manifest = ["-- HollowOS update manifest. Made by build.py; don't edit by hand.", "{",
            '  version = "%s",' % version, "  files = {"]
for (p, d), (_, small) in zip(files, dist):
    manifest.append(entry(p, d, small))
manifest.append("  },")
if display_src:
    db = display_src.encode("latin-1")
    manifest.append('  display = { path = "hollow-display.lua", size = %d, sha256 = "%s" },' % (len(db), hashlib.sha256(db).hexdigest()))
manifest.append("}")
open(os.path.join(ROOT, "manifest.lua"), "w", encoding="latin-1").write("\n".join(manifest) + "\n")

out = os.path.join(ROOT, "installer.lua")
open(out, "w", encoding="latin-1").write(installer)
print(f"wrote {out}: {len(files)} files, {len(installer)} bytes")

# the app store's index (store/index.lua): every app in store/apps with its size and SHA-256
STORE = os.path.join(ROOT, "store")
STORE_META = {
    "snake": ("Snake", "The classic: eat, grow, don't hit yourself. Arrow keys, WASD or tap.", "~o", "lime", "black"),
    "bigclock": ("Big Clock", "The time in big digits, Minecraft or real. Great on a monitor.", "12", "cyan", "black"),
    "dice": ("Dice", "Roll a d6, d20, 2d6 or d100, or flip a coin.", "::", "white", "black"),
    "2048": ("2048", "Slide the tiles and join matching numbers. Reach 2048!", "20", "orange", "black"),
    "minesweeper": ("Minesweeper", "Clear the field without hitting a mine. Right-click to flag.", "*F", "gray", "white"),
}
if os.path.isdir(os.path.join(STORE, "apps")):
    idx = ["-- HollowOS app store index. Made by build.py; don't edit by hand.", "{"]
    for n in sorted(os.listdir(os.path.join(STORE, "apps"))):
        if not n.endswith(".lua"): continue
        aid = n[:-4]
        data = open(os.path.join(STORE, "apps", n), "rb").read()
        name, desc, icon, bg, fg = STORE_META.get(aid, (aid.title(), "", "??", "gray", "white"))
        idx.append('  { id = "%s", name = "%s", desc = "%s", icon = "%s", bg = "%s", fg = "%s", path = "store/apps/%s", size = %d, sha256 = "%s" },'
                   % (aid, name, desc, icon, bg, fg, n, len(data), hashlib.sha256(data).hexdigest()))
    idx.append("}")
    open(os.path.join(STORE, "index.lua"), "w").write("\n".join(idx) + "\n")
    print("wrote store/index.lua")

# CHANGELOG.md, from the in-game changelog (hollow/lib/changelog.lua)
try:
    from lupa import LuaRuntime
    log = LuaRuntime().execute(open(os.path.join(ROOT, "hollow/lib/changelog.lua"), encoding="latin-1").read())
    out = [f"# {NAME} changelog", "",
           f"The same changelog is in {NAME} itself: open **Changes** (What's New). It also",
           "opens by itself the first time a computer starts after an update.", "",
           "The in-game version is `hollow/lib/changelog.lua`; add each release there (newest first) and this",
           "file is regenerated from it by `build.py`.", ""]
    for i in range(1, len(log) + 1):
        rel = log[i]
        out += [f"## {rel.version}", "", "### Summary", "", rel.summary, ""]
        for name, key in (("Added", "added"), ("Changed", "changed"), ("Removed", "removed")):
            out += [f"### {name}", ""]
            items = rel[key]
            if not items or len(items) == 0:
                out += ["- Nothing.", ""]
                continue
            for j in range(1, len(items) + 1):
                out += [f"- **{items[j][1]}**", f"  - {items[j][2]}"]
            out.append("")
    open(os.path.join(ROOT, "CHANGELOG.md"), "w").write("\n".join(out).rstrip() + "\n")
    print("wrote CHANGELOG.md")
except ImportError:
    print("lupa not installed: CHANGELOG.md not regenerated")
