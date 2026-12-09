-- HollowOS service: Calendar reminders. Events happen on a Minecraft day at a Minecraft time; this
-- pops up (and chimes) when one starts, and a little before if asked. Repeating events come back.
local cfg = hollow.config
cfg.calendar = cfg.calendar or {}
local cal = cfg.calendar
cal.events = cal.events or {}

local C = {}
hollow.calendar = C

-- "hh:mm" (24h) -> Minecraft hours (0-24)
function C.parseTime(s)
  local h, m = tostring(s or ""):match("^(%d%d?):(%d%d)$")
  if not h then h = tostring(s or ""):match("^(%d%d?)$"); m = "0" end
  h, m = tonumber(h), tonumber(m)
  if not h or h > 23 or m > 59 then return nil end
  return h + m / 60
end

-- the next time an event happens, as an absolute "day + hours/24", or nil if it's over
local function nextAt(e, nowAbs)
  local at = e.day + e.time / 24
  if e["repeat"] == "daily" then
    while at < nowAbs - 0.0001 do at = at + 1 end
  elseif e["repeat"] == "weekly" then
    while at < nowAbs - 0.0001 do at = at + 7 end
  end
  return at
end
local function now() return os.day() + os.time() / 24 end
C.nextAt = function(e) return nextAt(e, now()) end
C.now = now

function C.add(e)
  e.id = tostring(os.epoch("utc"))
  cal.events[#cal.events + 1] = e
  hollow.saveConfig()
  os.queueEvent("hollow_calendar")
end
function C.remove(id)
  for i = #cal.events, 1, -1 do if cal.events[i].id == id then table.remove(cal.events, i) end end
  hollow.saveConfig()
  os.queueEvent("hollow_calendar")
end

-- upcoming events, soonest first: { e = event, at = absolute day }
function C.upcoming(limit)
  local out, t = {}, now()
  for _, e in ipairs(cal.events) do
    local at = nextAt(e, t)
    if at >= t - 0.0001 then out[#out + 1] = { e = e, at = at } end
  end
  table.sort(out, function(a, b) return a.at < b.at end)
  while limit and #out > limit do table.remove(out) end
  return out
end

-- tidy: one-off events more than a day past are removed
local function tidy()
  local t, changed = now(), false
  for i = #cal.events, 1, -1 do
    local e = cal.events[i]
    if (e["repeat"] or "none") == "none" and e.day + e.time / 24 < t - 1 then table.remove(cal.events, i); changed = true end
  end
  if changed then hollow.saveConfig() end
end

local fired = {} -- "id@at" -> true
local function check()
  local t = now()
  for _, e in ipairs(cal.events) do
    local at = nextAt(e, t - 0.01)
    local key = e.id .. "@" .. string.format("%.3f", at)
    -- Minecraft time moves ~72x real time: an hour of game time is 50 real seconds
    if t >= at and t - at < 0.02 and not fired[key] then
      fired[key] = true
      hollow.notify("Now: " .. e.title, 8)
      if hollow.sounds then pcall(hollow.sounds.chime) end
    end
    if (e.warn or 0) > 0 then
      local wkey = key .. "w"
      local wat = at - e.warn / 24
      if t >= wat and t < at and not fired[wkey] then
        fired[wkey] = true
        hollow.notify("In " .. e.warn .. " hour" .. (e.warn == 1 and "" or "s") .. ": " .. e.title, 6)
      end
    end
  end
end

tidy()
local timer = os.startTimer(2)
while true do
  local ev, a = os.pullEvent()
  if ev == "timer" and a == timer then
    pcall(check)
    timer = os.startTimer(2)
  end
end
