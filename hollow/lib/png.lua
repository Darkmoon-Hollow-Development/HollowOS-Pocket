-- HollowOS PNG decoder: inflate + PNG, in plain Lua, streaming.
-- png.decode(data, tw, th, opts) reads a PNG (a string) and shrinks it to fit tw x th pixels as it
-- goes (row by row, so even big images don't need much memory). Returns w, h and r, g, b tables
-- (index = y * w + x + 1, values 0-255), or nil and an error. opts.yield is called now and then
-- (CC stops programs that run too long without yielding); opts.bg is the colour behind transparency.

local band, bor, rshift, lshift = bit32.band, bit32.bor, bit32.rshift, bit32.lshift
local byte, char = string.byte, string.char

local png = {}

-- Inflate (RFC 1951) -------------------------------------------------------------------

local LBASE = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 }
local LEXT = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local DBASE = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 }
local DEXT = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
local CLORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

-- A Huffman table as a lookup: code bits (read LSB first) -> symbol, for every length.
local function huffman(lengths, n)
  local count = {}
  for i = 0, 15 do count[i] = 0 end
  for i = 0, n - 1 do count[lengths[i] or 0] = count[lengths[i] or 0] + 1 end
  count[0] = 0
  local nextCode, code = {}, 0
  for bits = 1, 15 do
    code = lshift(code + count[bits - 1], 1)
    nextCode[bits] = code
  end
  -- map: [len] = { [reversed code] = symbol }
  local map, maxLen = {}, 0
  for sym = 0, n - 1 do
    local len = lengths[sym] or 0
    if len > 0 then
      local c = nextCode[len]
      nextCode[len] = c + 1
      local r = 0
      for _ = 1, len do r = bor(lshift(r, 1), band(c, 1)); c = rshift(c, 1) end
      map[len] = map[len] or {}
      map[len][r] = sym
      if len > maxLen then maxLen = len end
    end
  end
  return { map = map, max = maxLen }
end

local fixedLit, fixedDist
local function fixedTables()
  if fixedLit then return fixedLit, fixedDist end
  local l = {}
  for i = 0, 143 do l[i] = 8 end
  for i = 144, 255 do l[i] = 9 end
  for i = 256, 279 do l[i] = 7 end
  for i = 280, 287 do l[i] = 8 end
  fixedLit = huffman(l, 288)
  local d = {}
  for i = 0, 29 do d[i] = 5 end
  fixedDist = huffman(d, 30)
  return fixedLit, fixedDist
end

-- inflate(data, start, sink, yield): sink(byteValue) for every output byte.
local function inflate(data, start, sink, yield)
  local pos, bitbuf, bitcnt = start, 0, 0
  local len = #data
  local function bits(n)
    while bitcnt < n do
      if pos > len then error("the image data ends too early", 0) end
      bitbuf = bitbuf + lshift(byte(data, pos), bitcnt)
      pos = pos + 1
      bitcnt = bitcnt + 8
    end
    local v = band(bitbuf, lshift(1, n) - 1)
    bitbuf = rshift(bitbuf, n)
    bitcnt = bitcnt - n
    return v
  end
  local function decode(h)
    local code, l = 0, 0
    local map = h.map
    while l < h.max do
      code = code + lshift(bits(1), l)
      l = l + 1
      local m = map[l]
      if m then
        local s = m[code]
        if s then return s end
      end
    end
    error("bad compressed data", 0)
  end
  -- the 32 KiB window for back-references
  local win, wpos = {}, 0
  local count = 0
  local function out(b)
    win[wpos] = b
    wpos = band(wpos + 1, 32767)
    sink(b)
    count = count + 1
    if count >= 20000 then count = 0; yield() end
  end
  repeat
    local final = bits(1)
    local kind = bits(2)
    if kind == 0 then
      bitbuf, bitcnt = 0, 0
      local n = byte(data, pos) + byte(data, pos + 1) * 256
      pos = pos + 4
      for i = 0, n - 1 do out(byte(data, pos + i)) end
      pos = pos + n
    else
      local lit, dist
      if kind == 1 then lit, dist = fixedTables()
      elseif kind == 2 then
        local hlit, hdist, hclen = bits(5) + 257, bits(5) + 1, bits(4) + 4
        local cl = {}
        for i = 1, hclen do cl[CLORDER[i]] = bits(3) end
        local clh = huffman(cl, 19)
        local lens, i = {}, 0
        while i < hlit + hdist do
          local sym = decode(clh)
          if sym < 16 then lens[i] = sym; i = i + 1
          elseif sym == 16 then
            local prev = lens[i - 1] or 0
            for _ = 1, 3 + bits(2) do lens[i] = prev; i = i + 1 end
          elseif sym == 17 then
            for _ = 1, 3 + bits(3) do lens[i] = 0; i = i + 1 end
          else
            for _ = 1, 11 + bits(7) do lens[i] = 0; i = i + 1 end
          end
        end
        local ll, dl = {}, {}
        for j = 0, hlit - 1 do ll[j] = lens[j] end
        for j = 0, hdist - 1 do dl[j] = lens[hlit + j] end
        lit, dist = huffman(ll, hlit), huffman(dl, hdist)
      else
        error("bad compressed data", 0)
      end
      while true do
        local sym = decode(lit)
        if sym < 256 then out(sym)
        elseif sym == 256 then break
        else
          sym = sym - 257
          local length = LBASE[sym + 1] + bits(LEXT[sym + 1])
          local ds = decode(dist)
          local d = DBASE[ds + 1] + bits(DEXT[ds + 1])
          local from = band(wpos - d, 32767)
          for _ = 1, length do
            out(win[from])
            from = band(from + 1, 32767)
          end
        end
      end
    end
  until final == 1
end
png.inflate = inflate

-- PNG ------------------------------------------------------------------------------------

local function u32(s, i)
  local a, b, c, d = byte(s, i, i + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

function png.isPNG(data) return data:sub(1, 8) == "\137PNG\r\n\26\n" end

function png.size(data)
  if not png.isPNG(data) then return nil end
  return u32(data, 17), u32(data, 21)
end

function png.decode(data, tw, th, opts)
  opts = opts or {}
  local yield = opts.yield or function() end
  local bgR, bgG, bgB = (opts.bg or { 22, 20, 43 })[1], (opts.bg or { 22, 20, 43 })[2], (opts.bg or { 22, 20, 43 })[3]
  if not png.isPNG(data) then return nil, "That isn't a PNG image" end
  local pos = 9
  local W, H, depth, ctype, interlace
  local plte, trns = nil, nil
  local idat = {}
  while pos <= #data do
    local clen = u32(data, pos)
    local ctyp = data:sub(pos + 4, pos + 7)
    local body = data:sub(pos + 8, pos + 7 + clen)
    if ctyp == "IHDR" then
      W, H = u32(body, 1), u32(body, 5)
      depth, ctype, interlace = byte(body, 9), byte(body, 10), byte(body, 13)
    elseif ctyp == "PLTE" then plte = body
    elseif ctyp == "tRNS" then trns = body
    elseif ctyp == "IDAT" then idat[#idat + 1] = body
    elseif ctyp == "IEND" then break end
    pos = pos + 12 + clen
  end
  if not W then return nil, "The PNG has no header" end
  if interlace ~= 0 then return nil, "Interlaced PNGs aren't supported (save it again without interlacing)" end
  local channels = ({ [0] = 1, [2] = 3, [3] = 1, [4] = 2, [6] = 4 })[ctype]
  if not channels then return nil, "Unknown PNG colour type" end
  local bpp = math.max(1, math.floor(channels * depth / 8))   -- bytes per pixel, for filtering
  local stride = math.ceil(W * channels * depth / 8)          -- bytes per row
  local zdata = table.concat(idat)

  -- the size to shrink to, keeping the shape
  local scale = math.min(tw / W, th / H, 1)
  local ow, oh = math.max(1, math.floor(W * scale + 0.5)), math.max(1, math.floor(H * scale + 0.5))
  local sr, sg, sb, sn = {}, {}, {}, {}
  for i = 1, ow * oh do sr[i], sg[i], sb[i], sn[i] = 0, 0, 0, 0 end
  local colOut = {}
  for x = 0, W - 1 do colOut[x] = math.min(ow - 1, math.floor(x * ow / W)) end

  local prev, cur = {}, {}
  for i = 1, stride do prev[i] = 0 end
  local row, inRow, filter = 0, -1, 0  -- inRow -1: next byte is the filter type
  local maxv = lshift(1, depth) - 1

  local function sample(i)
    -- value of sample i (0-based) in the current row, for depths below 8
    if depth == 8 then return cur[i + 1] end
    if depth == 16 then return cur[i * 2 + 1] end
    local bitpos = i * depth
    local b = cur[math.floor(bitpos / 8) + 1]
    local shift = 8 - depth - (bitpos % 8)
    return band(rshift(b, shift), maxv)
  end

  local function finishRow()
    local oy = math.min(oh - 1, math.floor(row * oh / H))
    local base = oy * ow
    for x = 0, W - 1 do
      local r, g, b, a
      if ctype == 2 then
        r, g, b, a = sample(x * 3), sample(x * 3 + 1), sample(x * 3 + 2), 255
      elseif ctype == 6 then
        r, g, b, a = sample(x * 4), sample(x * 4 + 1), sample(x * 4 + 2), sample(x * 4 + 3)
      elseif ctype == 0 then
        local v = sample(x)
        if depth < 8 then v = math.floor(v * 255 / maxv) end
        r, g, b, a = v, v, v, 255
      elseif ctype == 4 then
        local v = sample(x * 2)
        r, g, b, a = v, v, v, sample(x * 2 + 1)
      else -- palette
        local p = sample(x)
        r, g, b = byte(plte, p * 3 + 1) or 0, byte(plte, p * 3 + 2) or 0, byte(plte, p * 3 + 3) or 0
        a = trns and byte(trns, p + 1) or 255
      end
      if a < 255 then
        r = math.floor((r * a + bgR * (255 - a)) / 255)
        g = math.floor((g * a + bgG * (255 - a)) / 255)
        b = math.floor((b * a + bgB * (255 - a)) / 255)
      end
      local k = base + colOut[x] + 1
      sr[k] = sr[k] + r; sg[k] = sg[k] + g; sb[k] = sb[k] + b; sn[k] = sn[k] + 1
    end
    prev, cur = cur, prev
    row = row + 1
    if row % 8 == 0 then yield(row / H) end
  end

  local function sink(v)
    if row >= H then return end
    if inRow < 0 then
      filter = v
      inRow = 0
      return
    end
    inRow = inRow + 1
    local i = inRow
    local a = i > bpp and cur[i - bpp] or 0
    local up = prev[i]
    if filter == 1 then v = band(v + a, 255)
    elseif filter == 2 then v = band(v + up, 255)
    elseif filter == 3 then v = band(v + math.floor((a + up) / 2), 255)
    elseif filter == 4 then
      local c = i > bpp and prev[i - bpp] or 0
      local p = a + up - c
      local pa, pb, pc = math.abs(p - a), math.abs(p - up), math.abs(p - c)
      local pr = (pa <= pb and pa <= pc) and a or (pb <= pc and up or c)
      v = band(v + pr, 255)
    end
    cur[i] = v
    if inRow == stride then
      finishRow()
      inRow = -1
    end
  end

  -- zlib wrapper: 2 header bytes, then deflate
  local ok, err = pcall(inflate, zdata, 3, sink, function() yield(row / H) end)
  if not ok then return nil, err end
  for i = 1, ow * oh do
    local n = sn[i]
    if n > 0 then sr[i], sg[i], sb[i] = sr[i] / n, sg[i] / n, sb[i] / n
    else sr[i], sg[i], sb[i] = bgR, bgG, bgB end
  end
  return ow, oh, sr, sg, sb
end

return png
