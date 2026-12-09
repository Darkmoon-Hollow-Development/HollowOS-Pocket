-- HollowOS Map: a live top-down map of players, waypoints and HollowOS computers.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local render = dofile(hollow.root .. "/lib/maprender.lua")
local map = hollow.map

local view = { cx = 0, cz = 0, scale = 8, labels = true, selected = nil }
local btns, drawn, listHits = {}, {}, {}
local area = {}
local picked = nil   -- world x, z of the last empty spot clicked
local drag = nil
local followMe = true

if not map then
  ui.clear(theme.bg)
  ui.header("Map")
  ui.text(2, 3, "The map service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function mc() return cfg.map end

-- a .hmap file (made by HollowOS's tools/xaero.py or tools/journeymap.py from your minimap): dragged onto the
-- screen, or put in the computer's folder
local function importText(text)
  local T = hollow.terrain
  if not T then return end
  local n, err = T.loadOverview(text, true)
  if not n then ui.alert("Import", err); return end
  ui.alert("Import", n .. " map regions imported (" .. (T.ov.res or 8) .. " blocks per dot). Zoom out to see more of it.")
  view.scale = math.max(view.scale, 4)
end
local function importMap()
  for _, n in ipairs(fs.list("/")) do
    if n:lower():match("%.hmap$") then
      local f = fs.open("/" .. n, "r")
      local text = f.readAll()
      f.close()
      importText(text)
      if hollow.terrain.ov and ui.confirm("Import", "Delete /" .. n .. " now? (A copy was kept for the Map.)", "Delete") then fs.delete("/" .. n) end
      return
    end
  end
  ui.alert("Import", "Make a .hmap file from your minimap with HollowOS's tools/xaero.py (Xaero's World Map) or tools/journeymap.py (JourneyMap), then drag it onto this screen while the Map is open, or put it in the computer's folder (world/computercraft/computer/" .. os.getComputerID() .. "/ on the server), and choose Import again.")
end

local function centreOnMe()
  if map.me then view.cx, view.cz = map.me.x, map.me.z end
end

local function sorted()
  local list = {}
  for _, m in ipairs(map.markers()) do
    if m.kind ~= "me" then
      local d = map.bearing(m.x, m.z)
      m.dist = d or math.huge
      if m.dim and m.dim ~= mc().dim then m.dist = math.huge end
      list[#list + 1] = m
    end
  end
  table.sort(list, function(a, b) if a.dist ~= b.dist then return a.dist < b.dist end return a.name < b.name end)
  return list
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, listHits = {}, {}
  -- toolbar
  ui.fill(1, 1, w, 1, theme.panel)
  local tools = {
    { id = "out", label = "-", bg = theme.bar, fg = theme.text },
    { id = "in", label = "+", bg = theme.bar, fg = theme.text },
    { id = "fit", label = "All", bg = theme.bar, fg = theme.text },
    { id = "me", label = "Me", bg = followMe and theme.accent or theme.bar, fg = followMe and theme.onAccent or theme.text },
    { id = "labels", label = "Aa", bg = view.labels and theme.accent or theme.bar, fg = view.labels and theme.onAccent or theme.text },
    { id = "land", label = "Land", bg = mc().terrain ~= false and theme.accent or theme.bar, fg = mc().terrain ~= false and theme.onAccent or theme.text },
  }
  -- on a pocket there's no room for every button: names move into the Land menu
  if w < 31 then table.remove(tools, 5) end
  local r = ui.buttonRow(1, 1, tools, w)
  for k, v in pairs(r) do btns[k] = v end
  local pos = "X " .. math.floor(view.cx) .. "  Z " .. math.floor(view.cz)
  if #pos + 28 <= w then ui.text(w - #pos, 1, pos, theme.dim, theme.panel) end

  -- layout: map, and a list beside it when there's room
  local listW = (w >= 45) and 19 or 0
  area = { x = 1, y = 2, w = w - listW, h = h - 2 }
  view.dim = mc().dim
  view.terrain = (mc().terrain ~= false) and hollow.terrain or nil
  drawn = render.draw(ui, theme, area.x, area.y, area.w, area.h, view, map.markers())
  -- why there's no land yet
  local T = hollow.terrain
  if mc().terrain ~= false and T and not T.known() then
    local msg
    if map.scanner and map.scanner() then
      msg = not map.me and "Set this computer's position to scan" or (map.scanError and ("Scanner: " .. map.scanError) or "Scanning the ground...")
    else
      msg = "No land yet: Land > Import a map, or add a Geo Scanner"
    end
    ui.text(area.x + 1, area.y + area.h - 1, ui.trunc(msg, area.w - 2), theme.dim, theme.bg)
  end
  if not map.me then
    local msg = "Position unknown: press Set pos"
    ui.text(area.x + 1, area.y + area.h - 2, ui.trunc(msg, area.w - 2), theme.warn, theme.bg)
  end

  if listW > 0 then
    local lx = w - listW + 1
    ui.fill(lx, 2, listW, h - 2, theme.panel)
    local y = 2
    local list = sorted()
    if #list == 0 then
      for i, l in ipairs(ui.wrap("No players or waypoints yet. Add a Player Detector, or press + Waypoint.", listW - 2)) do
        ui.text(lx + 1, 2 + i, l, theme.dim, theme.panel)
      end
    end
    for _, m in ipairs(list) do
      if y > h - 1 then break end
      local g, col = render.glyph(m)
      local sel = view.selected == m.name
      local bg = sel and theme.accent or theme.panel
      ui.fill(lx, y, listW, 1, bg)
      ui.text(lx + 1, y, g, sel and theme.onAccent or col, bg)
      local where
      if m.dim and m.dim ~= mc().dim then where = map.dimName(m.dim)
      else
        local d, dir = map.bearing(m.x, m.z)
        where = d and (d .. "m " .. dir) or ""
      end
      where = ui.trunc(where, 9)
      ui.text(lx + 3, y, ui.trunc(m.name, listW - 5 - #where), sel and theme.onAccent or theme.text, bg)
      ui.text(lx + listW - #where - 1, y, where, sel and theme.onAccent or theme.dim, bg)
      listHits[#listHits + 1] = { x = lx, y = y, w = listW, h = 1, marker = m }
      y = y + 1
    end
  end

  -- bottom bar: what's selected, and actions
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "addwp", label = "+ Waypoint" },
    { id = "setpos", label = "Set pos", bg = theme.bar, fg = theme.text },
  }
  local selWp
  for i, wp in ipairs(mc().waypoints) do if wp.name == view.selected then selWp = i end end
  if selWp then items[#items + 1] = { id = "delwp", label = "Remove", bg = theme.bar, fg = theme.err } end
  local rb = ui.buttonRow(1, h, items, w)
  for k, v in pairs(rb) do btns[k] = v end
  local info
  for _, m in ipairs(map.markers()) do
    if m.name == view.selected then
      info = m.name .. "  " .. m.x .. ", " .. (m.y or "?") .. ", " .. m.z
      if m.health then info = info .. "  \3" .. math.floor(m.health) end
    end
  end
  if not info and map.me then info = "You: " .. map.me.x .. ", " .. map.me.y .. ", " .. map.me.z end
  local used = 0
  for _, b in pairs(rb) do used = math.max(used, b.x + b.w) end
  if info and used + 2 + 6 <= w then ui.text(used + 1, h, ui.trunc(info, w - used - 1), theme.moon, theme.panel) end
end

local function zoom(dir)
  local idx = 1
  for i, s in ipairs(render.SCALES) do if s == view.scale then idx = i end end
  idx = math.max(1, math.min(#render.SCALES, idx + dir))
  view.scale = render.SCALES[idx]
end

local function readCoords(title, msg, default)
  local v = ui.prompt(title, msg, default)
  if not v then return end
  local nums = {}
  for n in v:gmatch("%-?%d+") do nums[#nums + 1] = tonumber(n) end
  if #nums == 2 then return nums[1], 64, nums[2] end
  if #nums >= 3 then return nums[1], nums[2], nums[3] end
  ui.alert(title, "Type the coordinates as X Y Z (or X Z), for example: 120 64 -340")
end

local COLOURS = { { "Yellow", colors.yellow }, { "Moon", colors.lightBlue }, { "Purple", colors.purple },
  { "Green", colors.lime }, { "Orange", colors.orange }, { "Red", colors.red } }

local function act(id)
  if id == "out" then zoom(1)
  elseif id == "in" then zoom(-1)
  elseif id == "fit" then
    followMe = false
    view.cx, view.cz, view.scale = render.fit(map.markers(), area.w, area.h, mc().dim)
  elseif id == "me" then followMe = true; centreOnMe(); view.scale = math.min(view.scale, 2)
  elseif id == "labels" then view.labels = not view.labels
  elseif id == "land" then
    local T = hollow.terrain
    local opts = { "Land: " .. (mc().terrain == false and "off (turn on)" or "on (turn off)"), "Import a map file (.hmap)" }
    if T and T.ov then opts[#opts + 1] = "Remove the imported map" end
    if T and T.count > 0 then opts[#opts + 1] = "Forget scanned land (" .. T.count .. " chunks)" end
    local namesOpt = "Names: " .. (view.labels and "on (turn off)" or "off (turn on)")
    if not btns.labels then opts[#opts + 1] = namesOpt end
    local i = ui.choose("Land", opts)
    if i == 1 then mc().terrain = (mc().terrain == false); hollow.saveConfig()
    elseif i == 2 then importMap()
    elseif opts[i] == namesOpt then view.labels = not view.labels
    elseif opts[i] == "Remove the imported map" then T.dropOverview()
    elseif i and opts[i]:find("^Forget") then T.clear() end
  elseif id == "addwp" then
    local name = ui.prompt("New waypoint", "Name (for example: Stargate, Mine, Outpost):")
    if not name or name == "" then return end
    local dx, dy, dz
    if picked then dx, dy, dz = picked[1], 64, picked[2]
    elseif map.me then dx, dy, dz = map.me.x, map.me.y, map.me.z
    else dx, dy, dz = math.floor(view.cx), 64, math.floor(view.cz) end
    local x, y, z = readCoords("New waypoint", "Coordinates (X Y Z). Tip: click the map first to start from that spot.",
      dx .. " " .. dy .. " " .. dz)
    if not x then return end
    local opts = {}
    for i, c in ipairs(COLOURS) do opts[i] = c[1] end
    local ci = ui.choose("Colour", opts) or 1
    map.addWaypoint({ name = name, x = x, y = y, z = z, dim = mc().dim, colour = COLOURS[ci][2] })
    view.selected = name
    hollow.notify("Waypoint added: " .. name)
  elseif id == "delwp" then
    for i, wp in ipairs(mc().waypoints) do
      if wp.name == view.selected then
        if ui.confirm("Remove waypoint", "Remove " .. wp.name .. "?", "Remove", true) then
          map.removeWaypoint(i)
          view.selected = nil
        end
        break
      end
    end
  elseif id == "setpos" then
    local i = ui.choose("This computer's position", { "Type it in (X Y Z, from F3)", "Use GPS", "Dimension: " .. map.dimName(mc().dim) })
    if i == 1 then
      local d = map.me and (map.me.x .. " " .. map.me.y .. " " .. map.me.z) or ""
      local x, y, z = readCoords("Position", "This computer's coordinates (press F3 in-game to see yours):", d)
      if x then map.setHome(x, y, z); followMe = true; centreOnMe() end
    elseif i == 2 then
      map.clearHome()
      hollow.notify("Asking GPS for this computer's position...")
    elseif i == 3 then
      local dims = { "minecraft:overworld", "minecraft:the_nether", "minecraft:the_end" }
      local j = ui.choose("Which dimension is this computer in?", { "Overworld", "Nether", "End", "Other (type it)" })
      if j and j <= 3 then mc().dim = dims[j]
      elseif j == 4 then
        local d = ui.prompt("Dimension", "Its id, like eclipsegate:moonlit_hollow", mc().dim)
        if d and d ~= "" then mc().dim = d end
      end
      hollow.saveConfig()
    end
  end
end

centreOnMe()
-- start close enough in to see the land
if hollow.terrain and hollow.terrain.known() then view.scale = math.min(view.scale, 4) end
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "file_transfer" then
    local ok, files = pcall(function() return a.getFiles() end)
    for _, f in ipairs(ok and files or {}) do
      local text = f.readAll()
      pcall(f.close)
      importText(text)
    end
    draw()
  elseif e == "hollow_map" then
    if followMe then centreOnMe() end
    draw()
  elseif e == "mouse_click" then
    drag = nil
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit
      for _, l in ipairs(listHits) do if ui.hit(l, x, y) then hit = l.marker end end
      for _, d in ipairs(drawn) do if d.x == x and d.y == y then hit = d.marker end end
      if hit then
        view.selected = hit.name
        if listHits[1] and x >= listHits[1].x and (not hit.dim or hit.dim == mc().dim) then
          followMe = false
          view.cx, view.cz = hit.x, hit.z
        end
      elseif ui.hit(area, x, y) then
        view.selected = nil
        picked = { render.toWorld(view, area.x, area.y, area.w, area.h, x, y) }
        drag = { x = x, y = y, cx = view.cx, cz = view.cz }
      end
    end
    draw()
    if picked and not view.selected then
      local w, h = term.getSize()
      ui.text(2, h, ui.trunc("Spot: " .. picked[1] .. ", " .. picked[2] .. "  (+ Waypoint uses it)", w - 2), theme.moon, theme.panel)
    end
  elseif e == "mouse_drag" and drag then
    followMe = false
    view.cx = drag.cx - (x - drag.x) * view.scale
    view.cz = drag.cz - (y - drag.y) * view.scale * 1.5
    picked = nil
    draw()
  elseif e == "mouse_up" then
    drag = nil
  elseif e == "mouse_scroll" then
    zoom(a)
    draw()
  elseif e == "key" then
    local step = view.scale * 4
    if a == keys.left then view.cx = view.cx - step; followMe = false
    elseif a == keys.right then view.cx = view.cx + step; followMe = false
    elseif a == keys.up then view.cz = view.cz - step * 1.5; followMe = false
    elseif a == keys.down then view.cz = view.cz + step * 1.5; followMe = false
    elseif a == keys.equals or a == keys.numPadAdd then zoom(-1)
    elseif a == keys.minus or a == keys.numPadSubtract then zoom(1) end
    draw()
  elseif e == "term_resize" then draw()
  end
end
