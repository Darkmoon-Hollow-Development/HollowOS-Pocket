-- HollowOS Notes: quick notes (coordinates, gate addresses, to-dos), kept in /hollow/data/notes
-- so they go into backups too.
local ui, theme = hollow.ui, hollow.theme
local DIR = "/hollow/data/notes"
if not fs.exists(DIR) then fs.makeDir(DIR) end

local notes, sel, scroll, view = {}, nil, 0, 0
local rows, btns = {}, {}

local function load()
  notes = {}
  for _, f in ipairs(fs.list(DIR)) do
    local p = fs.combine(DIR, f)
    if not fs.isDir(p) then
      local h = fs.open(p, "r"); local text = h and h.readAll() or ""; if h then h.close() end
      notes[#notes + 1] = { file = p, title = f:gsub("%.txt$", ""), text = text }
    end
  end
  table.sort(notes, function(a, b) return a.title:lower() < b.title:lower() end)
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  ui.header("Notes", #notes .. " note" .. (#notes == 1 and "" or "s"))
  rows = {}
  local listW = (w >= 40) and math.floor(w * 0.35) or w
  local per = h - 3
  if #notes == 0 then
    for i, l in ipairs(ui.wrap("No notes yet. Press New to write one: gate addresses, coordinates, things to build.", listW - 2)) do
      ui.text(2, 2 + i, l, theme.dim, theme.bg)
    end
  end
  scroll = math.max(0, math.min(scroll, math.max(0, #notes - per)))
  for i = 1, per do
    local idx = i + scroll
    local n = notes[idx]
    if not n then break end
    local y = 2 + i
    local on = idx == sel
    ui.fill(1, y, listW, 1, on and theme.accent or theme.bg)
    ui.text(2, y, ui.trunc(n.title, listW - 2), on and theme.onAccent or theme.text, on and theme.accent or theme.bg)
    rows[#rows + 1] = { idx = idx, x = 1, y = y, w = listW, h = 1 }
  end
  -- the selected note's text, on the right (wide screens) or instead of the list (narrow)
  local n = sel and notes[sel]
  if n and listW < w then
    ui.fill(listW + 1, 2, 1, h - 2, theme.panel)
    local lines = ui.wrap(n.text ~= "" and n.text or "(empty)", w - listW - 3)
    view = math.max(0, math.min(view, math.max(0, #lines - (h - 3))))
    for i = 1, h - 3 do
      local l = lines[i + view]
      if not l then break end
      ui.text(listW + 3, 2 + i, l, n.text ~= "" and theme.text or theme.dim, theme.bg)
    end
  end
  ui.fill(1, h, w, 1, theme.panel)
  local items = { { id = "new", label = "New" } }
  if n then
    items[#items + 1] = { id = "edit", label = "Edit", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "rename", label = "Rename", bg = theme.bar, fg = theme.text }
    items[#items + 1] = { id = "delete", label = "Delete", bg = theme.bar, fg = theme.err }
  end
  btns = ui.buttonRow(2, h, items, w)
end

local function safeName(t)
  t = t:gsub("[^%w%s%-_%.']", ""):gsub("^%s+", ""):gsub("%s+$", "")
  return t ~= "" and t or nil
end

local function act(id)
  local n = sel and notes[sel]
  if id == "new" then
    local t = ui.prompt("New note", "Title:", "")
    t = t and safeName(t)
    if not t then return end
    local p = fs.combine(DIR, t .. ".txt")
    if not fs.exists(p) then local f = fs.open(p, "w"); f.close() end
    hollow.open("editor", p)
  elseif id == "edit" and n then
    hollow.open("editor", n.file)
  elseif id == "rename" and n then
    local t = ui.prompt("Rename", "New title:", n.title)
    t = t and safeName(t)
    if not t or t == n.title then return end
    local p = fs.combine(DIR, t .. ".txt")
    if fs.exists(p) then ui.alert("Rename", "There's already a note called " .. t .. "."); return end
    fs.move(n.file, p)
  elseif id == "delete" and n then
    if ui.confirm("Delete", "Delete the note " .. n.title .. "?", "Delete", true) then fs.delete(n.file); sel = nil end
  end
  load()
end

load()
draw()
local refresh = os.startTimer(2) -- pick up edits made in the Editor tab
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id then act(id)
    else
      for _, r in ipairs(rows) do if ui.hit(r, x, y) then sel = r.idx; view = 0 end end
    end
    draw()
  elseif e == "mouse_scroll" then
    local w = term.getSize()
    local listW = (w >= 40) and math.floor(w * 0.35) or w
    if x > listW then view = math.max(0, view + a) else scroll = math.max(0, scroll + a) end
    draw()
  elseif e == "timer" and a == refresh then
    local title = sel and notes[sel] and notes[sel].title
    load()
    if title then for i, n in ipairs(notes) do if n.title == title then sel = i end end end
    draw()
    refresh = os.startTimer(2)
  elseif e == "term_resize" then draw()
  end
end
