-- HollowOS screen buffer: stops flicker.
-- Everything is drawn into an invisible window, and the real screen is updated in one go
-- (only when something actually changed) by calling flush(). So the screen never shows a
-- half-drawn frame, like an app that has just cleared itself and not drawn the rest yet.
local B = {}

function B.new(parent, x, y, w, h)
  if not w then w, h = parent.getSize() end
  local win = window.create(parent, x or 1, y or 1, w, h, false)
  local dirty = true
  local buf = {}
  for k, f in pairs(win) do buf[k] = f end
  for _, k in ipairs({ "write", "blit", "clear", "clearLine", "scroll", "setPaletteColour", "setPaletteColor",
      "setCursorColour", "setCursorColor" }) do
    local f = win[k]
    if f then buf[k] = function(...) dirty = true; return f(...) end end
  end
  local cx, cy, cb
  local setPos, setBlink = win.setCursorPos, win.setCursorBlink
  function buf.setCursorPos(a, b)
    if a ~= cx or b ~= cy then cx, cy = a, b; dirty = true end
    return setPos(a, b)
  end
  function buf.setCursorBlink(b)
    if b ~= cb then cb = b; dirty = true end
    return setBlink(b)
  end
  -- copy what changed onto the real screen
  function buf.flush(force)
    if dirty or force then
      dirty = false
      win.setVisible(true)
      win.setVisible(false)
    end
  end
  function buf.isDirty() return dirty end
  function buf.raw() return win end
  return buf
end

return B
