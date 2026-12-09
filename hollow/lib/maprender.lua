-- HollowOS map drawing, shared by the Map app and the map monitor board.
-- Top-down, north up. A character cell is taller than it is wide, so a row covers 1.5x the
-- blocks a column does, which keeps distances looking right.

local M = {}
M.SCALES = { 1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024 }
local ROW = 1.5

local PLAYER_COLOURS = { colors.lime, colors.orange, colors.pink, colors.cyan, colors.yellow, colors.red, colors.magenta, colors.green }

function M.playerColour(name)
  local h = 0
  for i = 1, #name do h = (h * 31 + name:byte(i)) % 1000003 end
  return PLAYER_COLOURS[h % #PLAYER_COLOURS + 1]
end

-- The scale and centre that fit every marker (in `dim`) in a w x h area.
function M.fit(markers, w, h, dim)
  local minx, maxx, minz, maxz
  for _, m in ipairs(markers) do
    if not dim or not m.dim or m.dim == dim then
      minx = math.min(minx or m.x, m.x); maxx = math.max(maxx or m.x, m.x)
      minz = math.min(minz or m.z, m.z); maxz = math.max(maxz or m.z, m.z)
    end
  end
  if not minx then return 0, 0, 4 end
  local cx, cz = (minx + maxx) / 2, (minz + maxz) / 2
  for _, s in ipairs(M.SCALES) do
    if (maxx - minx) / s <= w - 4 and (maxz - minz) / (s * ROW) <= h - 2 then return cx, cz, s end
  end
  return cx, cz, M.SCALES[#M.SCALES]
end

local function glyph(m)
  if m.kind == "me" then return "@", colors.white
  elseif m.kind == "player" then return m.name:sub(1, 1):upper(), M.playerColour(m.name)
  elseif m.kind == "waypoint" then return "\4", m.colour or colors.yellow
  elseif m.kind == "pocket" then return "\7", colors.lightBlue
  else return "\7", colors.cyan end
end
M.glyph = glyph

-- Draws the map into the rectangle x0, y0, w, h of the current terminal.
-- view = { cx, cz, scale, dim, labels, selected }. Returns the drawn markers with screen positions.
function M.draw(ui, theme, x0, y0, w, h, view, markers)
  local s = view.scale
  ui.fill(x0, y0, w, h, theme.bg)

  -- grid: chunk lines, or bigger steps when zoomed out
  local step = 16
  while step / s < 4 do step = step * 2 end
  local left = view.cx - (w / 2) * s
  local top = view.cz - (h / 2) * s * ROW
  -- a dot where grid lines cross: enough to judge distance without clutter
  local cols, rows = {}, {}
  for col = 0, w - 1 do
    local wx = left + col * s
    if math.floor(wx / step) ~= math.floor((wx + s) / step) then cols[#cols + 1] = col end
  end
  for row = 0, h - 1 do
    local wz = top + row * s * ROW
    if math.floor(wz / step) ~= math.floor((wz + s * ROW) / step) then rows[#rows + 1] = row end
  end
  -- the ground, where it's been scanned (view.terrain = lib/terrain.lua's table)
  local ground = {}
  local T = view.terrain
  if T and (T.count > 0 or T.ov) then
    local bgHex = colors.toBlit(theme.bg)
    for row = 0, h - 1 do
      local wz = top + (row + 0.5) * s * ROW
      local line, any = {}, false
      ground[row] = {}
      for col = 0, w - 1 do
        local c = T.at(view.dim, left + (col + 0.5) * s, wz)
        line[col + 1] = c or bgHex
        if c then any = true; ground[row][col] = c end
      end
      if any then
        local bg = table.concat(line)
        term.setCursorPos(x0, y0 + row)
        term.blit(string.rep(" ", w), string.rep(colors.toBlit(theme.text), w), bg)
      end
    end
  end
  for _, row in ipairs(rows) do
    for _, col in ipairs(cols) do
      local c = ground[row] and ground[row][col]
      if not c then ui.text(x0 + col, y0 + row, "+", theme.panel, theme.bg) end
    end
  end

  -- markers: waypoints first, then computers, players, me on top
  local order = { waypoint = 1, computer = 2, pocket = 2, player = 3, me = 4 }
  local list = {}
  for _, m in ipairs(markers) do
    if not view.dim or not m.dim or m.dim == view.dim then list[#list + 1] = m end
  end
  table.sort(list, function(a, b) return (order[a.kind] or 0) < (order[b.kind] or 0) end)
  local drawn = {}
  for _, m in ipairs(list) do
    local sx = math.floor((m.x - left) / s)
    local sy = math.floor((m.z - top) / (s * ROW))
    local g, col = glyph(m)
    local off = false
    if sx < 0 then sx, g, off = 0, "\27", true elseif sx > w - 1 then sx, g, off = w - 1, "\26", true end
    if sy < 0 then sy, g, off = 0, "\24", true elseif sy > h - 1 then sy, g, off = h - 1, "\25", true end
    local sel = view.selected and view.selected == m.name
    ui.text(x0 + sx, y0 + sy, g, sel and theme.bg or col, sel and col or theme.bg)
    if view.labels and not off then
      local label = m.name
      if sx + 2 + #label <= w then ui.text(x0 + sx + 2, y0 + sy, label, col, theme.bg)
      elseif sx - 1 - #label >= 0 then ui.text(x0 + sx - #label - 1, y0 + sy, label, col, theme.bg) end
    end
    drawn[#drawn + 1] = { x = x0 + sx, y = y0 + sy, marker = m, off = off }
  end

  -- north arrow and scale
  ui.text(x0 + w - 2, y0, "\24N", theme.dim, theme.bg)
  local scaleTxt = step .. " blocks"
  if #scaleTxt + 4 < w then ui.text(x0 + w - #scaleTxt - 3, y0 + h - 1, ". " .. scaleTxt, theme.dim, theme.bg) end
  return drawn
end

-- The world position at a screen cell.
function M.toWorld(view, x0, y0, w, h, sx, sy)
  local s = view.scale
  local left = view.cx - (w / 2) * s
  local top = view.cz - (h / 2) * s * ROW
  return math.floor(left + (sx - x0 + 0.5) * s), math.floor(top + (sy - y0 + 0.5) * s * ROW)
end

return M
