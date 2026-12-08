-- HollowOS To-do: a checklist for the base (things to build, find or fix). Kept in backups.
local ui, theme = hollow.ui, hollow.theme
local FILE = "/hollow/data/todo"
local list = {}   -- { text, done, by }
local scroll, rows, btns = 0, {}, {}
local hideDone = false

local function load()
  if fs.exists(FILE) then
    local f = fs.open(FILE, "r"); list = textutils.unserialize(f.readAll()) or {}; f.close()
  end
end
local function save()
  local f = fs.open(FILE, "w"); f.write(textutils.serialize(list)); f.close()
end

local function shown()
  local out = {}
  for i, t in ipairs(list) do if not (hideDone and t.done) then out[#out + 1] = i end end
  return out
end

local function draw()
  local w, h = term.getSize()
  ui.clear(theme.bg)
  local left = 0
  for _, t in ipairs(list) do if not t.done then left = left + 1 end end
  ui.header("To-do", left .. " to do, " .. (#list - left) .. " done")
  rows = {}
  local idx = shown()
  local top, per = 3, h - 4
  scroll = math.max(0, math.min(scroll, math.max(0, #idx - per)))
  if #list == 0 then
    ui.text(2, top, "Nothing to do. Press Add (or just start typing).", theme.dim, theme.bg)
  end
  for r = 1, per do
    local i = idx[r + scroll]
    if not i then break end
    local t = list[i]
    local y = top + r - 1
    ui.text(2, y, t.done and "[x]" or "[ ]", t.done and theme.ok or theme.moon, theme.bg)
    local by = t.by and ("  " .. t.by) or ""
    ui.text(6, y, ui.trunc(t.text, w - 7 - #by), t.done and theme.dim or theme.text, theme.bg)
    if #by > 0 then ui.text(w - #by, y, by, theme.dim, theme.bg) end
    rows[#rows + 1] = { i = i, box = { x = 1, y = y, w = 5, h = 1 }, line = { x = 6, y = y, w = w - 6, h = 1 } }
  end
  ui.text(2, h - 1, "Click [ ] to tick, the text to edit or delete.", theme.dim, theme.bg)
  ui.fill(1, h, w, 1, theme.panel)
  btns = ui.buttonRow(2, h, {
    { id = "add", label = "Add" },
    { id = "hide", label = hideDone and "Show done" or "Hide done", bg = theme.bar, fg = theme.text },
    { id = "clear", label = "Clear done", bg = theme.bar, fg = theme.err },
  }, w)
end

local function add(start)
  local t = ui.prompt("To-do", "What needs doing?", start or "")
  if t and t ~= "" then
    list[#list + 1] = { text = t, done = false, by = hollow.user and hollow.user() or nil }
    save()
  end
end

load()
draw()
while true do
  local e, a, x, y = os.pullEvent()
  if e == "mouse_click" then
    local id = ui.hitAny(btns, x, y)
    if id == "add" then add()
    elseif id == "hide" then hideDone = not hideDone
    elseif id == "clear" then
      for i = #list, 1, -1 do if list[i].done then table.remove(list, i) end end
      save()
    else
      for _, r in ipairs(rows) do
        if ui.hit(r.box, x, y) then list[r.i].done = not list[r.i].done; save()
        elseif ui.hit(r.line, x, y) then
          local c = ui.choose(list[r.i].text, { "Edit", "Delete" })
          if c == 1 then
            local t = ui.prompt("Edit", nil, list[r.i].text)
            if t and t ~= "" then list[r.i].text = t; save() end
          elseif c == 2 then table.remove(list, r.i); save() end
        end
      end
    end
    draw()
  elseif e == "char" then add(a); draw()
  elseif e == "mouse_scroll" then scroll = math.max(0, scroll + a); draw()
  elseif e == "term_resize" then draw()
  end
end
