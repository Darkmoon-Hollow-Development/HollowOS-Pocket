-- HollowOS service: everything the Map shows.
--   me        this computer's position: from GPS (gps.locate) or set by hand in the Map app
--   players   from an Advanced Peripherals Player Detector (playerDetector), if one is attached
--   beacons   other HollowOS computers sharing their position over rednet ("hollow_map")
--   waypoints saved places (in the config)

local cfg = hollow.config
local PROTOCOL = "hollow_map"
local PLAYERS_EVERY = 2
local GPS_EVERY = 60
local BEACON_EVERY = 10
local BEACON_TTL = 45

cfg.map = cfg.map or {}
local mc = cfg.map
mc.waypoints = mc.waypoints or {}   -- { { name, x, y, z, dim, colour } }
mc.dim = mc.dim or "minecraft:overworld"
if mc.share == nil then mc.share = true end

local map = {
  me = mc.home and { x = mc.home.x, y = mc.home.y, z = mc.home.z, source = "set" } or nil,
  players = {},  -- name -> { x, y, z, dim, health }
  beacons = {},  -- id -> { label, x, y, z, dim, seen, pocket }
  detector = nil,
}
hollow.map = map

local function changed() os.queueEvent("hollow_map") end

-- Short dimension names for lists.
function map.dimName(d)
  d = tostring(d or "?")
  local n = d:match(":(.+)$") or d
  n = n:gsub("_", " ")
  return n
end

-- Distance and compass direction from this computer.
function map.bearing(x, z)
  if not map.me then return nil end
  local dx, dz = x - map.me.x, z - map.me.z
  local dist = math.floor(math.sqrt(dx * dx + dz * dz) + 0.5)
  if dist < 2 then return dist, "here" end
  local ang = math.deg(math.atan2(dx, -dz)) % 360 -- 0 = north (-z), 90 = east (+x)
  local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
  return dist, dirs[math.floor((ang + 22.5) / 45) % 8 + 1]
end

function map.setHome(x, y, z, dim)
  mc.home = { x = x, y = y, z = z }
  if dim then mc.dim = dim end
  map.me = { x = x, y = y, z = z, source = "set" }
  hollow.saveConfig()
  changed()
end

function map.clearHome()
  mc.home = nil
  map.me = nil
  hollow.saveConfig()
  os.queueEvent("hollow_map_gps")
end

function map.addWaypoint(w)
  table.insert(mc.waypoints, w)
  hollow.saveConfig()
  changed()
end

function map.removeWaypoint(i)
  table.remove(mc.waypoints, i)
  hollow.saveConfig()
  changed()
end

-- Every marker to draw, in this dimension or all: { kind, name, x, y, z, dim, colour, info }
function map.markers()
  local list = {}
  if map.me then
    list[#list + 1] = { kind = "me", name = os.getComputerLabel() or "This computer", x = map.me.x, y = map.me.y,
      z = map.me.z, dim = mc.dim }
  end
  for _, w in ipairs(mc.waypoints) do
    list[#list + 1] = { kind = "waypoint", name = w.name, x = w.x, y = w.y, z = w.z, dim = w.dim or mc.dim, colour = w.colour }
  end
  for name, p in pairs(map.players) do
    list[#list + 1] = { kind = "player", name = name, x = p.x, y = p.y, z = p.z, dim = p.dim, health = p.health }
  end
  for id, b in pairs(map.beacons) do
    list[#list + 1] = { kind = b.pocket and "pocket" or "computer", name = b.label or ("#" .. id), x = b.x, y = b.y,
      z = b.z, dim = b.dim }
  end
  return list
end

-- Position sources -----------------------------------------------------------------

local function locate()
  if mc.home then return end
  if not gps then return end
  local x, y, z = gps.locate(2)
  if x then
    local was = map.me
    map.me = { x = math.floor(x), y = math.floor(y), z = math.floor(z), source = "gps" }
    if not was or was.x ~= map.me.x or was.z ~= map.me.z then changed() end
  end
end

local function pollPlayers()
  local det
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "playerDetector" then det = peripheral.wrap(n); map.detector = n; break end
  end
  if not det then
    if map.detector then map.detector = nil; map.players = {}; changed() end
    return
  end
  local ok, names = pcall(det.getOnlinePlayers)
  if not ok or type(names) ~= "table" then return end
  local now = {}
  for _, name in ipairs(names) do
    local ok2, p = pcall(det.getPlayerPos, name)
    if ok2 and type(p) == "table" and p.x then
      now[name] = { x = math.floor(p.x), y = math.floor(p.y or 0), z = math.floor(p.z), dim = p.dimension, health = p.health }
    end
  end
  map.players = now
  changed()
end

local function openModems()
  local any = false
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" then
      if not rednet.isOpen(n) then pcall(rednet.open, n) end
      any = true
    end
  end
  return any
end

local function beacon()
  if not mc.share or not map.me or not openModems() then return end
  rednet.broadcast({ type = "pos", label = os.getComputerLabel() or ("#" .. os.getComputerID()),
    x = map.me.x, y = map.me.y, z = map.me.z, dim = mc.dim, pocket = pocket ~= nil }, PROTOCOL)
end

-- Terrain: an Advanced Peripherals Geo Scanner on this computer (or turtle) fills in the ground
-- around it for the Map, and every HollowOS computer shares what it has.
local terrain = dofile(hollow.root .. "/lib/terrain.lua")(hollow)
local SCAN_EVERY = 20
mc.terrain = (mc.terrain ~= false)

local function scanner()
  for _, n in ipairs(peripheral.getNames()) do
    local t = peripheral.getType(n)
    if t == "geoScanner" or t == "geo_scanner" then return peripheral.wrap(n), n end
  end
end
map.scanner = function() return scanner() ~= nil end

local function shareChunks(keys)
  if #keys == 0 or not openModems() then return end
  -- in batches, so no single message is huge
  for i = 1, #keys, 32 do
    local part = {}
    for k = i, math.min(#keys, i + 31) do part[#part + 1] = keys[k] end
    rednet.broadcast({ type = "terrain", chunks = terrain.pack(part) }, PROTOCOL)
  end
end

local lastScanPos = nil
local function scan()
  local sc = scanner()
  if not sc then return end
  -- a turtle moves: find where it is now before scanning
  local x, y, z
  if turtle then
    x, y, z = gps.locate(1)
    if not x then return end
    x, y, z = math.floor(x), math.floor(y), math.floor(z)
  elseif map.me then
    x, y, z = map.me.x, map.me.y, map.me.z
  else return end
  -- a computer that hasn't moved only needs to look again now and then (things get built)
  local here = x .. "," .. y .. "," .. z
  if lastScanPos == here and math.random(6) > 1 then return end
  local r = mc.scanRadius or 16
  local ok, blocks, err = pcall(sc.scan, r)
  if (not ok or not blocks) and r > 8 then ok, blocks, err = pcall(sc.scan, 8); if ok and blocks then mc.scanRadius = 8 end end
  if not ok or type(blocks) ~= "table" then map.scanError = tostring(err or blocks); return end
  map.scanError = nil
  lastScanPos = here
  local changed = terrain.fromScan(mc.dim, x, y, z, blocks)
  shareChunks(changed)
end

-- Main --------------------------------------------------------------------------------
-- One timer drives everything and is re-armed after each round: gps.locate waits a couple of
-- seconds and swallows other events meanwhile, so separate timers could be lost.

local last = { players = -100, gps = -100, beacon = -100, scan = -100, save = os.clock() }
-- ask the others for the terrain they know
if openModems() then rednet.broadcast({ type = "terrain?" }, PROTOCOL) end
local tick = os.startTimer(0)
while true do
  local e, a, b, c = os.pullEvent()
  if e == "timer" and a == tick then
    local now = os.clock()
    if now - last.players >= PLAYERS_EVERY then
      last.players = now
      pollPlayers()
      for id, bc in pairs(map.beacons) do
        if now - bc.seen > BEACON_TTL then map.beacons[id] = nil; changed() end
      end
    end
    if now - last.beacon >= BEACON_EVERY then last.beacon = now; beacon() end
    if now - last.gps >= GPS_EVERY then last.gps = now; locate() end
    if mc.terrain and now - last.scan >= SCAN_EVERY then last.scan = now; pcall(scan) end
    if now - last.save >= 60 then last.save = now; pcall(terrain.save) end
    tick = os.startTimer(1)
  elseif e == "hollow_map_gps" then
    last.gps = -100
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" and b.type == "pos"
      and tonumber(b.x) and tonumber(b.z) and a ~= os.getComputerID() then
    map.beacons[a] = { label = tostring(b.label or ("#" .. a)), x = tonumber(b.x), y = tonumber(b.y) or 0,
      z = tonumber(b.z), dim = b.dim and tostring(b.dim) or nil, seen = os.clock(), pocket = b.pocket == true }
    changed()
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" and b.type == "terrain" and a ~= os.getComputerID() then
    terrain.merge(b.chunks)
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" and b.type == "terrain?" and a ~= os.getComputerID() then
    -- a computer that just started wants the map: send what we have (only if we scan ourselves,
    -- so a whole network doesn't answer at once)
    if scanner() then
      local keys = {}
      for k in pairs(terrain.chunks) do keys[#keys + 1] = k end
      shareChunks(keys)
    end
  elseif e == "playerJoin" or e == "playerLeave" or e == "playerChangedDimension"
      or e == "peripheral" or e == "peripheral_detach" then
    last.players = -100
  end
end
