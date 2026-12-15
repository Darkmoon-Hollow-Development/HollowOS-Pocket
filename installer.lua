-- HollowOS Pocket 1.16.0 installer  |  Darkmoon Hollow Development
-- Usage:  installer            install or update HollowOS
--         installer display    set this computer up as a HollowOS Display (remote monitors)
--         installer uninstall  remove HollowOS (keeps your other files)

local VERSION = "1.16.0"
local FILES = {
  { path = "hollow/boot.lua", data = [[
-- HollowOS boot: splash, first-run setup, login, then the desktop.
-- Darkmoon Hollow Development

local ROOT = "/hollow"
local VERSION = "1.41.0"
local CONFIG = ROOT .. "/data/config"
local bootShell = shell

-- An edition (like HollowOS Pocket) ships a profile.lua: its name, version, repo, apps and services.
local PROFILE = nil
if fs.exists(ROOT .. "/profile.lua") then
  local ok, p = pcall(dofile, ROOT .. "/profile.lua")
  if ok and type(p) == "table" then PROFILE = p end
end
if PROFILE and PROFILE.version then VERSION = PROFILE.version end
local NAME = (PROFILE and PROFILE.name) or "HollowOS"

if not term.isColour() then
  print("HollowOS needs an Advanced Computer (colour + mouse).")
  return
end

local theme = dofile(ROOT .. "/lib/theme.lua")
local ui = dofile(ROOT .. "/lib/ui.lua")
local sha256 = dofile(ROOT .. "/lib/sha256.lua")
ui.init(theme)

-- Config ---------------------------------------------------------------------

local defaults = { accent = "moonfire", splash = true, requireLogin = true }

local function loadConfig()
  local cfg
  if fs.exists(CONFIG) then
    local f = fs.open(CONFIG, "r")
    cfg = textutils.unserialize(f.readAll())
    f.close()
  end
  cfg = type(cfg) == "table" and cfg or {}
  -- the edition's own defaults first (a table is copied, so it can be changed later)
  for k, v in pairs(PROFILE and PROFILE.defaults or {}) do
    if cfg[k] == nil then cfg[k] = type(v) == "table" and textutils.unserialize(textutils.serialize(v)) or v end
  end
  for k, v in pairs(defaults) do if cfg[k] == nil then cfg[k] = v end end
  return cfg
end

local config = loadConfig()

local function saveConfig()
  local f = fs.open(CONFIG, "w")
  f.write(textutils.serialize(config))
  f.close()
end

local function newSalt()
  math.randomseed(os.epoch("utc") + os.getComputerID())
  local t = {}
  for i = 1, 16 do t[i] = string.format("%02x", math.random(0, 255)) end
  return table.concat(t)
end

local function setPassword(pw)
  if not pw or pw == "" then
    config.salt, config.hash = nil, nil
  else
    config.salt = newSalt()
    config.hash = sha256(config.salt .. pw)
  end
  saveConfig()
end

local function checkPassword(pw)
  if not config.hash then return true end
  return sha256(config.salt .. (pw or "")) == config.hash
end

-- Accounts. The owner is config.user / config.hash (always an admin). config.users holds the
-- others: { name, salt, hash, role = "admin" | "user" | "guest" }.
config.users = config.users or {}
local ROLES = {
  admin = nil, -- everything
  -- users: everything except changing the computer itself
  user = { settings = false, terminal = false, lua = false, automation = false, monitors = false, devices = false, redstone = false, network = false, store = false },
  -- guests: only harmless apps
  guest = { map = true, world = true, todo = true, images = true, hollywood = true, chat = true, calculator = true, timers = true, whatsnew = true, alerts = true, notes = true, browser = true, messages = true, quests = true, calendar = true },
}
local current = { name = nil, role = "admin" } -- name nil: the owner (config.user, set during setup)

local function accounts()
  local list = { { name = config.user or "owner", role = "admin", owner = true } }
  for _, u in ipairs(config.users) do list[#list + 1] = u end
  return list
end

local function checkAccount(acc, pw)
  if acc.owner then return checkPassword(pw) end
  if not acc.hash then return true end
  return sha256(acc.salt .. (pw or "")) == acc.hash
end

-- Display: the computer's own screen, or a monitor picked in the Monitors app.
local native, displayName = term.native(), nil
if config.display and peripheral.getType(config.display) == "monitor" then
  local mon = peripheral.wrap(config.display)
  if mon.isColour() then
    for _, scale in ipairs({ 1, 0.5 }) do
      mon.setTextScale(scale)
      local w, h = mon.getSize()
      if w >= 39 and h >= 13 then break end
    end
    native, displayName = mon, config.display
  end
end

if displayName then
  -- leave a note on the computer's own screen
  local n = term.native()
  theme.apply(n)
  n.setBackgroundColor(theme.bg)
  n.clear()
  n.setCursorPos(2, 2)
  n.setTextColor(theme.accent)
  n.write("HollowOS")
  n.setTextColor(theme.text)
  n.setCursorPos(2, 4)
  n.write("The desktop is on monitor " .. displayName .. ".")
  n.setCursorPos(2, 5)
  n.write("Touch the monitor; type here.")
  n.setCursorPos(2, 7)
  n.setTextColor(theme.dim)
  n.write("Change it in the Monitors app.")
  -- touching that monitor works like clicking
  local yield = coroutine.yield
  os.pullEventRaw = function(filter)
    while true do
      local ev = table.pack(yield())
      if ev[1] == "monitor_touch" and ev[2] == displayName then
        os.queueEvent("mouse_up", 1, ev[3], ev[4])
        ev = { "mouse_click", 1, ev[3], ev[4], n = 4 }
      end
      if filter == nil or ev[1] == filter or ev[1] == "terminate" then
        return table.unpack(ev, 1, ev.n)
      end
    end
  end
end
term.redirect(native)

theme.setScheme(config.scheme)
theme.apply(native)
theme.setAccent(config.accent)

-- Native-screen helpers ------------------------------------------------------

local W, H = native.getSize()
local hollow -- the API table, filled in further down (the lock screen reads it)

local function starfield()
  ui.fill(1, 1, W, H, theme.bg)
  local seed = 7 + os.getComputerID()
  local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n end
  for _ = 1, math.floor(W * H / 22) do
    local x, y = rnd(W) + 1, rnd(H) + 1
    local big = rnd(5) == 0
    ui.text(x, y, big and "+" or ".", big and theme.moon or theme.panel, theme.bg)
  end
end

local function confirmNative(title, msg)
  local prev = term.redirect(native)
  local pe = os.pullEvent
  os.pullEvent = os.pullEventRaw -- Ctrl+T must not kill the desktop
  local ok, r = pcall(ui.confirm, title, msg)
  os.pullEvent = pe
  term.redirect(prev)
  os.queueEvent("hollow_redraw") -- put the desktop back over the box
  return ok and r
end

-- Splash -----------------------------------------------------------------------

local function splash()
  starfield()
  local art = H >= 16 and ui.moonBig or ui.moonSmall
  local top = math.max(1, math.floor((H - (#art + 6)) / 2))
  ui.drawArt(math.floor((W - #art[1]) / 2) + 1, top, art, theme.moon)
  local ty = top + #art + 1
  ui.fill(1, ty, W, 4, theme.bg)
  ui.center(ty, W >= 24 and "D A R K M O O N   H O L L O W" or "DARKMOON HOLLOW", theme.text, theme.bg)
  ui.center(ty + 1, NAME .. " " .. VERSION, theme.accent, theme.bg)
  local bw = math.min(30, W - 6)
  local bx = math.floor((W - bw) / 2) + 1
  ui.fill(bx, ty + 3, bw, 1, theme.panel)
  ui.center(H, "Press S for a safe shell", theme.dim, theme.bg)

  local safe = false
  local step = 0
  local timer = os.startTimer(0.05)
  while step < bw do
    local e, a = os.pullEventRaw()
    if e == "timer" and a == timer then
      step = step + math.max(1, math.floor(bw / 20))
      ui.fill(bx, ty + 3, math.min(step, bw), 1, theme.accent)
      timer = os.startTimer(0.05)
    elseif (e == "key" and a == keys.s) or (e == "char" and a == "s") then
      safe = true
    end
  end
  sleep(0.15)
  return safe
end

-- Login ------------------------------------------------------------------------

-- Draws the login card. Returns the password field position and buttons.
local function loginCard(title, sub)
  starfield()
  local cw = math.min(W - 2, 34)
  local ch = 11
  local cx = math.floor((W - cw) / 2) + 1
  local cy = math.max(1, math.floor((H - ch) / 2))
  ui.fill(cx, cy, cw, ch, theme.panel)
  ui.fill(cx, cy, cw, 1, theme.bar)
  ui.text(cx, cy, " ", nil, theme.accent)
  ui.text(cx + 2, cy, "Darkmoon Hollow", theme.text, theme.bar)
  ui.drawArt(cx + 2, cy + 2, ui.moonSmall, theme.moon, theme.bg)
  ui.text(cx + 10, cy + 2, ui.trunc(title, cw - 12), theme.text, theme.panel)
  ui.text(cx + 10, cy + 3, ui.trunc(sub or "", cw - 12), theme.dim, theme.panel)
  ui.text(cx + 10, cy + 4, ui.trunc(os.getComputerLabel() or ("Computer #" .. os.getComputerID()), cw - 12), theme.dim, theme.panel)
  local field = { x = cx + 2, y = cy + 7, w = cw - 4 }
  ui.text(cx + 2, cy + 6, "Password", theme.dim, theme.panel)
  ui.fill(field.x, field.y, field.w, 1, theme.bg)
  local status = { x = cx + 2, y = cy + 8, w = cw - 4 }
  local btns = ui.buttonRow(cx + 2, cy + 9, {
    { id = "go", label = "Unlock" },
    { id = "reboot", label = "Restart", bg = theme.bg, fg = theme.text },
    { id = "off", label = "Off", bg = theme.bg, fg = theme.err },
  }, cx + cw - 2)
  -- on the lock screen (services running): what's going on, without unlocking
  local bits = {}
  local n = hollow and hollow.notices
  if n and n.unread > 0 then bits[#bits + 1] = { n.unread .. " alert" .. (n.unread == 1 and "" or "s"), colors.yellow } end
  if hollow and hollow.security and hollow.security.locked then bits[#bits + 1] = { "LOCKDOWN", theme.err } end
  local p = hollow and hollow.power
  if p and p.capacity > 0 then
    local pct = math.floor(p.stored / p.capacity * 100)
    bits[#bits + 1] = { "Power " .. pct .. "%", pct < 15 and theme.err or theme.ok }
  end
  local g = hollow and hollow.sgc and hollow.sgc.state
  if g then
    local st = g.incoming and "INCOMING" or (g.open and "open" or (g.dialing and "dialing" or "idle"))
    bits[#bits + 1] = { "Gate " .. st, g.incoming and theme.err or theme.moon }
  end
  local a = hollow and hollow.automation
  if a and #a.intruders > 0 then bits[#bits + 1] = { "Intruder: " .. a.intruders[1], theme.err } end
  local net = hollow and hollow.net
  if net and net.unread and net.unread > 0 then bits[#bits + 1] = { net.unread .. " message" .. (net.unread == 1 and "" or "s"), colors.cyan } end
  if hollow and (hollow.questsReady or 0) > 0 then bits[#bits + 1] = { hollow.questsReady .. " quest" .. (hollow.questsReady == 1 and "" or "s") .. " ready", colors.yellow } end
  -- the day and time above the card, like a Windows lock screen
  if hollow and cy >= 3 then
    local t = textutils.formatTime(os.time(), false) .. "  Day " .. os.day()
    ui.text(math.floor((W - #t) / 2) + 1, math.max(1, cy - 2), t, theme.text, theme.bg)
  end
  if #bits > 0 then
    ui.fill(1, H, W, 1, theme.bar)
    local x = 2
    for _, b in ipairs(bits) do
      if x + #b[1] > W then break end
      ui.text(x, H, b[1], b[2], theme.bar)
      x = x + #b[1] + 3
    end
  end
  return field, status, btns
end

local function login(title, sub)
  local list = accounts()
  local pick = 1
  for i, acc in ipairs(list) do if acc.name == (current.name or config.user) then pick = i end end
  local field, status, btns, userBtn
  local function card()
    local acc = list[pick]
    field, status, btns = loginCard(title or ("Welcome back, " .. (acc.name or "friend")), sub or "Enter your password")
    userBtn = nil
    if #list > 1 then
      -- more than one account: click the name to switch
      local t = " " .. ui.trunc(acc.name, field.w - 12) .. " (" .. acc.role .. ") \16 "
      ui.text(field.x + field.w - #t, field.y - 1, t, theme.onAccent, theme.accent)
      userBtn = { x = field.x + field.w - #t, y = field.y - 1, w = #t, h = 1 }
    end
  end
  card()
  local buf = ""
  while true do
    local v, click = ui.input(field.x, field.y, field.w, { mask = "\7", bg = theme.bg, raw = true, default = buf })
    local action
    if v then action = "go"; buf = v
    else
      buf = click.buf
      action = ui.hitAny(btns, click.x, click.y)
      if not action and userBtn and ui.hit(userBtn, click.x, click.y) then action = "user" end
    end
    if action == "user" then
      pick = pick % #list + 1
      buf = ""
      card()
    elseif action == "go" then
      if checkAccount(list[pick], buf) then
        local changed = (current.name or config.user) ~= list[pick].name
        current = { name = (not list[pick].owner) and list[pick].name or nil, role = list[pick].role }
        if changed and hollow and hollow.redraw then hollow.redraw() end
        return true
      end
      buf = ""
      ui.fill(status.x, status.y, status.w, 1, theme.panel)
      ui.text(status.x, status.y, "Incorrect password", theme.err, theme.panel)
    elseif action == "reboot" then os.reboot()
    elseif action == "off" then os.shutdown()
    end
  end
end

local function lockScreen()
  if config.hash then
    login("Locked", "Signed in as " .. (current.name or config.user or "user"))
  else
    local field, status, btns = loginCard("Locked", "No password set")
    ui.fill(field.x, field.y - 1, field.w, 2, theme.panel)
    ui.text(field.x, field.y, "Click Unlock or press Enter", theme.dim, theme.panel)
    while true do
      local e, a, x, y = os.pullEventRaw()
      if (e == "key" and (a == keys.enter or a == keys.numPadEnter)) then break end
      if e == "mouse_click" then
        local id = ui.hitAny(btns, x, y)
        if id == "go" then break
        elseif id == "reboot" then os.reboot()
        elseif id == "off" then os.shutdown() end
      end
    end
  end
end

-- First-run setup --------------------------------------------------------------

local function setupStep(step, total, heading, help, default, mask)
  starfield()
  local cw = math.min(W - 2, 40)
  local ch = 10
  local cx = math.floor((W - cw) / 2) + 1
  local cy = math.max(1, math.floor((H - ch) / 2))
  ui.fill(cx, cy, cw, ch, theme.panel)
  ui.fill(cx, cy, cw, 1, theme.bar)
  ui.text(cx, cy, " ", nil, theme.accent)
  ui.text(cx + 2, cy, "Welcome to " .. NAME, theme.text, theme.bar)
  local stepTxt = step .. "/" .. total
  ui.text(cx + cw - #stepTxt - 1, cy, stepTxt, theme.dim, theme.bar)
  ui.text(cx + 2, cy + 2, ui.trunc(heading, cw - 4), theme.text, theme.panel)
  local lines = ui.wrap(help, cw - 4)
  for i = 1, math.min(2, #lines) do ui.text(cx + 2, cy + 2 + i, lines[i], theme.dim, theme.panel) end
  local fy = cy + 6
  ui.fill(cx + 2, fy, cw - 4, 1, theme.bg)
  local next = ui.button(cx + cw - 8, cy + 8, "Next")
  local buf = default or ""
  while true do
    local v, click = ui.input(cx + 2, fy, cw - 4, { default = buf, mask = mask, bg = theme.bg, raw = true })
    if v then return v end
    buf = click.buf
    if ui.hit(next, click.x, click.y) then return buf end
  end
end

local function firstRunSetup()
  local label = setupStep(1, 3, "Name this computer",
    "Shown on the login screen and to other computers.",
    os.getComputerLabel() or ("Hollow-" .. os.getComputerID()))
  if label ~= "" then os.setComputerLabel(label) end

  local user
  repeat
    user = setupStep(2, 3, "Choose a username", "This is how HollowOS greets you.", "")
  until user ~= ""
  config.user = user

  while true do
    local pw = setupStep(3, 3, "Set a password", "Leave empty for no password. You can change it in Settings.", "", "\7")
    if pw == "" then
      config.requireLogin = false
      setPassword(nil)
      break
    end
    local again = setupStep(3, 3, "Confirm your password", "Type the same password again.", "", "\7")
    if again == pw then
      config.requireLogin = true
      setPassword(pw)
      break
    end
  end
  config.setupDone = true
  saveConfig()
end

-- Apps ---------------------------------------------------------------------------

local apps = {
  { id = "trash",     name = "Recycle Bin", icon = "\\/", bg = colors.lightGray, fg = colors.black },
  { id = "files",     name = "Files",     icon = "[]", bg = colors.purple,    fg = colors.white },
  { id = "terminal",  name = "Terminal",  icon = ">_", bg = colors.gray,      fg = colors.lime },
  { id = "editor",    name = "Editor",    icon = "Ed", bg = colors.magenta,   fg = colors.white },
  { id = "browser",   name = "Browser",   icon = "//", bg = colors.white,     fg = colors.black },
  { id = "colony",    name = "Colony",    icon = "MC", bg = colors.orange,    fg = colors.white },
  { id = "map",       name = "Map",       icon = "N+", bg = colors.gray,      fg = colors.yellow },
  { id = "stargate",  name = "Stargate",  icon = "()", bg = colors.lightBlue, fg = colors.black },
  { id = "security",  name = "Security",  icon = "!!", bg = colors.yellow,    fg = colors.black },
  { id = "storage",   name = "Storage",   icon = "RS", bg = colors.brown,     fg = colors.white },
  { id = "fusion",    name = "Fusion",    icon = "Fu", bg = colors.cyan,      fg = colors.black },
  { id = "fission",   name = "Fission",   icon = "Fi", bg = colors.lime,      fg = colors.black },
  { id = "reactors",  name = "Reactors",  icon = "Rx", bg = colors.orange,    fg = colors.black },
  { id = "turbines",  name = "Turbines",  icon = "Tb", bg = colors.lightBlue, fg = colors.black },
  { id = "power",     name = "Power",     icon = "+-", bg = colors.red,       fg = colors.yellow },
  { id = "automation", name = "Automate",   icon = "=>", bg = colors.purple,   fg = colors.yellow },
  { id = "monitors",  name = "Monitors",  icon = "TV", bg = colors.pink,      fg = colors.black },
  { id = "lua",       name = "Lua",       icon = "Lu", bg = colors.blue,      fg = colors.lightBlue },
  { id = "system",    name = "System",    icon = "%%", bg = colors.green,      fg = colors.black },
  { id = "devices",   name = "Devices",   icon = "<>", bg = colors.orange,    fg = colors.black },
  { id = "redstone",  name = "Redstone",  icon = "Rd", bg = colors.red,       fg = colors.white },
  { id = "chat",      name = "Chat",      icon = "@",  bg = colors.lime,     fg = colors.black },
  { id = "chests",    name = "Chests",    icon = "[=", bg = colors.brown,     fg = colors.yellow },
  { id = "base",      name = "Base",      icon = "<>", bg = colors.purple,    fg = colors.white },
  { id = "turtles",   name = "Turtles",   icon = "T>", bg = colors.green,     fg = colors.black },
  { id = "todo",      name = "To-do",     icon = "[x", bg = colors.lime,      fg = colors.black },
  { id = "radar",     name = "Radar",     icon = "(@", bg = colors.green,     fg = colors.black },
  { id = "cameras",   name = "Cameras",   icon = "[o", bg = colors.gray,      fg = colors.white },
  { id = "world",     name = "World",     icon = "~*", bg = colors.lightBlue, fg = colors.black },
  { id = "timers",    name = "Timers",    icon = "(:", bg = colors.cyan,      fg = colors.black },
  { id = "calculator", name = "Calc",     icon = "+=", bg = colors.gray,      fg = colors.white },
  { id = "hollywood", name = "Hollywood", icon = ">_", bg = colors.black,     fg = colors.green },
  { id = "images",    name = "Images",    icon = "/\\", bg = colors.pink,     fg = colors.black },
  { id = "notes",     name = "Notes",     icon = "N:", bg = colors.white,     fg = colors.purple },
  { id = "whatsnew",  name = "Changes",   icon = "*!", bg = colors.magenta, fg = colors.white },
  { id = "alerts",    name = "Alerts",    icon = "\4", bg = colors.yellow,    fg = colors.black },
  { id = "announce",  name = "Announce",  icon = "PA", bg = colors.purple,    fg = colors.white },
  { id = "calendar",  name = "Calendar",  icon = "31", bg = colors.red,       fg = colors.white },
  { id = "quests",    name = "Quests",    icon = "!?", bg = colors.orange,    fg = colors.black },
  { id = "messages",  name = "Messages",  icon = "@>", bg = colors.cyan,      fg = colors.black },
  { id = "network",   name = "Network",   icon = "<>", bg = colors.blue,      fg = colors.white },
  { id = "store",     name = "App Store", icon = "+$", bg = colors.green,     fg = colors.black },
  { id = "settings",  name = "Settings",  icon = "**", bg = colors.lightGray, fg = colors.black },
}
if PROFILE and PROFILE.apps then
  -- in the profile's order
  local byId, kept = {}, {}
  for _, a in ipairs(apps) do byId[a.id] = a end
  for _, id in ipairs(PROFILE.apps) do if byId[id] then kept[#kept + 1] = byId[id] end end
  apps = kept
end
for _, a in ipairs(apps) do a.path = ROOT .. "/apps/" .. a.id .. ".lua" end

-- Apps installed from the App Store live in /hollow/store and are listed in config.storeApps
local function registerApps()
  for i = #apps, 1, -1 do if apps[i].store then table.remove(apps, i) end end
  -- they go just before Settings
  local at = #apps + 1
  for i, a in ipairs(apps) do if a.id == "settings" then at = i end end
  for _, s in ipairs(config.storeApps or {}) do
    local path = s.path or (ROOT .. "/store/" .. s.id .. ".lua")
    if fs.exists(path) then -- (an app on a disk that's been taken out just isn't listed)
      table.insert(apps, at, { id = "store_" .. s.id, name = s.name, icon = tostring(s.icon or "??"),
        bg = colors[s.bg] or colors.gray, fg = colors[s.fg] or colors.white, path = path, store = true })
      at = at + 1
    end
  end
end
registerApps()

-- Public API for apps -----------------------------------------------------------

hollow = {
  version = VERSION,
  name = NAME,
  profile = PROFILE,
  root = ROOT,
  theme = theme,
  ui = ui,
  config = config,
  apps = apps,
  sha256 = sha256,
}
function hollow.saveConfig() saveConfig() end
function hollow.registerApps() registerApps(); os.queueEvent("hollow_redraw") end
function hollow.setPassword(pw) setPassword(pw) end
function hollow.checkPassword(pw) return checkPassword(pw) end
function hollow.hasPassword() return config.hash ~= nil end
function hollow.confirmNative(t, m) return confirmNative(t, m) end

-- Accounts
function hollow.user() return current.name or config.user, current.role end
function hollow.canOpen(id)
  local rules = ROLES[current.role]
  if not rules then return true end
  if current.role == "guest" then return rules[id] == true end
  return rules[id] ~= false
end
function hollow.redraw()
  -- close apps the new user may not use
  if hollow.processes then
    for _, p in ipairs(hollow.processes()) do
      for _, a in ipairs(apps) do
        if a.name == p.title and not hollow.canOpen(a.id) then pcall(hollow.kill, p.pid) end
      end
    end
  end
  os.queueEvent("hollow_redraw")
end
function hollow.accounts() return accounts() end
function hollow.addUser(name, pw, role)
  local u = { name = name, role = role }
  if pw and pw ~= "" then u.salt = newSalt(); u.hash = sha256(u.salt .. pw) end
  config.users[#config.users + 1] = u
  saveConfig()
end
function hollow.removeUser(name)
  for i, u in ipairs(config.users) do if u.name == name then table.remove(config.users, i); break end end
  saveConfig()
end
function hollow.setUserRole(name, role)
  for _, u in ipairs(config.users) do if u.name == name then u.role = role end end
  saveConfig()
end
function hollow.setUserPassword(name, pw)
  for _, u in ipairs(config.users) do
    if u.name == name then
      if pw and pw ~= "" then u.salt = newSalt(); u.hash = sha256(u.salt .. pw) else u.salt, u.hash = nil, nil end
    end
  end
  saveConfig()
end
function hollow.setScheme(id)
  theme.setScheme(id)
  config.scheme = theme.schemeId
  saveConfig()
  theme.apply()
  os.queueEvent("hollow_restyle") -- every app redraws in the new colours
end

function hollow.setAccent(id)
  theme.setAccent(id)
  config.accent = theme.accentId
  saveConfig()
  os.queueEvent("hollow_redraw")
end

-- Boot -------------------------------------------------------------------------

local function main()
  local safe = false
  if config.splash then safe = splash() end

  local justSetUp = not config.setupDone
  if justSetUp then firstRunSetup() end

  if safe then
    if config.requireLogin and config.hash then login() end
    if current.role ~= "admin" then os.reboot() end -- the shell is for admins
    theme.reset(term.native()); term.redirect(term.native())
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clear()
    term.setCursorPos(1, 1)
    print("HollowOS safe shell. Type 'reboot' to return.")
    return
  end

  local wm = dofile(ROOT .. "/lib/wm.lua")({
    theme = theme, ui = ui, apps = apps, hollow = hollow, shell = bootShell, display = native,
  })
  hollow.launch = wm.launch
  hollow.launchFile = wm.launchFile
  hollow.open = wm.openApp
  hollow.notify = wm.notify
  hollow.processes = wm.processes
  hollow.kill = wm.kill
  hollow.setTitle = wm.setTitle
  hollow.services = wm.services
  hollow.isLocked = wm.isLocked
  hollow.display = displayName
  function hollow.lockScreen() wm.lock(lockScreen) end

  local svc = ROOT .. "/services/"
  local function services(list)
    if not (PROFILE and PROFILE.services) then return list end
    local keep, out = {}, {}
    for _, t in ipairs(PROFILE.services) do keep[t] = true end
    for _, sv in ipairs(list) do if keep[sv.title] then out[#out + 1] = sv end end
    -- the edition's own services
    for _, t in ipairs(PROFILE.extraServices or {}) do out[#out + 1] = { title = t, path = svc .. t:lower() .. ".lua" } end
    return out
  end
  wm.run({
    services = services({
      { title = "Stargate link", path = svc .. "sgclink.lua" },
      { title = "Security", path = svc .. "security.lua" },
      { title = "Storage", path = svc .. "storage.lua" },
      { title = "Fusion", path = svc .. "fusion.lua" },
      { title = "Fission", path = svc .. "fission.lua" },
      { title = "Turbines", path = svc .. "turbines.lua" },
      { title = "Monitor boards", path = svc .. "monitors.lua" },
      { title = "Map", path = svc .. "map.lua" },
      { title = "Colony", path = svc .. "colony.lua" },
      { title = "Power", path = svc .. "power.lua" },
      { title = "Discord", path = svc .. "discord.lua" },
      { title = "Automation", path = svc .. "automation.lua" },
      { title = "Share", path = svc .. "share.lua" },
      { title = "Network", path = svc .. "network.lua" },
      { title = "Timers", path = svc .. "timers.lua" },
      { title = "Sounds", path = svc .. "sounds.lua" },
      { title = "Announce", path = svc .. "announce.lua" },
      { title = "Chat Box", path = svc .. "chatbox.lua" },
      { title = "Radar", path = svc .. "radar.lua" },
      { title = "Cameras", path = svc .. "cameras.lua" },
      { title = "Quests", path = svc .. "quests.lua" },
      { title = "Calendar", path = svc .. "calendar.lua" },
      { title = "Turtle", path = svc .. "turtleagent.lua" },
      { title = "Updater", path = svc .. "updater.lua" },
   }),

    lockFn = (config.requireLogin and config.hash and not justSetUp) and function() login() end or nil,
    autoLock = function() return config.hash and config.autoLock or nil end,
  })
end

local ok, err = pcall(main)
if not ok then
  theme.reset(term.native())
  term.redirect(term.native())
  term.setBackgroundColor(colors.black)
  term.setTextColor(colors.red)
  term.clear()
  term.setCursorPos(1, 1)
  print("HollowOS crashed:")
  print(tostring(err))
  term.setTextColor(colors.white)
  if config.hash then
    -- never hand out a shell past a password: restart instead
    print("Press any key to restart.")
    os.pullEventRaw("key")
    os.reboot()
  end
  print("Dropping to the CraftOS shell. Type 'reboot' to try again.")
end
]] },
  { path = "hollow/profile.lua", data = [[
-- HollowOS Pocket: HollowOS for the Advanced Ender Pocket Computer.
-- Built from the HollowOS repo by pocket/make_pocket.py; this file decides what's in it.
return {
  name = "HollowOS Pocket",
  version = "1.16.0",
  repo = "Darkmoon-Hollow-Development/HollowOS-Pocket",
  startApp = "base",
  apps = { "base", "quests", "calendar", "alerts", "messages", "network", "turtles", "map", "cameras", "announce", "chat", "todo", "notes", "images", "hollywood", "timers", "calculator", "files", "editor", "terminal", "whatsnew", "store", "trash", "settings" },
  services = { "Share", "Network", "Calendar", "Timers", "Sounds", "Map", "Cameras", "Announce", "Updater" },
  extraServices = { "Startapp" },
  defaults = {
    share = { receive = true },   -- show alerts from your base computers once a share code is set
    splash = false,
  },
}
]] },
  { path = "hollow/apps/alerts.lua", data = [[
-- HollowOS Alerts: every notification, newest first, and Discord alerts.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local notices = hollow.notices or { list = {}, unread = 0 }
local scroll = 0
local btns = {}

local function markRead()
  if notices.unread > 0 then
    notices.unread = 0
    os.queueEvent("hollow_redraw")
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Alerts", #notices.list .. " recent")
  local list = notices.list
  local rows = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #list - rows)))
  for i = 1, rows do
    local n = list[i + scroll]
    if not n then break end
    local y = 1 + i
    local stamp = n.time
    ui.text(2, y, stamp, theme.dim, theme.bg)
    ui.text(3 + #stamp, y, ui.trunc(n.text, w - #stamp - 3), n.important and colors.yellow or theme.text, theme.bg)
  end
  if #list == 0 then ui.text(2, 3, "Nothing yet. Alerts from every app show up here.", theme.dim, theme.bg) end

  -- Discord (only where the Discord service runs; HollowOS Pocket leaves it to the base)
  local dc = cfg.discord or {}
  local dis = hollow.discord
  local items = {}
  if dis then
    ui.fill(1, h - 1, w, 1, theme.panel)
    local status
    if not dc.url then status = "Discord: not set up"
    elseif dis.lastError then status = "Discord: " .. dis.lastError
    else status = "Discord: " .. (dc.level == "all" and "everything" or "alerts only") .. (dis.sent > 0 and (", " .. dis.sent .. " sent") or "") end
    ui.text(2, h - 1, ui.trunc(status, w - 2), dis.lastError and theme.err or theme.moon, theme.panel)
    items[#items + 1] = { id = "hook", label = dc.url and "Webhook" or "Set up Discord" }
    if dc.url then
      items[#items + 1] = { id = "level", label = dc.level == "all" and "Everything" or "Alerts only", bg = theme.bar, fg = theme.text }
      items[#items + 1] = { id = "test", label = "Test", bg = theme.bar, fg = theme.text }
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  local sh = cfg.share or {}
  items[#items + 1] = { id = "share", label = (sh.send or sh.receive) and "Sharing on" or "Share", bg = dis and theme.bar or theme.accent, fg = (sh.send or sh.receive) and theme.ok or theme.text }
  items[#items + 1] = { id = "clear", label = "Clear", bg = theme.bar, fg = theme.err }
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  cfg.discord = cfg.discord or {}
  local dc = cfg.discord
  if id == "hook" then
    local url = ui.prompt("Discord webhook",
      "In Discord: channel settings > Integrations > Webhooks > New Webhook > Copy Webhook URL. Paste it here (Ctrl+V). Empty turns it off.",
      dc.url or "")
    if url == nil then return end
    url = url:gsub("%s", "")
    if url == "" then dc.url = nil
    elseif not url:match("^https://[%w%.]*discord%.com/api/webhooks/") and not url:match("^https://[%w%.]*discordapp%.com/api/webhooks/") then
      ui.alert("Discord webhook", "That doesn't look like a Discord webhook URL. It starts with https://discord.com/api/webhooks/")
      return
    else dc.url = url end
    hollow.saveConfig()
    if dc.url and hollow.discord then hollow.discord.test() end
  elseif id == "level" then
    local i = ui.choose("Send to Discord", { "Alerts only (lockdowns, raids, SCRAMs, low power...)", "Everything in the security log" })
    if i then dc.level = i == 2 and "all" or "alerts"; hollow.saveConfig() end
  elseif id == "test" then
    if hollow.discord then hollow.discord.test() end
  elseif id == "share" then
    cfg.share = cfg.share or {}
    local sh = cfg.share
    while true do
      draw()
      local opts = {
        "Send this computer's alerts: " .. (sh.send and "on" or "off"),
        "Show other computers' alerts: " .. (sh.receive and "on" or "off"),
        "Share code: " .. ((sh.code and sh.code ~= "") and "set" or "not set"),
      }
      local i = ui.choose("Share alerts between HollowOS computers", opts)
      if not i then break end
      if i == 3 or not (sh.code and sh.code ~= "") then
        local code = ui.prompt("Share code",
          "Any word or number. Use the same code on every HollowOS computer that should share alerts (your base computers and your pocket computer). They need modems: wireless or ender for distance.",
          sh.code or "")
        if code and code ~= "" then sh.code = code end
      end
      if i == 1 and sh.code then sh.send = not sh.send end
      if i == 2 and sh.code then sh.receive = not sh.receive end
      hollow.saveConfig()
    end
    if (cfg.share.send or cfg.share.receive) and hollow.share and not hollow.share.hasModem() then
      ui.alert("Share alerts", "This computer has no modem yet. Add a wireless or ender modem so it can reach the others.")
    end
  elseif id == "clear" then
    for i = #notices.list, 1, -1 do notices.list[i] = nil end
    notices.unread = 0
    os.queueEvent("hollow_redraw")
  end
end

markRead()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_notices" then markRead(); draw()
  elseif e == "hollow_discord_status" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id) end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
]] },
  { path = "hollow/apps/announce.lua", data = [[
-- HollowOS Announce: make base announcements (speakers, monitor banners, Minecraft chat and your
-- other HollowOS computers), choose which ones happen by themselves, and set up chat commands.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local an = hollow.announcements
local cb = hollow.chatbox
local btns, rows = {}, {}

local PRESETS = {
  "Unscheduled offworld activation",
  "All personnel to the gate room",
  "SG team, report to the gate room",
  "Security lockdown in effect",
  "All clear",
  "Meal is served in the mess hall",
  "Server restart in 5 minutes",
}

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, rows = {}, {}
  ui.header("Announce")
  if not an then ui.text(2, 3, "The announce service isn't running.", theme.err, theme.bg); return end
  local ac = cfg.announce
  -- where announcements go
  local where = {}
  if ac.speakers then where[#where + 1] = "speakers" end
  if ac.screens then where[#where + 1] = "monitors" end
  if ac.chat then where[#where + 1] = "chat" end
  if ac.network then where[#where + 1] = "other computers" end
  ui.text(2, 3, ui.trunc("Goes to: " .. (#where > 0 and table.concat(where, ", ") or "this screen only"), w - 2), theme.dim, theme.bg)
  -- chat box status
  local chat
  if not cb then chat = "Chat: the chat service isn't running"
  elseif not cb.present() then chat = "Chat: no Chat Box connected (Advanced Peripherals)"
  elseif not cfg.chat.enabled then chat = "Chat: off"
  else chat = "Chat: commands with " .. cfg.chat.prefix .. " or $ (" .. cfg.chat.prefix .. "help)" .. (cb.lastError and ("  " .. cb.lastError) or "") end
  ui.text(2, 4, ui.trunc(chat, w - 2), cb and cb.lastError and theme.err or theme.dim, theme.bg)

  -- the latest announcements
  ui.text(2, 6, "Recent", theme.moon, theme.bg)
  local y = 7
  if #an.history == 0 then ui.text(2, y, "None yet.", theme.dim, theme.bg); y = y + 1 end
  for _, a in ipairs(an.history) do
    if y > h - 2 then break end
    ui.text(2, y, a.time, theme.dim, theme.bg)
    ui.text(3 + #a.time, y, ui.trunc((a.from and (a.from .. ": ") or "") .. a.text, w - #a.time - 3), theme.text, theme.bg)
    y = y + 1
  end

  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "say", label = "Announce", bg = theme.accent, fg = theme.onAccent },
    { id = "preset", label = "Ready-made", bg = theme.bg, fg = theme.text },
    { id = "auto", label = "Automatic", bg = theme.bg, fg = theme.text },
    { id = "where", label = "Where", bg = theme.bg, fg = theme.text },
    { id = "chat", label = "Chat", bg = theme.bg, fg = theme.text },
  }
  if w < 40 then items[3].label = "Auto" end
  btns = ui.buttonRow(2, h, items, w)
end

local function toggles(title, list)
  while true do
    local opts = {}
    for i, t in ipairs(list) do opts[i] = t.label .. ": " .. (t.get() and "on" or "off") end
    local i = ui.choose(title, opts)
    if not i then return end
    list[i].set(not list[i].get())
    hollow.saveConfig()
  end
end

local function act(id)
  local ac = cfg.announce
  if id == "say" then
    local text = ui.prompt("Announce", "What to say to the whole base:", "")
    if text and text ~= "" then hollow.announce(text) end
  elseif id == "preset" then
    local i = ui.choose("Announce", PRESETS)
    if i then hollow.announce(PRESETS[i]) end
  elseif id == "auto" then
    local list = {}
    for _, a in ipairs(an.AUTO) do
      list[#list + 1] = { label = a.label, get = function() return ac.auto[a.id] end, set = function(v) ac.auto[a.id] = v end }
    end
    toggles("Announce by itself", list)
  elseif id == "where" then
    toggles("Announcements go to", {
      { label = "Speakers (the chime)", get = function() return ac.speakers end, set = function(v) ac.speakers = v end },
      { label = "Monitors (a banner)", get = function() return ac.screens end, set = function(v) ac.screens = v end },
      { label = "Minecraft chat", get = function() return ac.chat end, set = function(v) ac.chat = v end },
      { label = "Other HollowOS computers", get = function() return ac.network end, set = function(v) ac.network = v end },
      { label = "Show other computers' here", get = function() return not cfg.noRemoteAnnounce end, set = function(v) cfg.noRemoteAnnounce = not v or nil end },
    })
  elseif id == "chat" then
    local cc = cfg.chat
    while true do
      local i = ui.choose("Chat commands", {
        "Chat commands: " .. (cc.enabled and "on" or "off"),
        "Command prefix: " .. cc.prefix .. "  ($ always works, hidden)",
        "My alerts in chat: " .. (cc.subs[cfg.user or ""] ~= false and "on" or "off"),
        "Who can use them",
        "Send a test message",
      })
      if not i then break end
      if i == 1 then cc.enabled = not cc.enabled
      elseif i == 2 then
        local p = ui.prompt("Prefix", "Commands start with (for example ! or #):", cc.prefix)
        if p and p ~= "" and not p:find("%s") then cc.prefix = p:sub(1, 3) end
      elseif i == 3 and cfg.user then cc.subs[cfg.user] = cc.subs[cfg.user] == false
      elseif i == 4 then
        ui.alert("Who can use chat commands", "You (" .. tostring(cfg.user) .. ") and the players on the Trusted list in Security. Anyone else's commands are ignored and logged. Replies only go to the player who asked.")
      elseif i == 5 then
        if cb and cb.present() and cfg.user then cb.send(cfg.user, "HollowOS chat is working. Type " .. cc.prefix .. "help")
          hollow.notify("Sent to " .. cfg.user .. " in chat", 3)
        else ui.alert("Chat", "Connect an Advanced Peripherals Chat Box to this computer first.") end
      end
      hollow.saveConfig()
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_announce" or e == "hollow_chatbox" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw() end
  end
end
]] },
  { path = "hollow/apps/base.lua", data = [=[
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
]=] },
  { path = "hollow/apps/calculator.lua", data = [[
-- HollowOS Calculator: buttons or the keyboard. + - * / ^, brackets, % (of a hundred), decimals.
local ui, theme = hollow.ui, hollow.theme
local expr, result, err = "", nil, nil
local keysGrid = {
  { "C", "(", ")", "/" },
  { "7", "8", "9", "*" },
  { "4", "5", "6", "-" },
  { "1", "2", "3", "+" },
  { "0", ".", "^", "%" },
  { "<", "ans", "=", "=" },
}
local hits = {}
local ans = 0

-- A small parser, so nothing typed here runs as Lua.
local function evaluate(s)
  local pos = 1
  local function peek() return s:sub(pos, pos) end
  local function skip() while peek():match("%s") do pos = pos + 1 end end
  local expr_
  local function number()
    skip()
    if s:sub(pos, pos + 2) == "ans" then pos = pos + 3; return ans end
    local n = s:match("^%d*%.?%d+", pos) or s:match("^%d+%.?", pos)
    if not n then error("Expected a number", 0) end
    pos = pos + #n
    return tonumber(n)
  end
  local function atom()
    skip()
    local c = peek()
    if c == "(" then
      pos = pos + 1
      local v = expr_()
      skip()
      if peek() ~= ")" then error("Missing )", 0) end
      pos = pos + 1
      return v
    elseif c == "-" then pos = pos + 1; return -atom()
    elseif c == "+" then pos = pos + 1; return atom()
    end
    return number()
  end
  local function postfix()
    local v = atom()
    skip()
    while peek() == "%" do pos = pos + 1; v = v / 100; skip() end
    return v
  end
  local function power()
    local v = postfix()
    skip()
    if peek() == "^" then pos = pos + 1; return v ^ power() end
    return v
  end
  local function term_()
    local v = power()
    while true do
      skip()
      local c = peek()
      if c == "*" then pos = pos + 1; v = v * power()
      elseif c == "/" then
        pos = pos + 1
        local d = power()
        if d == 0 then error("Can't divide by zero", 0) end
        v = v / d
      elseif c == "(" then v = v * power() -- 2(3) = 6
      else return v end
    end
  end
  expr_ = function()
    local v = term_()
    while true do
      skip()
      local c = peek()
      if c == "+" then pos = pos + 1; v = v + term_()
      elseif c == "-" then pos = pos + 1; v = v - term_()
      else return v end
    end
  end
  local v = expr_()
  skip()
  if pos <= #s then error("Unexpected " .. s:sub(pos, pos), 0) end
  return v
end

local function fmt(v)
  if v ~= v or v == math.huge or v == -math.huge then return "not a number" end
  if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
  local s = string.format("%.10g", v)
  return s
end

local function calc()
  if expr == "" then return end
  local ok, v = pcall(evaluate, expr)
  if ok then result, err, ans = v, nil, v else result, err = nil, v end
end

local function press(k)
  if k == "C" then expr, result, err = "", nil, nil
  elseif k == "<" then expr = expr:sub(1, -2); err = nil
  elseif k == "=" then calc()
  elseif k == "ans" then expr = expr .. "ans"
  else
    -- typing after a result starts a new sum, unless it's an operator (then it carries on from the answer)
    if result and not err and expr ~= "" and k:match("^[%d%.%(]$") then expr = "" end
    if result and not err and k:match("^[%+%-%*/%^%%]$") then expr = "ans" end
    result = nil
    expr = expr .. k
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Calculator")
  -- display
  ui.fill(2, 3, w - 2, 3, theme.panel)
  local shown = expr ~= "" and expr or "0"
  ui.text(w - 1 - math.min(#shown, w - 4), 3, ui.trunc(shown:sub(-(w - 4)), w - 4), theme.dim, theme.panel)
  local big = err or (result and ("= " .. fmt(result))) or ""
  ui.text(w - 1 - math.min(#big, w - 4), 4, ui.trunc(big, w - 4), err and theme.err or theme.text, theme.panel)
  -- keypad
  hits = {}
  local top = 7
  local rowsAvail = h - top + 1
  local kh = rowsAvail >= 12 and 2 or 1
  local gap = rowsAvail >= 12 and 0 or 0
  local kw = math.max(3, math.floor((math.min(w, 40) - 3) / 4))
  local x0 = math.floor((w - (kw * 4 + 3)) / 2) + 1
  for r, row in ipairs(keysGrid) do
    local y = top + (r - 1) * (kh + gap)
    if y + kh - 1 > h then break end
    local c = 1
    while c <= 4 do
      local k = row[c]
      local span = 1
      while row[c + span] == k do span = span + 1 end
      local x = x0 + (c - 1) * (kw + 1)
      local bw = kw * span + (span - 1)
      local bg, fg = theme.panel, theme.text
      if k == "=" then bg, fg = theme.accent, theme.onAccent
      elseif k == "C" then bg, fg = theme.err, colors.white
      elseif k:match("^[%+%-%*/%^%%%(%)]$") then bg, fg = theme.bar, theme.moon end
      ui.fill(x, y, bw, kh, bg)
      local label = k == "<" and "\27" or k
      ui.text(x + math.floor((bw - #label) / 2), y + math.floor((kh - 1) / 2), label, fg, bg)
      hits[#hits + 1] = { key = k, x = x, y = y, w = bw, h = kh }
      c = c + span
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    for _, b in ipairs(hits) do if ui.hit(b, x, y) then press(b.key) end end
    draw()
  elseif e == "char" then
    if a:match("^[%d%.%+%-%*/%^%%%(%)]$") then press(a); draw()
    elseif a == "=" then press("="); draw()
    elseif a:lower() == "c" then press("C"); draw() end
  elseif e == "key" then
    if a == keys.enter or a == keys.numPadEnter then press("="); draw()
    elseif a == keys.backspace then press("<"); draw()
    elseif a == keys.delete then press("C"); draw() end
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/calendar.lua", data = [[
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
]] },
  { path = "hollow/apps/cameras.lua", data = [=[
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
]=] },
  { path = "hollow/apps/chat.lua", data = [[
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
]] },
  { path = "hollow/apps/editor.lua", data = [[
-- HollowOS Editor: pick a file, then edit it with the built-in editor.
local ui, theme = hollow.ui, hollow.theme
local target = ...

if not target then
  ui.clear(theme.bg)
  ui.header("Editor")
  ui.text(2, 3, "Ctrl opens the editor menu (Save / Exit).", theme.dim, theme.bg)
  target = ui.prompt("Open file", "Path to a new or existing file:", "/")
end
if not target or target == "" or target == "/" then return end
if fs.isDir(target) then ui.alert("That's a folder", "Pick a file instead."); return end

hollow.setTitle(fs.getName(target))
shell.run("/rom/programs/edit.lua", target)
]] },
  { path = "hollow/apps/files.lua", data = [[
-- HollowOS Files
local ui, theme = hollow.ui, hollow.theme
local startDir = ...

local dir = (startDir and fs.isDir(startDir)) and fs.combine(startDir, "") or ""
local entries, sel, scroll = {}, nil, 0
local topBtns, botBtns = {}, {}
local listY

local function path(name) return fs.combine(dir, name) end

local function refresh()
  local names = fs.list(dir)
  local dirs, files = {}, {}
  for _, n in ipairs(names) do
    if fs.isDir(path(n)) then dirs[#dirs + 1] = n else files[#files + 1] = n end
  end
  table.sort(dirs); table.sort(files)
  entries = {}
  for _, n in ipairs(dirs) do entries[#entries + 1] = { name = n, dir = true } end
  for _, n in ipairs(files) do entries[#entries + 1] = { name = n, size = fs.getSize(path(n)) } end
  sel, scroll = nil, 0
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Files", "/" .. dir)
  topBtns = ui.buttonRow(2, 2, {
    { id = "up", label = "\24 Up", bg = theme.bar, fg = theme.text },
    { id = "newfile", label = "+ File", bg = theme.bar, fg = theme.text },
    { id = "newdir", label = "+ Folder", bg = theme.bar, fg = theme.text },
    { id = "home", label = "/", bg = theme.bar, fg = theme.text },
  }, w - 1)
  listY = 4
  local rows = h - listY
  for i = 1, rows - 1 do
    local idx = i + scroll
    local en = entries[idx]
    local y = listY + i - 1
    if en then
      local isSel = (idx == sel)
      local bg = isSel and theme.accent or theme.bg
      local fg = isSel and theme.onAccent or theme.text
      ui.fill(1, y, w, 1, bg)
      local full = path(en.name)
      local icon, iconCol
      if en.dir then icon, iconCol = "\16", isSel and fg or theme.moon
      elseif en.name:match("%.lua$") then icon, iconCol = "\7", isSel and fg or colors.lime
      else icon, iconCol = "\7", isSel and fg or theme.dim end
      ui.text(2, y, icon, iconCol, bg)
      local nameFg = fg
      if not isSel and fs.isReadOnly(full) then nameFg = theme.dim end
      local sizeTxt = en.dir and "" or ui.formatBytes(en.size)
      ui.text(4, y, ui.trunc(en.name, w - 6 - #sizeTxt), nameFg, bg)
      ui.text(w - #sizeTxt, y, sizeTxt, isSel and fg or theme.dim, bg)
    end
  end
  if #entries == 0 then ui.text(4, listY, "(empty folder)", theme.dim, theme.bg) end

  -- bottom action bar
  ui.fill(1, h, w, 1, theme.panel)
  local en = sel and entries[sel]
  if en then
    local ro = fs.isReadOnly(path(en.name))
    local items = {}
    if en.dir then items[#items + 1] = { id = "open", label = "Open" }
    else
      items[#items + 1] = { id = "edit", label = ro and "View" or "Edit" }
      items[#items + 1] = { id = "run", label = "Run", bg = theme.bg, fg = colors.lime }
    end
    if not ro then
      items[#items + 1] = { id = "rename", label = "Rename", bg = theme.bg, fg = theme.text }
      items[#items + 1] = { id = "delete", label = "Delete", bg = theme.bg, fg = theme.err }
    end
    botBtns = ui.buttonRow(2, h, items, w)
  else
    botBtns = {}
    local free = ui.formatBytes(fs.getFreeSpace("/" .. dir)) .. " free"
    ui.text(2, h, #entries .. " items", theme.dim, theme.panel)
    ui.text(w - #free, h, free, theme.dim, theme.panel)
  end
end

local function editFile(full)
  hollow.launch(fs.getName(full), function()
    shell.run("/rom/programs/edit.lua", "/" .. full)
  end)
end

local function runFile(full)
  hollow.launch(fs.getName(full), function()
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clear()
    term.setCursorPos(1, 1)
    shell.run("/" .. full)
    term.setTextColor(theme.dim)
    print()
    write("Finished. Press any key to close.")
    os.pullEvent("key")
  end)
end

local function validName(n) return n and n ~= "" and not n:find("[/\\:%*%?\"<>|]") end

local function act(id)
  local en = sel and entries[sel]
  if id == "up" then
    if dir ~= "" then dir = fs.getDir(dir); refresh() end
  elseif id == "home" then dir = ""; refresh()
  elseif id == "newfile" or id == "newdir" then
    if fs.isReadOnly("/" .. dir) then ui.alert("Read only", "You can't create files here."); return end
    local name = ui.prompt(id == "newfile" and "New file" or "New folder", "Name:")
    if validName(name) then
      local full = path(name)
      if fs.exists(full) then ui.alert("Already exists", name .. " already exists.")
      elseif id == "newdir" then fs.makeDir(full)
      else
        local f = fs.open(full, "w"); f.close()
        refresh(); draw()
        editFile(full)
      end
      refresh()
    end
  elseif not en then return
  elseif id == "open" then dir = path(en.name); refresh()
  elseif id == "edit" then editFile(path(en.name))
  elseif id == "run" then runFile(path(en.name))
  elseif id == "rename" then
    local name = ui.prompt("Rename", "New name for " .. en.name .. ":", en.name)
    if validName(name) and name ~= en.name then
      if fs.exists(path(name)) then ui.alert("Already exists", name .. " already exists.")
      else fs.move(path(en.name), path(name)); refresh() end
    end
  elseif id == "delete" then
    local what = en.dir and "folder and everything in it" or "file"
    if ui.confirm("Delete", "Move " .. en.name .. " to the Recycle Bin? (This " .. what .. " can be put back from there.)", "Delete", true) then
      local ok, err = dofile("/hollow/lib/trash.lua").put(path(en.name))
      if not ok then ui.alert("Delete", err) end
      refresh()
      if ok then hollow.notify("Moved " .. en.name .. " to the Recycle Bin") end
    end
  end
end

refresh()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  local w, h = term.getSize()
  if e == "mouse_click" then
    local id = ui.hitAny(topBtns, x, y) or ui.hitAny(botBtns, x, y)
    if id then act(id)
    elseif y >= listY and y < h then
      local idx = y - listY + 1 + scroll
      if entries[idx] then
        if sel == idx then act(entries[idx].dir and "open" or "edit")
        else sel = idx end
      else sel = nil end
    end
    draw()
  elseif e == "mouse_scroll" then
    local maxScroll = math.max(0, #entries - (h - listY - 1))
    scroll = math.max(0, math.min(maxScroll, scroll + a))
    draw()
  elseif e == "key" then
    if a == keys.down then sel = math.min(#entries, (sel or 0) + 1)
    elseif a == keys.up then sel = math.max(1, (sel or 2) - 1)
    elseif a == keys.enter and sel then act(entries[sel].dir and "open" or "edit")
    elseif a == keys.backspace then act("up")
    elseif a == keys.delete and sel then act("delete") end
    if sel then
      local rows = h - listY - 1
      if sel <= scroll then scroll = sel - 1 elseif sel > scroll + rows then scroll = sel - rows end
    end
    draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/hollywood.lua", data = [[
-- HollowOS Hollywood: technobabble for your base, like the "hollywood" program for Linux terminals.
-- Split panes of busy-looking nonsense (scrolling code, hex dumps, htop, the Matrix, logs, graphs,
-- file trees, a radar) that rearrange themselves every few seconds, with a byobu-style status bar.
-- Runs on monitors too (Monitors > An app... > Hollywood). Tap or press a key to shuffle it.

local ui, theme = hollow.ui, hollow.theme

-- terminal colours, on the colours the top bar doesn't use
local PAL = {
  [colors.black] = 0x000000,
  [colors.green] = 0x33FF66,
  [colors.lime] = 0x9AFF9A,
  [colors.gray] = 0x2E3436,
  [colors.cyan] = 0x34E2E2,
  [colors.yellow] = 0xFCE94F,
  [colors.red] = 0xEF2929,
  [colors.orange] = 0xFCAF3E,
  [colors.magenta] = 0xAD7FA8,
  [colors.brown] = 0x4E9A06,
}
local BG, GREEN, LIME, GRAY = colors.black, colors.green, colors.lime, colors.gray
local W, H = term.getSize()
local root = term.current()

local function pal(t)
  for c, hex in pairs(PAL) do t.setPaletteColour(c, hex) end
end

local function rnd(t) return t[math.random(#t)] end
local function hex(n, len) return string.format("%0" .. (len or 2) .. "x", n) end

-- Text to scroll through: HollowOS's own source code, and the ROM's
local SOURCES = {}
local function collect(dir, depth)
  if depth > 2 or #SOURCES > 40 then return end
  for _, f in ipairs(fs.list(dir)) do
    local p = fs.combine(dir, f)
    if fs.isDir(p) then collect(p, depth + 1)
    elseif f:match("%.lua$") then SOURCES[#SOURCES + 1] = "/" .. p end
  end
end
collect("hollow", 0)
collect("rom/apis", 0)

local function readLines(path)
  local out = {}
  local f = fs.open(path, "r")
  if not f then return { "-- " .. path } end
  for l in (f.readAll() .. "\n"):gmatch("([^\n]*)\n") do out[#out + 1] = l:gsub("\t", "  ") end
  f.close()
  return out
end

-- Widgets -----------------------------------------------------------------------------
-- Each: new(w, h) -> state; state:step(t) draws into the pane's window t (called ~8 times a second)

local W_ = {}

-- scrolling source code, lightly coloured
W_.code = function(w, h)
  local path = rnd(SOURCES) or "/rom/apis/textutils.lua"
  local lines, i, y = readLines(path), math.random(1, 50), 1
  local KW = { ["local"] = true, ["function"] = true, ["end"] = true, ["if"] = true, ["then"] = true, ["return"] = true,
    ["for"] = true, ["do"] = true, ["while"] = true, ["else"] = true, ["elseif"] = true, ["nil"] = true, ["true"] = true, ["false"] = true }
  return { title = "vim " .. fs.getName(path), step = function(_, t)
    for _ = 1, 2 do
      local l = lines[(i - 1) % #lines + 1]
      i = i + 1
      t.scroll(1)
      t.setCursorPos(1, h)
      t.setTextColour(colors.gray); t.write(string.format("%4d ", i))
      if l:match("^%s*%-%-") then t.setTextColour(colors.cyan); t.write(l:sub(1, w - 5))
      else
        local x = 6
        for word, gap in l:gmatch("([%w_%.:\"']*)([^%w_%.:\"']*)") do
          if x > w then break end
          if KW[word] then t.setTextColour(colors.yellow)
          elseif word:match("^[\"']") then t.setTextColour(colors.orange)
          elseif word:match("^%d") then t.setTextColour(colors.magenta)
          else t.setTextColour(GREEN) end
          t.write((word .. gap):sub(1, w - x + 1))
          x = x + #word + #gap
        end
      end
    end
  end }
end

-- hex dump of a real file
W_.hex = function(w, h)
  local path = rnd(SOURCES) or "/rom/apis/textutils.lua"
  local f = fs.open(path, "rb")
  local data = f and f.readAll() or string.rep("\0", 4096)
  if f then f.close() end
  local off = math.random(0, math.max(0, #data - 512)) - (math.random(0, 512) % 16)
  if off < 0 then off = 0 end
  local per = math.max(4, math.floor((w - 10) / 4))
  return { title = "hexdump -C " .. fs.getName(path), step = function(_, t)
    t.scroll(1)
    t.setCursorPos(1, h)
    t.setTextColour(colors.gray); t.write(hex(off % 0x100000000, 8) .. " ")
    local asc = {}
    for k = 0, per - 1 do
      local b = data:byte((off + k) % math.max(1, #data) + 1) or 0
      t.setTextColour(b == 0 and colors.gray or (b < 32 and colors.cyan or GREEN))
      t.write(hex(b) .. " ")
      asc[#asc + 1] = (b >= 32 and b < 127) and string.char(b) or "."
    end
    t.setTextColour(LIME); t.write(("|" .. table.concat(asc) .. "|"):sub(1, math.max(0, w - 9 - per * 3)))
    off = off + per
  end }
end

-- htop: CPU bars, memory, processes
W_.htop = function(w, h)
  local cpus = {}
  for i = 1, math.min(8, math.max(2, h - 8)) do cpus[i] = math.random() end
  local NAMES = { "sgcd", "rednetd", "hollow-wm", "colonyd", "rs-bridge", "fusion-ctl", "gpsd", "turtle-agent", "kworker/0:1",
    "systemd", "sshd", "cron", "lua", "monitord", "speakerd", "relay", "enderd", "matrix", "chunkload", "xorg" }
  local procs = {}
  for i = 1, 30 do procs[i] = { pid = math.random(100, 32000), name = rnd(NAMES), cpu = 0, mem = math.random() * 4 } end
  local function bar(t, y, label, frac, col)
    t.setCursorPos(1, y)
    t.setTextColour(colors.cyan); t.write(label)
    t.setTextColour(colors.white); t.write("[")
    local bw = w - #label - 8
    local n = math.floor(bw * frac + 0.5)
    t.setTextColour(col); t.write(string.rep("|", n))
    t.setTextColour(colors.gray); t.write(string.rep(" ", bw - n))
    t.setTextColour(colors.white); t.write(string.format("%4.1f%%]", frac * 100))
  end
  return { title = "htop", step = function(_, t)
    t.setBackgroundColour(BG); t.clear()
    local y = 1
    for i, c in ipairs(cpus) do
      cpus[i] = math.max(0.02, math.min(0.99, c + (math.random() - 0.5) * 0.3))
      bar(t, y, tostring(i - 1), cpus[i], cpus[i] > 0.8 and colors.red or GREEN)
      y = y + 1
    end
    bar(t, y, "Mem", 0.4 + math.random() * 0.1, colors.yellow); y = y + 1
    bar(t, y, "Swp", 0.05, colors.red); y = y + 2
    t.setCursorPos(1, y); t.setBackgroundColour(GREEN); t.setTextColour(BG)
    t.write(("  PID USER     CPU%% MEM%%  Command" .. string.rep(" ", w)):sub(1, w))
    t.setBackgroundColour(BG)
    for _, p in ipairs(procs) do p.cpu = math.max(0, p.cpu + (math.random() - 0.48) * 9) end
    table.sort(procs, function(a, b) return a.cpu > b.cpu end)
    for i = 1, h - y do
      local p = procs[i]
      if not p then break end
      t.setCursorPos(1, y + i)
      t.setTextColour(i == 1 and colors.yellow or GREEN)
      t.write(string.format("%5d %-8s %4.1f %4.1f  %s", p.pid, i % 3 == 0 and "root" or "kai", math.min(99.9, p.cpu), p.mem, p.name):sub(1, w))
    end
  end }
end

-- the Matrix
W_.matrix = function(w, h)
  local drops = {}
  for x = 1, w do drops[x] = math.random(-h, h) end
  local CH = "0123456789ABCDEF@#$%&*+=<>?abcdefghijklmnopqrstuvwxyz"
  return { title = "cmatrix", step = function(_, t)
    for x = 1, w do
      if math.random() < 0.9 then
        local y = drops[x]
        if y >= 1 and y <= h then
          t.setCursorPos(x, y); t.setTextColour(LIME)
          local k = math.random(#CH); t.write(CH:sub(k, k))
        end
        if y - 1 >= 1 and y - 1 <= h then
          t.setCursorPos(x, y - 1); t.setTextColour(GREEN)
          local k = math.random(#CH); t.write(CH:sub(k, k))
        end
        local tail = y - math.random(6, h)
        if tail >= 1 and tail <= h then t.setCursorPos(x, tail); t.write(" ") end
        drops[x] = y + 1
        if y > h + 12 then drops[x] = math.random(-h, 0) end
      end
    end
  end }
end

-- system log, ccze-style colours
W_.logs = function(w, h)
  local HOSTS = { "hollow", "sgc", "base", "relay-7" }
  local MSG = {
    { "kernel", "usb 1-1.2: new high-speed USB device number %d using xhci_hcd" },
    { "sgcd", "chevron %d encoded; stargate power at %d%%" },
    { "rednetd", "packet from #%d on channel %d, %d bytes" },
    { "sshd", "Accepted publickey for kai from 10.0.%d.%d port %d" },
    { "colonyd", "citizen %d requested %d x Oak Planks" },
    { "kernel", "EXT4-fs (sda%d): mounted filesystem with ordered data mode. Quota mode: %d" },
    { "fusion-ctl", "plasma temp %d MK, injection rate %d" },
    { "CRON", "(root) CMD (run-parts /etc/cron.hourly %d)" },
    { "systemd", "Started Session %d of user kai." },
    { "gpsd", "fix at %d, %d, %d (4 satellites)" },
    { "kernel", "TCP: request_sock_TCP: Possible SYN flooding on port %d. Sending cookies." },
    { "firewall", "BLOCK IN=eth0 SRC=203.0.%d.%d DPT=%d" },
  }
  return { title = "tail -f /var/log/syslog", step = function(_, t)
    if math.random() < 0.5 then return end
    local m = rnd(MSG)
    local text = m[2]:gsub("%%d", function() return tostring(math.random(1, 9999)) end)
    t.scroll(1)
    t.setCursorPos(1, h)
    t.setTextColour(colors.cyan); t.write(textutils.formatTime(os.time(), true) .. " ")
    t.setTextColour(colors.magenta); t.write(rnd(HOSTS) .. " ")
    local warn = text:find("BLOCK") or text:find("flooding")
    t.setTextColour(warn and colors.red or colors.yellow); t.write(m[1] .. ": ")
    t.setTextColour(warn and colors.orange or GREEN); t.write(text)
  end }
end

-- network speed graph
W_.graph = function(w, h)
  local hist, v = {}, 0.5
  for i = 1, w do hist[i] = 0.3 end
  return { title = "speedometer -r eth0", step = function(_, t)
    v = math.max(0.05, math.min(0.98, v + (math.random() - 0.5) * 0.35))
    table.remove(hist, 1); hist[#hist + 1] = v
    t.setBackgroundColour(BG); t.clear()
    local gh = h - 2
    for x = 1, w do
      local n = math.floor(hist[x] * gh + 0.5)
      for y = 0, n - 1 do
        t.setCursorPos(x, h - 1 - y)
        t.setBackgroundColour(y > gh * 0.75 and colors.red or (y > gh * 0.5 and colors.yellow or GREEN))
        t.write(" ")
      end
    end
    t.setBackgroundColour(BG)
    t.setCursorPos(1, h); t.setTextColour(colors.white)
    t.write(string.format("RX %6.2f MiB/s   peak %6.2f", v * 12.5, 12.5):sub(1, w))
  end }
end

-- a file tree, from the real ROM
W_.tree = function(w, h)
  local lines = {}
  local function walk(dir, prefix, depth)
    if depth > 3 or #lines > 400 then return end
    local list = fs.list(dir)
    for i, f in ipairs(list) do
      local p = fs.combine(dir, f)
      local last = i == #list
      lines[#lines + 1] = { prefix .. (last and "`-- " or "|-- ") .. f, fs.isDir(p) }
      if fs.isDir(p) then walk(p, prefix .. (last and "    " or "|   "), depth + 1) end
    end
  end
  walk("rom", "", 0)
  local i = 1
  return { title = "tree /rom", step = function(_, t)
    local l = lines[(i - 1) % #lines + 1]
    i = i + 1
    t.scroll(1)
    t.setCursorPos(1, h)
    t.setTextColour(l[2] and colors.cyan or GREEN)
    t.write(l[1]:sub(1, w))
  end }
end

-- radar sweep with blips
W_.radar = function(w, h)
  local ang = 0
  local blips = {}
  for i = 1, 6 do blips[i] = { a = math.random() * math.pi * 2, r = math.random() * 0.9, life = 0 } end
  local cx, cy = (w + 1) / 2, (h + 1) / 2
  local rx, ry = (w - 2) / 2, (h - 2) / 2
  return { title = "sonar --track", step = function(_, t)
    t.setBackgroundColour(BG); t.clear()
    -- rings
    for _, k in ipairs({ 0.33, 0.66, 1 }) do
      for a = 0, 63 do
        local th = a / 64 * math.pi * 2
        local x, y = math.floor(cx + math.cos(th) * rx * k + 0.5), math.floor(cy + math.sin(th) * ry * k + 0.5)
        t.setCursorPos(x, y); t.setTextColour(colors.brown); t.write(".")
      end
    end
    -- sweep
    ang = (ang + 0.25) % (math.pi * 2)
    for s = 0, 10 do
      local x, y = math.floor(cx + math.cos(ang) * rx * s / 10 + 0.5), math.floor(cy + math.sin(ang) * ry * s / 10 + 0.5)
      t.setCursorPos(x, y); t.setTextColour(LIME); t.write("*")
    end
    for _, b in ipairs(blips) do
      local d = math.abs(((b.a - ang + math.pi) % (math.pi * 2)) - math.pi)
      if d < 0.3 then b.life = 12 end
      if b.life > 0 then
        b.life = b.life - 1
        local x, y = math.floor(cx + math.cos(b.a) * rx * b.r + 0.5), math.floor(cy + math.sin(b.a) * ry * b.r + 0.5)
        t.setCursorPos(x, y); t.setTextColour(b.life > 6 and colors.red or colors.orange); t.write("@")
      end
      b.a = b.a + (math.random() - 0.5) * 0.02
    end
    t.setCursorPos(1, 1); t.setTextColour(GREEN); t.write(("TRACKING " .. #blips .. " CONTACTS"):sub(1, w))
  end }
end

local KINDS = { "code", "hex", "htop", "matrix", "logs", "graph", "tree", "radar" }

-- Layout: byobu-style splits ----------------------------------------------------------

local panes = {}
local active = 1

local function split(x, y, w, h, n, out)
  if n <= 1 or (w < 24 and h < 10) then
    out[#out + 1] = { x = x, y = y, w = w, h = h }
    return
  end
  local vertical = (w / 2.2 > h) or (h < 10)
  if w < 24 then vertical = false end
  if vertical then
    local a = math.floor(w * (0.35 + math.random() * 0.3))
    local na = math.max(1, math.floor(n / 2))
    split(x, y, a, h, na, out)
    split(x + a + 1, y, w - a - 1, h, n - na, out)
  else
    local a = math.floor(h * (0.35 + math.random() * 0.3))
    local na = math.max(1, math.floor(n / 2))
    split(x, y, w, a, na, out)
    split(x, y + a + 1, w, h - a - 1, n - na, out)
  end
end

-- run a new pane a few frames straight away, so it appears already busy instead of
-- blank for a moment (which looked like a flicker on monitors)
local function warm(p)
  local n = math.min(40, math.max(3, p.rect.h))
  for _ = 1, n do
    local ok = pcall(p.wid.step, p.wid, p.win)
    if not ok then p.wid = W_.logs(p.rect.w, math.max(1, p.rect.h - 1)); break end
  end
end

local function layout()
  W, H = root.getSize()
  root.setBackgroundColour(GRAY)
  root.clear()
  local n = math.max(2, math.min(6, math.floor(W * (H - 1) / 260) + math.random(0, 2)))
  local rects = {}
  split(1, 1, W, H - 1, n, rects)
  panes = {}
  local used = {}
  for i, r in ipairs(rects) do
    -- a title row on top, then the pane
    local kind
    repeat kind = rnd(KINDS) until not used[kind] or #rects > #KINDS
    used[kind] = true
    local win = window.create(root, r.x, r.y + 1, r.w, math.max(1, r.h - 1))
    pal(win)
    win.setBackgroundColour(BG); win.setTextColour(GREEN); win.clear()
    local ok, wid = pcall(W_[kind], r.w, math.max(1, r.h - 1))
    if not ok then wid = W_.logs(r.w, math.max(1, r.h - 1)) end
    panes[i] = { rect = r, win = win, wid = wid }
    warm(panes[i])
  end
  active = math.random(#panes)
end

local function drawChrome()
  for i, p in ipairs(panes) do
    local r = p.rect
    root.setCursorPos(r.x, r.y)
    local on = i == active
    root.setBackgroundColour(on and GREEN or GRAY)
    root.setTextColour(on and BG or LIME)
    local t = (" " .. i - 1 .. ":" .. p.wid.title .. string.rep(" ", r.w)):sub(1, r.w)
    root.write(t)
  end
  -- byobu status bar
  root.setCursorPos(1, H)
  root.setBackgroundColour(GRAY); root.clearLine()
  local segs = {
    { " u ", colors.white, colors.red },
    { " CC:T ", BG, colors.orange },
    { " 0:hollywood* ", BG, GREEN },
    { " 1:bash- ", LIME, GRAY },
  }
  local x = 1
  for _, s in ipairs(segs) do
    if x + #s[1] - 1 > W then break end
    root.setCursorPos(x, H); root.setBackgroundColour(s[3]); root.setTextColour(s[2]); root.write(s[1])
    x = x + #s[1]
  end
  local right = string.format(" %d! %.2f %d%% %s ", math.random(1, 9), 0.5 + math.random() * 2, math.random(20, 80),
    textutils.formatTime(os.time(), true))
  if W - #right + 1 > x then
    root.setCursorPos(W - #right + 1, H); root.setBackgroundColour(colors.cyan); root.setTextColour(BG); root.write(right)
  end
end

pal(root)
layout()
local tick = os.startTimer(0.15)
local shuffle = os.startTimer(math.random(12, 20))
local swap = os.startTimer(3)
local frame = 0
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == tick then
    frame = frame + 1
    for _, p in ipairs(panes) do
      local ok = pcall(p.wid.step, p.wid, p.win)
      if not ok then p.wid = W_.logs(p.rect.w, math.max(1, p.rect.h - 1)) end
    end
    if frame % 5 == 0 then drawChrome() end
    tick = os.startTimer(0.15)
  elseif e == "timer" and a == swap then
    -- now and then one pane changes what it's running
    local i = math.random(#panes)
    local p = panes[i]
    p.win.setBackgroundColour(BG); p.win.clear()
    -- something not already on screen
    local showing, kind = {}, nil
    for _, q in ipairs(panes) do showing[q.wid.title:match("^%S+")] = true end
    for _ = 1, 10 do
      kind = rnd(KINDS)
      local probe = W_[kind](p.rect.w, math.max(1, p.rect.h - 1))
      if not showing[probe.title:match("^%S+")] then p.wid = probe; break end
    end
    warm(p)
    active = i
    drawChrome()
    swap = os.startTimer(math.random(3, 7))
  elseif (e == "timer" and a == shuffle) or e == "mouse_click" or e == "monitor_touch" or e == "key" or e == "term_resize" then
    layout()
    drawChrome()
    shuffle = os.startTimer(math.random(12, 20))
  end
end
]] },
  { path = "hollow/apps/images.lua", data = [[
-- HollowOS Images: import pictures and look at them.
-- Import: drag a PNG onto this computer's screen (CC: Tweaked uploads it), or paste a web address
-- (any picture: PNG, JPG, GIF, WebP... it's converted to a PNG of the right size on the way).
-- Pictures are shown with CC's drawing characters (2 x 3 pixels per character) and the 16
-- colours that suit each picture best. Also opens .bimg and .nfp (Paint) files.
local ui, theme = hollow.ui, hollow.theme
local png = dofile("/hollow/lib/png.lua")
local picture = dofile("/hollow/lib/picture.lua")

local DIR = "/images"
local disks = dofile("/hollow/lib/disks.lua")
local FOLDERS = { "/images", "/downloads" }
local EXT = { png = true, bimg = true, nfp = true }
if not fs.exists(DIR) then fs.makeDir(DIR) end

local cfg = hollow.config
cfg.images = cfg.images or {}
local ic = cfg.images            -- ic.keepBar (keep the top bar's colours), ic.dither ("auto", "on", "off")
ic.dither = ic.dither or "auto"
local files, sel, scroll = {}, nil, 0
local rows, btns = {}, {}
local viewing = nil   -- the picture being shown, while viewing

local function scan()
  files = {}
  local folders = { table.unpack(FOLDERS) }
  for i, d in ipairs(disks.folders("images")) do if i > 1 then folders[#folders + 1] = d end end
  for _, d in ipairs(folders) do
    if fs.isDir(d) then
      for _, f in ipairs(fs.list(d)) do
        local ext = f:match("%.(%w+)$")
        if ext and EXT[ext:lower()] then
          local p = fs.combine(d, f)
          files[#files + 1] = { path = "/" .. p, name = f, size = fs.getSize(p), dir = d }
        end
      end
    end
  end
  table.sort(files, function(a, b) return a.name:lower() < b.name:lower() end)
end

local function sizeText(n)
  if n >= 1048576 then return string.format("%.1f MB", n / 1048576) end
  if n >= 1024 then return string.format("%d KB", n / 1024) end
  return n .. " B"
end

local function draw()
  local w, h = term.getSize()
  theme.apply(term.current())
  ui.clear(theme.bg)
  ui.header("Images", #files .. " picture" .. (#files == 1 and "" or "s"))
  rows = {}
  local top = 3
  if #files == 0 then
    local lines = ui.wrap("No pictures yet. Drag a PNG file onto this computer's screen to import it, or press URL and paste a picture's web address (any kind of picture works).", w - 3)
    for i, l in ipairs(lines) do ui.text(2, top + i - 1, l, theme.dim, theme.bg) end
  end
  local per = h - top - 1
  scroll = math.max(0, math.min(scroll, math.max(0, #files - per)))
  for i = 1, per do
    local f = files[i + scroll]
    if not f then break end
    local y = top + i - 1
    local on = sel == i + scroll
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local right = sizeText(f.size) .. (f.dir ~= DIR and "  " .. f.dir:sub(2) or "")
    ui.text(2, y, ui.trunc(f.name, w - #right - 4), on and theme.onAccent or theme.text, bg)
    ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
    rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "url", label = "URL" } }
  if not (sel and files[sel]) then
    -- picture settings show when nothing is picked (click an empty spot to un-pick)
    items[#items + 1] = { id = "dither", label = "Smooth: " .. ({ auto = "auto", on = "on", off = "off" })[ic.dither], bg = theme.bar, fg = theme.text }
    if not onMonitor then items[#items + 1] = { id = "bar", label = ic.keepBar and "Colours: 12" or "Colours: 16", bg = theme.bar, fg = theme.text } end
  end
  if sel and files[sel] then
    items[#items + 1] = { id = "view", label = "View", bg = theme.ok, fg = colors.black }
    if not onMonitor and files[sel].name:lower():match("%.png$") then
      items[#items + 1] = { id = "wallpaper", label = "Wallpaper", bg = theme.bar, fg = theme.text }
    end
    items[#items + 1] = { id = "rename", label = "Rename", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "delete", label = "Delete", bg = theme.bar, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

-- Let CC know we're still alive during long work; show progress.
local function progress(text)
  local w, h = term.getSize()
  local last = 0
  return function(frac)
    if os.clock() - last < 0.25 then return end
    last = os.clock()
    if frac then
      local t = text .. " " .. math.floor(math.min(1, frac) * 100) .. "%"
      ui.fill(1, h, w, 1, theme.panel)
      ui.text(2, h, ui.trunc(t, w - 2), theme.moon, theme.panel)
    end
    os.queueEvent("hollow_images_tick")
    os.pullEvent("hollow_images_tick")
  end
end

local function readFile(path, binary)
  local f = fs.open(path, binary and "rb" or "r")
  if not f then return nil end
  local d = f.readAll()
  f.close()
  return d
end

-- Paint (.nfp): one character per pixel, a colour digit
local NFP = "0123456789abcdef"
local function showNfp(data)
  local w, h = term.getSize()
  term.setBackgroundColour(colours.black)
  term.clear()
  local y = 1
  for line in (data .. "\n"):gmatch("([^\n]*)\n") do
    if y > h then break end
    local bg = line:gsub("[^0-9a-f]", "f"):sub(1, w)
    term.setCursorPos(1, y)
    term.blit(string.rep(" ", #bg), bg, bg)
    y = y + 1
  end
end

-- .bimg (from sanjuuni and others): frames of blit rows, with an optional palette
local function showBimg(data)
  local img = textutils.unserialize(data)
  if type(img) ~= "table" or type(img[1]) ~= "table" then return false end
  local frame = img[1]
  local pal = frame.palette or img.palette
  if pal then
    for i = 0, 15 do
      local p = pal[i]
      if type(p) == "table" then term.setPaletteColour(2 ^ i, p[1], p[2], p[3])
      elseif type(p) == "number" then term.setPaletteColour(2 ^ i, p) end
    end
  end
  term.setBackgroundColour(colours.black)
  term.clear()
  for y, row in ipairs(frame) do
    term.setCursorPos(1, y)
    pcall(term.blit, row[1], row[2], row[3])
  end
  return true
end

local function view(f)
  local w, h = term.getSize()
  local data = readFile(f.path, true)
  if not data then ui.alert("Images", "Couldn't open " .. f.name .. "."); return end
  local ext = f.name:match("%.(%w+)$"):lower()
  if ext == "nfp" then showNfp(data); viewing = true; return end
  if ext == "bimg" then
    if showBimg(data) then viewing = true else ui.alert("Images", "That .bimg file can't be read.") end
    return
  end
  -- PNG: decode to the screen's size (2 x 3 pixels per character), then pick colours
  local tick = progress("Opening " .. f.name)
  local pw, ph, r, g, b = png.decode(data, w * 2, h * 3, { yield = tick, bg = { 0, 0, 0 } })
  if not pw then ui.alert("Images", tostring(ph)); return end
  local tick2 = progress("Colouring")
  -- all 16 colours for the picture, unless asked to keep the top bar's (Colours: 12)
  local keep = nil
  if not onMonitor and ic.keepBar then
    keep = {}
    for _, c in ipairs({ theme.bar, theme.text, theme.accent, theme.moon }) do
      local hex = theme.palette[c]
      if hex then keep[c] = { math.floor(hex / 65536) % 256, math.floor(hex / 256) % 256, hex % 256 } end
    end
  end
  local dither = nil
  if ic.dither == "on" then dither = true elseif ic.dither == "off" then dither = false end
  local pic = picture.render(pw, ph, r, g, b, w, h, function() tick2() end, keep, { dither = dither })
  picture.draw(pic, term.current())
  viewing = pic
end

-- where a new picture goes: the computer, or a disk when the computer is short of room
local function saveDir(size)
  return disks.place("images", size) or DIR
end

local function fileName(url, size)
  local n = url:gsub("[?#].*$", ""):match("([^/]+)$") or "picture"
  n = n:gsub("%.%w+$", ""):gsub("[^%w%-_ ]", "")
  if n == "" then n = "picture" end
  local dir = saveDir(size)
  local p, i = fs.combine(dir, n .. ".png"), 2
  while fs.exists(p) do p = fs.combine(dir, n .. "-" .. i .. ".png"); i = i + 1 end
  return p
end

local function get(url)
  local ok, res = pcall(http.get, { url = url, binary = true, headers = { ["User-Agent"] = "HollowOS" } })
  if not ok or not res then return nil end
  local d = res.readAll()
  res.close()
  return d
end

local function fromUrl()
  if not http then ui.alert("Images", "The internet is turned off for computers on this server."); return end
  local url = ui.prompt("Picture from the web", "The picture's address (Ctrl+V to paste). Any kind of picture works:", "")
  if not url or url == "" then return end
  url = url:gsub("%s", "")
  if not url:match("^https?://") then url = "https://" .. url end
  local w, h = term.getSize()
  ui.fill(1, h, w, 1, theme.panel); ui.text(2, h, "Downloading...", theme.moon, theme.panel)
  -- convert (and shrink) with a free image service, so JPGs, GIFs and huge pictures all work;
  -- 328 x 243 is as many pixels as the biggest monitor shows
  local data = get("https://wsrv.nl/?url=" .. textutils.urlEncode(url) .. "&w=328&h=243&fit=inside&output=png&n=1")
  if not data or not png.isPNG(data) then
    data = get(url) -- straight from the site (works for PNGs)
  end
  if not data then ui.alert("Images", "Couldn't download that picture."); return end
  if not png.isPNG(data) then ui.alert("Images", "That address isn't a picture HollowOS can read."); return end
  local path = fileName(url, #data)
  if fs.getFreeSpace(fs.getDir(path)) < #data then ui.alert("Images", "There's no room for that picture, on the computer or a disk."); return end
  local f = fs.open(path, "wb"); f.write(data); f.close()
  hollow.notify("Saved " .. fs.getName(path) .. (path:match("^/?disk") and (" on " .. path:match("^/?(disk%d*)")) or ""))
  scan()
  for i, x in ipairs(files) do if x.path == "/" .. path or x.path == path then sel = i end end
end

-- files dragged onto the screen
local function imported(transfer)
  local n = 0
  for _, file in ipairs(transfer.getFiles()) do
    local name = file.getName():gsub("^.*[/\\]", "")
    local ext = (name:match("%.(%w+)$") or ""):lower()
    if EXT[ext] then
      local data0 = file.readAll()
      local dir = saveDir(#data0)
      local path = fs.combine(dir, name)
      local i = 2
      while fs.exists(path) do path = fs.combine(dir, name:gsub("(%.%w+)$", "-" .. i .. "%1")); i = i + 1 end
      local out = fs.open(path, "wb")
      out.write(data0)
      out.close()
      n = n + 1
    else
      hollow.notify(name .. ": only PNG, .bimg and .nfp files", 4)
    end
    file.close()
  end
  if n > 0 then hollow.notify("Imported " .. n .. " picture" .. (n == 1 and "" or "s")) end
  scan()
end

local function act(id)
  local f = sel and files[sel]
  if id == "url" then fromUrl()
  elseif id == "dither" then
    local i = ui.choose("Smooth colours (dithering)", {
      "Auto: photos smooth, drawings sharp", "On: smooth gradients (best for photos)", "Off: flat colours (best for drawings and pixel art)" })
    if i then ic.dither = ({ "auto", "on", "off" })[i]; hollow.saveConfig() end
  elseif id == "bar" then
    local i = ui.choose("Colours while viewing", {
      "16: the best picture (the top bar changes colour while viewing)", "12: keep the top bar's own colours" })
    if i then ic.keepBar = i == 2; hollow.saveConfig() end
  elseif id == "view" and f then view(f)
  elseif id == "wallpaper" and f then
    -- render it for the desktop using the screen's own 16 colours, so apps and icons keep theirs
    local data = readFile(f.path, true)
    if not data then ui.alert("Images", "Couldn't open " .. f.name .. "."); return end
    local w, h = term.getSize()
    local tick = progress("Making a wallpaper")
    local pw, ph, r, g, b = png.decode(data, w * 2, h * 3, { yield = tick, bg = { 0, 0, 0 } })
    if not pw then ui.alert("Images", tostring(ph)); return end
    local keep = {}
    for c, hex in pairs(theme.palette) do keep[c] = { math.floor(hex / 65536) % 256, math.floor(hex / 256) % 256, hex % 256 } end
    local pic = picture.render(pw, ph, r, g, b, w, h, function() tick() end, keep, { dither = true, fill = true })
    local wdir = disks.place("data", 40000) or "/hollow/data"
    if cfg.wallpaperPath and fs.exists(cfg.wallpaperPath) then fs.delete(cfg.wallpaperPath) end
    cfg.wallpaperPath = wdir .. "/wallpaper.dat"
    local out = fs.open(cfg.wallpaperPath, "wb")
    out.write(textutils.serialize({ rows = pic.rows, x = pic.x, y = pic.y, w = w, h = h, scheme = theme.schemeId }))
    out.close()
    cfg.wallpaper = "picture"
    hollow.saveConfig()
    os.queueEvent("hollow_wallpaper")
    ui.alert("Wallpaper", f.name .. " is your desktop wallpaper now. Change it back from the desktop: right-click an empty spot > Wallpaper.")
  elseif id == "rename" and f then
    local n = ui.prompt("Rename", "New name:", f.name:gsub("%.%w+$", ""))
    if n and n ~= "" then
      local to = fs.combine(f.dir, n:gsub("[^%w%-_ ]", "") .. "." .. f.name:match("%.(%w+)$"))
      if fs.exists(to) then ui.alert("Rename", "There's already a file called that.")
      else fs.move(f.path, to); scan() end
    end
  elseif id == "delete" and f then
    if ui.confirm("Delete", "Move " .. f.name .. " to the Recycle Bin?", "Delete", true) then
      dofile("/hollow/lib/trash.lua").put(f.path); sel = nil; scan()
    end
  end
end

scan()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if viewing then
    -- any click or key goes back to the list
    if e == "mouse_click" or e == "key" or e == "monitor_touch" then
      viewing = nil
      draw()
    elseif e == "term_resize" then viewing = nil; draw() end
  elseif e == "file_transfer" then imported(a); draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); if not viewing then draw() end
    else
      local hitRow = false
      for _, r in ipairs(rows) do
        if ui.hit(r, x, y) then
          hitRow = true
          if sel == r.idx then view(files[sel]) else sel = r.idx end
        end
      end
      if not hitRow and y > 1 then sel = nil end
      if not viewing then draw() end
    end
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/map.lua", data = [[
-- HollowOS Map: a live top-down map of players, waypoints and HollowOS computers.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local render = dofile(hollow.root .. "/lib/maprender.lua")
local map = hollow.map

local view = { cx = 0, cz = 0, scale = 8, labels = true, selected = nil }
local btns, drawn, listHits = {}, {}, {}
local area = {}
local picked = nil   -- world x, z of the last empty spot clicked
local drag = nil
local followMe = true

if not map then
  ui.clear(theme.bg)
  ui.header("Map")
  ui.text(2, 3, "The map service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function mc() return cfg.map end

-- a .hmap file (made by HollowOS's tools/xaero.py or tools/journeymap.py from your minimap): dragged onto the
-- screen, or put in the computer's folder
local function importText(text)
  local T = hollow.terrain
  if not T then return end
  local n, err = T.loadOverview(text, true)
  if not n then ui.alert("Import", err); return end
  ui.alert("Import", n .. " map regions imported (" .. (T.ov.res or 8) .. " blocks per dot). Zoom out to see more of it.")
  view.scale = math.max(view.scale, 4)
end
local function importMap()
  for _, n in ipairs(fs.list("/")) do
    if n:lower():match("%.hmap$") then
      local f = fs.open("/" .. n, "r")
      local text = f.readAll()
      f.close()
      importText(text)
      if hollow.terrain.ov and ui.confirm("Import", "Delete /" .. n .. " now? (A copy was kept for the Map.)", "Delete") then fs.delete("/" .. n) end
      return
    end
  end
  ui.alert("Import", "Make a .hmap file from your minimap with HollowOS's tools/xaero.py (Xaero's World Map) or tools/journeymap.py (JourneyMap), then drag it onto this screen while the Map is open, or put it in the computer's folder (world/computercraft/computer/" .. os.getComputerID() .. "/ on the server), and choose Import again.")
end

local function centreOnMe()
  if map.me then view.cx, view.cz = map.me.x, map.me.z end
end

local function sorted()
  local list = {}
  for _, m in ipairs(map.markers()) do
    if m.kind ~= "me" then
      local d = map.bearing(m.x, m.z)
      m.dist = d or math.huge
      if m.dim and m.dim ~= mc().dim then m.dist = math.huge end
      list[#list + 1] = m
    end
  end
  table.sort(list, function(a, b) if a.dist ~= b.dist then return a.dist < b.dist end return a.name < b.name end)
  return list
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, listHits = {}, {}
  -- toolbar
  ui.fill(1, 1, w, 1, theme.panel)
  local tools = {
    { id = "out", label = "-", bg = theme.bar, fg = theme.text },
    { id = "in", label = "+", bg = theme.bar, fg = theme.text },
    { id = "fit", label = "All", bg = theme.bar, fg = theme.text },
    { id = "me", label = "Me", bg = followMe and theme.accent or theme.bar, fg = followMe and theme.onAccent or theme.text },
    { id = "labels", label = "Aa", bg = view.labels and theme.accent or theme.bar, fg = view.labels and theme.onAccent or theme.text },
    { id = "land", label = "Land", bg = mc().terrain ~= false and theme.accent or theme.bar, fg = mc().terrain ~= false and theme.onAccent or theme.text },
  }
  -- on a pocket there's no room for every button: names move into the Land menu
  if w < 31 then table.remove(tools, 5) end
  local r = ui.buttonRow(1, 1, tools, w)
  for k, v in pairs(r) do btns[k] = v end
  local pos = "X " .. math.floor(view.cx) .. "  Z " .. math.floor(view.cz)
  if #pos + 28 <= w then ui.text(w - #pos, 1, pos, theme.dim, theme.panel) end

  -- layout: map, and a list beside it when there's room
  local listW = (w >= 45) and 19 or 0
  area = { x = 1, y = 2, w = w - listW, h = h - 2 }
  view.dim = mc().dim
  view.terrain = (mc().terrain ~= false) and hollow.terrain or nil
  drawn = render.draw(ui, theme, area.x, area.y, area.w, area.h, view, map.markers())
  -- why there's no land yet
  local T = hollow.terrain
  if mc().terrain ~= false and T and not T.known() then
    local msg
    if map.scanner and map.scanner() then
      msg = not map.me and "Set this computer's position to scan" or (map.scanError and ("Scanner: " .. map.scanError) or "Scanning the ground...")
    else
      msg = "No land yet: Land > Import a map, or add a Geo Scanner"
    end
    ui.text(area.x + 1, area.y + area.h - 1, ui.trunc(msg, area.w - 2), theme.dim, theme.bg)
  end
  if not map.me then
    local msg = "Position unknown: press Set pos"
    ui.text(area.x + 1, area.y + area.h - 2, ui.trunc(msg, area.w - 2), theme.warn, theme.bg)
  end

  if listW > 0 then
    local lx = w - listW + 1
    ui.fill(lx, 2, listW, h - 2, theme.panel)
    local y = 2
    local list = sorted()
    if #list == 0 then
      for i, l in ipairs(ui.wrap("No players or waypoints yet. Add a Player Detector, or press + Waypoint.", listW - 2)) do
        ui.text(lx + 1, 2 + i, l, theme.dim, theme.panel)
      end
    end
    for _, m in ipairs(list) do
      if y > h - 1 then break end
      local g, col = render.glyph(m)
      local sel = view.selected == m.name
      local bg = sel and theme.accent or theme.panel
      ui.fill(lx, y, listW, 1, bg)
      ui.text(lx + 1, y, g, sel and theme.onAccent or col, bg)
      local where
      if m.dim and m.dim ~= mc().dim then where = map.dimName(m.dim)
      else
        local d, dir = map.bearing(m.x, m.z)
        where = d and (d .. "m " .. dir) or ""
      end
      where = ui.trunc(where, 9)
      ui.text(lx + 3, y, ui.trunc(m.name, listW - 5 - #where), sel and theme.onAccent or theme.text, bg)
      ui.text(lx + listW - #where - 1, y, where, sel and theme.onAccent or theme.dim, bg)
      listHits[#listHits + 1] = { x = lx, y = y, w = listW, h = 1, marker = m }
      y = y + 1
    end
  end

  -- bottom bar: what's selected, and actions
  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "addwp", label = "+ Waypoint" },
    { id = "setpos", label = "Set pos", bg = theme.bar, fg = theme.text },
  }
  local selWp
  for i, wp in ipairs(mc().waypoints) do if wp.name == view.selected then selWp = i end end
  if selWp then items[#items + 1] = { id = "delwp", label = "Remove", bg = theme.bar, fg = theme.err } end
  local rb = ui.buttonRow(1, h, items, w)
  for k, v in pairs(rb) do btns[k] = v end
  local info
  for _, m in ipairs(map.markers()) do
    if m.name == view.selected then
      info = m.name .. "  " .. m.x .. ", " .. (m.y or "?") .. ", " .. m.z
      if m.health then info = info .. "  \3" .. math.floor(m.health) end
    end
  end
  if not info and map.me then info = "You: " .. map.me.x .. ", " .. map.me.y .. ", " .. map.me.z end
  local used = 0
  for _, b in pairs(rb) do used = math.max(used, b.x + b.w) end
  if info and used + 2 + 6 <= w then ui.text(used + 1, h, ui.trunc(info, w - used - 1), theme.moon, theme.panel) end
end

local function zoom(dir)
  local idx = 1
  for i, s in ipairs(render.SCALES) do if s == view.scale then idx = i end end
  idx = math.max(1, math.min(#render.SCALES, idx + dir))
  view.scale = render.SCALES[idx]
end

local function readCoords(title, msg, default)
  local v = ui.prompt(title, msg, default)
  if not v then return end
  local nums = {}
  for n in v:gmatch("%-?%d+") do nums[#nums + 1] = tonumber(n) end
  if #nums == 2 then return nums[1], 64, nums[2] end
  if #nums >= 3 then return nums[1], nums[2], nums[3] end
  ui.alert(title, "Type the coordinates as X Y Z (or X Z), for example: 120 64 -340")
end

local COLOURS = { { "Yellow", colors.yellow }, { "Moon", colors.lightBlue }, { "Purple", colors.purple },
  { "Green", colors.lime }, { "Orange", colors.orange }, { "Red", colors.red } }

local function act(id)
  if id == "out" then zoom(1)
  elseif id == "in" then zoom(-1)
  elseif id == "fit" then
    followMe = false
    view.cx, view.cz, view.scale = render.fit(map.markers(), area.w, area.h, mc().dim)
  elseif id == "me" then followMe = true; centreOnMe(); view.scale = math.min(view.scale, 2)
  elseif id == "labels" then view.labels = not view.labels
  elseif id == "land" then
    local T = hollow.terrain
    local opts = { "Land: " .. (mc().terrain == false and "off (turn on)" or "on (turn off)"), "Import a map file (.hmap)" }
    if T and T.ov then opts[#opts + 1] = "Remove the imported map" end
    if T and T.count > 0 then opts[#opts + 1] = "Forget scanned land (" .. T.count .. " chunks)" end
    local namesOpt = "Names: " .. (view.labels and "on (turn off)" or "off (turn on)")
    if not btns.labels then opts[#opts + 1] = namesOpt end
    local i = ui.choose("Land", opts)
    if i == 1 then mc().terrain = (mc().terrain == false); hollow.saveConfig()
    elseif i == 2 then importMap()
    elseif opts[i] == namesOpt then view.labels = not view.labels
    elseif opts[i] == "Remove the imported map" then T.dropOverview()
    elseif i and opts[i]:find("^Forget") then T.clear() end
  elseif id == "addwp" then
    local name = ui.prompt("New waypoint", "Name (for example: Stargate, Mine, Outpost):")
    if not name or name == "" then return end
    local dx, dy, dz
    if picked then dx, dy, dz = picked[1], 64, picked[2]
    elseif map.me then dx, dy, dz = map.me.x, map.me.y, map.me.z
    else dx, dy, dz = math.floor(view.cx), 64, math.floor(view.cz) end
    local x, y, z = readCoords("New waypoint", "Coordinates (X Y Z). Tip: click the map first to start from that spot.",
      dx .. " " .. dy .. " " .. dz)
    if not x then return end
    local opts = {}
    for i, c in ipairs(COLOURS) do opts[i] = c[1] end
    local ci = ui.choose("Colour", opts) or 1
    map.addWaypoint({ name = name, x = x, y = y, z = z, dim = mc().dim, colour = COLOURS[ci][2] })
    view.selected = name
    hollow.notify("Waypoint added: " .. name)
  elseif id == "delwp" then
    for i, wp in ipairs(mc().waypoints) do
      if wp.name == view.selected then
        if ui.confirm("Remove waypoint", "Remove " .. wp.name .. "?", "Remove", true) then
          map.removeWaypoint(i)
          view.selected = nil
        end
        break
      end
    end
  elseif id == "setpos" then
    local i = ui.choose("This computer's position", { "Type it in (X Y Z, from F3)", "Use GPS", "Dimension: " .. map.dimName(mc().dim) })
    if i == 1 then
      local d = map.me and (map.me.x .. " " .. map.me.y .. " " .. map.me.z) or ""
      local x, y, z = readCoords("Position", "This computer's coordinates (press F3 in-game to see yours):", d)
      if x then map.setHome(x, y, z); followMe = true; centreOnMe() end
    elseif i == 2 then
      map.clearHome()
      hollow.notify("Asking GPS for this computer's position...")
    elseif i == 3 then
      local dims = { "minecraft:overworld", "minecraft:the_nether", "minecraft:the_end" }
      local j = ui.choose("Which dimension is this computer in?", { "Overworld", "Nether", "End", "Other (type it)" })
      if j and j <= 3 then mc().dim = dims[j]
      elseif j == 4 then
        local d = ui.prompt("Dimension", "Its id, like eclipsegate:moonlit_hollow", mc().dim)
        if d and d ~= "" then mc().dim = d end
      end
      hollow.saveConfig()
    end
  end
end

centreOnMe()
-- start close enough in to see the land
if hollow.terrain and hollow.terrain.known() then view.scale = math.min(view.scale, 4) end
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "file_transfer" then
    local ok, files = pcall(function() return a.getFiles() end)
    for _, f in ipairs(ok and files or {}) do
      local text = f.readAll()
      pcall(f.close)
      importText(text)
    end
    draw()
  elseif e == "hollow_map" then
    if followMe then centreOnMe() end
    draw()
  elseif e == "mouse_click" then
    drag = nil
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit
      for _, l in ipairs(listHits) do if ui.hit(l, x, y) then hit = l.marker end end
      for _, d in ipairs(drawn) do if d.x == x and d.y == y then hit = d.marker end end
      if hit then
        view.selected = hit.name
        if listHits[1] and x >= listHits[1].x and (not hit.dim or hit.dim == mc().dim) then
          followMe = false
          view.cx, view.cz = hit.x, hit.z
        end
      elseif ui.hit(area, x, y) then
        view.selected = nil
        picked = { render.toWorld(view, area.x, area.y, area.w, area.h, x, y) }
        drag = { x = x, y = y, cx = view.cx, cz = view.cz }
      end
    end
    draw()
    if picked and not view.selected then
      local w, h = term.getSize()
      ui.text(2, h, ui.trunc("Spot: " .. picked[1] .. ", " .. picked[2] .. "  (+ Waypoint uses it)", w - 2), theme.moon, theme.panel)
    end
  elseif e == "mouse_drag" and drag then
    followMe = false
    view.cx = drag.cx - (x - drag.x) * view.scale
    view.cz = drag.cz - (y - drag.y) * view.scale * 1.5
    picked = nil
    draw()
  elseif e == "mouse_up" then
    drag = nil
  elseif e == "mouse_scroll" then
    zoom(a)
    draw()
  elseif e == "key" then
    local step = view.scale * 4
    if a == keys.left then view.cx = view.cx - step; followMe = false
    elseif a == keys.right then view.cx = view.cx + step; followMe = false
    elseif a == keys.up then view.cz = view.cz - step * 1.5; followMe = false
    elseif a == keys.down then view.cz = view.cz + step * 1.5; followMe = false
    elseif a == keys.equals or a == keys.numPadAdd then zoom(-1)
    elseif a == keys.minus or a == keys.numPadSubtract then zoom(1) end
    draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/messages.lua", data = [[
-- HollowOS Messages: send notes to other HollowOS users on your network, with receipts.
-- Sent: one tick when it reached their computer, two when they've read it.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local net = hollow.net
local box = "inbox"
local scroll = 0
local open = nil -- the message being read
local btns = {}
local rows = {}

if not net then
  ui.clear(theme.bg); ui.header("Messages")
  ui.text(2, 3, "The network service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function who(m) return tostring(m.user or m.label or ("#" .. tostring(m.fromId))) end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Messages", net.unread > 0 and (net.unread .. " new") or "")
  rows = {}
  if open then
    local m = open
    ui.text(2, 3, ui.trunc((box == "inbox" and ("From " .. who(m)) or ("To " .. (m.toLabel or (m.to and ("#" .. m.to) or "everyone")))), w - 2), theme.moon, theme.bg)
    ui.text(2, 4, ui.trunc((m.time or "") .. "  day " .. tostring(m.day or "?"), w - 2), theme.dim, theme.bg)
    for i, l in ipairs(ui.wrap(m.text or "", w - 3)) do
      if 5 + i < h then ui.text(2, 5 + i, l, theme.text, theme.bg) end
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = { { id = "back", label = "Back" } }
    if box == "inbox" then items[#items + 1] = { id = "reply", label = "Reply", bg = theme.bar, fg = theme.text } end
    btns = ui.buttonRow(2, h, items, w)
    return
  end
  -- tabs
  ui.fill(1, 2, w, 1, theme.panel)
  local t1 = " Inbox" .. (net.unread > 0 and (" " .. net.unread) or "") .. " "
  local t2 = " Sent "
  ui.text(2, 2, t1, box == "inbox" and theme.onAccent or theme.text, box == "inbox" and theme.accent or theme.panel)
  ui.text(3 + #t1, 2, t2, box == "sent" and theme.onAccent or theme.text, box == "sent" and theme.accent or theme.panel)
  local tabs = { { id = "tab_inbox", x = 2, y = 2, w = #t1, h = 1 }, { id = "tab_sent", x = 3 + #t1, y = 2, w = #t2, h = 1 } }
  local list = box == "inbox" and net.inbox or net.outbox
  if not net.ready() then
    for i, l in ipairs(ui.wrap("Set a network code first (Network app, or Alerts > Share), the same on every computer you want to message.", w - 3)) do
      ui.text(2, 3 + i, l, theme.dim, theme.bg)
    end
  elseif #list == 0 then
    ui.text(2, 4, box == "inbox" and "No messages yet." or "Nothing sent yet.", theme.dim, theme.bg)
  end
  local per = h - 4
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local m = list[i + scroll]
    if not m then break end
    local y = 3 + i
    local unread = box == "inbox" and not m.read
    local mark = ""
    if box == "sent" then mark = (m.state == "read" and "\251\251") or (m.state == "delivered" and "\251 ") or (m.state == "not sent" and "! " or "  ") end
    local head = box == "inbox" and who(m) or (m.toLabel or (m.to and ("#" .. m.to) or "everyone"))
    local right = (m.time or "")
    ui.text(2, y, unread and "\7" or " ", theme.moon, theme.bg)
    ui.text(3, y, ui.trunc(head, 12), unread and theme.text or theme.dim, theme.bg)
    ui.text(16, y, ui.trunc(m.text or "", w - 16 - #right - 4), unread and theme.text or theme.dim, theme.bg)
    if mark ~= "" then ui.text(w - #right - 3, y, mark, m.state == "read" and theme.ok or (m.state == "not sent" and theme.err or theme.dim), theme.bg) end
    ui.text(w - #right, y, right, theme.dim, theme.bg)
    rows[#rows + 1] = { m = m, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, { { id = "new", label = "New message" },
    { id = "clear", label = "Clear " .. box, bg = theme.bar, fg = theme.text } }, w)
  for _, t in ipairs(tabs) do btns[t.id] = t end
end

local function compose(toId)
  if not net.ready() then ui.alert("Messages", "Set a network code first (Network app)."); return end
  if not toId then
    local peers = net.list()
    local opts, ids = { "Everyone" }, { false }
    for _, p in ipairs(peers) do
      opts[#opts + 1] = (p.user or "?") .. " on " .. p.label .. (p.online and "" or " (offline)")
      ids[#ids + 1] = p.id
    end
    local i = ui.choose("Send to", opts)
    if not i then return end
    toId = ids[i]
  end
  local text = ui.prompt("New message", nil, "")
  if not text or text == "" then return end
  local p = toId and net.peers[toId]
  local m = net.message(toId or nil, text, p and ((p.user or "?") .. " on " .. p.label) or (toId and ("#" .. toId) or "everyone"))
  hollow.notify(m.state == "not sent" and "Not sent: no modem or network code" or "Sent", 3)
end

local function act(id)
  if id == "tab_inbox" then box = "inbox"; scroll = 0
  elseif id == "tab_sent" then box = "sent"; scroll = 0
  elseif id == "new" then compose()
  elseif id == "clear" then
    if ui.confirm("Clear", "Delete everything in " .. box .. "?", "Clear", true) then net.deleteAll(box == "inbox" and "inbox" or "outbox") end
  elseif id == "back" then open = nil
  elseif id == "reply" and open then
    local to = open.fromId
    open = nil
    compose(to)
  end
end

net.markRead()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_messages" or e == "term_resize" then
    if box == "inbox" and not open then net.markRead() end
    draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    elseif not open then
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then open = r.m end end
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
]] },
  { path = "hollow/apps/network.lua", data = [[
-- HollowOS Network: every HollowOS computer, pocket and display on your network code.
-- Update, restart or restyle one or all of them from here.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local net = hollow.net
local sel, scroll = nil, 0
local rows, btns = {}, {}

if not net then
  ui.clear(theme.bg); ui.header("Network")
  ui.text(2, 3, "The network service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function ago(s)
  s = math.floor(s)
  if s < 60 then return s .. "s" end
  return math.floor(s / 60) .. "m"
end

local function setCode()
  local v = ui.prompt("Network code", "Every computer with the same code is on your network (it's the same as the Share code in Alerts). Pick something other players won't guess:", cfg.share.code or "")
  if v and v ~= "" then
    cfg.share.code = v
    hollow.saveConfig()
    net.refresh()
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local list = net.list()
  local online = 0
  for _, p in ipairs(list) do if p.online then online = online + 1 end end
  ui.header("Network", net.ready() and (online .. " online") or "not set up")
  rows = {}
  if not net.ready() then
    local lines = ui.wrap("Give every HollowOS computer (and pocket) the same network code, and they'll show up here. They need a modem: wireless or ender modems for distance, or cables.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "code", label = "Set network code" } }, w)
    return
  end
  -- this computer first
  ui.fill(1, 3, w, 1, theme.panel)
  local mine = (os.getComputerLabel() or ("Computer #" .. os.getComputerID())) .. " (this one)"
  ui.text(2, 3, ui.trunc(mine, w - 14), theme.moon, theme.panel)
  local v = hollow.version
  ui.text(w - #v, 3, v, theme.dim, theme.panel)
  if #list == 0 then
    local lines = ui.wrap(net.hasModem() and "No other computers yet. Set the same network code on them (Network or Alerts > Share)." or "No modem on this computer. Attach a wireless or ender modem.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
  end
  local per = h - 6
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local p = list[i + scroll]
    if not p then break end
    local y = 4 + i
    local on = sel == p.id
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    ui.text(2, y, p.online and "\7" or "\7", p.online and (p.locked and theme.err or theme.ok) or theme.dim, bg)
    local kind = p.pocket and "pocket" or (p.edition and p.edition:find("Display") and "display" or "")
    local right = (p.version or "?") .. "  " .. (p.online and ago(os.clock() - p.seen) or "offline")
    local left = p.label .. (p.user and ("  " .. p.user) or "") .. (kind ~= "" and ("  " .. kind) or "") .. (p.locked and "  LOCKDOWN" or "")
    ui.text(4, y, ui.trunc(left, w - #right - 6), on and theme.onAccent or theme.text, bg)
    ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
    rows[#rows + 1] = { id = p.id, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  if sel and net.peers[sel] then
    items[#items + 1] = { id = "update1", label = "Update" }
    items[#items + 1] = { id = "restart1", label = "Restart", bg = theme.bar, fg = theme.warn }
    items[#items + 1] = { id = "msg1", label = "Message", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "style1", label = "Copy my look", bg = theme.bar, fg = theme.text }
  else
    items[#items + 1] = { id = "updateall", label = "Update all" }
    items[#items + 1] = { id = "styleall", label = "Copy my look to all", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "more", label = "More", bg = theme.bar, fg = theme.text }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function myStyle()
  return { scheme = theme.schemeId, accent = theme.accentId, layout = cfg.layout == "classic" and "classic" or "windows" }
end

local function act(id)
  local p = sel and net.peers[sel]
  if id == "code" then setCode()
  elseif id == "update1" and p then
    net.command(p.id, "update"); hollow.notify("Asked " .. p.label .. " to update", 3)
  elseif id == "restart1" and p then
    if ui.confirm("Restart", "Restart " .. p.label .. "?", "Restart", true) then net.command(p.id, "restart") end
  elseif id == "msg1" and p then
    local t = ui.prompt("Message " .. (p.user or p.label), nil, "")
    if t and t ~= "" then net.message(p.id, t, (p.user or "?") .. " on " .. p.label); hollow.notify("Sent to " .. p.label, 3) end
  elseif id == "style1" and p then
    net.command(p.id, "style", myStyle()); hollow.notify("Sent your colours and layout to " .. p.label, 3)
  elseif id == "updateall" then
    if ui.confirm("Update all", "Ask every computer on the network to check for an update and install it?", "Update all") then
      net.command(nil, "update"); hollow.notify("Asked every computer to update", 3)
    end
  elseif id == "styleall" then
    if ui.confirm("Copy my look", "Give every computer on the network this computer's colours, accent and layout?", "Copy") then
      net.command(nil, "style", myStyle())
    end
  elseif id == "more" then
    local i = ui.choose("Network", {
      "Network code: " .. (cfg.share.code and "set (change)" or "not set"),
      "Remote control of this computer: " .. (cfg.share.control == false and "off" or "on"),
      "Restart every computer",
      "Look for computers now" })
    if i == 1 then setCode()
    elseif i == 2 then
      cfg.share.control = (cfg.share.control == false) and nil or false
      hollow.saveConfig()
      hollow.notify(cfg.share.control == false and "Others can only ask this computer to update" or "Others can update, restart and restyle this computer", 4)
    elseif i == 3 then
      if ui.confirm("Restart all", "Restart every other computer on the network?", "Restart all", true) then net.command(nil, "restart") end
    elseif i == 4 then net.refresh() end
  end
end

draw()
local timer = os.startTimer(5)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_network" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then draw(); timer = os.startTimer(5)
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit = nil
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then hit = r.id end end
      sel = (hit and hit ~= sel) and hit or nil
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
]] },
  { path = "hollow/apps/notes.lua", data = [[
-- HollowOS Notes: quick notes (coordinates, gate addresses, to-dos), kept in /hollow/data/notes
-- so they go into backups too.
local ui, theme = hollow.ui, hollow.theme
local DIR = "/hollow/data/notes"
if not fs.exists(DIR) then fs.makeDir(DIR) end

local notes, sel, scroll, view = {}, nil, 0, 0
local rows, btns = {}, {}

local function load()
  notes = {}
  for _, f in ipairs(fs.list(DIR)) do
    local p = fs.combine(DIR, f)
    if not fs.isDir(p) then
      local h = fs.open(p, "r"); local text = h and h.readAll() or ""; if h then h.close() end
      notes[#notes + 1] = { file = p, title = f:gsub("%.txt$", ""), text = text }
    end
  end
  table.sort(notes, function(a, b) return a.title:lower() < b.title:lower() end)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Notes", #notes .. " note" .. (#notes == 1 and "" or "s"))
  rows = {}
  local listW = (w >= 40) and math.floor(w * 0.35) or w
  local per = h - 3
  if #notes == 0 then
    for i, l in ipairs(ui.wrap("No notes yet. Press New to write one: gate addresses, coordinates, things to build.", listW - 2)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
  end
  scroll = math.max(0, math.min(scroll, math.max(0, #notes - per)))
  for i = 1, per do
    local idx = i + scroll
    local n = notes[idx]
    if not n then break end
    local y = 2 + i
    local on = idx == sel
    ui.fill(1, y, listW, 1, on and theme.accent or theme.bg)
    ui.text(2, y, ui.trunc(n.title, listW - 2), on and theme.onAccent or theme.text, on and theme.accent or theme.bg)
    rows[#rows + 1] = { idx = idx, x = 1, y = y, w = listW, h = 1 }
  end
  -- the selected note's text, on the right (wide screens) or instead of the list (narrow)
  local n = sel and notes[sel]
  if n and listW < w then
    ui.fill(listW + 1, 2, 1, h - 2, theme.panel)
    local lines = ui.wrap(n.text ~= "" and n.text or "(empty)", w - listW - 3)
    view = math.max(0, math.min(view, math.max(0, #lines - (h - 3))))
    for i = 1, h - 3 do
      local l = lines[i + view]
      if not l then break end
      ui.text(listW + 3, 2 + i, l, n.text ~= "" and theme.text or theme.dim, theme.bg)
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "new", label = "New" } }
  if n then
    items[#items + 1] = { id = "edit", label = "Edit", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "rename", label = "Rename", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "delete", label = "Delete", bg = theme.bar, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function safeName(t)
  t = t:gsub("[^%w%s%-_%.']", ""):gsub("^%s+", ""):gsub("%s+$", "")
  return t ~= "" and t or nil
end

local function act(id)
  local n = sel and notes[sel]
  if id == "new" then
    local t = ui.prompt("New note", "Title:", "")
    t = t and safeName(t)
    if not t then return end
    local p = fs.combine(DIR, t .. ".txt")
    if not fs.exists(p) then local f = fs.open(p, "w"); f.close() end
    hollow.open("editor", p)
  elseif id == "edit" and n then
    hollow.open("editor", n.file)
  elseif id == "rename" and n then
    local t = ui.prompt("Rename", "New title:", n.title)
    t = t and safeName(t)
    if not t or t == n.title then return end
    local p = fs.combine(DIR, t .. ".txt")
    if fs.exists(p) then ui.alert("Rename", "There's already a note called " .. t .. "."); return end
    fs.move(n.file, p)
  elseif id == "delete" and n then
    if ui.confirm("Delete", "Delete the note " .. n.title .. "?", "Delete", true) then fs.delete(n.file); sel = nil end
  end
  load()
end

load()
draw()
local refresh = os.startTimer(2) -- pick up edits made in the Editor tab
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then sel = r.idx; view = 0 end end
    end
    draw()
  elseif e == "mouse_scroll" then
    local w = term.getSize()
    local listW = (w >= 40) and math.floor(w * 0.35) or w
    if x > listW then view = math.max(0, view + a) else scroll = math.max(0, scroll + a) end
    draw()
  elseif e == "timer" and a == refresh then
    local title = sel and notes[sel] and notes[sel].title
    load()
    if title then for i, n in ipairs(notes) do if n.title == title then sel = i end end end
    draw()
    refresh = os.startTimer(2)
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/quests.lua", data = [[
-- HollowOS Quests: your modpack's quest book (Ember's Questing) with progress.
-- Item tasks are checked against your storage; tick the rest when you've done them in game.
-- Progress is shared with the other computers on your network.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local qb = dofile("/hollow/lib/questbook.lua")(hollow)
local qc = cfg.quests

local view = "chapters" -- "chapters", "quests" or "quest"
local special = nil      -- instead of a chapter: { title = ..., list = {...} } (Pinned, or search results)
local chapterId = qc.chapter
local quest = nil
local sel, scroll = 1, 0
local rows, btns = {}, {}
local loading = nil

local MARK = { done = "\251", ready = "!", open = "\7", locked = "-" }
local function markCol(s)
  return ({ done = theme.ok, ready = colors.yellow, open = theme.moon, locked = theme.dim })[s]
end

local function bar(x, y, w, f, col)
  ui.fill(x, y, w, 1, theme.panel)
  ui.fill(x, y, math.floor(w * math.max(0, math.min(1, f)) + 0.5), 1, col or theme.ok)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  rows, btns = {}, {}
  local book = qb.index
  if loading then
    ui.header("Quests")
    ui.text(2, 3, loading, theme.dim, theme.bg)
    return
  end
  if not book then
    ui.header("Quests")
    for i, l in ipairs(ui.wrap(qb.err or "No quest book loaded.", w - 3)) do ui.text(2, 2 + i, l, theme.err, theme.bg) end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "reload", label = "Try again" }, { id = "book", label = "Book", bg = theme.bar, fg = theme.text } }, w)
    return
  end

  if view == "chapters" then
    local done, all = qb.total()
    ui.header(book.title or "Quests", done .. "/" .. all)
    bar(2, 2, w - 2, all > 0 and done / all or 0)
    -- the chapter list, with "Pinned" first when anything is pinned
    local entries = {}
    local nPins = 0
    for _ in pairs((qc.pins or {})[qc.url] or {}) do nPins = nPins + 1 end
    if nPins > 0 then entries[1] = { pinned = true, title = "Pinned quests", count = nPins } end
    for _, c in ipairs(book.chapters) do entries[#entries + 1] = c end
    local per = h - 3
    sel = math.max(1, math.min(sel, #entries))
    if sel <= scroll then scroll = sel - 1 elseif sel > scroll + per then scroll = sel - per end
    for i = 1, per do
      local c = entries[i + scroll]
      if not c then break end
      local y = 2 + i
      local on = sel == i + scroll
      local bg = on and theme.accent or theme.bg
      ui.fill(1, y, w, 1, bg)
      if c.pinned then
        ui.text(2, y, "*", colors.yellow, bg)
        ui.text(4, y, c.title, on and theme.onAccent or colors.yellow, bg)
        local r = tostring(c.count)
        ui.text(w - #r, y, r, on and theme.onAccent or theme.dim, bg)
        rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
      else
      local d = math.min(c.count or 0, qb.doneCount(c.id))
      local right = d .. "/" .. (c.count or 0)
      local full = d >= (c.count or 0) and (c.count or 0) > 0
      ui.text(2, y, full and "\251" or " ", theme.ok, bg)
      ui.text(4, y, ui.trunc(c.title, w - #right - 15), on and theme.onAccent or theme.text, bg)
      -- a little progress bar per chapter
      local bw = 8
      local bx = w - #right - bw - 1
      if bx > 20 then
        ui.fill(bx, y, bw, 1, on and theme.bar or theme.panel)
        ui.fill(bx, y, math.floor(bw * (c.count > 0 and d / c.count or 0) + 0.5), 1, theme.ok)
      end
      ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
      rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
      end
    end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "open", label = "Open" }, { id = "search", label = "Search", bg = theme.bar, fg = theme.text }, { id = "import", label = "Import", bg = theme.bar, fg = theme.text },
      { id = "book", label = "Book", bg = theme.bar, fg = theme.text },
      { id = "reload", label = "Refresh", bg = theme.bar, fg = theme.text } }, w)

  elseif view == "quests" then
    local c = special or qb.chapters[chapterId]
    local list = {}
    for _, q in ipairs(special and special.list or c.quests) do
      if not (qc.hideDone and qb.isDone(q.chapter, q.id)) then list[#list + 1] = q end
    end
    if special then ui.header(special.title, #special.list .. (#special.list == 1 and " quest" or " quests"))
    else ui.header(c.title, qb.doneCount(chapterId) .. "/" .. #c.quests) end
    local per = h - 2
    sel = math.max(1, math.min(sel, math.max(1, #list)))
    if sel <= scroll then scroll = sel - 1 elseif sel > scroll + per then scroll = sel - per end
    if #list == 0 then ui.text(2, 3, "Every quest here is done.", theme.ok, theme.bg) end
    for i = 1, per do
      local q = list[i + scroll]
      if not q then break end
      local y = 1 + i
      local on = sel == i + scroll
      local bg = on and theme.accent or theme.bg
      local s = qb.status(q)
      ui.fill(1, y, w, 1, bg)
      ui.text(2, y, MARK[s], markCol(s), bg)
      local tag = (s == "ready" and "ready") or (q.optional and "optional") or ""
      if special and qb.index then
        for _, ic in ipairs(qb.index.chapters) do if ic.id == q.chapter then tag = ui.trunc(ic.title, 16) end end
        if s == "ready" then tag = "ready" end
      end
      if qb.isPinned(q) then ui.text(1, y, "*", colors.yellow, bg) end
      ui.text(4, y, ui.trunc(q.title, w - #tag - 6), (s == "locked" or s == "done") and (on and theme.onAccent or theme.dim) or (on and theme.onAccent or theme.text), bg)
      if #tag > 0 then ui.text(w - #tag, y, tag, s == "ready" and colors.yellow or theme.dim, bg) end
      rows[#rows + 1] = { q = q, idx = i + scroll, x = 1, y = y, w = w, h = 1 }
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = { { id = "back", label = "Chapters" } }
    if not special then items[#items + 1] = { id = "next", label = "Next quest", bg = theme.bar, fg = theme.text } end
    items[#items + 1] = { id = "hide", label = qc.hideDone and "Show done" or "Hide done", bg = theme.bar, fg = theme.text }
    btns = ui.buttonRow(2, h, items, w)

  elseif view == "quest" and quest then
    local q = quest
    local s = qb.status(q)
    ui.header(q.title, ({ done = "done", ready = "ready to hand in", open = "to do", locked = "locked" })[s])
    local y = 3
    local function line(t, col)
      for _, l in ipairs(ui.wrap(t, w - 3)) do
        if y < h - 1 then ui.text(2, y, l, col or theme.text, theme.bg) end
        y = y + 1
      end
    end
    for _, d in ipairs(q.desc or {}) do if d == "" then y = y + 1 else line(d, theme.text) end end
    y = y + 1
    if y < h - 1 then ui.text(2, y, "Tasks", theme.moon, theme.bg) end
    y = y + 1
    for _, t in ipairs(q.tasks or {}) do
      local txt, ok = qb.task(t)
      local m = ok == true and "\251 " or (ok == false and "- " or "  ")
      line(m .. txt, ok == true and theme.ok or theme.text)
    end
    if #(q.rewards or {}) > 0 and y < h - 2 then
      y = y + 1
      local rw = {}
      for _, r in ipairs(q.rewards) do rw[#rw + 1] = qb.reward(r) end
      line("Rewards: " .. table.concat(rw, ", "), colors.yellow)
    end
    if s == "locked" then
      local need = {}
      local byId = (qb.chapters[q.chapter] or {}).byId or {}
      for _, d in ipairs(q.deps or {}) do if not qb.doneAnywhere(d) then need[#need + 1] = (byId[d] or {}).title or d end end
      if #need > 0 and y < h - 1 then line("Needs: " .. table.concat(need, ", "), theme.dim) end
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = { { id = "back", label = "Back" } }
    if s == "done" then items[#items + 1] = { id = "undo", label = "Not done", bg = theme.bar, fg = theme.text }
    else items[#items + 1] = { id = "done", label = "Done", bg = theme.ok, fg = colors.black } end
    items[#items + 1] = { id = "pin", label = qb.isPinned(q) and "Unpin" or "Pin", bg = theme.bar, fg = colors.yellow }
    btns = ui.buttonRow(2, h, items, w)
  end
end

local function busy(text)
  loading = text
  draw()
end

local function openChapter(id)
  busy("Opening the chapter...")
  local c = qb.chapter(id)
  loading = nil
  if c then
    chapterId = id
    qc.chapter = id
    hollow.saveConfig()
    view, sel, scroll = "quests", 1, 0
    -- start at the first quest that isn't done
    local list = {}
    for _, q in ipairs(c.quests) do if not (qc.hideDone and qb.isDone(q.chapter, q.id)) then list[#list + 1] = q end end
    for i, q in ipairs(list) do
      local s = qb.status(q)
      if s == "ready" or s == "open" then sel = i; break end
    end
  else
    ui.alert("Quests", qb.err or "Couldn't open that chapter.")
  end
end

-- Bring in what's already done in game, from a copy of the world's embersquesting_progress.dat
local FILE = "embersquesting_progress.dat"
local function importData(data)
  busy("Reading your quest progress...")
  local owners, err = qb.readProgress(data, function() end)
  loading = nil
  if not owners then ui.alert("Import", err); return end
  local pick = owners[1]
  if #owners > 1 then
    local opts = {}
    for i, o in ipairs(owners) do opts[i] = o.owner:sub(1, 8) .. "...  " .. #o.quests .. " quests done" end
    local i = ui.choose("Whose progress? (players and teams, by ID)", opts)
    if not i then return end
    pick = owners[i]
  end
  local new = qb.importDone(pick.quests)
  ui.alert("Import", #pick.quests .. " quests are done in game; " .. new .. " of them were new here. They're shared with your network too.")
end

local function findFile()
  for _, p in ipairs({ "/" .. FILE, "/downloads/" .. FILE, "/hollow/data/" .. FILE }) do
    if fs.exists(p) then return p end
  end
  for _, n in ipairs(fs.list("/")) do
    if n:lower():match("embersquesting.*%.dat$") then return "/" .. n end
  end
end

local function import()
  local p = findFile()
  if p then
    local f = fs.open(p, "rb")
    local data = f.readAll()
    f.close()
    importData(data)
    if ui.confirm("Import", "Delete " .. p .. " now that it's imported? (It's only a copy.)", "Delete") then fs.delete(p) end
    return
  end
  ui.alert("Import", "Copy your world's data/" .. FILE .. " to this computer: drag the file onto this screen while Quests is open, or put it in the computer's folder (world/computercraft/computer/" .. os.getComputerID() .. "/ on the server). Then press Import.")
end

local function act(id)
  if id == "import" then import()
  elseif id == "reload" then busy("Downloading the quest book..."); qb.loadIndex(true); loading = nil
  elseif id == "book" then
    local i = ui.choose("Quest book", { "Chevron Ten (Darkmoon Hollow)", "Another book (web address)" })
    if i == 1 then qb.setBook(qb.DEFAULT)
    elseif i == 2 then
      local u = ui.prompt("Quest book", "The web folder with the book's index.lua (made by HollowOS's tools/questbook.py):", qc.url)
      if not u or u == "" then return end
      qb.setBook(u)
    else return end
    busy("Downloading the quest book..."); qb.loadIndex(true); loading = nil
    view, sel, scroll = "chapters", 1, 0
  elseif id == "open" then
    local nPins = 0
    for _ in pairs((qc.pins or {})[qc.url] or {}) do nPins = nPins + 1 end
    local idx = sel - (nPins > 0 and 1 or 0)
    if nPins > 0 and sel == 1 then
      busy("Opening pinned quests...")
      special = { title = "Pinned quests", list = qb.pinned() }
      loading = nil
      view, sel, scroll = "quests", 1, 0
      return
    end
    special = nil
    local c = qb.index and qb.index.chapters[idx]
    if c then openChapter(c.id) end
  elseif id == "search" then
    local t = ui.prompt("Search quests", "Words in a quest's title or description, or an item (like iron or omnitrix):", "")
    if not t or t == "" then return end
    qb.loadAll(function(i, n) busy("Loading chapters " .. i .. "/" .. n .. "...") end)
    loading = nil
    special = { title = "\"" .. t .. "\"", list = qb.find(t) }
    view, sel, scroll = "quests", 1, 0
    if #special.list == 0 then hollow.notify("No quests mention " .. t, 3) end
  elseif id == "pin" and quest then
    qb.togglePin(quest)
    hollow.notify(qb.isPinned(quest) and "Pinned: you'll get a pop-up when it's ready" or "Unpinned", 3)
  elseif id == "back" then
    if view == "quest" then view = "quests" else view = "chapters"; sel = 1; scroll = 0; special = nil
      for i, c in ipairs(qb.index.chapters) do if c.id == chapterId then sel = i end end
    end
  elseif id == "hide" then qc.hideDone = not qc.hideDone or nil; hollow.saveConfig(); sel = 1; scroll = 0
  elseif id == "next" then
    local nx = qb.next(chapterId, 1)[1]
    if nx then quest = nx; view = "quest" else hollow.notify("Nothing else to do in this chapter right now", 3) end
  elseif id == "done" and quest then
    if qb.status(quest) == "locked" and not ui.confirm("Locked", "This quest's earlier quests aren't ticked yet. Mark it done anyway?", "Done") then return end
    qb.setDone(quest.chapter, quest.id, true)
    hollow.notify("Quest done: " .. quest.title, 3)
    view = "quests"
  elseif id == "undo" and quest then
    qb.setDone(quest.chapter, quest.id, false)
  end
end

busy("Downloading the quest book...")
qb.loadIndex()
loading = nil
draw()
local timer = os.startTimer(10)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_quests" or e == "term_resize" or e == "hollow_storage" then draw()
  elseif e == "file_transfer" then
    -- a file dragged onto the screen
    local ok, files = pcall(function() return a.getFiles() end)
    for _, f in ipairs(ok and files or {}) do
      local data = f.readAll()
      pcall(f.close)
      importData(data)
    end
    draw()
  elseif e == "timer" and a == timer then timer = os.startTimer(10); draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      for _, r in ipairs(rows) do
        if ui.hit(r, x, y) then
          if view == "chapters" then
            if sel == r.idx then act("open") else sel = r.idx end
          elseif view == "quests" then
            quest = r.q; view = "quest"
            if not special then chapterId = r.q.chapter end
          end
        end
      end
    end
    draw()
  elseif e == "mouse_scroll" then sel = sel + a; draw()
  elseif e == "key" then
    if a == keys.down then sel = sel + 1
    elseif a == keys.up then sel = math.max(1, sel - 1)
    elseif a == keys.enter then
      if view == "chapters" then act("open")
      elseif view == "quests" then
        local list = {}
        for _, q in ipairs(special and special.list or qb.chapters[chapterId].quests) do if not (qc.hideDone and qb.isDone(q.chapter, q.id)) then list[#list + 1] = q end end
        if list[sel] then quest = list[sel]; view = "quest" end
      end
    elseif a == keys.backspace then act("back") end
    draw()
  end
end
]] },
  { path = "hollow/apps/settings.lua", data = [[
-- HollowOS Settings
local ui, theme = hollow.ui, hollow.theme
local cfg = hollow.config
local rows = {}

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Settings")
  rows = {}
  local y = 3
  -- one blank line between rows when they fit, none when they don't
  local gap = (h >= 3 + 12 * 2 + 3) and 2 or 1
  local function item(id, label, value, valueCol)
    ui.fill(1, y, w, 1, theme.panel)
    local v = ui.trunc(value, math.max(4, math.floor(w / 3)))
    ui.text(2, y, ui.trunc(label, w - #v - 4), theme.text, theme.panel)
    ui.text(w - #v - 1, y, v, valueCol or theme.moon, theme.panel)
    rows[#rows + 1] = { id = id, x = 1, y = y, w = w, h = 1 }
    y = y + gap
  end
  local accentLabel = "Moonfire"
  for _, a in ipairs(theme.accents) do if a.id == theme.accentId then accentLabel = a.label end end
  item("accent", "Accent colour", accentLabel, theme.accent)
  local scLabel = "Darkmoon Hollow"
  for _, sc in ipairs(theme.schemes) do if sc.id == theme.schemeId then scLabel = sc.label end end
  item("scheme", "Colours", scLabel)
  local dfree, dn = dofile("/hollow/lib/disks.lua").totals()
  item("disk", "Disk space", math.floor(dfree / 1024) .. "K free" .. (dn > 0 and (" (" .. dn .. " disk" .. (dn == 1 and "" or "s") .. ")") or ""), fs.getFreeSpace("/") < 120000 and theme.warn or nil)
  local isPhone = cfg.layout == "phone" or (cfg.layout == nil and pocket ~= nil)
  item("layout", "Layout", cfg.layout == "classic" and "Classic" or (isPhone and "Phone" or "Windows"))
  item("label", "Computer name", os.getComputerLabel() or "(none)")
  item("user", "Username", cfg.user or "-")
  item("password", "Password", hollow.hasPassword() and "Change" or "Not set")
  item("login", "Ask for password at boot", (cfg.requireLogin and hollow.hasPassword()) and "On" or "Off")
  item("splash", "Boot splash", cfg.splash and "On" or "Off")
  item("autolock", "Auto-lock when idle", (cfg.autoLock and hollow.hasPassword()) and (cfg.autoLock .. " min") or "Off")
  item("sounds", "Alert sounds (speaker)", cfg.sounds == false and "Off" or "On")
  item("users", "Accounts", #hollow.accounts() .. " (manage)")
  item("backup", "Backup to disk", "Back up / Restore")
  local up = hollow.updater
  if up then
    local modes = { auto = "Automatic", ask = "Ask first", manual = "Only when I check" }
    item("upmode", "Updates", modes[cfg.update.mode] or "Automatic")
    local label, col = "Check now", theme.moon
    if up.ready then label, col = "Restart to finish", theme.ok
    elseif up.state == "available" then label, col = "Install " .. tostring(up.latest), theme.ok
    elseif up.state == "checking" then label = "Checking..."
    elseif up.state == "downloading" then
      label = "Downloading" .. (up.progress and (" " .. up.progress.done .. "/" .. up.progress.total) or "...")
    elseif up.state == "installing" then label = "Installing..." end
    item("update", (hollow.name or "HollowOS") .. " " .. hollow.version, label, col)
    if up.message and y <= h then
      for _, l in ipairs(ui.wrap(up.message, w - 2)) do
        if y > h then break end
        ui.text(2, y, l, up.state == "error" and theme.err or theme.dim, theme.bg)
        y = y + 1
      end
      y = y + 1
    end
  end
  if y <= h then
    ui.text(2, y, ui.trunc((hollow.name or "HollowOS") .. " " .. hollow.version .. " \7 Darkmoon Hollow", w - 2), theme.dim, theme.bg)
  end
end

local function changePassword()
  if hollow.hasPassword() then
    local cur = ui.prompt("Password", "Current password:", "", "\7")
    if not cur then return end
    if not hollow.checkPassword(cur) then ui.alert("Password", "That's not your current password."); return end
  end
  local pw = ui.prompt("Password", "New password (leave empty to remove it):", "", "\7")
  if not pw then return end
  if pw ~= "" then
    local again = ui.prompt("Password", "Type it again:", "", "\7")
    if again ~= pw then ui.alert("Password", "The passwords didn't match. Nothing changed."); return end
  end
  hollow.setPassword(pw)
  if pw ~= "" then cfg.requireLogin = true; hollow.saveConfig() end
  hollow.notify(pw == "" and "Password removed" or "Password changed")
end

-- Backups: /hollow/data (settings, password, waypoints, bookmarks, security, logs) <-> a floppy disk
local function findDisk()
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == "drive" and disk.hasData(name) then
      return disk.getMountPath(name), name
    end
  end
end

local function copyTree(from, to)
  if fs.exists(to) then fs.delete(to) end
  fs.copy(from, to)
end

local function backupMenu()
  local mount, drive = findDisk()
  if not mount then
    ui.alert("Backups", "Put a floppy disk in a disk drive next to this computer (or connected through a wired modem), then try again.")
    return
  end
  local dest = "/" .. mount .. "/hollow-backup"
  local has = fs.exists(dest .. "/data")
  local opts = { "Back up this computer to the disk" }
  if has then opts[2] = "Restore from the disk (replaces this computer's settings)" end
  local i = ui.choose("Backups", opts)
  if i == 1 then
    if not fs.exists("/hollow/data") then ui.alert("Backups", "Nothing to back up yet."); return end
    hollow.saveConfig()
    local need = 0
    local function size(p)
      if fs.isDir(p) then for _, f in ipairs(fs.list(p)) do size(fs.combine(p, f)) end else need = need + fs.getSize(p) end
    end
    size("/hollow/data")
    local free = fs.getFreeSpace("/" .. mount)
    if has then -- the old backup is replaced, so its space counts as free
      local old = need; need = 0; size(dest); free = free + need; need = old
    end
    if need > free then
      ui.alert("Backups", "The disk is too full. It needs about " .. math.ceil(need / 1024) .. " KB free.")
      return
    end
    local ok, err = pcall(copyTree, "/hollow/data", dest .. "/data")
    if not ok then ui.alert("Backups", "The backup failed: " .. tostring(err)); return end
    local f = fs.open(dest .. "/info", "w")
    f.write(textutils.serialize({
      from = os.getComputerLabel() or ("Computer #" .. os.getComputerID()),
      id = os.getComputerID(), version = hollow.version, day = os.day(),
    }))
    f.close()
    pcall(disk.setLabel, drive, "HollowOS backup")
    hollow.notify("Backed up to the disk")
  elseif i == 2 then
    local info = {}
    if fs.exists(dest .. "/info") then
      local f = fs.open(dest .. "/info", "r"); info = textutils.unserialize(f.readAll()) or {}; f.close()
    end
    local msg = "Restore the backup" .. (info.from and (" from " .. info.from) or "") ..
      (info.day and (" (day " .. info.day .. ")") or "") ..
      "? This computer's settings, password, waypoints and logs are replaced, then it restarts."
    if not ui.confirm("Restore", msg, "Restore") then return end
    if fs.exists("/hollow/data") then
      if fs.exists("/hollow/data.old") then fs.delete("/hollow/data.old") end
      fs.move("/hollow/data", "/hollow/data.old")
    end
    local ok, err = pcall(fs.copy, dest .. "/data", "/hollow/data")
    if not ok then
      if fs.exists("/hollow/data.old") then fs.move("/hollow/data.old", "/hollow/data") end
      ui.alert("Restore", "The restore failed: " .. tostring(err))
      return
    end
    if fs.exists("/hollow/data.old") then fs.delete("/hollow/data.old") end
    os.reboot()
  end
end

-- every file, biggest first (not /rom)
local function bigFiles()
  local out = {}
  local function walk(p)
    for _, n in ipairs(fs.list(p)) do
      local f = fs.combine(p, n)
      if f ~= "rom" and not f:match("^rom/") then
        if fs.isDir(f) then walk(f) else out[#out + 1] = { path = "/" .. f, size = fs.getSize(f) } end
      end
    end
  end
  walk("")
  table.sort(out, function(a, b) return a.size > b.size end)
  return out
end

-- files HollowOS can do without
local function spare(p)
  return not p:match("^/hollow/") or p:match("^/hollow/store/") or p == "/hollow/data/wallpaper.dat"
    or p:match("^/hollow/%.backup/") or p:match("^/hollow/%.update/")
end

-- move every picture on the computer to disks with room
local function movePictures(D)
  local moved, left = 0, 0
  for _, dir in ipairs({ "/images" }) do
    if fs.isDir(dir) then
      for _, n in ipairs(fs.list(dir)) do
        local p = fs.combine(dir, n)
        if not fs.isDir(p) then
          local size = fs.getSize(p)
          local best
          for _, d in ipairs(D.list()) do if d.free - size > 2048 and (not best or d.free > best.free) then best = d end end
          if best then
            local to = best.mount .. "/hollow/images"
            if not fs.exists(to) then fs.makeDir(to) end
            local dest, k = fs.combine(to, n), 2
            while fs.exists(dest) do dest = fs.combine(to, n:gsub("(%.%w+)$", "-" .. k .. "%1")); k = k + 1 end
            fs.move(p, dest)
            moved = moved + 1
          else left = left + 1 end
        end
      end
    end
  end
  return moved, left
end

local function diskSpace()
  local D = dofile("/hollow/lib/disks.lua")
  local free = fs.getFreeSpace("/")
  local used = 0
  for _, f in ipairs(bigFiles()) do if not f.path:match("^/disk") then used = used + f.size end end
  local drives = D.list()
  local tb, tc = dofile("/hollow/lib/trash.lua").size()
  local opts = { "Clean up: old update backup, leftovers" .. (tc > 0 and (" and the Recycle Bin (" .. math.floor(tb / 1024) .. "K)") or ""), "Biggest files" }
  if #drives > 0 then
    opts[#opts + 1] = "Move pictures to disks"
    for _, d in ipairs(drives) do
      opts[#opts + 1] = d.mount:sub(2) .. ": " .. math.floor(d.free / 1024) .. "K free" .. (d.label and ("  (" .. d.label .. ")") or "")
    end
  else
    opts[#opts + 1] = "Add disk drives for more room..."
  end
  local i = ui.choose("Computer: " .. math.floor(used / 1024) .. "K used, " .. math.floor(free / 1024) .. "K free", opts)
  if i == 3 and #drives == 0 then
    ui.alert("Disk drives", "Put a Disk Drive next to the computer (or on a wired modem) with a floppy disk in it. HollowOS then saves pictures, App Store apps, a picture wallpaper and update backups on disks whenever the computer is short of room, and keeps " .. math.floor(D.RESERVE / 1024) .. "K free on the computer for updates.")
  elseif i == 3 then
    local moved, left = movePictures(D)
    ui.alert("Move pictures", moved .. " moved to disks" .. (left > 0 and (", " .. left .. " didn't fit") or "") .. ". They still show in Images.")
  elseif i and i > 3 then
    local d = drives[i - 3]
    local nlabel = ui.prompt("Disk label", "A name for " .. d.mount:sub(2) .. " (shown in Files and here):", d.label or "")
    if nlabel then pcall(disk.setLabel, d.name, nlabel ~= "" and nlabel or nil) end
  elseif i == 1 then
    local before = fs.getFreeSpace("/")
    for _, p in ipairs({ "/hollow/.backup", "/hollow/.update", cfg.updateBackup }) do if p and fs.exists(p) then fs.delete(p) end end
    dofile("/hollow/lib/trash.lua").empty()
    ui.alert("Clean up", "Freed " .. math.floor((fs.getFreeSpace("/") - before) / 1024) .. "K on the computer.")
  elseif i == 2 then
    while true do
      local list = bigFiles()
      local opts, files = {}, {}
      for k = 1, math.min(12, #list) do
        local f = list[k]
        opts[#opts + 1] = math.ceil(f.size / 1024) .. "K  " .. f.path .. (spare(f.path) and "" or "  (HollowOS)")
        files[#files + 1] = f
      end
      local j = ui.choose("Biggest files (pick one to delete it)", opts)
      if not j then break end
      local f = files[j]
      if not spare(f.path) then ui.alert("Disk space", f.path .. " is part of HollowOS, so it stays.")
      elseif ui.confirm("Delete", "Delete " .. f.path .. "? It can't be brought back.", "Delete", true) then
        fs.delete(f.path)
        if f.path == "/hollow/data/wallpaper.dat" then cfg.wallpaper = nil; hollow.saveConfig(); os.queueEvent("hollow_wallpaper") end
      end
    end
  end
end

local function act(id)
  if id == "disk" then diskSpace()
  elseif id == "scheme" then
    local opts = {}
    for i, sc in ipairs(theme.schemes) do opts[i] = sc.label end
    local i = ui.choose("Colours", opts)
    if i then hollow.setScheme(theme.schemes[i].id) end
  elseif id == "layout" then
    local i = ui.choose("Layout", { "Windows: taskbar and Start menu at the bottom", "Classic: Hollow bar at the top",
      "Phone: status bar, home screen and back/home/recent buttons" })
    if i then
      cfg.layout = ({ "windows", "classic", "phone" })[i]
      hollow.saveConfig()
      os.queueEvent("hollow_layout")
    end
  elseif id == "accent" then
    local opts = {}
    for i, a in ipairs(theme.accents) do opts[i] = a.label end
    local i = ui.choose("Accent colour", opts)
    if i then hollow.setAccent(theme.accents[i].id) end
  elseif id == "label" then
    local v = ui.prompt("Computer name", "Shown on the login screen and in the world:", os.getComputerLabel() or "")
    if v then os.setComputerLabel(v ~= "" and v or nil) end
  elseif id == "user" then
    local v = ui.prompt("Username", nil, cfg.user or "")
    if v and v ~= "" then cfg.user = v; hollow.saveConfig() end
  elseif id == "password" then
    changePassword()
  elseif id == "login" then
    if not hollow.hasPassword() then
      ui.alert("No password", "Set a password first.")
    else
      cfg.requireLogin = not cfg.requireLogin
      hollow.saveConfig()
    end
  elseif id == "upmode" then
    local i = ui.choose("Updates from GitHub", { "Automatic (install by itself)", "Ask first", "Only when I check" })
    if i then hollow.updater.setMode(({ "auto", "ask", "manual" })[i]) end
  elseif id == "update" then
    local up = hollow.updater
    if up.ready then
      if ui.confirm("Restart", "Close all apps and restart to finish the update?", "Restart") then os.reboot() end
    elseif up.state == "available" then os.queueEvent("hollow_update_install")
    elseif up.state ~= "checking" and up.state ~= "downloading" and up.state ~= "installing" then
      os.queueEvent("hollow_update_check", "install")
    end
  elseif id == "users" then
    if not hollow.hasPassword() then
      ui.alert("Accounts", "Set your own password first. Other accounts sign in on the lock screen, so it has to be on.")
      return
    end
    local ROLE_HELP = { admin = "Admin: everything", user = "User: all apps except Settings, Terminal, Lua, Automate, Monitors, Devices, Redstone", guest = "Guest: Map, Chat, Notes, Browser, Calc, Timers, Alerts, Changes" }
    while true do
      local list = hollow.accounts()
      local opts = { "+ Add an account" }
      for i = 2, #list do opts[#opts + 1] = list[i].name .. "  (" .. list[i].role .. ")" end
      local i = ui.choose("Accounts (you: " .. (cfg.user or "owner") .. ", admin)", opts)
      if not i then break end
      if i == 1 then
        local name = ui.prompt("New account", "Name:", "")
        if name and name ~= "" then
          local taken = false
          for _, a in ipairs(list) do if a.name:lower() == name:lower() then taken = true end end
          if taken then ui.alert("New account", "There's already an account called " .. name .. ".")
          else
            local r = ui.choose("What can " .. name .. " do?", { ROLE_HELP.guest, ROLE_HELP.user, ROLE_HELP.admin })
            if r then
              local pw = ui.prompt("Password for " .. name, "Leave empty for no password (fine for guests).", "", "*")
              if pw ~= nil then hollow.addUser(name, pw, ({ "guest", "user", "admin" })[r]) end
            end
          end
        end
      else
        local acc = list[i]
        local a = ui.choose(acc.name, { "Change what they can do", "Change password", "Remove the account" })
        if a == 1 then
          local r = ui.choose("What can " .. acc.name .. " do?", { ROLE_HELP.guest, ROLE_HELP.user, ROLE_HELP.admin })
          if r then hollow.setUserRole(acc.name, ({ "guest", "user", "admin" })[r]) end
        elseif a == 2 then
          local pw = ui.prompt("Password for " .. acc.name, "New password (empty for none):", "", "*")
          if pw ~= nil then hollow.setUserPassword(acc.name, pw) end
        elseif a == 3 and ui.confirm("Remove", "Remove the account " .. acc.name .. "?", "Remove", true) then
          hollow.removeUser(acc.name)
        end
      end
      draw()
    end
  elseif id == "autolock" then
    if not hollow.hasPassword() then ui.alert("Auto-lock", "Set a password first, so the lock screen keeps people out."); return end
    local opts = { "Off", "2 minutes", "5 minutes", "10 minutes", "30 minutes" }
    local vals = { nil, 2, 5, 10, 30 }
    local i = ui.choose("Lock after nobody uses it for...", opts)
    if i then cfg.autoLock = vals[i]; hollow.saveConfig() end
  elseif id == "sounds" then
    cfg.sounds = cfg.sounds == false
    hollow.saveConfig()
    if cfg.sounds ~= false and hollow.sounds then hollow.sounds.test() end
  elseif id == "backup" then
    backupMenu()
  elseif id == "splash" then
    cfg.splash = not cfg.splash
    hollow.saveConfig()
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    for _, r in ipairs(rows) do
      if ui.hit(r, x, y) then act(r.id); break end
    end
    draw()
  elseif e == "term_resize" or e == "hollow_update" then draw()
  end
end
]] },
  { path = "hollow/apps/store.lua", data = [[
-- HollowOS App Store: extra apps from the Darkmoon Hollow repo, installed into /hollow/store.
-- Each download is checked against the index's SHA-256 before it's kept.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local REPO = "Darkmoon-Hollow-Development/HollowOS"
local BRANCH = "main"
cfg.storeApps = cfg.storeApps or {}

local index, err = nil, nil
local sel, scroll = 1, 0
local rows, btns = {}, {}

local function raw(path) return "https://raw.githubusercontent.com/" .. REPO .. "/" .. BRANCH .. "/" .. path end

local function get(url)
  if not http then return nil, "HTTP is turned off in this server's CC: Tweaked config" end
  local ok, res, e = pcall(http.get, { url = url, binary = true })
  if not ok or not res then return nil, tostring(e or res or "no answer") end
  local body = res.readAll()
  res.close()
  return body
end

local function installed(id)
  for i, a in ipairs(cfg.storeApps) do if a.id == id then return i, a end end
end

local function load()
  index, err = nil, nil
  local body, e = get(raw("store/index.lua"))
  if not body then err = "Couldn't reach the store: " .. tostring(e); return end
  local t = textutils.unserialize(body:gsub("^%-%-[^\n]*\n", ""))
  if type(t) ~= "table" then err = "The store's index is broken"; return end
  index = t
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("App Store", index and (#index .. " apps") or "")
  rows = {}
  if not index then
    local lines = ui.wrap(err or "Loading...", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, err and theme.err or theme.dim, theme.bg) end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "reload", label = "Try again" } }, w)
    return
  end
  local per = math.floor((h - 3) / 3)
  sel = math.max(1, math.min(sel, #index))
  if sel <= scroll then scroll = sel - 1 elseif sel > scroll + per then scroll = sel - per end
  for i = 1, per do
    local a = index[i + scroll]
    if not a then break end
    local y = 3 + (i - 1) * 3
    local on = sel == i + scroll
    local bg = on and theme.panel or theme.bg
    ui.fill(1, y, w, 2, bg)
    local abg, afg = colors[a.bg] or colors.gray, colors[a.fg] or colors.white
    ui.fill(2, y, 4, 2, abg)
    ui.text(3, y, tostring(a.icon):sub(1, 2), afg, abg)
    ui.text(7, y, ui.trunc(a.name, w - 20), theme.text, bg)
    local state = installed(a.id) and "installed" or ""
    ui.text(w - #state, y, state, theme.ok, bg)
    ui.text(7, y + 1, ui.trunc(a.desc or "", w - 8), theme.dim, bg)
    rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 2 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local a = index[sel]
  local items = {}
  if a then
    if installed(a.id) then
      items[#items + 1] = { id = "open", label = "Open" }
      items[#items + 1] = { id = "update", label = "Update", bg = theme.bar, fg = theme.text }
      items[#items + 1] = { id = "remove", label = "Remove", bg = theme.bar, fg = theme.err }
    else
      items[#items + 1] = { id = "install", label = "Install" }
    end
  end
  items[#items + 1] = { id = "reload", label = "Refresh", bg = theme.bar, fg = theme.text }
  btns = ui.buttonRow(2, h, items, w)
end

local function install(a)
  local body, e = get(raw(a.path))
  if not body then ui.alert("App Store", "Download failed: " .. tostring(e)); return end
  if hollow.sha256(body) ~= a.sha256 then ui.alert("App Store", "The download didn't match the store's checksum, so it wasn't installed."); return end
  local old = select(2, installed(a.id))
  if old and old.path and fs.exists(old.path) then fs.delete(old.path) end
  local dir = dofile("/hollow/lib/disks.lua").place("store", #body)
  if not dir then ui.alert("App Store", "There's no room for " .. a.name .. " on the computer or a disk. Settings > Disk space can free some."); return end
  local path = dir .. "/" .. a.id .. ".lua"
  local f = fs.open(path, "wb")
  f.write(body)
  f.close()
  local i = installed(a.id)
  local entry = { id = a.id, name = a.name, icon = a.icon, bg = a.bg, fg = a.fg, sha256 = a.sha256, path = path }
  if i then cfg.storeApps[i] = entry else cfg.storeApps[#cfg.storeApps + 1] = entry end
  hollow.saveConfig()
  hollow.registerApps()
  hollow.notify(a.name .. " installed" .. (path:match("^/disk") and (" on " .. path:match("^/(disk%d*)")) or "") .. ": it's on the desktop and in Start", 4)
end

local function act(id)
  local a = index and index[sel]
  if id == "reload" then index = nil; err = nil; draw(); load()
  elseif id == "install" and a then install(a)
  elseif id == "update" and a then install(a)
  elseif id == "open" and a then hollow.open("store_" .. a.id)
  elseif id == "remove" and a then
    if ui.confirm("Remove", "Remove " .. a.name .. "?", "Remove", true) then
      local i = installed(a.id)
      if i then table.remove(cfg.storeApps, i) end
      local _, e = installed(a.id)
      local p = (e and e.path) or ("/hollow/store/" .. a.id .. ".lua")
      if fs.exists(p) then fs.delete(p) end
      hollow.saveConfig()
      hollow.registerApps()
    end
  end
end

draw()
load()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      for _, r in ipairs(rows) do
        if ui.hit(r, x, y) then
          if sel == r.idx then act(installed(index[sel].id) and "open" or "install") else sel = r.idx end
        end
      end
    end
    draw()
  elseif e == "mouse_scroll" then sel = sel + a; draw()
  elseif e == "key" then
    if a == keys.down then sel = sel + 1 elseif a == keys.up then sel = sel - 1
    elseif a == keys.enter and index and index[sel] then act(installed(index[sel].id) and "open" or "install") end
    draw()
  end
end
]] },
  { path = "hollow/apps/terminal.lua", data = [[
-- HollowOS Terminal: a CraftOS shell inside a HollowOS tab. Type 'exit' to close.
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
term.setTextColor(hollow.theme.accent)
print((hollow.name or "HollowOS") .. " " .. hollow.version .. " terminal")
term.setTextColor(hollow.theme.dim)
print("Type 'exit' to close this tab.")
term.setTextColor(colors.white)
-- Passing our shell as the parent stops the new shell re-running /startup.
os.run({ shell = shell }, "/rom/programs/shell.lua")
]] },
  { path = "hollow/apps/timers.lua", data = [[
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
]] },
  { path = "hollow/apps/todo.lua", data = [[
-- HollowOS To-do: a checklist for the base (things to build, find or fix). Kept in backups.
local ui, theme = hollow.ui, hollow.theme
local FILE = "/hollow/data/todo"
local list = {}   -- { text, done, by }
local scroll, rows, btns = 0, {}, {}
local hideDone = false

local function load()
  if fs.exists(FILE) then
    local f = fs.open(FILE, "r"); list = textutils.unserialize(f.readAll()) or {}; f.close()
  end
end
local function save()
  local f = fs.open(FILE, "w"); f.write(textutils.serialize(list)); f.close()
end

local function shown()
  local out = {}
  for i, t in ipairs(list) do if not (hideDone and t.done) then out[#out + 1] = i end end
  return out
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local left = 0
  for _, t in ipairs(list) do if not t.done then left = left + 1 end end
  ui.header("To-do", left .. " to do, " .. (#list - left) .. " done")
  rows = {}
  local idx = shown()
  local top, per = 3, h - 4
  scroll = math.max(0, math.min(scroll, math.max(0, #idx - per)))
  if #list == 0 then
    ui.text(2, top, "Nothing to do. Press Add (or just start typing).", theme.dim, theme.bg)
  end
  for r = 1, per do
    local i = idx[r + scroll]
    if not i then break end
    local t = list[i]
    local y = top + r - 1
    ui.text(2, y, t.done and "[x]" or "[ ]", t.done and theme.ok or theme.moon, theme.bg)
    local by = t.by and ("  " .. t.by) or ""
    ui.text(6, y, ui.trunc(t.text, w - 7 - #by), t.done and theme.dim or theme.text, theme.bg)
    if #by > 0 then ui.text(w - #by, y, by, theme.dim, theme.bg) end
    rows[#rows + 1] = { i = i, box = { x = 1, y = y, w = 5, h = 1 }, line = { x = 6, y = y, w = w - 6, h = 1 } }
  end
  ui.text(2, h - 1, "Click [ ] to tick, the text to edit or delete.", theme.dim, theme.bg)
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, {
    { id = "add", label = "Add" },
    { id = "hide", label = hideDone and "Show done" or "Hide done", bg = theme.bar, fg = theme.text },
    { id = "clear", label = "Clear done", bg = theme.bar, fg = theme.err },
  }, w)
end

local function add(start)
  local t = ui.prompt("To-do", "What needs doing?", start or "")
  if t and t ~= "" then
    list[#list + 1] = { text = t, done = false, by = hollow.user and hollow.user() or nil }
    save()
  end
end

load()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "add" then add()
    elseif id == "hide" then hideDone = not hideDone
    elseif id == "clear" then
      for i = #list, 1, -1 do if list[i].done then table.remove(list, i) end end
      save()
    else
      for _, r in ipairs(rows) do
        if ui.hit(r.box, x, y) then list[r.i].done = not list[r.i].done; save()
        elseif ui.hit(r.line, x, y) then
          local c = ui.choose(list[r.i].text, { "Edit", "Delete" })
          if c == 1 then
            local t = ui.prompt("Edit", nil, list[r.i].text)
            if t and t ~= "" then list[r.i].text = t; save() end
          elseif c == 2 then table.remove(list, r.i); save() end
        end
      end
    end
    draw()
  elseif e == "char" then add(a); draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/apps/trash.lua", data = [[
-- HollowOS Recycle Bin: put deleted files back, or delete them for good.
local ui, theme = hollow.ui, hollow.theme
local trash = dofile("/hollow/lib/trash.lua")
local list, sel, scroll = {}, nil, 0
local rows, btns = {}, {}

local function sizeText(n)
  if n >= 1024 then return math.floor(n / 1024 + 0.5) .. "K" end
  return n .. " B"
end

local function draw()
  local w, h = term.getSize()
  list = trash.list()
  local total = 0
  for _, e in ipairs(list) do total = total + (e.size or 0) end
  ui.clear(theme.bg)
  ui.header("Recycle Bin", #list == 0 and "empty" or (#list .. " item" .. (#list == 1 and "" or "s") .. ", " .. sizeText(total)))
  rows = {}
  if #list == 0 then
    for i, l in ipairs(ui.wrap("Nothing here. Files you delete in Files or Images come here first, so you can put them back. When the computer runs short of room, the oldest ones are emptied.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
  end
  local per = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local e = list[i + scroll]
    if not e then break end
    local y = 2 + i
    local on = sel == i + scroll
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local right = sizeText(e.size or 0) .. "  " .. (e.time or "")
    ui.text(2, y, e.dir and "\16" or " ", theme.moon, bg)
    ui.text(4, y, ui.trunc(e.from, w - #right - 6), on and theme.onAccent or theme.text, bg)
    ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
    rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  if sel and list[sel] then
    items[#items + 1] = { id = "restore", label = "Put back" }
    items[#items + 1] = { id = "remove", label = "Delete for good", bg = theme.bar, fg = theme.err }
  end
  if #list > 0 then items[#items + 1] = { id = "empty", label = "Empty the bin", bg = theme.bar, fg = theme.err } end
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  local e = sel and list[sel]
  if id == "restore" and e then
    local ok, where = trash.restore(e)
    if ok then hollow.notify("Put back: " .. where, 3) else ui.alert("Recycle Bin", where) end
    sel = nil
  elseif id == "remove" and e then
    if ui.confirm("Delete for good", "Delete " .. e.name .. "? It can't be brought back.", "Delete", true) then trash.remove(e); sel = nil end
  elseif id == "empty" then
    if ui.confirm("Empty the bin", "Delete everything in the Recycle Bin for good?", "Empty", true) then trash.empty(); sel = nil end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_trash" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit = nil
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then hit = r.idx end end
      sel = (hit and hit ~= sel) and hit or nil
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
]] },
  { path = "hollow/apps/turtles.lua", data = [[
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
]] },
  { path = "hollow/apps/whatsnew.lua", data = [[
-- HollowOS What's New: the changelog, one release at a time.
local ui, theme = hollow.ui, hollow.theme
local ok, log = pcall(dofile, "/hollow/lib/changelog.lua")
if not ok or type(log) ~= "table" then log = {} end

local idx, scroll = 1, 0
for i, r in ipairs(log) do if r.version == hollow.version then idx = i end end
local btns, lines = {}, {}

-- the release as coloured lines, wrapped to the screen
local function build(w)
  lines = {}
  local r = log[idx]
  if not r then return end
  local function add(text, fg, indent)
    for _, l in ipairs(ui.wrap(text, w - 2 - (indent or 0))) do
      lines[#lines + 1] = { text = string.rep(" ", indent or 0) .. l, fg = fg }
    end
  end
  lines[#lines + 1] = { text = (hollow.name or "HollowOS") .. " " .. r.version .. (r.version == hollow.version and "  (this version)" or ""), fg = theme.moon }
  lines[#lines + 1] = { text = "" }
  lines[#lines + 1] = { text = "Summary", fg = theme.text }
  add(r.summary or "", theme.dim, 2)
  local function section(name, list, colour)
    lines[#lines + 1] = { text = "" }
    lines[#lines + 1] = { text = name, fg = colour }
    if not list or #list == 0 then add("- Nothing.", theme.dim, 2); return end
    for _, item in ipairs(list) do
      add("\7 " .. item[1], theme.text, 2)
      add(item[2] or "", theme.dim, 6)
    end
  end
  section("Added", r.added, theme.ok)
  section("Changed", r.changed, colors.yellow)
  section("Removed", r.removed, theme.err)
end

local function draw()
  local w, h = term.getSize()
  build(w)
  ui.clear(theme.bg)
  ui.header("What's New", #log > 0 and (idx .. " of " .. #log) or "")
  local rows = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #lines - rows)))
  for i = 1, rows do
    local l = lines[i + scroll]
    if not l then break end
    ui.text(2, 1 + i, l.text, l.fg or theme.text, theme.bg)
  end
  if #log == 0 then ui.text(2, 3, "No changelog found.", theme.err, theme.bg) end
  if #lines > rows then
    local s = (scroll + rows < #lines) and "\31 more" or ""
    ui.text(w - #s, h - 1, s, theme.dim, theme.bg)
  end
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, {
    { id = "newer", label = "\17 Newer", bg = idx > 1 and theme.accent or theme.bar, fg = idx > 1 and theme.onAccent or theme.dim },
    { id = "older", label = "Older \16", bg = idx < #log and theme.accent or theme.bar, fg = idx < #log and theme.onAccent or theme.dim },
  }, w)
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "newer" and idx > 1 then idx, scroll = idx - 1, 0
    elseif id == "older" and idx < #log then idx, scroll = idx + 1, 0 end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "key" then
    if a == keys.down then scroll = scroll + 1
    elseif a == keys.up then scroll = math.max(0, scroll - 1)
    elseif a == keys.left and idx > 1 then idx, scroll = idx - 1, 0
    elseif a == keys.right and idx < #log then idx, scroll = idx + 1, 0 end
    draw()
  elseif e == "term_resize" then draw()
  end
end
]] },
  { path = "hollow/lib/camimg.lua", data = [=[
-- HollowOS: draws a camera's picture. A frame from a Hollow Cameras camera is a list of rows of
-- blit colour characters ("0"-"f"), one character per pixel.
--
-- Normal: one pixel per character cell. Sharp: the frame is asked for at 2x the width and 3x the
-- height, and each 2x3 block of pixels becomes one of ComputerCraft's block-drawing characters
-- (128-159) in its two most common colours, so the picture has six times the detail.
local M = {}

-- ComputerCraft's default colours, for picking the nearer of two colours
local RGB = {
  ["0"] = { 240, 240, 240 }, ["1"] = { 242, 178, 51 }, ["2"] = { 229, 127, 216 }, ["3"] = { 153, 178, 242 },
  ["4"] = { 222, 222, 108 }, ["5"] = { 127, 204, 25 }, ["6"] = { 242, 178, 204 }, ["7"] = { 76, 76, 76 },
  ["8"] = { 153, 153, 153 }, ["9"] = { 76, 153, 178 }, ["a"] = { 178, 102, 229 }, ["b"] = { 51, 102, 204 },
  ["c"] = { 127, 102, 76 }, ["d"] = { 87, 166, 78 }, ["e"] = { 204, 76, 76 }, ["f"] = { 17, 17, 17 },
}
M.RGB = RGB
local BIT = { 1, 2, 4, 8, 16 }

local function dist(a, b)
  local p, q = RGB[a] or RGB.f, RGB[b] or RGB.f
  return (p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2
end

local function px(row, i)
  local c = row and row:sub(i, i) or ""
  if c == "" or not RGB[c] then return "f" end
  return c
end

-- Can a w x h area be drawn sharp? (the camera gives at most 164 x 81 pixels)
function M.canSharp(w, h, maxW, maxH) return w * 2 <= (maxW or 164) and h * 3 <= (maxH or 81) end

-- The size to ask the camera for, to fill w x h cells
function M.request(w, h, sharp)
  if sharp and M.canSharp(w, h) then return w * 2, h * 3, true end
  return math.min(w, 164), math.min(h, 81), false
end

-- Turns a frame into w x h lines of { text, fg, bg } for term.blit
function M.lines(rows, w, h, sharp)
  local out = {}
  rows = rows or {}
  if not sharp then
    for y = 1, h do
      local r = rows[y] or ""
      local c = {}
      for x = 1, w do c[x] = px(r, x) end
      local s = table.concat(c)
      out[y] = { string.rep(" ", w), s, s }
    end
    return out
  end
  for cy = 1, h do
    local r1, r2, r3 = rows[cy * 3 - 2], rows[cy * 3 - 1], rows[cy * 3]
    local t, f, b = {}, {}, {}
    for cx = 1, w do
      local i = cx * 2 - 1
      local p = { px(r1, i), px(r1, i + 1), px(r2, i), px(r2, i + 1), px(r3, i), px(r3, i + 1) }
      local count = {}
      for k = 1, 6 do count[p[k]] = (count[p[k]] or 0) + 1 end
      -- the two most common colours (ties go to the earlier pixel, so it's stable)
      local c1, c2, n1, n2 = nil, nil, 0, 0
      for k = 1, 6 do
        local c = p[k]
        local n = count[c]
        if c ~= c1 and c ~= c2 then
          if n > n1 then c2, n2 = c1, n1; c1, n1 = c, n
          elseif n > n2 then c2, n2 = c, n end
        end
      end
      if not c2 then
        t[cx], f[cx], b[cx] = " ", c1, c1
      else
        local q = {}
        for k = 1, 6 do
          local c = p[k]
          if c ~= c1 and c ~= c2 then c = dist(c, c1) <= dist(c, c2) and c1 or c2 end
          q[k] = c
        end
        -- the bottom-right pixel is always the background colour of these characters
        local bgc = q[6]
        local fgc = bgc == c1 and c2 or c1
        local bits = 0
        for k = 1, 5 do if q[k] == fgc then bits = bits + BIT[k] end end
        t[cx], f[cx], b[cx] = string.char(128 + bits), fgc, bgc
      end
    end
    out[cy] = { table.concat(t), table.concat(f), table.concat(b) }
  end
  return out
end

-- Draws a frame at x, y in a w x h area of the current terminal
function M.draw(x, y, w, h, rows, sharp)
  if w < 1 or h < 1 then return end
  for i, l in ipairs(M.lines(rows, w, h, sharp)) do
    term.setCursorPos(x, y + i - 1)
    term.blit(l[1], l[2], l[3])
  end
end

-- A .bimg picture of a frame (for Images), in the camera's real colours
function M.bimg(rows, w, h, sharp, title)
  local frame = {}
  for i, l in ipairs(M.lines(rows, w, h, sharp)) do frame[i] = l end
  local pal = {}
  local keys = "0123456789abcdef"
  for i = 0, 15 do
    local c = RGB[keys:sub(i + 1, i + 1)]
    pal[i] = { c[1] / 255, c[2] / 255, c[3] / 255 }
  end
  frame.palette = pal
  return textutils.serialize({ frame, version = "1.0.0", title = title or "Camera snapshot", creator = "HollowOS" }, { compact = true })
end

return M
]=] },
  { path = "hollow/lib/changelog.lua", data = [[
-- HollowOS Pocket changelog, newest first.
return {
  {
    version = "1.16.0",
    summary = "Base announcements over speakers, monitors, chat and the network.",
    added = {
      { "Announce", "A new app for base announcements: type one, or pick a ready-made one (offworld activation, SG team to the gate room, all clear...). It plays a PA chime on every speaker, puts a banner across every monitor board, posts it in Minecraft chat and sends it to your other HollowOS computers. Where chooses where they go." },
      { "Automatic announcements", "An incoming wormhole (\"Unscheduled offworld activation\"), a lockdown and its all clear, a meltdown warning and a colony raid are announced by themselves. Automatic turns each one on or off." },
      { "From your pocket", "Make an announcement from anywhere: it plays and shows at the base. Announcements from the base pop up on your pocket." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.15.0",
    summary = "Camera Screens: show a camera's real in-game picture, not pixels, on the Hollow Cameras mod's screen blocks, and choose what each screen shows from your pocket.",
    added = {
      { "Camera Screens", "Screens lists every Camera Screen from the Hollow Cameras mod (here and on your other computers) and picks which camera each one shows, or turns it off. The screen draws the camera's real in-game view." },
      { "Show on a screen", "Watching a camera, Screen puts it on a Camera Screen (the last button on the bar)." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.14.0",
    summary = "Security cameras: watch, turn and zoom the cameras from the Hollow Cameras mod, get an alert when someone walks into view, and save snapshots.",
    added = {
      { "Cameras app", "Watch security cameras from the Hollow Cameras mod. Every camera shows in a grid; tap one to watch it big. Tap the edges of the picture (or use the arrow keys) to turn it, scroll or use + and - to zoom, and Name renames it." },
      { "Sharp pictures", "Pictures use ComputerCraft's block characters for six times the detail. Sharp switches to Fast (one dot per character) for slow servers." },
      { "Who", "Lists everyone and everything the camera can see, nearest first: players, hostile mobs, animals and items." },
      { "Snap", "Saves what the camera sees as a picture in Images." },
      { "Motion alerts", "A player walking into view pops up an alert and goes in the Security log. Mobs only go in the camera log, like the radar. Alerts sets what alerts, and can lock the base down when a stranger is seen." },
      { "Motion log", "Log shows everyone the cameras have seen, with the time, camera and distance." },
      { "Watch your base", "Your pocket shows the cameras on your base computers when they have the same share code (Network), and camera alerts reach it." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.13.0",
    summary = "The Map can show everything you've explored: import your Xaero's World Map or JourneyMap map and the land fills in like your minimap.",
    added = {
      { "Import your minimap", "Land > Import a map file reads a .hmap file made from Xaero's World Map (tools/xaero.py) or JourneyMap (tools/journeymap.py) on your PC. Drag it onto the pocket's screen while the Map is open, or put it in the pocket's folder. Water, grass, autumn trees, sand, stone, roads and buildings show in colour under the players and waypoints, as far as you've explored." },
      { "Land menu", "The Land button now opens a menu: turn the land on or off, import a map, remove the imported map, or forget scanned chunks." },
    },
    changed = {
      { "Map zoom", "The Map starts zoomed in when it has land to show, and Me zooms in on you, so the ground is easy to read on the small screen." },
      { "Land status", "When there's no land, the bottom line says why: no position set, a scanner problem, or nothing scanned or imported yet." },
      { "Maple leaves", "Maple leaves are red on the Map, like they are in game." },
      { "Map buttons", "On the pocket the Map's Land button was cut off the toolbar. It fits now, and turning names on and off moved into the Land menu." },
    },
    removed = {},
  },
  {
    version = "1.12.0",
    summary = "The Map shows the land from above, like a minimap, and HollowOS Pocket now looks and works like a phone.",
    added = {
      { "Map terrain", "When your HollowOS computers have an Advanced Peripherals Geo Scanner, the pocket's Map fills in the ground around it: grass, water, sand, trees, stone, snow and buildings, in colour, under the players and waypoints. It scans every 20 seconds and keeps up to 400 chunks." },
      { "Shared terrain", "Every HollowOS computer shares what it has scanned over rednet, so maps on other computers and pockets show it too. A turtle with a scanner and GPS maps the ground as it travels." },
      { "Land button", "The Map's Land button turns the terrain on and off. The Map monitor board shows it too." },
      { "Phone layout", "Pocket computers now look and work like a phone (it's the new default; Settings > Layout switches back): a status bar on top (tap it for the notification shade with quick settings and the latest alerts), a home screen with a search bar, pages of app icons and a dock, and back, home and recent-apps buttons at the bottom. Back closes the app you're in." },
    },
    changed = {
      { "Pop-ups on phones", "In the Phone layout, pop-ups come down from the top as a banner." },
    },
    removed = {},
  },
  {
    version = "1.11.0",
    summary = "Start searches everything, a new Calendar app with reminders, a richer lock screen, and two more games in the App Store.",
    added = {
      { "Search everything", "Typing in Start now finds settings, your files and folders (on the computer and disks) and quests, as well as apps. Files open in the right app: text in the Editor, pictures in Images, anything else in Files." },
      { "Calendar", "Plan events on Minecraft days and times, once, daily or weekly. A pop-up and chime tell you when one starts, and optionally an hour or 3 (game time) before. The next two weeks show at the top; tap a day to see just that day." },
      { "App Store games", "2048 and Minesweeper." },
      { "Lock screen", "The lock screen shows the time and day above the card, and new messages and ready quests along the bottom." },
    },
    changed = {
      { "Start search", "Enter opens the first result of any kind, and an empty search says \"Nothing matches\"." },
    },
    removed = {},
  },
  {
    version = "1.10.1",
    summary = "The Widgets button shows on pocket-sized screens too.",
    added = {},
    changed = {
      { "Widgets on small screens", "The Widgets button (a sun next to Start) now fits on pocket computers and small monitors." },
    },
    removed = {},
  },
  {
    version = "1.10.0",
    summary = "A Widgets panel, a Recycle Bin, and screenshots.",
    added = {
      { "Widgets", "A Widgets button next to Start opens a panel of live cards: power, storage, quests, the Stargate, security, the colony, radar, the next timer, the network, new messages, alerts and disk space. Click one to open its app. Only what's connected shows." },
      { "Recycle Bin", "Files deleted in Files or Images go to the Recycle Bin first (on the same drive, so it takes no extra room) and can be put back where they were. Empty it, or delete things for good, from the Recycle Bin app." },
      { "Room for updates", "When the computer runs short of room (an update, a picture, an App Store app), the Recycle Bin is emptied oldest-first before anything else. Settings > Disk space > Clean up empties it too." },
      { "Screenshots", "Press F2, or Screenshot in the quick panel, to save the whole screen as a .bimg picture in Images (on a disk if the computer's short of room)." },
    },
    changed = {
      { "Deleting files", "Files and Images ask to move things to the Recycle Bin instead of deleting them for good." },
    },
    removed = {},
  },
  {
    version = "1.9.1",
    summary = "Behind-the-scenes changes to match HollowOS 1.31.0 (disk drives as storage on computers).",
    added = {},
    changed = {
      { "Shared code", "Images, the App Store and Settings > Disk space share code with the main edition. A pocket can't have disk drives attached, so on a pocket everything still saves to the pocket itself." },
    },
    removed = {},
  },
  {
    version = "1.9.0",
    summary = "Quests gets pins, search, and Settings shows your disk space with a clean-up.",
    added = {
      { "Pinned quests", "Pin a quest from its page. Pinned quests get their own list at the top of Quests, with a * next to them everywhere." },
      { "Search", "Quests > Search finds quests by words in their title or description, or by an item they need (like iron or omnitrix), across every chapter." },
      { "Disk space", "Settings > Disk space shows how much room is left (in orange when it's low), clears an old update backup and leftovers, and lists the biggest files so you can delete pictures, programs and store apps you don't need. HollowOS's own files are kept." },
    },
    changed = {
      { "Quest pages", "\"Needs\" names the earlier quests even when they're in another chapter." },
    },
    removed = {},
  },
  {
    version = "1.8.2",
    summary = "The Base overview board (in Base) shows your quests.",
    added = {
      { "Quests tile", "Base overview gets a QUESTS tile once you've used Quests on that computer: quests done out of the whole book, and the chapter you're on. It turns yellow when quests in that chapter are ready to hand in (storage has everything). Tap it to open the Quests board." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.8.1",
    summary = "Quests can import the progress you already have in game.",
    added = {
      { "Import", "Quests > Import reads a copy of your world's data/embersquesting_progress.dat and ticks every quest you've finished in game (and shares them with your network). Drag the file onto the computer's screen while Quests is open, or put it in the computer's folder, then press Import. If the file has more than one player or team, you pick whose." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.8.0",
    summary = "A Quests app for your modpack's Ember's Questing quest book, starting with Chevron Ten.",
    added = {
      { "Quests", "Every chapter and quest from the Chevron Ten quest book: descriptions, tasks, rewards and which quests unlock which. Quests show as done, ready, to do or locked." },
      { "Storage checks", "Item tasks show how many you have in storage, and a quest is marked ready when storage has everything. Advancements, places and kills can't be seen from a computer, so you tick those with Done." },
      { "Shared progress", "Ticking a quest tells every computer on your network that uses the same book, so a team shares one quest log." },
      { "Next quest", "Jumps to the next quest you can do in the chapter (ready ones first)." },
      { "Other books", "Quests > Book can point at any quest book made with HollowOS's tools/questbook.py." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.7.1",
    summary = "Updates need much less disk space.",
    added = {},
    changed = {
      { "Smaller updates", "Updates used to need room for every changed file twice over (a download copy, then a backup), and the last update's backup was still taking up space while the next one checked. Now the old backup is cleared first, downloads are held in memory instead of on disk, and only the extra size of the new files has to fit. A backup is only kept when there's room for it." },
      { "Clearer message", "If there still isn't room, the message says how much is needed and how much is free." },
      { "Installer", "Running the installer again also clears an old update backup." },
    },
    removed = {},
  },
  {
    version = "1.7.0",
    summary = "Your HollowOS network in one place: see every computer, update or restart them, copy your look to all of them, and message other users. Plus the App Store.",
    added = {
      { "Network", "A new app listing every HollowOS computer, pocket and display with your network code (the same as the Share code): who's signed in, the version, and whether it's online. Update, restart, message or copy your colours and layout to one computer, or to all of them at once." },
      { "Messages", "Send messages to other HollowOS users on your network (or everyone). Sent messages show one tick when they arrive and two when they've been read; new ones pop up." },
      { "App Store", "Install extra apps from the Darkmoon Hollow repo: Snake, Big Clock and Dice to start with. They appear on the desktop and in Start, and can be updated or removed." },
      { "Remote control setting", "Network > More > Remote control: turn it off and other computers can only ask this one to check for updates." },
    },
    changed = {
      { "Colour schemes", "Changing the colours now also recolours apps that are already open." },
    },
    removed = {},
  },
  {
    version = "1.6.0",
    summary = "A fix for pop-ups.",
    added = {},
    changed = {
      { "Pop-up fix", "After a pop-up closed by itself, taps on that corner of the screen still opened Alerts. Fixed." },
      { "Starred addresses", "Stargate addresses starred on the main computer show at the top of the Stargate board in Base." },
    },
    removed = {},
  },
  {
    version = "1.5.0",
    summary = "More Windows touches: minimise and close buttons on title bars, Alt+Tab, new colour schemes (including Windows blue and Light), wallpapers, and a right-click menu on the desktop.",
    added = {
      { "Title bar buttons", "In the Windows layout, apps show _ (minimise to the desktop) and x (close) at the right of their title bar." },
      { "Alt+Tab", "Hold Alt and press Tab to switch to the next open app." },
      { "Colour schemes", "Darkmoon Hollow, Windows blue, Dark and Light. Pick one in Settings > Colours or from the desktop's right-click menu; apps and monitors switch straight away." },
      { "Wallpapers", "Stars, Moon, Plain or Gradient, or any PNG: pick it in Images and press Wallpaper. Picture wallpapers use the screen's own colours, so apps and icons keep theirs." },
      { "Desktop menu", "Right-click an empty spot on the desktop: Refresh, Wallpaper, Picture wallpaper, Colours, Layout, Settings and Unhide apps." },
    },
    changed = {
      { "Taskbar buttons", "Clicking the app you're already in minimises it, like Windows." },
      { "Images buttons", "Smooth and Colours show when no picture is picked; click an empty spot to un-pick one. A picked PNG gets a Wallpaper button." },
    },
    removed = {},
  },
  {
    version = "1.4.0",
    summary = "HollowOS now looks like Windows: a taskbar with a Start button along the bottom, a Start menu that opens upwards, desktop icons down the left, and pop-ups in the bottom-right corner.",
    added = {
      { "Taskbar", "The bar moved to the bottom of the screen, like Windows: Start on the left, a button for each open app (click it to switch, x to close it), and the alert badge and clock on the right." },
      { "Start menu", "Start opens a menu upwards from the taskbar, with your name at the top. Type to search it, and press Enter to open the first match. Desktop, Lock, Restart and Shut down are on the right." },
      { "Pop-up notifications", "Alerts appear as a box in the bottom-right corner, above the taskbar, instead of in the bar. Click the box to open Alerts, or its x to close it." },
      { "Layout setting", "Settings > Layout switches between Windows (the new default) and Classic (the Hollow bar at the top). It changes straight away, without a restart." },
    },
    changed = {
      { "Desktop icons", "In the Windows layout, icons run down the left in columns, like a Windows desktop." },
      { "Quick panel", "Clicking the clock opens the quick panel upwards from the taskbar." },
    },
    removed = {},
  },
  {
    version = "1.3.0",
    summary = "A new desktop layout: live status chips along the bottom, a quick panel on the clock, and a desktop you can arrange yourself.",
    added = {
      { "Status chips", "The bottom of the desktop shows what's connected at a glance: LOCKDOWN, the Stargate (idle, dialing, open, incoming), power %, storage (OK or how many items are low), the colony (or RAID) and running timers. They update every second; click one to open its app." },
      { "Quick panel", "Click the clock: sounds on or off, Quiet mode, the accent colour, Alerts, Settings, Lock, Restart and Shut down, all in one place." },
      { "Quiet mode", "Alerts still go in the list (and the badge still counts them), but they don't pop up over the bar or chime." },
      { "Arrange the desktop", "Right-click an app's tile to open it, move it left or right, move it to the front, or hide it. Hidden apps stay in the Hollow menu, and the menu gets an Unhide entry to bring them back." },
    },
    changed = {
      { "Desktop bottom row", "The page arrows and your name moved to the right, to make room for the status chips." },
      { "Clock", "Clicking the clock while a pop-up is showing closes the pop-up and opens the quick panel." },
    },
    removed = {
      { "Signed in as", "The bottom row shows just your name now." },
    },
  },
  {
    version = "1.2.2",
    summary = "Hollywood stops flashing on monitors.",
    added = {},
    changed = {
      { "Hollywood flashing", "Hollywood no longer flashes. When it rearranged its panes or a pane switched to something new, the pane sat blank for a moment before filling in. New panes now appear already full." },
    },
    removed = {},
  },
  {
    version = "1.2.1",
    summary = "No more flickering screens.",
    added = {},
    changed = {
      { "Screen flicker", "The screen no longer flickers. Everything is drawn off-screen first and shown in one go, so you never see an app half-way through redrawing (blank for a moment, then filled in)." },
    },
    removed = {},
  },
  {
    version = "1.2.0",
    summary = "Hollywood: movie-style hacker technobabble for your screens, like the hollywood program for Linux terminals.",
    added = {
      { "Hollywood", "Split panes of busy nonsense on a black terminal: scrolling code (HollowOS's own), hex dumps, htop, the Matrix, a system log, a network graph, a file tree and a radar. Panes swap what they show every few seconds and the whole layout rearranges itself, with a byobu-style status bar. Tap or press a key to shuffle it." },
      { "On monitors", "Monitors > An app... > Hollywood fills a big monitor with more panes." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.1.1",
    summary = "Better-looking pictures in Images: smoother gradients, better colours, and all 16 colours on the computer too.",
    added = {
      { "Smooth (dithering)", "Mixes neighbouring colours in tiny patterns so skies, shading and photos look smooth instead of striped. Auto turns it on for photos and off for drawings and pixel art; the Smooth button sets it on or off yourself." },
      { "Colours button", "Colours: 16 gives the picture every colour (the top bar changes colour while you look); Colours: 12 keeps the top bar's own colours." },
    },
    changed = {
      { "Colour picking", "Each picture's 16 colours are fine-tuned to match it more closely." },
      { "Default", "Pictures now use all 16 colours on the computer by default." },
    },
    removed = {},
  },
  {
    version = "1.1.0",
    summary = "Images on the pocket, plus every fix from HollowOS 1.21.0.",
    added = {
      { "Images", "Import pictures (drag a PNG onto the screen, or paste a picture's web address) and view them in colour." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.0.0",
    summary = "HollowOS for the Advanced Ender Pocket Computer: your whole base in your pocket.",
    added = {
      { "Base", "Opens when the pocket starts. Connects to your main HollowOS computer with its display code and shows any of its boards (overview, Stargate, security, power, storage, colony, world...) or any of its apps, live. Tap to use them, from any distance or dimension." },
      { "Alerts", "Alerts from your base computers pop up on the pocket (set the same share code in Alerts > Share), with a chime or alarm if it has a speaker." },
      { "Turtles", "See and drive every turtle running HollowOS with your share code." },
      { "Map and Chat", "The map with GPS and your base's beacons, and chat with your other HollowOS computers." },
      { "Pocket tools", "To-do, Notes, Timers, Calculator, Files and Terminal." },
      { "Updates", "Updates itself from the HollowOS-Pocket repo." },
    },
    changed = {},
    removed = {},
  },
}
]] },
  { path = "hollow/lib/disks.lua", data = [[
-- HollowOS disks: floppy disks in attached Disk Drives become extra storage.
-- Pictures, App Store apps, a picture wallpaper and update backups go on the computer while it has
-- room (keeping RESERVE free for updates), and on a disk when it doesn't.
local D = {}
D.RESERVE = 150 * 1024

local ROOT = { images = "/images", store = "/hollow/store", backup = "/hollow/.backup", data = "/hollow/data" }

-- every drive with a disk in it: { name, mount, label, free, size }
function D.list()
  local out = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "drive" and disk.hasData(n) then
      local mount = "/" .. disk.getMountPath(n)
      local ok, free = pcall(fs.getFreeSpace, mount)
      local cap = fs.getCapacity and select(2, pcall(fs.getCapacity, mount)) or nil
      out[#out + 1] = { name = n, mount = mount, label = disk.getLabel(n), free = ok and free or 0,
        size = type(cap) == "number" and cap or nil }
    end
  end
  table.sort(out, function(a, b) return a.mount < b.mount end)
  return out
end

local function folderOn(d, kind) return d.mount .. "/hollow/" .. kind end

-- A folder with room for `size` bytes of `kind` (images, store, backup, data), or nil if nothing has room.
-- keepReserve = false lets it use the computer's reserve too.
function D.place(kind, size, keepReserve)
  size = size or 0
  local reserve = keepReserve == false and 4096 or D.RESERVE
  -- the Recycle Bin on the computer gives way before anything goes elsewhere
  if fs.getFreeSpace("/") - size <= reserve and fs.exists("/hollow/trash") then
    pcall(function() dofile("/hollow/lib/trash.lua").makeRoom(size + reserve + 1) end)
  end
  if fs.getFreeSpace("/") - size > reserve then
    if not fs.exists(ROOT[kind]) then fs.makeDir(ROOT[kind]) end
    return ROOT[kind], false
  end
  local best = nil
  for _, d in ipairs(D.list()) do
    if d.free - size > 2048 and (not best or d.free > best.free) then best = d end
  end
  if best then
    local f = folderOn(best, kind)
    if not fs.exists(f) then fs.makeDir(f) end
    return f, true
  end
  return nil
end

-- every folder that may hold `kind`: the computer's first, then each disk's
function D.folders(kind)
  local out = { ROOT[kind] }
  for _, d in ipairs(D.list()) do
    local f = folderOn(d, kind)
    if fs.isDir(f) then out[#out + 1] = f end
  end
  return out
end

-- free space on the computer and every disk, in bytes
function D.totals()
  local free = fs.getFreeSpace("/")
  local n = 0
  for _, d in ipairs(D.list()) do free = free + d.free; n = n + 1 end
  return free, n
end

return D
]] },
  { path = "hollow/lib/html.lua", data = [[
-- HollowOS HTML renderer: turns a web page into lines of coloured text with clickable links.
-- No CSS, no JavaScript, no images: headings, paragraphs, lists, links, tables (as rows),
-- preformatted text and the common inline styles.

local html = {}

-- URLs ------------------------------------------------------------------------

function html.parseURL(u)
  local scheme, rest = u:match("^(%a[%w+.-]*)://(.*)$")
  if not scheme then return nil end
  local host, path = rest:match("^([^/?#]*)(.*)$")
  if path == "" then path = "/" end
  return { scheme = scheme:lower(), host = host, path = path }
end

local function normalisePath(path)
  local query = path:match("[?#].*$") or ""
  local p = path:sub(1, #path - #query)
  local out = {}
  for seg in (p .. "/"):gmatch("([^/]*)/") do
    if seg == ".." then if #out > 0 then table.remove(out) end
    elseif seg ~= "." and seg ~= "" then out[#out + 1] = seg end
  end
  local s = "/" .. table.concat(out, "/")
  if p:sub(-1) == "/" and s ~= "/" then s = s .. "/" end
  return s .. query
end

-- Resolves a link against the page it's on. Returns nil for links we can't follow.
function html.resolve(base, href)
  href = href:gsub("^%s+", ""):gsub("%s+$", "")
  if href == "" then return base end
  if href:match("^%a[%w+.-]*:") then
    local scheme = href:match("^(%a[%w+.-]*):"):lower()
    if scheme == "http" or scheme == "https" or scheme == "hollow" then return href end
    return nil -- mailto:, javascript: and friends
  end
  local b = html.parseURL(base)
  if not b then return nil end
  if href:sub(1, 2) == "//" then return b.scheme .. ":" .. href end
  local origin = b.scheme .. "://" .. b.host
  if href:sub(1, 1) == "/" then return origin .. normalisePath(href) end
  if href:sub(1, 1) == "#" then return (base:gsub("#.*$", "")) .. href end
  local basePath = b.path:gsub("[?#].*$", "")
  if href:sub(1, 1) == "?" then return origin .. basePath .. href end
  local dir = basePath:match("^(.*/)") or "/"
  return origin .. normalisePath(dir .. href)
end

function html.urlencode(s)
  return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

function html.urldecode(s)
  return (s:gsub("%+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- Text ------------------------------------------------------------------------

local NAMED = {
  amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", copy = "(c)", reg = "(R)",
  trade = "TM", hellip = "...", mdash = "-", ndash = "-", lsquo = "'", rsquo = "'", ldquo = '"',
  rdquo = '"', bull = "\7", middot = "\183", laquo = "\171", raquo = "\187", times = "x",
  deg = "\176", euro = "EUR", pound = "\163", larr = "<-", rarr = "->", uarr = "^", darr = "v",
}

-- A Unicode code point as something the ComputerCraft font can show.
local WIDE = {
  [8216] = "'", [8217] = "'", [8218] = ",", [8220] = '"', [8221] = '"', [8211] = "-", [8212] = "-",
  [8226] = "\7", [8230] = "...", [8364] = "EUR", [8482] = "TM", [8592] = "<-", [8594] = "->",
  [8593] = "^", [8595] = "v", [9654] = "\16", [9664] = "\17", [10003] = "v", [10007] = "x",
  [160] = " ", [8203] = "", [65279] = "",
}
local function cpChar(cp)
  if cp < 32 then return " " end
  if cp < 127 then return string.char(cp) end
  if cp < 256 then return string.char(cp) end
  return WIDE[cp] or "?"
end

local function decodeUTF8(s)
  return (s:gsub("[\192-\247][\128-\191]+", function(seq)
    local c = seq:byte(1)
    local n = c >= 240 and 4 or c >= 224 and 3 or 2
    if #seq < n then return "?" end
    local cp = c % (2 ^ (7 - n))
    for i = 2, n do cp = cp * 64 + seq:byte(i) % 64 end
    return cpChar(cp) .. seq:sub(n + 1)
  end))
end

function html.entities(s)
  return (s:gsub("&(#?[%w]+);?", function(e)
    if e:sub(1, 1) == "#" then
      local n = e:sub(2, 2):lower() == "x" and tonumber(e:sub(3), 16) or tonumber(e:sub(2))
      if n then return cpChar(n) end
      return "&" .. e
    end
    return NAMED[e:lower()] or ("&" .. e)
  end))
end

-- Layout ----------------------------------------------------------------------

local SKIP = { script = true, style = true, head = true, noscript = true, svg = true, template = true,
  iframe = true, canvas = true, select = true, textarea = true, object = true, video = true, audio = true }
local BLOCK = { p = 1, div = 0, section = 0, article = 0, main = 0, header = 0, footer = 0, nav = 0,
  aside = 0, form = 0, ul = 1, ol = 1, dl = 1, table = 1, tr = 0, blockquote = 1, figure = 1,
  figcaption = 0, details = 0, summary = 0, dt = 0, dd = 0, center = 0, address = 1, fieldset = 1 }
local VOID = { br = true, hr = true, img = true, input = true, meta = true, link = true, wbr = true,
  source = true, area = true, base = true, col = true, embed = true, param = true, track = true }

-- colours: theme roles passed in so pages match the HollowOS palette
-- returns doc = { title = ..., lines = { { runs = { {text, fg, link} } , indent } }, links = { url, ... } }
function html.render(src, baseURL, width, theme, yield)
  local doc = { title = nil, lines = {}, links = {}, base = baseURL }
  local line, lineLen = {}, 0
  local indent = 0
  local skip, pre, bold, ital, heading = 0, 0, 0, 0, 0
  local link = nil
  local listStack = {}
  local pendingSpace = false
  local blankWanted = false
  local tokens = 0

  local function pushLine()
    doc.lines[#doc.lines + 1] = { runs = line, indent = indent }
    line, lineLen = {}, 0
    pendingSpace = false
  end
  local function lineEmpty() return lineLen == 0 end
  local function breakLine()
    if not lineEmpty() then pushLine() end
    pendingSpace = false
  end
  local function blankLine()
    breakLine()
    local last = doc.lines[#doc.lines]
    if last and #last.runs > 0 then doc.lines[#doc.lines + 1] = { runs = {}, indent = 0 } end
  end

  local function style()
    if link then return theme.link, link end
    if heading > 0 then return theme.heading end
    if bold > 0 then return theme.strong end
    if ital > 0 then return theme.em end
    if pre > 0 then return theme.code end
    return theme.text
  end

  local avail = function() return width - indent end

  local function addRun(text, fg, lnk)
    local last = line[#line]
    if last and last.fg == fg and last.link == lnk then last.text = last.text .. text
    else line[#line + 1] = { text = text, fg = fg, link = lnk } end
    lineLen = lineLen + #text
  end

  local function addWord(word)
    local fg, lnk = style()
    local need = #word + ((pendingSpace and not lineEmpty()) and 1 or 0)
    if lineLen + need > avail() and not lineEmpty() then pushLine() end
    if pendingSpace and not lineEmpty() then addRun(" ", lnk and fg or theme.text, lnk) end
    pendingSpace = false
    while #word > avail() do
      addRun(word:sub(1, avail() - lineLen), fg, lnk)
      word = word:sub(avail() - lineLen + 1)
      pushLine()
    end
    addRun(word, fg, lnk)
  end

  local function addText(t)
    if skip > 0 then return end
    t = decodeUTF8(html.entities(t))
    if pre > 0 then
      local first = true
      for part in (t .. "\n"):gmatch("([^\n]*)\n") do
        if not first then pushLine() end
        first = false
        part = part:gsub("\t", "    ")
        local fg = style()
        while #part > 0 do
          local room = avail() - lineLen
          if room <= 0 then pushLine(); room = avail() end
          addRun(part:sub(1, room), fg, link)
          part = part:sub(room + 1)
        end
      end
      return
    end
    if t:match("^%s") then pendingSpace = true end
    for word in t:gmatch("%S+") do
      addWord(word)
      pendingSpace = true
    end
    if not t:match("%s$") then pendingSpace = false end
  end

  local function attr(tag, name)
    return tag:match(name .. '%s*=%s*"([^"]*)"') or tag:match(name .. "%s*=%s*'([^']*)'")
      or tag:match(name .. "%s*=%s*([^%s>\"']+)")
  end

  local pos, n = 1, #src
  local titleText = nil
  while pos <= n do
    tokens = tokens + 1
    if yield and tokens % 1500 == 0 then yield() end
    local lt = src:find("<", pos, true)
    if not lt then addText(src:sub(pos)); break end
    if lt > pos then addText(src:sub(pos, lt - 1)) end
    if src:sub(lt, lt + 3) == "<!--" then
      local e = src:find("-->", lt + 4, true)
      pos = e and e + 3 or n + 1
    elseif src:sub(lt + 1, lt + 1) == "!" or src:sub(lt + 1, lt + 1) == "?" then
      local e = src:find(">", lt, true)
      pos = e and e + 1 or n + 1
    else
      -- find the end of the tag, stepping over quoted attribute values
      local i, q = lt + 1, nil
      while i <= n do
        local c = src:sub(i, i)
        if q then if c == q then q = nil end
        elseif c == '"' or c == "'" then q = c
        elseif c == ">" then break end
        i = i + 1
      end
      local tag = src:sub(lt + 1, i - 1)
      pos = i + 1
      local closing = tag:sub(1, 1) == "/"
      local name = (closing and tag:sub(2) or tag):match("^%s*([%w%-]+)")
      if not name then
        addText("<")
        pos = lt + 1
      else
        name = name:lower()
        if not closing and (name == "script" or name == "style" or name == "title" or name == "textarea") then
          -- raw text: jump straight to the closing tag
          local e1, e2 = src:lower():find("</" .. name .. "%s*>", pos)
          local body = e1 and src:sub(pos, e1 - 1) or ""
          pos = e2 and e2 + 1 or n + 1
          if name == "title" and not titleText then titleText = decodeUTF8(html.entities(body)):gsub("%s+", " ") end
        elseif SKIP[name] then
          if closing then skip = math.max(0, skip - 1) elseif not tag:match("/%s*$") then skip = skip + 1 end
        elseif skip == 0 then
          if name == "br" then
            if lineEmpty() then doc.lines[#doc.lines + 1] = { runs = {}, indent = indent } else pushLine() end
          elseif name == "hr" then
            breakLine()
            line[1] = { text = string.rep("\140", avail()), fg = theme.rule }
            lineLen = avail()
            pushLine()
          elseif name:match("^h[1-6]$") then
            if closing then heading = math.max(0, heading - 1); blankLine()
            else blankLine(); heading = heading + 1
              if name == "h1" or name == "h2" then addRun(name == "h1" and "\4 " or "\7 ", theme.heading) end
            end
          elseif name == "a" then
            if closing then link = nil
            else
              local href = attr(tag, "href")
              if href then
                local url = html.resolve(baseURL, html.entities(href))
                -- DuckDuckGo wraps results in a redirect: go straight to the real page
                if url and url:find("duckduckgo.com/l/", 1, true) then
                  local real = url:match("[?&]uddg=([^&]+)")
                  if real then url = html.urldecode(real) end
                end
                if url then
                  doc.links[#doc.links + 1] = url
                  link = #doc.links
                end
              end
            end
          elseif name == "b" or name == "strong" then bold = math.max(0, bold + (closing and -1 or 1))
          elseif name == "i" or name == "em" or name == "cite" or name == "q" then ital = math.max(0, ital + (closing and -1 or 1))
          elseif name == "pre" then
            breakLine()
            pre = math.max(0, pre + (closing and -1 or 1))
            if closing then blankLine() end
          elseif name == "code" or name == "kbd" or name == "samp" or name == "tt" then
            -- inline code: just a colour
            if pre == 0 then ital = math.max(0, ital + (closing and -1 or 1)) end
          elseif name == "li" then
            if not closing then
              breakLine()
              local top = listStack[#listStack]
              if top and top.ordered then
                top.n = top.n + 1
                addRun(top.n .. ". ", theme.bullet)
              else
                addRun("\7 ", theme.bullet)
              end
              pendingSpace = false
            end
          elseif name == "ul" or name == "ol" then
            if closing then
              breakLine() -- finish the last item while it still has the list's indent
              table.remove(listStack)
              indent = math.max(0, indent - 2)
              if #listStack == 0 then blankLine() end
            else
              if #listStack == 0 then blankLine() else breakLine() end
              listStack[#listStack + 1] = { ordered = name == "ol", n = tonumber(attr(tag, "start") or "") and tonumber(attr(tag, "start")) - 1 or 0 }
              indent = math.min(indent + 2, math.floor(width / 3))
            end
          elseif name == "td" or name == "th" then
            if not closing and not lineEmpty() then addRun("  ", theme.text) end
            if name == "th" then bold = math.max(0, bold + (closing and -1 or 1)) end
          elseif name == "img" then
            local alt = attr(tag, "alt")
            if alt and alt ~= "" then addWord("[" .. decodeUTF8(html.entities(alt)) .. "]") end
          elseif name == "input" then
            local ty = (attr(tag, "type") or "text"):lower()
            local v = attr(tag, "value") or attr(tag, "placeholder")
            if (ty == "submit" or ty == "button") and v then addWord("[" .. v .. "]") end
          elseif name == "button" then
            addRun(closing and "]" or "[", theme.rule)
          elseif BLOCK[name] then
            if BLOCK[name] == 1 then blankLine() else breakLine() end
          end
        end
      end
    end
  end
  breakLine()
  -- trim blank lines at the ends
  while doc.lines[1] and #doc.lines[1].runs == 0 do table.remove(doc.lines, 1) end
  while doc.lines[#doc.lines] and #doc.lines[#doc.lines].runs == 0 do table.remove(doc.lines) end
  doc.title = titleText and titleText:gsub("^%s+", ""):gsub("%s+$", "") or nil
  return doc
end

-- Plain text (and Lua files, markdown, JSON...) shown as-is, wrapped.
function html.renderText(src, width, theme)
  local doc = { lines = {}, links = {} }
  src = decodeUTF8(src):gsub("\r\n", "\n"):gsub("\t", "    ")
  for l in (src .. "\n"):gmatch("([^\n]*)\n") do
    repeat
      doc.lines[#doc.lines + 1] = { runs = { { text = l:sub(1, width), fg = theme.code } }, indent = 0 }
      l = l:sub(width + 1)
    until #l == 0
  end
  return doc
end

return html
]] },
  { path = "hollow/lib/maprender.lua", data = [[
-- HollowOS map drawing, shared by the Map app and the map monitor board.
-- Top-down, north up. A character cell is taller than it is wide, so a row covers 1.5x the
-- blocks a column does, which keeps distances looking right.

local M = {}
M.SCALES = { 1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024 }
local ROW = 1.5

local PLAYER_COLOURS = { colors.lime, colors.orange, colors.pink, colors.cyan, colors.yellow, colors.red, colors.magenta, colors.green }

function M.playerColour(name)
  local h = 0
  for i = 1, #name do h = (h * 31 + name:byte(i)) % 1000003 end
  return PLAYER_COLOURS[h % #PLAYER_COLOURS + 1]
end

-- The scale and centre that fit every marker (in `dim`) in a w x h area.
function M.fit(markers, w, h, dim)
  local minx, maxx, minz, maxz
  for _, m in ipairs(markers) do
    if not dim or not m.dim or m.dim == dim then
      minx = math.min(minx or m.x, m.x); maxx = math.max(maxx or m.x, m.x)
      minz = math.min(minz or m.z, m.z); maxz = math.max(maxz or m.z, m.z)
    end
  end
  if not minx then return 0, 0, 4 end
  local cx, cz = (minx + maxx) / 2, (minz + maxz) / 2
  for _, s in ipairs(M.SCALES) do
    if (maxx - minx) / s <= w - 4 and (maxz - minz) / (s * ROW) <= h - 2 then return cx, cz, s end
  end
  return cx, cz, M.SCALES[#M.SCALES]
end

local function glyph(m)
  if m.kind == "me" then return "@", colors.white
  elseif m.kind == "player" then return m.name:sub(1, 1):upper(), M.playerColour(m.name)
  elseif m.kind == "waypoint" then return "\4", m.colour or colors.yellow
  elseif m.kind == "pocket" then return "\7", colors.lightBlue
  else return "\7", colors.cyan end
end
M.glyph = glyph

-- Draws the map into the rectangle x0, y0, w, h of the current terminal.
-- view = { cx, cz, scale, dim, labels, selected }. Returns the drawn markers with screen positions.
function M.draw(ui, theme, x0, y0, w, h, view, markers)
  local s = view.scale
  ui.fill(x0, y0, w, h, theme.bg)

  -- grid: chunk lines, or bigger steps when zoomed out
  local step = 16
  while step / s < 4 do step = step * 2 end
  local left = view.cx - (w / 2) * s
  local top = view.cz - (h / 2) * s * ROW
  -- a dot where grid lines cross: enough to judge distance without clutter
  local cols, rows = {}, {}
  for col = 0, w - 1 do
    local wx = left + col * s
    if math.floor(wx / step) ~= math.floor((wx + s) / step) then cols[#cols + 1] = col end
  end
  for row = 0, h - 1 do
    local wz = top + row * s * ROW
    if math.floor(wz / step) ~= math.floor((wz + s * ROW) / step) then rows[#rows + 1] = row end
  end
  -- the ground, where it's been scanned (view.terrain = lib/terrain.lua's table)
  local ground = {}
  local T = view.terrain
  if T and (T.count > 0 or T.ov) then
    local bgHex = colors.toBlit(theme.bg)
    for row = 0, h - 1 do
      local wz = top + (row + 0.5) * s * ROW
      local line, any = {}, false
      ground[row] = {}
      for col = 0, w - 1 do
        local c = T.at(view.dim, left + (col + 0.5) * s, wz)
        line[col + 1] = c or bgHex
        if c then any = true; ground[row][col] = c end
      end
      if any then
        local bg = table.concat(line)
        term.setCursorPos(x0, y0 + row)
        term.blit(string.rep(" ", w), string.rep(colors.toBlit(theme.text), w), bg)
      end
    end
  end
  for _, row in ipairs(rows) do
    for _, col in ipairs(cols) do
      local c = ground[row] and ground[row][col]
      if not c then ui.text(x0 + col, y0 + row, "+", theme.panel, theme.bg) end
    end
  end

  -- markers: waypoints first, then computers, players, me on top
  local order = { waypoint = 1, computer = 2, pocket = 2, player = 3, me = 4 }
  local list = {}
  for _, m in ipairs(markers) do
    if not view.dim or not m.dim or m.dim == view.dim then list[#list + 1] = m end
  end
  table.sort(list, function(a, b) return (order[a.kind] or 0) < (order[b.kind] or 0) end)
  local drawn = {}
  for _, m in ipairs(list) do
    local sx = math.floor((m.x - left) / s)
    local sy = math.floor((m.z - top) / (s * ROW))
    local g, col = glyph(m)
    local off = false
    if sx < 0 then sx, g, off = 0, "\27", true elseif sx > w - 1 then sx, g, off = w - 1, "\26", true end
    if sy < 0 then sy, g, off = 0, "\24", true elseif sy > h - 1 then sy, g, off = h - 1, "\25", true end
    local sel = view.selected and view.selected == m.name
    ui.text(x0 + sx, y0 + sy, g, sel and theme.bg or col, sel and col or theme.bg)
    if view.labels and not off then
      local label = m.name
      if sx + 2 + #label <= w then ui.text(x0 + sx + 2, y0 + sy, label, col, theme.bg)
      elseif sx - 1 - #label >= 0 then ui.text(x0 + sx - #label - 1, y0 + sy, label, col, theme.bg) end
    end
    drawn[#drawn + 1] = { x = x0 + sx, y = y0 + sy, marker = m, off = off }
  end

  -- north arrow and scale
  ui.text(x0 + w - 2, y0, "\24N", theme.dim, theme.bg)
  local scaleTxt = step .. " blocks"
  if #scaleTxt + 4 < w then ui.text(x0 + w - #scaleTxt - 3, y0 + h - 1, ". " .. scaleTxt, theme.dim, theme.bg) end
  return drawn
end

-- The world position at a screen cell.
function M.toWorld(view, x0, y0, w, h, sx, sy)
  local s = view.scale
  local left = view.cx - (w / 2) * s
  local top = view.cz - (h / 2) * s * ROW
  return math.floor(left + (sx - x0 + 0.5) * s), math.floor(top + (sy - y0 + 0.5) * s * ROW)
end

return M
]] },
  { path = "hollow/lib/picture.lua", data = [[
-- HollowOS picture drawing: turns RGB pixels into the best picture a CC screen can show.
-- Each character cell shows 2 x 3 "pixels" (CC's drawing characters), and the screen's 16 colours
-- are swapped for the 16 that suit the picture best. picture.render() gives blit rows and a palette.

local picture = {}

-- Median cut: the 16 colours that best cover the picture.
local function palette16(r, g, b, n, yield, want)
  want = want or 16
  local idx = {}
  local step = math.max(1, math.floor(n / 6000)) -- a sample is plenty
  for i = 1, n, step do idx[#idx + 1] = i end
  local boxes = { idx }
  while #boxes < want do
    -- split the box with the widest colour range
    local best, bestRange, bestCh = nil, -1, nil
    for bi, box in ipairs(boxes) do
      if #box > 1 then
        local mins, maxs = { 255, 255, 255 }, { 0, 0, 0 }
        for _, i in ipairs(box) do
          local c = { r[i], g[i], b[i] }
          for k = 1, 3 do
            if c[k] < mins[k] then mins[k] = c[k] end
            if c[k] > maxs[k] then maxs[k] = c[k] end
          end
        end
        for k = 1, 3 do
          local range = maxs[k] - mins[k]
          if range > bestRange then best, bestRange, bestCh = bi, range, k end
        end
      end
    end
    if not best or bestRange <= 0 then break end
    local box = table.remove(boxes, best)
    local ch = ({ r, g, b })[bestCh]
    table.sort(box, function(x, y) return ch[x] < ch[y] end)
    local half = math.floor(#box / 2)
    local a, c = {}, {}
    for i = 1, #box do if i <= half then a[#a + 1] = box[i] else c[#c + 1] = box[i] end end
    boxes[#boxes + 1] = a
    boxes[#boxes + 1] = c
    yield()
  end
  local pal = {}
  for _, box in ipairs(boxes) do
    local sr, sg, sb = 0, 0, 0
    for _, i in ipairs(box) do sr, sg, sb = sr + r[i], sg + g[i], sb + b[i] end
    local k = math.max(1, #box)
    pal[#pal + 1] = { sr / k, sg / k, sb / k }
  end
  -- a few rounds of k-means: move each colour to the middle of the pixels closest to it
  for _ = 1, 4 do
    local sums = {}
    for c = 1, #pal do sums[c] = { 0, 0, 0, 0 } end
    for _, i in ipairs(idx) do
      local best, bd = 1, math.huge
      for c = 1, #pal do
        local p = pal[c]
        local dr, dg, db = r[i] - p[1], g[i] - p[2], b[i] - p[3]
        local d = dr * dr * 3 + dg * dg * 4 + db * db * 2
        if d < bd then best, bd = c, d end
      end
      local s = sums[best]
      s[1], s[2], s[3], s[4] = s[1] + r[i], s[2] + g[i], s[3] + b[i], s[4] + 1
    end
    for c = 1, #pal do
      local s = sums[c]
      if s[4] > 0 then pal[c] = { s[1] / s[4], s[2] / s[4], s[3] / s[4] } end
    end
    yield()
  end
  while #pal < want do pal[#pal + 1] = { 0, 0, 0 } end
  return pal
end

local function nearest(pal, R, G, B)
  local best, bd = 1, math.huge
  for i = 1, 16 do
    local p = pal[i]
    local dr, dg, db = R - p[1], G - p[2], B - p[3]
    local d = dr * dr * 3 + dg * dg * 4 + db * db * 2
    if d < bd then best, bd = i, d end
  end
  return best
end

local HEX = "0123456789abcdef"

-- opts.dither: nil = decide by the picture (photos yes, flat drawings no), true or false.
-- render(w, h, r, g, b, cols, rows, yield, keep, opts) -> { rows = { {text, fg, bg}, ... }, palette = { [i] = {r,g,b} },
-- x, y offsets to centre it }. The picture is fitted into cols x rows character cells.
-- keep: { [colour] = {r, g, b} } colours to leave as they are (the top bar's); the picture uses
-- them too, and picks the rest.
function picture.render(w, h, r, g, b, cols, rows, yield, keep, opts)
  opts = opts or {}
  yield = yield or function() end
  -- fit (keeping its shape: a pixel here is about square) and scale with nearest neighbour
  local pw, ph = cols * 2, rows * 3
  local s = math.min(pw / w, ph / h)
  local tw, th = math.max(2, math.floor(w * s)), math.max(3, math.floor(h * s))
  tw, th = tw - tw % 2, th - th % 3
  -- opts.fill: cover the whole area (cropping the edges), like a wallpaper
  local fill = opts.fill
  local fs_, ox, oy
  if fill then
    fs_ = math.max(pw / w, ph / h)
    tw, th = pw, ph
    ox, oy = (w * fs_ - tw) / 2, (h * fs_ - th) / 2
  end
  local R, G, B = {}, {}, {}
  for y = 0, th - 1 do
    local sy = fill and math.min(h - 1, math.floor((y + oy) / fs_)) * w or math.min(h - 1, math.floor(y * h / th)) * w
    for x = 0, tw - 1 do
      local sx = fill and math.floor((x + ox) / fs_) or math.floor(x * w / tw)
      local i = sy + math.min(w - 1, sx) + 1
      local k = y * tw + x + 1
      R[k], G[k], B[k] = r[i], g[i], b[i]
    end
  end
  yield()
  local kept, nKeep = {}, 0
  for c, rgb in pairs(keep or {}) do
    local slot = math.floor(math.log(c) / math.log(2) + 0.5) + 1
    kept[slot] = rgb; nKeep = nKeep + 1
  end
  local picked = (16 - nKeep > 0) and palette16(R, G, B, tw * th, yield, 16 - nKeep) or {}
  local pal, k = {}, 1
  for slot = 1, 16 do
    if kept[slot] then pal[slot] = kept[slot]
    else pal[slot] = picked[k]; k = k + 1 end
  end
  -- each pixel's colour; first, how far off plain matching would be
  local P = {}
  local errSum = 0
  for k = 1, tw * th do
    local c = nearest(pal, R[k], G[k], B[k])
    P[k] = c
    local p = pal[c]
    errSum = errSum + math.abs(R[k] - p[1]) + math.abs(G[k] - p[2]) + math.abs(B[k] - p[3])
    if k % 4000 == 0 then yield() end
  end
  local avgErr = errSum / (tw * th)
  local dither = opts.dither
  if dither == nil then
    -- photos and gradients have lots of distinct colours; drawings and pixel art have few
    local seen, distinct = {}, 0
    for k = 1, tw * th, 3 do
      local key = math.floor(R[k] / 8) * 1024 + math.floor(G[k] / 8) * 32 + math.floor(B[k] / 8)
      if not seen[key] then seen[key] = true; distinct = distinct + 1 end
    end
    dither = distinct > 48 and avgErr > 4
  end
  if dither then
    -- Floyd-Steinberg, back and forth along the rows, a little softened so it isn't noisy
    local er, eg, eb = {}, {}, {}
    for k = 1, tw * th do er[k], eg[k], eb[k] = 0, 0, 0 end
    local soft = 0.8
    for y = 0, th - 1 do
      local ltr = y % 2 == 0
      local x0, x1, dx = 0, tw - 1, 1
      if not ltr then x0, x1, dx = tw - 1, 0, -1 end
      for x = x0, x1, dx do
        local k = y * tw + x + 1
        local cr = math.max(0, math.min(255, R[k] + er[k]))
        local cg = math.max(0, math.min(255, G[k] + eg[k]))
        local cb = math.max(0, math.min(255, B[k] + eb[k]))
        local c = nearest(pal, cr, cg, cb)
        P[k] = c
        local p = pal[c]
        -- capped, so a colour the palette can't match doesn't spray odd dots around
        local function cap(v) return math.max(-36, math.min(36, v)) end
        local qr, qg, qb = cap((cr - p[1]) * soft), cap((cg - p[2]) * soft), cap((cb - p[3]) * soft)
        local function push(xx, yy, f)
          if xx >= 0 and xx < tw and yy < th then
            local j = yy * tw + xx + 1
            er[j], eg[j], eb[j] = er[j] + qr * f, eg[j] + qg * f, eb[j] + qb * f
          end
        end
        push(x + dx, y, 7 / 16)
        push(x - dx, y + 1, 3 / 16)
        push(x, y + 1, 5 / 16)
        push(x + dx, y + 1, 1 / 16)
      end
      if y % 6 == 0 then yield() end
    end
  end
  -- each 2 x 3 cell: its two main colours, then which pixels take which
  local out = {}
  local cw, chh = tw / 2, th / 3
  for cy = 0, chh - 1 do
    local text, fg, bg = {}, {}, {}
    for cx = 0, cw - 1 do
      local px = {}
      for dy = 0, 2 do
        for dx = 0, 1 do
          px[#px + 1] = P[(cy * 3 + dy) * tw + cx * 2 + dx + 1]
        end
      end
      local count = {}
      for _, c in ipairs(px) do count[c] = (count[c] or 0) + 1 end
      local c1, c2, n1, n2 = px[6], nil, -1, -1
      for c, n in pairs(count) do
        if n > n1 then c2, n2 = c1, n1; c1, n1 = c, n
        elseif n > n2 then c2, n2 = c, n end
      end
      if not c2 or n2 <= 0 then c2 = c1 end
      -- pixels in other colours go to whichever of the two is closer
      local bits = {}
      for i, c in ipairs(px) do
        if c == c1 then bits[i] = 1
        elseif c == c2 then bits[i] = 0
        else
          local p, a1, a2 = pal[c], pal[c1], pal[c2]
          local d1 = (p[1] - a1[1]) ^ 2 + (p[2] - a1[2]) ^ 2 + (p[3] - a1[3]) ^ 2
          local d2 = (p[1] - a2[1]) ^ 2 + (p[2] - a2[2]) ^ 2 + (p[3] - a2[3]) ^ 2
          bits[i] = d1 <= d2 and 1 or 0
        end
      end
      -- the drawing characters can't light the bottom-right pixel: make it the background
      local f, bk = c1, c2
      if bits[6] == 1 then
        for i = 1, 6 do bits[i] = 1 - bits[i] end
        f, bk = c2, c1
      end
      local v = 0
      for i = 1, 5 do if bits[i] == 1 then v = v + 2 ^ (i - 1) end end
      text[#text + 1] = string.char(128 + v)
      fg[#fg + 1] = HEX:sub(f, f)
      bg[#bg + 1] = HEX:sub(bk, bk)
    end
    out[#out + 1] = { table.concat(text), table.concat(fg), table.concat(bg) }
    if cy % 4 == 0 then yield() end
  end
  return {
    rows = out, palette = pal, kept = kept, cols = cw, lines = chh, dithered = dither,
    x = math.floor((cols - cw) / 2) + 1, y = math.floor((rows - chh) / 2) + 1,
  }
end

-- Draw a rendered picture on t (the current terminal if nil), with its palette.
function picture.draw(pic, t, bgIndex)
  t = t or term.current()
  for i = 1, 16 do
    local p = pic.palette[i]
    if not (pic.kept and pic.kept[i]) then
      t.setPaletteColour(2 ^ (i - 1), p[1] / 255, p[2] / 255, p[3] / 255)
    end
  end
  -- the darkest colour fills around the picture
  local dark, dv = 1, math.huge
  for i = 1, 16 do
    local p = pic.palette[i]
    local v = p[1] + p[2] + p[3]
    if v < dv then dark, dv = i, v end
  end
  t.setBackgroundColour(2 ^ (dark - 1))
  t.clear()
  for i, row in ipairs(pic.rows) do
    t.setCursorPos(pic.x, pic.y + i - 1)
    t.blit(row[1], row[2], row[3])
  end
  return 2 ^ (dark - 1)
end

return picture
]] },
  { path = "hollow/lib/png.lua", data = [=[
-- HollowOS PNG decoder: inflate + PNG, in plain Lua, streaming.
-- png.decode(data, tw, th, opts) reads a PNG (a string) and shrinks it to fit tw x th pixels as it
-- goes (row by row, so even big images don't need much memory). Returns w, h and r, g, b tables
-- (index = y * w + x + 1, values 0-255), or nil and an error. opts.yield is called now and then
-- (CC stops programs that run too long without yielding); opts.bg is the colour behind transparency.

local band, bor, rshift, lshift = bit32.band, bit32.bor, bit32.rshift, bit32.lshift
local byte, char = string.byte, string.char

local png = {}

-- Inflate (RFC 1951) -------------------------------------------------------------------

local LBASE = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 }
local LEXT = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local DBASE = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 }
local DEXT = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
local CLORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

-- A Huffman table as a lookup: code bits (read LSB first) -> symbol, for every length.
local function huffman(lengths, n)
  local count = {}
  for i = 0, 15 do count[i] = 0 end
  for i = 0, n - 1 do count[lengths[i] or 0] = count[lengths[i] or 0] + 1 end
  count[0] = 0
  local nextCode, code = {}, 0
  for bits = 1, 15 do
    code = lshift(code + count[bits - 1], 1)
    nextCode[bits] = code
  end
  -- map: [len] = { [reversed code] = symbol }
  local map, maxLen = {}, 0
  for sym = 0, n - 1 do
    local len = lengths[sym] or 0
    if len > 0 then
      local c = nextCode[len]
      nextCode[len] = c + 1
      local r = 0
      for _ = 1, len do r = bor(lshift(r, 1), band(c, 1)); c = rshift(c, 1) end
      map[len] = map[len] or {}
      map[len][r] = sym
      if len > maxLen then maxLen = len end
    end
  end
  return { map = map, max = maxLen }
end

local fixedLit, fixedDist
local function fixedTables()
  if fixedLit then return fixedLit, fixedDist end
  local l = {}
  for i = 0, 143 do l[i] = 8 end
  for i = 144, 255 do l[i] = 9 end
  for i = 256, 279 do l[i] = 7 end
  for i = 280, 287 do l[i] = 8 end
  fixedLit = huffman(l, 288)
  local d = {}
  for i = 0, 29 do d[i] = 5 end
  fixedDist = huffman(d, 30)
  return fixedLit, fixedDist
end

-- inflate(data, start, sink, yield): sink(byteValue) for every output byte.
local function inflate(data, start, sink, yield)
  local pos, bitbuf, bitcnt = start, 0, 0
  local len = #data
  local function bits(n)
    while bitcnt < n do
      if pos > len then error("the image data ends too early", 0) end
      bitbuf = bitbuf + lshift(byte(data, pos), bitcnt)
      pos = pos + 1
      bitcnt = bitcnt + 8
    end
    local v = band(bitbuf, lshift(1, n) - 1)
    bitbuf = rshift(bitbuf, n)
    bitcnt = bitcnt - n
    return v
  end
  local function decode(h)
    local code, l = 0, 0
    local map = h.map
    while l < h.max do
      code = code + lshift(bits(1), l)
      l = l + 1
      local m = map[l]
      if m then
        local s = m[code]
        if s then return s end
      end
    end
    error("bad compressed data", 0)
  end
  -- the 32 KiB window for back-references
  local win, wpos = {}, 0
  local count = 0
  local function out(b)
    win[wpos] = b
    wpos = band(wpos + 1, 32767)
    sink(b)
    count = count + 1
    if count >= 20000 then count = 0; yield() end
  end
  repeat
    local final = bits(1)
    local kind = bits(2)
    if kind == 0 then
      bitbuf, bitcnt = 0, 0
      local n = byte(data, pos) + byte(data, pos + 1) * 256
      pos = pos + 4
      for i = 0, n - 1 do out(byte(data, pos + i)) end
      pos = pos + n
    else
      local lit, dist
      if kind == 1 then lit, dist = fixedTables()
      elseif kind == 2 then
        local hlit, hdist, hclen = bits(5) + 257, bits(5) + 1, bits(4) + 4
        local cl = {}
        for i = 1, hclen do cl[CLORDER[i]] = bits(3) end
        local clh = huffman(cl, 19)
        local lens, i = {}, 0
        while i < hlit + hdist do
          local sym = decode(clh)
          if sym < 16 then lens[i] = sym; i = i + 1
          elseif sym == 16 then
            local prev = lens[i - 1] or 0
            for _ = 1, 3 + bits(2) do lens[i] = prev; i = i + 1 end
          elseif sym == 17 then
            for _ = 1, 3 + bits(3) do lens[i] = 0; i = i + 1 end
          else
            for _ = 1, 11 + bits(7) do lens[i] = 0; i = i + 1 end
          end
        end
        local ll, dl = {}, {}
        for j = 0, hlit - 1 do ll[j] = lens[j] end
        for j = 0, hdist - 1 do dl[j] = lens[hlit + j] end
        lit, dist = huffman(ll, hlit), huffman(dl, hdist)
      else
        error("bad compressed data", 0)
      end
      while true do
        local sym = decode(lit)
        if sym < 256 then out(sym)
        elseif sym == 256 then break
        else
          sym = sym - 257
          local length = LBASE[sym + 1] + bits(LEXT[sym + 1])
          local ds = decode(dist)
          local d = DBASE[ds + 1] + bits(DEXT[ds + 1])
          local from = band(wpos - d, 32767)
          for _ = 1, length do
            out(win[from])
            from = band(from + 1, 32767)
          end
        end
      end
    end
  until final == 1
end
png.inflate = inflate

-- PNG ------------------------------------------------------------------------------------

local function u32(s, i)
  local a, b, c, d = byte(s, i, i + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

function png.isPNG(data) return data:sub(1, 8) == "\137PNG\r\n\26\n" end

function png.size(data)
  if not png.isPNG(data) then return nil end
  return u32(data, 17), u32(data, 21)
end

function png.decode(data, tw, th, opts)
  opts = opts or {}
  local yield = opts.yield or function() end
  local bgR, bgG, bgB = (opts.bg or { 22, 20, 43 })[1], (opts.bg or { 22, 20, 43 })[2], (opts.bg or { 22, 20, 43 })[3]
  if not png.isPNG(data) then return nil, "That isn't a PNG image" end
  local pos = 9
  local W, H, depth, ctype, interlace
  local plte, trns = nil, nil
  local idat = {}
  while pos <= #data do
    local clen = u32(data, pos)
    local ctyp = data:sub(pos + 4, pos + 7)
    local body = data:sub(pos + 8, pos + 7 + clen)
    if ctyp == "IHDR" then
      W, H = u32(body, 1), u32(body, 5)
      depth, ctype, interlace = byte(body, 9), byte(body, 10), byte(body, 13)
    elseif ctyp == "PLTE" then plte = body
    elseif ctyp == "tRNS" then trns = body
    elseif ctyp == "IDAT" then idat[#idat + 1] = body
    elseif ctyp == "IEND" then break end
    pos = pos + 12 + clen
  end
  if not W then return nil, "The PNG has no header" end
  if interlace ~= 0 then return nil, "Interlaced PNGs aren't supported (save it again without interlacing)" end
  local channels = ({ [0] = 1, [2] = 3, [3] = 1, [4] = 2, [6] = 4 })[ctype]
  if not channels then return nil, "Unknown PNG colour type" end
  local bpp = math.max(1, math.floor(channels * depth / 8))   -- bytes per pixel, for filtering
  local stride = math.ceil(W * channels * depth / 8)          -- bytes per row
  local zdata = table.concat(idat)

  -- the size to shrink to, keeping the shape
  local scale = math.min(tw / W, th / H, 1)
  local ow, oh = math.max(1, math.floor(W * scale + 0.5)), math.max(1, math.floor(H * scale + 0.5))
  local sr, sg, sb, sn = {}, {}, {}, {}
  for i = 1, ow * oh do sr[i], sg[i], sb[i], sn[i] = 0, 0, 0, 0 end
  local colOut = {}
  for x = 0, W - 1 do colOut[x] = math.min(ow - 1, math.floor(x * ow / W)) end

  local prev, cur = {}, {}
  for i = 1, stride do prev[i] = 0 end
  local row, inRow, filter = 0, -1, 0  -- inRow -1: next byte is the filter type
  local maxv = lshift(1, depth) - 1

  local function sample(i)
    -- value of sample i (0-based) in the current row, for depths below 8
    if depth == 8 then return cur[i + 1] end
    if depth == 16 then return cur[i * 2 + 1] end
    local bitpos = i * depth
    local b = cur[math.floor(bitpos / 8) + 1]
    local shift = 8 - depth - (bitpos % 8)
    return band(rshift(b, shift), maxv)
  end

  local function finishRow()
    local oy = math.min(oh - 1, math.floor(row * oh / H))
    local base = oy * ow
    for x = 0, W - 1 do
      local r, g, b, a
      if ctype == 2 then
        r, g, b, a = sample(x * 3), sample(x * 3 + 1), sample(x * 3 + 2), 255
      elseif ctype == 6 then
        r, g, b, a = sample(x * 4), sample(x * 4 + 1), sample(x * 4 + 2), sample(x * 4 + 3)
      elseif ctype == 0 then
        local v = sample(x)
        if depth < 8 then v = math.floor(v * 255 / maxv) end
        r, g, b, a = v, v, v, 255
      elseif ctype == 4 then
        local v = sample(x * 2)
        r, g, b, a = v, v, v, sample(x * 2 + 1)
      else -- palette
        local p = sample(x)
        r, g, b = byte(plte, p * 3 + 1) or 0, byte(plte, p * 3 + 2) or 0, byte(plte, p * 3 + 3) or 0
        a = trns and byte(trns, p + 1) or 255
      end
      if a < 255 then
        r = math.floor((r * a + bgR * (255 - a)) / 255)
        g = math.floor((g * a + bgG * (255 - a)) / 255)
        b = math.floor((b * a + bgB * (255 - a)) / 255)
      end
      local k = base + colOut[x] + 1
      sr[k] = sr[k] + r; sg[k] = sg[k] + g; sb[k] = sb[k] + b; sn[k] = sn[k] + 1
    end
    prev, cur = cur, prev
    row = row + 1
    if row % 8 == 0 then yield(row / H) end
  end

  local function sink(v)
    if row >= H then return end
    if inRow < 0 then
      filter = v
      inRow = 0
      return
    end
    inRow = inRow + 1
    local i = inRow
    local a = i > bpp and cur[i - bpp] or 0
    local up = prev[i]
    if filter == 1 then v = band(v + a, 255)
    elseif filter == 2 then v = band(v + up, 255)
    elseif filter == 3 then v = band(v + math.floor((a + up) / 2), 255)
    elseif filter == 4 then
      local c = i > bpp and prev[i - bpp] or 0
      local p = a + up - c
      local pa, pb, pc = math.abs(p - a), math.abs(p - up), math.abs(p - c)
      local pr = (pa <= pb and pa <= pc) and a or (pb <= pc and up or c)
      v = band(v + pr, 255)
    end
    cur[i] = v
    if inRow == stride then
      finishRow()
      inRow = -1
    end
  end

  -- zlib wrapper: 2 header bytes, then deflate
  local ok, err = pcall(inflate, zdata, 3, sink, function() yield(row / H) end)
  if not ok then return nil, err end
  for i = 1, ow * oh do
    local n = sn[i]
    if n > 0 then sr[i], sg[i], sb[i] = sr[i] / n, sg[i] / n, sb[i] / n
    else sr[i], sg[i], sb[i] = bgR, bgG, bgB end
  end
  return ow, oh, sr, sg, sb
end

return png
]=] },
  { path = "hollow/lib/questbook.lua", data = [[
-- HollowOS quest book: a modpack's Ember's Questing quests (converted by tools/questbook.py and put
-- on GitHub), read one chapter at a time and kept in memory. Progress is kept by HollowOS, per book,
-- and shared with the other computers on your network.
-- Use: local qb = dofile("/hollow/lib/questbook.lua")(hollow)
-- Made once and kept on the hollow table, so the Quests app and the monitor board share it.
return function(hollow)
if hollow.questbook then return hollow.questbook end

local cfg = hollow.config
cfg.quests = cfg.quests or {}
local qc = cfg.quests
local DEFAULT = "https://raw.githubusercontent.com/Darkmoon-Hollow-Development/HollowOS/main/questbooks/chevron_ten/"
qc.url = qc.url or DEFAULT
qc.done = qc.done or {}

local qb = { index = nil, chapters = {}, err = nil, DEFAULT = DEFAULT }
hollow.questbook = qb

local function key() return qc.url end
local function doneSet()
  qc.done[key()] = qc.done[key()] or {}
  return qc.done[key()]
end

local function get(url)
  if not http then return nil, "HTTP is turned off for computers on this server" end
  local ok, res, e = pcall(http.get, { url = url .. "?t=" .. math.floor(os.epoch("utc") / 60000), binary = true })
  if not ok or not res then return nil, tostring(e or res or "no answer") end
  local body = res.readAll()
  res.close()
  return body
end

local function parse(body)
  body = (body or ""):gsub("^%-%-[^\n]*\n", "")
  local t = textutils.unserialize(body)
  if type(t) ~= "table" then return nil end
  return t
end

-- The book's chapter list (downloaded once)
function qb.loadIndex(force)
  if qb.index and not force then return qb.index end
  local body, e = get(qc.url .. "index.lua")
  if not body then qb.err = "Couldn't download the quest book: " .. tostring(e); return nil end
  local t = parse(body)
  if not t or type(t.chapters) ~= "table" then qb.err = "That isn't a HollowOS quest book (index.lua)"; return nil end
  qb.index, qb.err = t, nil
  if force then qb.chapters = {} end
  return t
end

function qb.chapter(id)
  if qb.chapters[id] then return qb.chapters[id] end
  local body, e = get(qc.url .. id .. ".lua")
  if not body then qb.err = "Couldn't download the chapter: " .. tostring(e); return nil end
  local t = parse(body)
  if not t or type(t.quests) ~= "table" then qb.err = "That chapter file is broken"; return nil end
  t.byId = {}
  for _, q in ipairs(t.quests) do t.byId[q.id] = q; q.chapter = id end
  qb.chapters[id] = t
  return t
end

function qb.setBook(url)
  if url:sub(-1) ~= "/" then url = url .. "/" end
  qc.url = url
  hollow.saveConfig()
  qb.index, qb.chapters = nil, {}
end

-- Progress ----------------------------------------------------------------------

function qb.isDone(chapterId, questId)
  local d = doneSet()[chapterId]
  return d ~= nil and d[questId] == true
end
-- done in any chapter (dependencies can point at another chapter's quest)
function qb.doneAnywhere(questId)
  for _, d in pairs(doneSet()) do if d[questId] then return true end end
  return false
end

function qb.setDone(chapterId, questId, done, fromNetwork)
  local set = doneSet()
  set[chapterId] = set[chapterId] or {}
  set[chapterId][questId] = done or nil
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
  -- tell the rest of the network (same book), so a team shares progress
  if not fromNetwork and hollow.net and hollow.net.quest then pcall(hollow.net.quest, key(), chapterId, questId, done) end
end

-- called by the network service when another computer ticks a quest
function qb.remote(book, chapterId, questId, done)
  if book ~= key() then return end
  qb.setDone(chapterId, questId, done, true)
end

function qb.doneCount(chapterId)
  local n = 0
  for _ in pairs(doneSet()[chapterId] or {}) do n = n + 1 end
  return n
end

function qb.total()
  local done, all = 0, 0
  for _, c in ipairs((qb.index and qb.index.chapters) or {}) do
    all = all + (c.count or 0)
    done = done + math.min(c.count or 0, qb.doneCount(c.id))
  end
  return done, all
end

-- Pins: quests you're keeping an eye on, as "chapter/quest" ------------------------
qc.pins = qc.pins or {}
local function pinSet()
  qc.pins[key()] = qc.pins[key()] or {}
  return qc.pins[key()]
end
function qb.isPinned(q) return pinSet()[q.chapter .. "/" .. q.id] == true end
function qb.togglePin(q)
  local set, k = pinSet(), q.chapter .. "/" .. q.id
  set[k] = (not set[k]) or nil
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
end
-- pinned quests (loads their chapters); done ones drop off the end
function qb.pinned()
  local out = {}
  for k in pairs(pinSet()) do
    local ch, id = k:match("^([^/]+)/(.+)$")
    local c = ch and qb.chapter(ch)
    if c and c.byId[id] then out[#out + 1] = c.byId[id] end
  end
  table.sort(out, function(a, b)
    local da, db = qb.isDone(a.chapter, a.id), qb.isDone(b.chapter, b.id)
    if da ~= db then return db end
    return a.title < b.title
  end)
  return out
end

-- Every chapter (downloads the ones not loaded yet; tick(i, n) shows progress)
function qb.loadAll(tick)
  for i, c in ipairs((qb.index and qb.index.chapters) or {}) do
    if tick then tick(i, #qb.index.chapters) end
    qb.chapter(c.id)
  end
end

-- Quests whose title, description or task items mention the text
function qb.find(text)
  text = text:lower()
  local out = {}
  for _, c in ipairs((qb.index and qb.index.chapters) or {}) do
    local ch = qb.chapters[c.id]
    for _, q in ipairs(ch and ch.quests or {}) do
      local hay = q.title:lower() .. " " .. table.concat(q.desc or {}, " "):lower()
      for _, t in ipairs(q.tasks or {}) do hay = hay .. " " .. tostring(t.item or t.block or t.entity or t.adv or ""):lower() end
      if hay:find(text, 1, true) then out[#out + 1] = q end
    end
  end
  return out
end

-- Import from Ember's Questing ---------------------------------------------------
-- The mod keeps everyone's progress in the world's data/embersquesting_progress.dat (gzip + NBT).
-- HollowOS can read a copy of that file: dragged onto the computer's screen, or put in its folder.

local function gunzip(data, tick)
  if data:byte(1) ~= 0x1f or data:byte(2) ~= 0x8b then return data end
  local band = bit32.band
  local flg, pos = data:byte(4), 11
  if band(flg, 4) ~= 0 then pos = pos + 2 + data:byte(pos) + data:byte(pos + 1) * 256 end
  if band(flg, 8) ~= 0 then pos = data:find("\0", pos, true) + 1 end
  if band(flg, 16) ~= 0 then pos = data:find("\0", pos, true) + 1 end
  if band(flg, 2) ~= 0 then pos = pos + 2 end
  local png = dofile("/hollow/lib/png.lua")
  local parts, buf, n = {}, {}, 0
  png.inflate(data, pos, function(b)
    n = n + 1
    buf[n] = string.char(b)
    if n >= 4096 then parts[#parts + 1] = table.concat(buf); buf, n = {}, 0 end
  end, tick or function() end)
  parts[#parts + 1] = table.concat(buf, "", 1, n)
  return table.concat(parts)
end

-- A small NBT reader: compounds become tables, lists become arrays; numbers we don't need are skipped
local function readNBT(s)
  local pos = 1
  local function u8() local b = s:byte(pos); pos = pos + 1; return b end
  local function u16() local a, b = s:byte(pos, pos + 1); pos = pos + 2; return a * 256 + b end
  local function i32()
    local a, b, c, d = s:byte(pos, pos + 3); pos = pos + 4
    local v = ((a * 256 + b) * 256 + c) * 256 + d
    if v >= 2147483648 then v = v - 4294967296 end
    return v
  end
  local function str() local l = u16(); local v = s:sub(pos, pos + l - 1); pos = pos + l; return v end
  local payload
  payload = function(t)
    if t == 1 then local v = u8(); return v >= 128 and v - 256 or v
    elseif t == 2 then local v = u16(); return v >= 32768 and v - 65536 or v
    elseif t == 3 then return i32()
    elseif t == 4 then pos = pos + 8; return 0
    elseif t == 5 then pos = pos + 4; return 0
    elseif t == 6 then pos = pos + 8; return 0
    elseif t == 7 then local n = i32(); pos = pos + n; return {}
    elseif t == 8 then return str()
    elseif t == 9 then
      local et, n = u8(), i32()
      local out = {}
      for i = 1, n do out[i] = payload(et) end
      return out
    elseif t == 10 then
      local out = {}
      while true do
        local tt = u8()
        if tt == 0 or tt == nil then return out end
        local k = str()
        out[k] = payload(tt)
      end
    elseif t == 11 then local n = i32(); pos = pos + 4 * n; return {}
    elseif t == 12 then local n = i32(); pos = pos + 8 * n; return {}
    end
    error("not an NBT file")
  end
  local t = u8()
  str()
  return payload(t)
end

-- Read embersquesting_progress.dat. Returns a list of { owner = uuid, quests = { "chapter/quest", ... } },
-- most quests first, or nil and a reason.
function qb.readProgress(data, tick)
  local ok, raw = pcall(gunzip, data, tick)
  if not ok then return nil, "That file isn't Ember's Questing progress (it didn't unzip)" end
  local ok2, root = pcall(readNBT, raw)
  if not ok2 or type(root) ~= "table" then return nil, "That file isn't Ember's Questing progress" end
  local owners = (root.data or root).owners
  if type(owners) ~= "table" then return nil, "No quest progress in that file" end
  local out = {}
  for uuid, o in pairs(owners) do
    local list = {}
    for id, q in pairs((type(o) == "table" and o.quests) or {}) do
      if type(q) == "table" and (q.completed == 1 or (q.completions or 0) > 0) then list[#list + 1] = id end
    end
    if #list > 0 then out[#out + 1] = { owner = uuid, quests = list } end
  end
  table.sort(out, function(a, b) return #a.quests > #b.quests end)
  if #out == 0 then return nil, "Nobody has finished a quest in that file yet" end
  return out
end

-- Mark a list of "chapter/quest" ids done; returns how many were new. Shares them in one go.
function qb.importDone(list)
  local set = doneSet()
  local new, shared = 0, {}
  for _, id in ipairs(list) do
    local ch, q = id:match("^([^/]+)/(.+)$")
    if ch then
      set[ch] = set[ch] or {}
      if not set[ch][q] then set[ch][q] = true; new = new + 1 end
      shared[#shared + 1] = id
    end
  end
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
  if hollow.net and hollow.net.questBulk then pcall(hollow.net.questBulk, key(), shared) end
  return new
end
function qb.remoteBulk(book, list)
  if book ~= key() then return end
  local set = doneSet()
  for _, id in ipairs(list) do
    local ch, q = tostring(id):match("^([^/]+)/(.+)$")
    if ch then set[ch] = set[ch] or {}; set[ch][q] = true end
  end
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
end

-- Names and tasks ---------------------------------------------------------------

function qb.pretty(id)
  id = tostring(id or "?")
  local rs = hollow.storage
  if rs and rs.byName and rs.byName[id] then return rs.byName[id].label end
  local last = id:match("([^:/]+)$") or id
  last = last:gsub("_", " ")
  return (last:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

-- How many of an item storage has (nil when there's no storage to look in)
local function inStorage(item)
  local rs = hollow.storage
  if not rs or rs.err or not rs.byName or not rs.updated then return nil end
  return rs.amount(item)
end

-- One line describing a task, and whether HollowOS can see it's done (true/false/nil = can't tell)
function qb.task(t)
  local n = t.n or 1
  local cnt = n > 1 and (n .. " x ") or ""
  if t.t == "item" then
    local have = inStorage(t.item)
    local line = "Get " .. cnt .. qb.pretty(t.item)
    if have then return line .. " (" .. math.min(have, n) .. "/" .. n .. " in storage)", have >= n end
    return line, nil
  elseif t.t == "craft" then return "Craft " .. cnt .. qb.pretty(t.item), nil
  elseif t.t == "advancement" then return "Advancement: " .. qb.pretty(t.adv), nil
  elseif t.t == "place_block" then return "Place " .. cnt .. qb.pretty(t.block), nil
  elseif t.t == "kill" then return "Defeat " .. cnt .. qb.pretty(t.entity), nil
  elseif t.t == "observe" then return "Look at " .. qb.pretty(t.block), nil
  elseif t.t == "location" then
    if t.structure then return "Find " .. qb.pretty(t.structure), nil end
    if t.biome then return "Visit " .. qb.pretty(t.biome), nil end
    if t.dimension then return "Go to " .. qb.pretty(t.dimension), nil end
    return "Go somewhere", nil
  end
  return tostring(t.t), nil
end

function qb.reward(r)
  if r.t == "xp" then return r.n .. " XP" end
  if r.t == "item" then return (r.n > 1 and (r.n .. " x ") or "") .. qb.pretty(r.item) end
  return "?"
end

-- "done", "ready" (every task looks done from storage), "open" or "locked"
function qb.status(q)
  if qb.isDone(q.chapter, q.id) then return "done" end
  for _, d in ipairs(q.deps or {}) do if not qb.doneAnywhere(d) then return "locked" end end
  if q.any and #q.any > 0 then
    local ok = false
    for _, d in ipairs(q.any) do if qb.doneAnywhere(d) then ok = true end end
    if not ok then return "locked" end
  end
  local all, seen = true, false
  for _, t in ipairs(q.tasks or {}) do
    local _, ok = qb.task(t)
    if ok == nil or ok == false then all = false end
    seen = true
  end
  if seen and all then return "ready" end
  return "open"
end

-- The next quests to do in a loaded chapter (ready first, then open), at most n
function qb.next(chapterId, n)
  local c = qb.chapters[chapterId]
  if not c then return {} end
  local ready, open = {}, {}
  for _, q in ipairs(c.quests) do
    local s = qb.status(q)
    if s == "ready" then ready[#ready + 1] = q elseif s == "open" and not q.optional then open[#open + 1] = q end
  end
  for _, q in ipairs(open) do ready[#ready + 1] = q end
  while #ready > (n or 5) do table.remove(ready) end
  return ready
end

return qb
end
]] },
  { path = "hollow/lib/radarscope.lua", data = [[
-- HollowOS radar scope: draws Create: Radars contacts on a round screen, north up.
-- scope.draw(x, y, w, h, opts) draws on the current terminal and returns the blips' screen spots.
-- opts: tracks (list), range (blocks), sweep (degrees, or nil to animate), selected (track id),
--       filter ({ [category] = false } hides it), theme, ui.

local scope = {}

scope.COLOURS = {
  PLAYER = colors.white, HOSTILE = colors.red, MOB = colors.orange, ANIMAL = colors.lime,
  VS2 = colors.cyan, PROJECTILE = colors.yellow, CONTRAPTION = colors.magenta, ITEM = colors.lightGray, MISC = colors.gray,
}
scope.LETTERS = {
  PLAYER = "P", HOSTILE = "H", MOB = "M", ANIMAL = "a", VS2 = "S", PROJECTILE = "*", CONTRAPTION = "C", ITEM = ".", MISC = "?",
}

local animated = 0

function scope.draw(x0, y0, w, h, opts)
  local theme, ui = opts.theme, opts.ui
  local bg = colors.black
  ui.fill(x0, y0, w, h, bg)
  -- characters are about 2:3, so the circle is wider in characters than it is tall
  local ry = (h - 1) / 2
  local rx = math.min((w - 1) / 2, ry * 1.5)
  ry = rx / 1.5
  local cx, cy = x0 + (w - 1) / 2, y0 + (h - 1) / 2
  local range = math.max(1, opts.range or 64)
  local function put(px, py, ch, fg)
    px, py = math.floor(px + 0.5), math.floor(py + 0.5)
    if px >= x0 and px < x0 + w and py >= y0 and py < y0 + h then ui.text(px, py, ch, fg, bg) end
  end
  -- rings at a third, two thirds and the full range
  for _, k in ipairs({ 1 / 3, 2 / 3, 1 }) do
    local steps = math.max(24, math.floor(rx * k * 8))
    for s = 0, steps - 1 do
      local a = s / steps * math.pi * 2
      put(cx + math.sin(a) * rx * k, cy - math.cos(a) * ry * k, ".", colors.green)
    end
  end
  -- cross hairs
  for i = -math.floor(rx), math.floor(rx) do if i ~= 0 then put(cx + i, cy, "-", colors.gray) end end
  for i = -math.floor(ry), math.floor(ry) do if i ~= 0 then put(cx, cy + i, "|", colors.gray) end end
  -- the perimeter ring, if one is set
  if opts.zone and opts.zone > 0 and opts.zone < range then
    local k = opts.zone / range
    local steps = math.max(24, math.floor(rx * k * 8))
    for s = 0, steps - 1 do
      local a = s / steps * math.pi * 2
      put(cx + math.sin(a) * rx * k, cy - math.cos(a) * ry * k, "\7", colors.red)
    end
  end
  put(cx, cy - ry, "N", colors.lime)
  put(cx + rx, cy, "E", colors.green); put(cx, cy + ry, "S", colors.green); put(cx - rx, cy, "W", colors.green)
  -- the sweep: the radar's real angle if it has one, or a turning line
  local sweep = opts.sweep
  if not sweep then animated = (animated + 9) % 360; sweep = animated end
  local sa = math.rad(sweep)
  for s = 1, math.floor(rx) do
    local f = s / rx
    put(cx + math.sin(sa) * rx * f, cy - math.cos(sa) * ry * f, s % 2 == 0 and "+" or "\7", colors.lime)
  end
  put(cx, cy, "@", colors.white)
  -- range labels
  local lbl = math.floor(range) .. "m"
  if w > #lbl + 2 then ui.text(x0 + w - #lbl, y0 + h - 1, lbl, colors.green, bg) end
  -- contacts
  local spots = {}
  for _, t in ipairs(opts.tracks or {}) do
    if not (opts.filter and opts.filter[t.category] == false) and t.dist then
      local f = math.min(1, t.dist / range)
      local a = math.rad(t.bearing or 0)
      local px, py = cx + math.sin(a) * rx * f, cy - math.cos(a) * ry * f
      local sel = opts.selected == t.id
      local col = scope.COLOURS[t.category] or colors.white
      local ch = scope.LETTERS[t.category] or "?"
      px, py = math.floor(px + 0.5), math.floor(py + 0.5)
      if px >= x0 and px < x0 + w and py >= y0 and py < y0 + h then
        if sel then ui.text(px, py, ch, colors.black, col)
        else ui.text(px, py, ch, col, bg) end
        spots[#spots + 1] = { id = t.id, x = px, y = py }
      end
    end
  end
  return spots
end

return scope
]] },
  { path = "hollow/lib/screenbuf.lua", data = [[
-- HollowOS screen buffer: stops flicker.
-- Everything is drawn into an invisible window, and the real screen is updated in one go
-- (only when something actually changed) by calling flush(). So the screen never shows a
-- half-drawn frame, like an app that has just cleared itself and not drawn the rest yet.
local B = {}

function B.new(parent, x, y, w, h)
  if not w then w, h = parent.getSize() end
  local win = window.create(parent, x or 1, y or 1, w, h, false)
  local dirty = true
  local buf = {}
  for k, f in pairs(win) do buf[k] = f end
  for _, k in ipairs({ "write", "blit", "clear", "clearLine", "scroll", "setPaletteColour", "setPaletteColor",
      "setCursorColour", "setCursorColor" }) do
    local f = win[k]
    if f then buf[k] = function(...) dirty = true; return f(...) end end
  end
  local cx, cy, cb
  local setPos, setBlink = win.setCursorPos, win.setCursorBlink
  function buf.setCursorPos(a, b)
    if a ~= cx or b ~= cy then cx, cy = a, b; dirty = true end
    return setPos(a, b)
  end
  function buf.setCursorBlink(b)
    if b ~= cb then cb = b; dirty = true end
    return setBlink(b)
  end
  -- copy what changed onto the real screen
  function buf.flush(force)
    if dirty or force then
      dirty = false
      win.setVisible(true)
      win.setVisible(false)
    end
  end
  function buf.isDirty() return dirty end
  function buf.raw() return win end
  return buf
end

return B
]] },
  { path = "hollow/lib/sha256.lua", data = [[
-- Pure-Lua SHA-256 (uses CC: Tweaked's bit32). Used to store passwords as salted hashes.

local band, bxor, bnot = bit32.band, bit32.bxor, bit32.bnot
local rrot, rshift = bit32.rrotate, bit32.rshift
local MOD = 4294967296

local K = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function pad(msg)
  local len = #msg
  local zeros = (64 - (len + 9) % 64) % 64
  local bits = len * 8
  local tail = {}
  for i = 7, 0, -1 do tail[#tail + 1] = string.char(math.floor(bits / 2 ^ (8 * i)) % 256) end
  return msg .. "\128" .. string.rep("\0", zeros) .. table.concat(tail)
end

local function sha256(msg)
  msg = pad(msg)
  local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
  local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
  local w = {}
  for chunk = 1, #msg, 64 do
    for i = 0, 15 do
      local a, b, c, d = msg:byte(chunk + i * 4, chunk + i * 4 + 3)
      w[i + 1] = ((a * 256 + b) * 256 + c) * 256 + d
    end
    for j = 17, 64 do
      local x, y = w[j - 15], w[j - 2]
      local s0 = bxor(rrot(x, 7), rrot(x, 18), rshift(x, 3))
      local s1 = bxor(rrot(y, 17), rrot(y, 19), rshift(y, 10))
      w[j] = (w[j - 16] + s0 + w[j - 7] + s1) % MOD
    end
    local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
    for j = 1, 64 do
      local S1 = bxor(rrot(e, 6), rrot(e, 11), rrot(e, 25))
      local ch = bxor(band(e, f), band(bnot(e), g))
      local t1 = (h + S1 + ch + K[j] + w[j]) % MOD
      local S0 = bxor(rrot(a, 2), rrot(a, 13), rrot(a, 22))
      local maj = bxor(band(a, b), band(a, c), band(b, c))
      local t2 = (S0 + maj) % MOD
      h, g, f, e, d, c, b, a = g, f, e, (d + t1) % MOD, c, b, a, (t1 + t2) % MOD
    end
    h0, h1, h2, h3 = (h0 + a) % MOD, (h1 + b) % MOD, (h2 + c) % MOD, (h3 + d) % MOD
    h4, h5, h6, h7 = (h4 + e) % MOD, (h5 + f) % MOD, (h6 + g) % MOD, (h7 + h) % MOD
  end
  return string.format("%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
end

return sha256
]] },
  { path = "hollow/lib/terrain.lua", data = [[
-- HollowOS terrain: what the ground looks like from above, for the Map. Filled in by Advanced
-- Peripherals Geo Scanners (on this computer, on other HollowOS computers, and on turtles), one
-- 16x16 chunk at a time, and shared over rednet. Each chunk is 256 blit colours, row by row
-- (z, then x); a space is a column nobody has scanned yet.
-- Use: local terrain = dofile("/hollow/lib/terrain.lua")(hollow)
return function(hollow)
if hollow.terrain then return hollow.terrain end

local T = { chunks = {}, dirty = false, count = 0, ov = nil }
-- ov: a coarser map imported from Xaero's World Map or JourneyMap: { res = blocks per cell, dim, tiles = { ["rx,rz"] = string } },
-- one 512x512-block region per tile, (512/res)^2 colours. Scanned chunks are drawn over it.
hollow.terrain = T
local FILE = "/hollow/data/terrain.db"
local MAX_CHUNKS = 400 -- about 110K on disk at most

-- Block -> colour (blit). Only colours HollowOS's themes leave alone are used for the land, so a
-- map looks the same in every colour scheme.
local RULES = {
  { "lava", "1" }, { "water", "9" }, { "kelp", "9" }, { "seagrass", "9" }, { "bubble_column", "9" },
  { "blue_ice", "3" }, { "packed_ice", "3" }, { "ice", "3" },
  { "powder_snow", "0" }, { "snow", "0" },
  { "red_sand", "1" }, { "terracotta", "1" }, { "sandstone", "4" }, { "sand", "4" }, { "end_stone", "4" },
  { "maple_leaves", "e" }, { "leaves", "d" }, { "vine", "d" }, { "cactus", "d" }, { "lily_pad", "d" },
  { "grass_block", "5" }, { "moss", "5" }, { "mycelium", "a" }, { "grass", "5" }, { "fern", "5" }, { "flower", "5" },
  { "farmland", "c" }, { "podzol", "c" }, { "dirt", "c" }, { "mud", "c" }, { "rooted", "c" },
  { "log", "c" }, { "wood", "c" }, { "planks", "c" }, { "stripped", "c" }, { "crop", "5" }, { "wheat", "4" },
  { "netherrack", "e" }, { "nether_wart", "e" }, { "crimson", "e" }, { "warped", "9" }, { "magma", "1" },
  { "soul", "c" }, { "basalt", "7" }, { "blackstone", "7" }, { "obsidian", "7" }, { "deepslate", "7" },
  { "clay", "8" }, { "gravel", "8" }, { "stone", "8" }, { "andesite", "8" }, { "diorite", "8" },
  { "granite", "8" }, { "cobble", "8" }, { "tuff", "8" }, { "calcite", "0" }, { "ore", "8" },
  { "glass", "3" },
}
local DYES = { white = "0", orange = "1", magenta = "2", light_blue = "3", yellow = "4", lime = "5", pink = "6",
  gray = "7", light_gray = "8", cyan = "9", purple = "a", blue = "b", brown = "c", green = "d", red = "e", black = "f" }
local DYE_ORDER = { "light_gray", "light_blue", "white", "orange", "magenta", "yellow", "lime", "pink", "gray",
  "cyan", "purple", "blue", "brown", "green", "red", "black" }
local SKIP = { ["minecraft:air"] = true, ["minecraft:cave_air"] = true, ["minecraft:void_air"] = true,
  ["minecraft:light"] = true, ["minecraft:barrier"] = true, ["minecraft:structure_void"] = true }

local cache = {}
function T.colourOf(name)
  if cache[name] then return cache[name] end
  local n = name:lower():gsub("^[^:]+:", "")
  local out = nil
  -- dyed blocks (wool, concrete, terracotta, glass...) take their dye's colour
  for _, dye in ipairs(DYE_ORDER) do
    if n:sub(1, #dye + 1) == dye .. "_" then out = DYES[dye]; break end
  end
  if not out then
    for _, r in ipairs(RULES) do
      if r[2] and n:find(r[1], 1, true) then out = r[2]; break end
    end
  end
  out = out or "7" -- anything else: built things, mostly
  cache[name] = out
  return out
end

local function key(dim, cx, cz) return (dim or "minecraft:overworld") .. "|" .. cx .. "," .. cz end
local BLANK = string.rep(" ", 256)

function T.load()
  local f = fs.open(FILE, "r")
  if not f then return end
  local t = textutils.unserialize(f.readAll() or "")
  f.close()
  if type(t) == "table" then
    T.chunks = t
    T.count = 0
    for _ in pairs(t) do T.count = T.count + 1 end
  end
end

function T.save()
  if not T.dirty then return end
  T.dirty = false
  local data = textutils.serialize(T.chunks, { compact = true })
  if fs.getFreeSpace("/hollow/data") < #data + 50000 and not fs.exists(FILE) then return end
  local f = fs.open(FILE, "w")
  if f then f.write(data); f.close() end
end

-- Keep the store small: drop the chunks farthest from (x, z)
local function trim(dim, x, z)
  if T.count <= MAX_CHUNKS then return end
  local list = {}
  for k in pairs(T.chunks) do
    local d, cx, cz = k:match("^(.-)|(%-?%d+),(%-?%d+)$")
    local dist = (d == dim) and ((tonumber(cx) * 16 - x) ^ 2 + (tonumber(cz) * 16 - z) ^ 2) or math.huge
    list[#list + 1] = { k = k, d = dist }
  end
  table.sort(list, function(a, b) return a.d > b.d end)
  for i = 1, T.count - MAX_CHUNKS do T.chunks[list[i].k] = nil end
  T.count = MAX_CHUNKS
end

local function fromOverview(dim, x, z)
  local ov = T.ov
  if not ov or (ov.dim or "minecraft:overworld") ~= (dim or "minecraft:overworld") then return nil end
  local rx, rz = math.floor(x / 512), math.floor(z / 512)
  local tile = ov.tiles[rx .. "," .. rz]
  if not tile then return nil end
  local n = 512 / ov.res
  local i = math.floor((z - rz * 512) / ov.res) * n + math.floor((x - rx * 512) / ov.res) + 1
  local ch = tile:sub(i, i)
  if ch == " " or ch == "" then return nil end
  return ch
end

-- The colour at world x, z (nil when unknown)
function T.at(dim, x, z)
  x, z = math.floor(x), math.floor(z)
  local cx, cz = math.floor(x / 16), math.floor(z / 16)
  local c = T.chunks[key(dim, cx, cz)]
  if c then
    local i = (z - cz * 16) * 16 + (x - cx * 16) + 1
    local ch = c:sub(i, i)
    if ch ~= " " then return ch end
  end
  return fromOverview(dim, x, z)
end

function T.known() return T.count > 0 or T.ov ~= nil end

-- Import a map made by tools/journeymap.py (a .hmap file). Returns the number of regions, or nil and why.
local OVFILE = "/hollow/data/overview.hmap"
local function decode(rle)
  local out = {}
  for ch, n in rle:gmatch("(.)(%d+),") do out[#out + 1] = string.rep(ch, tonumber(n)) end
  return table.concat(out)
end
function T.loadOverview(text, keep)
  local t = textutils.unserialize(text or "")
  if type(t) ~= "table" or t.format ~= "hollow-map" or type(t.tiles) ~= "table" then return nil, "That isn't a HollowOS map file (.hmap)" end
  local tiles, n = {}, 0
  for k, rle in pairs(t.tiles) do tiles[k] = decode(rle); n = n + 1 end
  T.ov = { res = t.res or 8, dim = t.dim, tiles = tiles, name = t.name }
  if keep then
    local dir = dofile("/hollow/lib/disks.lua").place("data", #text, false) or "/hollow/data"
    local path = dir .. "/overview.hmap"
    if hollow.config.map and hollow.config.map.overview and fs.exists(hollow.config.map.overview) then fs.delete(hollow.config.map.overview) end
    local f = fs.open(path, "w")
    if f then f.write(text); f.close() end
    hollow.config.map = hollow.config.map or {}
    hollow.config.map.overview = path
    hollow.saveConfig()
  end
  os.queueEvent("hollow_map")
  return n
end
function T.dropOverview()
  local p = hollow.config.map and hollow.config.map.overview
  if p and fs.exists(p) then fs.delete(p) end
  if hollow.config.map then hollow.config.map.overview = nil; hollow.saveConfig() end
  T.ov = nil
  os.queueEvent("hollow_map")
end

-- Put columns in: cols = { [x .. "," .. z] = blit colour } in world coordinates.
-- Returns the keys of the chunks that changed, for sharing.
function T.put(dim, cols)
  local byChunk = {}
  for k, col in pairs(cols) do
    local x, z = k:match("^(%-?%d+),(%-?%d+)$")
    x, z = tonumber(x), tonumber(z)
    local cx, cz = math.floor(x / 16), math.floor(z / 16)
    local ck = key(dim, cx, cz)
    byChunk[ck] = byChunk[ck] or {}
    byChunk[ck][(z - cz * 16) * 16 + (x - cx * 16) + 1] = col
  end
  local changed = {}
  local lx, lz = 0, 0
  for ck, set in pairs(byChunk) do
    local old = T.chunks[ck]
    if not old then T.count = T.count + 1 end
    local t = {}
    local src = old or BLANK
    for i = 1, 256 do t[i] = set[i] or src:sub(i, i) end
    local new = table.concat(t)
    if new ~= old then T.chunks[ck] = new; changed[#changed + 1] = ck; T.dirty = true end
    local _, cx, cz = ck:match("^(.-)|(%-?%d+),(%-?%d+)$")
    lx, lz = tonumber(cx) * 16, tonumber(cz) * 16
  end
  trim(dim, lx, lz)
  if #changed > 0 then os.queueEvent("hollow_map") end
  return changed
end

-- A Geo Scanner's scan(radius) result, taken at world position (ox, oy, oz): the highest solid
-- block in each column becomes that column's colour.
function T.fromScan(dim, ox, oy, oz, blocks)
  local top = {}
  for _, b in ipairs(blocks or {}) do
    if type(b) == "table" and b.name and not SKIP[b.name] then
      local k = (ox + b.x) .. "," .. (oz + b.z)
      local t = top[k]
      if not t or b.y > t.y then top[k] = { y = b.y, name = b.name } end
    end
  end
  local cols = {}
  for k, t in pairs(top) do cols[k] = T.colourOf(t.name) end
  return T.put(dim, cols)
end

-- Chunks by key, for sending to other computers
function T.pack(keys)
  local out = {}
  for _, k in ipairs(keys) do out[k] = T.chunks[k] end
  return out
end

-- Chunks from another computer: known columns overwrite, unknown ones keep ours
function T.merge(packed)
  local any = false
  for k, s in pairs(packed or {}) do
    if type(k) == "string" and type(s) == "string" and #s == 256 then
      local old = T.chunks[k]
      local new = s
      if old then
        local t = {}
        for i = 1, 256 do
          local c = s:sub(i, i)
          t[i] = (c == " ") and old:sub(i, i) or c
        end
        new = table.concat(t)
      else T.count = T.count + 1 end
      if new ~= old then T.chunks[k] = new; any = true; T.dirty = true end
    end
  end
  if any then os.queueEvent("hollow_map") end
  return any
end

function T.clear()
  T.chunks, T.count, T.dirty = {}, 0, true
  T.save()
  os.queueEvent("hollow_map")
end

T.load()
do
  local p = hollow.config.map and hollow.config.map.overview
  local f = p and fs.open(p, "r")
  if f then local text = f.readAll(); f.close(); pcall(T.loadOverview, text, false) end
end
return T
end
]] },
  { path = "hollow/lib/theme.lua", data = [[
-- HollowOS theme: the Darkmoon Hollow palette.
-- CC: Tweaked lets us remap all 16 terminal colours to any RGB value, so the
-- colour names below are just slots; the hex values are the real brand colours.

local theme = {}

theme.palette = {
  [colors.black]     = 0x16142B, -- hollow-900   deepest background
  [colors.gray]      = 0x2A2650, -- hollow-750   panels, cards
  [colors.blue]      = 0x3F257C, -- moonfire-900 top bar, headers
  [colors.purple]    = 0x8656F3, -- moonfire-500 primary accent
  [colors.magenta]   = 0xC93FB8, -- logo magenta alt accent
  [colors.lightBlue] = 0xBFD3FF, -- moonlight    secondary accent, the moon
  [colors.white]     = 0xF3F1FA, -- hollow-50    main text
  [colors.lightGray] = 0x9D97BB, -- hollow-300   dim text
  [colors.pink]      = 0xF0A6DC,
  [colors.cyan]      = 0x6FC9DB,
  [colors.green]     = 0x5CCB8A,
  [colors.lime]      = 0x9BE36A,
  [colors.yellow]    = 0xF4D35E,
  [colors.orange]    = 0xF39A4C,
  [colors.red]       = 0xEF5B6B,
  [colors.brown]     = 0x8A6A4F,
}

-- Roles used by the UI
theme.bg      = colors.black
theme.panel   = colors.gray
theme.bar     = colors.blue
theme.text    = colors.white
theme.dim     = colors.lightGray
theme.moon    = colors.lightBlue
theme.ok      = colors.green
theme.warn    = colors.orange
theme.err     = colors.red
theme.accent  = colors.purple
theme.onAccent = colors.white

theme.accents = {
  { id = "moonfire",  label = "Moonfire",  color = colors.purple,    on = colors.white },
  { id = "magenta",   label = "Magenta",   color = colors.magenta,   on = colors.white },
  { id = "moonlight", label = "Moonlight", color = colors.lightBlue, on = colors.black },
}

function theme.setAccent(id)
  for _, a in ipairs(theme.accents) do
    if a.id == id then
      theme.accent, theme.onAccent, theme.accentId = a.color, a.on, a.id
      return true
    end
  end
  theme.accent, theme.onAccent, theme.accentId = colors.purple, colors.white, "moonfire"
  return false
end

-- Colour schemes: change the base colours (and, for Light, which slots are background and text)
local BASE = {}
for c, hex in pairs(theme.palette) do BASE[c] = hex end
theme.schemes = {
  { id = "hollow",  label = "Darkmoon Hollow" },
  { id = "windows", label = "Windows blue", palette = {
      [colors.black] = 0x0B1A2E, [colors.gray] = 0x18324F, [colors.blue] = 0x07111F,
      [colors.lightGray] = 0x9DB2C9, [colors.lightBlue] = 0x7CC4FF, [colors.white] = 0xF2F6FB, [colors.purple] = 0x2F7FE0 } },
  { id = "dark",    label = "Dark", palette = {
      [colors.black] = 0x191919, [colors.gray] = 0x2C2C2C, [colors.blue] = 0x101010,
      [colors.lightGray] = 0x9E9E9E, [colors.lightBlue] = 0xCFE3FF, [colors.white] = 0xF0F0F0 } },
  { id = "light",   label = "Light", light = true, palette = {
      [colors.white] = 0xF3F4F6, [colors.black] = 0x1B1D22, [colors.gray] = 0xDCE1E8, [colors.blue] = 0xC3CDDA,
      [colors.lightGray] = 0x5B6270, [colors.lightBlue] = 0x1F5FBF } },
}
theme.schemeId = "hollow"

function theme.setScheme(id)
  local sc = theme.schemes[1]
  for _, s in ipairs(theme.schemes) do if s.id == id then sc = s end end
  for c, hex in pairs(BASE) do theme.palette[c] = hex end
  for c, hex in pairs(sc.palette or {}) do theme.palette[c] = hex end
  theme.schemeId = sc.id
  theme.light = sc.light or false
  if sc.light then
    -- Light: the white slot becomes the background and the black slot the text
    theme.bg, theme.text = colors.white, colors.black
  else
    theme.bg, theme.text = colors.black, colors.white
  end
end

function theme.apply(t)
  t = t or theme.screen or term.native()
  for c, hex in pairs(theme.palette) do t.setPaletteColour(c, hex) end
end

function theme.reset(t)
  t = t or theme.screen or term.native()
  for i = 0, 15 do
    local c = 2 ^ i
    t.setPaletteColour(c, term.nativePaletteColour(c))
  end
end

theme.setAccent("moonfire")
return theme
]] },
  { path = "hollow/lib/trash.lua", data = [[
-- HollowOS Recycle Bin: deleted files and folders go to a "hollow/trash" folder on the same drive
-- (so it doesn't take extra room), and can be put back. Emptied oldest-first when the computer is
-- short of room.
local T = {}

local function mountOf(path)
  path = "/" .. fs.combine(path, "")
  local m = path:match("^/(disk%d*)/") or path:match("^/(disk%d*)$")
  return m and ("/" .. m) or ""
end
local function binOf(path) return mountOf(path) .. "/hollow/trash" end
local function indexFile(bin) return bin .. "/index" end

local function load(bin)
  local f = fs.open(indexFile(bin), "r")
  if not f then return {} end
  local t = textutils.unserialize(f.readAll() or "") or {}
  f.close()
  return t
end
local function save(bin, list)
  if not fs.exists(bin) then fs.makeDir(bin) end
  local f = fs.open(indexFile(bin), "w")
  f.write(textutils.serialize(list))
  f.close()
end

local function sizeOf(p)
  if not fs.isDir(p) then return fs.getSize(p) end
  local n = 0
  for _, c in ipairs(fs.list(p)) do n = n + sizeOf(fs.combine(p, c)) end
  return n
end

-- every bin: the computer's, then each disk's
local function bins()
  local out = { "/hollow/trash" }
  for _, n in ipairs(fs.list("/")) do
    if n:match("^disk%d*$") and fs.isDir("/" .. n .. "/hollow/trash") then out[#out + 1] = "/" .. n .. "/hollow/trash" end
  end
  return out
end

-- Move a file or folder to the bin. Returns true, or false and why.
function T.put(path)
  path = "/" .. fs.combine(path, "")
  if not fs.exists(path) then return false, "It's not there" end
  if fs.isReadOnly(path) then return false, "That's read-only" end
  if path:match("/hollow/trash") then fs.delete(path); return true end
  local bin = binOf(path)
  if not fs.exists(bin) then fs.makeDir(bin) end
  local list = load(bin)
  local id = tostring(os.epoch("utc")) .. "_" .. fs.getName(path)
  local ok, err = pcall(fs.move, path, bin .. "/" .. id)
  if not ok then return false, tostring(err) end
  table.insert(list, 1, { id = id, from = path, name = fs.getName(path), size = sizeOf(bin .. "/" .. id),
    dir = fs.isDir(bin .. "/" .. id), time = textutils.formatTime(os.time(), false), day = os.day() })
  save(bin, list)
  os.queueEvent("hollow_trash")
  return true
end

-- everything in every bin, newest first: { id, from, name, size, dir, time, day, bin }
function T.list()
  local out = {}
  for _, bin in ipairs(bins()) do
    for _, e in ipairs(load(bin)) do
      if fs.exists(bin .. "/" .. e.id) then e.bin = bin; out[#out + 1] = e end
    end
  end
  table.sort(out, function(a, b) return a.id > b.id end)
  return out
end

local function drop(e)
  local list = load(e.bin)
  for i = #list, 1, -1 do if list[i].id == e.id then table.remove(list, i) end end
  save(e.bin, list)
end

-- Put it back where it was (or beside it, if that name is taken now)
function T.restore(e)
  local to = e.from
  local k = 2
  while fs.exists(to) do to = e.from:gsub("(%.?[^./]*)$", "-" .. k .. "%1", 1); k = k + 1 end
  local dir = fs.getDir(to)
  if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
  local ok, err = pcall(fs.move, e.bin .. "/" .. e.id, to)
  if not ok then return false, tostring(err) end
  drop(e)
  os.queueEvent("hollow_trash")
  return true, to
end

function T.remove(e)
  if fs.exists(e.bin .. "/" .. e.id) then fs.delete(e.bin .. "/" .. e.id) end
  drop(e)
  os.queueEvent("hollow_trash")
end

function T.empty()
  for _, bin in ipairs(bins()) do if fs.exists(bin) then fs.delete(bin) end end
  os.queueEvent("hollow_trash")
end

function T.size()
  local n, c = 0, 0
  for _, e in ipairs(T.list()) do n = n + (e.size or 0); c = c + 1 end
  return n, c
end

-- Make room on the computer: delete the oldest things in its bin until `want` bytes are free
function T.makeRoom(want)
  local list = load("/hollow/trash")
  while #list > 0 and fs.getFreeSpace("/") < want do
    local e = table.remove(list)
    if fs.exists("/hollow/trash/" .. e.id) then fs.delete("/hollow/trash/" .. e.id) end
  end
  if fs.exists("/hollow/trash") then save("/hollow/trash", list) end
end

return T
]] },
  { path = "hollow/lib/ui.lua", data = [[
-- HollowOS UI toolkit. Every function draws on the *current* terminal, so apps
-- running inside their own window get correctly clipped output.

local ui = {}
local theme

function ui.init(t) theme = t end

function ui.size() return term.getSize() end

function ui.fill(x, y, w, h, bg)
  if w <= 0 or h <= 0 then return end
  term.setBackgroundColor(bg)
  local s = string.rep(" ", w)
  for i = 0, h - 1 do
    term.setCursorPos(x, y + i)
    term.write(s)
  end
end

function ui.text(x, y, s, fg, bg)
  if bg then term.setBackgroundColor(bg) end
  if fg then term.setTextColor(fg) end
  term.setCursorPos(x, y)
  term.write(s)
end

function ui.center(y, s, fg, bg, x0, w0)
  local w = w0 or (term.getSize())
  x0 = x0 or 1
  ui.text(x0 + math.max(0, math.floor((w - #s) / 2)), y, s, fg, bg)
end

function ui.clear(bg)
  term.setBackgroundColor(bg or theme.bg)
  term.setTextColor(theme.text)
  term.clear()
  term.setCursorPos(1, 1)
end

function ui.trunc(s, n)
  s = tostring(s)
  if n <= 0 then return "" end
  if #s <= n then return s end
  if n <= 2 then return s:sub(1, n) end
  return s:sub(1, n - 1) .. "\187"
end

function ui.pad(s, n) s = ui.trunc(s, n); return s .. string.rep(" ", n - #s) end

function ui.wrap(s, width)
  local lines = {}
  for para in (s .. "\n"):gmatch("(.-)\n") do
    local line = ""
    for word in para:gmatch("%S+") do
      while #word > width do
        if #line > 0 then lines[#lines + 1] = line; line = "" end
        lines[#lines + 1] = word:sub(1, width)
        word = word:sub(width + 1)
      end
      if #line == 0 then line = word
      elseif #line + 1 + #word <= width then line = line .. " " .. word
      else lines[#lines + 1] = line; line = word end
    end
    lines[#lines + 1] = line
  end
  return lines
end

function ui.formatBytes(n)
  if not n then return "?" end
  if n < 1024 then return n .. "B" end
  if n < 1024 * 1024 then return string.format("%.1fK", n / 1024) end
  return string.format("%.1fM", n / 1024 / 1024)
end

function ui.formatDuration(sec)
  sec = math.floor(sec)
  local h, m, s = math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60
  if h > 0 then return string.format("%dh %02dm", h, m) end
  return string.format("%dm %02ds", m, s)
end

-- Buttons -------------------------------------------------------------------

function ui.button(x, y, label, bg, fg)
  local s = " " .. label .. " "
  ui.text(x, y, s, fg or theme.onAccent, bg or theme.accent)
  return { x = x, y = y, w = #s, h = 1, label = label }
end

function ui.hit(r, x, y)
  return r and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + (r.h or 1)
end

-- Lays out buttons left to right; buttons that would overflow are skipped.
-- items = { {id=, label=, bg=, fg=}, ... }  returns { id = rect }
function ui.buttonRow(x, y, items, maxX)
  maxX = maxX or (term.getSize())
  local rects = {}
  for _, it in ipairs(items) do
    local w = #it.label + 2
    if x + w - 1 > maxX then break end
    local r = ui.button(x, y, it.label, it.bg, it.fg)
    r.id = it.id
    rects[it.id] = r
    x = x + w + 1
  end
  return rects
end

function ui.hitAny(rects, x, y)
  for id, r in pairs(rects) do
    if ui.hit(r, x, y) then return id end
  end
end

-- App header ----------------------------------------------------------------

function ui.header(title, sub, subFg)
  local w = term.getSize()
  ui.fill(1, 1, w, 1, theme.panel)
  ui.text(1, 1, " ", nil, theme.accent)
  ui.text(3, 1, ui.trunc(title, w - 3), theme.text, theme.panel)
  -- Windows layout: minimise and close buttons on the right of the title bar
  local cur = term.current()
  local ctl = (cur.hollowControls and w >= 24) and 7 or 0
  if ctl > 0 then
    ui.text(w - 6, 1, " _ ", theme.text, theme.panel)
    ui.text(w - 2, 1, " \215 ", colors.white, theme.err)
  end
  if sub and #sub > 0 then
    local room = w - (#title + 5) - ctl
    if room > 3 then
      local s = ui.trunc(sub, room)
      ui.text(w - #s - ctl, 1, s, subFg or theme.dim, theme.panel)
    end
  end
end

-- Text input ----------------------------------------------------------------
-- Returns the text on Enter. On a mouse click it returns nil plus a table
-- { buf, button, x, y } so the caller can handle buttons and resume input.
function ui.input(x, y, w, opts)
  opts = opts or {}
  local buf = opts.default or ""
  local fg, bg = opts.fg or theme.text, opts.bg or theme.panel
  local pull = opts.raw and os.pullEventRaw or os.pullEvent
  local function draw()
    local shown = opts.mask and string.rep(opts.mask, #buf) or buf
    if #shown > w - 1 then shown = shown:sub(#shown - (w - 2)) end
    term.setBackgroundColor(bg)
    term.setTextColor(fg)
    term.setCursorPos(x, y)
    term.write(shown .. string.rep(" ", w - #shown))
    term.setCursorPos(x + #shown, y)
    term.setCursorBlink(true)
  end
  draw()
  while true do
    local e, a, b, c = pull()
    if e == "char" or e == "paste" then
      if not opts.max or #buf + #a <= opts.max then buf = buf .. a end
      draw()
    elseif e == "key" then
      if a == keys.backspace then buf = buf:sub(1, -2); draw()
      elseif a == keys.enter or a == keys.numPadEnter then
        term.setCursorBlink(false)
        return buf
      end
    elseif e == "mouse_click" then
      term.setCursorBlink(false)
      return nil, { buf = buf, button = a, x = b, y = c }
    elseif e == "term_resize" then
      draw()
    end
  end
end

-- Dialogs -------------------------------------------------------------------

local function box(title, lines, height)
  local w, h = term.getSize()
  local bw = math.min(w - 2, math.max(24, #title + 6))
  for _, l in ipairs(lines) do bw = math.min(w - 2, math.max(bw, #l + 4)) end
  local bh = height or (#lines + 4)
  local bx = math.floor((w - bw) / 2) + 1
  local by = math.max(1, math.floor((h - bh) / 2) + 1)
  ui.fill(bx, by, bw, bh, theme.panel)
  ui.fill(bx, by, bw, 1, theme.bar)
  ui.text(bx, by, " ", nil, theme.accent)
  ui.text(bx + 2, by, ui.trunc(title, bw - 3), theme.text, theme.bar)
  for i, l in ipairs(lines) do ui.text(bx + 2, by + 1 + i, l, theme.text, theme.panel) end
  return bx, by, bw, bh
end

function ui.alert(title, msg)
  local w = term.getSize()
  local lines = ui.wrap(msg or "", math.min(w - 6, 40))
  local bx, by, bw, bh = box(title, lines, #lines + 5)
  local ok = ui.button(bx + bw - 7, by + bh - 2, "OK")
  while true do
    local e, a, x, y = os.pullEvent()
    if e == "mouse_click" and ui.hit(ok, x, y) then return end
    if e == "key" and (a == keys.enter or a == keys.space) then return end
  end
end

function ui.confirm(title, msg, yesLabel, danger)
  local w = term.getSize()
  local lines = ui.wrap(msg or "", math.min(w - 6, 40))
  local bx, by, bw, bh = box(title, lines, #lines + 5)
  yesLabel = yesLabel or "Yes"
  local no = ui.button(bx + bw - 6 - #yesLabel - 6, by + bh - 2, "No", theme.bg, theme.text)
  local yes = ui.button(bx + bw - 3 - #yesLabel, by + bh - 2, yesLabel, danger and theme.err or theme.accent, theme.onAccent)
  while true do
    local e, a, x, y = os.pullEvent()
    if e == "mouse_click" then
      if ui.hit(yes, x, y) then return true end
      if ui.hit(no, x, y) then return false end
    elseif e == "key" then
      if a == keys.enter or a == keys.y then return true end
      if a == keys.n or a == keys.backspace then return false end
    end
  end
end

-- Returns the entered string, or nil if cancelled.
function ui.prompt(title, msg, default, mask)
  local w = term.getSize()
  local lines = msg and ui.wrap(msg, math.min(w - 6, 40)) or {}
  local bx, by, bw, bh = box(title, lines, #lines + 7)
  local fy = by + #lines + 3
  ui.fill(bx + 2, fy, bw - 4, 1, theme.bg)
  local cancel = ui.button(bx + bw - 16, by + bh - 2, "Cancel", theme.bg, theme.text)
  local ok = ui.button(bx + bw - 6, by + bh - 2, "OK")
  local buf = default or ""
  while true do
    local v, click = ui.input(bx + 2, fy, bw - 4, { default = buf, mask = mask, bg = theme.bg })
    if v then return v end
    buf = click.buf
    if ui.hit(ok, click.x, click.y) then return buf end
    if ui.hit(cancel, click.x, click.y) then return nil end
  end
end

-- Pick one option from a list. Returns the index or nil.
function ui.choose(title, options)
  local w, h = term.getSize()
  -- as wide as the longest option (up to the screen), as tall as fits; the rest scrolls
  local wide = title
  for _, o in ipairs(options) do if #o + 2 > #wide then wide = o .. "  " end end
  local maxRows = math.max(1, h - 6)
  local visible = math.min(#options, maxRows)
  local scrolls = #options > visible
  local bx, by, bw, bh = box(title, { wide }, visible + 5)
  local top = 0
  local rows, up, down
  local function draw()
    ui.fill(bx + 1, by + 1, bw - 2, bh - 2, theme.panel)
    rows = {}
    for i = 1, visible do
      local idx = i + top
      local o = options[idx]
      if not o then break end
      rows[#rows + 1] = { idx = idx, x = bx + 1, y = by + 1 + i, w = bw - 2, h = 1 }
      ui.text(bx + 2, by + 1 + i, ui.pad(ui.trunc(o, bw - 4 - (scrolls and 2 or 0)), bw - 4 - (scrolls and 2 or 0)), theme.text, theme.panel)
    end
    up, down = nil, nil
    if scrolls then
      if top > 0 then
        up = { x = bx + bw - 3, y = by + 2, w = 2, h = 1 }
        ui.text(up.x, up.y, "\30", theme.onAccent, theme.accent)
      end
      if top + visible < #options then
        down = { x = bx + bw - 3, y = by + 1 + visible, w = 2, h = 1 }
        ui.text(down.x, down.y, "\31", theme.onAccent, theme.accent)
      end
      ui.text(bx + 2, by + bh - 2, (top + 1) .. "-" .. math.min(top + visible, #options) .. " of " .. #options, theme.dim, theme.panel)
    end
    return ui.button(bx + bw - 10, by + bh - 2, "Cancel", theme.bg, theme.text)
  end
  local cancel = draw()
  while true do
    local e, a, x, y = os.pullEvent()
    if e == "mouse_click" then
      if ui.hit(cancel, x, y) then return nil end
      if up and ui.hit(up, x, y) then top = math.max(0, top - visible); cancel = draw()
      elseif down and ui.hit(down, x, y) then top = math.min(#options - visible, top + visible); cancel = draw()
      else
        for _, r in ipairs(rows) do if ui.hit(r, x, y) then return r.idx end end
      end
    elseif e == "mouse_scroll" and scrolls then
      top = math.max(0, math.min(#options - visible, top + a)); cancel = draw()
    elseif e == "key" and a == keys.down and scrolls then
      top = math.min(#options - visible, top + 1); cancel = draw()
    elseif e == "key" and a == keys.up and scrolls then
      top = math.max(0, top - 1); cancel = draw()
    end
  end
end

-- Art -----------------------------------------------------------------------

-- Moon art: '#' = lit crescent, '.' = the moon's shadowed side.
ui.moonSmall = {
  " ##.. ",
  "##....",
  "##....",
  " ##.. ",
}
ui.moonBig = {
  "    ####    ",
  "  ####....  ",
  " ####...... ",
  "#####.......",
  " ####...... ",
  "  ####....  ",
  "    ####    ",
}

function ui.drawArt(x, y, art, color, shadow)
  shadow = shadow or theme.panel
  for i, row in ipairs(art) do
    for j = 1, #row do
      local c = row:sub(j, j)
      if c == "#" then ui.text(x + j - 1, y + i - 1, " ", nil, color)
      elseif c == "." then ui.text(x + j - 1, y + i - 1, " ", nil, shadow) end
    end
  end
end

return ui
]] },
  { path = "hollow/lib/wm.lua", data = [[
-- HollowOS window manager: one full-screen window per app below a top bar,
-- each app running in its own coroutine. Clicking a tab switches apps.
-- Background services (Stargate link, security, monitor boards) run without a tab
-- and keep running while the screen is locked.

return function(env)
  local theme, ui, allApps, hollow = env.theme, env.ui, env.apps, env.hollow
  -- the apps the signed-in user may open (guests and users see fewer)
  local function visibleApps()
    local out = {}
    for _, a in ipairs(allApps) do
      if not hollow.canOpen or hollow.canOpen(a.id) then out[#out + 1] = a end
    end
    return out
  end
  local apps = allApps
  -- the desktop's own order and hidden apps (right-click a tile to change them)
  local function deskCfg()
    local c = hollow.config
    c.desktop = c.desktop or {}
    c.desktop.order = c.desktop.order or {}
    c.desktop.hidden = c.desktop.hidden or {}
    return c.desktop
  end
  local function desktopApps(includeHidden)
    local d = deskCfg()
    local list, byId, out, used = visibleApps(), {}, {}, {}
    for _, a in ipairs(list) do byId[a.id] = a end
    for _, id in ipairs(d.order) do
      if byId[id] and not used[id] then out[#out + 1] = byId[id]; used[id] = true end
    end
    for _, a in ipairs(list) do if not used[a.id] then out[#out + 1] = a end end
    if includeHidden then return out end
    local shown = {}
    for _, a in ipairs(out) do if not d.hidden[a.id] then shown[#shown + 1] = a end end
    return shown
  end
  local real = env.display or term.native()
  local W, H = real.getSize()
  -- draw everything off-screen and show it in one go each time round the loop: no flicker
  local native = dofile("/hollow/lib/screenbuf.lua").new(real)
  theme.screen = native

  local procs = {}     -- apps with tabs
  local desktopPage, desktopPages, desktopNav = 1, 1, nil
  local services = {}  -- background, no tab
  local locker = nil   -- the lock screen while locked
  local focused = nil  -- nil = desktop
  local menu = nil
  local tabRects, menuBtn, desktopTiles = {}, nil, {}
  local statusChips = {}
  local updateBtn, noticeBtn, clockBtn = nil, nil, nil
  local widgetBtn = nil
  hollow.notices = hollow.notices or { list = {}, unread = 0 }
  local toast, toastTimer
  local clockTimer
  local running = true
  local nextPid = 1

  local wm = {}

  local INPUT = { mouse_click = true, mouse_up = true, mouse_drag = true, mouse_scroll = true,
    char = true, key = true, key_up = true, paste = true, terminate = true }

  -- Drawing ------------------------------------------------------------------

  -- Layout: "windows" (taskbar at the bottom, Start menu) or "classic" (bar at the top)
  -- "phone" (status bar on top, navigation bar at the bottom): the default on pocket computers
  local function isPhone()
    local l = hollow.config.layout
    return l == "phone" or (l == nil and pocket ~= nil)
  end
  local function isWin() return hollow.config.layout ~= "classic" and not isPhone() end
  local function BY() return isWin() and H or 1 end        -- the bar's row (the status bar on a phone)
  local function APPY() return (isWin() and not isPhone()) and 1 or 2 end -- the top row of an app
  local function APPH() return isPhone() and H - 2 or H - 1 end           -- an app's height
  local function TOP() return isWin() and 1 or 2 end       -- desktop area: TOP()..BOTTOM()
  local function BOTTOM() return (isWin() or isPhone()) and H - 1 or H end
  local navBtns = {}
  local toastRect = nil

  -- Phone: a status bar on top (time, alerts; tap for the notification shade) and a navigation
  -- bar at the bottom: back (close this app), home, and recent apps
  local function drawPhoneBars()
    local prev = term.redirect(native)
    ui.fill(1, 1, W, 1, theme.bar)
    local t = textutils.formatTime(os.time(), false)
    local open = menu and menu.quick
    ui.text(2, 1, t, theme.text, open and theme.panel or theme.bar)
    clockBtn = { x = 1, y = 1, w = W, h = 1 }
    local right = ""
    local unread = hollow.notices.unread
    if hollow.config.quiet then right = right .. "z " end
    if hollow.security and hollow.security.locked then right = right .. "LOCK " end
    if hollow.net and (hollow.net.unread or 0) > 0 then right = right .. "@" .. hollow.net.unread .. " " end
    if unread > 0 then right = right .. "\4" .. (unread > 99 and "99+" or tostring(unread)) end
    if #right > 0 then ui.text(W - #right, 1, right, unread > 0 and colors.yellow or theme.dim, theme.bar) end
    -- navigation bar
    ui.fill(1, H, W, 1, theme.bar)
    local third = math.floor(W / 3)
    local function nb(id, label, x, w)
      local active = (id == "recent" and menu and menu.recents)
      ui.text(x + math.floor((w - #label) / 2), H, label, active and theme.moon or theme.text, theme.bar)
      navBtns[id] = { x = x, y = H, w = w, h = 1 }
    end
    navBtns = {}
    nb("back", "<", 1, third)
    nb("home", "O", 1 + third, W - 2 * third)
    nb("recent", "[]", 1 + W - third, third)
    term.redirect(prev)
  end

  local function drawBar()
    if locker then return end
    if isPhone() then drawPhoneBars(); return end
    local by = BY()
    local win = isWin()
    local prev = term.redirect(native)
    ui.fill(1, by, W, 1, theme.bar)
    local label
    if win then label = (W >= 30) and " \4 Start " or " \4 "
    else label = (W >= 30 and #procs < 3) and " \7 Hollow " or " \7 " end
    menuBtn = { x = 1, y = by, w = #label, h = 1 }
    local startOpen = menu and not menu.quick and not menu.tile and not menu.widgets
    if startOpen then ui.text(1, by, label, theme.text, theme.panel)
    else ui.text(1, by, label, theme.onAccent, theme.accent) end
    -- Windows layout: the Widgets button, just right of Start
    widgetBtn = nil
    if win and W >= 20 then
      local wl = W >= 46 and " \15 Widgets " or " \15 "
      local open = menu and menu.widgets
      ui.text(menuBtn.w + 1, by, wl, open and theme.text or theme.moon, open and theme.panel or theme.bar)
      widgetBtn = { x = menuBtn.w + 1, y = by, w = #wl, h = 1 }
    end

    local right
    updateBtn, noticeBtn, clockBtn = nil, nil, nil
    local updateReady = hollow.updater and hollow.updater.ready
    local barToast = toast and not win -- the Windows layout shows pop-ups as a box above the taskbar
    if barToast then right = " " .. toast .. " "
    elseif updateReady then right = W >= 40 and " Restart to update " or " Update "
    else
      right = " " .. textutils.formatTime(os.time(), W < 40) .. " "
      if hollow.security and hollow.security.locked then right = " LOCKDOWN" .. right end
    end
    right = ui.trunc(right, math.max(0, math.floor(W / 2)))
    local rx = W - #right + 1
    -- unread alerts: a badge just left of the clock (room is kept for it before the tabs)
    local unread = hollow.notices.unread
    local badge = (unread > 0 and not barToast) and (" \4" .. (unread > 99 and "99+" or tostring(unread)) .. " ") or ""
    local bx = rx - #badge

    local x = menuBtn.w + 2 + (widgetBtn and widgetBtn.w or 0)
    tabRects = {}
    local n = #procs
    if n > 0 then
      local avail = bx - x - 1
      -- each tab is " title x" plus a 1-cell gap = title + 4
      local per = math.min(W >= 40 and 12 or 7, math.floor(avail / n) - 4)
      local first, last = 1, n
      if per < 3 then
        -- not enough room for every tab: show a window that contains the focused one
        per = 3
        local fit = math.max(1, math.floor(avail / (per + 4)))
        local fi = 1
        for i, p in ipairs(procs) do if p == focused then fi = i end end
        first = math.max(1, math.min(fi - math.floor(fit / 2), n - fit + 1))
        last = math.min(n, first + fit - 1)
      end
      if first > 1 then ui.text(x - 1, by, "\171", theme.moon, theme.bar) end
      for i = first, last do
        local p = procs[i]
        local t = " " .. ui.trunc(p.title, per) .. " \215"
        local isF = (p == focused)
        ui.text(x, by, t, isF and theme.text or theme.dim, isF and theme.panel or theme.bar)
        if isF then ui.text(x, by, " ", nil, theme.accent) end
        tabRects[#tabRects + 1] = { x = x, y = by, w = #t, h = 1, proc = p, closeX = x + #t - 1 }
        x = x + #t + 1
      end
      if last < n then ui.text(math.min(x, bx - 1), by, "\187", theme.moon, theme.bar) end
    end
    local alert = (not barToast) and hollow.security and hollow.security.locked
    if updateReady and not barToast then
      ui.text(rx, by, right, theme.onAccent, theme.accent)
      updateBtn = { x = rx, y = by, w = #right, h = 1 }
    else
      local open = menu and menu.quick
      ui.text(rx, by, right, alert and theme.err or (barToast and theme.moon or theme.text), open and theme.panel or theme.bar)
      clockBtn = { x = rx, y = by, w = #right, h = 1 }
    end
    if #badge > 0 and bx > menuBtn.w + 1 then
      ui.text(bx, by, badge, colors.black, colors.yellow)
      noticeBtn = { x = bx, y = by, w = #badge, h = 1 }
    end
    term.redirect(prev)
  end

  -- Windows layout: a pop-up box in the bottom right corner, above the taskbar
  local function drawToast()
    toastRect = nil
    if not toast or not (isWin() or isPhone()) or locker then return end
    local bw = isPhone() and W or math.min(W - 2, 30)
    local lines = ui.wrap(toast, bw - 2)
    while #lines > 4 do table.remove(lines) end
    local bh = #lines + 2
    local x, y = W - bw, H - bh
    if isPhone() then x, y, bh = 1, 2, #lines + 1 end
    local prev = term.redirect(native)
    ui.fill(x, y, bw, bh, theme.panel)
    ui.fill(x, y, bw, 1, theme.accent)
    ui.text(x + 1, y, ui.trunc(hollow.name or "HollowOS", bw - 4), theme.onAccent, theme.accent)
    ui.text(x + bw - 2, y, "\215", theme.onAccent, theme.accent)
    for i, l in ipairs(lines) do ui.text(x + 1, y + i, l, theme.text, theme.panel) end
    term.redirect(prev)
    toastRect = { x = x, y = y, w = bw, h = bh }
  end

  -- deterministic star field
  local stars = {}
  do
    local seed = 1337 + os.getComputerID()
    local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n end
    for i = 1, math.floor(W * H / 22) do
      stars[i] = { x = rnd(W) + 1, y = rnd(H - 1) + 1, c = (rnd(5) == 0) and "+" or "." }
    end
  end

  -- Wallpaper: "stars" (default), "moon", "plain", "gradient" or "picture" (set from Images)
  local wallpaperPic = nil
  local function loadWallpaper()
    wallpaperPic = nil
    if hollow.config.wallpaper ~= "picture" then return end
    local f = fs.open(hollow.config.wallpaperPath or "/hollow/data/wallpaper.dat", "rb")
    if not f then return end
    local t = textutils.unserialize(f.readAll())
    f.close()
    if type(t) == "table" and type(t.rows) == "table" then wallpaperPic = t end
  end
  local function wallpaper()
    local wp = hollow.config.wallpaper or "stars"
    if wp == "picture" and not wallpaperPic then return "stars" end
    return wp
  end
  loadWallpaper()
  local WALLPAPERS = { { "stars", "Stars" }, { "moon", "Moon" }, { "plain", "Plain" }, { "gradient", "Gradient" } }

  -- the short status chips along the bottom of the desktop
  function wm.statusChips()
    local out = {}
    local function add(text, fg, bg, app) out[#out + 1] = { text = text, fg = fg, bg = bg, app = app } end
    local sec = hollow.security
    if sec and sec.locked then add("LOCKDOWN", colors.white, theme.err, "security") end
    local fi = hollow.fission
    if fi and fi.level == "danger" then add("MELTDOWN IMMINENT", colors.white, theme.err, "fission")
    elseif fi and fi.level == "lost" then add("Reactor lost", colors.white, theme.err, "fission") end
    local g = hollow.sgc
    if g and g.state then
      local s = g.state
      if s.incoming then add("Gate: incoming", colors.white, theme.err, "stargate")
      elseif s.dialing then add("Gate: dialing", colors.black, colors.yellow, "stargate")
      elseif s.open then add("Gate: open", colors.black, colors.lightBlue, "stargate")
      else add("Gate: idle", theme.text, theme.panel, "stargate") end
    end
    local pw = hollow.power
    if pw and pw.capacity and pw.capacity > 0 then
      local f = pw.stored / pw.capacity
      add("Power " .. math.floor(f * 100 + 0.5) .. "%", colors.black, f < 0.15 and theme.err or (f < 0.4 and colors.yellow or theme.ok), "power")
    end
    local rs = hollow.storage
    if rs and rs.updated and not rs.err then
      local low = 0
      for _ in pairs(rs.low or {}) do low = low + 1 end
      if low > 0 then add("Storage: " .. low .. " low", colors.black, colors.orange, "storage")
      else add("Storage ok", theme.text, theme.panel, "storage") end
    end
    local col = hollow.colony
    if col and col.name and not col.err then
      if col.underRaid or col.underAttack then add("RAID", colors.white, theme.err, "colony")
      else add("Colony " .. (col.amount or 0) .. "/" .. (col.max or 0), theme.text, theme.panel, "colony") end
    end
    local rd = hollow.radar
    if rd and rd.radars and #rd.radars > 0 then
      local n = #rd.list
      add("Radar " .. n, n > 0 and colors.black or theme.text, n > 0 and colors.lime or theme.panel, "radar")
    end
    if (hollow.questsReady or 0) > 0 then
      add("Quests: " .. hollow.questsReady .. " ready", colors.black, colors.yellow, "quests")
    end
    local tm = hollow.timers
    if tm and tm.list then
      local n = 0
      for _, t in ipairs(tm.list()) do if t.endsAt and tm.remaining(t) > 0 then n = n + 1 end end
      if n > 0 then add("Timers " .. n, colors.black, colors.cyan, "timers") end
    end
    return out
  end

  -- Phone home screen: a search bar, a grid of 3 icons across (swipe or scroll for more pages),
  -- page dots, and a dock of favourite apps above the navigation bar
  local phoneSearch = nil
  local DOCK = { "base", "messages", "map", "quests" }
  local function drawPhoneHome()
    local prev = term.redirect(native)
    local top, bot = 2, H - 1
    ui.fill(1, top, W, bot - top + 1, theme.bg)
    for _, st in ipairs(stars) do
      if st.y >= top and st.y <= bot - 4 then ui.text(st.x, st.y, st.c, (st.c == "+") and theme.moon or theme.panel, theme.bg) end
    end
    desktopTiles, statusChips = {}, {}
    -- search bar
    local sw = math.min(W - 2, 22)
    local sx = math.floor((W - sw) / 2) + 1
    ui.fill(sx, top + 1, sw, 1, theme.panel)
    ui.text(sx + 1, top + 1, "\26 Search", theme.dim, theme.panel)
    phoneSearch = { x = sx, y = top + 1, w = sw, h = 1 }
    -- the dock
    local visible, byId = desktopApps(), {}
    for _, a in ipairs(visibleApps()) do byId[a.id] = a end
    local dock = {}
    for _, id in ipairs(hollow.config.dock or DOCK) do if byId[id] and #dock < 4 then dock[#dock + 1] = byId[id] end end
    local inDock = {}
    for _, a in ipairs(dock) do inDock[a.id] = true end
    local dockY = bot - 2
    ui.fill(1, dockY, W, 3, theme.panel)
    if #dock > 0 then
      local slot = math.floor(W / #dock)
      for i, a in ipairs(dock) do
        local ix = 1 + (i - 1) * slot + math.floor((slot - 4) / 2)
        ui.fill(ix, dockY + 1, 4, 1, a.bg)
        ui.text(ix + 1, dockY + 1, a.icon:sub(1, 2), a.fg, a.bg)
        local nm = ui.trunc(a.name, slot - 1)
        ui.text(1 + (i - 1) * slot + math.floor((slot - #nm) / 2), dockY + 2, nm, theme.dim, theme.panel)
        desktopTiles[#desktopTiles + 1] = { x = 1 + (i - 1) * slot, y = dockY, w = slot, h = 3, app = a }
      end
    end
    -- the grid
    local grid = {}
    for _, a in ipairs(visible) do if not inDock[a.id] then grid[#grid + 1] = a end end
    local cols = math.max(2, math.floor(W / 8))
    local cw = math.floor(W / cols)
    local gy0 = top + 3
    -- tiles are 3 rows with a gap between; the page dots sit just above the dock
    local rowsFit = math.max(1, math.floor((dockY - 1 - gy0 + 1) / 4))
    local perPage = cols * rowsFit
    local pages = math.max(1, math.ceil(#grid / perPage))
    desktopPage = math.max(1, math.min(desktopPage, pages))
    desktopPages = pages
    for i = 1, perPage do
      local a = grid[(desktopPage - 1) * perPage + i]
      if not a then break end
      local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
      local x, y = 1 + c * cw, gy0 + r * 4
      local ix = x + math.floor((cw - 4) / 2)
      ui.fill(ix, y, 4, 2, a.bg)
      ui.text(ix + 1, y, a.icon:sub(1, 2), a.fg, a.bg)
      local nm = ui.trunc(a.name, cw - 1)
      ui.text(x + math.floor((cw - #nm) / 2), y + 2, nm, theme.text, theme.bg)
      desktopTiles[#desktopTiles + 1] = { x = x, y = y, w = cw, h = 3, app = a }
    end
    -- page dots
    desktopNav = nil
    if pages > 1 then
      local dots = ""
      for i = 1, pages do dots = dots .. (i == desktopPage and "\7" or "\183") end
      local line = "\17 " .. dots .. " \16"
      local lx = math.floor((W - #line) / 2) + 1
      ui.text(lx, dockY - 1, line, theme.dim, theme.bg)
      desktopNav = { prev = { x = lx - 1, y = dockY - 1, w = 3, h = 1 }, next = { x = lx + #line - 2, y = dockY - 1, w = 3, h = 1 } }
    end
    term.redirect(prev)
  end

  local function drawDesktop()
    if isPhone() then drawPhoneHome(); return end
    local apps = desktopApps()
    local prev = term.redirect(native)
    local top, bot = TOP(), BOTTOM()
    local wp = wallpaper()
    local function bandAt(y)
      if wp ~= "gradient" then return theme.bg end
      local rows = bot - top + 1
      return ({ theme.bar, theme.panel, theme.bg })[math.min(3, math.floor((y - top) / rows * 3) + 1)]
    end
    ui.fill(1, top, W, bot - top + 1, theme.bg)
    if wp == "stars" then
      for _, s in ipairs(stars) do
        if s.y >= top and s.y <= bot then ui.text(s.x, s.y, s.c, (s.c == "+") and theme.moon or theme.panel, theme.bg) end
      end
    elseif wp == "gradient" then
      -- bands from the bar's colour down to the background
      for y = top, bot do ui.fill(1, y, W, 1, bandAt(y)) end
    elseif wp == "picture" and wallpaperPic then
      local pic = wallpaperPic
      for i, row in ipairs(pic.rows) do
        local y = top + (pic.y or 1) + i - 2
        if y >= top and y <= bot then
          term.setCursorPos(pic.x or 1, y)
          term.blit(row[1], row[2], row[3])
        end
      end
    end

    desktopTiles = {}
    -- tiles are 3 rows (2-row icon, then the name); try roomy layouts first, then tighter ones
    local tileW, stepY = 10, 4
    local function colsFor(width) return math.max(1, math.floor((width - 2) / (tileW + 1))) end
    local function fits(width) return top + 1 + (math.ceil(#apps / colsFor(width)) - 1) * stepY + 2 <= bot - 1 end
    local layouts = { { 10, 5 }, { 10, 4 }, { 8, 4 }, { 10, 3 }, { 8, 3 } }
    local chosen = false
    for _, l in ipairs(layouts) do
      tileW, stepY = l[1], l[2]
      if fits(W) then chosen = true; break end
    end
    if not chosen then tileW, stepY = 10, 4 end -- too many for one screen: pages
    local tileH = 4
    -- the moon only shows when every tile still fits beside it
    local showMoon = (wp == "stars" or wp == "moon") and chosen and W >= 40 and H >= 14 and fits(W - 15)
    if showMoon then ui.drawArt(W - 13, top + 1, ui.moonBig, theme.moon) end
    local cols = colsFor(showMoon and (W - 15) or W)
    local x0, y0 = 3, top + 1
    local rowsFit = math.max(1, math.floor((bot - 3 - y0) / stepY) + 1)
    local perPage = chosen and #apps or cols * rowsFit
    local pages = math.max(1, math.ceil(#apps / perPage))
    desktopPage = math.max(1, math.min(desktopPage, pages))
    desktopPages = pages
    local first = (desktopPage - 1) * perPage
    local pageApps = {}
    for i = first + 1, math.min(#apps, first + perPage) do pageApps[#pageApps + 1] = apps[i] end
    -- Windows layout: icons go down the left in columns, like a Windows desktop
    local rowsN = chosen and math.max(1, math.ceil(#pageApps / cols)) or rowsFit
    for i, app in ipairs(pageApps) do
      local c = (i - 1) % cols
      local r = math.floor((i - 1) / cols)
      if isWin() then c, r = math.floor((i - 1) / rowsN), (i - 1) % rowsN end
      local x = x0 + c * (tileW + 1)
      local y = y0 + r * stepY
      if y + tileH - 2 <= bot - 1 then
        local ix = x + math.floor((tileW - 4) / 2)
        if wp ~= "picture" and wp ~= "gradient" then ui.fill(x, y, tileW + 1, 3, theme.bg) end -- no stars inside a tile
        ui.fill(ix, y, 4, 2, app.bg)
        ui.text(ix + 1, y, app.icon:sub(1, 2), app.fg, app.bg)
        local nm = ui.trunc(app.name, tileW)
        ui.text(x + math.floor((tileW - #nm) / 2), y + 2, nm, theme.text, bandAt(y + 2))
        desktopTiles[#desktopTiles + 1] = { x = x, y = y, w = tileW, h = 3, app = app }
      end
    end

    local name = hollow.user and hollow.user() or hollow.config.user
    local who = name and ("\2 " .. name) or ""
    desktopNav = nil
    statusChips = {}
    -- bottom row: status chips on the left; page arrows and who's signed in on the right
    local nav = pages > 1 and (" \17 " .. desktopPage .. "/" .. pages .. " \16 ") or ""
    if #who > 0 and W < 30 + #who then who = "" end
    local rx = W - #who + 1
    if #who > 0 then ui.text(rx, bot, who, theme.dim, theme.bg); rx = rx - 1 end
    if #nav > 0 then
      local nx = rx - #nav
      ui.text(nx, bot, nav, theme.onAccent, theme.accent)
      desktopNav = { prev = { x = nx, y = bot, w = 3, h = 1 }, next = { x = nx + #nav - 3, y = bot, w = 3, h = 1 } }
      rx = nx - 1
    end
    -- live status of what's connected, as chips; click one to open its app
    local x = 2
    local limit = rx - 1
    local chips = wm.statusChips()
    if #chips == 0 and limit - x >= 15 then ui.text(x, bot, "Darkmoon Hollow", theme.dim, theme.bg) end
    for _, c in ipairs(chips) do
      local t = " " .. c.text .. " "
      if x + #t - 1 > limit then break end
      ui.text(x, bot, t, c.fg, c.bg)
      statusChips[#statusChips + 1] = { x = x, y = bot, w = #t, h = 1, app = c.app }
      x = x + #t + 1
    end
    term.redirect(prev)
  end

  local function drawMenu()
    if not menu then return end
    local prev = term.redirect(native)
    ui.fill(menu.x, menu.y, menu.w, menu.h, theme.panel)
    for _, it in ipairs(menu.items) do
      if it.sep then
        ui.text(it.x, it.y, string.rep("\140", it.w), theme.bg, theme.panel)
      else
        if it.app then ui.text(it.x + 1, it.y, " ", nil, it.app.bg) end
        ui.text(it.x + 3, it.y, ui.trunc(it.label, it.w - 4), it.color or theme.text, theme.panel)
      end
    end
    term.redirect(prev)
  end

  local function restoreCursor()
    if locker then locker.win.restoreCursor()
    elseif focused and not menu then focused.win.restoreCursor()
    else native.setCursorBlink(false) end
  end

  function wm.redraw()
    if locker then
      for _, p in ipairs(procs) do p.win.setVisible(false) end
      locker.win.setVisible(true)
      locker.win.redraw()
      locker.win.restoreCursor()
      return
    end
    drawBar()
    if focused then
      for _, p in ipairs(procs) do if p ~= focused then p.win.setVisible(false) end end
      focused.win.setVisible(true)
      focused.win.redraw()
    else
      for _, p in ipairs(procs) do p.win.setVisible(false) end
      theme.apply(native) -- an app (like Images) may have changed the colours
      drawDesktop()
    end
    drawMenu()
    restoreCursor()
  end

  -- Processes ----------------------------------------------------------------

  local function resume(p, ev)
    if p.dead then return end
    if p.filter ~= nil and p.filter ~= ev[1] and ev[1] ~= "terminate" then return end
    local prev = term.redirect(p.win)
    local ok, res = coroutine.resume(p.co, table.unpack(ev, 1, ev.n))
    term.redirect(prev)
    if not ok then
      p.dead = true
      p.err = res
    elseif coroutine.status(p.co) == "dead" then
      p.dead = true
    else
      p.filter = res
    end
  end

  local altHeld = false
  local pendingShot = false
  -- F2 (or Screenshot in the quick panel): save the whole screen as a .bimg picture for Images
  local function screenshot()
    local frame = {}
    for y = 1, H do
      local t, f, b = native.getLine(y)
      frame[y] = { t, f, b }
    end
    local pal = {}
    for i = 0, 15 do
      local r, g, b = native.getPaletteColour(2 ^ i)
      pal[i] = { r, g, b }
    end
    frame.palette = pal
    local data = textutils.serialize({ frame, version = "1.0.0", title = "HollowOS screenshot", creator = "HollowOS" }, { compact = true })
    local dir = dofile("/hollow/lib/disks.lua").place("images", #data, false) or "/images"
    if not fs.exists(dir) then fs.makeDir(dir) end
    local base = "screenshot-day" .. os.day()
    local p, k = fs.combine(dir, base .. ".bimg"), 2
    while fs.exists(p) do p = fs.combine(dir, base .. "-" .. k .. ".bimg"); k = k + 1 end
    local ok = pcall(function() local f = fs.open(p, "wb"); f.write(data); f.close() end)
    wm.notify(ok and ("Screenshot saved: " .. fs.getName(p) .. " (in Images)") or "No room for a screenshot", 4)
  end
  -- is the app showing ui.header's _ and x buttons right now?
  local function titleButtons(p)
    local ok, text, _, bg = pcall(p.win.getLine, 1)
    if not ok or not text then return false end
    return text:sub(-3) == " \215 " and bg:sub(-2, -2) == colours.toBlit(theme.err)
  end

  local function focus(p)
    focused = p
    wm.redraw()
  end

  local function reap()
    local changed = false
    for i = #procs, 1, -1 do
      local p = procs[i]
      if p.dead then
        p.win.setVisible(false)
        table.remove(procs, i)
        if focused == p then focused = procs[math.min(i, #procs)] end
        changed = true
      end
    end
    for i = #services, 1, -1 do
      local s = services[i]
      if s.dead then
        table.remove(services, i)
        if s.err then
          hollow.serviceErrors = hollow.serviceErrors or {}
          hollow.serviceErrors[s.title] = tostring(s.err)
          wm.notify(s.title .. " stopped")
        end
      end
    end
    if locker and locker.dead then
      locker = nil
      changed = true
    end
    if changed then wm.redraw() end
  end

  local function appEnv()
    return setmetatable({ shell = env.shell, hollow = hollow }, { __index = _G })
  end

  function wm.launch(title, fn, ...)
    local p = { pid = nextPid, title = title }
    nextPid = nextPid + 1
    p.win = window.create(native, 1, APPY(), W, APPH(), false)
    p.win.hollowControls = isWin() -- ui.header draws _ and x on the title bar
    p.win.setBackgroundColor(theme.bg)
    p.win.setTextColor(theme.text)
    p.win.clear()
    p.co = coroutine.create(function(...)
      local ok, err = pcall(fn, ...)
      if not ok and err ~= "Terminated" then
        term.setBackgroundColor(theme.bg)
        term.setTextColor(theme.err)
        print()
        print(tostring(err))
        term.setTextColor(theme.dim)
        print("Press any key to close.")
        os.pullEvent("key")
      end
    end)
    procs[#procs + 1] = p
    focused = p
    wm.redraw()
    resume(p, table.pack(...))
    reap()
    if not p.dead and focused == p then restoreCursor() end
    return p.pid
  end

  function wm.launchFile(title, path, ...)
    return wm.launch(title, function(...)
      local fn, err = loadfile(path, nil, appEnv())
      if not fn then error(err, 0) end
      return fn(...)
    end, ...)
  end

  -- A background service: no tab, never focused, gets every non-input event.
  function wm.service(title, path)
    local s = { title = title, service = true }
    s.win = window.create(native, 1, 1, W, H, false)
    s.co = coroutine.create(function()
      local fn, err = loadfile(path, nil, appEnv())
      if not fn then error(err, 0) end
      return fn()
    end)
    services[#services + 1] = s
    resume(s, { n = 0 })
    reap()
  end

  -- Shows the lock screen. fn draws it and returns once the user has unlocked.
  -- Apps and services keep running behind it.
  function wm.lock(fn)
    if locker then return end
    menu = nil
    locker = { title = "lock" }
    locker.win = window.create(native, 1, 1, W, H, true)
    locker.co = coroutine.create(fn)
    wm.redraw()
    resume(locker, { n = 0 })
    reap()
  end

  function wm.isLocked() return locker ~= nil end

  function wm.openApp(id, ...)
    for _, a in ipairs(apps) do
      if a.id == id then
        if hollow.canOpen and not hollow.canOpen(id) then
          wm.notify(a.name .. " needs an admin account", 4)
          return
        end
        return wm.launchFile(a.name, a.path, ...)
      end
    end
  end

  function wm.processes()
    local list = {}
    for _, p in ipairs(procs) do list[#list + 1] = { pid = p.pid, title = p.title, focused = (p == focused) } end
    return list
  end

  function wm.services()
    local list = {}
    for _, s in ipairs(services) do list[#list + 1] = s.title end
    return list
  end

  function wm.kill(pid)
    for _, p in ipairs(procs) do if p.pid == pid then p.dead = true end end
    reap()
  end

  function wm.setTitle(title)
    for _, p in ipairs(procs) do
      if coroutine.running() == p.co then p.title = title end
    end
    drawBar()
  end

  function wm.notify(msg, seconds)
    -- everything goes in the list; alerts (shown 4 seconds or longer) also count as unread
    local n = hollow.notices
    local important = (seconds or 3) >= 4
    table.insert(n.list, 1, { text = msg, day = os.day(), time = textutils.formatTime(os.time(), false), important = important })
    while #n.list > 100 do table.remove(n.list) end
    if important then n.unread = n.unread + 1 end
    os.queueEvent("hollow_notices")
    if hollow.config.quiet then os.queueEvent("hollow_notices"); drawBar(); return end -- Quiet mode: listed, no pop-up
    toast = msg
    toastTimer = os.startTimer(seconds or 3)
    drawBar()
    restoreCursor()
  end

  function wm.stop() running = false end

  -- Menu ---------------------------------------------------------------------

  local menuFilter = ""
  -- Start search finds more than apps: settings, your files (on the computer and disks) and quests
  local SETTINGS = { "Accent colour", "Colours", "Layout", "Disk space", "Wallpaper", "Accounts", "Password",
    "Auto-lock", "Sounds", "Backup to disk", "Updates", "Name" }
  local TEXT = { lua = true, txt = true, md = true, json = true, cfg = true, log = true }
  local function searchMore(q, out)
    for _, n in ipairs(SETTINGS) do
      if n:lower():find(q, 1, true) then out[#out + 1] = { label = "Settings: " .. n, action = "s_settings" } end
    end
    -- files: everything but the system folders, a few levels down
    local found, seen = 0, 0
    local function walk(dir, depth)
      if depth > 4 or found >= 5 or seen > 400 then return end
      local ok, list = pcall(fs.list, dir)
      if not ok then return end
      for _, n in ipairs(list) do
        local p = fs.combine(dir, n)
        seen = seen + 1
        if p ~= "rom" and p ~= "hollow" and not p:match("^disk%d*/hollow/trash") then
          local isDir = fs.isDir(p)
          if n:lower():find(q, 1, true) and found < 5 then
            found = found + 1
            out[#out + 1] = { label = (isDir and "Folder: " or "File: ") .. n, action = "s_file", path = "/" .. p, isDir = isDir }
          end
          if isDir then walk(p, depth + 1) end
        end
      end
    end
    walk("", 1)
    local qb = hollow.questbook
    if qb and qb.index then
      local n = 0
      for _, c in pairs(qb.chapters or {}) do
        for _, quest in ipairs(c.quests or {}) do
          if n < 4 and quest.title:lower():find(q, 1, true) then
            n = n + 1
            out[#out + 1] = { label = "Quest: " .. quest.title, action = "s_quests" }
          end
        end
      end
    end
  end

  local function openMenu()
    local appItems, actions = {}, {}
    local q = menuFilter:lower()
    for _, a in ipairs(visibleApps()) do
      if q == "" or a.name:lower():find(q, 1, true) or a.id:find(q, 1, true) then
        appItems[#appItems + 1] = { label = a.name, app = a }
      end
    end
    if #q >= 2 then searchMore(q, appItems) end
    if q == "" then
      actions[#actions + 1] = { label = "Desktop", action = "desktop" }
      local hidden = 0
      for _ in pairs(deskCfg().hidden) do hidden = hidden + 1 end
      if hidden > 0 then actions[#actions + 1] = { label = "Unhide " .. hidden .. " app" .. (hidden == 1 and "" or "s"), action = "unhide" } end
      actions[#actions + 1] = { label = "Lock", action = "lock" }
      actions[#actions + 1] = { label = "Restart", action = "reboot", color = theme.warn }
      actions[#actions + 1] = { label = "Shut down", action = "shutdown", color = theme.err }
    end
    local colW = 14
    for _, it in ipairs(appItems) do colW = math.max(colW, #it.label + 5) end
    local top = 2
    local items = {}
    local win = isWin()
    if win and q == "" then
      -- Start menu header: who's signed in, and a hint
      local name = hollow.user and hollow.user() or hollow.config.user
      items[#items + 1] = { label = (name or "HollowOS") .. "  (type to search)", x = 1, y = 2, w = colW, color = theme.moon, inert = true, header = true }
      top = 3
    end
    if q ~= "" then
      -- what's been typed, as the first row
      items[#items + 1] = { search = true, label = "> " .. menuFilter .. "_", x = 1, y = 2, w = colW, color = theme.moon }
      top = 3
      if #appItems == 0 then items[#items + 1] = { label = "Nothing matches", x = 1, y = 3, w = colW, color = theme.dim, inert = true } end
    end
    local per = math.max(1, H - top)
    local maxCols = math.max(1, math.floor(W / colW))
    -- too many for the screen (pockets, turtles): list the first ones and say how to find the rest
    local room = maxCols * per - (#actions > 0 and (#actions + 1) or 0)
    if #appItems > room then
      -- Settings stays reachable
      local settings
      for i, it in ipairs(appItems) do if it.app.id == "settings" then settings = table.remove(appItems, i); break end end
      while #appItems > math.max(0, room - (settings and 2 or 1)) do table.remove(appItems) end
      if settings then appItems[#appItems + 1] = settings end
      appItems[#appItems + 1] = { label = "Type to find more", inert = true, color = theme.dim }
    end
    -- apps fill columns top to bottom; the actions go under a line at the end
    local cols = { {} }
    for _, it in ipairs(appItems) do
      if #cols[#cols] >= per then cols[#cols + 1] = {} end
      table.insert(cols[#cols], it)
    end
    if #actions > 0 then
      if #cols[#cols] + 1 + #actions > per then cols[#cols + 1] = {} end
      if #cols[#cols] > 0 then table.insert(cols[#cols], { sep = true }) end
      for _, it in ipairs(actions) do table.insert(cols[#cols], it) end
    end
    local mh = (top - 2)
    for c, col in ipairs(cols) do
      for i, it in ipairs(col) do
        it.x, it.y, it.w = 1 + (c - 1) * colW, top + i - 1, colW
        items[#items + 1] = it
      end
      mh = math.max(mh, (top - 2) + #col)
    end
    if #appItems == 0 and q ~= "" then mh = 2 end
    local mw = math.min(W, colW * #cols)
    for _, it in ipairs(items) do if it.search or it.header then it.w = mw end end
    local mhh = math.max(1, mh)
    local my = 2
    if win then
      -- the Start menu opens upwards from the taskbar
      my = H - mhh
      for _, it in ipairs(items) do it.y = it.y + (my - 2) end
    end
    menu = { items = items, x = 1, y = my, w = mw, h = mhh }
    wm.redraw()
  end

  -- Phone: recent apps (the right-hand navigation button)
  local function openRecents()
    local items = {}
    local function add(it) it.x, it.y, it.w = 1, 2 + #items, W; items[#items + 1] = it end
    add({ label = "Recent apps", inert = true, color = theme.moon })
    if #procs == 0 then add({ label = "Nothing open", inert = true, color = theme.dim }) end
    for i = #procs, 1, -1 do
      local p = procs[i]
      add({ label = (p == focused and "\16 " or "  ") .. p.title, action = "r_focus", proc = p })
    end
    if #procs > 0 then add({ sep = true }); add({ label = "Close all", action = "r_closeall", color = theme.err }) end
    menu = { items = items, x = 1, y = 2, w = W, h = #items, recents = true, quick = false, tile = true }
    wm.redraw()
  end

  -- the quick panel, from the clock
  local function openQuick()
    local cfg = hollow.config
    local pw = isPhone() and W or math.min(W, 24)
    local x = W - pw + 1
    local items = {}
    local function add(it) it.x, it.y, it.w = x, 2 + #items, pw; items[#items + 1] = it end
    add({ label = "Day " .. os.day() .. ", " .. textutils.formatTime(os.time(), false), inert = true, color = theme.moon })
    add({ sep = true })
    add({ label = "Sounds: " .. (cfg.sounds == false and "off" or "on"), action = "q_sounds" })
    add({ label = "Quiet mode: " .. (cfg.quiet and "on" or "off"), action = "q_quiet", color = cfg.quiet and theme.warn or nil })
    local accentName = theme.accentId
    for _, a in ipairs(theme.accents) do if a.id == theme.accentId then accentName = a.label end end
    add({ label = "Colour: " .. tostring(accentName), action = "q_accent" })
    local unread = hollow.notices.unread
    add({ label = "Alerts" .. (unread > 0 and (" (" .. unread .. " new)") or ""), action = "q_alerts" })
    add({ label = "Settings", action = "q_settings" })
    add({ label = "Screenshot (F2)", action = "q_shot" })
    add({ sep = true })
    add({ label = "Lock", action = "lock" })
    add({ label = "Restart", action = "reboot", color = theme.warn })
    add({ label = "Shut down", action = "shutdown", color = theme.err })
    -- Phone: the shade also lists the latest alerts
    if isPhone() then
      local list = hollow.notices.list or {}
      if #list > 0 then
        add({ sep = true })
        for i = 1, math.min(4, #list) do
          local n = list[i]
          add({ label = ui.trunc(tostring(n.text or n.msg or n), W - 4), action = "q_alerts", color = theme.dim })
        end
      end
    end
    local my = 2
    if isWin() then
      my = H - #items
      for _, it in ipairs(items) do it.y = it.y + (my - 2) end
    end
    menu = { items = items, x = x, y = my, w = pw, h = #items, quick = true }
    wm.redraw()
  end

  -- Widgets: a panel of live cards (Windows layout), each opens its app
  local function openWidgets()
    local pw = math.min(W, 32)
    local items = {}
    local function add(it) it.x, it.y, it.w = 1, 2 + #items, pw; items[#items + 1] = it end
    local function card(label, value, app, color)
      local room = pw - 4 - #label
      add({ label = label .. string.rep(" ", math.max(1, room - #value)) .. value, action = "w_open", app_ = app, color = color })
    end
    add({ label = "Day " .. os.day() .. ", " .. textutils.formatTime(os.time(), false), inert = true, color = theme.moon })
    add({ sep = true })
    local pwr = hollow.power
    if pwr and pwr.capacity and pwr.capacity > 0 then
      local f = pwr.stored / pwr.capacity
      card("Power", math.floor(f * 100 + 0.5) .. "%", "power", f < 0.15 and theme.err or nil)
    end
    local rs = hollow.storage
    if rs and rs.updated and not rs.err then
      local low = 0
      for _ in pairs(rs.low or {}) do low = low + 1 end
      card("Storage", low > 0 and (low .. " low") or "ok", "storage", low > 0 and theme.warn or nil)
    end
    local qb = hollow.questbook
    if qb and qb.index then
      local d, a = qb.total()
      card("Quests", d .. "/" .. a .. ((hollow.questsReady or 0) > 0 and (", " .. hollow.questsReady .. " ready") or ""), "quests", (hollow.questsReady or 0) > 0 and colors.yellow or nil)
    end
    local g = hollow.sgc
    if g and g.state then
      local st = g.state
      card("Stargate", st.incoming and "INCOMING" or (st.open and "open" or (st.dialing and "dialing" or "idle")), "stargate", st.incoming and theme.err or nil)
    end
    if hollow.security then card("Security", hollow.security.locked and "LOCKDOWN" or "secure", "security", hollow.security.locked and theme.err or nil) end
    local col = hollow.colony
    if col and col.name and not col.err then card("Colony", (col.amount or 0) .. "/" .. (col.max or 0) .. " citizens", "colony") end
    local rd = hollow.radar
    if rd and rd.radars and #rd.radars > 0 then card("Radar", #rd.list .. " contacts", "radar") end
    local tbs = hollow.turbines
    if tbs and #tbs.list > 0 then
      local fe = tbs.production
      card("Turbines", (fe >= 1e6 and string.format("%.1fM", fe / 1e6) or (fe >= 1e3 and string.format("%.1fk", fe / 1e3) or tostring(math.floor(fe)))) .. " FE/t", "turbines")
    end
    local fi = hollow.fission
    if fi and fi.name and fi.level ~= "off" then
      local t = fi.level == "danger" and "MELTDOWN IMMINENT" or (fi.active and (math.floor(fi.temp) .. " K") or (fi.scrammed and "SCRAMMED" or "off"))
      card("Fission", t, "fission", (fi.level == "danger" or fi.level == "lost") and theme.err or nil)
    end
    local cm = hollow.cameras
    if cm then
      local n = #cm.all()
      if n > 0 then card("Cameras", n .. " watching", "cameras") end
    end
    local tm = hollow.timers
    if tm and tm.list then
      local soon
      for _, t in ipairs(tm.list()) do
        if t.endsAt and tm.remaining(t) > 0 and (not soon or tm.remaining(t) < tm.remaining(soon)) then soon = t end
      end
      if soon then
        local r = math.floor(tm.remaining(soon))
        card("Timer", (soon.name or "timer") .. " " .. math.floor(r / 60) .. ":" .. string.format("%02d", r % 60), "timers")
      end
    end
    local net = hollow.net
    if net and net.ready and net.ready() then
      local on = 0
      for _, p in ipairs(net.list()) do if p.online then on = on + 1 end end
      card("Network", on .. " online", "network")
      if net.unread > 0 then card("Messages", net.unread .. " new", "messages", colors.yellow) end
    end
    if hollow.notices.unread > 0 then card("Alerts", hollow.notices.unread .. " new", "alerts", colors.yellow) end
    card("Disk", math.floor(fs.getFreeSpace("/") / 1024) .. "K free", "settings", fs.getFreeSpace("/") < 120000 and theme.warn or nil)
    local my = 2
    if isWin() then
      my = H - #items
      for _, it in ipairs(items) do it.y = it.y + (my - 2) end
    end
    menu = { items = items, x = 1, y = my, w = pw, h = #items, widgets = true }
    wm.redraw()
  end

  -- right-click a desktop tile
  local function openTileMenu(app, tx, ty)
    local mw = 18
    local items = {}
    local x = math.max(1, math.min(tx, W - mw + 1))
    local list = { { label = app.name, inert = true, color = theme.moon }, { label = "Open", action = "t_open" },
      { label = "Move left", action = "t_left" }, { label = "Move right", action = "t_right" },
      { label = "Move to front", action = "t_front" }, { label = "Hide", action = "t_hide", color = theme.warn } }
    local y = math.min(ty, BOTTOM() - #list + 1)
    for i, it in ipairs(list) do it.x, it.y, it.w, it.appId = x, y + i - 1, mw, app.id; items[i] = it end
    menu = { items = items, x = x, y = y, w = mw, h = #items, tile = true }
    wm.redraw()
  end

  -- right-click an empty spot on the desktop
  local function openDeskMenu(tx, ty)
    local mw = 30
    local cfg = hollow.config
    local wpName = "Stars"
    for _, w in ipairs(WALLPAPERS) do if w[1] == wallpaper() then wpName = w[2] end end
    if wallpaper() == "picture" then wpName = "Picture" end
    local scName = theme.schemeId
    for _, sc in ipairs(theme.schemes) do if sc.id == theme.schemeId then scName = sc.label end end
    local list = { { label = "Desktop", inert = true, color = theme.moon },
      { label = "Refresh", action = "d_refresh" },
      { label = "Wallpaper: " .. wpName, action = "d_wallpaper" },
      { label = "Picture wallpaper...", action = "d_picture" },
      { label = "Colours: " .. scName, action = "d_scheme" },
      { label = "Layout: " .. (isPhone() and "Phone" or (isWin() and "Windows" or "Classic")), action = "d_layout" },
      { label = "Settings", action = "q_settings" } }
    local hidden = 0
    for _ in pairs(deskCfg().hidden) do hidden = hidden + 1 end
    if hidden > 0 then list[#list + 1] = { label = "Unhide " .. hidden .. " app" .. (hidden == 1 and "" or "s"), action = "unhide" } end
    local x = math.max(1, math.min(tx, W - mw + 1))
    local y = math.max(TOP(), math.min(ty, BOTTOM() - #list + 1))
    local items = {}
    for i, it in ipairs(list) do it.x, it.y, it.w = x, y + i - 1, mw; items[i] = it end
    menu = { items = items, x = x, y = y, w = mw, h = #items, tile = true, desk = { tx, ty } }
    wm.redraw()
  end

  local function moveTile(id, how)
    local d = deskCfg()
    local ids = {}
    for _, a in ipairs(desktopApps(true)) do ids[#ids + 1] = a.id end
    local i
    for k, v in ipairs(ids) do if v == id then i = k end end
    if not i then return end
    if how == "left" and i > 1 then ids[i], ids[i - 1] = ids[i - 1], ids[i]
    elseif how == "right" and i < #ids then ids[i], ids[i + 1] = ids[i + 1], ids[i]
    elseif how == "front" then table.remove(ids, i); table.insert(ids, 1, id) end
    d.order = ids
    hollow.saveConfig()
  end

  local function closeMenu()
    menu = nil
    menuFilter = ""
    wm.redraw()
  end

  local function doAction(action, it)
    local cfg = hollow.config
    if action == "q_sounds" then cfg.sounds = (cfg.sounds == false); hollow.saveConfig(); openQuick()
    elseif action == "q_quiet" then
      cfg.quiet = not cfg.quiet or nil; hollow.saveConfig(); openQuick()
    elseif action == "q_accent" then
      local list, nxt = theme.accents, 1
      for i, a in ipairs(list) do if a.id == theme.accentId then nxt = i % #list + 1 end end
      hollow.setAccent(list[nxt].id); openQuick()
    elseif action == "q_alerts" then
      for _, p in ipairs(procs) do if p.title == "Alerts" then focus(p); return end end
      wm.openApp("alerts")
    elseif action == "w_open" then wm.openApp(it.app_)
    elseif action == "r_focus" and it.proc then focus(it.proc)
    elseif action == "r_closeall" then
      for _, p in ipairs(procs) do p.dead = true end
      reap(); focus(nil)
    elseif action == "s_settings" then wm.openApp("settings")
    elseif action == "s_quests" then wm.openApp("quests")
    elseif action == "s_file" then
      local ext = it.path:match("%.(%w+)$")
      ext = ext and ext:lower()
      if it.isDir then wm.openApp("files", it.path)
      elseif ext and TEXT[ext] then wm.openApp("editor", it.path)
      elseif ext == "png" or ext == "bimg" or ext == "nfp" then wm.openApp("images")
      else wm.openApp("files", fs.getDir(it.path) == "" and "/" or ("/" .. fs.getDir(it.path))) end
    elseif action == "q_settings" then wm.openApp("settings")
    elseif action == "q_shot" then menu = nil; wm.redraw(); pendingShot = true
    elseif action == "t_open" then wm.openApp(it.appId)
    elseif action == "t_left" or action == "t_right" or action == "t_front" then
      moveTile(it.appId, action:sub(3)); wm.redraw()
    elseif action == "t_hide" then
      deskCfg().hidden[it.appId] = true; hollow.saveConfig(); wm.redraw()
      wm.notify("Hidden from the desktop. It's still in the menu.", 3)
    elseif action == "d_refresh" then
      for _, p in ipairs(procs) do resume(p, { "term_resize", n = 1 }) end
      wm.redraw()
    elseif action == "d_wallpaper" then
      local cur, nxt = wallpaper(), 1
      for i, w in ipairs(WALLPAPERS) do if w[1] == cur then nxt = i % #WALLPAPERS + 1 end end
      cfg.wallpaper = WALLPAPERS[nxt][1]; hollow.saveConfig(); loadWallpaper()
      openDeskMenu(it.x, it.y - 2)
    elseif action == "d_picture" then
      if wallpaperPic then
        cfg.wallpaper = "picture"; hollow.saveConfig(); wm.redraw()
      else
        wm.openApp("images")
        wm.notify("Pick a PNG in Images, then press Wallpaper.", 5)
      end
    elseif action == "d_scheme" then
      local list, nxt = theme.schemes, 1
      for i, sc in ipairs(list) do if sc.id == theme.schemeId then nxt = i % #list + 1 end end
      hollow.setScheme(list[nxt].id)
      openDeskMenu(it.x, it.y - 4)
    elseif action == "d_layout" then
      -- Windows -> Classic -> Phone -> Windows
      cfg.layout = isPhone() and "windows" or (isWin() and "classic" or "phone"); hollow.saveConfig()
      os.queueEvent("hollow_layout")
    elseif action == "unhide" then
      deskCfg().hidden = {}; hollow.saveConfig(); wm.redraw()
    elseif action == "desktop" then focus(nil)
    elseif action == "lock" then
      hollow.lockScreen()
    elseif action == "reboot" then
      if #procs == 0 or hollow.confirmNative("Restart", "Close all apps and restart?") then os.reboot() end
      wm.redraw()
    elseif action == "shutdown" then
      if #procs == 0 or hollow.confirmNative("Shut down", "Close all apps and shut down?") then os.shutdown() end
      wm.redraw()
    end
  end

  local function menuClick(x, y)
    local m = menu
    menu = nil
    menuFilter = ""
    wm.redraw()
    for _, it in ipairs(m.items) do
      if not it.sep and y == it.y and x >= it.x and x < it.x + it.w then
        if it.app then wm.openApp(it.app.id) elseif it.action then doAction(it.action, it) end
        return
      end
    end
  end

  local function barClick(x)
    if noticeBtn and ui.hit(noticeBtn, x, BY()) then
      for _, p in ipairs(procs) do
        if p.title == "Alerts" then focus(p); return end
      end
      wm.openApp("alerts")
      return
    end
    if updateBtn and ui.hit(updateBtn, x, BY()) then
      if hollow.confirmNative("Restart to update", (hollow.name or "HollowOS") .. " " .. tostring(hollow.updater.installed)
          .. " is installed. Close all apps and restart now?") then os.reboot() end
      wm.redraw()
      return
    end
    if ui.hit(menuBtn, x, BY()) then
      if menu and not menu.quick and not menu.tile and not menu.widgets then closeMenu() else menu = nil; openMenu() end
      return
    end
    if widgetBtn and ui.hit(widgetBtn, x, BY()) then
      if menu and menu.widgets then closeMenu() else menu = nil; openWidgets() end
      return
    end
    if clockBtn and ui.hit(clockBtn, x, BY()) then
      if toast then toast, toastTimer = nil, nil end
      if menu and menu.quick then closeMenu() else menu = nil; openQuick() end
      return
    end
    for _, r in ipairs(tabRects) do
      if x >= r.x and x < r.x + r.w then
        if x >= r.closeX then
          r.proc.dead = true
          reap()
        elseif r.proc == focused and isWin() then
          focus(nil) -- like Windows: clicking the app you're in minimises it
        else
          focus(r.proc)
        end
        return
      end
    end
  end

  local function desktopClick(x, y, button)
    if isPhone() and phoneSearch and ui.hit(phoneSearch, x, y) then menuFilter = ""; openMenu(); return end
    for _, c in ipairs(statusChips) do
      if ui.hit(c, x, y) then wm.openApp(c.app); return end
    end
    if button == 2 then
      for _, t in ipairs(desktopTiles) do
        if ui.hit(t, x, y) then openTileMenu(t.app, x, y); return end
      end
      openDeskMenu(x, y)
      return
    end
    if desktopNav then
      if ui.hit(desktopNav.prev, x, y) then desktopPage = math.max(1, desktopPage - 1); wm.redraw(); return end
      if ui.hit(desktopNav.next, x, y) then desktopPage = math.min(desktopPages, desktopPage + 1); wm.redraw(); return end
    end
    for _, t in ipairs(desktopTiles) do
      if ui.hit(t, x, y) then wm.openApp(t.app.id); return end
    end
  end

  local function broadcast(ev)
    local list = {}
    for _, s in ipairs(services) do list[#list + 1] = s end
    for _, p in ipairs(procs) do list[#list + 1] = p end
    for _, p in ipairs(list) do resume(p, ev) end
  end

  -- Main loop ----------------------------------------------------------------

  function wm.run(opts)
    opts = opts or {}
    native.setBackgroundColor(theme.bg)
    native.clear()
    clockTimer = os.startTimer(1)
    for _, s in ipairs(opts.services or {}) do wm.service(s.title, s.path) end
    if opts.lockFn then wm.lock(opts.lockFn) else wm.redraw() end
    native.flush(true)
    local lastInput = os.clock()

    while running do
      local ev = table.pack(os.pullEventRaw())
      local e = ev[1]
      if INPUT[e] then lastInput = os.clock() end
      -- lock by itself after a while with nobody using it (Settings > Auto-lock)
      if e == "timer" and ev[2] == clockTimer and not locker and opts.autoLock then
        local mins = opts.autoLock()
        if mins and mins > 0 and os.clock() - lastInput >= mins * 60 then
          lastInput = os.clock()
          hollow.lockScreen()
        end
      end

      if locker then
        if INPUT[e] then
          resume(locker, ev)
        elseif e == "timer" and ev[2] == clockTimer then
          clockTimer = os.startTimer(1)
        elseif e == "timer" and ev[2] == toastTimer then
          toast, toastTimer = nil, nil
        elseif e ~= "hollow_redraw" then
          resume(locker, ev)
          broadcast(ev)
        end

      elseif e == "mouse_click" or e == "mouse_up" or e == "mouse_drag" or e == "mouse_scroll" then
        local x, y = ev[3], ev[4]
        if menu and not (isPhone() and (y == 1 or y == H)) then
          if e == "mouse_click" then menuClick(x, y) end
        elseif isPhone() and (y == 1 or y == H) then
          if e == "mouse_click" then
            if y == 1 then
              if toast then toast, toastTimer = nil, nil end
              if menu and menu.quick then closeMenu() else menu = nil; openQuick() end
            elseif ui.hit(navBtns.back or {}, x, y) then
              -- back: close what's open, or the app you're in (and go to the one before)
              if menu then closeMenu()
              elseif focused then focused.dead = true; reap() end
            elseif ui.hit(navBtns.home or {}, x, y) then menu = nil; focus(nil)
            elseif ui.hit(navBtns.recent or {}, x, y) then
              if menu and menu.recents then closeMenu() else menu = nil; openRecents() end
            end
          end
        elseif toast and toastRect and e == "mouse_click" and ui.hit(toastRect, x, y) then
          -- a click on the pop-up closes it; anywhere but its x opens Alerts
          local closeX = x >= toastRect.x + toastRect.w - 3 and y == toastRect.y
          toast, toastTimer, toastRect = nil, nil, nil
          wm.redraw()
          if not closeX then
            local found = false
            for _, p in ipairs(procs) do if p.title == "Alerts" then focus(p); found = true end end
            if not found then wm.openApp("alerts") end
          end
        elseif y == BY() then
          if e == "mouse_click" then barClick(x) end
        elseif focused and isWin() and e == "mouse_click" and y == APPY() and x >= W - 6 and titleButtons(focused) then
          if x >= W - 2 then focused.dead = true; reap()  -- x: close
          elseif x <= W - 4 then focus(nil) end          -- _: minimise to the desktop
        elseif focused then
          resume(focused, { e, ev[2], x, y - APPY() + 1, n = 4 })
        elseif e == "mouse_click" then
          desktopClick(x, y, ev[2])
        elseif e == "mouse_scroll" and desktopPages > 1 then
          desktopPage = math.max(1, math.min(desktopPages, desktopPage + ev[2]))
          wm.redraw()
        end

      elseif (e == "key" or e == "key_up") and (ev[2] == keys.leftAlt or ev[2] == keys.rightAlt) then
        altHeld = (e == "key")
        if focused then resume(focused, ev) end

      elseif e == "key" and ev[2] == keys.f2 and not locker then
        pendingShot = true

      elseif e == "key" and ev[2] == keys.tab and altHeld and #procs > 0 then
        -- Alt+Tab: the next open app (and round to the first)
        local nxt = 1
        for i, p in ipairs(procs) do if p == focused then nxt = i % #procs + 1 end end
        menu = nil
        focus(procs[nxt])

      elseif e == "char" or e == "key" or e == "key_up" or e == "paste" or e == "terminate" then
        if menu and (menu.quick or menu.tile or menu.widgets) then
          if e == "key" or e == "char" then closeMenu() end
        elseif menu then
          -- type to search the apps; Enter opens the first match
          if e == "char" then menuFilter = menuFilter .. ev[2]; openMenu()
          elseif e == "key" and ev[2] == keys.backspace then
            if menuFilter == "" then closeMenu() else menuFilter = menuFilter:sub(1, -2); openMenu() end
          elseif e == "key" and (ev[2] == keys.enter or ev[2] == keys.numPadEnter) then
            local first
            for _, it in ipairs(menu.items) do if it.app or (it.action and not it.inert and not it.search) then first = it; break end end
            closeMenu()
            if first and first.app then wm.openApp(first.app.id) elseif first then doAction(first.action, first) end
          elseif e == "key" and (ev[2] == keys.tab or ev[2] == keys.delete or ev[2] == keys.up or ev[2] == keys.down
              or ev[2] == keys.left or ev[2] == keys.right or ev[2] == keys.home) then
            closeMenu()
          end
        elseif focused then
          resume(focused, ev)
        end

      elseif e == "timer" and ev[2] == clockTimer then
        clockTimer = os.startTimer(1)
        if not focused and not menu then wm.redraw() else drawBar() end
        restoreCursor()

      elseif e == "timer" and ev[2] == toastTimer then
        toast, toastTimer, toastRect = nil, nil, nil
        if isWin() or isPhone() then wm.redraw() else drawBar() end
        restoreCursor()

      elseif e == "hollow_wallpaper" then
        loadWallpaper()
        wm.redraw()

      elseif e == "hollow_restyle" then
        -- new colour scheme: the screen, apps and monitors all draw again
        theme.apply(native)
        for _, p in ipairs(procs) do
          theme.apply(p.win) -- each window keeps its own copy of the colours
          p.win.setBackgroundColour(theme.bg); p.win.clear()
          resume(p, { "term_resize", n = 1 })
        end
        for _, sv in ipairs(services) do if sv.win then theme.apply(sv.win) end end
        if locker then theme.apply(locker.win) end
        wm.redraw()

      elseif e == "hollow_layout" then
        -- Settings changed the layout: move every app window and draw it all again
        for _, p in ipairs(procs) do
          p.win.reposition(1, APPY(), W, APPH())
          p.win.hollowControls = isWin()
          resume(p, { "term_resize", n = 1 })
        end
        menu = nil
        wm.redraw()

      elseif e == "hollow_redraw" then
        wm.redraw()

      else
        broadcast(ev)
      end

      reap()
      if toast and (isWin() or isPhone()) and not menu then drawToast() end
      restoreCursor()
      native.flush()
      if pendingShot and not menu then pendingShot = false; screenshot() end
    end
  end

  return wm
end
]] },
  { path = "hollow/services/announce.lua", data = [[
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
]] },
  { path = "hollow/services/calendar.lua", data = [[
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
]] },
  { path = "hollow/services/cameras.lua", data = [[
-- HollowOS service: Hollow Cameras.
-- Finds every camera connected to this computer (peripheral type "hollow_camera": anything with
-- getFrame and getEntities), raises motion alerts, and lets other HollowOS computers with the same
-- share code (a pocket, another base computer) watch and turn these cameras over rednet.
--
-- The camera's Lua methods: getFrame(w, h) -> rows of blit colours, getEntities(), getInfo(),
-- getName() / setName(name), getRotation() -> yaw, pitch, zoom, setRotation(yaw, pitch), setZoom(z),
-- getFacing(), getId(). Event: camera_motion (peripheral, camera name, kind, entity name, distance).
--
-- Camera Screens (peripheral type "hollow_camera_screen": anything with setCamera) show a camera's
-- real in-game picture, drawn by the mod on the player's game. HollowOS only chooses what they
-- show: setCamera(cameraId or nil), getCamera() -> cameraId, getName() / setName(name).

local PROTOCOL = "hollow_cam"
local LIST_EVERY = 30   -- seconds between asking the network which cameras it has
local FORGET = 95       -- seconds before a computer that stopped answering is dropped
local WAIT = 2          -- seconds to wait for another computer to answer

local cfg = hollow.config
cfg.cameras = cfg.cameras or {}
local cc = cfg.cameras
-- players alert; mobs are only logged (like the radar)
if cc.alerts == nil then cc.alerts = { player = true } end
if cc.sharp == nil then cc.sharp = true end

local cams = { list = {}, screens = {}, remote = {}, log = {}, updated = nil }
hollow.cameras = cams

local KINDS = { player = "Player", hostile = "Hostile mob", passive = "Animal", item = "Item" }
cams.KINDS = KINDS
-- what a computer on the network may ask a camera to do
local ALLOWED = { getFrame = true, getEntities = true, getInfo = true, getRotation = true, getName = true,
  setRotation = true, setZoom = true, setName = true, getFacing = true, getId = true,
  setCamera = true, getCamera = true }

local function has(methods, m) for _, x in ipairs(methods) do if x == m then return true end end end
local function code() return cfg.share and cfg.share.code end
function cams.networkReady() return code() ~= nil and code() ~= "" end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

local function send(to, msg)
  if not cams.networkReady() or not openModems() then return false end
  msg.code, msg.from = code(), os.getComputerID()
  if to then rednet.send(to, msg, PROTOCOL) else rednet.broadcast(msg, PROTOCOL) end
  return true
end

local function find()
  local out, screens = {}, {}
  for _, n in ipairs(peripheral.getNames()) do
    local m = peripheral.getMethods(n) or {}
    if has(m, "getFrame") and has(m, "getEntities") then
      local ok, info = pcall(peripheral.call, n, "getInfo")
      info = (ok and type(info) == "table") and info or {}
      if info.id == nil and has(m, "getId") then
        local ok2, id = pcall(peripheral.call, n, "getId")
        if ok2 then info.id = id end
      end
      out[#out + 1] = { name = n, label = tostring(info.name or n), info = info }
    elseif has(m, "setCamera") then
      local ok, nm = pcall(peripheral.call, n, "getName")
      local ok2, showing = pcall(peripheral.call, n, "getCamera")
      screens[#screens + 1] = { name = n, label = tostring(ok and nm or n), showing = ok2 and showing or nil }
    end
  end
  table.sort(out, function(a, b) return a.label:lower() < b.label:lower() end)
  table.sort(screens, function(a, b) return a.label:lower() < b.label:lower() end)
  return out, screens
end

local function brief()
  local t = {}
  for _, c in ipairs(cams.list) do t[#t + 1] = { name = c.name, label = c.label, info = c.info } end
  local sc = {}
  for _, c in ipairs(cams.screens) do sc[#sc + 1] = { name = c.name, label = c.label, showing = c.showing } end
  return t, sc
end

function cams.refresh()
  cams.list, cams.screens = find()
  cams.updated = os.clock()
  os.queueEvent("hollow_cameras")
end

-- Every camera this computer can watch: its own, then the network's.
-- Each: { key, name, label, src (computer id, nil for here), from (computer label), info }
function cams.all()
  local out = {}
  for _, c in ipairs(cams.list) do
    out[#out + 1] = { key = "here/" .. c.name, name = c.name, label = c.label, info = c.info }
  end
  local ids = {}
  for id in pairs(cams.remote) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local r = cams.remote[id]
    for _, c in ipairs(r.cams or {}) do
      out[#out + 1] = { key = id .. "/" .. c.name, name = c.name, label = c.label, src = id, from = r.label, info = c.info }
    end
  end
  return out
end

-- Every Camera Screen: here, then the network's. Each: { key, name, label, src, from, showing }
function cams.allScreens()
  local out = {}
  for _, c in ipairs(cams.screens) do out[#out + 1] = { key = "here/" .. c.name, name = c.name, label = c.label, showing = c.showing } end
  local ids = {}
  for id in pairs(cams.remote) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local r = cams.remote[id]
    for _, c in ipairs(r.screens or {}) do
      out[#out + 1] = { key = id .. "/" .. c.name, name = c.name, label = c.label, src = id, from = r.label, showing = c.showing }
    end
  end
  return out
end

-- A camera's id for Camera Screens (the mod's id, or nil if this camera doesn't have one)
function cams.idOf(cam)
  if cam.info and cam.info.id ~= nil then return cam.info.id end
  local ok, id = cams.call(cam, "getId")
  if ok and id ~= nil then cam.info = cam.info or {}; cam.info.id = id; return id end
end

-- Shows a camera (or nothing, cam = nil) on a Camera Screen
function cams.show(screen, cam)
  local id = nil
  if cam then
    id = cams.idOf(cam)
    if id == nil then return false, "this camera has no id (update the Hollow Cameras mod)" end
  end
  local ok, err = cams.call(screen, "setCamera", id)
  if ok then
    screen.showing = id
    if not screen.src then cams.refresh() end
  end
  return ok, err
end

-- Calls a camera's method, here or on another computer. Returns ok, result...
-- For another computer this waits up to WAIT seconds; any other events that arrive meanwhile are
-- put back in the queue, so clicks and timers aren't lost.
local nextId = 0
function cams.call(cam, method, ...)
  if not cam.src then
    return pcall(peripheral.call, cam.name, method, ...)
  end
  nextId = nextId + 1
  local myId = nextId
  if not send(cam.src, { op = "call?", name = cam.name, method = method, args = table.pack(...), id = myId }) then
    return false, "Set the same share code (Network) on both computers to watch cameras over the network"
  end
  local timer = os.startTimer(WAIT)
  local held = {}
  local result
  while true do
    local ev = table.pack(os.pullEventRaw())
    if ev[1] == "rednet_message" and ev[4] == PROTOCOL and type(ev[3]) == "table" and ev[3].op == "call"
      and ev[3].id == myId and ev[2] == cam.src then
      local m = ev[3]
      result = { m.ok, table.unpack(m.result or {}, 1, m.result and m.result.n or 0) }
      result.n = 1 + (m.result and m.result.n or 0)
      break
    elseif ev[1] == "timer" and ev[2] == timer then
      result = { false, "no answer from " .. ((cams.remote[cam.src] or {}).label or ("computer " .. cam.src)), n = 2 }
      break
    elseif ev[1] == "terminate" then
      held[#held + 1] = ev
      result = { false, "stopped", n = 2 }
      break
    else
      held[#held + 1] = ev
    end
  end
  os.cancelTimer(timer)
  for _, ev in ipairs(held) do os.queueEvent(table.unpack(ev, 1, ev.n)) end
  return table.unpack(result, 1, result.n)
end

-- Turns a camera by yaw/pitch degrees and changes zoom by a factor. Returns the new yaw, pitch, zoom.
function cams.turn(cam, dyaw, dpitch, zoomBy)
  local ok, yaw, pitch, zoom = cams.call(cam, "getRotation")
  if not ok then return nil, yaw end
  yaw, pitch, zoom = tonumber(yaw) or 0, tonumber(pitch) or 0, tonumber(zoom) or 1
  if (dyaw or 0) ~= 0 or (dpitch or 0) ~= 0 then
    local ok2, y2, p2 = cams.call(cam, "setRotation", yaw + (dyaw or 0), pitch + (dpitch or 0))
    if ok2 then yaw, pitch = tonumber(y2) or yaw + (dyaw or 0), tonumber(p2) or pitch + (dpitch or 0) end
  end
  if zoomBy and zoomBy ~= 1 then
    local ok3, z2 = cams.call(cam, "setZoom", math.max(1, math.min(4, zoom * zoomBy)))
    if ok3 then zoom = tonumber(z2) or zoom end
  end
  return yaw, pitch, zoom
end

local function trusted(name)
  if not name then return false end
  if cfg.user and cfg.user:lower() == tostring(name):lower() then return true end
  for _, t in ipairs((cfg.intruders and cfg.intruders.trusted) or {}) do
    if t:lower() == tostring(name):lower() then return true end
  end
  return false
end
cams.trusted = trusted

local function alert(text, bad)
  hollow.notify(text, 6)
  if hollow.security then pcall(hollow.security.addLog, text, bad and "alert" or "info") end
end

local function onMotion(per, camName, kind, who, distance)
  kind = tostring(kind or "")
  local entry = { at = os.clock(), time = textutils.formatTime(os.time(), false), day = os.day(), camera = tostring(camName or per),
    kind = kind, who = tostring(who or "?"), dist = tonumber(distance) and math.floor(tonumber(distance)) or nil }
  table.insert(cams.log, 1, entry)
  while #cams.log > 80 do table.remove(cams.log) end
  os.queueEvent("hollow_cameras")
  local friend = kind == "player" and trusted(who)
  if cc.alerts[kind] and not friend then
    local text = "Camera " .. entry.camera .. ": " .. entry.who .. (KINDS[kind] and kind ~= "player" and (" (" .. KINDS[kind] .. ")") or "")
      .. (entry.dist and (", " .. entry.dist .. " m") or "")
    alert(text, kind == "player" or kind == "hostile")
    -- tell the pocket and the other computers too
    send(nil, { op = "motion", text = text, camera = entry.camera, kind = kind, who = entry.who, dist = entry.dist })
    if kind == "player" and cc.lockdown and hollow.security and not hollow.security.locked then
      pcall(hollow.security.lock, "Camera " .. entry.camera .. ": " .. entry.who)
    end
  end
end

local function onMessage(from, m)
  if type(m) ~= "table" or not cams.networkReady() or m.code ~= code() then return end
  if m.op == "list?" then
    local cl, sc = brief()
    send(from, { op = "list", label = os.getComputerLabel() or ("Computer #" .. os.getComputerID()), cams = cl, screens = sc })
  elseif m.op == "list" then
    local sc = type(m.screens) == "table" and m.screens or {}
    if (type(m.cams) == "table" and #m.cams > 0) or #sc > 0 then
      cams.remote[from] = { label = tostring(m.label or ("Computer #" .. from)), cams = type(m.cams) == "table" and m.cams or {}, screens = sc, seen = os.clock() }
    else
      cams.remote[from] = nil
    end
    os.queueEvent("hollow_cameras")
  elseif m.op == "call?" then
    if (m.id or 0) == 0 then return end
    local ok, res
    if not ALLOWED[m.method] then ok, res = false, { "not allowed", n = 1 }
    else
      local here = false
      for _, c in ipairs(cams.list) do if c.name == m.name then here = true end end
      for _, c in ipairs(cams.screens) do if c.name == m.name then here = true end end
      if not here then ok, res = false, { "no such camera", n = 1 }
      else
        local args = type(m.args) == "table" and m.args or { n = 0 }
        local r = table.pack(pcall(peripheral.call, m.name, m.method, table.unpack(args, 1, args.n or #args)))
        ok, res = r[1], { n = r.n - 1 }
        for i = 2, r.n do res[i - 1] = r[i] end
      end
    end
    send(from, { op = "call", id = m.id, ok = ok, result = res })
    if m.method == "setName" or m.method == "setCamera" then cams.refresh(); cams.ask() end
  elseif m.op == "motion" then
    local text = tostring(m.text or "Camera: motion")
    table.insert(cams.log, 1, { at = os.clock(), time = textutils.formatTime(os.time(), false), day = os.day(), camera = tostring(m.camera or "?"),
      kind = tostring(m.kind or ""), who = tostring(m.who or "?"), dist = tonumber(m.dist), from = (cams.remote[from] or {}).label })
    while #cams.log > 80 do table.remove(cams.log) end
    if cc.alerts[m.kind] then hollow.notify(text, 6) end
    os.queueEvent("hollow_cameras")
  end
end

function cams.ask()
  local cl, sc = brief()
  if #cl > 0 or #sc > 0 then send(nil, { op = "list", label = os.getComputerLabel() or ("Computer #" .. os.getComputerID()), cams = cl, screens = sc }) end
  send(nil, { op = "list?" })
end

cams.refresh()
openModems()
cams.ask()
local timer = os.startTimer(LIST_EVERY)
local infoTimer = os.startTimer(10)
while true do
  local e, a, b, c, d, f = os.pullEvent()
  if e == "camera_motion" then pcall(onMotion, a, b, c, d, f)
  elseif e == "rednet_message" and c == PROTOCOL then pcall(onMessage, a, b)
  elseif e == "peripheral" or e == "peripheral_detach" then
    local before = #cams.list + #cams.screens
    cams.refresh()
    if #cams.list + #cams.screens ~= before then openModems(); cams.ask() end
  elseif e == "timer" and a == timer then
    local now = os.clock()
    for id, r in pairs(cams.remote) do if now - r.seen > FORGET then cams.remote[id] = nil end end
    cams.ask()
    timer = os.startTimer(LIST_EVERY)
  elseif e == "timer" and a == infoTimer then
    pcall(cams.refresh)
    infoTimer = os.startTimer(10)
  end
end
]] },
  { path = "hollow/services/map.lua", data = [[
-- HollowOS service: everything the Map shows.
--   me        this computer's position: from GPS (gps.locate) or set by hand in the Map app
--   players   from an Advanced Peripherals Player Detector (playerDetector), if one is attached
--   beacons   other HollowOS computers sharing their position over rednet ("hollow_map")
--   waypoints saved places (in the config)

local cfg = hollow.config
local PROTOCOL = "hollow_map"
local PLAYERS_EVERY = 2
local GPS_EVERY = 60
local BEACON_EVERY = 10
local BEACON_TTL = 45

cfg.map = cfg.map or {}
local mc = cfg.map
mc.waypoints = mc.waypoints or {}   -- { { name, x, y, z, dim, colour } }
mc.dim = mc.dim or "minecraft:overworld"
if mc.share == nil then mc.share = true end

local map = {
  me = mc.home and { x = mc.home.x, y = mc.home.y, z = mc.home.z, source = "set" } or nil,
  players = {},  -- name -> { x, y, z, dim, health }
  beacons = {},  -- id -> { label, x, y, z, dim, seen, pocket }
  detector = nil,
}
hollow.map = map

local function changed() os.queueEvent("hollow_map") end

-- Short dimension names for lists.
function map.dimName(d)
  d = tostring(d or "?")
  local n = d:match(":(.+)$") or d
  n = n:gsub("_", " ")
  return n
end

-- Distance and compass direction from this computer.
function map.bearing(x, z)
  if not map.me then return nil end
  local dx, dz = x - map.me.x, z - map.me.z
  local dist = math.floor(math.sqrt(dx * dx + dz * dz) + 0.5)
  if dist < 2 then return dist, "here" end
  local ang = math.deg(math.atan2(dx, -dz)) % 360 -- 0 = north (-z), 90 = east (+x)
  local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
  return dist, dirs[math.floor((ang + 22.5) / 45) % 8 + 1]
end

function map.setHome(x, y, z, dim)
  mc.home = { x = x, y = y, z = z }
  if dim then mc.dim = dim end
  map.me = { x = x, y = y, z = z, source = "set" }
  hollow.saveConfig()
  changed()
end

function map.clearHome()
  mc.home = nil
  map.me = nil
  hollow.saveConfig()
  os.queueEvent("hollow_map_gps")
end

function map.addWaypoint(w)
  table.insert(mc.waypoints, w)
  hollow.saveConfig()
  changed()
end

function map.removeWaypoint(i)
  table.remove(mc.waypoints, i)
  hollow.saveConfig()
  changed()
end

-- Every marker to draw, in this dimension or all: { kind, name, x, y, z, dim, colour, info }
function map.markers()
  local list = {}
  if map.me then
    list[#list + 1] = { kind = "me", name = os.getComputerLabel() or "This computer", x = map.me.x, y = map.me.y,
      z = map.me.z, dim = mc.dim }
  end
  for _, w in ipairs(mc.waypoints) do
    list[#list + 1] = { kind = "waypoint", name = w.name, x = w.x, y = w.y, z = w.z, dim = w.dim or mc.dim, colour = w.colour }
  end
  for name, p in pairs(map.players) do
    list[#list + 1] = { kind = "player", name = name, x = p.x, y = p.y, z = p.z, dim = p.dim, health = p.health }
  end
  for id, b in pairs(map.beacons) do
    list[#list + 1] = { kind = b.pocket and "pocket" or "computer", name = b.label or ("#" .. id), x = b.x, y = b.y,
      z = b.z, dim = b.dim }
  end
  return list
end

-- Position sources -----------------------------------------------------------------

local function locate()
  if mc.home then return end
  if not gps then return end
  local x, y, z = gps.locate(2)
  if x then
    local was = map.me
    map.me = { x = math.floor(x), y = math.floor(y), z = math.floor(z), source = "gps" }
    if not was or was.x ~= map.me.x or was.z ~= map.me.z then changed() end
  end
end

local function pollPlayers()
  local det
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "playerDetector" then det = peripheral.wrap(n); map.detector = n; break end
  end
  if not det then
    if map.detector then map.detector = nil; map.players = {}; changed() end
    return
  end
  local ok, names = pcall(det.getOnlinePlayers)
  if not ok or type(names) ~= "table" then return end
  local now = {}
  for _, name in ipairs(names) do
    local ok2, p = pcall(det.getPlayerPos, name)
    if ok2 and type(p) == "table" and p.x then
      now[name] = { x = math.floor(p.x), y = math.floor(p.y or 0), z = math.floor(p.z), dim = p.dimension, health = p.health }
    end
  end
  map.players = now
  changed()
end

local function openModems()
  local any = false
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" then
      if not rednet.isOpen(n) then pcall(rednet.open, n) end
      any = true
    end
  end
  return any
end

local function beacon()
  if not mc.share or not map.me or not openModems() then return end
  rednet.broadcast({ type = "pos", label = os.getComputerLabel() or ("#" .. os.getComputerID()),
    x = map.me.x, y = map.me.y, z = map.me.z, dim = mc.dim, pocket = pocket ~= nil }, PROTOCOL)
end

-- Terrain: an Advanced Peripherals Geo Scanner on this computer (or turtle) fills in the ground
-- around it for the Map, and every HollowOS computer shares what it has.
local terrain = dofile(hollow.root .. "/lib/terrain.lua")(hollow)
local SCAN_EVERY = 20
mc.terrain = (mc.terrain ~= false)

local function scanner()
  for _, n in ipairs(peripheral.getNames()) do
    local t = peripheral.getType(n)
    if t == "geoScanner" or t == "geo_scanner" then return peripheral.wrap(n), n end
  end
end
map.scanner = function() return scanner() ~= nil end

local function shareChunks(keys)
  if #keys == 0 or not openModems() then return end
  -- in batches, so no single message is huge
  for i = 1, #keys, 32 do
    local part = {}
    for k = i, math.min(#keys, i + 31) do part[#part + 1] = keys[k] end
    rednet.broadcast({ type = "terrain", chunks = terrain.pack(part) }, PROTOCOL)
  end
end

local lastScanPos = nil
local function scan()
  local sc = scanner()
  if not sc then return end
  -- a turtle moves: find where it is now before scanning
  local x, y, z
  if turtle then
    x, y, z = gps.locate(1)
    if not x then return end
    x, y, z = math.floor(x), math.floor(y), math.floor(z)
  elseif map.me then
    x, y, z = map.me.x, map.me.y, map.me.z
  else return end
  -- a computer that hasn't moved only needs to look again now and then (things get built)
  local here = x .. "," .. y .. "," .. z
  if lastScanPos == here and math.random(6) > 1 then return end
  local r = mc.scanRadius or 16
  local ok, blocks, err = pcall(sc.scan, r)
  if (not ok or not blocks) and r > 8 then ok, blocks, err = pcall(sc.scan, 8); if ok and blocks then mc.scanRadius = 8 end end
  if not ok or type(blocks) ~= "table" then map.scanError = tostring(err or blocks); return end
  map.scanError = nil
  lastScanPos = here
  local changed = terrain.fromScan(mc.dim, x, y, z, blocks)
  shareChunks(changed)
end

-- Main --------------------------------------------------------------------------------
-- One timer drives everything and is re-armed after each round: gps.locate waits a couple of
-- seconds and swallows other events meanwhile, so separate timers could be lost.

local last = { players = -100, gps = -100, beacon = -100, scan = -100, save = os.clock() }
-- ask the others for the terrain they know
if openModems() then rednet.broadcast({ type = "terrain?" }, PROTOCOL) end
local tick = os.startTimer(0)
while true do
  local e, a, b, c = os.pullEvent()
  if e == "timer" and a == tick then
    local now = os.clock()
    if now - last.players >= PLAYERS_EVERY then
      last.players = now
      pollPlayers()
      for id, bc in pairs(map.beacons) do
        if now - bc.seen > BEACON_TTL then map.beacons[id] = nil; changed() end
      end
    end
    if now - last.beacon >= BEACON_EVERY then last.beacon = now; beacon() end
    if now - last.gps >= GPS_EVERY then last.gps = now; locate() end
    if mc.terrain and now - last.scan >= SCAN_EVERY then last.scan = now; pcall(scan) end
    if now - last.save >= 60 then last.save = now; pcall(terrain.save) end
    tick = os.startTimer(1)
  elseif e == "hollow_map_gps" then
    last.gps = -100
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" and b.type == "pos"
      and tonumber(b.x) and tonumber(b.z) and a ~= os.getComputerID() then
    map.beacons[a] = { label = tostring(b.label or ("#" .. a)), x = tonumber(b.x), y = tonumber(b.y) or 0,
      z = tonumber(b.z), dim = b.dim and tostring(b.dim) or nil, seen = os.clock(), pocket = b.pocket == true }
    changed()
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" and b.type == "terrain" and a ~= os.getComputerID() then
    terrain.merge(b.chunks)
  elseif e == "rednet_message" and c == PROTOCOL and type(b) == "table" and b.type == "terrain?" and a ~= os.getComputerID() then
    -- a computer that just started wants the map: send what we have (only if we scan ourselves,
    -- so a whole network doesn't answer at once)
    if scanner() then
      local keys = {}
      for k in pairs(terrain.chunks) do keys[#keys + 1] = k end
      shareChunks(keys)
    end
  elseif e == "playerJoin" or e == "playerLeave" or e == "playerChangedDimension"
      or e == "peripheral" or e == "peripheral_detach" then
    last.players = -100
  end
end
]] },
  { path = "hollow/services/network.lua", data = [[
-- HollowOS service: your network of HollowOS computers (and pockets and displays) over rednet.
-- Every computer with the same network code (the Share code in Alerts) says hello every 15 seconds,
-- so the Network app can list them; they can be updated, restarted or restyled from one place,
-- and users can send each other messages with delivered and read receipts.

local PROTOCOL = "hollow_net"
local HELLO = 15
local cfg = hollow.config
cfg.share = cfg.share or {}

local net = { peers = {}, inbox = {}, outbox = {}, unread = 0 }
hollow.net = net

local BOX = "/hollow/data/messages.db"

local function save()
  local f = fs.open(BOX, "w")
  if f then f.write(textutils.serialize({ inbox = net.inbox, outbox = net.outbox })); f.close() end
end
local function load()
  local f = fs.open(BOX, "r")
  if not f then return end
  local t = textutils.unserialize(f.readAll() or "")
  f.close()
  if type(t) == "table" then net.inbox, net.outbox = t.inbox or {}, t.outbox or {} end
  net.unread = 0
  for _, m in ipairs(net.inbox) do if not m.read then net.unread = net.unread + 1 end end
end

local function code() return cfg.share.code end
function net.ready() return code() ~= nil and code() ~= "" end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end
function net.hasModem() return openModems() end

local function label() return os.getComputerLabel() or ("Computer #" .. os.getComputerID()) end
local function me() return (hollow.user and hollow.user()) or cfg.user or "?" end

local function send(to, msg)
  if not net.ready() or not openModems() then return false end
  msg.code = code()
  msg.from = os.getComputerID()
  if to then rednet.send(to, msg, PROTOCOL) else rednet.broadcast(msg, PROTOCOL) end
  return true
end

local function hello()
  send(nil, { type = "hello", label = label(), user = me(), version = hollow.version, edition = hollow.name,
    pocket = pocket ~= nil, uptime = math.floor(os.clock()), locked = hollow.security and hollow.security.locked or false })
end

-- Commands to another computer (or nil for all of them): "update", "restart", or
-- "style" with { scheme, accent, layout }
function net.command(to, cmd, args)
  return send(to, { type = "cmd", cmd = cmd, args = args })
end

-- A message to a computer id (or nil for everyone). Returns the message.
function net.message(to, text, toLabel)
  local m = { toLabel = toLabel, mid = os.getComputerID() .. "-" .. os.epoch("utc"), to = to, text = text, user = me(),
    time = textutils.formatTime(os.time(), false), day = os.day(), state = "sent" }
  if not send(to, { type = "msg", mid = m.mid, text = text, user = m.user, label = label(), time = m.time, day = m.day, all = to == nil }) then
    m.state = "not sent"
  end
  table.insert(net.outbox, 1, m)
  while #net.outbox > 50 do table.remove(net.outbox) end
  save()
  os.queueEvent("hollow_messages")
  return m
end

-- An announcement for every HollowOS computer on the network
function net.announce(text) return send(nil, { type = "announce", text = text, label = label() }) end

-- Mark every message as read (and tell the senders)
function net.markRead()
  local changed = false
  for _, m in ipairs(net.inbox) do
    if not m.read then
      m.read = true
      changed = true
      send(m.fromId, { type = "read", mid = m.mid })
    end
  end
  net.unread = 0
  if changed then save(); os.queueEvent("hollow_messages") end
end

-- Quest progress: shared with every computer on the network that uses the same quest book
function net.quest(book, chapterId, questId, done)
  return send(nil, { type = "quest", book = book, chapter = chapterId, quest = questId, done = done and true or false, user = me() })
end

function net.questBulk(book, list)
  return send(nil, { type = "quest_bulk", book = book, list = list, user = me() })
end

function net.deleteAll(which)
  if which == "inbox" then net.inbox = {} else net.outbox = {} end
  save()
  os.queueEvent("hollow_messages")
end

local function onMessage(id, m)
  if type(m) ~= "table" or m.code ~= code() or id == os.getComputerID() then return end
  if m.type == "hello" then
    net.peers[id] = { id = id, label = tostring(m.label or id), user = m.user, version = m.version, edition = m.edition,
      pocket = m.pocket, uptime = m.uptime, locked = m.locked, seen = os.clock() }
    os.queueEvent("hollow_network")
  elseif m.type == "quest" and type(m.book) == "string" and type(m.quest) == "string" then
    local ok, qb = pcall(function() return dofile("/hollow/lib/questbook.lua")(hollow) end)
    if ok and qb then
      local was = qb.isDone(m.chapter, m.quest)
      qb.remote(m.book, m.chapter, m.quest, m.done)
      if m.done and not was then hollow.notify(tostring(m.user or "Someone") .. " finished a quest", 3) end
    end
  elseif m.type == "quest_bulk" and type(m.book) == "string" and type(m.list) == "table" then
    local ok, qb = pcall(function() return dofile("/hollow/lib/questbook.lua")(hollow) end)
    if ok and qb then qb.remoteBulk(m.book, m.list) end
  elseif m.type == "hello?" then
    hello()
  elseif m.type == "cmd" then
    -- "Remote control: off" in the Network app refuses everything but update checks
    if cfg.share.control == false and m.cmd ~= "update" then return end
    local who = (net.peers[id] and net.peers[id].label) or ("#" .. id)
    if hollow.security then pcall(hollow.security.addLog, "Network: " .. tostring(m.cmd) .. " from " .. who, "info") end
    if m.cmd == "update" and hollow.updater then
      hollow.notify("Checking for updates (asked by " .. who .. ")", 4)
      hollow.updater.check(true)
    elseif m.cmd == "restart" then
      hollow.notify("Restarting (asked by " .. who .. ")", 3)
      sleep(2)
      os.reboot()
    elseif m.cmd == "style" and type(m.args) == "table" then
      -- (a pocket keeps its phone layout)
      if m.args.layout and not pocket then cfg.layout = (m.args.layout == "classic") and "classic" or nil; hollow.saveConfig(); os.queueEvent("hollow_layout") end
      if m.args.accent then hollow.setAccent(m.args.accent) end
      if m.args.scheme then hollow.setScheme(m.args.scheme) end
    end
  elseif m.type == "announce" and type(m.text) == "string" then
    if hollow.announce and not hollow.config.noRemoteAnnounce then hollow.announce(m.text:sub(1, 200), { remote = true, from = m.label }) end
  elseif m.type == "msg" and type(m.text) == "string" then
    for _, x in ipairs(net.inbox) do if x.mid == m.mid then return end end
    table.insert(net.inbox, 1, { mid = m.mid, fromId = id, user = m.user, label = m.label, text = m.text:sub(1, 500),
      time = m.time, day = m.day, all = m.all })
    while #net.inbox > 50 do table.remove(net.inbox) end
    net.unread = net.unread + 1
    save()
    send(id, { type = "delivered", mid = m.mid })
    hollow.notify("Message from " .. tostring(m.user or m.label) .. ": " .. m.text:sub(1, 80), 6)
    os.queueEvent("hollow_messages")
  elseif (m.type == "delivered" or m.type == "read") and m.mid then
    for _, x in ipairs(net.outbox) do
      if x.mid == m.mid then
        x.readers = x.readers or {}
        if m.type == "read" then x.state = "read"; x.readers[id] = "read"
        elseif x.state ~= "read" then x.state = "delivered"; x.readers[id] = x.readers[id] or "delivered" end
      end
    end
    save()
    os.queueEvent("hollow_messages")
  end
end

-- The list of computers heard from in the last minute, newest first
function net.list()
  local out = {}
  for id, p in pairs(net.peers) do
    p.online = os.clock() - p.seen < HELLO * 4
    out[#out + 1] = p
  end
  table.sort(out, function(a, b)
    if a.online ~= b.online then return a.online end
    return a.label:lower() < b.label:lower()
  end)
  return out
end

function net.refresh()
  send(nil, { type = "hello?" })
  hello()
end

load()
openModems()
hello()
local timer = os.startTimer(HELLO)
while true do
  local e, a, b, c = os.pullEvent()
  if e == "timer" and a == timer then
    hello()
    timer = os.startTimer(HELLO)
  elseif e == "rednet_message" and c == PROTOCOL then
    onMessage(a, b)
  elseif e == "peripheral" then
    openModems()
  end
end
]] },
  { path = "hollow/services/share.lua", data = [[
-- HollowOS service: shares alerts between HollowOS computers over rednet (wireless or ender
-- modems, or cable). A pocket computer can show the base's alerts wherever you are.
-- Both ends need the same share code, so other players' computers can't send you fake alerts.

local PROTOCOL = "hollow_alert"
local cfg = hollow.config
cfg.share = cfg.share or {}
local sc = cfg.share

local share = { received = 0, sent = 0 }
hollow.share = share

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

function share.ready() return sc.code ~= nil and sc.code ~= "" end
function share.hasModem() return openModems() end

local function label() return os.getComputerLabel() or ("Computer #" .. os.getComputerID()) end

openModems()
while true do
  local e, a, b, c = os.pullEvent()
  if e == "hollow_log" then
    local text, kind = a, b
    -- only alerts (red security-log entries), and never ones that came from another computer
    if sc.send and share.ready() and kind == "alert" and not tostring(text):find("^%[from ") then
      if openModems() then
        rednet.broadcast({ code = sc.code, text = text, from = label(), kind = kind }, PROTOCOL)
        share.sent = share.sent + 1
      end
    end
  elseif e == "rednet_message" and c == PROTOCOL then
    local id, msg = a, b
    if sc.receive and share.ready() and type(msg) == "table" and msg.code == sc.code
        and id ~= os.getComputerID() and type(msg.text) == "string" then
      share.received = share.received + 1
      hollow.notify(tostring(msg.from or ("#" .. id)) .. ": " .. msg.text:sub(1, 200), 6)
    end
  elseif e == "peripheral" then
    openModems()
  end
end
]] },
  { path = "hollow/services/sounds.lua", data = [[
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
]] },
  { path = "hollow/services/startapp.lua", data = [[
-- HollowOS service: opens an edition's main app when the computer starts (HollowOS Pocket: Base).
local p = hollow.profile
if p and p.startApp and hollow.open then
  sleep(0.2) -- let the desktop draw first
  pcall(hollow.open, p.startApp)
end
]] },
  { path = "hollow/services/timers.lua", data = [[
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
]] },
  { path = "hollow/services/updater.lua", data = [[
-- HollowOS service: updates HollowOS from its GitHub repo.
-- The repo has manifest.lua at its root: the version, and every file with its SHA-256.
-- An update downloads every changed file, checks each hash, and only then swaps them in.
-- /hollow/data (settings, password, logs) is never touched.

local cfg = hollow.config
cfg.update = cfg.update or {}
local uc = cfg.update

-- First start after an update: show what's new (not on a brand-new install).
if cfg.seenVersion ~= hollow.version then
  local updated = cfg.seenVersion ~= nil
  cfg.seenVersion = hollow.version
  hollow.saveConfig()
  if updated and hollow.open then pcall(hollow.open, "whatsnew") end
end
-- an edition (HollowOS Pocket) updates from its own repo
local defaultRepo = (hollow.profile and hollow.profile.repo) or "Darkmoon-Hollow-Development/HollowOS"
if not uc.repo or (hollow.profile and hollow.profile.repo and uc.repo ~= defaultRepo) then uc.repo = defaultRepo end
uc.branch = uc.branch or "main"
uc.mode = uc.mode or "auto"         -- "auto" installs, "ask" tells you, "manual" only when you check
local FIRST_CHECK = 20               -- seconds after boot
local EVERY = 6 * 3600 * 1000        -- between checks, in real-world milliseconds
local STAGE = hollow.root .. "/.update"
local BACKUP = hollow.root .. "/.backup"
cfg.updateBackup = cfg.updateBackup or BACKUP
-- the backup may be on a disk (when the computer was short of room)
if cfg.updateBackup ~= BACKUP and fs.exists(cfg.updateBackup) then BACKUP = cfg.updateBackup end

local up = {
  current = hollow.version,
  latest = nil,      -- version on GitHub, once checked
  manifest = nil,
  state = "idle",    -- idle, checking, downloading, installing, ready (restart needed), error
  message = nil,
  progress = nil,    -- { done, total }
  ready = false,
}
hollow.updater = up

-- Files come from one exact commit, so a download never mixes two versions and GitHub's
-- five-minute cache of branch files doesn't matter. `ref` is set by up.check().
local ref = nil
local function raw(path)
  return "https://raw.githubusercontent.com/" .. uc.repo .. "/" .. (ref or uc.branch) .. "/" .. path
end

local function say(state, message)
  up.state, up.message = state, message
  os.queueEvent("hollow_update")
end

-- "1.10.2" > "1.9.9"
function up.newer(a, b)
  local function parts(v) local t = {}; for n in tostring(v):gmatch("%d+") do t[#t + 1] = tonumber(n) end; return t end
  local x, y = parts(a), parts(b)
  for i = 1, math.max(#x, #y) do
    local p, q = x[i] or 0, y[i] or 0
    if p ~= q then return p > q end
  end
  return false
end

local function get(url)
  if not http then return nil, "the internet is turned off for computers on this server" end
  local ok, res, err = pcall(http.get, { url = url, binary = true,
    headers = { ["User-Agent"] = "HollowOS/" .. hollow.version } })
  if not ok then return nil, tostring(res) end
  if not res then return nil, tostring(err) end
  local body = res.readAll() or ""
  res.close()
  return body
end

local function localHash(path)
  if not fs.exists(path) or fs.isDir(path) then return nil end
  local f = fs.open(path, "rb")
  local s = f.readAll() or ""
  f.close()
  return hollow.sha256(s)
end

-- The commit the branch points at now (GitHub's API answers with just the hash).
local function latestCommit()
  if not http then return nil end
  local ok, res = pcall(http.get, { url = "https://api.github.com/repos/" .. uc.repo .. "/commits/" .. uc.branch,
    headers = { ["Accept"] = "application/vnd.github.sha", ["User-Agent"] = "HollowOS/" .. hollow.version } })
  if not ok or not res then return nil end
  local sha = (res.readAll() or ""):match("^%x+$")
  res.close()
  return sha and #sha >= 7 and sha or nil
end

-- Fetches the manifest. Returns it, or nil and why.
function up.fetchManifest()
  ref = latestCommit() -- nil: fall back to the branch
  local body, err = get(raw("manifest.lua"))
  if not body then return nil, "Couldn't reach GitHub: " .. tostring(err) end
  local m = textutils.unserialize(body)
  if type(m) ~= "table" or not m.version or type(m.files) ~= "table" then
    return nil, "The repo's manifest.lua is missing or broken"
  end
  return m
end

-- Checks GitHub. If `install` (or auto mode), installs a newer version too.
function up.check(install)
  if up.state == "checking" or up.state == "downloading" or up.state == "installing" then return end
  say("checking", "Checking " .. uc.repo .. "...")
  local m, err = up.fetchManifest()
  uc.lastCheck = os.epoch("utc")
  hollow.saveConfig()
  if not m then say("error", err); return end
  up.manifest, up.latest = m, m.version
  if up.ready then say("ready", (hollow.name or "HollowOS") .. " " .. up.installed .. " is installed. Restart to finish."); return end
  if not up.newer(m.version, up.current) then
    say("idle", (hollow.name or "HollowOS") .. " " .. up.current .. " is up to date.")
    return
  end
  if install or uc.mode == "auto" then
    up.install()
  else
    say("available", (hollow.name or "HollowOS") .. " " .. m.version .. " is available.")
    hollow.notify("Update available: HollowOS " .. m.version, 6)
  end
end

local function fileOK(path, data, want)
  return hollow.sha256(data) == want
end

-- Downloads, checks and installs the manifest's version.
function up.install()
  local m = up.manifest
  if not m then return end
  -- what's changed
  local todo = {}
  for _, f in ipairs(m.files) do
    if type(f.path) == "string" and f.path:match("^[%w_%-/%.]+$") and not f.path:find("..", 1, true)
        and (f.path:sub(1, 7) == "hollow/" or f.path == "startup.lua") and f.path:sub(1, 12) ~= "hollow/data/" then
      if localHash("/" .. f.path) ~= f.sha256 then todo[#todo + 1] = f end
    end
  end
  -- the last update's backup and any half-finished download only take up room: clear them first
  if fs.exists(STAGE) then fs.delete(STAGE) end
  if fs.exists(BACKUP) then fs.delete(BACKUP) end
  if cfg.updateBackup and fs.exists(cfg.updateBackup) then fs.delete(cfg.updateBackup) end
  BACKUP = hollow.root .. "/.backup"
  -- room needed: how much bigger the changed files get (they replace the old ones)
  local need, old = 0, 0
  for _, f in ipairs(todo) do
    local cur = fs.exists("/" .. f.path) and fs.getSize("/" .. f.path) or 0
    old = old + cur
    need = need + (f.size or 0) - cur
  end
  -- the Recycle Bin gives way first (oldest first)
  if need > fs.getFreeSpace("/") - 2048 then pcall(function() dofile("/hollow/lib/trash.lua").makeRoom(need + 4096) end) end
  local free = fs.getFreeSpace("/")
  if need > free - 2048 then
    say("error", "Not enough disk space for the update (" .. math.ceil(need / 1024) .. "K more needed, "
      .. math.floor(free / 1024) .. "K free). Delete big files you don't need (old pictures in /images, "
      .. "programs in the root folder), then press Check now.")
    return
  end
  -- download everything into memory first and check every file, so nothing changes unless all of it is good
  say("downloading", "Downloading " .. (hollow.name or "HollowOS") .. " " .. m.version .. "...")
  local got = {}
  for i, f in ipairs(todo) do
    up.progress = { done = i - 1, total = #todo }
    os.queueEvent("hollow_update")
    local data, err = get(raw(f.path))
    if not data then say("error", "Download failed (" .. f.path .. "): " .. tostring(err)); return end
    if not fileOK(f.path, data, f.sha256) then
      say("error", "Download of " .. f.path .. " didn't match its checksum. Nothing was changed.")
      return
    end
    got[i] = data
  end
  up.progress = nil

  -- swap the files in, keeping the old ones in /hollow/.backup if there's room for them
  say("installing", "Installing " .. (hollow.name or "HollowOS") .. " " .. m.version .. "...")
  local backup = fs.getFreeSpace("/") - math.max(0, need) > old + 8192
  -- no room on the computer: a disk will do
  if not backup then
    local dir = dofile("/hollow/lib/disks.lua").place("backup", old + 8192)
    if dir and dir:match("^/disk") then BACKUP = dir; backup = true end
  end
  cfg.updateBackup = BACKUP
  hollow.saveConfig()
  for i, f in ipairs(todo) do
    local dest = "/" .. f.path
    if fs.exists(dest) then
      if backup then fs.copy(dest, BACKUP .. "/" .. f.path) end
      fs.delete(dest)
    end
    local h = fs.open(dest, "wb")
    h.write(got[i])
    h.close()
    got[i] = nil
  end
  -- files the new version no longer has (apps, libraries and services only)
  local keep = {}
  for _, f in ipairs(m.files) do keep["/" .. f.path] = true end
  for _, dir in ipairs({ "/hollow/apps", "/hollow/lib", "/hollow/services" }) do
    if fs.isDir(dir) then
      for _, name in ipairs(fs.list(dir)) do
        local p = dir .. "/" .. name
        if not keep[p] and not fs.isDir(p) then
          if backup then fs.move(p, BACKUP .. p) else fs.delete(p) end
        end
      end
    end
  end
  up.ready, up.installed = true, m.version
  if hollow.security then hollow.security.addLog("HollowOS updated to " .. m.version, "ok") end
  say("ready", (hollow.name or "HollowOS") .. " " .. m.version .. " is installed. Restart to finish.")
  hollow.notify((hollow.name or "HollowOS") .. " " .. m.version .. " installed: restart to finish", 8)
  os.queueEvent("hollow_redraw")
end

-- Puts back the files the last update replaced.
function up.rollback()
  if not fs.exists(BACKUP) then return false end
  local function walk(dir)
    for _, name in ipairs(fs.list(BACKUP .. dir)) do
      local p = dir .. "/" .. name
      if fs.isDir(BACKUP .. p) then walk(p)
      else
        if fs.exists(p) then fs.delete(p) end
        fs.copy(BACKUP .. p, p)
      end
    end
  end
  walk("")
  return true
end

function up.setMode(mode) uc.mode = mode; hollow.saveConfig() end

-- Main ----------------------------------------------------------------------

local timer = os.startTimer(FIRST_CHECK)
while true do
  local e, a = os.pullEvent()
  if e == "timer" and a == timer then
    local due = not uc.lastCheck or os.epoch("utc") - uc.lastCheck >= EVERY
    if uc.mode ~= "manual" and due and not up.ready then up.check(false) end
    timer = os.startTimer(600) -- look again in ten minutes whether a check is due
  elseif e == "hollow_update_check" then
    up.check(a == "install")
  elseif e == "hollow_update_install" then
    up.install()
  end
end
]] },
  { path = "startup.lua", data = [[
-- HollowOS by Darkmoon Hollow Development
shell.run("/hollow/boot.lua")
]] }
}

local DISPLAY = [[
]]

local args = { ... }
local function col(c) if term.isColour() then term.setTextColour(c) end end

if term.isColour() then
  term.setPaletteColour(colours.purple, 0x8656F3)
  term.setPaletteColour(colours.lightBlue, 0xBFD3FF)
end
term.clear(); term.setCursorPos(1, 1)
col(colours.purple); print("Darkmoon Hollow")
col(colours.lightBlue); print("HollowOS Pocket " .. VERSION .. " installer")
col(colours.white); print()

local function keepStartup(marker)
  if fs.exists("/startup.lua") then
    local f = fs.open("/startup.lua", "r"); local s = f.readAll(); f.close()
    if not s:find(marker, 1, true) then
      if fs.exists("/startup.old.lua") then fs.delete("/startup.old.lua") end
      fs.move("/startup.lua", "/startup.old.lua")
      col(colours.lightGrey); print("Your old startup.lua was saved as startup.old.lua")
    end
  end
end

if args[1] == "display" then
  print("This sets up HollowOS Display: this computer shows the status boards a HollowOS computer sends it, on its own monitors. It needs a wireless or ender modem.")
  write("Install? (y/n) ")
  if read():lower():sub(1, 1) ~= "y" then print("Cancelled."); return end
  keepStartup("hollow-display")
  local f = fs.open("/hollow-display.lua", "w"); f.write(DISPLAY); f.close()
  f = fs.open("/startup.lua", "w"); f.write('shell.run("/hollow-display.lua")\n'); f.close()
  col(colours.lime); print("HollowOS Display installed.")
  col(colours.white)
  write("Start it now? (y/n) ")
  if read():lower():sub(1, 1) == "y" then shell.run("/hollow-display.lua") end
  return
end

if args[1] == "uninstall" then
  write("Remove HollowOS from this computer? (y/n) ")
  if read():lower():sub(1, 1) ~= "y" then print("Cancelled."); return end
  fs.delete("/hollow")
  if fs.exists("/startup.lua") then
    local f = fs.open("/startup.lua", "r"); local s = f.readAll(); f.close()
    if s:find("hollow/boot.lua", 1, true) then fs.delete("/startup.lua") end
  end
  if fs.exists("/startup.old.lua") and not fs.exists("/startup.lua") then fs.move("/startup.old.lua", "/startup.lua") end
  col(colours.lime); print("HollowOS removed. Reboot to finish.")
  return
end

if not term.isColour() then
  col(colours.white)
  print("HollowOS needs an Advanced Computer (gold).")
  return
end

local updating = fs.exists("/hollow/boot.lua")
print(updating and "This updates HollowOS. Your settings and password are kept."
               or "This installs HollowOS and makes it start when the computer boots.")
write((updating and "Update" or "Install") .. "? (y/n) ")
if read():lower():sub(1, 1) ~= "y" then print("Cancelled."); return end

-- keep an existing, non-HollowOS startup program
keepStartup("hollow/boot.lua")
-- an old update's backup and leftover downloads only take up disk space
for _, p in ipairs({ "/hollow/.backup", "/hollow/.update" }) do if fs.exists(p) then fs.delete(p) end end

local w = term.getSize()
local _, y = term.getCursorPos()
for i, file in ipairs(FILES) do
  local f = fs.open("/" .. file.path, "w")
  f.write(file.data)
  f.close()
  term.setCursorPos(1, y)
  term.clearLine()
  col(colours.lightGrey)
  write(("[%d/%d] %s"):format(i, #FILES, file.path):sub(1, w))
end
fs.makeDir("/hollow/data")
print(); print()
col(colours.lime); print("HollowOS Pocket " .. VERSION .. " installed.")
col(colours.white)
write("Reboot now? (y/n) ")
if read():lower():sub(1, 1) == "y" then os.reboot() end
