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
