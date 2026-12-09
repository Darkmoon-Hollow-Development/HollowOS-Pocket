-- HollowOS disks: floppy disks in attached Disk Drives become extra storage.
-- Pictures, App Store apps, a picture wallpaper and update backups go on the computer while it has
-- room (keeping RESERVE free for updates), and on a disk when it doesn't.
local D = {}
D.RESERVE = 150 * 1024

local ROOT = { images = "/images", store = "/hollow/store", backup = "/hollow/.backup", data = "/hollow/data" }

-- every drive with a disk in it: { name, mount, label, free, size }
function D.list()
  local out = {}
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "drive" and disk.hasData(n) then
      local mount = "/" .. disk.getMountPath(n)
      local ok, free = pcall(fs.getFreeSpace, mount)
      local cap = fs.getCapacity and select(2, pcall(fs.getCapacity, mount)) or nil
      out[#out + 1] = { name = n, mount = mount, label = disk.getLabel(n), free = ok and free or 0,
        size = type(cap) == "number" and cap or nil }
    end
  end
  table.sort(out, function(a, b) return a.mount < b.mount end)
  return out
end

local function folderOn(d, kind) return d.mount .. "/hollow/" .. kind end

-- A folder with room for `size` bytes of `kind` (images, store, backup, data), or nil if nothing has room.
-- keepReserve = false lets it use the computer's reserve too.
function D.place(kind, size, keepReserve)
  size = size or 0
  local reserve = keepReserve == false and 4096 or D.RESERVE
  -- the Recycle Bin on the computer gives way before anything goes elsewhere
  if fs.getFreeSpace("/") - size <= reserve and fs.exists("/hollow/trash") then
    pcall(function() dofile("/hollow/lib/trash.lua").makeRoom(size + reserve + 1) end)
  end
  if fs.getFreeSpace("/") - size > reserve then
    if not fs.exists(ROOT[kind]) then fs.makeDir(ROOT[kind]) end
    return ROOT[kind], false
  end
  local best = nil
  for _, d in ipairs(D.list()) do
    if d.free - size > 2048 and (not best or d.free > best.free) then best = d end
  end
  if best then
    local f = folderOn(best, kind)
    if not fs.exists(f) then fs.makeDir(f) end
    return f, true
  end
  return nil
end

-- every folder that may hold `kind`: the computer's first, then each disk's
function D.folders(kind)
  local out = { ROOT[kind] }
  for _, d in ipairs(D.list()) do
    local f = folderOn(d, kind)
    if fs.isDir(f) then out[#out + 1] = f end
  end
  return out
end

-- free space on the computer and every disk, in bytes
function D.totals()
  local free = fs.getFreeSpace("/")
  local n = 0
  for _, d in ipairs(D.list()) do free = free + d.free; n = n + 1 end
  return free, n
end

return D
