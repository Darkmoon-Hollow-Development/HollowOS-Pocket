-- HollowOS Recycle Bin: deleted files and folders go to a "hollow/trash" folder on the same drive
-- (so it doesn't take extra room), and can be put back. Emptied oldest-first when the computer is
-- short of room.
local T = {}

local function mountOf(path)
  path = "/" .. fs.combine(path, "")
  local m = path:match("^/(disk%d*)/") or path:match("^/(disk%d*)$")
  return m and ("/" .. m) or ""
end
local function binOf(path) return mountOf(path) .. "/hollow/trash" end
local function indexFile(bin) return bin .. "/index" end

local function load(bin)
  local f = fs.open(indexFile(bin), "r")
  if not f then return {} end
  local t = textutils.unserialize(f.readAll() or "") or {}
  f.close()
  return t
end
local function save(bin, list)
  if not fs.exists(bin) then fs.makeDir(bin) end
  local f = fs.open(indexFile(bin), "w")
  f.write(textutils.serialize(list))
  f.close()
end

local function sizeOf(p)
  if not fs.isDir(p) then return fs.getSize(p) end
  local n = 0
  for _, c in ipairs(fs.list(p)) do n = n + sizeOf(fs.combine(p, c)) end
  return n
end

-- every bin: the computer's, then each disk's
local function bins()
  local out = { "/hollow/trash" }
  for _, n in ipairs(fs.list("/")) do
    if n:match("^disk%d*$") and fs.isDir("/" .. n .. "/hollow/trash") then out[#out + 1] = "/" .. n .. "/hollow/trash" end
  end
  return out
end

-- Move a file or folder to the bin. Returns true, or false and why.
function T.put(path)
  path = "/" .. fs.combine(path, "")
  if not fs.exists(path) then return false, "It's not there" end
  if fs.isReadOnly(path) then return false, "That's read-only" end
  if path:match("/hollow/trash") then fs.delete(path); return true end
  local bin = binOf(path)
  if not fs.exists(bin) then fs.makeDir(bin) end
  local list = load(bin)
  local id = tostring(os.epoch("utc")) .. "_" .. fs.getName(path)
  local ok, err = pcall(fs.move, path, bin .. "/" .. id)
  if not ok then return false, tostring(err) end
  table.insert(list, 1, { id = id, from = path, name = fs.getName(path), size = sizeOf(bin .. "/" .. id),
    dir = fs.isDir(bin .. "/" .. id), time = textutils.formatTime(os.time(), false), day = os.day() })
  save(bin, list)
  os.queueEvent("hollow_trash")
  return true
end

-- everything in every bin, newest first: { id, from, name, size, dir, time, day, bin }
function T.list()
  local out = {}
  for _, bin in ipairs(bins()) do
    for _, e in ipairs(load(bin)) do
      if fs.exists(bin .. "/" .. e.id) then e.bin = bin; out[#out + 1] = e end
    end
  end
  table.sort(out, function(a, b) return a.id > b.id end)
  return out
end

local function drop(e)
  local list = load(e.bin)
  for i = #list, 1, -1 do if list[i].id == e.id then table.remove(list, i) end end
  save(e.bin, list)
end

-- Put it back where it was (or beside it, if that name is taken now)
function T.restore(e)
  local to = e.from
  local k = 2
  while fs.exists(to) do to = e.from:gsub("(%.?[^./]*)$", "-" .. k .. "%1", 1); k = k + 1 end
  local dir = fs.getDir(to)
  if dir ~= "" and not fs.exists(dir) then fs.makeDir(dir) end
  local ok, err = pcall(fs.move, e.bin .. "/" .. e.id, to)
  if not ok then return false, tostring(err) end
  drop(e)
  os.queueEvent("hollow_trash")
  return true, to
end

function T.remove(e)
  if fs.exists(e.bin .. "/" .. e.id) then fs.delete(e.bin .. "/" .. e.id) end
  drop(e)
  os.queueEvent("hollow_trash")
end

function T.empty()
  for _, bin in ipairs(bins()) do if fs.exists(bin) then fs.delete(bin) end end
  os.queueEvent("hollow_trash")
end

function T.size()
  local n, c = 0, 0
  for _, e in ipairs(T.list()) do n = n + (e.size or 0); c = c + 1 end
  return n, c
end

-- Make room on the computer: delete the oldest things in its bin until `want` bytes are free
function T.makeRoom(want)
  local list = load("/hollow/trash")
  while #list > 0 and fs.getFreeSpace("/") < want do
    local e = table.remove(list)
    if fs.exists("/hollow/trash/" .. e.id) then fs.delete("/hollow/trash/" .. e.id) end
  end
  if fs.exists("/hollow/trash") then save("/hollow/trash", list) end
end

return T
