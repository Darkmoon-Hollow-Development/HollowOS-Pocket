-- HollowOS boot: splash, first-run setup, login, then the desktop.
-- Darkmoon Hollow Development

local ROOT = "/hollow"
local VERSION = "1.44.1"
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
  { id = "dhd",       name = "DHD",       icon = "\7\7", bg = colors.red,      fg = colors.white },
  { id = "gatebook",  name = "Gate Book", icon = "GB", bg = colors.blue,      fg = colors.white },
  { id = "gatemap",   name = "Gate Network", icon = "GN", bg = colors.cyan,   fg = colors.black },
  { id = "security",  name = "Security",  icon = "!!", bg = colors.yellow,    fg = colors.black },
  { id = "storage",   name = "Storage",   icon = "RS", bg = colors.brown,     fg = colors.white },
  { id = "fusion",    name = "Fusion",    icon = "Fu", bg = colors.cyan,      fg = colors.black },
  { id = "fission",   name = "Fission",   icon = "Fi", bg = colors.lime,      fg = colors.black },
  { id = "reactors",  name = "Reactors",  icon = "Rx", bg = colors.orange,    fg = colors.black },
  { id = "turbines",  name = "Turbines",  icon = "Tb", bg = colors.lightBlue, fg = colors.black },
  { id = "boilers",   name = "Boilers",   icon = "Bo", bg = colors.cyan,      fg = colors.black },
  { id = "sps",       name = "SPS",       icon = "Sp", bg = colors.magenta,   fg = colors.black },
  { id = "miner",     name = "Digital Miner", icon = "Dm", bg = colors.gray,  fg = colors.white },
  { id = "trains",    name = "Trains",    icon = "Tr", bg = colors.brown,     fg = colors.white },
  { id = "kinetics",  name = "Kinetics",  icon = "Ki", bg = colors.yellow,    fg = colors.black },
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
      { title = "Mekanism", path = svc .. "mekanism.lua" },
      { title = "Create", path = svc .. "create.lua" },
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
