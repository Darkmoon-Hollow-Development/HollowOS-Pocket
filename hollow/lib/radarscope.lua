-- HollowOS radar scope: draws Create: Radars contacts on a round screen, north up.
-- scope.draw(x, y, w, h, opts) draws on the current terminal and returns the blips' screen spots.
-- opts: tracks (list), range (blocks), sweep (degrees, or nil to animate), selected (track id),
--       filter ({ [category] = false } hides it), theme, ui.

local scope = {}

scope.COLOURS = {
  PLAYER = colors.white, HOSTILE = colors.red, MOB = colors.orange, ANIMAL = colors.lime,
  VS2 = colors.cyan, PROJECTILE = colors.yellow, CONTRAPTION = colors.magenta, ITEM = colors.lightGray, MISC = colors.gray,
}
scope.LETTERS = {
  PLAYER = "P", HOSTILE = "H", MOB = "M", ANIMAL = "a", VS2 = "S", PROJECTILE = "*", CONTRAPTION = "C", ITEM = ".", MISC = "?",
}

local animated = 0

function scope.draw(x0, y0, w, h, opts)
  local theme, ui = opts.theme, opts.ui
  local bg = colors.black
  ui.fill(x0, y0, w, h, bg)
  -- characters are about 2:3, so the circle is wider in characters than it is tall
  local ry = (h - 1) / 2
  local rx = math.min((w - 1) / 2, ry * 1.5)
  ry = rx / 1.5
  local cx, cy = x0 + (w - 1) / 2, y0 + (h - 1) / 2
  local range = math.max(1, opts.range or 64)
  local function put(px, py, ch, fg)
    px, py = math.floor(px + 0.5), math.floor(py + 0.5)
    if px >= x0 and px < x0 + w and py >= y0 and py < y0 + h then ui.text(px, py, ch, fg, bg) end
  end
  -- rings at a third, two thirds and the full range
  for _, k in ipairs({ 1 / 3, 2 / 3, 1 }) do
    local steps = math.max(24, math.floor(rx * k * 8))
    for s = 0, steps - 1 do
      local a = s / steps * math.pi * 2
      put(cx + math.sin(a) * rx * k, cy - math.cos(a) * ry * k, ".", colors.green)
    end
  end
  -- cross hairs
  for i = -math.floor(rx), math.floor(rx) do if i ~= 0 then put(cx + i, cy, "-", colors.gray) end end
  for i = -math.floor(ry), math.floor(ry) do if i ~= 0 then put(cx, cy + i, "|", colors.gray) end end
  -- the perimeter ring, if one is set
  if opts.zone and opts.zone > 0 and opts.zone < range then
    local k = opts.zone / range
    local steps = math.max(24, math.floor(rx * k * 8))
    for s = 0, steps - 1 do
      local a = s / steps * math.pi * 2
      put(cx + math.sin(a) * rx * k, cy - math.cos(a) * ry * k, "\7", colors.red)
    end
  end
  put(cx, cy - ry, "N", colors.lime)
  put(cx + rx, cy, "E", colors.green); put(cx, cy + ry, "S", colors.green); put(cx - rx, cy, "W", colors.green)
  -- the sweep: the radar's real angle if it has one, or a turning line
  local sweep = opts.sweep
  if not sweep then animated = (animated + 9) % 360; sweep = animated end
  local sa = math.rad(sweep)
  for s = 1, math.floor(rx) do
    local f = s / rx
    put(cx + math.sin(sa) * rx * f, cy - math.cos(sa) * ry * f, s % 2 == 0 and "+" or "\7", colors.lime)
  end
  put(cx, cy, "@", colors.white)
  -- range labels
  local lbl = math.floor(range) .. "m"
  if w > #lbl + 2 then ui.text(x0 + w - #lbl, y0 + h - 1, lbl, colors.green, bg) end
  -- contacts
  local spots = {}
  for _, t in ipairs(opts.tracks or {}) do
    if not (opts.filter and opts.filter[t.category] == false) and t.dist then
      local f = math.min(1, t.dist / range)
      local a = math.rad(t.bearing or 0)
      local px, py = cx + math.sin(a) * rx * f, cy - math.cos(a) * ry * f
      local sel = opts.selected == t.id
      local col = scope.COLOURS[t.category] or colors.white
      local ch = scope.LETTERS[t.category] or "?"
      px, py = math.floor(px + 0.5), math.floor(py + 0.5)
      if px >= x0 and px < x0 + w and py >= y0 and py < y0 + h then
        if sel then ui.text(px, py, ch, colors.black, col)
        else ui.text(px, py, ch, col, bg) end
        spots[#spots + 1] = { id = t.id, x = px, y = py }
      end
    end
  end
  return spots
end

return scope
