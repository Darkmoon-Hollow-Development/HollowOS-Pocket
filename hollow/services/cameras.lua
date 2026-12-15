-- HollowOS service: Hollow Cameras.
-- Finds every camera connected to this computer (peripheral type "hollow_camera": anything with
-- getFrame and getEntities), raises motion alerts, and lets other HollowOS computers with the same
-- share code (a pocket, another base computer) watch and turn these cameras over rednet.
--
-- The camera's Lua methods: getFrame(w, h) -> rows of blit colours, getEntities(), getInfo(),
-- getName() / setName(name), getRotation() -> yaw, pitch, zoom, setRotation(yaw, pitch), setZoom(z),
-- getFacing(), getId(). Event: camera_motion (peripheral, camera name, kind, entity name, distance).
--
-- Camera Screens (peripheral type "hollow_camera_screen": anything with setCamera) show a camera's
-- real in-game picture, drawn by the mod on the player's game. HollowOS only chooses what they
-- show: setCamera(cameraId or nil), getCamera() -> cameraId, getName() / setName(name).

local PROTOCOL = "hollow_cam"
local LIST_EVERY = 30   -- seconds between asking the network which cameras it has
local FORGET = 95       -- seconds before a computer that stopped answering is dropped
local WAIT = 2          -- seconds to wait for another computer to answer

local cfg = hollow.config
cfg.cameras = cfg.cameras or {}
local cc = cfg.cameras
-- players alert; mobs are only logged (like the radar)
if cc.alerts == nil then cc.alerts = { player = true } end
if cc.sharp == nil then cc.sharp = true end

local cams = { list = {}, screens = {}, remote = {}, log = {}, updated = nil }
hollow.cameras = cams

local KINDS = { player = "Player", hostile = "Hostile mob", passive = "Animal", item = "Item" }
cams.KINDS = KINDS
-- what a computer on the network may ask a camera to do
local ALLOWED = { getFrame = true, getEntities = true, getInfo = true, getRotation = true, getName = true,
  setRotation = true, setZoom = true, setName = true, getFacing = true, getId = true,
  setCamera = true, getCamera = true }

local function has(methods, m) for _, x in ipairs(methods) do if x == m then return true end end end
local function code() return cfg.share and cfg.share.code end
function cams.networkReady() return code() ~= nil and code() ~= "" end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

local function send(to, msg)
  if not cams.networkReady() or not openModems() then return false end
  msg.code, msg.from = code(), os.getComputerID()
  if to then rednet.send(to, msg, PROTOCOL) else rednet.broadcast(msg, PROTOCOL) end
  return true
end

local function find()
  local out, screens = {}, {}
  for _, n in ipairs(peripheral.getNames()) do
    local m = peripheral.getMethods(n) or {}
    if has(m, "getFrame") and has(m, "getEntities") then
      local ok, info = pcall(peripheral.call, n, "getInfo")
      info = (ok and type(info) == "table") and info or {}
      if info.id == nil and has(m, "getId") then
        local ok2, id = pcall(peripheral.call, n, "getId")
        if ok2 then info.id = id end
      end
      out[#out + 1] = { name = n, label = tostring(info.name or n), info = info }
    elseif has(m, "setCamera") then
      local ok, nm = pcall(peripheral.call, n, "getName")
      local ok2, showing = pcall(peripheral.call, n, "getCamera")
      screens[#screens + 1] = { name = n, label = tostring(ok and nm or n), showing = ok2 and showing or nil }
    end
  end
  table.sort(out, function(a, b) return a.label:lower() < b.label:lower() end)
  table.sort(screens, function(a, b) return a.label:lower() < b.label:lower() end)
  return out, screens
end

local function brief()
  local t = {}
  for _, c in ipairs(cams.list) do t[#t + 1] = { name = c.name, label = c.label, info = c.info } end
  local sc = {}
  for _, c in ipairs(cams.screens) do sc[#sc + 1] = { name = c.name, label = c.label, showing = c.showing } end
  return t, sc
end

function cams.refresh()
  cams.list, cams.screens = find()
  cams.updated = os.clock()
  os.queueEvent("hollow_cameras")
end

-- Every camera this computer can watch: its own, then the network's.
-- Each: { key, name, label, src (computer id, nil for here), from (computer label), info }
function cams.all()
  local out = {}
  for _, c in ipairs(cams.list) do
    out[#out + 1] = { key = "here/" .. c.name, name = c.name, label = c.label, info = c.info }
  end
  local ids = {}
  for id in pairs(cams.remote) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local r = cams.remote[id]
    for _, c in ipairs(r.cams or {}) do
      out[#out + 1] = { key = id .. "/" .. c.name, name = c.name, label = c.label, src = id, from = r.label, info = c.info }
    end
  end
  return out
end

-- Every Camera Screen: here, then the network's. Each: { key, name, label, src, from, showing }
function cams.allScreens()
  local out = {}
  for _, c in ipairs(cams.screens) do out[#out + 1] = { key = "here/" .. c.name, name = c.name, label = c.label, showing = c.showing } end
  local ids = {}
  for id in pairs(cams.remote) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local r = cams.remote[id]
    for _, c in ipairs(r.screens or {}) do
      out[#out + 1] = { key = id .. "/" .. c.name, name = c.name, label = c.label, src = id, from = r.label, showing = c.showing }
    end
  end
  return out
end

-- A camera's id for Camera Screens (the mod's id, or nil if this camera doesn't have one)
function cams.idOf(cam)
  if cam.info and cam.info.id ~= nil then return cam.info.id end
  local ok, id = cams.call(cam, "getId")
  if ok and id ~= nil then cam.info = cam.info or {}; cam.info.id = id; return id end
end

-- Shows a camera (or nothing, cam = nil) on a Camera Screen
function cams.show(screen, cam)
  local id = nil
  if cam then
    id = cams.idOf(cam)
    if id == nil then return false, "this camera has no id (update the Hollow Cameras mod)" end
  end
  local ok, err = cams.call(screen, "setCamera", id)
  if ok then
    screen.showing = id
    if not screen.src then cams.refresh() end
  end
  return ok, err
end

-- Calls a camera's method, here or on another computer. Returns ok, result...
-- For another computer this waits up to WAIT seconds; any other events that arrive meanwhile are
-- put back in the queue, so clicks and timers aren't lost.
local nextId = 0
function cams.call(cam, method, ...)
  if not cam.src then
    return pcall(peripheral.call, cam.name, method, ...)
  end
  nextId = nextId + 1
  local myId = nextId
  if not send(cam.src, { op = "call?", name = cam.name, method = method, args = table.pack(...), id = myId }) then
    return false, "Set the same share code (Network) on both computers to watch cameras over the network"
  end
  local timer = os.startTimer(WAIT)
  local held = {}
  local result
  while true do
    local ev = table.pack(os.pullEventRaw())
    if ev[1] == "rednet_message" and ev[4] == PROTOCOL and type(ev[3]) == "table" and ev[3].op == "call"
      and ev[3].id == myId and ev[2] == cam.src then
      local m = ev[3]
      result = { m.ok, table.unpack(m.result or {}, 1, m.result and m.result.n or 0) }
      result.n = 1 + (m.result and m.result.n or 0)
      break
    elseif ev[1] == "timer" and ev[2] == timer then
      result = { false, "no answer from " .. ((cams.remote[cam.src] or {}).label or ("computer " .. cam.src)), n = 2 }
      break
    elseif ev[1] == "terminate" then
      held[#held + 1] = ev
      result = { false, "stopped", n = 2 }
      break
    else
      held[#held + 1] = ev
    end
  end
  os.cancelTimer(timer)
  for _, ev in ipairs(held) do os.queueEvent(table.unpack(ev, 1, ev.n)) end
  return table.unpack(result, 1, result.n)
end

-- Turns a camera by yaw/pitch degrees and changes zoom by a factor. Returns the new yaw, pitch, zoom.
function cams.turn(cam, dyaw, dpitch, zoomBy)
  local ok, yaw, pitch, zoom = cams.call(cam, "getRotation")
  if not ok then return nil, yaw end
  yaw, pitch, zoom = tonumber(yaw) or 0, tonumber(pitch) or 0, tonumber(zoom) or 1
  if (dyaw or 0) ~= 0 or (dpitch or 0) ~= 0 then
    local ok2, y2, p2 = cams.call(cam, "setRotation", yaw + (dyaw or 0), pitch + (dpitch or 0))
    if ok2 then yaw, pitch = tonumber(y2) or yaw + (dyaw or 0), tonumber(p2) or pitch + (dpitch or 0) end
  end
  if zoomBy and zoomBy ~= 1 then
    local ok3, z2 = cams.call(cam, "setZoom", math.max(1, math.min(4, zoom * zoomBy)))
    if ok3 then zoom = tonumber(z2) or zoom end
  end
  return yaw, pitch, zoom
end

local function trusted(name)
  if not name then return false end
  if cfg.user and cfg.user:lower() == tostring(name):lower() then return true end
  for _, t in ipairs((cfg.intruders and cfg.intruders.trusted) or {}) do
    if t:lower() == tostring(name):lower() then return true end
  end
  return false
end
cams.trusted = trusted

local function alert(text, bad)
  hollow.notify(text, 6)
  if hollow.security then pcall(hollow.security.addLog, text, bad and "alert" or "info") end
end

local function onMotion(per, camName, kind, who, distance)
  kind = tostring(kind or "")
  local entry = { at = os.clock(), time = textutils.formatTime(os.time(), false), day = os.day(), camera = tostring(camName or per),
    kind = kind, who = tostring(who or "?"), dist = tonumber(distance) and math.floor(tonumber(distance)) or nil }
  table.insert(cams.log, 1, entry)
  while #cams.log > 80 do table.remove(cams.log) end
  os.queueEvent("hollow_cameras")
  local friend = kind == "player" and trusted(who)
  if cc.alerts[kind] and not friend then
    local text = "Camera " .. entry.camera .. ": " .. entry.who .. (KINDS[kind] and kind ~= "player" and (" (" .. KINDS[kind] .. ")") or "")
      .. (entry.dist and (", " .. entry.dist .. " m") or "")
    alert(text, kind == "player" or kind == "hostile")
    -- tell the pocket and the other computers too
    send(nil, { op = "motion", text = text, camera = entry.camera, kind = kind, who = entry.who, dist = entry.dist })
    if kind == "player" and cc.lockdown and hollow.security and not hollow.security.locked then
      pcall(hollow.security.lock, "Camera " .. entry.camera .. ": " .. entry.who)
    end
  end
end

local function onMessage(from, m)
  if type(m) ~= "table" or not cams.networkReady() or m.code ~= code() then return end
  if m.op == "list?" then
    local cl, sc = brief()
    send(from, { op = "list", label = os.getComputerLabel() or ("Computer #" .. os.getComputerID()), cams = cl, screens = sc })
  elseif m.op == "list" then
    local sc = type(m.screens) == "table" and m.screens or {}
    if (type(m.cams) == "table" and #m.cams > 0) or #sc > 0 then
      cams.remote[from] = { label = tostring(m.label or ("Computer #" .. from)), cams = type(m.cams) == "table" and m.cams or {}, screens = sc, seen = os.clock() }
    else
      cams.remote[from] = nil
    end
    os.queueEvent("hollow_cameras")
  elseif m.op == "call?" then
    if (m.id or 0) == 0 then return end
    local ok, res
    if not ALLOWED[m.method] then ok, res = false, { "not allowed", n = 1 }
    else
      local here = false
      for _, c in ipairs(cams.list) do if c.name == m.name then here = true end end
      for _, c in ipairs(cams.screens) do if c.name == m.name then here = true end end
      if not here then ok, res = false, { "no such camera", n = 1 }
      else
        local args = type(m.args) == "table" and m.args or { n = 0 }
        local r = table.pack(pcall(peripheral.call, m.name, m.method, table.unpack(args, 1, args.n or #args)))
        ok, res = r[1], { n = r.n - 1 }
        for i = 2, r.n do res[i - 1] = r[i] end
      end
    end
    send(from, { op = "call", id = m.id, ok = ok, result = res })
    if m.method == "setName" or m.method == "setCamera" then cams.refresh(); cams.ask() end
  elseif m.op == "motion" then
    local text = tostring(m.text or "Camera: motion")
    table.insert(cams.log, 1, { at = os.clock(), time = textutils.formatTime(os.time(), false), day = os.day(), camera = tostring(m.camera or "?"),
      kind = tostring(m.kind or ""), who = tostring(m.who or "?"), dist = tonumber(m.dist), from = (cams.remote[from] or {}).label })
    while #cams.log > 80 do table.remove(cams.log) end
    if cc.alerts[m.kind] then hollow.notify(text, 6) end
    os.queueEvent("hollow_cameras")
  end
end

function cams.ask()
  local cl, sc = brief()
  if #cl > 0 or #sc > 0 then send(nil, { op = "list", label = os.getComputerLabel() or ("Computer #" .. os.getComputerID()), cams = cl, screens = sc }) end
  send(nil, { op = "list?" })
end

cams.refresh()
openModems()
cams.ask()
local timer = os.startTimer(LIST_EVERY)
local infoTimer = os.startTimer(10)
while true do
  local e, a, b, c, d, f = os.pullEvent()
  if e == "camera_motion" then pcall(onMotion, a, b, c, d, f)
  elseif e == "rednet_message" and c == PROTOCOL then pcall(onMessage, a, b)
  elseif e == "peripheral" or e == "peripheral_detach" then
    local before = #cams.list + #cams.screens
    cams.refresh()
    if #cams.list + #cams.screens ~= before then openModems(); cams.ask() end
  elseif e == "timer" and a == timer then
    local now = os.clock()
    for id, r in pairs(cams.remote) do if now - r.seen > FORGET then cams.remote[id] = nil end end
    cams.ask()
    timer = os.startTimer(LIST_EVERY)
  elseif e == "timer" and a == infoTimer then
    pcall(cams.refresh)
    infoTimer = os.startTimer(10)
  end
end
