-- HollowOS Turtles: every turtle running HollowOS with the same share code (Alerts > Share).
-- See fuel, items and position; drive them; start a mining program.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local PROTOCOL = "hollow_turtle"
local turtles, order = {}, {}      -- id -> status (+ seen = os.clock())
local sel, seq = nil, 0
local pending = nil                -- { seq, to, msg, tries, timer }
local note = nil                   -- { text, ok, untilT }
local rows, btns, pad = {}, {}, {}

local function code() return cfg.share and cfg.share.code end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

local function remember(st)
  if type(st) ~= "table" or not st.id then return end
  if not turtles[st.id] then order[#order + 1] = st.id end
  st.seen = os.clock()
  turtles[st.id] = st
end

local function send(id, msg)
  if pending then return end -- one at a time, so moves happen in order
  seq = seq + 1
  msg.kind, msg.code, msg.to, msg.seq = "command", code(), id, seq
  pending = { seq = seq, to = id, msg = msg, tries = 1, timer = os.startTimer(1.5) }
  rednet.send(id, msg, PROTOCOL)
end

local function fuelText(t)
  if t.fuel == "unlimited" then return "unlimited" end
  return tostring(t.fuel)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local live = 0
  for _, id in ipairs(order) do if os.clock() - turtles[id].seen < 20 then live = live + 1 end end
  ui.header("Turtles", live .. " online")
  rows, pad = {}, {}
  if not code() then
    for i, l in ipairs(ui.wrap("Set a share code first: Alerts > Share on this computer, and the same code on each turtle running HollowOS (Alerts > Share there too). Each needs a wireless or ender modem.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
    btns = {}
    return
  end
  if #order == 0 then
    for i, l in ipairs(ui.wrap("Listening... Turtles running HollowOS with the same share code and a modem show up here within a few seconds.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
  end
  -- the list (left, or the top on narrow screens)
  local wide = w >= 44
  local listW = wide and 22 or w
  local maxRows = wide and (h - 3) or math.min(#order, 4)
  for i, id in ipairs(order) do
    if i > maxRows then break end
    local t = turtles[id]
    local y = 2 + i
    local on = sel == id
    local stale = os.clock() - t.seen > 20
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, listW, 1, bg)
    ui.text(2, y, "\7", stale and theme.dim or (t.busy and colors.yellow or theme.ok), bg)
    ui.text(4, y, ui.trunc(t.label, listW - 4), on and theme.onAccent or (stale and theme.dim or theme.text), bg)
    rows[#rows + 1] = { id = id, x = 1, y = y, w = listW, h = 1 }
  end
  -- details and controls for the selected turtle
  local t = sel and turtles[sel]
  btns = {}
  if not t then return end
  local x0 = wide and (listW + 2) or 2
  local y = wide and 3 or (3 + maxRows + 1)
  local dw = w - x0
  local function line(label, value, col)
    if y > h - 1 then return end
    ui.text(x0, y, label, theme.dim, theme.bg)
    ui.text(x0 + 9, y, ui.trunc(tostring(value), dw - 9), col or theme.text, theme.bg)
    y = y + 1
  end
  local lowFuel = type(t.fuel) == "number" and t.fuel < 100
  line("Fuel", fuelText(t), lowFuel and theme.err or theme.ok)
  line("Items", t.items .. " in " .. t.slots .. "/16 slots")
  line("Slot", t.selected .. (t.holding and (" " .. (t.holding:match(":(.+)$") or t.holding)) or ""))
  line("Where", t.pos and (t.pos.x .. ", " .. t.pos.y .. ", " .. t.pos.z) or "no GPS")
  line("Doing", t.busy or "idle", t.busy and colors.yellow or theme.dim)
  if os.clock() - t.seen > 20 then line("Seen", math.floor(os.clock() - t.seen) .. "s ago", theme.err) end
  y = y + 1
  -- the driving pad
  --      [Up]  [ ^ ]  [Dn]
  --      [ < ] [ v ]  [ > ]
  local keys_ = {
    { { "up", "Up" }, { "forward", "\24" }, { "down", "Dn" } },
    { { "left", "\27" }, { "back", "\25" }, { "right", "\26" } },
    { { "digUp", "Dig\24" }, { "dig", "Dig" }, { "digDown", "Dig\25" } },
  }
  for r, row in ipairs(keys_) do
    if y + r - 1 > h - 1 then break end
    for c, k in ipairs(row) do
      local bx = x0 + (c - 1) * 6
      local isDig = r == 3
      ui.fill(bx, y + r - 1, 5, 1, isDig and colors.orange or theme.panel)
      ui.text(bx + math.floor((5 - #k[2]) / 2), y + r - 1, k[2], isDig and colors.black or theme.text, isDig and colors.orange or theme.panel)
      pad[#pad + 1] = { cmd = k[1], x = bx, y = y + r - 1, w = 5, h = 1 }
    end
  end
  if note and os.clock() < note.untilT and y + 3 <= h - 1 then
    ui.text(x0, y + 3, ui.trunc(note.text, dw), note.ok and theme.ok or theme.err, theme.bg)
  end
  if pending then ui.text(w - 4, 2, "...", colors.yellow, theme.bg) end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "refuel", label = "Refuel" },
    { id = "run", label = "Run", bg = theme.bar, fg = theme.text },
  }
  if t.busy then items[#items + 1] = { id = "stop", label = "Stop", bg = theme.err, fg = colors.white } end
  items[#items + 1] = { id = "slot", label = "Slot", bg = theme.bar, fg = theme.text }
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  if not sel then return end
  if id == "refuel" then send(sel, { cmd = "refuel" })
  elseif id == "stop" then send(sel, { cmd = "stop" })
  elseif id == "slot" then
    local s = tonumber(ui.prompt("Select slot", "Slot 1 to 16:", tostring(turtles[sel].selected or 1)))
    if s then send(sel, { cmd = "select", slot = s }) end
  elseif id == "run" then
    local progs = {
      { "excavate", "Excavate: dig a square hole to bedrock", "Width of the square:", "8" },
      { "tunnel", "Tunnel: 3x2 tunnel forward", "How long?", "16" },
      { "refuel", "Refuel from its inventory", nil },
      { "go", "Go: moves like 'forward 5 up 2'", "Moves (like: forward 5 up 2):", "forward 5" },
      { "turn", "Turn: 'left' or 'right 2'", "Turns:", "left" },
      { "dance", "Dance", nil },
    }
    local opts = {}
    for i, p in ipairs(progs) do opts[i] = p[2] end
    local i = ui.choose("Run on " .. turtles[sel].label, opts)
    if not i then return end
    local p = progs[i]
    local args = {}
    if p[3] then
      local a = ui.prompt(p[1], p[3], p[4])
      if not a or a == "" then return end
      for word in a:gmatch("%S+") do args[#args + 1] = word end
    end
    send(sel, { cmd = "run", program = p[1], args = args })
  end
end

local KEYMAP = { [keys.w] = "forward", [keys.s] = "back", [keys.a] = "left", [keys.d] = "right",
  [keys.space] = "up", [keys.leftShift] = "down", [keys.e] = "dig", [keys.r] = "digUp", [keys.f] = "digDown" }

openModems()
draw()
local redraw = os.startTimer(2)
while true do
  local e, a, b, c = os.pullEvent()
  if e == "rednet_message" and c == PROTOCOL and type(b) == "table" and code() and b.code == code() then
    if b.kind == "status" then remember(b)
    elseif b.kind == "reply" and pending and b.seq == pending.seq then
      remember(b.status)
      local info = b.info or (b.ok and "Done" or "Couldn't")
      note = { text = (b.ok and "" or "Blocked: ") .. tostring(info), ok = b.ok, untilT = os.clock() + 3 }
      if b.ok and pending.msg.cmd ~= "run" and not b.info then note = nil end
      pending = nil
    end
    draw()
  elseif e == "timer" and pending and a == pending.timer then
    if pending.tries >= 3 then
      note = { text = "No answer from the turtle", ok = false, untilT = os.clock() + 4 }
      pending = nil
    else
      pending.tries = pending.tries + 1
      pending.timer = os.startTimer(1.5)
      rednet.send(pending.to, pending.msg, PROTOCOL)
    end
    draw()
  elseif e == "timer" and a == redraw then
    openModems(); draw(); redraw = os.startTimer(2)
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, b, c)
    if id then act(id)
    else
      local hit = false
      for _, p in ipairs(pad) do if ui.hit(p, b, c) then send(sel, { cmd = p.cmd }); hit = true end end
      if not hit then for _, r in ipairs(rows) do if ui.hit(r, b, c) then sel = r.id end end end
    end
    draw()
  elseif e == "key" and sel and KEYMAP[a] then
    send(sel, { cmd = KEYMAP[a] }); draw()
  elseif e == "term_resize" then draw()
  end
end
