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
