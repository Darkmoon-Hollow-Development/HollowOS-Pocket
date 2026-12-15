-- HollowOS service: base announcements.
-- hollow.announce(text) plays the PA chime on every speaker, puts a banner across every monitor
-- board, posts it in Minecraft chat (with an Advanced Peripherals Chat Box), pops it up on this
-- computer, and sends it to your other HollowOS computers (same network code).
-- It also announces things by itself: an incoming wormhole, a lockdown and its end, a meltdown
-- warning and a colony raid. Each can be turned off in the Announce app.

local cfg = hollow.config
cfg.announce = cfg.announce or {}
local ac = cfg.announce
if ac.speakers == nil then ac.speakers = true end
if ac.screens == nil then ac.screens = true end
if ac.chat == nil then ac.chat = true end
if ac.network == nil then ac.network = true end
ac.auto = ac.auto or {}
for _, k in ipairs({ "incoming", "lockdown", "meltdown", "raid" }) do
  if ac.auto[k] == nil then ac.auto[k] = true end
end

local an = { history = {} }
-- the automatic announcements, in plain words (the Announce app lists them)
an.AUTO = {
  { id = "incoming", label = "Incoming wormhole", text = "Unscheduled offworld activation" },
  { id = "lockdown", label = "Lockdown and all clear", text = "Security lockdown in effect" },
  { id = "meltdown", label = "Meltdown warning", text = "Warning: fission reactor meltdown imminent. Evacuate the reactor area." },
  { id = "raid", label = "Colony raid", text = "Colony under attack" },
}
local AUTOTEXT = {}
for _, a in ipairs(an.AUTO) do AUTOTEXT[a.id] = a.text end

local function colourFor(text)
  local t = text:lower()
  if t:find("clear") or t:find("lifted") then return colors.green end
  if t:find("warning") or t:find("lockdown") or t:find("attack") or t:find("offworld") or t:find("evacuate") then return colors.red end
  return colors.purple
end

-- opts: { remote = true (it came from another computer: don't send it on), from = label }
function hollow.announce(text, opts)
  opts = opts or {}
  text = tostring(text or ""):gsub("%s+", " ")
  if text == "" then return false end
  table.insert(an.history, 1, { text = text, time = textutils.formatTime(os.time(), false), from = opts.from })
  while #an.history > 30 do table.remove(an.history) end
  if ac.speakers and hollow.sounds and hollow.sounds.pa then hollow.sounds.pa() end
  if ac.screens and hollow.monitorBoards and hollow.monitorBoards.banner then
    hollow.monitorBoards.banner(text, 12, colourFor(text))
  end
  hollow.notify((opts.from and (opts.from .. ": ") or "Announcement: ") .. text, 8)
  if not opts.remote then
    if ac.chat and hollow.chatbox and hollow.chatbox.broadcast then hollow.chatbox.broadcast(text) end
    if ac.network and hollow.net and hollow.net.announce then pcall(hollow.net.announce, text) end
  end
  os.queueEvent("hollow_announce")
  return true
end
hollow.announcements = an

local function auto(id, text)
  if ac.auto[id] then hollow.announce(text or AUTOTEXT[id]) end
end

while true do
  local e, a, b = os.pullEvent()
  if e == "hollow_sgc_incoming" then auto("incoming")
  elseif e == "hollow_fission_danger" then auto("meltdown")
  elseif e == "hollow_colony_raid" then auto("raid")
  elseif e == "hollow_log" and type(a) == "string" then
    if a:find("^LOCKDOWN") then auto("lockdown", "Security lockdown in effect. " .. a:gsub("^LOCKDOWN:%s*", ""))
    elseif a:find("^Lockdown lifted") then auto("lockdown", "All clear: the lockdown has been lifted")
    end
  end
end
