-- HollowOS service: your network of HollowOS computers (and pockets and displays) over rednet.
-- Every computer with the same network code (the Share code in Alerts) says hello every 15 seconds,
-- so the Network app can list them; they can be updated, restarted or restyled from one place,
-- and users can send each other messages with delivered and read receipts.

local PROTOCOL = "hollow_net"
local HELLO = 15
local cfg = hollow.config
cfg.share = cfg.share or {}

local net = { peers = {}, inbox = {}, outbox = {}, unread = 0 }
hollow.net = net

local BOX = "/hollow/data/messages.db"

local function save()
  local f = fs.open(BOX, "w")
  if f then f.write(textutils.serialize({ inbox = net.inbox, outbox = net.outbox })); f.close() end
end
local function load()
  local f = fs.open(BOX, "r")
  if not f then return end
  local t = textutils.unserialize(f.readAll() or "")
  f.close()
  if type(t) == "table" then net.inbox, net.outbox = t.inbox or {}, t.outbox or {} end
  net.unread = 0
  for _, m in ipairs(net.inbox) do if not m.read then net.unread = net.unread + 1 end end
end

local function code() return cfg.share.code end
function net.ready() return code() ~= nil and code() ~= "" end

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end
function net.hasModem() return openModems() end

local function label() return os.getComputerLabel() or ("Computer #" .. os.getComputerID()) end
local function me() return (hollow.user and hollow.user()) or cfg.user or "?" end

local function send(to, msg)
  if not net.ready() or not openModems() then return false end
  msg.code = code()
  msg.from = os.getComputerID()
  if to then rednet.send(to, msg, PROTOCOL) else rednet.broadcast(msg, PROTOCOL) end
  return true
end

local function hello()
  send(nil, { type = "hello", label = label(), user = me(), version = hollow.version, edition = hollow.name,
    pocket = pocket ~= nil, uptime = math.floor(os.clock()), locked = hollow.security and hollow.security.locked or false })
end

-- Commands to another computer (or nil for all of them): "update", "restart", or
-- "style" with { scheme, accent, layout }
function net.command(to, cmd, args)
  return send(to, { type = "cmd", cmd = cmd, args = args })
end

-- A message to a computer id (or nil for everyone). Returns the message.
function net.message(to, text, toLabel)
  local m = { toLabel = toLabel, mid = os.getComputerID() .. "-" .. os.epoch("utc"), to = to, text = text, user = me(),
    time = textutils.formatTime(os.time(), false), day = os.day(), state = "sent" }
  if not send(to, { type = "msg", mid = m.mid, text = text, user = m.user, label = label(), time = m.time, day = m.day, all = to == nil }) then
    m.state = "not sent"
  end
  table.insert(net.outbox, 1, m)
  while #net.outbox > 50 do table.remove(net.outbox) end
  save()
  os.queueEvent("hollow_messages")
  return m
end

-- Stargate address books, shared between your bases: [computer id] = { label, book, at }
net.gatebooks = {}
function net.shareBook(book, home)
  return send(nil, { type = "gatebook", book = book, home = home, label = label() })
end

-- An announcement for every HollowOS computer on the network
function net.announce(text) return send(nil, { type = "announce", text = text, label = label() }) end

-- Mark every message as read (and tell the senders)
function net.markRead()
  local changed = false
  for _, m in ipairs(net.inbox) do
    if not m.read then
      m.read = true
      changed = true
      send(m.fromId, { type = "read", mid = m.mid })
    end
  end
  net.unread = 0
  if changed then save(); os.queueEvent("hollow_messages") end
end

-- Quest progress: shared with every computer on the network that uses the same quest book
function net.quest(book, chapterId, questId, done)
  return send(nil, { type = "quest", book = book, chapter = chapterId, quest = questId, done = done and true or false, user = me() })
end

function net.questBulk(book, list)
  return send(nil, { type = "quest_bulk", book = book, list = list, user = me() })
end

function net.deleteAll(which)
  if which == "inbox" then net.inbox = {} else net.outbox = {} end
  save()
  os.queueEvent("hollow_messages")
end

local function onMessage(id, m)
  if type(m) ~= "table" or m.code ~= code() or id == os.getComputerID() then return end
  if m.type == "hello" then
    net.peers[id] = { id = id, label = tostring(m.label or id), user = m.user, version = m.version, edition = m.edition,
      pocket = m.pocket, uptime = m.uptime, locked = m.locked, seen = os.clock() }
    os.queueEvent("hollow_network")
  elseif m.type == "quest" and type(m.book) == "string" and type(m.quest) == "string" then
    local ok, qb = pcall(function() return dofile("/hollow/lib/questbook.lua")(hollow) end)
    if ok and qb then
      local was = qb.isDone(m.chapter, m.quest)
      qb.remote(m.book, m.chapter, m.quest, m.done)
      if m.done and not was then hollow.notify(tostring(m.user or "Someone") .. " finished a quest", 3) end
    end
  elseif m.type == "quest_bulk" and type(m.book) == "string" and type(m.list) == "table" then
    local ok, qb = pcall(function() return dofile("/hollow/lib/questbook.lua")(hollow) end)
    if ok and qb then qb.remoteBulk(m.book, m.list) end
  elseif m.type == "hello?" then
    hello()
  elseif m.type == "cmd" then
    -- "Remote control: off" in the Network app refuses everything but update checks
    if cfg.share.control == false and m.cmd ~= "update" then return end
    local who = (net.peers[id] and net.peers[id].label) or ("#" .. id)
    if hollow.security then pcall(hollow.security.addLog, "Network: " .. tostring(m.cmd) .. " from " .. who, "info") end
    if m.cmd == "update" and hollow.updater then
      hollow.notify("Checking for updates (asked by " .. who .. ")", 4)
      hollow.updater.check(true)
    elseif m.cmd == "restart" then
      hollow.notify("Restarting (asked by " .. who .. ")", 3)
      sleep(2)
      os.reboot()
    elseif m.cmd == "style" and type(m.args) == "table" then
      -- (a pocket keeps its phone layout)
      if m.args.layout and not pocket then cfg.layout = (m.args.layout == "classic") and "classic" or nil; hollow.saveConfig(); os.queueEvent("hollow_layout") end
      if m.args.accent then hollow.setAccent(m.args.accent) end
      if m.args.scheme then hollow.setScheme(m.args.scheme) end
    end
  elseif m.type == "gatebook" and type(m.book) == "table" then
    net.gatebooks[id] = { label = tostring(m.label or ("Computer #" .. id)), book = m.book, home = m.home, at = os.clock() }
    os.queueEvent("hollow_gatebooks")
  elseif m.type == "announce" and type(m.text) == "string" then
    if hollow.announce and not hollow.config.noRemoteAnnounce then hollow.announce(m.text:sub(1, 200), { remote = true, from = m.label }) end
  elseif m.type == "msg" and type(m.text) == "string" then
    for _, x in ipairs(net.inbox) do if x.mid == m.mid then return end end
    table.insert(net.inbox, 1, { mid = m.mid, fromId = id, user = m.user, label = m.label, text = m.text:sub(1, 500),
      time = m.time, day = m.day, all = m.all })
    while #net.inbox > 50 do table.remove(net.inbox) end
    net.unread = net.unread + 1
    save()
    send(id, { type = "delivered", mid = m.mid })
    hollow.notify("Message from " .. tostring(m.user or m.label) .. ": " .. m.text:sub(1, 80), 6)
    os.queueEvent("hollow_messages")
  elseif (m.type == "delivered" or m.type == "read") and m.mid then
    for _, x in ipairs(net.outbox) do
      if x.mid == m.mid then
        x.readers = x.readers or {}
        if m.type == "read" then x.state = "read"; x.readers[id] = "read"
        elseif x.state ~= "read" then x.state = "delivered"; x.readers[id] = x.readers[id] or "delivered" end
      end
    end
    save()
    os.queueEvent("hollow_messages")
  end
end

-- The list of computers heard from in the last minute, newest first
function net.list()
  local out = {}
  for id, p in pairs(net.peers) do
    p.online = os.clock() - p.seen < HELLO * 4
    out[#out + 1] = p
  end
  table.sort(out, function(a, b)
    if a.online ~= b.online then return a.online end
    return a.label:lower() < b.label:lower()
  end)
  return out
end

function net.refresh()
  send(nil, { type = "hello?" })
  hello()
end

load()
openModems()
hello()
local timer = os.startTimer(HELLO)
while true do
  local e, a, b, c = os.pullEvent()
  if e == "timer" and a == timer then
    hello()
    timer = os.startTimer(HELLO)
  elseif e == "rednet_message" and c == PROTOCOL then
    onMessage(a, b)
  elseif e == "peripheral" then
    openModems()
  end
end
