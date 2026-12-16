-- HollowOS: draws the Stargate network as a map. Your gate in the middle, every address in the
-- book around it, a dotted line to each; the gate being dialled or connected glows red.
-- Used as dofile(".../gatemap.lua")(hollow).draw(x, y, w, h, tick) -> taps { {x1, x2, y, entry} }
return function(hollow)
  local ui, theme = hollow.ui, hollow.theme
  local M = {}

  local function line(x0, y0, x1, y1, fg, bg)
    local dx, dy = math.abs(x1 - x0), -math.abs(y1 - y0)
    local sx, sy = x0 < x1 and 1 or -1, y0 < y1 and 1 or -1
    local err = dx + dy
    local n = 0
    while true do
      if n % 2 == 0 then
        term.setCursorPos(x0, y0)
        term.setTextColour(fg); term.setBackgroundColour(bg)
        term.write("\183")
      end
      n = n + 1
      if x0 == x1 and y0 == y1 then break end
      local e2 = 2 * err
      if e2 >= dy then err = err + dy; x0 = x0 + sx end
      if e2 <= dx then err = err + dx; y0 = y0 + sy end
    end
  end

  local function shortDim(d)
    if not d then return nil end
    d = tostring(d):gsub("^.*:", ""):gsub("_", " ")
    return d
  end
  M.shortDim = shortDim

  -- the gate being dialled or connected to, by name
  function M.active()
    local sgc = hollow.sgc
    local s = sgc and sgc.state
    if not s then return nil end
    if s.dialing then return s.dialing, "dialing" end
    if s.open and sgc.lastTarget then return sgc.lastTarget, "open" end
    return nil
  end

  -- The entries to show: the gate's own book (or, without one, the names it sends)
  function M.entries()
    local sgc = hollow.sgc
    if not sgc then return {} end
    if sgc.book then return sgc.book end
    local out = {}
    for _, n in ipairs((sgc.state and sgc.state.names) or {}) do out[#out + 1] = { name = n } end
    return out
  end

  function M.draw(x0, y0, w, h, tick, maxNodes)
    local taps = {}
    local list = M.entries()
    local sgc = hollow.sgc
    local home = sgc and sgc.home
    local s = sgc and sgc.state
    ui.fill(x0, y0, w, h, theme.bg)
    if #list == 0 then
      ui.center(y0 + math.floor(h / 2), "No addresses yet", theme.dim, theme.bg)
      return taps
    end
    -- favourites first, then the rest, as many as fit
    local fav, rest = {}, {}
    for _, e in ipairs(list) do
      if sgc.isFav and sgc.isFav(e.name) then fav[#fav + 1] = e else rest[#rest + 1] = e end
    end
    local nodes = {}
    for _, e in ipairs(fav) do nodes[#nodes + 1] = e end
    for _, e in ipairs(rest) do nodes[#nodes + 1] = e end
    local cap = maxNodes or math.max(4, math.min(24, math.floor((w + h) / 3)))
    local hidden = math.max(0, #nodes - cap)
    while #nodes > cap do table.remove(nodes) end

    local cx, cy = x0 + math.floor(w / 2), y0 + math.floor(h / 2)
    local rx, ry = math.max(4, math.floor(w / 2) - 10), math.max(2, math.floor(h / 2) - 1)
    local act, how = M.active()
    local pos = {}
    for i, e in ipairs(nodes) do
      local a = (i - 1) / #nodes * math.pi * 2 - math.pi / 2
      pos[i] = { x = cx + math.floor(math.cos(a) * rx + 0.5), y = cy + math.floor(math.sin(a) * ry + 0.5) }
    end
    -- lines first, so the names sit on top
    for i, e in ipairs(nodes) do
      local live = act and e.name == act
      local col = live and (tick and theme.err or colors.orange) or theme.dim
      if live or w >= 30 then line(cx, cy, pos[i].x, pos[i].y, col, theme.bg) end
    end
    -- the gates
    for i, e in ipairs(nodes) do
      local p = pos[i]
      local live = act and e.name == act
      local sameWorld = home and home.dim and e.dim == home.dim
      local fg = live and colors.white or ((sgc.isFav and sgc.isFav(e.name)) and colors.yellow or (sameWorld and colors.cyan or theme.text))
      local bg = live and (tick and theme.err or colors.orange) or theme.bg
      local label = e.name
      local room = p.x >= cx and (x0 + w - p.x - 1) or (p.x - x0 - 1)
      label = ui.trunc(label, math.max(3, math.min(14, room)))
      ui.text(p.x, p.y, "\7", live and colors.white or fg, bg)
      local lx = p.x >= cx and p.x + 2 or p.x - #label - 1
      lx = math.max(x0, math.min(x0 + w - #label, lx))
      ui.text(lx, p.y, label, fg, bg)
      taps[#taps + 1] = { x1 = math.min(lx, p.x), x2 = math.max(lx + #label - 1, p.x), y = p.y, entry = e }
    end
    -- home
    local homeLabel = " " .. ((home and home.name) or "HOME") .. " "
    local inc = s and s.incoming
    ui.text(cx - math.floor(#homeLabel / 2), cy, homeLabel, colors.white, inc and (tick and theme.err or theme.bg) or theme.accent)
    if hidden > 0 then ui.text(x0, y0 + h - 1, "+" .. hidden .. " more", theme.dim, theme.bg) end
    if act and h >= 6 then
      local t = (how == "dialing" and "DIALING " or "CONNECTED TO ") .. act:upper()
      ui.text(x0 + w - #t, y0, t, theme.err, theme.bg)
    elseif inc and h >= 6 then
      ui.text(x0 + w - 18, y0, "INCOMING WORMHOLE", theme.err, theme.bg)
    end
    return taps
  end

  return M
end
