-- HollowOS Messages: send notes to other HollowOS users on your network, with receipts.
-- Sent: one tick when it reached their computer, two when they've read it.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local net = hollow.net
local box = "inbox"
local scroll = 0
local open = nil -- the message being read
local btns = {}
local rows = {}

if not net then
  ui.clear(theme.bg); ui.header("Messages")
  ui.text(2, 3, "The network service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function who(m) return tostring(m.user or m.label or ("#" .. tostring(m.fromId))) end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Messages", net.unread > 0 and (net.unread .. " new") or "")
  rows = {}
  if open then
    local m = open
    ui.text(2, 3, ui.trunc((box == "inbox" and ("From " .. who(m)) or ("To " .. (m.toLabel or (m.to and ("#" .. m.to) or "everyone")))), w - 2), theme.moon, theme.bg)
    ui.text(2, 4, ui.trunc((m.time or "") .. "  day " .. tostring(m.day or "?"), w - 2), theme.dim, theme.bg)
    for i, l in ipairs(ui.wrap(m.text or "", w - 3)) do
      if 5 + i < h then ui.text(2, 5 + i, l, theme.text, theme.bg) end
    end
    ui.fill(1, h, w, 1, theme.panel)
    local items = { { id = "back", label = "Back" } }
    if box == "inbox" then items[#items + 1] = { id = "reply", label = "Reply", bg = theme.bar, fg = theme.text } end
    btns = ui.buttonRow(2, h, items, w)
    return
  end
  -- tabs
  ui.fill(1, 2, w, 1, theme.panel)
  local t1 = " Inbox" .. (net.unread > 0 and (" " .. net.unread) or "") .. " "
  local t2 = " Sent "
  ui.text(2, 2, t1, box == "inbox" and theme.onAccent or theme.text, box == "inbox" and theme.accent or theme.panel)
  ui.text(3 + #t1, 2, t2, box == "sent" and theme.onAccent or theme.text, box == "sent" and theme.accent or theme.panel)
  local tabs = { { id = "tab_inbox", x = 2, y = 2, w = #t1, h = 1 }, { id = "tab_sent", x = 3 + #t1, y = 2, w = #t2, h = 1 } }
  local list = box == "inbox" and net.inbox or net.outbox
  if not net.ready() then
    for i, l in ipairs(ui.wrap("Set a network code first (Network app, or Alerts > Share), the same on every computer you want to message.", w - 3)) do
      ui.text(2, 3 + i, l, theme.dim, theme.bg)
    end
  elseif #list == 0 then
    ui.text(2, 4, box == "inbox" and "No messages yet." or "Nothing sent yet.", theme.dim, theme.bg)
  end
  local per = h - 4
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local m = list[i + scroll]
    if not m then break end
    local y = 3 + i
    local unread = box == "inbox" and not m.read
    local mark = ""
    if box == "sent" then mark = (m.state == "read" and "\251\251") or (m.state == "delivered" and "\251 ") or (m.state == "not sent" and "! " or "  ") end
    local head = box == "inbox" and who(m) or (m.toLabel or (m.to and ("#" .. m.to) or "everyone"))
    local right = (m.time or "")
    ui.text(2, y, unread and "\7" or " ", theme.moon, theme.bg)
    ui.text(3, y, ui.trunc(head, 12), unread and theme.text or theme.dim, theme.bg)
    ui.text(16, y, ui.trunc(m.text or "", w - 16 - #right - 4), unread and theme.text or theme.dim, theme.bg)
    if mark ~= "" then ui.text(w - #right - 3, y, mark, m.state == "read" and theme.ok or (m.state == "not sent" and theme.err or theme.dim), theme.bg) end
    ui.text(w - #right, y, right, theme.dim, theme.bg)
    rows[#rows + 1] = { m = m, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, { { id = "new", label = "New message" },
    { id = "clear", label = "Clear " .. box, bg = theme.bar, fg = theme.text } }, w)
  for _, t in ipairs(tabs) do btns[t.id] = t end
end

local function compose(toId)
  if not net.ready() then ui.alert("Messages", "Set a network code first (Network app)."); return end
  if not toId then
    local peers = net.list()
    local opts, ids = { "Everyone" }, { false }
    for _, p in ipairs(peers) do
      opts[#opts + 1] = (p.user or "?") .. " on " .. p.label .. (p.online and "" or " (offline)")
      ids[#ids + 1] = p.id
    end
    local i = ui.choose("Send to", opts)
    if not i then return end
    toId = ids[i]
  end
  local text = ui.prompt("New message", nil, "")
  if not text or text == "" then return end
  local p = toId and net.peers[toId]
  local m = net.message(toId or nil, text, p and ((p.user or "?") .. " on " .. p.label) or (toId and ("#" .. toId) or "everyone"))
  hollow.notify(m.state == "not sent" and "Not sent: no modem or network code" or "Sent", 3)
end

local function act(id)
  if id == "tab_inbox" then box = "inbox"; scroll = 0
  elseif id == "tab_sent" then box = "sent"; scroll = 0
  elseif id == "new" then compose()
  elseif id == "clear" then
    if ui.confirm("Clear", "Delete everything in " .. box .. "?", "Clear", true) then net.deleteAll(box == "inbox" and "inbox" or "outbox") end
  elseif id == "back" then open = nil
  elseif id == "reply" and open then
    local to = open.fromId
    open = nil
    compose(to)
  end
end

net.markRead()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_messages" or e == "term_resize" then
    if box == "inbox" and not open then net.markRead() end
    draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    elseif not open then
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then open = r.m end end
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
