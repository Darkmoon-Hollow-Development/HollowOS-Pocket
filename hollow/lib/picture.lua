-- HollowOS picture drawing: turns RGB pixels into the best picture a CC screen can show.
-- Each character cell shows 2 x 3 "pixels" (CC's drawing characters), and the screen's 16 colours
-- are swapped for the 16 that suit the picture best. picture.render() gives blit rows and a palette.

local picture = {}

-- Median cut: the 16 colours that best cover the picture.
local function palette16(r, g, b, n, yield, want)
  want = want or 16
  local idx = {}
  local step = math.max(1, math.floor(n / 6000)) -- a sample is plenty
  for i = 1, n, step do idx[#idx + 1] = i end
  local boxes = { idx }
  while #boxes < want do
    -- split the box with the widest colour range
    local best, bestRange, bestCh = nil, -1, nil
    for bi, box in ipairs(boxes) do
      if #box > 1 then
        local mins, maxs = { 255, 255, 255 }, { 0, 0, 0 }
        for _, i in ipairs(box) do
          local c = { r[i], g[i], b[i] }
          for k = 1, 3 do
            if c[k] < mins[k] then mins[k] = c[k] end
            if c[k] > maxs[k] then maxs[k] = c[k] end
          end
        end
        for k = 1, 3 do
          local range = maxs[k] - mins[k]
          if range > bestRange then best, bestRange, bestCh = bi, range, k end
        end
      end
    end
    if not best or bestRange <= 0 then break end
    local box = table.remove(boxes, best)
    local ch = ({ r, g, b })[bestCh]
    table.sort(box, function(x, y) return ch[x] < ch[y] end)
    local half = math.floor(#box / 2)
    local a, c = {}, {}
    for i = 1, #box do if i <= half then a[#a + 1] = box[i] else c[#c + 1] = box[i] end end
    boxes[#boxes + 1] = a
    boxes[#boxes + 1] = c
    yield()
  end
  local pal = {}
  for _, box in ipairs(boxes) do
    local sr, sg, sb = 0, 0, 0
    for _, i in ipairs(box) do sr, sg, sb = sr + r[i], sg + g[i], sb + b[i] end
    local k = math.max(1, #box)
    pal[#pal + 1] = { sr / k, sg / k, sb / k }
  end
  -- a few rounds of k-means: move each colour to the middle of the pixels closest to it
  for _ = 1, 4 do
    local sums = {}
    for c = 1, #pal do sums[c] = { 0, 0, 0, 0 } end
    for _, i in ipairs(idx) do
      local best, bd = 1, math.huge
      for c = 1, #pal do
        local p = pal[c]
        local dr, dg, db = r[i] - p[1], g[i] - p[2], b[i] - p[3]
        local d = dr * dr * 3 + dg * dg * 4 + db * db * 2
        if d < bd then best, bd = c, d end
      end
      local s = sums[best]
      s[1], s[2], s[3], s[4] = s[1] + r[i], s[2] + g[i], s[3] + b[i], s[4] + 1
    end
    for c = 1, #pal do
      local s = sums[c]
      if s[4] > 0 then pal[c] = { s[1] / s[4], s[2] / s[4], s[3] / s[4] } end
    end
    yield()
  end
  while #pal < want do pal[#pal + 1] = { 0, 0, 0 } end
  return pal
end

local function nearest(pal, R, G, B)
  local best, bd = 1, math.huge
  for i = 1, 16 do
    local p = pal[i]
    local dr, dg, db = R - p[1], G - p[2], B - p[3]
    local d = dr * dr * 3 + dg * dg * 4 + db * db * 2
    if d < bd then best, bd = i, d end
  end
  return best
end

local HEX = "0123456789abcdef"

-- opts.dither: nil = decide by the picture (photos yes, flat drawings no), true or false.
-- render(w, h, r, g, b, cols, rows, yield, keep, opts) -> { rows = { {text, fg, bg}, ... }, palette = { [i] = {r,g,b} },
-- x, y offsets to centre it }. The picture is fitted into cols x rows character cells.
-- keep: { [colour] = {r, g, b} } colours to leave as they are (the top bar's); the picture uses
-- them too, and picks the rest.
function picture.render(w, h, r, g, b, cols, rows, yield, keep, opts)
  opts = opts or {}
  yield = yield or function() end
  -- fit (keeping its shape: a pixel here is about square) and scale with nearest neighbour
  local pw, ph = cols * 2, rows * 3
  local s = math.min(pw / w, ph / h)
  local tw, th = math.max(2, math.floor(w * s)), math.max(3, math.floor(h * s))
  tw, th = tw - tw % 2, th - th % 3
  -- opts.fill: cover the whole area (cropping the edges), like a wallpaper
  local fill = opts.fill
  local fs_, ox, oy
  if fill then
    fs_ = math.max(pw / w, ph / h)
    tw, th = pw, ph
    ox, oy = (w * fs_ - tw) / 2, (h * fs_ - th) / 2
  end
  local R, G, B = {}, {}, {}
  for y = 0, th - 1 do
    local sy = fill and math.min(h - 1, math.floor((y + oy) / fs_)) * w or math.min(h - 1, math.floor(y * h / th)) * w
    for x = 0, tw - 1 do
      local sx = fill and math.floor((x + ox) / fs_) or math.floor(x * w / tw)
      local i = sy + math.min(w - 1, sx) + 1
      local k = y * tw + x + 1
      R[k], G[k], B[k] = r[i], g[i], b[i]
    end
  end
  yield()
  local kept, nKeep = {}, 0
  for c, rgb in pairs(keep or {}) do
    local slot = math.floor(math.log(c) / math.log(2) + 0.5) + 1
    kept[slot] = rgb; nKeep = nKeep + 1
  end
  local picked = (16 - nKeep > 0) and palette16(R, G, B, tw * th, yield, 16 - nKeep) or {}
  local pal, k = {}, 1
  for slot = 1, 16 do
    if kept[slot] then pal[slot] = kept[slot]
    else pal[slot] = picked[k]; k = k + 1 end
  end
  -- each pixel's colour; first, how far off plain matching would be
  local P = {}
  local errSum = 0
  for k = 1, tw * th do
    local c = nearest(pal, R[k], G[k], B[k])
    P[k] = c
    local p = pal[c]
    errSum = errSum + math.abs(R[k] - p[1]) + math.abs(G[k] - p[2]) + math.abs(B[k] - p[3])
    if k % 4000 == 0 then yield() end
  end
  local avgErr = errSum / (tw * th)
  local dither = opts.dither
  if dither == nil then
    -- photos and gradients have lots of distinct colours; drawings and pixel art have few
    local seen, distinct = {}, 0
    for k = 1, tw * th, 3 do
      local key = math.floor(R[k] / 8) * 1024 + math.floor(G[k] / 8) * 32 + math.floor(B[k] / 8)
      if not seen[key] then seen[key] = true; distinct = distinct + 1 end
    end
    dither = distinct > 48 and avgErr > 4
  end
  if dither then
    -- Floyd-Steinberg, back and forth along the rows, a little softened so it isn't noisy
    local er, eg, eb = {}, {}, {}
    for k = 1, tw * th do er[k], eg[k], eb[k] = 0, 0, 0 end
    local soft = 0.8
    for y = 0, th - 1 do
      local ltr = y % 2 == 0
      local x0, x1, dx = 0, tw - 1, 1
      if not ltr then x0, x1, dx = tw - 1, 0, -1 end
      for x = x0, x1, dx do
        local k = y * tw + x + 1
        local cr = math.max(0, math.min(255, R[k] + er[k]))
        local cg = math.max(0, math.min(255, G[k] + eg[k]))
        local cb = math.max(0, math.min(255, B[k] + eb[k]))
        local c = nearest(pal, cr, cg, cb)
        P[k] = c
        local p = pal[c]
        -- capped, so a colour the palette can't match doesn't spray odd dots around
        local function cap(v) return math.max(-36, math.min(36, v)) end
        local qr, qg, qb = cap((cr - p[1]) * soft), cap((cg - p[2]) * soft), cap((cb - p[3]) * soft)
        local function push(xx, yy, f)
          if xx >= 0 and xx < tw and yy < th then
            local j = yy * tw + xx + 1
            er[j], eg[j], eb[j] = er[j] + qr * f, eg[j] + qg * f, eb[j] + qb * f
          end
        end
        push(x + dx, y, 7 / 16)
        push(x - dx, y + 1, 3 / 16)
        push(x, y + 1, 5 / 16)
        push(x + dx, y + 1, 1 / 16)
      end
      if y % 6 == 0 then yield() end
    end
  end
  -- each 2 x 3 cell: its two main colours, then which pixels take which
  local out = {}
  local cw, chh = tw / 2, th / 3
  for cy = 0, chh - 1 do
    local text, fg, bg = {}, {}, {}
    for cx = 0, cw - 1 do
      local px = {}
      for dy = 0, 2 do
        for dx = 0, 1 do
          px[#px + 1] = P[(cy * 3 + dy) * tw + cx * 2 + dx + 1]
        end
      end
      local count = {}
      for _, c in ipairs(px) do count[c] = (count[c] or 0) + 1 end
      local c1, c2, n1, n2 = px[6], nil, -1, -1
      for c, n in pairs(count) do
        if n > n1 then c2, n2 = c1, n1; c1, n1 = c, n
        elseif n > n2 then c2, n2 = c, n end
      end
      if not c2 or n2 <= 0 then c2 = c1 end
      -- pixels in other colours go to whichever of the two is closer
      local bits = {}
      for i, c in ipairs(px) do
        if c == c1 then bits[i] = 1
        elseif c == c2 then bits[i] = 0
        else
          local p, a1, a2 = pal[c], pal[c1], pal[c2]
          local d1 = (p[1] - a1[1]) ^ 2 + (p[2] - a1[2]) ^ 2 + (p[3] - a1[3]) ^ 2
          local d2 = (p[1] - a2[1]) ^ 2 + (p[2] - a2[2]) ^ 2 + (p[3] - a2[3]) ^ 2
          bits[i] = d1 <= d2 and 1 or 0
        end
      end
      -- the drawing characters can't light the bottom-right pixel: make it the background
      local f, bk = c1, c2
      if bits[6] == 1 then
        for i = 1, 6 do bits[i] = 1 - bits[i] end
        f, bk = c2, c1
      end
      local v = 0
      for i = 1, 5 do if bits[i] == 1 then v = v + 2 ^ (i - 1) end end
      text[#text + 1] = string.char(128 + v)
      fg[#fg + 1] = HEX:sub(f, f)
      bg[#bg + 1] = HEX:sub(bk, bk)
    end
    out[#out + 1] = { table.concat(text), table.concat(fg), table.concat(bg) }
    if cy % 4 == 0 then yield() end
  end
  return {
    rows = out, palette = pal, kept = kept, cols = cw, lines = chh, dithered = dither,
    x = math.floor((cols - cw) / 2) + 1, y = math.floor((rows - chh) / 2) + 1,
  }
end

-- Draw a rendered picture on t (the current terminal if nil), with its palette.
function picture.draw(pic, t, bgIndex)
  t = t or term.current()
  for i = 1, 16 do
    local p = pic.palette[i]
    if not (pic.kept and pic.kept[i]) then
      t.setPaletteColour(2 ^ (i - 1), p[1] / 255, p[2] / 255, p[3] / 255)
    end
  end
  -- the darkest colour fills around the picture
  local dark, dv = 1, math.huge
  for i = 1, 16 do
    local p = pic.palette[i]
    local v = p[1] + p[2] + p[3]
    if v < dv then dark, dv = i, v end
  end
  t.setBackgroundColour(2 ^ (dark - 1))
  t.clear()
  for i, row in ipairs(pic.rows) do
    t.setCursorPos(pic.x, pic.y + i - 1)
    t.blit(row[1], row[2], row[3])
  end
  return 2 ^ (dark - 1)
end

return picture
