-- HollowOS Timers: countdowns (real time) and daily alarms (in-game time).
local ui, theme = hollow.ui, hollow.theme
local tm = hollow.timers
local sel = nil
local rows, btns = {}, {}

if not tm then
  ui.clear(theme.bg); ui.header("Timers")
  ui.text(2, 3, "The timers service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function clockText(h)
  local hh, mm = math.floor(h), math.floor((h % 1) * 60 + 0.5)
  if mm == 60 then hh, mm = hh + 1, 0 end
  local ampm = hh % 24 >= 12 and "PM" or "AM"
  local h12 = hh % 12; if h12 == 0 then h12 = 12 end
  return string.format("%d:%02d %s", h12, mm, ampm)
end

local function left(s)
  s = math.ceil(s)
  if s >= 3600 then return string.format("%d:%02d:%02d", math.floor(s / 3600), math.floor(s % 3600 / 60), s % 60) end
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

-- "5", "5m", "90s", "1h30", "1:30" (minutes:seconds) -> seconds
local function parseDuration(s)
  s = (s or ""):lower():gsub("%s", "")
  if s == "" then return end
  local m, sec = s:match("^(%d+):(%d%d)$")
  if m then return tonumber(m) * 60 + tonumber(sec) end
  local total, found = 0, false
  for n, unit in s:gmatch("(%d+%.?%d*)([hms]?)") do
    found = true
    n = tonumber(n)
    if unit == "h" then total = total + n * 3600
    elseif unit == "s" then total = total + n
    else total = total + n * 60 end -- plain numbers are minutes
  end
  if found and total > 0 then return math.floor(total) end
end

local function parseTime(s)
  s = (s or ""):lower():gsub("%s", "")
  local h, m, ap = s:match("^(%d+):?(%d*)([ap]?)m?$")
  h, m = tonumber(h), tonumber(m ~= "" and m or "0")
  if not h or not m or m > 59 then return end
  if ap == "p" and h < 12 then h = h + 12 elseif ap == "a" and h == 12 then h = 0 end
  if h > 23 then return end
  return h + m / 60
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local list = tm.list()
  ui.header("Timers", "In-game " .. textutils.formatTime(os.time(), false))
  rows = {}
  if #list == 0 then
    for i, l in ipairs(ui.wrap("No timers. New timer counts down real minutes (for a furnace, a crop, a break). New alarm goes off every in-game day at a time you pick.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
  end
  for i, t in ipairs(list) do
    local y = 2 + i
    if y > h - 2 then break end
    local on = i == sel
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local right, col
    if t.kind == "countdown" then
      if t.done then right, col = "DONE", colors.yellow
      else right, col = left(tm.remaining(t)), theme.ok end
      ui.text(2, y, "\7", t.done and colors.yellow or theme.ok, bg)
    else
      right, col = clockText(t.hour) .. " daily", theme.moon
      ui.text(2, y, "@", theme.moon, bg)
    end
    ui.text(4, y, ui.trunc(t.name, w - #right - 6), on and theme.onAccent or theme.text, bg)
    ui.text(w - #right, y, right, on and theme.onAccent or col, bg)
    rows[#rows + 1] = { idx = i, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "timer", label = "New timer" },
    { id = "alarm", label = "New alarm", bg = theme.bar, fg = theme.text },
  }
  local t = sel and list[sel]
  if t then
    if t.kind == "countdown" then items[#items + 1] = { id = "again", label = "Restart", bg = theme.bar, fg = theme.text } end
    items[#items + 1] = { id = "remove", label = "Remove", bg = theme.bar, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  if id == "timer" then
    local d = parseDuration(ui.prompt("New timer", "How long? Minutes, or like 1h30, 90s, 4:30:", "5"))
    if not d then return end
    local n = ui.prompt("New timer", "Name it:", "Timer")
    if not n or n == "" then return end
    tm.addCountdown(n, d)
  elseif id == "alarm" then
    local t = parseTime(ui.prompt("New alarm", "In-game time, like 6:00 AM or 18:30:", "6:00 AM"))
    if not t then return end
    local n = ui.prompt("New alarm", "Name it:", "Alarm")
    if not n or n == "" then return end
    tm.addAlarm(n, t)
  elseif id == "again" and sel then tm.restart(sel)
  elseif id == "remove" and sel then tm.remove(sel); sel = nil
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_timers" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit = false
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then sel = (sel == r.idx) and nil or r.idx; hit = true end end
      if not hit then sel = nil end
    end
    draw()
  end
end
