-- HollowOS service: shares alerts between HollowOS computers over rednet (wireless or ender
-- modems, or cable). A pocket computer can show the base's alerts wherever you are.
-- Both ends need the same share code, so other players' computers can't send you fake alerts.

local PROTOCOL = "hollow_alert"
local cfg = hollow.config
cfg.share = cfg.share or {}
local sc = cfg.share

local share = { received = 0, sent = 0 }
hollow.share = share

local function openModems()
  for _, n in ipairs(peripheral.getNames()) do
    if peripheral.getType(n) == "modem" and not rednet.isOpen(n) then pcall(rednet.open, n) end
  end
  return rednet.isOpen()
end

function share.ready() return sc.code ~= nil and sc.code ~= "" end
function share.hasModem() return openModems() end

local function label() return os.getComputerLabel() or ("Computer #" .. os.getComputerID()) end

openModems()
while true do
  local e, a, b, c = os.pullEvent()
  if e == "hollow_log" then
    local text, kind = a, b
    -- only alerts (red security-log entries), and never ones that came from another computer
    if sc.send and share.ready() and kind == "alert" and not tostring(text):find("^%[from ") then
      if openModems() then
        rednet.broadcast({ code = sc.code, text = text, from = label(), kind = kind }, PROTOCOL)
        share.sent = share.sent + 1
      end
    end
  elseif e == "rednet_message" and c == PROTOCOL then
    local id, msg = a, b
    if sc.receive and share.ready() and type(msg) == "table" and msg.code == sc.code
        and id ~= os.getComputerID() and type(msg.text) == "string" then
      share.received = share.received + 1
      hollow.notify(tostring(msg.from or ("#" .. id)) .. ": " .. msg.text:sub(1, 200), 6)
    end
  elseif e == "peripheral" then
    openModems()
  end
end
