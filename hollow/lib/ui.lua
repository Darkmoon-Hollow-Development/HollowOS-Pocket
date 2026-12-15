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
