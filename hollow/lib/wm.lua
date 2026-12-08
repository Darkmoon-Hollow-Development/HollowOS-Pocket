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
  local updateBtn, noticeBtn = nil, nil
  hollow.notices = hollow.notices or { list = {}, unread = 0 }
  local toast, toastTimer
  local clockTimer
  local running = true
  local nextPid = 1

  local wm = {}

  local INPUT = { mouse_click = true, mouse_up = true, mouse_drag = true, mouse_scroll = true,
    char = true, key = true, key_up = true, paste = true, terminate = true }

  -- Drawing ------------------------------------------------------------------

  local function drawBar()
    if locker then return end
    local prev = term.redirect(native)
    ui.fill(1, 1, W, 1, theme.bar)
    local label = (W >= 30 and #procs < 3) and " \7 Hollow " or " \7 "
    menuBtn = { x = 1, y = 1, w = #label, h = 1 }
    if menu then ui.text(1, 1, label, theme.text, theme.panel)
    else ui.text(1, 1, label, theme.onAccent, theme.accent) end

    local right
    updateBtn, noticeBtn = nil, nil
    local updateReady = hollow.updater and hollow.updater.ready
    if toast then right = " " .. toast .. " "
    elseif updateReady then right = W >= 40 and " Restart to update " or " Update "
    else
      right = " " .. textutils.formatTime(os.time(), W < 40) .. " "
      if hollow.security and hollow.security.locked then right = " LOCKDOWN" .. right end
    end
    right = ui.trunc(right, math.max(0, math.floor(W / 2)))
    local rx = W - #right + 1
    -- unread alerts: a badge just left of the clock (room is kept for it before the tabs)
    local unread = hollow.notices.unread
    local badge = (unread > 0 and not toast) and (" \4" .. (unread > 99 and "99+" or tostring(unread)) .. " ") or ""
    local bx = rx - #badge

    local x = menuBtn.w + 2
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
      if first > 1 then ui.text(x - 1, 1, "\171", theme.moon, theme.bar) end
      for i = first, last do
        local p = procs[i]
        local t = " " .. ui.trunc(p.title, per) .. " \215"
        local isF = (p == focused)
        ui.text(x, 1, t, isF and theme.text or theme.dim, isF and theme.panel or theme.bar)
        if isF then ui.text(x, 1, " ", nil, theme.accent) end
        tabRects[#tabRects + 1] = { x = x, y = 1, w = #t, h = 1, proc = p, closeX = x + #t - 1 }
        x = x + #t + 1
      end
      if last < n then ui.text(math.min(x, bx - 1), 1, "\187", theme.moon, theme.bar) end
    end
    local alert = (not toast) and hollow.security and hollow.security.locked
    if updateReady and not toast then
      ui.text(rx, 1, right, theme.onAccent, theme.accent)
      updateBtn = { x = rx, y = 1, w = #right, h = 1 }
    else
      ui.text(rx, 1, right, alert and theme.err or (toast and theme.moon or theme.text), theme.bar)
    end
    if #badge > 0 and bx > menuBtn.w + 1 then
      ui.text(bx, 1, badge, colors.black, colors.yellow)
      noticeBtn = { x = bx, y = 1, w = #badge, h = 1 }
    end
    term.redirect(prev)
  end

  -- deterministic star field
  local stars = {}
  do
    local seed = 1337 + os.getComputerID()
    local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n end
    for i = 1, math.floor(W * H / 22) do
      stars[i] = { x = rnd(W) + 1, y = rnd(H - 1) + 2, c = (rnd(5) == 0) and "+" or "." }
    end
  end

  local function drawDesktop()
    local apps = visibleApps()
    local prev = term.redirect(native)
    ui.fill(1, 2, W, H - 1, theme.bg)
    for _, s in ipairs(stars) do
      ui.text(s.x, s.y, s.c, (s.c == "+") and theme.moon or theme.panel, theme.bg)
    end

    desktopTiles = {}
    -- tiles are 3 rows (2-row icon, then the name); try roomy layouts first, then tighter ones
    local tileW, stepY = 10, 4
    local function colsFor(width) return math.max(1, math.floor((width - 2) / (tileW + 1))) end
    local function fits(width) return 3 + (math.ceil(#apps / colsFor(width)) - 1) * stepY + 2 <= H - 1 end
    local layouts = { { 10, 5 }, { 10, 4 }, { 8, 4 }, { 10, 3 }, { 8, 3 } }
    local chosen = false
    for _, l in ipairs(layouts) do
      tileW, stepY = l[1], l[2]
      if fits(W) then chosen = true; break end
    end
    if not chosen then tileW, stepY = 10, 4 end -- too many for one screen: pages
    local tileH = 4
    -- the moon only shows when every tile still fits beside it
    local showMoon = chosen and W >= 40 and H >= 14 and fits(W - 15)
    if showMoon then ui.drawArt(W - 13, 3, ui.moonBig, theme.moon) end
    local cols = colsFor(showMoon and (W - 15) or W)
    local x0, y0 = 3, 3
    local rowsFit = math.max(1, math.floor((H - 3 - y0) / stepY) + 1)
    local perPage = chosen and #apps or cols * rowsFit
    local pages = math.max(1, math.ceil(#apps / perPage))
    desktopPage = math.max(1, math.min(desktopPage, pages))
    desktopPages = pages
    local first = (desktopPage - 1) * perPage
    local pageApps = {}
    for i = first + 1, math.min(#apps, first + perPage) do pageApps[#pageApps + 1] = apps[i] end
    for i, app in ipairs(pageApps) do
      local c = (i - 1) % cols
      local r = math.floor((i - 1) / cols)
      local x = x0 + c * (tileW + 1)
      local y = y0 + r * stepY
      if y + tileH - 2 <= H - 1 then
        local ix = x + math.floor((tileW - 4) / 2)
        ui.fill(x, y, tileW + 1, 3, theme.bg) -- no stars inside a tile
        ui.fill(ix, y, 4, 2, app.bg)
        ui.text(ix + 1, y, app.icon:sub(1, 2), app.fg, app.bg)
        ui.center(y + 2, ui.trunc(app.name, tileW), theme.text, theme.bg, x, tileW)
        desktopTiles[#desktopTiles + 1] = { x = x, y = y, w = tileW, h = 3, app = app }
      end
    end

    local brand = "Darkmoon Hollow"
    local name = hollow.user and hollow.user() or hollow.config.user
    local who = name and ("signed in as " .. name) or ""
    desktopNav = nil
    local nav = pages > 1 and (" \17 " .. desktopPage .. "/" .. pages .. " \16 ") or ""
    if W >= #brand + #who + #nav + 4 then
      ui.text(2, H, brand, theme.dim, theme.bg)
      ui.text(W - #who, H, who, theme.dim, theme.bg)
    end
    if #nav > 0 then
      local nx = math.floor((W - #nav) / 2) + 1
      ui.text(nx, H, nav, theme.onAccent, theme.accent)
      desktopNav = { prev = { x = nx, y = H, w = 3, h = 1 }, next = { x = nx + #nav - 3, y = H, w = 3, h = 1 } }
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
    p.win = window.create(native, 1, 2, W, H - 1, false)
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
    toast = msg
    toastTimer = os.startTimer(seconds or 3)
    drawBar()
    restoreCursor()
  end

  function wm.stop() running = false end

  -- Menu ---------------------------------------------------------------------

  local menuFilter = ""
  local function openMenu()
    local appItems, actions = {}, {}
    local q = menuFilter:lower()
    for _, a in ipairs(visibleApps()) do
      if q == "" or a.name:lower():find(q, 1, true) or a.id:find(q, 1, true) then
        appItems[#appItems + 1] = { label = a.name, app = a }
      end
    end
    if q == "" then
      actions[#actions + 1] = { label = "Desktop", action = "desktop" }
      actions[#actions + 1] = { label = "Lock", action = "lock" }
      actions[#actions + 1] = { label = "Restart", action = "reboot", color = theme.warn }
      actions[#actions + 1] = { label = "Shut down", action = "shutdown", color = theme.err }
    end
    local colW = 14
    for _, it in ipairs(appItems) do colW = math.max(colW, #it.label + 5) end
    local top = 2
    local items = {}
    if q ~= "" then
      -- what's been typed, as the first row
      items[#items + 1] = { search = true, label = "> " .. menuFilter .. "_", x = 1, y = 2, w = colW, color = theme.moon }
      top = 3
      if #appItems == 0 then items[#items + 1] = { label = "No app matches", x = 1, y = 3, w = colW, color = theme.dim, inert = true } end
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
    for _, it in ipairs(items) do if it.search then it.w = mw end end
    menu = { items = items, x = 1, y = 2, w = mw, h = math.max(1, mh) }
    wm.redraw()
  end

  local function closeMenu()
    menu = nil
    menuFilter = ""
    wm.redraw()
  end

  local function doAction(action)
    if action == "desktop" then focus(nil)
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
        if it.app then wm.openApp(it.app.id) elseif it.action then doAction(it.action) end
        return
      end
    end
  end

  local function barClick(x)
    if noticeBtn and ui.hit(noticeBtn, x, 1) then
      for _, p in ipairs(procs) do
        if p.title == "Alerts" then focus(p); return end
      end
      wm.openApp("alerts")
      return
    end
    if updateBtn and ui.hit(updateBtn, x, 1) then
      if hollow.confirmNative("Restart to update", (hollow.name or "HollowOS") .. " " .. tostring(hollow.updater.installed)
          .. " is installed. Close all apps and restart now?") then os.reboot() end
      wm.redraw()
      return
    end
    if ui.hit(menuBtn, x, 1) then
      if menu then closeMenu() else openMenu() end
      return
    end
    for _, r in ipairs(tabRects) do
      if x >= r.x and x < r.x + r.w then
        if x >= r.closeX then
          r.proc.dead = true
          reap()
        else
          focus(r.proc)
        end
        return
      end
    end
  end

  local function desktopClick(x, y)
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
        if menu then
          if e == "mouse_click" then menuClick(x, y) end
        elseif y == 1 then
          if e == "mouse_click" then barClick(x) end
        elseif focused then
          resume(focused, { e, ev[2], x, y - 1, n = 4 })
        elseif e == "mouse_click" then
          desktopClick(x, y)
        elseif e == "mouse_scroll" and desktopPages > 1 then
          desktopPage = math.max(1, math.min(desktopPages, desktopPage + ev[2]))
          wm.redraw()
        end

      elseif e == "char" or e == "key" or e == "key_up" or e == "paste" or e == "terminate" then
        if menu then
          -- type to search the apps; Enter opens the first match
          if e == "char" then menuFilter = menuFilter .. ev[2]; openMenu()
          elseif e == "key" and ev[2] == keys.backspace then
            if menuFilter == "" then closeMenu() else menuFilter = menuFilter:sub(1, -2); openMenu() end
          elseif e == "key" and (ev[2] == keys.enter or ev[2] == keys.numPadEnter) then
            local first
            for _, it in ipairs(menu.items) do if it.app then first = it.app; break end end
            closeMenu()
            if first then wm.openApp(first.id) end
          elseif e == "key" and (ev[2] == keys.tab or ev[2] == keys.delete or ev[2] == keys.up or ev[2] == keys.down
              or ev[2] == keys.left or ev[2] == keys.right or ev[2] == keys.home) then
            closeMenu()
          end
        elseif focused then
          resume(focused, ev)
        end

      elseif e == "timer" and ev[2] == clockTimer then
        clockTimer = os.startTimer(1)
        drawBar()
        restoreCursor()

      elseif e == "timer" and ev[2] == toastTimer then
        toast, toastTimer = nil, nil
        drawBar()
        restoreCursor()

      elseif e == "hollow_redraw" then
        wm.redraw()

      else
        broadcast(ev)
      end

      reap()
      restoreCursor()
      native.flush()
    end
  end

  return wm
end
