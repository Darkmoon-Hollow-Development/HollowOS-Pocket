-- HollowOS Recycle Bin: put deleted files back, or delete them for good.
local ui, theme = hollow.ui, hollow.theme
local trash = dofile("/hollow/lib/trash.lua")
local list, sel, scroll = {}, nil, 0
local rows, btns = {}, {}

local function sizeText(n)
  if n >= 1024 then return math.floor(n / 1024 + 0.5) .. "K" end
  return n .. " B"
end

local function draw()
  local w, h = term.getSize()
  list = trash.list()
  local total = 0
  for _, e in ipairs(list) do total = total + (e.size or 0) end
  ui.clear(theme.bg)
  ui.header("Recycle Bin", #list == 0 and "empty" or (#list .. " item" .. (#list == 1 and "" or "s") .. ", " .. sizeText(total)))
  rows = {}
  if #list == 0 then
    for i, l in ipairs(ui.wrap("Nothing here. Files you delete in Files or Images come here first, so you can put them back. When the computer runs short of room, the oldest ones are emptied.", w - 3)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
  end
  local per = h - 3
  scroll = math.max(0, math.min(scroll, math.max(0, #list - per)))
  for i = 1, per do
    local e = list[i + scroll]
    if not e then break end
    local y = 2 + i
    local on = sel == i + scroll
    local bg = on and theme.accent or theme.bg
    ui.fill(1, y, w, 1, bg)
    local right = sizeText(e.size or 0) .. "  " .. (e.time or "")
    ui.text(2, y, e.dir and "\16" or " ", theme.moon, bg)
    ui.text(4, y, ui.trunc(e.from, w - #right - 6), on and theme.onAccent or theme.text, bg)
    ui.text(w - #right, y, right, on and theme.onAccent or theme.dim, bg)
    rows[#rows + 1] = { idx = i + scroll, x = 1, y = y, w = w, h = 1 }
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = {}
  if sel and list[sel] then
    items[#items + 1] = { id = "restore", label = "Put back" }
    items[#items + 1] = { id = "remove", label = "Delete for good", bg = theme.bar, fg = theme.err }
  end
  if #list > 0 then items[#items + 1] = { id = "empty", label = "Empty the bin", bg = theme.bar, fg = theme.err } end
  btns = ui.buttonRow(2, h, items, w)
end

local function act(id)
  local e = sel and list[sel]
  if id == "restore" and e then
    local ok, where = trash.restore(e)
    if ok then hollow.notify("Put back: " .. where, 3) else ui.alert("Recycle Bin", where) end
    sel = nil
  elseif id == "remove" and e then
    if ui.confirm("Delete for good", "Delete " .. e.name .. "? It can't be brought back.", "Delete", true) then trash.remove(e); sel = nil end
  elseif id == "empty" then
    if ui.confirm("Empty the bin", "Delete everything in the Recycle Bin for good?", "Empty", true) then trash.empty(); sel = nil end
  end
end

draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "hollow_trash" or e == "term_resize" then draw()
  elseif e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      local hit = nil
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then hit = r.idx end end
      sel = (hit and hit ~= sel) and hit or nil
    end
    draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  end
end
