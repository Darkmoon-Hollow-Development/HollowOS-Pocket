-- HollowOS service: plays alerts through any speaker connected to the computer.
-- Red alerts (lockdowns, intruders, raids, incoming wormholes, low power...) get an alarm;
-- other important pop-ups (timers, landings, updates) get a chime. Settings > Alert sounds.

local cfg = hollow.config
local snd = {}
hollow.sounds = snd

local function speakers()
  local list = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "speaker" then list[#list + 1] = peripheral.wrap(n) end
  end
  return list
end

-- a tune is { {instrument, pitch, pause}, ... }; pitches are 0-24 note-block steps
local ALARM = { { "bit", 18, 0.15 }, { "bit", 12, 0.15 }, { "bit", 18, 0.15 }, { "bit", 12, 0.15 }, { "bit", 18, 0.15 }, { "bit", 12, 0 } }
local CHIME = { { "chime", 12, 0.2 }, { "chime", 19, 0 } }
-- the "ding-dong-ding" before an announcement
local PA = { { "bell", 16, 0.35 }, { "bell", 12, 0.35 }, { "bell", 9, 0.6 }, { "bell", 16, 0 } }

local queue = {}
local function play(tune)
  if cfg.sounds == false then return end
  if cfg.quiet and tune == CHIME then return end -- Quiet mode (the quick panel): no chimes
  if #speakers() == 0 then return end
  for _, n in ipairs(tune) do queue[#queue + 1] = n end
  os.queueEvent("hollow_sound")
end

function snd.test() play(CHIME) end
function snd.alarm() play(ALARM) end
function snd.chime() play(CHIME) end
function snd.pa() queue = {}; play(PA) end

local lastAlarm = -10
local timer = nil
local function step()
  if timer or #queue == 0 then return end
  local n = table.remove(queue, 1)
  for _, sp in ipairs(speakers()) do pcall(sp.playNote, n[1], 2, n[2]) end
  if n[3] > 0 then timer = os.startTimer(n[3]) else step() end
end

while true do
  local e, a, b = os.pullEvent()
  if e == "hollow_log" and b == "alert" then
    lastAlarm = os.clock()
    -- a lockdown already sounds the Security siren
    local siren = hollow.security and hollow.security.locked and not (cfg.security and cfg.security.siren == false)
    if not siren and os.clock() - (snd.lastAlarmPlayed or -10) > 2 then
      snd.lastAlarmPlayed = os.clock()
      queue = {} -- an alarm beats a chime that's still playing
      play(ALARM)
    end
  elseif e == "hollow_notices" then
    -- the pop-up for the same alert arrives alongside the log entry: don't chime over the alarm
    local n = hollow.notices and hollow.notices.list[1]
    if n and n.important and os.clock() - lastAlarm > 1 and #queue == 0 then play(CHIME) end
  elseif e == "hollow_sound" then
    step()
  elseif e == "timer" and a == timer then
    timer = nil
    step()
  end
end
