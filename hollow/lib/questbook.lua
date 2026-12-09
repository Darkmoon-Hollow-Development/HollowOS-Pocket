-- HollowOS quest book: a modpack's Ember's Questing quests (converted by tools/questbook.py and put
-- on GitHub), read one chapter at a time and kept in memory. Progress is kept by HollowOS, per book,
-- and shared with the other computers on your network.
-- Use: local qb = dofile("/hollow/lib/questbook.lua")(hollow)
-- Made once and kept on the hollow table, so the Quests app and the monitor board share it.
return function(hollow)
if hollow.questbook then return hollow.questbook end

local cfg = hollow.config
cfg.quests = cfg.quests or {}
local qc = cfg.quests
local DEFAULT = "https://raw.githubusercontent.com/Darkmoon-Hollow-Development/HollowOS/main/questbooks/chevron_ten/"
qc.url = qc.url or DEFAULT
qc.done = qc.done or {}

local qb = { index = nil, chapters = {}, err = nil, DEFAULT = DEFAULT }
hollow.questbook = qb

local function key() return qc.url end
local function doneSet()
  qc.done[key()] = qc.done[key()] or {}
  return qc.done[key()]
end

local function get(url)
  if not http then return nil, "HTTP is turned off for computers on this server" end
  local ok, res, e = pcall(http.get, { url = url .. "?t=" .. math.floor(os.epoch("utc") / 60000), binary = true })
  if not ok or not res then return nil, tostring(e or res or "no answer") end
  local body = res.readAll()
  res.close()
  return body
end

local function parse(body)
  body = (body or ""):gsub("^%-%-[^\n]*\n", "")
  local t = textutils.unserialize(body)
  if type(t) ~= "table" then return nil end
  return t
end

-- The book's chapter list (downloaded once)
function qb.loadIndex(force)
  if qb.index and not force then return qb.index end
  local body, e = get(qc.url .. "index.lua")
  if not body then qb.err = "Couldn't download the quest book: " .. tostring(e); return nil end
  local t = parse(body)
  if not t or type(t.chapters) ~= "table" then qb.err = "That isn't a HollowOS quest book (index.lua)"; return nil end
  qb.index, qb.err = t, nil
  if force then qb.chapters = {} end
  return t
end

function qb.chapter(id)
  if qb.chapters[id] then return qb.chapters[id] end
  local body, e = get(qc.url .. id .. ".lua")
  if not body then qb.err = "Couldn't download the chapter: " .. tostring(e); return nil end
  local t = parse(body)
  if not t or type(t.quests) ~= "table" then qb.err = "That chapter file is broken"; return nil end
  t.byId = {}
  for _, q in ipairs(t.quests) do t.byId[q.id] = q; q.chapter = id end
  qb.chapters[id] = t
  return t
end

function qb.setBook(url)
  if url:sub(-1) ~= "/" then url = url .. "/" end
  qc.url = url
  hollow.saveConfig()
  qb.index, qb.chapters = nil, {}
end

-- Progress ----------------------------------------------------------------------

function qb.isDone(chapterId, questId)
  local d = doneSet()[chapterId]
  return d ~= nil and d[questId] == true
end
-- done in any chapter (dependencies can point at another chapter's quest)
function qb.doneAnywhere(questId)
  for _, d in pairs(doneSet()) do if d[questId] then return true end end
  return false
end

function qb.setDone(chapterId, questId, done, fromNetwork)
  local set = doneSet()
  set[chapterId] = set[chapterId] or {}
  set[chapterId][questId] = done or nil
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
  -- tell the rest of the network (same book), so a team shares progress
  if not fromNetwork and hollow.net and hollow.net.quest then pcall(hollow.net.quest, key(), chapterId, questId, done) end
end

-- called by the network service when another computer ticks a quest
function qb.remote(book, chapterId, questId, done)
  if book ~= key() then return end
  qb.setDone(chapterId, questId, done, true)
end

function qb.doneCount(chapterId)
  local n = 0
  for _ in pairs(doneSet()[chapterId] or {}) do n = n + 1 end
  return n
end

function qb.total()
  local done, all = 0, 0
  for _, c in ipairs((qb.index and qb.index.chapters) or {}) do
    all = all + (c.count or 0)
    done = done + math.min(c.count or 0, qb.doneCount(c.id))
  end
  return done, all
end

-- Pins: quests you're keeping an eye on, as "chapter/quest" ------------------------
qc.pins = qc.pins or {}
local function pinSet()
  qc.pins[key()] = qc.pins[key()] or {}
  return qc.pins[key()]
end
function qb.isPinned(q) return pinSet()[q.chapter .. "/" .. q.id] == true end
function qb.togglePin(q)
  local set, k = pinSet(), q.chapter .. "/" .. q.id
  set[k] = (not set[k]) or nil
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
end
-- pinned quests (loads their chapters); done ones drop off the end
function qb.pinned()
  local out = {}
  for k in pairs(pinSet()) do
    local ch, id = k:match("^([^/]+)/(.+)$")
    local c = ch and qb.chapter(ch)
    if c and c.byId[id] then out[#out + 1] = c.byId[id] end
  end
  table.sort(out, function(a, b)
    local da, db = qb.isDone(a.chapter, a.id), qb.isDone(b.chapter, b.id)
    if da ~= db then return db end
    return a.title < b.title
  end)
  return out
end

-- Every chapter (downloads the ones not loaded yet; tick(i, n) shows progress)
function qb.loadAll(tick)
  for i, c in ipairs((qb.index and qb.index.chapters) or {}) do
    if tick then tick(i, #qb.index.chapters) end
    qb.chapter(c.id)
  end
end

-- Quests whose title, description or task items mention the text
function qb.find(text)
  text = text:lower()
  local out = {}
  for _, c in ipairs((qb.index and qb.index.chapters) or {}) do
    local ch = qb.chapters[c.id]
    for _, q in ipairs(ch and ch.quests or {}) do
      local hay = q.title:lower() .. " " .. table.concat(q.desc or {}, " "):lower()
      for _, t in ipairs(q.tasks or {}) do hay = hay .. " " .. tostring(t.item or t.block or t.entity or t.adv or ""):lower() end
      if hay:find(text, 1, true) then out[#out + 1] = q end
    end
  end
  return out
end

-- Import from Ember's Questing ---------------------------------------------------
-- The mod keeps everyone's progress in the world's data/embersquesting_progress.dat (gzip + NBT).
-- HollowOS can read a copy of that file: dragged onto the computer's screen, or put in its folder.

local function gunzip(data, tick)
  if data:byte(1) ~= 0x1f or data:byte(2) ~= 0x8b then return data end
  local band = bit32.band
  local flg, pos = data:byte(4), 11
  if band(flg, 4) ~= 0 then pos = pos + 2 + data:byte(pos) + data:byte(pos + 1) * 256 end
  if band(flg, 8) ~= 0 then pos = data:find("\0", pos, true) + 1 end
  if band(flg, 16) ~= 0 then pos = data:find("\0", pos, true) + 1 end
  if band(flg, 2) ~= 0 then pos = pos + 2 end
  local png = dofile("/hollow/lib/png.lua")
  local parts, buf, n = {}, {}, 0
  png.inflate(data, pos, function(b)
    n = n + 1
    buf[n] = string.char(b)
    if n >= 4096 then parts[#parts + 1] = table.concat(buf); buf, n = {}, 0 end
  end, tick or function() end)
  parts[#parts + 1] = table.concat(buf, "", 1, n)
  return table.concat(parts)
end

-- A small NBT reader: compounds become tables, lists become arrays; numbers we don't need are skipped
local function readNBT(s)
  local pos = 1
  local function u8() local b = s:byte(pos); pos = pos + 1; return b end
  local function u16() local a, b = s:byte(pos, pos + 1); pos = pos + 2; return a * 256 + b end
  local function i32()
    local a, b, c, d = s:byte(pos, pos + 3); pos = pos + 4
    local v = ((a * 256 + b) * 256 + c) * 256 + d
    if v >= 2147483648 then v = v - 4294967296 end
    return v
  end
  local function str() local l = u16(); local v = s:sub(pos, pos + l - 1); pos = pos + l; return v end
  local payload
  payload = function(t)
    if t == 1 then local v = u8(); return v >= 128 and v - 256 or v
    elseif t == 2 then local v = u16(); return v >= 32768 and v - 65536 or v
    elseif t == 3 then return i32()
    elseif t == 4 then pos = pos + 8; return 0
    elseif t == 5 then pos = pos + 4; return 0
    elseif t == 6 then pos = pos + 8; return 0
    elseif t == 7 then local n = i32(); pos = pos + n; return {}
    elseif t == 8 then return str()
    elseif t == 9 then
      local et, n = u8(), i32()
      local out = {}
      for i = 1, n do out[i] = payload(et) end
      return out
    elseif t == 10 then
      local out = {}
      while true do
        local tt = u8()
        if tt == 0 or tt == nil then return out end
        local k = str()
        out[k] = payload(tt)
      end
    elseif t == 11 then local n = i32(); pos = pos + 4 * n; return {}
    elseif t == 12 then local n = i32(); pos = pos + 8 * n; return {}
    end
    error("not an NBT file")
  end
  local t = u8()
  str()
  return payload(t)
end

-- Read embersquesting_progress.dat. Returns a list of { owner = uuid, quests = { "chapter/quest", ... } },
-- most quests first, or nil and a reason.
function qb.readProgress(data, tick)
  local ok, raw = pcall(gunzip, data, tick)
  if not ok then return nil, "That file isn't Ember's Questing progress (it didn't unzip)" end
  local ok2, root = pcall(readNBT, raw)
  if not ok2 or type(root) ~= "table" then return nil, "That file isn't Ember's Questing progress" end
  local owners = (root.data or root).owners
  if type(owners) ~= "table" then return nil, "No quest progress in that file" end
  local out = {}
  for uuid, o in pairs(owners) do
    local list = {}
    for id, q in pairs((type(o) == "table" and o.quests) or {}) do
      if type(q) == "table" and (q.completed == 1 or (q.completions or 0) > 0) then list[#list + 1] = id end
    end
    if #list > 0 then out[#out + 1] = { owner = uuid, quests = list } end
  end
  table.sort(out, function(a, b) return #a.quests > #b.quests end)
  if #out == 0 then return nil, "Nobody has finished a quest in that file yet" end
  return out
end

-- Mark a list of "chapter/quest" ids done; returns how many were new. Shares them in one go.
function qb.importDone(list)
  local set = doneSet()
  local new, shared = 0, {}
  for _, id in ipairs(list) do
    local ch, q = id:match("^([^/]+)/(.+)$")
    if ch then
      set[ch] = set[ch] or {}
      if not set[ch][q] then set[ch][q] = true; new = new + 1 end
      shared[#shared + 1] = id
    end
  end
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
  if hollow.net and hollow.net.questBulk then pcall(hollow.net.questBulk, key(), shared) end
  return new
end
function qb.remoteBulk(book, list)
  if book ~= key() then return end
  local set = doneSet()
  for _, id in ipairs(list) do
    local ch, q = tostring(id):match("^([^/]+)/(.+)$")
    if ch then set[ch] = set[ch] or {}; set[ch][q] = true end
  end
  hollow.saveConfig()
  os.queueEvent("hollow_quests")
end

-- Names and tasks ---------------------------------------------------------------

function qb.pretty(id)
  id = tostring(id or "?")
  local rs = hollow.storage
  if rs and rs.byName and rs.byName[id] then return rs.byName[id].label end
  local last = id:match("([^:/]+)$") or id
  last = last:gsub("_", " ")
  return (last:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

-- How many of an item storage has (nil when there's no storage to look in)
local function inStorage(item)
  local rs = hollow.storage
  if not rs or rs.err or not rs.byName or not rs.updated then return nil end
  return rs.amount(item)
end

-- One line describing a task, and whether HollowOS can see it's done (true/false/nil = can't tell)
function qb.task(t)
  local n = t.n or 1
  local cnt = n > 1 and (n .. " x ") or ""
  if t.t == "item" then
    local have = inStorage(t.item)
    local line = "Get " .. cnt .. qb.pretty(t.item)
    if have then return line .. " (" .. math.min(have, n) .. "/" .. n .. " in storage)", have >= n end
    return line, nil
  elseif t.t == "craft" then return "Craft " .. cnt .. qb.pretty(t.item), nil
  elseif t.t == "advancement" then return "Advancement: " .. qb.pretty(t.adv), nil
  elseif t.t == "place_block" then return "Place " .. cnt .. qb.pretty(t.block), nil
  elseif t.t == "kill" then return "Defeat " .. cnt .. qb.pretty(t.entity), nil
  elseif t.t == "observe" then return "Look at " .. qb.pretty(t.block), nil
  elseif t.t == "location" then
    if t.structure then return "Find " .. qb.pretty(t.structure), nil end
    if t.biome then return "Visit " .. qb.pretty(t.biome), nil end
    if t.dimension then return "Go to " .. qb.pretty(t.dimension), nil end
    return "Go somewhere", nil
  end
  return tostring(t.t), nil
end

function qb.reward(r)
  if r.t == "xp" then return r.n .. " XP" end
  if r.t == "item" then return (r.n > 1 and (r.n .. " x ") or "") .. qb.pretty(r.item) end
  return "?"
end

-- "done", "ready" (every task looks done from storage), "open" or "locked"
function qb.status(q)
  if qb.isDone(q.chapter, q.id) then return "done" end
  for _, d in ipairs(q.deps or {}) do if not qb.doneAnywhere(d) then return "locked" end end
  if q.any and #q.any > 0 then
    local ok = false
    for _, d in ipairs(q.any) do if qb.doneAnywhere(d) then ok = true end end
    if not ok then return "locked" end
  end
  local all, seen = true, false
  for _, t in ipairs(q.tasks or {}) do
    local _, ok = qb.task(t)
    if ok == nil or ok == false then all = false end
    seen = true
  end
  if seen and all then return "ready" end
  return "open"
end

-- The next quests to do in a loaded chapter (ready first, then open), at most n
function qb.next(chapterId, n)
  local c = qb.chapters[chapterId]
  if not c then return {} end
  local ready, open = {}, {}
  for _, q in ipairs(c.quests) do
    local s = qb.status(q)
    if s == "ready" then ready[#ready + 1] = q elseif s == "open" and not q.optional then open[#open + 1] = q end
  end
  for _, q in ipairs(open) do ready[#ready + 1] = q end
  while #ready > (n or 5) do table.remove(ready) end
  return ready
end

return qb
end
