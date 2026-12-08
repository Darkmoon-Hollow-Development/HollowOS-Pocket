-- HollowOS Alerts: every notification, newest first, and Discord alerts.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local notices = hollow.notices or { list = {}, unread = 0 }
local scroll = 0
local btns = {}

local function markRead()
  if notices.unread > 0 then
    notices.unread = 0
    os.queueEvent("hollow_redraw")
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Alerts", #notices.list .. " recent")
  local list = notices.list
  local rows = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #list - rows)))
  for i = 1, rows do
    local n = list[i + scroll]
    if not n then break end
    local y = 1 + i
    local stamp = n.time
    ui.text(2, y, stamp, theme.dim, theme.bg)
    ui.text(3 + #stamp, y, ui.trunc(n.text, w - #stamp - 3), n.important and colors.yellow or theme.text, theme.bg)
  end
  if #list == 0 then ui.text(2, 3, "Nothing yet. Alerts from every app show up here.", theme.dim, theme.bg) end

  -- Discord (only where the Discord service runs; HollowOS Pocket leaves it to the base)
  local dc = cfg.discord or {}
  local dis = hollow.discord
  local items = {}
  if dis then
    ui.fill(1, h - 1, w, 1, theme.panel)
    local status
    if not dc.url then status = "Discord: not set up"
    elseif dis.lastError then status = "Discord: " .. dis.lastError
    else status = "Discord: " .. (dc.level == "all" and "everything" or "alerts only") .. (dis.sent > 0 and (", " .. dis.sent .. " sent") or "") end
    ui.text(2, h - 1, ui.trunc(status, w - 2), dis.lastError and theme.err or theme.moon, theme.panel)
    items[#items + 1] = { id = "hook", label = dc.url and "Webhook" or "Set up Discord" }
    if dc.url then
      items[#items + 1] = { id = "level", label = dc.level == "all" and "Everything" or "Alerts only", bg = theme.bar, fg = theme.text }
      items[#items + 1] = { id = "test", label = "Test", bg = theme.bar, fg = theme.text }
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  local sh = cfg.share or {}
  items[#items + 1] = { id = "share", label = (sh.send or sh.receive) and "Sharing on" or "Share", bg = dis and theme.bar or theme.accent, fg = (sh.send or sh.receive) and theme.ok or theme.text }
  items[#items + 1] = { id = "clear", label = "Clear", bg = theme.bar, fg = theme.err }
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  cfg.discord = cfg.discord or {}
  local dc = cfg.discord
  if id == "hook" then
    local url = ui.prompt("Discord webhook",
      "In Discord: channel settings > Integrations > Webhooks > New Webhook > Copy Webhook URL. Paste it here (Ctrl+V). Empty turns it off.",
      dc.url or "")
    if url == nil then return end
    url = url:gsub("%s", "")
    if url == "" then dc.url = nil
    elseif not url:match("^https://[%w%.]*discord%.com/api/webhooks/") and not url:match("^https://[%w%.]*discordapp%.com/api/webhooks/") then
      ui.alert("Discord webhook", "That doesn't look like a Discord webhook URL. It starts with https://discord.com/api/webhooks/")
      return
    else dc.url = url end
    hollow.saveConfig()
    if dc.url and hollow.discord then hollow.discord.test() end
  elseif id == "level" then
    local i = ui.choose("Send to Discord", { "Alerts only (lockdowns, raids, SCRAMs, low power...)", "Everything in the security log" })
    if i then dc.level = i == 2 and "all" or "alerts"; hollow.saveConfig() end
  elseif id == "test" then
    if hollow.discord then hollow.discord.test() end
  elseif id == "share" then
    cfg.share = cfg.share or {}
    local sh = cfg.share
    while true do
      draw()
      local opts = {
        "Send this computer's alerts: " .. (sh.send and "on" or "off"),
        "Show other computers' alerts: " .. (sh.receive and "on" or "off"),
        "Share code: " .. ((sh.code and sh.code ~= "") and "set" or "not set"),
      }
      local i = ui.choose("Share alerts between HollowOS computers", opts)
      if not i then break end
      if i == 3 or not (sh.code and sh.code ~= "") then
        local code = ui.prompt("Share code",
          "Any word or number. Use the same code on every HollowOS computer that should share alerts (your base computers and your pocket computer). They need modems: wireless or ender for distance.",
          sh.code or "")
        if code and code ~= "" then sh.code = code end
      end
      if i == 1 and sh.code then sh.send = not sh.send end
      if i == 2 and sh.code then sh.receive = not sh.receive end
      hollow.saveConfig()
    end
    if (cfg.share.send or cfg.share.receive) and hollow.share and not hollow.share.hasModem() then
      ui.alert("Share alerts", "This computer has no modem yet. Add a wireless or ender modem so it can reach the others.")
    end
  elseif id == "clear" then
    for i = #notices.list, 1, -1 do notices.list[i] = nil end
    notices.unread = 0
    os.queueEvent("hollow_redraw")
  end
end

markRead()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_notices" then markRead(); draw()
  elseif e == "hollow_discord_status" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id) end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
