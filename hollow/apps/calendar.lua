-- HollowOS Calendar: events on Minecraft days, with reminders. The next two weeks at the top,
-- what's coming up underneath.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local C = hollow.calendar
local btns, rows, cells = {}, {}, {}
local sel = nil
local pickDay = nil

if not C then
  ui.clear(theme.bg); ui.header("Calendar")
  ui.text(2, 3, "The calendar service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function clockOf(hours)
  local h = math.floor(hours)
  local m = math.floor((hours - h) * 60 + 0.5)
  if m == 60 then h, m = h + 1, 0 end
  return string.format("%02d:%02d", h % 24, m)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local today = os.day()
  ui.header("Calendar", "Day " .. today .. ", " .. textutils.formatTime(os.time(), false))
  -- two weeks: 7 columns
  local cw = math.max(4, math.floor((w - 2) / 7))
  local up = C.upcoming()
  local has = {}
  for _, u in ipairs(up) do has[math.floor(u.at)] = (has[math.floor(u.at)] or 0) + 1 end
  cells = {}
  for r = 0, 1 do
    for c = 0, 6 do
      local d = today + r * 7 + c
      local x, y = 2 + c * cw, 3 + r * 2
      local isToday = d == today
      local isPick = d == pickDay
      local bg = isPick and theme.accent or (isToday and theme.panel or theme.bg)
      ui.fill(x, y, cw - 1, 1, bg)
      local label = tostring(d)
      ui.text(x, y, ui.trunc(label, cw - 2), isPick and theme.onAccent or (isToday and theme.moon or theme.text), bg)
      if has[d] then ui.text(x + cw - 2, y, "\7", colors.yellow, bg) end
      cells[#cells + 1] = { day = d, x = x, y = y, w = cw - 1, h = 1 }
    end
  end
  -- upcoming
  local y0 = 8
  ui.fill(1, y0 - 1, w, 1, theme.panel)
  ui.text(2, y0 - 1, pickDay and ("Day " .. pickDay) or "Coming up", theme.moon, theme.panel)
  rows = {}
  local list = {}
  for _, u in ipairs(up) do
    if not pickDay or math.floor(u.at) == pickDay then list[#list + 1] = u end
  end
  if #list == 0 then ui.text(2, y0 + 1, pickDay and "Nothing that day." or "Nothing planned. Press New event.", theme.dim, theme.bg) end
  for i = 1, h - y0 - 1 do
    local u = list[i]
    if not u then break end
    local y = y0 + i - 1
    local on = sel == u.e.id
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local d = math.floor(u.at)
    local when = (d == today and "Today" or (d == today + 1 and "Tomorrow" or ("Day " .. d))) .. " " .. clockOf((u.at - d) * 24)
    ui.text(2, y, when, on and theme.onAccent or theme.moon, bg)
    local rep = (u.e["repeat"] == "daily" and " (daily)") or (u.e["repeat"] == "weekly" and " (weekly)") or ""
    ui.text(2 + #when + 2, y, ui.trunc(u.e.title .. rep, w - #when - 5), on and theme.onAccent or theme.text, bg)
    rows[#rows + 1] = { id = u.e.id, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "new", label = "New event" } }
  if sel then items[#items + 1] = { id = "delete", label = "Delete", bg = theme.bar, fg = theme.err } end
  if pickDay then items[#items + 1] = { id = "all", label = "Show all", bg = theme.bar, fg = theme.text } end
  btns = ui.buttonRow(2, h, items, w)
end

local function new()
  local title = ui.prompt("New event", "What is it? (like \"Raid night\" or \"Harvest\")", "")
  if not title or title == "" then return end
  local day = tonumber(ui.prompt("New event", "Which Minecraft day? Today is day " .. os.day() .. ".", tostring(pickDay or os.day())) or "")
  if not day then return end
  local tm = C.parseTime(ui.prompt("New event", "What time? (24 hour, like 18:00; sunset is about 18:00)", "18:00"))
  if not tm then ui.alert("Calendar", "That time didn't make sense. Use hh:mm, like 18:30."); return end
  local r = ui.choose("Repeat", { "Just once", "Every day", "Every week" }) or 1
  local warn = ({ 0, 1, 3 })[ui.choose("Remind me before", { "Only when it starts", "An hour before (game time)", "3 hours before" }) or 1]
  C.add({ title = title, day = math.floor(day), time = tm, ["repeat"] = ({ "none", "daily", "weekly" })[r], warn = warn })
  hollow.notify("Added: " .. title, 3)
end

draw()
local timer = os.startTimer(5)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_calendar" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then draw(); timer = os.startTimer(5)
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "new" then new()
    elseif id == "delete" and sel then C.remove(sel); sel = nil
    elseif id == "all" then pickDay = nil
    else
      for _, c in ipairs(cells) do if ui.hit(c, x, y) then pickDay = (pickDay == c.day) and nil or c.day end end
      local hit = nil
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then hit = r.id end end
      if hit then sel = (sel == hit) and nil or hit end
    end
    draw()
  end
end
