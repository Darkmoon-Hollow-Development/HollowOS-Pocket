-- HollowOS Announce: make base announcements (speakers, monitor banners, Minecraft chat and your
-- other HollowOS computers), choose which ones happen by themselves, and set up chat commands.
local ui, theme, cfg = hollow.ui, hollow.theme, hollow.config
local an = hollow.announcements
local cb = hollow.chatbox
local btns, rows = {}, {}

local PRESETS = {
  "Unscheduled offworld activation",
  "All personnel to the gate room",
  "SG team, report to the gate room",
  "Security lockdown in effect",
  "All clear",
  "Meal is served in the mess hall",
  "Server restart in 5 minutes",
}

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  btns, rows = {}, {}
  ui.header("Announce")
  if not an then ui.text(2, 3, "The announce service isn't running.", theme.err, theme.bg); return end
  local ac = cfg.announce
  -- where announcements go
  local where = {}
  if ac.speakers then where[#where + 1] = "speakers" end
  if ac.screens then where[#where + 1] = "monitors" end
  if ac.chat then where[#where + 1] = "chat" end
  if ac.network then where[#where + 1] = "other computers" end
  ui.text(2, 3, ui.trunc("Goes to: " .. (#where > 0 and table.concat(where, ", ") or "this screen only"), w - 2), theme.dim, theme.bg)
  -- chat box status
  local chat
  if not cb then chat = "Chat: the chat service isn't running"
  elseif not cb.present() then chat = "Chat: no Chat Box connected (Advanced Peripherals)"
  elseif not cfg.chat.enabled then chat = "Chat: off"
  else chat = "Chat: commands with " .. cfg.chat.prefix .. " or $ (" .. cfg.chat.prefix .. "help)" .. (cb.lastError and ("  " .. cb.lastError) or "") end
  ui.text(2, 4, ui.trunc(chat, w - 2), cb and cb.lastError and theme.err or theme.dim, theme.bg)

  -- the latest announcements
  ui.text(2, 6, "Recent", theme.moon, theme.bg)
  local y = 7
  if #an.history == 0 then ui.text(2, y, "None yet.", theme.dim, theme.bg); y = y + 1 end
  for _, a in ipairs(an.history) do
    if y > h - 2 then break end
    ui.text(2, y, a.time, theme.dim, theme.bg)
    ui.text(3 + #a.time, y, ui.trunc((a.from and (a.from .. ": ") or "") .. a.text, w - #a.time - 3), theme.text, theme.bg)
    y = y + 1
  end

  ui.fill(1, h, w, 1, theme.panel)
  local items = {
    { id = "say", label = "Announce", bg = theme.accent, fg = theme.onAccent },
    { id = "preset", label = "Ready-made", bg = theme.bg, fg = theme.text },
    { id = "auto", label = "Automatic", bg = theme.bg, fg = theme.text },
    { id = "where", label = "Where", bg = theme.bg, fg = theme.text },
    { id = "chat", label = "Chat", bg = theme.bg, fg = theme.text },
  }
  if w < 40 then items[3].label = "Auto" end
  btns = ui.buttonRow(2, h, items, w)
end

local function toggles(title, list)
  while true do
    local opts = {}
    for i, t in ipairs(list) do opts[i] = t.label .. ": " .. (t.get() and "on" or "off") end
    local i = ui.choose(title, opts)
    if not i then return end
    list[i].set(not list[i].get())
    hollow.saveConfig()
  end
end

local function act(id)
  local ac = cfg.announce
  if id == "say" then
    local text = ui.prompt("Announce", "What to say to the whole base:", "")
    if text and text ~= "" then hollow.announce(text) end
  elseif id == "preset" then
    local i = ui.choose("Announce", PRESETS)
    if i then hollow.announce(PRESETS[i]) end
  elseif id == "auto" then
    local list = {}
    for _, a in ipairs(an.AUTO) do
      list[#list + 1] = { label = a.label, get = function() return ac.auto[a.id] end, set = function(v) ac.auto[a.id] = v end }
    end
    toggles("Announce by itself", list)
  elseif id == "where" then
    toggles("Announcements go to", {
      { label = "Speakers (the chime)", get = function() return ac.speakers end, set = function(v) ac.speakers = v end },
      { label = "Monitors (a banner)", get = function() return ac.screens end, set = function(v) ac.screens = v end },
      { label = "Minecraft chat", get = function() return ac.chat end, set = function(v) ac.chat = v end },
      { label = "Other HollowOS computers", get = function() return ac.network end, set = function(v) ac.network = v end },
      { label = "Show other computers' here", get = function() return not cfg.noRemoteAnnounce end, set = function(v) cfg.noRemoteAnnounce = not v or nil end },
    })
  elseif id == "chat" then
    local cc = cfg.chat
    while true do
      local i = ui.choose("Chat commands", {
        "Chat commands: " .. (cc.enabled and "on" or "off"),
        "Command prefix: " .. cc.prefix .. "  ($ always works, hidden)",
        "My alerts in chat: " .. (cc.subs[cfg.user or ""] ~= false and "on" or "off"),
        "Who can use them",
        "Send a test message",
      })
      if not i then break end
      if i == 1 then cc.enabled = not cc.enabled
      elseif i == 2 then
        local p = ui.prompt("Prefix", "Commands start with (for example ! or #):", cc.prefix)
        if p and p ~= "" and not p:find("%s") then cc.prefix = p:sub(1, 3) end
      elseif i == 3 and cfg.user then cc.subs[cfg.user] = cc.subs[cfg.user] == false
      elseif i == 4 then
        ui.alert("Who can use chat commands", "You (" .. tostring(cfg.user) .. ") and the players on the Trusted list in Security. Anyone else's commands are ignored and logged. Replies only go to the player who asked.")
      elseif i == 5 then
        if cb and cb.present() and cfg.user then cb.send(cfg.user, "HollowOS chat is working. Type " .. cc.prefix .. "help")
          hollow.notify("Sent to " .. cfg.user .. " in chat", 3)
        else ui.alert("Chat", "Connect an Advanced Peripherals Chat Box to this computer first.") end
      end
      hollow.saveConfig()
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_announce" or e == "hollow_chatbox" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id); draw() end
  end
end
