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
