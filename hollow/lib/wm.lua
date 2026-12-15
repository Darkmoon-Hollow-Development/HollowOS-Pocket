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
