-- HollowOS Network: every HollowOS computer, pocket and display on your network code.
-- Update, restart or restyle one or all of them from here.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local net = hollow.net
local sel, scroll = nil, 0
local rows, btns = {}, {}

if not net then
  ui.clear(theme.bg); ui.header("Network")
  ui.text(2, 3, "The network service isn't running.", theme.err, theme.bg)
  os.pullEvent("key")
  return
end

local function ago(s)
  s = math.floor(s)
  if s < 60 then return s .. "s" end
  return math.floor(s / 60) .. "m"
end

local function setCode()
  local v = ui.prompt("Network code", "Every computer with the same code is on your network (it's the same as the Share code in Alerts). Pick something other players won't guess:", cfg.share.code or "")
  if v and v ~= "" then
    cfg.share.code = v
    hollow.saveConfig()
    net.refresh()
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local list = net.list()
  local online = 0
  for _, p in ipairs(list) do if p.online then online = online + 1 end end
  ui.header("Network", net.ready() and (online .. " online") or "not set up")
  rows = {}
  if not net.ready() then
    local lines = ui.wrap("Give every HollowOS computer (and pocket) the same network code, and they'll show up here. They need a modem: wireless or ender modems for distance, or cables.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 2 + i, l, theme.dim, theme.bg) end
    ui.fill(1, h, w, 1, theme.panel)
    btns = ui.buttonRow(2, h, { { id = "code", label = "Set network code" } }, w)
    return
  end
  -- this computer first
  ui.fill(1, 3, w, 1, theme.panel)
  local mine = (os.getComputerLabel() or ("Computer #" .. os.getComputerID())) .. " (this one)"
  ui.text(2, 3, ui.trunc(mine, w - 14), theme.moon, theme.panel)
  local v = hollow.version
  ui.text(w - #v, 3, v, theme.dim, theme.panel)
  if #list == 0 then
    local lines = ui.wrap(net.hasModem() and "No other computers yet. Set the same network code on them (Network or Alerts > Share)." or "No modem on this computer. Attach a wireless or ender modem.", w - 3)
    for i, l in ipairs(lines) do ui.text(2, 4 + i, l, theme.dim, theme.bg) end
  end
  local per = h - 6
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local p = list[i + scroll]
    if not p then break end
    local y = 4 + i
    local on = sel == p.id
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    ui.text(2, y, p.online and "\7" or "\7", p.online and (p.locked and theme.err or theme.ok) or theme.dim, bg)
    local kind = p.pocket and "pocket" or (p.edition and p.edition:find("Display") and "display" or "")
    local right = (p.version or "?") .. "  " .. (p.online and ago(os.clock() - p.seen) or "offline")
    local left = p.label .. (p.user and ("  " .. p.user) or "") .. (kind ~= "" and ("  " .. kind) or "") .. (p.locked and "  LOCKDOWN" or "")
    ui.text(4, y, ui.trunc(left, w - #right - 6), on and theme.onAccent or theme.text, bg)
    ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
    rows[#rows + 1] = { id = p.id, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  if sel and net.peers[sel] then
    items[#items + 1] = { id = "update1", label = "Update" }
    items[#items + 1] = { id = "restart1", label = "Restart", bg = theme.bar, fg = theme.warn }
    items[#items + 1] = { id = "msg1", label = "Message", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "style1", label = "Copy my look", bg = theme.bar, fg = theme.text }
  else
    items[#items + 1] = { id = "updateall", label = "Update all" }
    items[#items + 1] = { id = "styleall", label = "Copy my look to all", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "more", label = "More", bg = theme.bar, fg = theme.text }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function myStyle()
  return { scheme = theme.schemeId, accent = theme.accentId, layout = cfg.layout == "classic" and "classic" or "windows" }
end

local function act(id)
  local p = sel and net.peers[sel]
  if id == "code" then setCode()
  elseif id == "update1" and p then
    net.command(p.id, "update"); hollow.notify("Asked " .. p.label .. " to update", 3)
  elseif id == "restart1" and p then
    if ui.confirm("Restart", "Restart " .. p.label .. "?", "Restart", true) then net.command(p.id, "restart") end
  elseif id == "msg1" and p then
    local t = ui.prompt("Message " .. (p.user or p.label), nil, "")
    if t and t ~= "" then net.message(p.id, t, (p.user or "?") .. " on " .. p.label); hollow.notify("Sent to " .. p.label, 3) end
  elseif id == "style1" and p then
    net.command(p.id, "style", myStyle()); hollow.notify("Sent your colours and layout to " .. p.label, 3)
  elseif id == "updateall" then
    if ui.confirm("Update all", "Ask every computer on the network to check for an update and install it?", "Update all") then
      net.command(nil, "update"); hollow.notify("Asked every computer to update", 3)
    end
  elseif id == "styleall" then
    if ui.confirm("Copy my look", "Give every computer on the network this computer's colours, accent and layout?", "Copy") then
      net.command(nil, "style", myStyle())
    end
  elseif id == "more" then
    local i = ui.choose("Network", {
      "Network code: " .. (cfg.share.code and "set (change)" or "not set"),
      "Remote control of this computer: " .. (cfg.share.control == false and "off" or "on"),
      "Restart every computer",
      "Look for computers now" })
    if i == 1 then setCode()
    elseif i == 2 then
      cfg.share.control = (cfg.share.control == false) and nil or false
      hollow.saveConfig()
      hollow.notify(cfg.share.control == false and "Others can only ask this computer to update" or "Others can update, restart and restyle this computer", 4)
    elseif i == 3 then
      if ui.confirm("Restart all", "Restart every other computer on the network?", "Restart all", true) then net.command(nil, "restart") end
    elseif i == 4 then net.refresh() end
  end
end

draw()
local timer = os.startTimer(5)
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_network" or e == "term_resize" then draw()
  elseif e == "timer" and a == timer then draw(); timer = os.startTimer(5)
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit = nil
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then hit = r.id end end
      sel = (hit and hit ~= sel) and hit or nil
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
