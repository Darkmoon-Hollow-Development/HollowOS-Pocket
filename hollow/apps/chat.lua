-- HollowOS Chat: talk to other computers over rednet (any modem works).
local ui, theme = hollow.ui, hollow.theme
local PROTOCOL = "hollow_chat"
local me = hollow.config.user or ("#" .. os.getComputerID())

local log = {}
local buf = ""
local modemName

local function openModem()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" then
      if not rednet.isOpen(n) then rednet.open(n) end
      return n
    end
  end
end

local function add(who, text, col)
  log[#log + 1] = { who = who, text = text, col = col }
  if #log > 200 then table.remove(log, 1) end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Chat", modemName and ("via " .. modemName) or "no modem")
  -- wrap messages bottom-up into the space between header and input
  local lines = {}
  for _, m in ipairs(log) do
    local prefix = m.who and (m.who .. ": ") or ""
    local wrapped = ui.wrap(prefix .. m.text, w - 2)
    for i, l in ipairs(wrapped) do
      lines[#lines + 1] = { text = l, who = (i == 1) and m.who or nil, col = m.col }
    end
  end
  local area = h - 3
  local start = math.max(1, #lines - area + 1)
  for i = start, #lines do
    local y = 2 + (i - start) + 1
    local l = lines[i]
    if l.who then
      ui.text(2, y, l.who .. ":", l.col or theme.accent, theme.bg)
      ui.text(2 + #l.who + 1, y, l.text:sub(#l.who + 2), theme.text, theme.bg)
    else
      ui.text(2, y, l.text, l.col or theme.text, theme.bg)
    end
  end
  -- input line
  ui.fill(1, h, w, 1, theme.panel)
  local shown = buf
  if #shown > w - 4 then shown = shown:sub(#shown - (w - 5)) end
  ui.text(2, h, "\26 " .. shown, theme.text, theme.panel)
  term.setCursorPos(4 + #shown, h)
  term.setTextColor(theme.text)
  term.setCursorBlink(true)
end

modemName = openModem()
if modemName then
  add(nil, "Connected. Say hi! Everyone in range on '" .. PROTOCOL .. "' sees this.", theme.dim)
  rednet.broadcast({ type = "join", user = me }, PROTOCOL)
else
  add(nil, "No modem found. Attach a wireless or ender modem.", theme.warn)
end
draw()

while true do
  local e, a, b, c = os.pullEvent()
  if e == "char" or e == "paste" then
    buf = buf .. a; draw()
  elseif e == "key" then
    if a == keys.backspace then buf = buf:sub(1, -2); draw()
    elseif (a == keys.enter or a == keys.numPadEnter) and buf ~= "" then
      if modemName then
        rednet.broadcast({ type = "msg", user = me, text = buf }, PROTOCOL)
        add(me, buf, theme.moon)
      else
        add(nil, "Not sent: no modem.", theme.err)
      end
      buf = ""
      draw()
    end
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" then
    local who = tostring(b.user or ("#" .. a))
    if b.type == "join" then add(nil, who .. " joined", theme.dim)
    elseif b.type == "msg" and b.text then
      add(who, tostring(b.text), theme.accent)
      hollow.notify(who .. ": " .. tostring(b.text))
    end
    draw()
  elseif e == "peripheral" or e == "peripheral_detach" then
    local before = modemName
    modemName = openModem()
    if modemName ~= before then
      add(nil, modemName and ("Modem connected: " .. modemName) or "Modem disconnected.", theme.dim)
    end
    draw()
  elseif e == "term_resize" then draw()
  end
end
