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
