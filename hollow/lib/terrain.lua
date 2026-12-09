-- HollowOS terrain: what the ground looks like from above, for the Map. Filled in by Advanced
-- Peripherals Geo Scanners (on this computer, on other HollowOS computers, and on turtles), one
-- 16x16 chunk at a time, and shared over rednet. Each chunk is 256 blit colours, row by row
-- (z, then x); a space is a column nobody has scanned yet.
-- Use: local terrain = dofile("/hollow/lib/terrain.lua")(hollow)
return function(hollow)
if hollow.terrain then return hollow.terrain end

local T = { chunks = {}, dirty = false, count = 0, ov = nil }
-- ov: a coarser map imported from Xaero's World Map or JourneyMap: { res = blocks per cell, dim, tiles = { ["rx,rz"] = string } },
-- one 512x512-block region per tile, (512/res)^2 colours. Scanned chunks are drawn over it.
hollow.terrain = T
local FILE = "/hollow/data/terrain.db"
local MAX_CHUNKS = 400 -- about 110K on disk at most

-- Block -> colour (blit). Only colours HollowOS's themes leave alone are used for the land, so a
-- map looks the same in every colour scheme.
local RULES = {
  { "lava", "1" }, { "water", "9" }, { "kelp", "9" }, { "seagrass", "9" }, { "bubble_column", "9" },
  { "blue_ice", "3" }, { "packed_ice", "3" }, { "ice", "3" },
  { "powder_snow", "0" }, { "snow", "0" },
  { "red_sand", "1" }, { "terracotta", "1" }, { "sandstone", "4" }, { "sand", "4" }, { "end_stone", "4" },
  { "maple_leaves", "e" }, { "leaves", "d" }, { "vine", "d" }, { "cactus", "d" }, { "lily_pad", "d" },
  { "grass_block", "5" }, { "moss", "5" }, { "mycelium", "a" }, { "grass", "5" }, { "fern", "5" }, { "flower", "5" },
  { "farmland", "c" }, { "podzol", "c" }, { "dirt", "c" }, { "mud", "c" }, { "rooted", "c" },
  { "log", "c" }, { "wood", "c" }, { "planks", "c" }, { "stripped", "c" }, { "crop", "5" }, { "wheat", "4" },
  { "netherrack", "e" }, { "nether_wart", "e" }, { "crimson", "e" }, { "warped", "9" }, { "magma", "1" },
  { "soul", "c" }, { "basalt", "7" }, { "blackstone", "7" }, { "obsidian", "7" }, { "deepslate", "7" },
  { "clay", "8" }, { "gravel", "8" }, { "stone", "8" }, { "andesite", "8" }, { "diorite", "8" },
  { "granite", "8" }, { "cobble", "8" }, { "tuff", "8" }, { "calcite", "0" }, { "ore", "8" },
  { "glass", "3" },
}
local DYES = { white = "0", orange = "1", magenta = "2", light_blue = "3", yellow = "4", lime = "5", pink = "6",
  gray = "7", light_gray = "8", cyan = "9", purple = "a", blue = "b", brown = "c", green = "d", red = "e", black = "f" }
local DYE_ORDER = { "light_gray", "light_blue", "white", "orange", "magenta", "yellow", "lime", "pink", "gray",
  "cyan", "purple", "blue", "brown", "green", "red", "black" }
local SKIP = { ["minecraft:air"] = true, ["minecraft:cave_air"] = true, ["minecraft:void_air"] = true,
  ["minecraft:light"] = true, ["minecraft:barrier"] = true, ["minecraft:structure_void"] = true }

local cache = {}
function T.colourOf(name)
  if cache[name] then return cache[name] end
  local n = name:lower():gsub("^[^:]+:", "")
  local out = nil
  -- dyed blocks (wool, concrete, terracotta, glass...) take their dye's colour
  for _, dye in ipairs(DYE_ORDER) do
    if n:sub(1, #dye + 1) == dye .. "_" then out = DYES[dye]; break end
  end
  if not out then
    for _, r in ipairs(RULES) do
      if r[2] and n:find(r[1], 1, true) then out = r[2]; break end
    end
  end
  out = out or "7" -- anything else: built things, mostly
  cache[name] = out
  return out
end

local function key(dim, cx, cz) return (dim or "minecraft:overworld") .. "|" .. cx .. "," .. cz end
local BLANK = string.rep(" ", 256)

function T.load()
  local f = fs.open(FILE, "r")
  if not f then return end
  local t = textutils.unserialize(f.readAll() or "")
  f.close()
  if type(t) == "table" then
    T.chunks = t
    T.count = 0
    for _ in pairs(t) do T.count = T.count + 1 end
  end
end

function T.save()
  if not T.dirty then return end
  T.dirty = false
  local data = textutils.serialize(T.chunks, { compact = true })
  if fs.getFreeSpace("/hollow/data") < #data + 50000 and not fs.exists(FILE) then return end
  local f = fs.open(FILE, "w")
  if f then f.write(data); f.close() end
end

-- Keep the store small: drop the chunks farthest from (x, z)
local function trim(dim, x, z)
  if T.count <= MAX_CHUNKS then return end
  local list = {}
  for k in pairs(T.chunks) do
    local d, cx, cz = k:match("^(.-)|(%-?%d+),(%-?%d+)$")
    local dist = (d == dim) and ((tonumber(cx) * 16 - x) ^ 2 + (tonumber(cz) * 16 - z) ^ 2) or math.huge
    list[#list + 1] = { k = k, d = dist }
  end
  table.sort(list, function(a, b) return a.d > b.d end)
  for i = 1, T.count - MAX_CHUNKS do T.chunks[list[i].k] = nil end
  T.count = MAX_CHUNKS
end

local function fromOverview(dim, x, z)
  local ov = T.ov
  if not ov or (ov.dim or "minecraft:overworld") ~= (dim or "minecraft:overworld") then return nil end
  local rx, rz = math.floor(x / 512), math.floor(z / 512)
  local tile = ov.tiles[rx .. "," .. rz]
  if not tile then return nil end
  local n = 512 / ov.res
  local i = math.floor((z - rz * 512) / ov.res) * n + math.floor((x - rx * 512) / ov.res) + 1
  local ch = tile:sub(i, i)
  if ch == " " or ch == "" then return nil end
  return ch
end

-- The colour at world x, z (nil when unknown)
function T.at(dim, x, z)
  x, z = math.floor(x), math.floor(z)
  local cx, cz = math.floor(x / 16), math.floor(z / 16)
  local c = T.chunks[key(dim, cx, cz)]
  if c then
    local i = (z - cz * 16) * 16 + (x - cx * 16) + 1
    local ch = c:sub(i, i)
    if ch ~= " " then return ch end
  end
  return fromOverview(dim, x, z)
end

function T.known() return T.count > 0 or T.ov ~= nil end

-- Import a map made by tools/journeymap.py (a .hmap file). Returns the number of regions, or nil and why.
local OVFILE = "/hollow/data/overview.hmap"
local function decode(rle)
  local out = {}
  for ch, n in rle:gmatch("(.)(%d+),") do out[#out + 1] = string.rep(ch, tonumber(n)) end
  return table.concat(out)
end
function T.loadOverview(text, keep)
  local t = textutils.unserialize(text or "")
  if type(t) ~= "table" or t.format ~= "hollow-map" or type(t.tiles) ~= "table" then return nil, "That isn't a HollowOS map file (.hmap)" end
  local tiles, n = {}, 0
  for k, rle in pairs(t.tiles) do tiles[k] = decode(rle); n = n + 1 end
  T.ov = { res = t.res or 8, dim = t.dim, tiles = tiles, name = t.name }
  if keep then
    local dir = dofile("/hollow/lib/disks.lua").place("data", #text, false) or "/hollow/data"
    local path = dir .. "/overview.hmap"
    if hollow.config.map and hollow.config.map.overview and fs.exists(hollow.config.map.overview) then fs.delete(hollow.config.map.overview) end
    local f = fs.open(path, "w")
    if f then f.write(text); f.close() end
    hollow.config.map = hollow.config.map or {}
    hollow.config.map.overview = path
    hollow.saveConfig()
  end
  os.queueEvent("hollow_map")
  return n
end
function T.dropOverview()
  local p = hollow.config.map and hollow.config.map.overview
  if p and fs.exists(p) then fs.delete(p) end
  if hollow.config.map then hollow.config.map.overview = nil; hollow.saveConfig() end
  T.ov = nil
  os.queueEvent("hollow_map")
end

-- Put columns in: cols = { [x .. "," .. z] = blit colour } in world coordinates.
-- Returns the keys of the chunks that changed, for sharing.
function T.put(dim, cols)
  local byChunk = {}
  for k, col in pairs(cols) do
    local x, z = k:match("^(%-?%d+),(%-?%d+)$")
    x, z = tonumber(x), tonumber(z)
    local cx, cz = math.floor(x / 16), math.floor(z / 16)
    local ck = key(dim, cx, cz)
    byChunk[ck] = byChunk[ck] or {}
    byChunk[ck][(z - cz * 16) * 16 + (x - cx * 16) + 1] = col
  end
  local changed = {}
  local lx, lz = 0, 0
  for ck, set in pairs(byChunk) do
    local old = T.chunks[ck]
    if not old then T.count = T.count + 1 end
    local t = {}
    local src = old or BLANK
    for i = 1, 256 do t[i] = set[i] or src:sub(i, i) end
    local new = table.concat(t)
    if new ~= old then T.chunks[ck] = new; changed[#changed + 1] = ck; T.dirty = true end
    local _, cx, cz = ck:match("^(.-)|(%-?%d+),(%-?%d+)$")
    lx, lz = tonumber(cx) * 16, tonumber(cz) * 16
  end
  trim(dim, lx, lz)
  if #changed > 0 then os.queueEvent("hollow_map") end
  return changed
end

-- A Geo Scanner's scan(radius) result, taken at world position (ox, oy, oz): the highest solid
-- block in each column becomes that column's colour.
function T.fromScan(dim, ox, oy, oz, blocks)
  local top = {}
  for _, b in ipairs(blocks or {}) do
    if type(b) == "table" and b.name and not SKIP[b.name] then
      local k = (ox + b.x) .. "," .. (oz + b.z)
      local t = top[k]
      if not t or b.y > t.y then top[k] = { y = b.y, name = b.name } end
    end
  end
  local cols = {}
  for k, t in pairs(top) do cols[k] = T.colourOf(t.name) end
  return T.put(dim, cols)
end

-- Chunks by key, for sending to other computers
function T.pack(keys)
  local out = {}
  for _, k in ipairs(keys) do out[k] = T.chunks[k] end
  return out
end

-- Chunks from another computer: known columns overwrite, unknown ones keep ours
function T.merge(packed)
  local any = false
  for k, s in pairs(packed or {}) do
    if type(k) == "string" and type(s) == "string" and #s == 256 then
      local old = T.chunks[k]
      local new = s
      if old then
        local t = {}
        for i = 1, 256 do
          local c = s:sub(i, i)
          t[i] = (c == " ") and old:sub(i, i) or c
        end
        new = table.concat(t)
      else T.count = T.count + 1 end
      if new ~= old then T.chunks[k] = new; any = true; T.dirty = true end
    end
  end
  if any then os.queueEvent("hollow_map") end
  return any
end

function T.clear()
  T.chunks, T.count, T.dirty = {}, 0, true
  T.save()
  os.queueEvent("hollow_map")
end

T.load()
do
  local p = hollow.config.map and hollow.config.map.overview
  local f = p and fs.open(p, "r")
  if f then local text = f.readAll(); f.close(); pcall(T.loadOverview, text, false) end
end
return T
end
