-- HollowOS Cameras: watch Hollow Cameras security cameras, on this computer or another one.
-- A grid of every camera; tap one to watch it big, tap the picture's edges to turn it, scroll or
-- + and - to zoom. Who lists what the camera sees, Snap saves a picture for Images.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local img = dofile("/hollow/lib/camimg.lua")
local cams = hollow.cameras
cfg.cameras = cfg.cameras or {}
local cc = cfg.cameras
cc.alerts = cc.alerts or { player = true }

if not cams then
  ui.clear(theme.bg); ui.header("Cameras")
  ui.text(2, 3, "The cameras service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local KIND_COLOUR = { player = colors.white, hostile = colors.red, passive = colors.lime, item = colors.yellow }
local KIND_LETTER = { player = "P", hostile = "H", passive = "A", item = "I" }
local TURN, TILT = 15, 10

local mode = "grid"   -- "grid", "one" or "log"
local cur = nil       -- the camera shown big (an entry of cams.all())
local frames = {}     -- key -> { rows, sharp, err }
local tiles, btns, area = {}, {}, nil
local who = nil       -- what the camera sees, when Who is on
local rot = nil       -- { yaw, pitch, zoom } of the camera shown big
local page, scroll = 1, 0
local timer

-- the picture area for the current screen: x, y, w, h
local function pictureArea()
  local w, h = term.getSize()
  return 1, 2, w, h - 2
end

local function fetch(cam, w, h)
  local rw, rh, sharp = img.request(w, h, cc.sharp ~= false)
  local ok, rows = cams.call(cam, "getFrame", rw, rh)
  local f = frames[cam.key] or {}
  if ok and type(rows) == "table" then f.rows, f.sharp, f.err, f.w, f.h = rows, sharp, nil, w, h
  else f.err = tostring(rows or "no picture") end
  frames[cam.key] = f
end

-- how many columns gives the biggest pictures for n cameras in w x h
local function layout(n, w, h)
  local best, bestScore = nil, -1
  for cols = 1, n do
    local rows = math.ceil(n / cols)
    local tw = math.floor((w - (cols - 1)) / cols)
    local th = math.floor((h - (rows - 1)) / rows)
    local score = math.min(tw / 2, th)
    if tw >= 10 and th >= 4 and score > bestScore then best, bestScore = cols, score end
  end
  return best
end

-- the cameras on this page and how they're laid out
local function gridPlan()
  local all = cams.all()
  local x0, y0, w, h = pictureArea()
  local per = #all
  while per > 1 and not layout(per, w, h) do per = per - 1 end
  per = math.max(per, 1)
  local pages = math.max(1, math.ceil(#all / per))
  page = math.max(1, math.min(page, pages))
  local list = {}
  for i = (page - 1) * per + 1, math.min(#all, page * per) do list[#list + 1] = all[i] end
  local cols = layout(#list, w, h) or 1
  local rows = math.max(1, math.ceil(#list / cols))
  local tw = math.floor((w - (cols - 1)) / cols)
  local th = math.floor((h - (rows - 1)) / rows)
  local plan = {}
  for i, cam in ipairs(list) do
    local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
    plan[i] = { cam = cam, x = x0 + c * (tw + 1), y = y0 + r * (th + 1), w = tw, h = th }
  end
  return plan, pages, #all
end

local function refresh()
  if mode == "grid" then
    for _, t in ipairs((gridPlan())) do fetch(t.cam, t.w, t.h - 1) end
  elseif mode == "one" and cur then
    local _, _, w, h = pictureArea()
    fetch(cur, w, h)
    if who then
      local ok, list = cams.call(cur, "getEntities")
      who = (ok and type(list) == "table") and list or {}
    end
  end
end

local function placeholder(x, y, w, h, text)
  ui.fill(x, y, w, h, colors.black)
  local lines = ui.wrap(text, math.max(1, w - 2))
  for i, l in ipairs(lines) do
    if i <= h then ui.text(x + 1, y + math.floor((h - #lines) / 2) + i - 1, l, colors.gray, colors.black) end
  end
end

local function drawFrame(cam, x, y, w, h)
  local f = frames[cam.key]
  if f and f.rows then
    img.draw(x, y, w, h, f.rows, f.sharp)
    if f.err then ui.text(x, y + h - 1, ui.trunc(" " .. f.err .. " ", w), colors.white, colors.red) end
  else
    placeholder(x, y, w, h, f and f.err or "Connecting...")
  end
end

local function drawWho(x, y, w, h)
  local bw = math.min(24, w - 2)
  if bw < 10 then return end
  local bx = x + w - bw
  local list = who or {}
  local n = math.min(#list, h - 2)
  ui.fill(bx, y, bw, n + 2, theme.panel)
  ui.text(bx + 1, y, ui.trunc(#list == 0 and "Nobody in view" or ("In view: " .. #list), bw - 2), theme.moon, theme.panel)
  table.sort(list, function(a, b) return (tonumber(a.distance) or 0) < (tonumber(b.distance) or 0) end)
  for i = 1, n do
    local e = list[i]
    local k = tostring(e.kind or "")
    local d = tonumber(e.distance) and (math.floor(tonumber(e.distance)) .. "m") or ""
    ui.text(bx + 1, y + i, KIND_LETTER[k] or "?", KIND_COLOUR[k] or theme.text, theme.panel)
    ui.text(bx + 3, y + i, ui.trunc(tostring(e.name or e.type or "?"), bw - 5 - #d), theme.text, theme.panel)
    ui.text(bx + bw - #d - 1, y + i, d, theme.dim, theme.panel)
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  tiles, btns, area = {}, {}, nil
  local all = cams.all()
  if mode == "log" then
    ui.header("Cameras", "motion log")
    local log = cams.log
    local per = h - 3
    scroll = math.max(0, math.min(scroll, math.max(0, #log - per)))
    if #log == 0 then ui.text(2, 3, "Nobody has been seen yet.", theme.dim, theme.bg) end
    for i = 1, per do
      local l = log[i + scroll]
      if not l then break end
      local y = 2 + i
      ui.text(2, y, l.time, theme.dim, theme.bg)
      local tx = 3 + #l.time
      ui.text(tx, y, KIND_LETTER[l.kind] or "?", KIND_COLOUR[l.kind] or theme.text, theme.bg)
      local right = l.camera .. (l.dist and (" " .. l.dist .. "m") or "")
      local room = w - tx - 3
      if #right > room / 2 then right = ui.trunc(right, math.floor(room / 2)) end
      ui.text(tx + 2, y, ui.trunc(l.who, room - #right - 1), theme.text, theme.bg)
      ui.text(w - #right, y, right, theme.dim, theme.bg)
    end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "grid", label = "Cameras" }, { id = "alerts", label = "Alerts", bg = theme.bar, fg = theme.text } }, w)
    return
  end

  if #all == 0 then
    mode = "grid"
    ui.header("Cameras", "none")
    local text = "No cameras yet. Place a Hollow Cameras camera next to this computer, or connect it with a wired modem (right-click the modem so it turns red)."
    if cams.networkReady() then
      text = text .. "\n\nCameras on your other HollowOS computers show up here too (they need a modem)."
    else
      text = text .. "\n\nTo watch another computer's cameras (from a pocket, say), give both computers the same share code in Network."
    end
    local y = 3
    for para in (text .. "\n"):gmatch("(.-)\n") do
      for _, l in ipairs(ui.wrap(para, w - 3)) do
        if y < h - 1 then ui.text(2, y, l, theme.dim, theme.bg) end
        y = y + 1
      end
    end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "log", label = "Log", bg = theme.bar, fg = theme.text }, { id = "alerts", label = "Alerts", bg = theme.bar, fg = theme.text } }, w)
    return
  end

  if mode == "one" and cur then
    local sub = cur.from and ("on " .. cur.from) or nil
    if rot then sub = (sub and (sub .. "  ") or "") .. "x" .. string.format("%g", math.floor((rot.zoom or 1) * 10 + 0.5) / 10) end
    ui.header(ui.trunc(cur.label, math.max(6, w - 14)), sub)
    local x, y, aw, ah = pictureArea()
    area = { x = x, y = y, w = aw, h = ah }
    drawFrame(cur, x, y, aw, ah)
    -- where to tap to turn
    local my, mx = y + math.floor(ah / 2), x + math.floor(aw / 2)
    ui.text(x, my, "\17", colors.white, colors.gray)
    ui.text(x + aw - 1, my, "\16", colors.white, colors.gray)
    ui.text(mx, y, "\30", colors.white, colors.gray)
    ui.text(mx, y + ah - 1, "\31", colors.white, colors.gray)
    if who then drawWho(x, y, aw, ah) end
    ui.fill(1, h, w, 1, theme.panel)
    local items = {
      { id = "back", label = "<" },
      { id = "out", label = "-", bg = theme.bar, fg = theme.text },
      { id = "in", label = "+", bg = theme.bar, fg = theme.text },
      { id = "who", label = "Who", bg = who and theme.accent or theme.bar, fg = who and theme.onAccent or theme.text },
      { id = "snap", label = "Snap", bg = theme.bar, fg = theme.text },
      { id = "name", label = "Name", bg = theme.bar, fg = theme.text },
    }
    if #cams.allScreens() > 0 then items[#items + 1] = { id = "screen", label = "Screen", bg = theme.bar, fg = theme.text } end
    if w < 32 then
      -- a pocket: Snap, Name and Screen go in a menu
      items = { items[1], items[2], items[3], items[4], { id = "more", label = "\187", bg = theme.bar, fg = theme.text } }
    end
    btns = ui.buttonRow(1, h, items, w)
    return
  end

  -- the grid
  local plan, pages, n = gridPlan()
  ui.header("Cameras", n .. " camera" .. (n == 1 and "" or "s") .. (pages > 1 and ("  page " .. page .. "/" .. pages) or ""))
  for _, t in ipairs(plan) do
    local label = t.cam.label .. (t.cam.from and (" \7 " .. t.cam.from) or "")
    ui.fill(t.x, t.y, t.w, 1, theme.panel)
    ui.text(t.x + 1, t.y, ui.trunc(label, t.w - 2), theme.text, theme.panel)
    drawFrame(t.cam, t.x, t.y + 1, t.w, t.h - 1)
    tiles[#tiles + 1] = { x = t.x, y = t.y, w = t.w, h = t.h, cam = t.cam }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "log", label = "Log", bg = theme.bar, fg = theme.text },
    { id = "sharp", label = cc.sharp ~= false and "Sharp" or "Fast", bg = theme.bar, fg = theme.text },
    { id = "alerts", label = "Alerts", bg = theme.bar, fg = theme.text },
  }
  if #cams.allScreens() > 0 then items[#items + 1] = { id = "screens", label = "Screens", bg = theme.bar, fg = theme.text } end
  if pages > 1 then
    table.insert(items, 1, { id = "prev", label = "\17", bg = theme.bar, fg = theme.text })
    table.insert(items, 2, { id = "next", label = "\16", bg = theme.bar, fg = theme.text })
  end
  btns = ui.buttonRow(1, h, items, w)
end

local function readRotation()
  if not cur then rot = nil; return end
  local ok, yaw, pitch, zoom = cams.call(cur, "getRotation")
  rot = ok and { yaw = tonumber(yaw) or 0, pitch = tonumber(pitch) or 0, zoom = tonumber(zoom) or 1 } or nil
end

local function turn(dyaw, dpitch, zoomBy)
  if not cur then return end
  local yaw, pitch, zoom = cams.turn(cur, dyaw, dpitch, zoomBy)
  if yaw then rot = { yaw = yaw, pitch = pitch, zoom = zoom }
  else hollow.notify("Couldn't turn the camera: " .. tostring(pitch), 4) end
  refresh()
end

local function snapshot()
  local f = cur and frames[cur.key]
  if not f or not f.rows then hollow.notify("No picture to save yet", 3); return end
  local _, _, w, h = pictureArea()
  local data = img.bimg(f.rows, w, h, f.sharp, cur.label)
  local dir = dofile("/hollow/lib/disks.lua").place("images", #data, false) or "/images"
  if not fs.exists(dir) then fs.makeDir(dir) end
  local base = "camera-" .. cur.label:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "") .. "-day" .. os.day()
  local p, k = fs.combine(dir, base .. ".bimg"), 2
  while fs.exists(p) do p = fs.combine(dir, base .. "-" .. k .. ".bimg"); k = k + 1 end
  local ok = pcall(function() local fh = fs.open(p, "wb"); fh.write(data); fh.close() end)
  hollow.notify(ok and ("Saved " .. fs.getName(p) .. " (in Images)") or "No room to save the picture", 4)
end

local function alertsMenu()
  while true do
    local opts = {}
    local kinds = { "player", "hostile", "passive", "item" }
    for i, k in ipairs(kinds) do
      opts[i] = "Alert for " .. (cams.KINDS[k] or k):lower() .. "s: " .. (cc.alerts[k] and "on" or "off")
    end
    opts[#opts + 1] = "Lock down when a stranger is seen: " .. (cc.lockdown and "on" or "off")
    local i = ui.choose("Camera alerts", opts)
    if not i then break end
    if kinds[i] then cc.alerts[kinds[i]] = not cc.alerts[kinds[i]] or nil
    else
      if cc.lockdown or ui.confirm("Lock down", "Lock the base down (Security) when a camera sees a player you haven't trusted?", "Turn on") then
        cc.lockdown = not cc.lockdown
      end
    end
    hollow.saveConfig()
  end
end

-- Camera Screens: the mod's own screen blocks, which show a camera's real in-game picture
local function screenLabel(sc)
  local showing = "off"
  if sc.showing ~= nil then
    showing = "?"
    for _, c in ipairs(cams.all()) do
      if c.info and c.info.id ~= nil and tostring(c.info.id) == tostring(sc.showing) then showing = c.label end
    end
  end
  return sc.label .. (sc.from and (" (" .. sc.from .. ")") or "") .. ": " .. showing
end

local function pickScreen(title)
  local screens = cams.allScreens()
  if #screens == 0 then
    ui.alert("No Camera Screens", "Place a Camera Screen from the Hollow Cameras mod next to a computer (or on its wired modem). It shows a camera's real in-game picture.")
    return nil
  end
  local opts = {}
  for i, sc in ipairs(screens) do opts[i] = screenLabel(sc) end
  local i = ui.choose(title, opts)
  return i and screens[i]
end

local function showOn(screen, cam)
  local ok, err = cams.show(screen, cam)
  if ok then hollow.notify(cam and (screen.label .. " shows " .. cam.label) or (screen.label .. " is off"), 3)
  else hollow.notify("Couldn't change the screen: " .. tostring(err), 5) end
end

local function screensMenu()
  local sc = pickScreen("Camera Screens")
  if not sc then return end
  local all = cams.all()
  local opts = {}
  for i, c in ipairs(all) do opts[i] = c.label .. (c.from and (" (" .. c.from .. ")") or "") end
  opts[#opts + 1] = "Turn the screen off"
  local i = ui.choose("Show on " .. sc.label, opts)
  if not i then return end
  showOn(sc, all[i])
end

local function open(cam)
  cur, who, rot, mode = cam, nil, nil, "one"
  readRotation()
  draw()
  refresh()
end

local act
function act(id)
  if id == "back" or id == "grid" then mode, cur, who = "grid", nil, nil; refresh()
  elseif id == "log" then mode, scroll = "log", 0
  elseif id == "alerts" then alertsMenu()
  elseif id == "sharp" then cc.sharp = (cc.sharp == false); hollow.saveConfig(); frames = {}; refresh()
  elseif id == "prev" then page = page - 1; refresh()
  elseif id == "next" then page = page + 1; refresh()
  elseif id == "in" then turn(0, 0, 1.5)
  elseif id == "out" then turn(0, 0, 1 / 1.5)
  elseif id == "who" then
    if who then who = nil else who = {}; refresh() end
  elseif id == "screens" then screensMenu()
  elseif id == "screen" and cur then
    local sc = pickScreen("Show " .. cur.label .. " on")
    if sc then showOn(sc, cur) end
  elseif id == "more" and cur then
    local opts = { "Snap (save the picture)", "Rename the camera" }
    if #cams.allScreens() > 0 then opts[3] = "Show on a Camera Screen" end
    local i = ui.choose(cur.label, opts)
    if i == 1 then act("snap") elseif i == 2 then act("name") elseif i == 3 then act("screen") end
  elseif id == "snap" then snapshot()
  elseif id == "name" and cur then
    local name = ui.prompt("Rename camera", "A name for this camera (for example: Front door, Gate room):", cur.label)
    if name and name ~= "" then
      local ok, err = cams.call(cur, "setName", name)
      if ok then cur.label = name; if not cur.src then cams.refresh() end
      else hollow.notify("Couldn't rename it: " .. tostring(err), 4) end
    end
  end
end

local function rate() return mode == "one" and 0.5 or 1 end

draw()
refresh()
draw()
timer = os.startTimer(rate())
while true do
  local e, a, x, y = os.pullEvent()
  if e == "timer" and a == timer then
    if mode ~= "log" then refresh(); draw() end
    timer = os.startTimer(rate())
  elseif e == "hollow_cameras" or e == "term_resize" then
    -- a camera that went away: back to the grid
    if cur then
      local still = false
      for _, c in ipairs(cams.all()) do if c.key == cur.key then still = true; cur.label = c.label end end
      if not still then mode, cur, who = "grid", nil, nil end
    end
    draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw()
    elseif mode == "grid" then
      for _, t in ipairs(tiles) do
        if x >= t.x and x < t.x + t.w and y >= t.y and y < t.y + t.h then open(t.cam); break end
      end
      draw()
    elseif mode == "one" and area and y >= area.y and y < area.y + area.h then
      local fx, fy = (x - area.x) / area.w, (y - area.y) / area.h
      if fx < 0.25 then turn(-TURN, 0)
      elseif fx >= 0.75 then turn(TURN, 0)
      elseif fy < 0.3 then turn(0, -TILT)
      elseif fy >= 0.7 then turn(0, TILT)
      end
      draw()
    end
  elseif e == "mouse_scroll" then
    if mode == "one" then turn(0, 0, a < 0 and 1.5 or 1 / 1.5)
    elseif mode == "log" then scroll = math.max(0, scroll + a)
    else page = page + a; refresh() end
    draw()
  elseif e == "key" and mode == "one" then
    if a == keys.left then turn(-TURN, 0); draw()
    elseif a == keys.right then turn(TURN, 0); draw()
    elseif a == keys.up then turn(0, -TILT); draw()
    elseif a == keys.down then turn(0, TILT); draw()
    elseif a == keys.equals or a == keys.numPadAdd then turn(0, 0, 1.5); draw()
    elseif a == keys.minus or a == keys.numPadSubtract then turn(0, 0, 1 / 1.5); draw()
    elseif a == keys.backspace then act("back"); draw()
    end
  end
end
