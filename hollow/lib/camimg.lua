-- HollowOS: draws a camera's picture. A frame from a Hollow Cameras camera is a list of rows of
-- blit colour characters ("0"-"f"), one character per pixel.
--
-- Normal: one pixel per character cell. Sharp: the frame is asked for at 2x the width and 3x the
-- height, and each 2x3 block of pixels becomes one of ComputerCraft's block-drawing characters
-- (128-159) in its two most common colours, so the picture has six times the detail.
local M = {}

-- ComputerCraft's default colours, for picking the nearer of two colours
local RGB = {
  ["0"] = { 240, 240, 240 }, ["1"] = { 242, 178, 51 }, ["2"] = { 229, 127, 216 }, ["3"] = { 153, 178, 242 },
  ["4"] = { 222, 222, 108 }, ["5"] = { 127, 204, 25 }, ["6"] = { 242, 178, 204 }, ["7"] = { 76, 76, 76 },
  ["8"] = { 153, 153, 153 }, ["9"] = { 76, 153, 178 }, ["a"] = { 178, 102, 229 }, ["b"] = { 51, 102, 204 },
  ["c"] = { 127, 102, 76 }, ["d"] = { 87, 166, 78 }, ["e"] = { 204, 76, 76 }, ["f"] = { 17, 17, 17 },
}
M.RGB = RGB
local BIT = { 1, 2, 4, 8, 16 }

local function dist(a, b)
  local p, q = RGB[a] or RGB.f, RGB[b] or RGB.f
  return (p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2 + (p[3] - q[3]) ^ 2
end

local function px(row, i)
  local c = row and row:sub(i, i) or ""
  if c == "" or not RGB[c] then return "f" end
  return c
end

-- Can a w x h area be drawn sharp? (the camera gives at most 164 x 81 pixels)
function M.canSharp(w, h, maxW, maxH) return w * 2 <= (maxW or 164) and h * 3 <= (maxH or 81) end

-- The size to ask the camera for, to fill w x h cells
function M.request(w, h, sharp)
  if sharp and M.canSharp(w, h) then return w * 2, h * 3, true end
  return math.min(w, 164), math.min(h, 81), false
end

-- Turns a frame into w x h lines of { text, fg, bg } for term.blit
function M.lines(rows, w, h, sharp)
  local out = {}
  rows = rows or {}
  if not sharp then
    for y = 1, h do
      local r = rows[y] or ""
      local c = {}
      for x = 1, w do c[x] = px(r, x) end
      local s = table.concat(c)
      out[y] = { string.rep(" ", w), s, s }
    end
    return out
  end
  for cy = 1, h do
    local r1, r2, r3 = rows[cy * 3 - 2], rows[cy * 3 - 1], rows[cy * 3]
    local t, f, b = {}, {}, {}
    for cx = 1, w do
      local i = cx * 2 - 1
      local p = { px(r1, i), px(r1, i + 1), px(r2, i), px(r2, i + 1), px(r3, i), px(r3, i + 1) }
      local count = {}
      for k = 1, 6 do count[p[k]] = (count[p[k]] or 0) + 1 end
      -- the two most common colours (ties go to the earlier pixel, so it's stable)
      local c1, c2, n1, n2 = nil, nil, 0, 0
      for k = 1, 6 do
        local c = p[k]
        local n = count[c]
        if c ~= c1 and c ~= c2 then
          if n > n1 then c2, n2 = c1, n1; c1, n1 = c, n
          elseif n > n2 then c2, n2 = c, n end
        end
      end
      if not c2 then
        t[cx], f[cx], b[cx] = " ", c1, c1
      else
        local q = {}
        for k = 1, 6 do
          local c = p[k]
          if c ~= c1 and c ~= c2 then c = dist(c, c1) <= dist(c, c2) and c1 or c2 end
          q[k] = c
        end
        -- the bottom-right pixel is always the background colour of these characters
        local bgc = q[6]
        local fgc = bgc == c1 and c2 or c1
        local bits = 0
        for k = 1, 5 do if q[k] == fgc then bits = bits + BIT[k] end end
        t[cx], f[cx], b[cx] = string.char(128 + bits), fgc, bgc
      end
    end
    out[cy] = { table.concat(t), table.concat(f), table.concat(b) }
  end
  return out
end

-- Draws a frame at x, y in a w x h area of the current terminal
function M.draw(x, y, w, h, rows, sharp)
  if w < 1 or h < 1 then return end
  for i, l in ipairs(M.lines(rows, w, h, sharp)) do
    term.setCursorPos(x, y + i - 1)
    term.blit(l[1], l[2], l[3])
  end
end

-- A .bimg picture of a frame (for Images), in the camera's real colours
function M.bimg(rows, w, h, sharp, title)
  local frame = {}
  for i, l in ipairs(M.lines(rows, w, h, sharp)) do frame[i] = l end
  local pal = {}
  local keys = "0123456789abcdef"
  for i = 0, 15 do
    local c = RGB[keys:sub(i + 1, i + 1)]
    pal[i] = { c[1] / 255, c[2] / 255, c[3] / 255 }
  end
  frame.palette = pal
  return textutils.serialize({ frame, version = "1.0.0", title = title or "Camera snapshot", creator = "HollowOS" }, { compact = true })
end

return M
