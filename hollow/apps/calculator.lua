-- HollowOS Calculator: buttons or the keyboard. + - * / ^, brackets, % (of a hundred), decimals.
local ui, theme = hollow.ui, hollow.theme
local expr, result, err = "", nil, nil
local keysGrid = {
  { "C", "(", ")", "/" },
  { "7", "8", "9", "*" },
  { "4", "5", "6", "-" },
  { "1", "2", "3", "+" },
  { "0", ".", "^", "%" },
  { "<", "ans", "=", "=" },
}
local hits = {}
local ans = 0

-- A small parser, so nothing typed here runs as Lua.
local function evaluate(s)
  local pos = 1
  local function peek() return s:sub(pos, pos) end
  local function skip() while peek():match("%s") do pos = pos + 1 end end
  local expr_
  local function number()
    skip()
    if s:sub(pos, pos + 2) == "ans" then pos = pos + 3; return ans end
    local n = s:match("^%d*%.?%d+", pos) or s:match("^%d+%.?", pos)
    if not n then error("Expected a number", 0) end
    pos = pos + #n
    return tonumber(n)
  end
  local function atom()
    skip()
    local c = peek()
    if c == "(" then
      pos = pos + 1
      local v = expr_()
      skip()
      if peek() ~= ")" then error("Missing )", 0) end
      pos = pos + 1
      return v
    elseif c == "-" then pos = pos + 1; return -atom()
    elseif c == "+" then pos = pos + 1; return atom()
    end
    return number()
  end
  local function postfix()
    local v = atom()
    skip()
    while peek() == "%" do pos = pos + 1; v = v / 100; skip() end
    return v
  end
  local function power()
    local v = postfix()
    skip()
    if peek() == "^" then pos = pos + 1; return v ^ power() end
    return v
  end
  local function term_()
    local v = power()
    while true do
      skip()
      local c = peek()
      if c == "*" then pos = pos + 1; v = v * power()
      elseif c == "/" then
        pos = pos + 1
        local d = power()
        if d == 0 then error("Can't divide by zero", 0) end
        v = v / d
      elseif c == "(" then v = v * power() -- 2(3) = 6
      else return v end
    end
  end
  expr_ = function()
    local v = term_()
    while true do
      skip()
      local c = peek()
      if c == "+" then pos = pos + 1; v = v + term_()
      elseif c == "-" then pos = pos + 1; v = v - term_()
      else return v end
    end
  end
  local v = expr_()
  skip()
  if pos <= #s then error("Unexpected " .. s:sub(pos, pos), 0) end
  return v
end

local function fmt(v)
  if v ~= v or v == math.huge or v == -math.huge then return "not a number" end
  if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
  local s = string.format("%.10g", v)
  return s
end

local function calc()
  if expr == "" then return end
  local ok, v = pcall(evaluate, expr)
  if ok then result, err, ans = v, nil, v else result, err = nil, v end
end

local function press(k)
  if k == "C" then expr, result, err = "", nil, nil
  elseif k == "<" then expr = expr:sub(1, -2); err = nil
  elseif k == "=" then calc()
  elseif k == "ans" then expr = expr .. "ans"
  else
    -- typing after a result starts a new sum, unless it's an operator (then it carries on from the answer)
    if result and not err and expr ~= "" and k:match("^[%d%.%(]$") then expr = "" end
    if result and not err and k:match("^[%+%-%*/%^%%]$") then expr = "ans" end
    result = nil
    expr = expr .. k
  end
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Calculator")
  -- display
  ui.fill(2, 3, w - 2, 3, theme.panel)
  local shown = expr ~= "" and expr or "0"
  ui.text(w - 1 - math.min(#shown, w - 4), 3, ui.trunc(shown:sub(-(w - 4)), w - 4), theme.dim, theme.panel)
  local big = err or (result and ("= " .. fmt(result))) or ""
  ui.text(w - 1 - math.min(#big, w - 4), 4, ui.trunc(big, w - 4), err and theme.err or theme.text, theme.panel)
  -- keypad
  hits = {}
  local top = 7
  local rowsAvail = h - top + 1
  local kh = rowsAvail >= 12 and 2 or 1
  local gap = rowsAvail >= 12 and 0 or 0
  local kw = math.max(3, math.floor((math.min(w, 40) - 3) / 4))
  local x0 = math.floor((w - (kw * 4 + 3)) / 2) + 1
  for r, row in ipairs(keysGrid) do
    local y = top + (r - 1) * (kh + gap)
    if y + kh - 1 > h then break end
    local c = 1
    while c <= 4 do
      local k = row[c]
      local span = 1
      while row[c + span] == k do span = span + 1 end
      local x = x0 + (c - 1) * (kw + 1)
      local bw = kw * span + (span - 1)
      local bg, fg = theme.panel, theme.text
      if k == "=" then bg, fg = theme.accent, theme.onAccent
      elseif k == "C" then bg, fg = theme.err, colors.white
      elseif k:match("^[%+%-%*/%^%%%(%)]$") then bg, fg = theme.bar, theme.moon end
      ui.fill(x, y, bw, kh, bg)
      local label = k == "<" and "\27" or k
      ui.text(x + math.floor((bw - #label) / 2), y + math.floor((kh - 1) / 2), label, fg, bg)
      hits[#hits + 1] = { key = k, x = x, y = y, w = bw, h = kh }
      c = c + span
    end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    for _, b in ipairs(hits) do if ui.hit(b, x, y) then press(b.key) end end
    draw()
  elseif e == "char" then
    if a:match("^[%d%.%+%-%*/%^%%%(%)]$") then press(a); draw()
    elseif a == "=" then press("="); draw()
    elseif a:lower() == "c" then press("C"); draw() end
  elseif e == "key" then
    if a == keys.enter or a == keys.numPadEnter then press("="); draw()
    elseif a == keys.backspace then press("<"); draw()
    elseif a == keys.delete then press("C"); draw() end
  elseif e == "term_resize" then draw()
  end
end
