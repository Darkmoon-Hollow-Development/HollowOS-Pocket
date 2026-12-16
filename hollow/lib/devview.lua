-- HollowOS: the layout shared by the one-machine-at-a-time apps (Boilers, SPS, Digital Miner).
-- spec = {
--   title, event (redraw on it), empty (text when there's nothing),
--   list = function() return { ... } end,          -- the machines; each has .label and .name
--   status = function(x) return text, fg, bg end,
--   rows = function(x) return { { label, value, frac, colour } or { text = "...", colour = c } } end,
--   buttons = function(x) return { { id, label, bg, fg } } end,
--   act = function(id, x) end,                     -- a button; return nothing
--   rename = function(x, name) end,                -- optional: tapping the name renames it
-- }
-- Used as dofile(".../devview.lua")(hollow)(spec, ...)
return function(hollow) local ui, theme = hollow.ui, hollow.theme
return function(spec, startName)
  local index, btns = 1, {}
  if type(startName) == "string" then
    for i, x in ipairs(spec.list()) do if x.name == startName then index = i end end
  end

  local function bar(x, y, w, frac, col)
    frac = math.max(0, math.min(1, frac or 0))
    ui.fill(x, y, w, 1, theme.panel)
    ui.fill(x, y, math.floor(w * frac + 0.5), 1, col)
  end

  local function draw()
    local w, h = term.getSize()
    ui.clear(theme.bg)
    btns = {}
    local list = spec.list()
    if #list == 0 then
      ui.header(spec.title)
      for i, l in ipairs(ui.wrap(spec.empty, w - 3)) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
      return
    end
    index = math.max(1, math.min(index, #list))
    local x = list[index]
    ui.header(spec.title, #list > 1 and (index .. " of " .. #list) or nil)
    local st, fg, bg = spec.status(x)
    ui.fill(1, 2, w, 1, bg)
    ui.text(2, 2, ui.trunc(x.label, w - #st - 4), fg, bg)
    ui.text(w - #st, 2, st, fg, bg)
    local y = 4
    local labelW = 12
    for _, r in ipairs(spec.rows(x)) do
      if y > h - 2 then break end
      if r.text then
        for _, l in ipairs(ui.wrap(r.text, w - 3)) do
          if y <= h - 2 then ui.text(2, y, l, r.colour or theme.dim, theme.bg); y = y + 1 end
        end
      elseif r[1] == "" then
        y = y + 1
      else
        local value = tostring(r[2])
        ui.text(2, y, r[1], theme.dim, theme.bg)
        local bw = w - labelW - #value - 4
        if r[3] and bw >= 4 then bar(labelW + 2, y, bw, r[3], r[4] or theme.ok) end
        ui.text(w - #value, y, value, theme.text, theme.bg)
        y = y + 1
      end
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = {}
    if #list > 1 then
      items[#items + 1] = { id = "_prev", label = "\17", bg = theme.bg, fg = theme.text }
      items[#items + 1] = { id = "_next", label = "\16", bg = theme.bg, fg = theme.text }
    end
    for _, b in ipairs(spec.buttons and spec.buttons(x) or {}) do items[#items + 1] = b end
    if #items > 0 then btns = ui.buttonRow(2, h, items, w) end
  end

  draw()
  while true do
    local e, a, mx, my = os.pullEvent()
    if e == spec.event or e == "term_resize" then draw()
    elseif e == "mouse_click" then
      local list = spec.list()
      local id = ui.hitAny(btns, mx, my)
      if id == "_prev" then index = index - 1; if index < 1 then index = #list end
      elseif id == "_next" then index = index % math.max(1, #list) + 1
      elseif id and list[index] then spec.act(id, list[index])
      elseif my == 2 and list[index] and spec.rename then
        local n = ui.prompt("Name", "A name for " .. list[index].label .. ":", list[index].label)
        if n then spec.rename(list[index], n) end
      end
      draw()
    elseif e == "mouse_scroll" then
      local n = #spec.list()
      if n > 1 then index = (index - 1 + (a > 0 and 1 or -1)) % n + 1; draw() end
    end
  end
end
end
