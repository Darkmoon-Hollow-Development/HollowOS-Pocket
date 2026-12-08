-- HollowOS Base: your base's boards and apps on this computer, over an ender (or wireless) modem.
-- Made for the Advanced Ender Pocket Computer: pick a board (overview, gate, security...) or any
-- app on a base computer and use it here by tapping, wherever you are.
-- The base computer needs a display code (its Monitors app > Set display code).
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
cfg.remote = cfg.remote or {}
local rc = cfg.remote
local PROTOCOL = "hollow_display"
local SCREEN = "pocket"
local HELLO_EVERY = 8

local W, H = term.getSize()
local server, serverLabel = rc.base, nil
local boards, apps = {}, {}
local lastFrame = nil
local status = "Looking for your base..."
local found = {} -- id -> label (answers to "find")
local view = window.create(term.current(), 1, 2, W, H - 1, true)

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

local function boardName(id)
  if not id then return "Overview" end
  local app = id:match("^app:(.+)$")
  if app then for _, a in ipairs(apps) do if a.id == app then return a.name end end return app end
  for _, b in ipairs(boards) do if b.id == id then return b.label end end
  return id
end

local function bar()
  ui.fill(1, 1, W, 1, theme.bar)
  local left = server and (serverLabel or ("#" .. server)) or "Base"
  ui.text(2, 1, ui.trunc(left, math.floor(W / 2) - 2), theme.moon, theme.bar)
  local right = " " .. ui.trunc(boardName(rc.board), math.floor(W / 2)) .. " \31 "
  ui.text(W - #right + 1, 1, right, theme.onAccent, theme.accent)
  return { x = W - #right + 1, y = 1, w = #right, h = 1 }, { x = 1, y = 1, w = W - #right, h = 1 }
end

local pickBtn, baseBtn = nil, nil
local function drawStatus(lines)
  view.setBackgroundColor(theme.bg)
  view.clear()
  local prev = term.redirect(view)
  local y = 2
  for _, l in ipairs(lines) do
    for _, w in ipairs(ui.wrap(l, W - 2)) do
      if y <= H - 2 then ui.text(2, y, w, theme.dim, theme.bg) end
      y = y + 1
    end
    y = y + 1
  end
  term.redirect(prev)
end

local function hello()
  if not server then return end
  rednet.send(server, { type = "hello", code = rc.code, label = os.getComputerLabel(),
    screens = { { name = SCREEN, colour = term.isColour(), want = rc.board or "overview",
      sizes = { ["1"] = { W, H - 1 }, ["0.5"] = { W, H - 1 } } } } }, PROTOCOL)
end

local function find()
  found = {}
  rednet.broadcast({ type = "find", code = rc.code }, PROTOCOL)
end

local function askCode()
  local c = ui.prompt("Display code", "The display code set on your base computer (Monitors > Set display code):", rc.code or "", "*")
  if c and c ~= "" then rc.code = c; hollow.saveConfig() end
end

local function pickBase()
  local ids, opts = {}, {}
  for id, label in pairs(found) do ids[#ids + 1] = id end
  table.sort(ids)
  for i, id in ipairs(ids) do opts[i] = found[id] .. "  (#" .. id .. ")" end
  if #ids == 0 then return end
  local i = #ids == 1 and 1 or ui.choose("Which base computer?", opts)
  if i then
    server, serverLabel = ids[i], found[ids[i]]
    rc.base = server; hollow.saveConfig()
    lastFrame = nil
    hello()
  end
end

local function pickBoard()
  if #boards == 0 then return end
  local opts, vals = {}, {}
  for _, b in ipairs(boards) do opts[#opts + 1] = b.label; vals[#vals + 1] = b.id end
  for _, a in ipairs(apps) do opts[#opts + 1] = "App: " .. a.name; vals[#vals + 1] = "app:" .. a.id end
  opts[#opts + 1] = "Another base computer..."; vals[#vals + 1] = false
  local i = ui.choose("Show on this pocket", opts)
  if not i then return end
  if vals[i] == false then
    server = nil; rc.base = nil; hollow.saveConfig(); find(); return
  end
  rc.board = vals[i]; hollow.saveConfig()
  hello()
end

-- start
if not openModems() then
  ui.clear(theme.bg); ui.header("Base")
  for i, l in ipairs(ui.wrap("This needs a modem: an Advanced Ender Pocket Computer (a pocket computer crafted with an ender modem), or a wireless one for short range.", W - 3)) do
    ui.text(2, 2 + i, l, theme.dim, theme.bg)
  end
  os.pullEvent("key")
  return
end
if not rc.code then askCode() end
if not rc.code then return end
pickBtn, baseBtn = bar()
drawStatus({ status })
if server then hello() else find() end
local helloTimer = os.startTimer(HELLO_EVERY)
local findTimer = not server and os.startTimer(2) or nil

while true do
  local e, a, b, c, d = os.pullEvent()
  if e == "rednet_message" and c == PROTOCOL and type(b) == "table" then
    local from, msg = a, b
    if msg.type == "here" then
      found[from] = msg.label or ("#" .. from)
    elseif msg.type == "denied" then
      drawStatus({ "Your base said no: " .. tostring(msg.reason) .. ".", "Tap the top bar to enter the display code again." })
      server = nil
    elseif msg.type == "welcome" and from == server then
      serverLabel = msg.label or serverLabel
      boards, apps = msg.boards or boards, msg.apps or apps
      if msg.palette then for col, hex in pairs(msg.palette) do pcall(term.setPaletteColour, tonumber(col) or col, hex) end end
      pickBtn, baseBtn = bar()
      if not lastFrame then drawStatus({ "Connected to " .. tostring(serverLabel) .. ".", "Waiting for the first picture..." }) end
    elseif msg.type == "frame" and from == server and msg.mon == SCREEN then
      lastFrame = os.clock()
      if msg.clear then view.setBackgroundColor(theme.bg); view.clear() end
      for y, row in pairs(msg.rows or {}) do
        y = tonumber(y)
        if y and y <= H - 1 and type(row) == "table" and row[1] then
          view.setCursorPos(1, y)
          pcall(view.blit, row[1], row[2], row[3])
        end
      end
    end
  elseif e == "timer" and a == findTimer then
    findTimer = nil
    if not server then
      if next(found) then pickBase(); pickBtn, baseBtn = bar()
      else
        drawStatus({ "No base answered.", "On your base computer: Monitors > Set display code, and give it a wireless or ender modem. Then use the same code here (tap the top bar).", "Looking again..." })
        find(); findTimer = os.startTimer(4)
      end
    end
  elseif e == "timer" and a == helloTimer then
    openModems()
    if server then
      hello()
      if lastFrame and os.clock() - lastFrame > HELLO_EVERY * 3 then
        drawStatus({ "Lost the base. Out of range, or its chunk isn't loaded?", "Still trying..." })
        lastFrame = nil
      end
    end
    helloTimer = os.startTimer(HELLO_EVERY)
  elseif e == "mouse_click" then
    if c == 1 then
      if ui.hit(pickBtn, b, c) and server then pickBoard()
      else
        local i = ui.choose("Base", { "Change the display code", "Pick another base computer" })
        if i == 1 then askCode(); server = nil; find(); findTimer = os.startTimer(2)
        elseif i == 2 then server = nil; rc.base = nil; hollow.saveConfig(); find(); findTimer = os.startTimer(2) end
      end
      pickBtn, baseBtn = bar()
      if server then lastFrame = nil; hello() end
    elseif server then
      -- a tap on the picture goes to the base
      rednet.send(server, { type = "touch", code = rc.code, mon = SCREEN, x = b, y = c - 1 }, PROTOCOL)
    end
  elseif e == "term_resize" then
    W, H = term.getSize()
    view.reposition(1, 2, W, H - 1)
    pickBtn, baseBtn = bar()
    hello()
  end
end
