-- HollowOS service: countdown timers (real time, kept across restarts) and daily alarms
-- (in-game time). Each one pops up an alert when it goes off.
local cfg = hollow.config
cfg.timers = cfg.timers or {}
local list = cfg.timers
local tm = {}
hollow.timers = tm

local function now() return os.epoch("utc") / 1000 end

function tm.list() return list end
function tm.remaining(t) return math.max(0, (t.endsAt or 0) - now()) end

function tm.addCountdown(name, seconds)
  list[#list + 1] = { kind = "countdown", name = name, seconds = seconds, endsAt = now() + seconds }
  hollow.saveConfig()
  os.queueEvent("hollow_timers")
end

function tm.addAlarm(name, hour)
  list[#list + 1] = { kind = "alarm", name = name, hour = hour, lastDay = nil }
  hollow.saveConfig()
  os.queueEvent("hollow_timers")
end

function tm.remove(i)
  table.remove(list, i)
  hollow.saveConfig()
  os.queueEvent("hollow_timers")
end

function tm.restart(i)
  local t = list[i]
  if t and t.kind == "countdown" then
    t.endsAt, t.done = now() + t.seconds, nil
    hollow.saveConfig()
    os.queueEvent("hollow_timers")
  end
end

local function check()
  local changed = false
  for _, t in ipairs(list) do
    if t.kind == "countdown" and not t.done and now() >= (t.endsAt or 0) then
      t.done = true
      changed = true
      hollow.notify("Timer: " .. t.name .. " is done", 8)
    elseif t.kind == "alarm" then
      local inWindow = (os.time() - t.hour) % 24 < 0.25
      if inWindow and t.lastDay ~= os.day() then
        t.lastDay = os.day()
        changed = true
        hollow.notify("Alarm: " .. t.name, 8)
      end
    end
  end
  if changed then hollow.saveConfig() end
  os.queueEvent("hollow_timers")
end

local timer = os.startTimer(1)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    check()
    timer = os.startTimer(1)
  end
end
